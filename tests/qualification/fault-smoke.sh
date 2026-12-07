#!/bin/bash
# R06 deterministic partial-commit matrix. No real systemd, NBD, sockets or production files.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID == 0 ]] || { echo 'root only in isolated CI'; exit 2; }
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
srv=$repo/server/usr/local/libexec/nbd-server
root=$(mktemp -d /tmp/nbd-m2-fixture.XXXXXXXX)
trap 'echo "fixture evidence: $root (temporary CI runner)"' EXIT
export REAL_SYNC=$(command -v sync)
export REAL_MV=$(command -v mv)
export REAL_RM=$(command -v rm)
sid=11111111111111111111111111111111
sid2=22222222222222222222222222222222
run=33333333333333333333333333333333
setup() {
    tmp=$root/$1; mkdir -m 700 "$tmp" "$tmp/bin" "$tmp/manager"
    export NBD_SERVER_CONFIG=$tmp/config NBD_SERVER_RUNTIME=$tmp/runtime NBD_SERVER_PERSISTENT=$tmp/persistent/resources
    export NBD_SERVER_SYSTEMCTL=$tmp/systemctl NBD_OBSERVER_CONFIG=$tmp/obs NBD_OBSERVER_RUNTIME=$tmp/observation
    : > "$tmp/config"; : > "$tmp/image"
    cat > "$tmp/systemctl" <<'MOCK'
#!/bin/bash
set -euo pipefail
u=${!#}
case $1 in
    start) touch "$0.$u" ;;
    stop) rm -f -- "$0.$u" ;;
    show)
        if [[ -e $0.$u ]]; then printf 'ActiveState=active\nSubState=listening\n'
        else printf 'ActiveState=inactive\nSubState=dead\n'; fi
        printf 'MainPID=%s\nControlPID=0\nJob=%s\nInvocationID=\n' "${MOCK_MAIN:-0}" "${MOCK_JOB:-0}"
        printf 'ControlGroup=%s\nKillMode=%s\nSendSIGKILL=yes\nAccept=no\nFlushPending=%s\n' "${MOCK_CGROUP:-}" "${MOCK_KILL:-control-group}" "${MOCK_FLUSH:-yes}" ;;
    *) exit 1 ;;
esac
MOCK
    cat > "$tmp/bin/ss" <<'SS'
#!/bin/bash
set -euo pipefail
[[ $* == '-H -ant sport = :10921' ]]
[[ ${MOCK_SS_FAIL:-0} == 0 ]] || exit 1
if [[ -e $NBD_SERVER_SYSTEMCTL.nbd-export@10921.socket ]]; then
    printf 'LISTEN %s 4096 0.0.0.0:10921 0.0.0.0:*\n' "${MOCK_QUEUE:-0}"
fi
if [[ ${MOCK_TCP:-0} == 1 ]]; then printf 'ESTAB 0 0 127.0.0.1:10921 127.0.0.1:41111\n'; fi
SS
    cat > "$tmp/bin/sync" <<'SYNC'
