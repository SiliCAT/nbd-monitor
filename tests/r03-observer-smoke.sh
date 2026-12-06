#!/bin/bash
# Synthetic active Run fixture only; no real socket, QEMU or manager.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID == 0 ]] || exit 1
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
srv=$repo/server/usr/local/libexec/nbd-server
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export NBD_SERVER_CONFIG=$tmp/config NBD_SERVER_RUNTIME=$tmp/runtime NBD_SERVER_PERSISTENT=$tmp/persistent/resources
export NBD_SERVER_SYSTEMCTL=$tmp/systemctl NBD_OBSERVER_CONFIG=$tmp/observer.d NBD_OBSERVER_RUNTIME=$tmp/observation
: > "$NBD_SERVER_CONFIG"
: > "$tmp/image"
cat > "$NBD_SERVER_SYSTEMCTL" <<'MOCK'
#!/bin/bash
set -euo pipefail
unit=${!#}
case $1 in
    start) touch "$0.$unit" ;;
    stop) rm -f "$0.$unit" ;;
    show)
        if [[ -e $0.$unit ]]; then printf 'ActiveState=active\nSubState=listening\n'
        else printf 'ActiveState=inactive\nSubState=dead\n'; fi
        printf 'MainPID=0\nControlPID=0\nJob=0\nInvocationID=\n' ;;
