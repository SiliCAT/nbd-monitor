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
        printf 'MainPID=0\nControlPID=0\nJob=0\nInvocationID=\n' ;;
    *) exit 1 ;;
esac
MOCK
    cat > "$tmp/bin/sync" <<'SYNC'
#!/bin/bash
set -euo pipefail
case $FAULT_KIND in
    file) [[ ${!#} != "$FAULT_PARENT"/.nbd.* ]] || { echo 'INJECT sync file' >&2; exit 1; } ;;
    dir) [[ ${!#} != "$FAULT_PARENT" ]] || { echo 'INJECT sync dir' >&2; exit 1; } ;;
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
    unavailable; admit_denied; reject "$srv" unlock 10921 "$sid"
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

bad=0
for c in add_file add_dir remove_dir publish_dir hold_file hold_dir block_file reservation_clear_dir normal_clear_file normal_clear_dir unpublish_dir hold_owner_mv hold_session_mv hold_current_mv normal_done_mv history_rm_run; do
    set +e
    (set -euo pipefail; setup "$c"; "case_$c") > "$root/$c.log" 2>&1
    rc=$?
    set -e
    cat "$root/$c.log"
    if ((rc==0)); then echo "FIXTURE PASS $c E1"; else echo "FIXTURE FAIL $c rc=$rc (review fixture vs product)"; bad=1; fi
done
exit "$bad"