#!/bin/bash
set -euo pipefail
case $FAULT_KIND in
    file) [[ ${!#} != "$FAULT_PARENT"/.nbd.* ]] || { echo 'INJECT sync file' >&2; exit 1; } ;;
    dir) [[ ${!#} != "$FAULT_PARENT" ]] || { echo 'INJECT sync dir' >&2; exit 1; } ;;
    clear_dir) if [[ ${!#} == "$FAULT_PARENT" ]] && grep -qx protection=clear "$FAULT_PARENT/10921.state"; then echo 'INJECT clear directory sync' >&2; exit 1; fi ;;
    removed_dir) if [[ ${!#} == "$FAULT_PARENT" && ! -e "$FAULT_PARENT/10921.state" ]]; then echo 'INJECT sync dir after retirement' >&2; exit 1; fi ;;
esac
exec "$REAL_SYNC" "$@"
SYNC
    cat > "$tmp/bin/mv" <<'MV'
#!/bin/bash
set -euo pipefail
target=${!#}
if [[ ${FAULT_KIND:-} == mv_target && $target == "$FAULT_PARENT" ]]; then
    echo 'INJECT mv target' >&2; exit 1
fi
if [[ ${FAULT_KIND:-} == mv_done && $target == "$FAULT_PARENT" ]]; then
    args=("$@"); src=${args[${#args[@]}-2]}
    if [[ $(tail -n 1 "$src") == done ]]; then echo 'INJECT mv handoff done' >&2; exit 1; fi
fi
exec "$REAL_MV" "$@"
MV
    cat > "$tmp/bin/rm" <<'RM'
#!/bin/bash
set -euo pipefail
if [[ ${FAULT_KIND:-} == rm_target && ${!#} == "$FAULT_PARENT" ]]; then
    echo 'INJECT rm target' >&2; exit 1
fi
exec "$REAL_RM" "$@"
RM
    chmod 700 "$tmp/systemctl" "$tmp/bin/"*
    INVOCATION_ID=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "$srv" initialize
    p=$NBD_SERVER_PERSISTENT/10921.state; d=$NBD_SERVER_RUNTIME/port-10921
}
add() { "$srv" add 10921 --image "$tmp/image" --export MAN --mode managed; }
ctl() { printf '1 %s\n' "$*" | "$srv" request; }
fault() {
    local kind=$1 target=$2 rc=0; shift 2
    env PATH="$tmp/bin:$PATH" FAULT_KIND="$kind" FAULT_PARENT="$target" "$@" > "$tmp/inject.out" 2> "$tmp/inject.err" || rc=$?
    cat "$tmp/inject.out" "$tmp/inject.err"
    [[ $rc != 0 ]]
    grep -q 'INJECT ' "$tmp/inject.err"
}
fault_ctl() {
    local kind=$1 target=$2; shift 2
    fault "$kind" "$target" bash -c 'printf "1 %s\n" "${*:2}" | "$1" request' bash "$srv" "$@"
    ! grep -qE '^1 (admitted|complete) ' "$tmp/inject.out"
}
reject() { local rc=0; "$@" || rc=$?; [[ $rc == 1 ]]; }
unavailable() { local x; x=$(ctl status 10921 "$sid2") || return 1; [[ $x == "1 unavailable $sid2 "* ]]; }
admit_denied() { local x; x=$(ctl admit 10921 "$sid2" MAN client) || return 1; [[ $x == "1 rejected $sid2 "* ]]; }
admit() { [[ $(ctl admit 10921 "$sid" MAN client) == "1 admitted $sid - -" ]]; }
case_add_file() {
    fault file "$tmp" "$srv" add 10921 --image "$tmp/image" --export MAN --mode managed
    grep -qx protection=clear "$p"
    [[ ! -s $NBD_SERVER_CONFIG ]]
    reject add
    reject "$srv" publish 10921
}
case_add_dir() {
    fault dir "$tmp" "$srv" add 10921 --image "$tmp/image" --export MAN --mode managed
    grep -q '^\[10921\]$' "$NBD_SERVER_CONFIG"
    grep -qx protection=clear "$p"
    reject "$srv" publish 10921
    unavailable
}
case_remove_dir() {
    add
    fault removed_dir "$NBD_SERVER_PERSISTENT" "$srv" remove 10921
    [[ ! -e $p && -e $d/ownership ]]
    reject add
    reject "$srv" publish 10921
}
case_publish_dir() {
    add
    fault dir "$NBD_SERVER_PERSISTENT" "$srv" publish 10921
    grep -qx publish=yes "$p"
    grep -qx gate=closed "$d/publication"
    unavailable; admit_denied
}
case_hold_file() {
    add; "$srv" publish 10921
    fault_ctl file "$NBD_SERVER_PERSISTENT" admit 10921 "$sid" MAN client
    grep -qx protection=clear "$p"
    [[ ! -e $d/current ]]
    admit
}
case_hold_dir() {
    add; "$srv" publish 10921
    fault_ctl dir "$NBD_SERVER_PERSISTENT" admit 10921 "$sid" MAN client
    grep -qx protection=held "$p"
    grep -qx protect_session="$sid" "$p"
    unavailable; admit_denied
    reject "$srv" unpublish 10921
}
case_block_file() {
    add; "$srv" publish 10921; admit
    fault_ctl file "$NBD_SERVER_PERSISTENT" close 10921 "$sid" unknown connected -
    grep -qx protection=held "$p"
    [[ $(sed -n '6p' "$d/$sid.state") == blocked ]]
    unavailable; admit_denied; reject "$srv" unlock 10921
}
case_reservation_clear_dir() {
    add; "$srv" publish 10921; admit
    fault_ctl dir "$NBD_SERVER_PERSISTENT" close 10921 "$sid" not_executed disconnected -
    grep -qx protection=clear "$p"
    grep -qx receipt_session="$sid" "$p"
    [[ $(sed -n '23p' "$d/$sid.state") == pending ]]
    unavailable; admit_denied; reject "$srv" unpublish 10921
}
# Synthetic ready fixture uses actual product state format, never real native facts.
ready_fixture() {
    add; "$srv" publish 10921; admit
    local rid boot epoch pub dev ino up now
    get() { sed -n "s/^$1=//p" "$2"; }
    rid=$(get resource_id "$p"); boot=$(get boot "$d/ownership"); epoch=$(get epoch "$d/ownership")
    pub=$(get publication "$d/ownership"); dev=$(get dev "$d/publication"); ino=$(get ino "$d/publication")
    read -r up _ < /proc/uptime; now=$((10#${up%.*}*100+10#${up#*.}))
    printf '%s\n' "$sid" client "$run" 123 456 ready "$((now+12000))" success disconnected - success exited 0 yes pending - 0 1 "$rid" "$boot" "$epoch" "$pub" pending > "$d/$sid.state"
    sed -i -e 's/^kind=.*/kind=idle/' -e 's/^session=.*/session=-/' -e 's/^deadline=.*/deadline=0/' "$d/ownership"
    cat > "$d/runs/$run.state" <<EOF
schema=1
port=10921
resource_id=$rid
boot=$boot
epoch=$epoch
publication=$pub
mode=managed
session=$sid
invocation=$run
pid=123
start=456
acquired=$now
image=$tmp/image
dev=$dev
ino=$ino
result=success
code=exited
status=0
released=yes
ended=$now
EOF
}
case_normal_clear_file() {
    ready_fixture
    fault_ctl file "$NBD_SERVER_PERSISTENT" confirm 10921 "$sid" "$run"
    grep -qx protection=held "$p"
    [[ $(sed -n '15p' "$d/$sid.state") == normal && $(sed -n '23p' "$d/$sid.state") == pending ]]
    unavailable; admit_denied
    [[ $(ctl confirm 10921 "$sid" "$run") == "1 complete $sid $run -" ]]
    grep -qx protection=clear "$p"
    [[ $(sed -n '23p' "$d/$sid.state") == done ]]
}
case_normal_clear_dir() {
    ready_fixture
    fault_ctl dir "$NBD_SERVER_PERSISTENT" confirm 10921 "$sid" "$run"
    grep -qx protection=clear "$p"
    [[ $(sed -n '23p' "$d/$sid.state") == pending ]]
    unavailable; admit_denied
    [[ $(ctl confirm 10921 "$sid" "$run") == "1 complete $sid $run -" ]]
    grep -qx receipt_run="$run" "$p"
    [[ $(sed -n '23p' "$d/$sid.state") == done ]]
}
case_unpublish_dir() {
    add; "$srv" publish 10921
    fault dir "$NBD_SERVER_PERSISTENT" "$srv" unpublish 10921
    grep -qx publish=no "$p"
    grep -qx gate=closed "$d/publication"
    unavailable; admit_denied
    reject "$srv" modify 10921 --export NEW
    reject "$srv" remove 10921
    "$srv" unpublish 10921
    [[ ! -e $d/publication ]]
    "$srv" modify 10921 --export NEW
}
case_hold_owner_mv() {
    add; "$srv" publish 10921
    fault_ctl mv_target "$d/ownership" admit 10921 "$sid" MAN client
    grep -qx protection=held "$p"
    grep -qx kind=idle "$d/ownership"
    [[ ! -e $d/current ]]
    unavailable; admit_denied; reject "$srv" unpublish 10921
}
case_hold_session_mv() {
    add; "$srv" publish 10921
    fault_ctl mv_target "$d/$sid.state" admit 10921 "$sid" MAN client
    grep -qx protection=held "$p"
    grep -qx kind=reserved "$d/ownership"
    [[ ! -e $d/$sid.state && ! -e $d/current ]]
    unavailable; admit_denied; reject "$srv" unpublish 10921
}
case_hold_current_mv() {
    add; "$srv" publish 10921
    fault_ctl mv_target "$d/current" admit 10921 "$sid" MAN client
    grep -qx protection=held "$p"
    grep -qx kind=reserved "$d/ownership"
    [[ -f $d/$sid.state && ! -e $d/current ]]
    unavailable; admit_denied; reject "$srv" unpublish 10921
}
case_normal_done_mv() {
    ready_fixture
    fault_ctl mv_done "$d/$sid.state" confirm 10921 "$sid" "$run"
    grep -qx protection=clear "$p"
    grep -qx receipt_run="$run" "$p"
    [[ $(sed -n '15p' "$d/$sid.state") == normal && $(sed -n '23p' "$d/$sid.state") == pending ]]
    unavailable; admit_denied; reject "$srv" unpublish 10921
    [[ $(ctl confirm 10921 "$sid" "$run") == "1 complete $sid $run -" ]]
    [[ $(sed -n '23p' "$d/$sid.state") == done ]]
}
# Synthetic old history: age isolated records only, never product clocks.
age_old() {
    local u now
    read -r u _ < /proc/uptime; now=$((10#${u%.*}*100+10#${u#*.}))
    # A fresh CI kernel may have insufficient uptime; do not fabricate negative time.
    if ((now<=15001)); then sleep "$(((15002-now+99)/100))"; fi
    read -r u _ < /proc/uptime; now=$((10#${u%.*}*100+10#${u#*.}))
    sed -i "17s/.*/$((now-15000))/" "$d/$sid.state"
    sed -i "s/^ended=.*/ended=$((now-15000))/" "$d/runs/$run.state"
}
case_history_rm_run() {
    ready_fixture
    [[ $(ctl confirm 10921 "$sid" "$run") == "1 complete $sid $run -" ]]
    age_old
    local r
    r=$(env PATH="$tmp/bin:$PATH" FAULT_KIND=rm_target FAULT_PARENT="$d/runs/$run.state" bash -c 'printf "1 admit 10921 %s MAN client2\n" "$2" | "$1" request' bash "$srv" "$sid2" 2>"$tmp/cleanup.err")
    cat "$tmp/cleanup.err"
    [[ $r == "1 admitted $sid2 - -" ]]
    grep -q 'INJECT rm target' "$tmp/cleanup.err"
    grep -q 'history_cleanup_deferred' "$tmp/cleanup.err"
    [[ ! -e $d/$sid.state && -f $d/runs/$run.state ]]
    grep -qx protection=held "$p"; grep -qx protect_session="$sid2" "$p"
    [[ $(cat "$d/current") == "$sid2" ]]
}

# R11 isolated artificial authority and native-query fixtures, not real NBD.
# Existing product entry and commit helpers are exercised; no new product seam.
unlock_cmd() { env PATH="$tmp/bin:$PATH" FAULT_KIND=none FAULT_PARENT=- "$srv" unlock 10921 "$@"; }
blocked_fixture() {
    ready_fixture
    local up now
    read -r up _ < /proc/uptime; now=$((10#${up%.*}*100+10#${up#*.}))
    sed -i -e '6s/.*/blocked/' -e '15s/.*/failed/' -e '16s/.*/close_timeout/' -e "17s/.*/$now/" "$d/$sid.state"
    sed -i -e 's/^protection=.*/protection=blocked/' -e 's/^protect_reason=.*/protect_reason=close_timeout/' "$p"
}
occupied_fixture() {
    blocked_fixture
    local acquired; acquired=$(sed -n 's/^acquired=//p' "$d/runs/$run.state")
    sed -i -e '11s/.*/signal/' -e '12s/.*/killed/' -e '13s/.*/KILL/' -e '14s/.*/no/' -e '16s/.*/server_exit_unconfirmed/' "$d/$sid.state"
    sed -i 's/^protect_reason=.*/protect_reason=server_exit_unconfirmed/' "$p"
    sed -i -e 's/^result=.*/result=signal/' -e 's/^code=.*/code=killed/' -e 's/^status=.*/status=KILL/' -e 's/^released=.*/released=no/' "$d/runs/$run.state"
    sed -i -e 's/^kind=.*/kind=occupied/' -e "s/^session=.*/session=$sid/" -e "s/^invocation=.*/invocation=$run/" -e 's/^pid=.*/pid=123/' -e 's/^start=.*/start=456/' -e "s/^acquired=.*/acquired=$acquired/" "$d/ownership"
}
manual_done() {
    local release=$1 audit
    grep -qx protection=clear "$p"
    grep -qx receipt_kind=manual "$p"
    grep -qx receipt_session="$sid" "$p"; grep -qx receipt_run="$run" "$p"
    grep -qx kind=idle "$d/ownership"
    [[ $(sed -n '6p' "$d/$sid.state") == released && $(sed -n '14p' "$d/$sid.state") == "$release" &&
       $(sed -n '15p' "$d/$sid.state") == failed && $(sed -n '23p' "$d/$sid.state") == done ]]
    local -a a=("$NBD_SERVER_PERSISTENT/unlock/"*.audit)
    [[ ${#a[@]} == 1 && -f ${a[0]} && $(stat -c %a "${a[0]}") == 600 ]]
    audit=${a[0]}
    grep -qx protect_session="$sid" "$audit"; grep -qx run="$run" "$audit"
    grep -qx released="$release" "$audit"; grep -qx uid=0 "$audit"
    [[ $(ctl status 10921 "$sid2") == "1 available $sid2 "* ]]
}
case_unlock_idle() {
    blocked_fixture
    local old pub
    old=$(sha256sum "$d/runs/$run.state"); pub=$(sha256sum "$d/publication")
    unlock_cmd
    manual_done yes
    [[ $old == "$(sha256sum "$d/runs/$run.state")" && $pub == "$(sha256sum "$d/publication")" ]]
    grep -qx basis=native_released "$NBD_SERVER_PERSISTENT/unlock/"*.audit
    reject unlock_cmd
    [[ $(ctl admit 10921 "$sid2" MAN client2) == "1 admitted $sid2 - -" ]]
    local before; before=$(sha256sum "$p" "$d/ownership" "$d/current" "$d/$sid2.state")
    reject unlock_cmd
    [[ $before == "$(sha256sum "$p" "$d/ownership" "$d/current" "$d/$sid2.state")" ]]
    # Failed record and raw Run remain historical, not a second normal exit.
    [[ -f $d/$sid.state && $old == "$(sha256sum "$d/runs/$run.state")" ]]
}
case_unlock_occupied() {
    occupied_fixture
    local old pub
    old=$(sha256sum "$d/runs/$run.state"); pub=$(sha256sum "$d/publication")
    unlock_cmd; manual_done no
    [[ $old == "$(sha256sum "$d/runs/$run.state")" && $pub == "$(sha256sum "$d/publication")" ]]
    grep -qx basis=manual_native_release "$NBD_SERVER_PERSISTENT/unlock/"*.audit
    grep -qx protect_reason=server_exit_unconfirmed "$NBD_SERVER_PERSISTENT/unlock/"*.audit
}
case_unlock_refusals() {
    blocked_fixture
    local before; before=$(sha256sum "$p" "$d/ownership" "$d/publication" "$d/$sid.state" "$d/runs/$run.state")
    reject unlock_cmd "$sid"
    local nonroot_rc=0 probe
    # CI checkout ancestors may deny traversal to nobody. Test the exact same
    # code in a readable isolated directory, not the checkout permissions.
    probe=$(mktemp -d /tmp/nbd-nonroot.XXXXXXXX)
    chmod 755 "$probe"
    install -m 755 "$srv" "$probe/nbd-server"
    install -m 644 "$(dirname "$srv")/nbd-resource.sh" "$(dirname "$srv")/nbd-observer.sh" "$probe/"
    runuser -u nobody -- "$probe/nbd-server" unlock 10921 > "$tmp/nonroot.out" 2>&1 || nonroot_rc=$?
    cat "$tmp/nonroot.out"
    rm -- "$probe/nbd-server" "$probe/nbd-resource.sh" "$probe/nbd-observer.sh"
    rmdir -- "$probe"
    [[ $nonroot_rc == 1 ]] && grep -Fq root_required "$tmp/nonroot.out"
    MOCK_JOB=19 reject unlock_cmd
    MOCK_MAIN=123 reject unlock_cmd
    MOCK_KILL=process reject unlock_cmd
    MOCK_CGROUP=/unknown/path reject unlock_cmd
    MOCK_FLUSH=no reject unlock_cmd
    MOCK_QUEUE=2 reject unlock_cmd
    MOCK_TCP=1 reject unlock_cmd
    MOCK_SS_FAIL=1 reject unlock_cmd
    : > "$d/transition"
    reject unlock_cmd
    rm -- "$d/transition"
    [[ $before == "$(sha256sum "$p" "$d/ownership" "$d/publication" "$d/$sid.state" "$d/runs/$run.state")" && ! -e $NBD_SERVER_PERSISTENT/unlock ]]
    # Real live PID/start pair, even with synthetic quiet unit.
    local procstart
    procstart=$(sed 's/^.*) //' "/proc/$$/stat" | awk '{print $20}')
    sed -i -e "4s/.*/$$/" -e "5s/.*/$procstart/" "$d/$sid.state"
    sed -i -e "s/^pid=.*/pid=$$/" -e "s/^start=.*/start=$procstart/" "$d/runs/$run.state"
    before=$(sha256sum "$p")
    reject unlock_cmd
    [[ $before == "$(sha256sum "$p")" && ! -e $NBD_SERVER_PERSISTENT/unlock ]]
}
case_unlock_identity() {
    blocked_fixture
    local before
    sed -i "s/^session=.*/session=$sid2/" "$d/runs/$run.state"
    before=$(sha256sum "$p" "$d/ownership")
    reject unlock_cmd
    [[ $before == "$(sha256sum "$p" "$d/ownership")" && ! -e $NBD_SERVER_PERSISTENT/unlock ]]
}
case_unlock_audit_file() {
    occupied_fixture
    fault file "$NBD_SERVER_PERSISTENT/unlock" "$srv" unlock 10921
    grep -qx protection=blocked "$p"; grep -qx kind=occupied "$d/ownership"
    [[ $(sed -n '6p' "$d/$sid.state") == blocked ]]
    unavailable; admit_denied
    unlock_cmd; manual_done no
}
case_unlock_audit_dir() {
    occupied_fixture
    fault dir "$NBD_SERVER_PERSISTENT/unlock" "$srv" unlock 10921
    grep -qx protection=blocked "$p"; grep -qx kind=occupied "$d/ownership"
    unavailable; admit_denied
    unlock_cmd; manual_done no
}
case_unlock_owner_mv() {
    occupied_fixture
    fault mv_target "$d/ownership" "$srv" unlock 10921
    grep -qx protection=blocked "$p"; grep -qx kind=occupied "$d/ownership"
    unavailable; admit_denied
    unlock_cmd; manual_done no
}
case_unlock_session_mv() {
    occupied_fixture
    fault mv_target "$d/$sid.state" "$srv" unlock 10921
    grep -qx protection=blocked "$p"; grep -qx kind=idle "$d/ownership"
    [[ $(sed -n '6p' "$d/$sid.state") == blocked ]]
    unavailable; admit_denied
    unlock_cmd; manual_done no
}
case_unlock_clear_file() {
    occupied_fixture
    fault file "$NBD_SERVER_PERSISTENT" "$srv" unlock 10921
    grep -qx protection=blocked "$p"; grep -qx kind=idle "$d/ownership"
    [[ $(sed -n '6p' "$d/$sid.state") == released && $(sed -n '23p' "$d/$sid.state") == pending ]]
    unavailable; admit_denied
    unlock_cmd; manual_done no
}
case_unlock_clear_dir() {
    occupied_fixture
    fault clear_dir "$NBD_SERVER_PERSISTENT" "$srv" unlock 10921
    grep -qx protection=clear "$p"; grep -qx receipt_kind=manual "$p"
    [[ $(sed -n '23p' "$d/$sid.state") == pending ]]
    unavailable; admit_denied; reject "$srv" unpublish 10921
    unlock_cmd; manual_done no
}
case_unlock_handoff_mv() {
    occupied_fixture
    fault mv_done "$d/$sid.state" "$srv" unlock 10921
    grep -qx protection=clear "$p"; [[ $(sed -n '23p' "$d/$sid.state") == pending ]]
    unavailable; admit_denied
    unlock_cmd; manual_done no
}
case_unlock_missing_audit() {
    occupied_fixture
    fault mv_target "$d/$sid.state" "$srv" unlock 10921
    rm -- "$NBD_SERVER_PERSISTENT/unlock/"*.audit
    local before; before=$(sha256sum "$p" "$d/ownership" "$d/$sid.state")
    reject unlock_cmd
    [[ $before == "$(sha256sum "$p" "$d/ownership" "$d/$sid.state")" ]]
    unavailable; admit_denied
}
legacy_fixture() {
    local kind=$1
    if [[ $kind == held ]]; then add; "$srv" publish 10921; admit
    else occupied_fixture; fi
    local before; before=$(sha256sum "$p")
    # Only in isolated fixture: simulate a genuinely new runtime namespace.
    rm -rf -- "$NBD_SERVER_RUNTIME"
    rm -- "$NBD_SERVER_SYSTEMCTL.nbd-export@10921.socket"
    INVOCATION_ID=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb "$srv" initialize
    [[ $before == "$(sha256sum "$p")" && ! -e $d/current && ! -e $d/publication ]]
    grep -qx protection="$kind" "$p"; grep -qx kind=idle "$d/ownership"
}
legacy_done() {
    local original=$1
    grep -qx protection=clear "$p"; grep -qx publish=yes "$p"
    grep -qx receipt_kind=legacy_unlock "$p"; grep -qx receipt_session="$sid" "$p"
    grep -qx receipt_run=- "$p"; grep -qx kind=idle "$d/ownership"
    [[ ! -e $d/current && ! -e $d/publication && ! -e $NBD_SERVER_SYSTEMCTL.nbd-export@10921.socket ]]
    grep -qx protection="$original" "$NBD_SERVER_PERSISTENT/unlock/"*.audit
    grep -qx basis=legacy_idle "$NBD_SERVER_PERSISTENT/unlock/"*.audit
    unavailable; admit_denied
}
case_unlock_legacy_held() {
    legacy_fixture held
    unlock_cmd; legacy_done held
    "$srv" publish 10921
    [[ $(ctl admit 10921 "$sid2" MAN client2) == "1 admitted $sid2 - -" ]]
}
case_unlock_legacy_blocked() {
    legacy_fixture blocked
    unlock_cmd; legacy_done blocked
    grep -qx protect_reason=server_exit_unconfirmed "$NBD_SERVER_PERSISTENT/unlock/"*.audit
}
case_unlock_legacy_dir() {
    legacy_fixture held
    fault clear_dir "$NBD_SERVER_PERSISTENT" "$srv" unlock 10921
    legacy_done held
    unlock_cmd; legacy_done held
}
case_unlock_same_epoch_held() {
    add; "$srv" publish 10921; admit
    local before; before=$(sha256sum "$p" "$d/ownership" "$d/$sid.state")
    reject unlock_cmd
    [[ $before == "$(sha256sum "$p" "$d/ownership" "$d/$sid.state")" ]]
}

bad=0
for c in add_file add_dir remove_dir publish_dir hold_file hold_dir block_file reservation_clear_dir normal_clear_file normal_clear_dir unpublish_dir hold_owner_mv hold_session_mv hold_current_mv normal_done_mv history_rm_run unlock_idle unlock_occupied unlock_refusals unlock_identity unlock_audit_file unlock_audit_dir unlock_owner_mv unlock_session_mv unlock_clear_file unlock_clear_dir unlock_handoff_mv unlock_missing_audit unlock_legacy_held unlock_legacy_blocked unlock_legacy_dir unlock_same_epoch_held; do
    set +e
    (set -euo pipefail; setup "$c"; "case_$c") > "$root/$c.log" 2>&1
    rc=$?
    set -e
    cat "$root/$c.log"
    if ((rc==0)); then echo "FIXTURE PASS $c E1"; else echo "FIXTURE FAIL $c rc=$rc (review fixture vs product)"; bad=1; fi
done
exit "$bad"