esac
MOCK
chmod 700 "$NBD_SERVER_SYSTEMCTL"
sid=11111111111111111111111111111111
run=22222222222222222222222222222222
INVOCATION_ID=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "$srv" initialize
"$srv" add 10921 --image "$tmp/image" --export MAN --mode managed
"$srv" publish 10921
printf '1 admit 10921 %s MAN client\n' "$sid" | "$srv" request | grep -q ' admitted '
d=$NBD_SERVER_RUNTIME/port-10921
p=$NBD_SERVER_PERSISTENT/10921.state
get() { sed -n "s/^$1=//p" "$2"; }
rid=$(get resource_id "$p")
boot=$(get boot "$d/ownership")
epoch=$(get epoch "$d/ownership")
publication=$(get publication "$d/ownership")
dev=$(get dev "$d/publication")
ino=$(get ino "$d/publication")
# Set active fixture acquired more than 30s ago. No product clock changes.
read -r up _ < /proc/uptime
now=$((10#${up%.*} * 100 + 10#${up#*.}))
# A fresh CI VM may have booted less than 31s ago. Wait only in the
# fixture, never shorten the product's original observation threshold.
if (( now < 3100 )); then
    sleep "$(((3100 - now + 99) / 100))"
    read -r up _ < /proc/uptime
    now=$((10#${up%.*} * 100 + 10#${up#*.}))
fi
start=$((now-3100))
(( start >= 0 )) || exit 1
sed -i "3c$run" "$d/$sid.state"
sed -i '4c123' "$d/$sid.state"
sed -i '5c456' "$d/$sid.state"
sed -i '6cactive' "$d/$sid.state"
sed -i '7c0' "$d/$sid.state"
sed -i -e 's/^kind=.*/kind=occupied/' -e "s/^invocation=.*/invocation=$run/" -e 's/^pid=.*/pid=123/' -e 's/^start=.*/start=456/' -e "s/^acquired=.*/acquired=$start/" -e 's/^deadline=.*/deadline=0/' "$d/ownership"
cat > "$d/runs/$run.state" <<EOF
schema=1
port=10921
resource_id=$rid
boot=$boot
epoch=$epoch
publication=$publication
mode=managed
session=$sid
invocation=$run
pid=123
start=456
acquired=$start
image=$tmp/image
dev=$dev
ino=$ino
result=-
code=-
status=-
released=no
ended=0
EOF
core_hash() { sha256sum "$p" "$d/ownership" "$d/current" "$d/publication" "$d/$sid.state" "$d/runs/$run.state"; }
before=$(core_hash)
"$srv" show 10921 | grep -q 'observation=disabled'
"$srv" observer-scan
[[ ! -e $NBD_OBSERVER_RUNTIME ]]
mkdir -m 700 "$NBD_OBSERVER_CONFIG"
"$srv" show 10921 | grep -q 'observation=unknown'
cat > "$NBD_OBSERVER_CONFIG/10921.conf" <<EOF
schema=1
port=10921
resource_id=$rid
observe=yes
EOF
"$srv" observer-scan 2>"$tmp/gap"
grep -q 'event=heartbeat_gap .*last_source=export' "$tmp/gap"
"$srv" show 10921 | grep -q 'observation=gap'
"$srv" observer-scan 2>"$tmp/no-repeat"
! grep -q 'event=heartbeat_gap' "$tmp/no-repeat"
printf '1 heartbeat 10921 %s\n' "$sid" | "$srv" request 2>"$tmp/recovery" | grep -q "1 active $sid $run -"
grep -q 'event=heartbeat_recovered .*last_source=export' "$tmp/recovery"
"$srv" show 10921 | grep -q 'observation=healthy'
[[ $before == "$(core_hash)" ]]
echo 'PASS explicit expectation, first gap, no duplicate gap, recovery, unchanged core'
# A real nonblocking R conflict skips both scan branches without false errors.
exec 8<"$d/lock"
flock -x 8
timeout 2s "$srv" scan 2>"$tmp/r-busy-core"
timeout 2s "$srv" observer-scan 2>"$tmp/r-busy-observer"
flock -u 8
[[ ! -s $tmp/r-busy-core && ! -s $tmp/r-busy-observer ]]
[[ $before == "$(core_hash)" ]]
# Actual invalid lock remains an error, not a silently ignored busy lock.
mv -- "$d/lock" "$d/lock.saved"
"$srv" scan 2>"$tmp/r-invalid-core"
"$srv" observer-scan 2>"$tmp/r-invalid-observer"
mv -- "$d/lock.saved" "$d/lock"
grep -q resource_not_initialized "$tmp/r-invalid-core"
grep -q resource_not_initialized "$tmp/r-invalid-observer"
echo 'PASS R busy skips quietly; invalid R remains diagnostic'
obs=( "$NBD_OBSERVER_RUNTIME/"*.state )
[[ ${#obs[@]} == 1 ]]
old=$(sha256sum "${obs[0]}")
printf '1 heartbeat 10921 %s\n' 33333333333333333333333333333333 | "$srv" request | grep -q 'rejected'
[[ $old == "$(sha256sum "${obs[0]}")" ]]
# Lock contention: compatibility reply remains valid; observation never waits.
exec 9<"${obs[0]}.lock"
flock -x 9
printf '1 heartbeat 10921 %s\n' "$sid" | timeout 2s "$srv" request | grep -q "1 active $sid $run -"
flock -u 9
[[ $old == "$(sha256sum "${obs[0]}")" ]]
# Losing an already established expectation must be Unknown, not Disabled.
mv -- "$NBD_OBSERVER_CONFIG" "$NBD_OBSERVER_CONFIG.absent"
"$srv" show 10921 | grep -q 'observation=unknown'
mv -- "$NBD_OBSERVER_CONFIG.absent" "$NBD_OBSERVER_CONFIG"
# Corrupted observation must be unknown, never repaired or used as a verdict.
printf 'broken\n' > "${obs[0]}"
"$srv" show 10921 | grep -q 'observation=unknown'
printf '1 heartbeat 10921 %s\n' "$sid" | "$srv" request | grep -q "1 active $sid $run -"
grep -qx broken "${obs[0]}"
[[ $before == "$(core_hash)" ]]
echo 'PASS stale heartbeat, H contention, malformed observation and core independence'
# Client failure result must retain a validated same-Session Run, but
# a rejected reply must not adopt the possibly unrelated current Run.
cli=$repo/client/usr/local/libexec/nbd-monitor
export NBD_MONITOR_RUNTIME=$tmp/client NBD_MONITOR_SYS_CLASS_BLOCK=$tmp/sys
export NBD_MONITOR_SYSTEMCTL=$tmp/client-systemctl
export MOCK_SESSION=$sid MOCK_RUN=$run
export MOCK_NATIVE=44444444444444444444444444444444
mkdir -p "$tmp/client/nbd0" "$tmp/sys/nbd0" "$tmp/bin"
printf '0\n' > "$tmp/sys/nbd0/size"
cat > "$NBD_MONITOR_SYSTEMCTL" <<'MOCK'
#!/bin/bash
printf 'InvocationID=%s\n' "$MOCK_NATIVE"
printf '%s\n' 'ExecStop={ path=/usr/sbin/nbd-client ; argv[]=/usr/sbin/nbd-client -d /dev/nbd0 ; ignore_errors=no ; start_time=[Sun 2026-12-06 03:52:01 EST] ; stop_time=[Sun 2026-12-06 03:52:01 EST] ; pid=123 ; code=exited ; status=0 }'
MOCK
cat > "$tmp/bin/timeout" <<'MOCK'
#!/bin/bash
printf '1 %s %s %s server_exit_unconfirmed\n' "$MOCK_REPLY" "$MOCK_SESSION" "$MOCK_RUN"
MOCK
chmod 700 "$NBD_MONITOR_SYSTEMCTL" "$tmp/bin/timeout"
cdirectory=$NBD_MONITOR_RUNTIME/nbd0
client_case() {
    printf '%s\n' 1 "$MOCK_NATIVE" "$sid" 127.0.0.1 10921 admitted > "$cdirectory/context"
    if env PATH="$tmp/bin:$PATH" INVOCATION_ID="$MOCK_NATIVE" MOCK_REPLY="$1" "$cli" finalize nbd0; then
        echo 'unexpected client normal' >&2; exit 1
    fi
    [[ $(sed -n '3p' "$cdirectory/final") == "$2" ]]
    [[ $(sed -n '4p' "$cdirectory/final") == failed ]]
}
client_case failed "$run"
MOCK_NATIVE=55555555555555555555555555555555
client_case rejected -
MOCK_NATIVE=66666666666666666666666666666666
known=77777777777777777777777777777777
printf '%s\n' "$MOCK_NATIVE" "$sid" "$known" > "$cdirectory/binding.$MOCK_NATIVE"
client_case failed "$known"
[[ $(sed -n '5p' "$cdirectory/final") == run_mismatch ]]
echo 'PASS client failed Run evidence, rejected nonbinding, known Run mismatch'
echo 'R03 synthetic observer checks PASS (not native or real timing evidence)'
