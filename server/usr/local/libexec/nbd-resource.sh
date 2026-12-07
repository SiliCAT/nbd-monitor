# shellcheck shell=bash
# R01 L2: registry, durable protection, publication and native ownership.
# All authorization mutations use R; management takes G before R.
persistent=${NBD_SERVER_PERSISTENT:-/var/lib/nbd-server/resources}
systemctl=${NBD_SERVER_SYSTEMCTL:-/usr/bin/systemctl}
declare -A ids=() modes=() ps=() pub=() own=() runrec=() epochrec=()
readonly pkeys=(schema port resource_id publish protection protect_boot protect_epoch protect_publication protect_session protect_image protect_dev protect_ino protect_reason receipt_kind receipt_boot receipt_epoch receipt_publication receipt_session receipt_run)
readonly ukeys=(schema port resource_id boot epoch publication mode image export dev ino gate)
readonly okeys=(schema port resource_id boot epoch publication mode kind session invocation pid start acquired deadline)
readonly rkeys=(schema port resource_id boot epoch publication mode session invocation pid start acquired image dev ino result code status released ended)
readonly ekeys=(schema boot epoch)

safe_dir() { [[ -d $1 && ! -L $1 && $(stat -c '%u:%a' -- "$1") == 0:700 ]]; }
safe_file() { [[ -f $1 && ! -L $1 && $(stat -c '%u:%a' -- "$1") == 0:600 ]]; }
exists() { [[ -e $1 || -L $1 ]]; }
uuid() { read -r generated < /proc/sys/kernel/random/uuid; generated=${generated//-/}; valid_id "$generated"; }
valid_image_path() { [[ $1 == /* && $1 != *[[:cntrl:]]* && $1 != *[[:blank:]] && $1 != [[:blank:]]* ]]; }
valid_mode() { [[ $1 == native || $1 == managed ]]; }
valid_code() { [[ $1 =~ ^[a-zA-Z0-9_-]+$ ]]; }
valid_field() { [[ -n $1 && $1 != *[[:cntrl:]]* ]]; }

record_read() {
    local path=$1 target=$2 line key value allowed
    shift 2
    local -n rr=$target
    rr=()
    safe_file "$path" || return 1
    while IFS= read -r line || [[ -n $line ]]; do
        [[ $line == *=* ]] || return 1
        key=${line%%=*}; value=${line#*=}
        [[ $key =~ ^[a-z_]+$ && ! ${rr[$key]+set} ]] || return 1
        allowed=no
        local k
        for k in "$@"; do [[ $key != "$k" ]] || allowed=yes; done
        [[ $allowed == yes ]] && valid_field "$value" || return 1
        rr[$key]=$value
    done < "$path"
    for key in "$@"; do [[ ${rr[$key]+set} ]] || return 1; done
    [[ ${rr[schema]} == 1 ]]
}
record_lines() {
    local -n wr=$1
    shift
    local k
    for k in "$@"; do valid_field "${wr[$k]:-}" || return 1; printf '%s=%s\n' "$k" "${wr[$k]}"; done
}
record_save() {
    local path=$1 target=$2 payload
    shift 2
    payload=$(record_lines "$target" "$@") || return 1
    save_file "$path" "$payload"
}
# Durable replacements use GNU sync FILE (fsync), not sync -f (syncfs).
# The caller owns the appropriate locks and a trusted persistent directory.
durable_replace() {
    local path=$1 payload=$2 parent temporary
    parent=$(dirname -- "$path") || return 1
    [[ -d $parent && ! -L $parent && $(stat -c %u -- "$parent") == 0 ]] || return 1
    if exists "$path"; then
        [[ -f $path && ! -L $path && $(stat -c %u -- "$path") == 0 ]] || return 1
    fi
    temporary=$(mktemp -- "$parent/.nbd.XXXXXXXX") || return 1
    if ! printf '%s\n' "$payload" > "$temporary" ||
        ! sync -- "$temporary" || ! mv -fT -- "$temporary" "$path"; then
        rm -f -- "$temporary"
        return 1
    fi
    # If the rename is visible but this fails, do not report success or
    # assume that rolling it back would be safe.
    sync -- "$parent"
}
durable_remove() {
    local path=$1 parent
    parent=$(dirname -- "$path") || return 1
    safe_dir "$parent" && safe_file "$path" || return 1
    rm -- "$path" && sync -- "$parent"
}
persist_save() {
    local payload
    payload=$(record_lines ps "${pkeys[@]}") || return 1
    durable_replace "$persistent/$port.state" "$payload"
}
kernel_boot() { read -r kernel_id < /proc/sys/kernel/random/boot_id; kernel_id=${kernel_id//-/}; valid_id "$kernel_id"; }
load_epoch() {
    safe_dir "$runtime" && record_read "$runtime/boot" epochrec "${ekeys[@]}" &&
        kernel_boot && [[ ${epochrec[boot]} == "$kernel_id" ]] && valid_id "${epochrec[epoch]}" || return 1
    boot=${epochrec[boot]} epoch=${epochrec[epoch]}
}
require_epoch() { load_epoch || die "runtime_not_initialized"; }
make_dir() {
    if ! exists "$1"; then mkdir -m 700 -- "$1" || return 1; fi
    safe_dir "$1"
}
ensure_lock() {
    make_dir "$runtime/port-$port" || die "unsafe_runtime_directory"
    directory=$runtime/port-$port
    if ! exists "$directory/lock"; then (set -o noclobber; : > "$directory/lock") || die "lock_create_failed"; fi
    safe_file "$directory/lock" || die "unsafe_lock"
    make_dir "$directory/runs" || die "unsafe_runs_directory"
}
lock_global() {
    safe_dir "$runtime" && safe_file "$runtime/registry.lock" || die "management_not_initialized"
    exec {global_fd}<"$runtime/registry.lock"
    flock -x -w 10 "$global_fd" || die "management_lock_busy"
}
lock_resource() {
    directory=$runtime/port-$port
    safe_dir "$directory" && safe_file "$directory/lock" || die "resource_not_initialized"
    exec {resource_fd}<"$directory/lock"
    local rc=0
    case ${1:-write} in
        read) flock -s "$resource_fd" || die "resource_lock_failed" ;;
        snapshot|scan)
            # A busy R is an expected nonblocking skip, not a broken lock.
            if [[ $1 == snapshot ]]; then flock -sn -E 75 "$resource_fd" || rc=$?
            else flock -xn -E 75 "$resource_fd" || rc=$?; fi
            if (( rc == 75 )); then unlock_resource; return 75; fi
            (( rc == 0 )) || die "resource_lock_failed" ;;
        *) flock -x "$resource_fd" || die "resource_lock_failed" ;;
    esac
}
unlock_resource() { exec {resource_fd}>&-; }

load_config() {
    local line section='' key value p
    local -A sections=() seen_ids=()
    local assignment='^[[:blank:]]*([a-z_]+)[[:blank:]]*=[[:blank:]]*(.*[^[:blank:]])[[:blank:]]*$'
    images=(); exports=(); ids=(); modes=()
    [[ -f $config && ! -L $config && -r $config && $(stat -c %u -- "$config") == 0 ]] || die "config_unreadable"
    while IFS= read -r line || [[ -n $line ]]; do
        [[ $line =~ ^[[:blank:]]*([#;].*)?$ ]] && continue
        if [[ $line =~ ^\[([0-9]+)\]$ ]]; then
            section=${BASH_REMATCH[1]}
            valid_port "$section" && [[ ! ${sections[$section]+set} ]] || die "invalid_section"
            sections[$section]=1
            continue
        fi
        [[ -n $section && $line =~ $assignment ]] || die "invalid_config"
        key=${BASH_REMATCH[1]} value=${BASH_REMATCH[2]}
        case $key in
            image) valid_image_path "$value" && [[ ! ${images[$section]+set} ]] || die "invalid_image"; images[$section]=$value ;;
            export) valid_name "$value" && [[ ! ${exports[$section]+set} ]] || die "invalid_export"; exports[$section]=$value ;;
            mode) valid_mode "$value" && [[ ! ${modes[$section]+set} ]] || die "invalid_mode"; modes[$section]=$value ;;
            resource_id) valid_id "$value" && [[ ! ${ids[$section]+set} && ! ${seen_ids[$value]+set} ]] || die "invalid_resource_id"
                ids[$section]=$value; seen_ids[$value]=1 ;;
            *) die "unknown_config_key=$key" ;;
        esac
    done < "$config"
    for p in "${!sections[@]}"; do
        [[ ${images[$p]+set} && ${exports[$p]+set} && ${ids[$p]+set} && ${modes[$p]+set} ]] || die "incomplete_config=$p"
    done
}
write_config() {
    local p payload
    payload=$(
        printf '# Managed by nbd-server add/modify/remove. Do not edit live definitions.\n' || exit 1
        for p in "${!ids[@]}"; do
            printf '\n[%s]\nresource_id = %s\nimage = %s\nexport = %s\nmode = %s\n' "$p" "${ids[$p]}" "${images[$p]}" "${exports[$p]}" "${modes[$p]}" || exit 1
        done
    ) || return 1
    durable_replace "$config" "$payload"
}
image_identity() {
    [[ -f $1 ]] || return 1
    local pair
    pair=$(stat -Lc '%d:%i' -- "$1") || return 1
    image_dev=${pair%:*} image_ino=${pair#*:}
    valid_number "$image_dev" && [[ $image_ino =~ ^[0-9]+$ ]]
}
check_candidate() {
    local path=$1 name=$2 mode=$3 p dev ino old
    valid_image_path "$path" && valid_name "$name" && valid_mode "$mode" && image_identity "$path" || die "invalid_candidate"
    dev=$image_dev ino=$image_ino
    for p in "${!ids[@]}"; do
        [[ $p != "$port" ]] || continue
        old=${images[$p]}
        [[ $path != "$old" ]] || die "image_conflict"
        if image_identity "$old"; then
            [[ $image_dev != "$dev" || $image_ino != "$ino" ]] || die "image_conflict"
        fi
    done
    # A published identity is independent of the registry; do not ignore an orphan.
    local d
    for d in "$runtime"/port-*/publication; do
        exists "$d" || continue
        [[ $d != "$runtime/port-$port/publication" ]] || continue
        local -A other=()
        record_read "$d" other "${ukeys[@]}" || die "publication_conflict_unknown"
        [[ ${other[image]} != "$path" && ( ${other[dev]} != "$dev" || ${other[ino]} != "$ino" ) ]] || die "image_conflict"
    done
    # A valid orphan protection must not be bypassed through another port.
    local file saved_port=$port
    for file in "$persistent/"*.state; do
        exists "$file" || continue
        p=${file##*/}; p=${p%.state}
        [[ $p != "$saved_port" ]] || continue
        valid_port "$p" || die "unexpected_state_filename"
        (
            port=$p
            load_persistent || {
                # A malformed unrelated registered resource is isolated by its
                # known definition; an unknown orphan may hide a conflict.
                [[ ${ids[$p]+set} ]] || exit 1
                exit 0
            }
            if [[ ${ps[protection]} != clear ]]; then
                [[ ${ps[protect_image]} != "$path" && ( ${ps[protect_dev]} != "$dev" || ${ps[protect_ino]} != "$ino" ) ]] || exit 1
                if image_identity "${ps[protect_image]}"; then
                    [[ $image_dev != "$dev" || $image_ino != "$ino" ]] || exit 1
                fi
            fi
        ) || die "protected_image_conflict_or_unknown"
    done
    image_dev=$dev image_ino=$ino
}
load_persistent() {
    safe_dir "$persistent" && record_read "$persistent/$port.state" ps "${pkeys[@]}" || return 1
    [[ ${ps[port]} == "$port" ]] && valid_id "${ps[resource_id]}" || return 1
    [[ ${ps[publish]} == yes || ${ps[publish]} == no ]] || return 1
    local k
    case ${ps[protection]} in
        clear) for k in protect_boot protect_epoch protect_publication protect_session protect_image protect_dev protect_ino protect_reason; do [[ ${ps[$k]} == - ]] || return 1; done ;;
        held|blocked)
            [[ ${ps[publish]} == yes ]] || return 1
            for k in protect_boot protect_epoch protect_publication protect_session; do valid_id "${ps[$k]}" || return 1; done
            valid_image_path "${ps[protect_image]}" && valid_number "${ps[protect_dev]}" && [[ ${ps[protect_ino]} =~ ^[0-9]+$ ]] || return 1
            if [[ ${ps[protection]} == held ]]; then [[ ${ps[protect_reason]} == - ]] || return 1
            else valid_code "${ps[protect_reason]}" && [[ ${ps[protect_reason]} != - ]] || return 1; fi ;;
        *) return 1 ;;
    esac
    case ${ps[receipt_kind]} in
        -) for k in receipt_boot receipt_epoch receipt_publication receipt_session receipt_run; do [[ ${ps[$k]} == - ]] || return 1; done ;;
        normal|not_started|manual|legacy_unlock)
            for k in receipt_boot receipt_epoch receipt_publication receipt_session; do valid_id "${ps[$k]}" || return 1; done
            if [[ ${ps[receipt_kind]} == normal ]]; then valid_id "${ps[receipt_run]}" || return 1
            else [[ ${ps[receipt_run]} == - ]] || valid_id "${ps[receipt_run]}" || return 1; fi ;;
        *) return 1 ;;
    esac
}
new_persistent() {
    local k
    ps=()
    for k in "${pkeys[@]}"; do ps[$k]=-; done
    ps[schema]=1 ps[port]=$port ps[resource_id]=$1 ps[publish]=no ps[protection]=clear
    persist_save || die "persistent_create_failed"
}
load_publication() {
    record_read "$directory/publication" pub "${ukeys[@]}" || return 1
    [[ ${pub[port]} == "$port" && ${pub[boot]} == "$boot" && ${pub[epoch]} == "$epoch" ]] &&
        valid_id "${pub[resource_id]}" && valid_id "${pub[publication]}" && valid_mode "${pub[mode]}" &&
        valid_image_path "${pub[image]}" && valid_name "${pub[export]}" && valid_number "${pub[dev]}" &&
        [[ ${pub[ino]} =~ ^[0-9]+$ && ( ${pub[gate]} == closed || ${pub[gate]} == open ) ]]
}
load_owner() {
    record_read "$directory/ownership" own "${okeys[@]}" || return 1
    [[ ${own[port]} == "$port" && ${own[boot]} == "$boot" && ${own[epoch]} == "$epoch" ]] && valid_id "${own[resource_id]}" && valid_mode "${own[mode]}" || return 1
    [[ ${own[publication]} == - ]] || valid_id "${own[publication]}" || return 1
    case ${own[kind]} in
        idle) [[ ${own[session]} == - && ${own[invocation]} == - && ${own[pid]} == - && ${own[start]} == - && ${own[acquired]} == 0 && ${own[deadline]} == 0 ]] ;;
        reserved) [[ ${own[mode]} == managed && ${own[publication]} != - && ${own[invocation]} == - && ${own[pid]} == - && ${own[start]} == - && ${own[acquired]} == 0 ]] && valid_id "${own[session]}" && valid_number "${own[deadline]}" && (( own[deadline] > 0 )) ;;
        occupied) valid_id "${own[publication]}" && valid_id "${own[invocation]}" && valid_number "${own[pid]}" && (( own[pid] > 0 )) && valid_number "${own[start]}" && valid_number "${own[acquired]}" && [[ ${own[deadline]} == 0 ]] &&
            { if [[ ${own[mode]} == managed ]]; then valid_id "${own[session]}"; else [[ ${own[session]} == - ]]; fi; } ;;
        *) return 1 ;;
    esac
}
owner_save() { record_save "$directory/ownership" own "${okeys[@]}" || die "ownership_save_failed"; }
owner_idle() {
    own=([schema]=1 [port]="$port" [resource_id]="$1" [boot]="$boot" [epoch]="$epoch" [publication]="$2" [mode]="$3" [kind]=idle [session]=- [invocation]=- [pid]=- [start]=- [acquired]=0 [deadline]=0)
    owner_save
}
publication_save() { record_save "$directory/publication" pub "${ukeys[@]}" || die "publication_save_failed"; }
load_authority() {
    load_publication && load_persistent && load_owner &&
        [[ ${pub[resource_id]} == "${ps[resource_id]}" && ${pub[resource_id]} == "${own[resource_id]}" &&
           ${pub[publication]} == "${own[publication]}" && ${pub[mode]} == "${own[mode]}" ]]
}
published_gate() {
    load_authority && [[ ${pub[gate]} == open && ${ps[publish]} == yes ]] && ! exists "$directory/transition" &&
        image_identity "${pub[image]}" && [[ $image_dev == "${pub[dev]}" && $image_ino == "${pub[ino]}" ]] &&
        socket_up
}
# A status read never creates files, expires a transaction, or contacts unrelated images.
available_current() {
    [[ -z $current ]] || [[ ( ${state[phase]} == finished || ${state[phase]} == released ) && ${state[handoff]} == done ]]
}
unit_view() {
    local data line
    unit_active=unknown unit_sub=unknown unit_main=unknown unit_control=unknown unit_job=unknown unit_invocation=
    data=$("$systemctl" show --no-pager -p ActiveState -p SubState -p MainPID -p ControlPID -p Job -p InvocationID "$1") || return 1
    while IFS= read -r line; do
        case $line in
            ActiveState=*) unit_active=${line#*=} ;;
            SubState=*) unit_sub=${line#*=} ;;
            MainPID=*) unit_main=${line#*=} ;;
            ControlPID=*) unit_control=${line#*=} ;;
            Job=*) unit_job=${line#*=} ;;
            InvocationID=*) unit_invocation=${line#*=} ;;
        esac
    done <<< "$data"
    [[ $unit_active != unknown ]]
}
no_job() { [[ -z $unit_job || $unit_job == 0 ]]; }
service_quiet() {
    unit_view "nbd-export@$port.service" && [[ ( $unit_active == inactive || $unit_active == failed ) && $unit_main == 0 && $unit_control == 0 ]] && no_job
}
socket_down() { unit_view "nbd-export@$port.socket" && [[ $unit_active == inactive || $unit_active == failed ]] && no_job; }
socket_up() { unit_view "nbd-export@$port.socket" && [[ $unit_active == active && ( $unit_sub == listening || $unit_sub == running ) ]]; }
check_static() {
    load_persistent && load_owner && [[ ${ps[resource_id]} == "${ids[$port]}" && ${own[resource_id]} == "${ids[$port]}" &&
        ${ps[publish]} == no && ${ps[protection]} == clear && ${own[kind]} == idle && ${own[publication]} == - ]] &&
        ! exists "$directory/publication" && ! exists "$directory/transition" && socket_down && service_quiet || die "not_static"
    load_current
    available_current || die "unfinished_lifecycle"
    # A visible No after a failed directory fsync is not yet a durable No.
    sync -- "$persistent/$port.state" && sync -- "$persistent" || die "static_sync_failed"
}
parse_candidate() {
    candidate_image= candidate_export= candidate_mode=
    while (( $# )); do
        (( $# >= 2 )) || die "invalid_arguments"
        case $1 in
            --image) [[ -z $candidate_image ]] || die "duplicate_argument"; candidate_image=$2 ;;
            --export) [[ -z $candidate_export ]] || die "duplicate_argument"; candidate_export=$2 ;;
            --mode) [[ -z $candidate_mode ]] || die "duplicate_argument"; candidate_mode=$2 ;;
            *) die "invalid_arguments" ;;
        esac
        shift 2
    done
}
manage_definition() {
    local action=$1
    shift
    require_epoch; lock_global; load_config
    case $action in
        add)
            [[ ! ${ids[$port]+set} && ! -e $persistent/$port.state && ! -L $persistent/$port.state ]] || die "resource_exists_or_residual"
            ensure_lock; lock_resource
            socket_down && service_quiet && ! exists "$directory/publication" && ! exists "$directory/ownership" && ! exists "$directory/current" && ! exists "$directory/transition" || die "residual_runtime"
            parse_candidate "$@"; check_candidate "$candidate_image" "$candidate_export" "$candidate_mode"
            uuid || die "uuid_failed"; ids[$port]=$generated
            images[$port]=$candidate_image exports[$port]=$candidate_export modes[$port]=$candidate_mode
            new_persistent "${ids[$port]}"
            write_config || die "registry_commit_failed"
            owner_idle "${ids[$port]}" - "${modes[$port]}" ;;
        modify)
            [[ ${ids[$port]+set} ]] || die "unknown_resource"
            lock_resource; check_static
            parse_candidate "$@"
            candidate_image=${candidate_image:-${images[$port]}} candidate_export=${candidate_export:-${exports[$port]}} candidate_mode=${candidate_mode:-${modes[$port]}}
            check_candidate "$candidate_image" "$candidate_export" "$candidate_mode"
            images[$port]=$candidate_image exports[$port]=$candidate_export modes[$port]=$candidate_mode
            write_config || die "registry_commit_failed"
            # Unpublished idle ownership has no effective mode; rebind it only at Publish. ;;
            ;;
        remove)
            (( $# == 0 )) || die "invalid_arguments"
            [[ ${ids[$port]+set} ]] || die "unknown_resource"
            lock_resource; check_static
            unset 'ids[$port]' 'images[$port]' 'exports[$port]' 'modes[$port]'
            write_config || die "registry_commit_failed"
            durable_remove "$persistent/$port.state" || die "persistent_retire_failed"
            rm -f -- "$directory/ownership" "$directory/current" || die "runtime_retire_failed" ;;
    esac
    log "event=$action"
}
publish_locked() {
    # G held, R held; may temporarily release R around native manager calls.
    load_persistent && load_owner &&
        [[ ${ps[resource_id]} == "${ids[$port]}" && ${own[resource_id]} == "${ids[$port]}" ]] || die "identity_mismatch"
    if exists "$directory/publication"; then
        if published_gate; then return 0; fi
        # An interrupted publication remains closed. R01 does not recover it.
        die "publication_incomplete"
    fi
    [[ ${ps[protection]} == clear && ${own[kind]} == idle && ${own[publication]} == - ]] &&
        ! exists "$directory/transition" && service_quiet && socket_down || die "not_publishable"
    load_current; available_current || die "unfinished_lifecycle"
    check_candidate "${images[$port]}" "${exports[$port]}" "${modes[$port]}"
    sync -- "$config" && sync -- "$(dirname -- "$config")" || die "registry_sync_failed"
    uuid || die "uuid_failed"
    pub=([schema]=1 [port]="$port" [resource_id]="${ids[$port]}" [boot]="$boot" [epoch]="$epoch" [publication]="$generated" [mode]="${modes[$port]}" [image]="${images[$port]}" [export]="${exports[$port]}" [dev]="$image_dev" [ino]="$image_ino" [gate]=closed)
    publication_save
    owner_idle "${pub[resource_id]}" "${pub[publication]}" "${pub[mode]}"
    local expected=${pub[publication]}
    unlock_resource
    "$systemctl" start "nbd-export@$port.socket" || die "socket_start_failed"
    lock_resource
    load_authority && [[ ${pub[publication]} == "$expected" && ${pub[gate]} == closed && ${own[kind]} == idle && ${ps[protection]} == clear ]] && socket_up &&
        image_identity "${pub[image]}" && [[ $image_dev == "${pub[dev]}" && $image_ino == "${pub[ino]}" ]] || die "publish_recheck_failed"
    ps[publish]=yes
    persist_save || die "publish_commit_failed"
    pub[gate]=open
    publication_save
    log "event=publish resource_id=${pub[resource_id]} publication=${pub[publication]} mode=${pub[mode]}"
}
unpublish_locked() {
    load_persistent && load_owner && [[ ${ps[resource_id]} == "${ids[$port]}" && ${own[resource_id]} == "${ids[$port]}" ]] || die "identity_mismatch"
    load_current
    tick; expire
    load_persistent && load_owner || die "state_unreadable"
    [[ ${ps[protection]} == clear && ${own[kind]} == idle ]] && available_current && ! exists "$directory/transition" || die "resource_in_use"
    if ! exists "$directory/publication"; then
        [[ ${own[publication]} == - ]] && service_quiet && socket_down || die "publication_unknown"
        ps[publish]=no; persist_save || die "unpublish_commit_failed"; return
    fi
    load_authority || die "publication_unknown"
    pub[gate]=closed; publication_save
    local expected=${pub[publication]}
    unlock_resource
    "$systemctl" stop "nbd-export@$port.socket" || die "socket_stop_failed"
    lock_resource
    load_authority && [[ ${pub[publication]} == "$expected" && ${pub[gate]} == closed && ${own[kind]} == idle && ${ps[protection]} == clear ]] && socket_down && service_quiet || die "unpublish_recheck_failed"
    # Durable No must precede retirement of closed runtime authority.
    ps[publish]=no; persist_save || die "unpublish_commit_failed"
    rm -- "$directory/publication" || die "publication_retire_failed"
    owner_idle "${ids[$port]}" - "${modes[$port]}"
    log "event=unpublish"
}
manage_publication() {
    require_epoch; lock_global; load_config
    [[ ${ids[$port]+set} ]] || die "unknown_resource"
    lock_resource
    case $1 in publish) publish_locked ;; unpublish) unpublish_locked ;; esac
}
initialize() {
    # New clean environment only. Never regenerate an epoch over existing runtime facts.
    [[ $EUID == 0 ]] || die "root_required"
    valid_id "${INVOCATION_ID:-}" || die "initialize_requires_service_invocation"
    make_dir "$runtime" || die "unsafe_runtime"
    if ! exists "$runtime/registry.lock"; then (set -o noclobber; : > "$runtime/registry.lock") || die "lock_create_failed"; fi
    lock_global
    if exists "$runtime/boot"; then
        require_epoch
        log "event=initialize_existing"
        return
    fi
    local d
    for d in "$runtime"/port-*; do ! exists "$d" || die "runtime_epoch_missing"; done
    load_config
    if ! exists "$persistent"; then
        (( ${#ids[@]} == 0 )) || die "persistent_directory_missing"
        make_dir "$(dirname -- "$persistent")" && make_dir "$persistent" || die "persistent_directory_failed"
        sync -- "$persistent" && sync -- "$(dirname -- "$persistent")" && sync -- "$(dirname -- "$(dirname -- "$persistent")")" || die "persistent_directory_sync_failed"
    fi
    safe_dir "$persistent" || die "unsafe_persistent"
    kernel_boot && uuid || die "epoch_create_failed"
    boot=$kernel_id epoch=$generated
    epochrec=([schema]=1 [boot]="$boot" [epoch]="$epoch")
    directory=$runtime
    record_save "$runtime/boot" epochrec "${ekeys[@]}" || die "epoch_save_failed"
    local failures=0
    for port in "${!ids[@]}"; do
        if ! (
            ensure_lock; lock_resource
            load_persistent && [[ ${ps[resource_id]} == "${ids[$port]}" ]] && socket_down && service_quiet || die "initialize_resource_unknown"
            owner_idle "${ids[$port]}" - "${modes[$port]}"
            if [[ ${ps[protection]} != clear ]]; then log "event=legacy_protection protection=${ps[protection]}"; exit 0; fi
            if [[ ${ps[publish]} == yes ]]; then publish_locked; fi
        ); then failures=1; log "event=initialize_resource_failed"; fi
    done
    return "$failures"
}
hold_current() {
    load_authority && [[ ${ps[protection]} == clear && ${ps[publish]} == yes && ${own[kind]} == idle ]] || die "hold_not_clear"
    ps[protection]=held ps[protect_boot]=$boot ps[protect_epoch]=$epoch ps[protect_publication]=${pub[publication]}
    ps[protect_session]=${state[session]} ps[protect_image]=${pub[image]} ps[protect_dev]=${pub[dev]} ps[protect_ino]=${pub[ino]} ps[protect_reason]=-
    persist_save || die "hold_commit_failed"
    own[kind]=reserved own[session]=${state[session]} own[deadline]=${state[deadline]}
    owner_save
}
protection_matches() {
    [[ ${ps[resource_id]} == "${state[resource_id]}" && ${ps[protect_boot]} == "${state[boot]}" &&
       ${ps[protect_epoch]} == "${state[epoch]}" && ${ps[protect_publication]} == "${state[publication]}" && ${ps[protect_session]} == "${state[session]}" ]]
}
block_current() {
    load_persistent && protection_matches && [[ ${ps[protection]} == held || ${ps[protection]} == blocked ]] || die "block_owner_unknown"
    ps[protection]=blocked ps[protect_reason]=${state[reason]}
    persist_save || die "block_commit_failed"
}
owner_matches_session() {
    [[ ${own[resource_id]} == "${state[resource_id]}" && ${own[boot]} == "${state[boot]}" && ${own[epoch]} == "${state[epoch]}" &&
        ${own[publication]} == "${state[publication]}" && ${own[mode]} == managed ]]
}
# Common durable Clear/receipt boundary; caller has proved legitimate release.
# No changes to the normal/not_started evidence or handoff rules.
commit_clear() {
    local kind=$1 b=$2 e=$3 publication=$4 sid=$5 run=$6 k
    if [[ ${ps[protection]} == clear ]]; then
        [[ ${ps[receipt_kind]} == "$kind" && ${ps[receipt_boot]} == "$b" && ${ps[receipt_epoch]} == "$e" &&
           ${ps[receipt_publication]} == "$publication" && ${ps[receipt_session]} == "$sid" && ${ps[receipt_run]} == "$run" ]] || die "clear_receipt_mismatch"
        sync -- "$persistent/$port.state" && sync -- "$persistent" || die "clear_sync_failed"
    else
        case $kind:${ps[protection]} in
            normal:held|not_started:held|manual:blocked|legacy_unlock:held|legacy_unlock:blocked) ;;
            *) die "clear_protection_mismatch" ;;
        esac
        [[ ${ps[protect_boot]} == "$b" && ${ps[protect_epoch]} == "$e" &&
           ${ps[protect_publication]} == "$publication" && ${ps[protect_session]} == "$sid" ]] || die "clear_protection_mismatch"
        ps[protection]=clear ps[receipt_kind]=$kind ps[receipt_boot]=$b ps[receipt_epoch]=$e
        ps[receipt_publication]=$publication ps[receipt_session]=$sid ps[receipt_run]=$run
        for k in protect_boot protect_epoch protect_publication protect_session protect_image protect_dev protect_ino protect_reason; do ps[$k]=-; done
        persist_save || die "clear_commit_failed"
    fi
}

# R11 passive native boundary. The administrator still isolates external
# clients/writers; these snapshots are not TCP Session authentication.
unlock_native_quiet() {
    local published=$1 data group=unknown kill=unknown force=unknown row
    service_quiet || return 1
    data=$("$systemctl" show --all --no-pager -p ControlGroup -p KillMode -p SendSIGKILL "nbd-export@$port.service") || return 1
    while IFS= read -r row; do
        case $row in
            ControlGroup=*) group=${row#*=} ;;
            KillMode=*) kill=${row#*=} ;;
            SendSIGKILL=*) force=${row#*=} ;;
        esac
    done <<< "$data"
    [[ $kill == control-group && $force == yes && $group != unknown ]] || return 1
    # A realized cgroup must be empty recursively. A removed cgroup is
    # acceptable only on a readable unified hierarchy, not on an unknown one.
    if [[ -n $group ]]; then
        [[ $group == /*/nbd-export@$port.service && $group != *'/../'* && $group != *'/./'* &&
           $(stat -fc %T /sys/fs/cgroup) == cgroup2fs && -r /sys/fs/cgroup/cgroup.events ]] || return 1
        if [[ -d /sys/fs/cgroup$group ]]; then
            grep -Fxq 'populated 0' "/sys/fs/cgroup$group/cgroup.events" || return 1
        else
            [[ ! -e /sys/fs/cgroup$group ]] || return 1
        fi
    fi
    if [[ $published == yes ]]; then
        unit_view "nbd-export@$port.socket" && [[ $unit_active == active && $unit_sub == listening ]] && no_job || return 1
        data=$("$systemctl" show --all --no-pager -p Accept -p FlushPending "nbd-export@$port.socket") || return 1
        grep -Fxq Accept=no <<< "$data" && grep -Fxq FlushPending=yes <<< "$data" || return 1
    else
        socket_down || return 1
    fi
    # ss is read-only. Only the configured IPv4 listener with empty accept
    # queue is allowed; TIME-WAIT does not own a live application socket.
    # Other TCP states (including pending SYN/FIN) are conservatively refused.
    data=$(ss -H -ant "sport = :$port") || return 1
    awk -v pub="$published" -v p="0.0.0.0:$port" '
        $1=="LISTEN" {n++; if($2!="0"||$4!=p) bad=1; next}
        $1=="TIME-WAIT" {next}
        NF {bad=1}
        END {exit(bad || n!=(pub=="yes"?1:0))}
    ' <<< "$data" || return 1
    service_quiet || return 1
    if [[ $published == yes ]]; then
        unit_view "nbd-export@$port.socket" && [[ $unit_active == active && $unit_sub == listening ]] && no_job
    else socket_down; fi
}

unlock_original_gone() {
    local pid=$1 start=$2
    [[ -r /proc/self/stat ]] || return 1
    if read_process "$pid" 2>/dev/null; then
        [[ $process_start != "$start" || $process_state == Z || $process_state == X ]]
    else
        [[ ! -e /proc/$pid ]]
    fi
}

# Immutable, minimal manual review record. This is historical evidence, NOT
# an additional protection state or permission to acquire a resource.
readonly unlock_keys=(schema port resource_id protect_boot protect_epoch protect_publication protect_session protection protect_reason protect_image protect_dev protect_ino audit_boot audit_epoch uid time basis run pid start result code status released)
unlock_read_audit() {
    safe_dir "$auditdir" && record_read "$auditpath" audit "${unlock_keys[@]}" || return 1
    [[ ${audit[port]} == "$port" && ${audit[resource_id]} == "${ps[resource_id]}" &&
       ${audit[protect_boot]} == "$b" && ${audit[protect_epoch]} == "$e" &&
       ${audit[protect_publication]} == "$p" && ${audit[protect_session]} == "$sid" &&
       ${audit[audit_boot]} == "$boot" && ${audit[audit_epoch]} == "$epoch" &&
       ${audit[uid]} == 0 ]] && valid_number "${audit[time]}" &&
        valid_image_path "${audit[protect_image]}" && valid_number "${audit[protect_dev]}" && [[ ${audit[protect_ino]} =~ ^[0-9]+$ ]] || return 1
    case ${audit[protection]} in
        held) [[ ${audit[protect_reason]} == - ]] ;;
        blocked) valid_code "${audit[protect_reason]}" && [[ ${audit[protect_reason]} != - ]] ;;
        *) return 1 ;;
    esac
}
unlock_save_audit() {
    local k payload
    if exists "$auditpath"; then
        unlock_read_audit || die "unlock_audit_unknown"
        for k in "${unlock_keys[@]}"; do
            [[ $k == time || ${audit[$k]} == "${review[$k]}" ]] || die "unlock_audit_mismatch"
        done
        sync -- "$auditpath" && sync -- "$auditdir" && sync -- "$persistent" || die "unlock_audit_sync_failed"
    else
        make_dir "$auditdir" && sync -- "$persistent" || die "unlock_audit_directory_failed"
        review[time]=$(date +%s) || die "unlock_audit_time_failed"
        valid_number "${review[time]}" || die "unlock_audit_time_invalid"
        payload=$(record_lines review "${unlock_keys[@]}") || die "unlock_audit_invalid"
        durable_replace "$auditpath" "$payload" || die "unlock_audit_commit_failed"
    fi
}
clear_current() {
    local kind=$1
    load_persistent && load_owner && owner_matches_session && [[ ${own[kind]} == idle && ${ps[resource_id]} == "${state[resource_id]}" ]] || die "clear_owner_unknown"
    case $kind in
        normal)
            [[ ${state[phase]} == finished && ${state[result]} == normal && ${state[released]} == yes ]] &&
                load_native_record "${state[run]}" &&
                [[ ${runrec[resource_id]} == "${state[resource_id]}" && ${runrec[publication]} == "${state[publication]}" &&
                   ${runrec[session]} == "${state[session]}" && ${runrec[released]} == yes && ${runrec[result]} == success &&
                   ${runrec[code]} == exited && ${runrec[status]} == 0 ]] || die "clear_native_evidence_missing" ;;
        not_started)
            [[ ${state[phase]} == released && ${state[result]} == not_started && ${state[run]} == - &&
               ${state[pid]} == - && ${state[start]} == - ]] || die "clear_reservation_evidence_missing" ;;
        *) die "clear_kind_unsupported" ;;
    esac
    commit_clear "$kind" "${state[boot]}" "${state[epoch]}" "${state[publication]}" "${state[session]}" "${state[run]}"
    state[handoff]=done
    save_state
    log "event=protection_handoff session=${state[session]} run=${state[run]} kind=$kind"
}
reservation_owner_matches() {
    load_owner && owner_matches_session && [[ ${own[kind]} == reserved && ${own[session]} == "${state[session]}" && ${own[deadline]} == "${state[deadline]}" ]]
}
acquire_native_record() {
    local mode=$1 sid=$2
    read_process "$$" || die "process_identity_unavailable"
    ! exists "$directory/runs/$INVOCATION_ID.state" || die "invocation_used"
    runrec=([schema]=1 [port]="$port" [resource_id]="${pub[resource_id]}" [boot]="$boot" [epoch]="$epoch" [publication]="${pub[publication]}" [mode]="$mode" [session]="$sid" [invocation]="$INVOCATION_ID" [pid]="$$" [start]="$process_start" [acquired]="$now" [image]="${pub[image]}" [dev]="${pub[dev]}" [ino]="${pub[ino]}" [result]=- [code]=- [status]=- [released]=no [ended]=0)
    # Store occupation before the native record. If the second write fails,
    # occupation remains a conservative block and QEMU is not executed.
    own[kind]=occupied own[session]=$sid own[invocation]=$INVOCATION_ID own[pid]=$$ own[start]=$process_start own[acquired]=$now own[deadline]=0
    owner_save
    record_save "$directory/runs/$INVOCATION_ID.state" runrec "${rkeys[@]}" || die "run_save_failed"
}
load_native_record() {
    record_read "$directory/runs/$1.state" runrec "${rkeys[@]}" &&
        [[ ${runrec[invocation]} == "$1" && ${runrec[port]} == "$port" && ${runrec[boot]} == "$boot" && ${runrec[epoch]} == "$epoch" ]] &&
        valid_id "${runrec[resource_id]}" && valid_id "${runrec[publication]}" && valid_mode "${runrec[mode]}" &&
        valid_number "${runrec[pid]}" && (( runrec[pid] > 0 )) && valid_number "${runrec[start]}" && valid_number "${runrec[acquired]}" && valid_number "${runrec[ended]}" &&
        valid_image_path "${runrec[image]}" && valid_number "${runrec[dev]}" && [[ ${runrec[ino]} =~ ^[0-9]+$ && ( ${runrec[released]} == yes || ${runrec[released]} == no ) ]] &&
        { if [[ ${runrec[mode]} == managed ]]; then valid_id "${runrec[session]}"; else [[ ${runrec[session]} == - ]]; fi; }
}
# Trust the controlled systemd service/foreground exec QEMU boundary.
# R01 releases only the normal path; uncertain/abnormal exits retain ownership.
native_release_confirmed() {
    [[ ${runrec[result]} == success && ${runrec[code]} == exited && ${runrec[status]} == 0 ]] || return 1
    unit_view "nbd-export@$port.service" &&
        [[ $unit_invocation == "${runrec[invocation]}" && $unit_active == deactivating &&
           $unit_sub == stop-post && $unit_main == 0 && $unit_control == "$$" ]] || return 1
    local pid=${runrec[pid]}
    # Confirm the original PID/start identity is gone, not just the PID number.
    [[ -r /proc/self/stat ]] || return 1
    if read_process "$pid" 2>/dev/null; then
        [[ $process_start != "${runrec[start]}" || $process_state == Z || $process_state == X ]]
    else
        [[ ! -e /proc/$pid ]]
    fi
}
save_native_exit() {
    local k
    [[ ${runrec[result]} == - ]] || return 1
    runrec[result]=${SERVICE_RESULT:-unknown} runrec[code]=${EXIT_CODE:-unknown} runrec[status]=${EXIT_STATUS:-unknown}
    for k in result code status; do valid_code "${runrec[$k]}" || runrec[$k]=unknown; done
    runrec[ended]=$now
    if native_release_confirmed; then runrec[released]=yes; fi
    record_save "$directory/runs/${runrec[invocation]}.state" runrec "${rkeys[@]}" || die "native_exit_save_failed"
    log "event=native_finish mode=${runrec[mode]} invocation=${runrec[invocation]} result=${runrec[result]} code=${runrec[code]} status=${runrec[status]} released=${runrec[released]}"
    if load_owner && [[ ${own[kind]} == occupied && ${own[resource_id]} == "${runrec[resource_id]}" && ${own[publication]} == "${runrec[publication]}" &&
        ${own[invocation]} == "${runrec[invocation]}" && ${own[pid]} == "${runrec[pid]}" && ${own[start]} == "${runrec[start]}" && ${own[session]} == "${runrec[session]}" &&
        ${runrec[released]} == yes ]]; then
        owner_idle "${runrec[resource_id]}" "${runrec[publication]}" "${runrec[mode]}"
    fi
}
status_resource() {
    # Read-only local status, also used by the legacy control status request.
    local reason=unknown
    if load_persistent && load_owner && [[ ${ps[resource_id]} == "${own[resource_id]}" ]]; then
        reason=not_published
        if [[ ${ps[protection]} != clear ]]; then reason=${ps[protection]}; fi
        if exists "$directory/publication"; then
            if load_authority && [[ ${ps[publish]} == yes && ${pub[gate]} == open ]] && socket_up &&
                ! exists "$directory/transition"; then
                if [[ ${own[kind]} == idle && ${ps[protection]} == clear ]] && available_current && service_quiet &&
                    image_identity "${pub[image]}" && [[ $image_dev == "${pub[dev]}" && $image_ino == "${pub[ino]}" ]]; then
                    reason=-
                elif [[ -n $current && ${state[phase]} =~ ^(reserved|active|closing|ready|blocked)$ ]]; then reason=${state[phase]}
                elif [[ ${own[kind]} != idle ]]; then reason=${own[kind]}
                elif [[ ${ps[protection]} == clear ]]; then reason=unknown; fi
            else reason=unknown; fi
        elif [[ ${ps[publish]} == yes && ${ps[protection]} == clear ]]; then reason=unknown; fi
    fi
    status_reason=$reason
}
show_resource() {
    require_epoch
    lock_resource read
    load_current
    status_resource
    local view_resource=${ps[resource_id]:--} view_publish=${ps[publish]:-unknown}
    local view_protection=${ps[protection]:-unknown} view_owner=${own[kind]:-unknown} view_gate=${pub[gate]:-unknown}
    local view_reason=$status_reason view_mode=${pub[mode]:-${own[mode]:-unknown}}
    local view_phase=${state[phase]:--} view_session=${state[session]:--} view_run=${state[run]:--}
    observation_path=
    observer_snapshot || :
    unlock_resource
    observer_view
    printf 'port=%s resource_id=%s publish=%s protection=%s ownership=%s gate=%s status=%s reason=%s mode=%s phase=%s session=%s run=%s observation=%s\n' \
        "$port" "$view_resource" "$view_publish" "$view_protection" "$view_owner" "$view_gate" \
        "$([[ $view_reason == - ]] && printf available || printf unavailable)" "$view_reason" \
        "$view_mode" "$view_phase" "$view_session" "$view_run" "$observation_status"
}
# Only an empty, trusted runtime shell can be ignored. Keep all residual
# authority and history visible; an unreadable directory is not empty.
empty_runtime_shell() (
    local d=$1
    safe_dir "$d" && safe_file "$d/lock" && safe_dir "$d/runs" &&
        [[ -r $d && -x $d && -r $d/runs && -x $d/runs ]] || exit 1
    shopt -s nullglob dotglob
    local -a entries=("$d"/*) runs=("$d/runs"/*)
    [[ ${#entries[@]} == 2 && ${#runs[@]} == 0 ]]
)
list_resources() {
    require_epoch; load_config
    local p d
    local -A all=()
    for p in "${!ids[@]}"; do all[$p]=1; done
    for d in "$runtime"/port-* "$persistent"/*.state; do
        exists "$d" || continue
        p=${d##*/}; p=${p#port-}; p=${p%.state}
        if valid_port "$p"; then
            # A normal retired or failed-add empty runtime shell owns no resource.
            # Never hide persistent/current/publication/ownership or history.
            if [[ ! ${ids[$p]+set} ]] && ! exists "$persistent/$p.state" &&
                [[ $d == "$runtime/port-$p" ]] && empty_runtime_shell "$d"; then
                continue
            fi
            all[$p]=1
        fi
    done
    for port in "${!all[@]}"; do
        (show_resource) || printf 'port=%s status=unavailable reason=unknown\n' "$port"
    done
}
