# shellcheck shell=bash
# Optional Observer. Owns only its own configuration and per-Run observations.
observer_config=${NBD_OBSERVER_CONFIG:-/etc/nbd-observer.d}
observer_runtime=${NBD_OBSERVER_RUNTIME:-/run/nbd-observer}
readonly heartbeat_gap_window=3000
readonly hconfig_keys=(schema port resource_id observe)
readonly hkeys=(schema port resource_id boot epoch publication session run expectation start_cs last_cs gap last_source)
declare -A hc=() observation=()

observer_expectation() {
    expectation=unknown
    if ! exists "$observer_config"; then
        # No installation is Disabled, but an already established record
        # for this Run is evidence that the expectation has become unknown.
        if ! exists "$observation_path" && ! exists "$observation_path.lock"; then expectation=no; fi
        return
    fi
    safe_dir "$observer_config" || return 0
    record_read "$observer_config/$port.conf" hc "${hconfig_keys[@]}" || return 0
    [[ ${hc[port]} == "$port" && ${hc[resource_id]} == "${state[resource_id]}" &&
       ( ${hc[observe]} == yes || ${hc[observe]} == no ) ]] || return 0
    expectation=${hc[observe]}
}

# Called under shared R only to read coherent core facts. No H or observer I/O.
observer_snapshot() {
    [[ -n $current && ${state[phase]} == active ]] || return 1
    load_authority && owner_matches_session && protection_matches &&
        [[ ${pub[mode]} == managed && ${pub[gate]} == open && ${ps[publish]} == yes &&
           ${ps[protection]} == held && ${own[kind]} == occupied &&
           ${own[session]} == "$current" && ${own[invocation]} == "${state[run]}" &&
           ${own[pid]} == "${state[pid]}" && ${own[start]} == "${state[start]}" ]] &&
        load_native_record "${state[run]}" &&
        [[ ${runrec[mode]} == managed && ${runrec[resource_id]} == "${state[resource_id]}" &&
           ${runrec[publication]} == "${state[publication]}" && ${runrec[session]} == "$current" &&
           ${runrec[pid]} == "${state[pid]}" && ${runrec[start]} == "${state[start]}" &&
           ${runrec[acquired]} == "${own[acquired]}" && ${runrec[result]} == - &&
           ${runrec[released]} == no ]] || return 1
    observation_path=$observer_runtime/$port.${state[resource_id]}.$boot.$epoch.${state[publication]}.$current.${state[run]}.state
    observation_start=${runrec[acquired]}
}
observer_read() {
    record_read "$observation_path" observation "${hkeys[@]}" &&
        [[ ${observation[port]} == "$port" && ${observation[resource_id]} == "${state[resource_id]}" &&
           ${observation[boot]} == "$boot" && ${observation[epoch]} == "$epoch" &&
           ${observation[publication]} == "${state[publication]}" && ${observation[session]} == "$current" &&
           ${observation[run]} == "${state[run]}" && ${observation[start_cs]} == "$observation_start" &&
           ${observation[expectation]} == yes && ( ${observation[gap]} == yes || ${observation[gap]} == no ) ]] || return 1
    if [[ ${observation[last_cs]} == - ]]; then
        [[ ${observation[last_source]} == export ]]
    else
        valid_number "${observation[last_cs]}" &&
            (( observation[last_cs] >= observation_start && observation[last_cs] <= now )) &&
            [[ ${observation[last_source]} == heartbeat ]]
    fi
}
observer_log() {
    log "event=$1 session=$current run=${state[run]} resource_id=${state[resource_id]} publication=${state[publication]} ${2:-}"
}
# Snapshot is per Run; a late observer cannot write another Run's file.
# H is nonblocking and is never acquired with R held.
observer_sample() {
    local source=$1 wanted_session=${2:-} wanted_run=${3:-} hfd
    lock_resource snapshot || return "$?"
    load_current
    if [[ -z $current || ${state[phase]} != active ]]; then return 0; fi
    if [[ $source == heartbeat && ( $current != "$wanted_session" || ${state[run]} != "$wanted_run" ) ]]; then return 0; fi
    observer_snapshot || { log "event=observer_error reason=core_snapshot_unknown"; return 1; }
    unlock_resource
    observer_expectation
    if [[ $expectation == no ]]; then return 0; fi
    if [[ $expectation != yes ]]; then observer_log observer_error reason=expectation_unknown; return 0; fi
    make_dir "$observer_runtime" || return 1
    if ! exists "$observation_path.lock"; then
        (set -o noclobber; : > "$observation_path.lock") 2>/dev/null || :
    fi
    safe_file "$observation_path.lock" || return 1
    exec {hfd}<"$observation_path.lock"
    local rc=0
    flock -xn -E 75 "$hfd" || rc=$?
    if (( rc == 75 )); then return 0; fi
    if (( rc != 0 )); then observer_log observer_error "reason=lock_failed rc=$rc"; return 1; fi
    tick
    (( now >= observation_start )) || return 1
    if exists "$observation_path"; then
        observer_read || { observer_log observer_error reason=invalid_observation; return 1; }
    else
        observation=([schema]=1 [port]="$port" [resource_id]="${state[resource_id]}" [boot]="$boot" [epoch]="$epoch"
            [publication]="${state[publication]}" [session]="$current" [run]="${state[run]}" [expectation]=yes
            [start_cs]="$observation_start" [last_cs]=- [gap]=no [last_source]=export)
    fi
    local baseline=${observation[last_cs]} old_source=${observation[last_source]} gap_event=no recovery_event=no gap_elapsed=0
    [[ $baseline != - ]] || baseline=$observation_start
    if (( now - baseline >= heartbeat_gap_window )) && [[ ${observation[gap]} == no ]]; then
        observation[gap]=yes
        gap_event=yes gap_elapsed=$((now - baseline))
    fi
    if [[ $source == heartbeat ]]; then
        if [[ ${observation[gap]} == yes ]]; then recovery_event=yes; fi
        observation[last_cs]=$now observation[last_source]=heartbeat observation[gap]=no
    fi
    record_save "$observation_path" observation "${hkeys[@]}" || return 1
    if [[ $gap_event == yes ]]; then observer_log heartbeat_gap "elapsed_cs=$gap_elapsed last_source=$old_source"; fi
    if [[ $recovery_event == yes ]]; then observer_log heartbeat_recovered "elapsed_cs=$((now - baseline)) last_source=$old_source"; fi
}
# Read-only projection, called only after R is released. Never create records.
observer_view() {
    observation_status=not_applicable
    if [[ -z $current || ${state[phase]} != active ]]; then return 0; fi
    observation_status=unknown
    [[ ${observation_path:-} != "" ]] || return 0
    observer_expectation
    case $expectation in
        no) observation_status=disabled; return 0 ;;
        unknown) return 0 ;;
    esac
    tick
    (( now >= observation_start )) || return 0
    if ! exists "$observation_path"; then
        observation_status=awaiting
        # An unconfirmed overdue observation is unknown, not healthy.
        if (( now - observation_start >= heartbeat_gap_window )); then observation_status=unknown; fi
        return 0
    fi
    safe_dir "$observer_runtime" && observer_read || return 0
    if [[ ${observation[gap]} == yes ]]; then observation_status=gap
    elif [[ ${observation[last_cs]} == - ]]; then observation_status=awaiting
    elif (( now - observation[last_cs] < heartbeat_gap_window )); then observation_status=healthy
    fi
}
observer_scan() {
    require_epoch
    local path
    for path in "$runtime"/port-*; do
        [[ -d $path ]] || continue
        port=${path##*/}; port=${port#port-}
        valid_port "$port" || continue
        (observer_sample scan) || { local rc=$?; if (( rc != 75 )); then log "event=observer_sample_deferred rc=$rc"; fi; }
    done
    return 0
}
