#!/bin/bash
# Deterministic R01 checks: mocked manager, no sockets/QEMU/real NBD.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID == 0 ]] || { echo 'run as root in isolated CI'; exit 1; }
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
srv=$repo/server/usr/local/libexec/nbd-server
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export NBD_SERVER_CONFIG=$tmp/config NBD_SERVER_RUNTIME=$tmp/runtime
export NBD_SERVER_PERSISTENT=$tmp/persistent/resources
export NBD_SERVER_SYSTEMCTL=$tmp/systemctl MOCK_MANAGER=$tmp/manager
mkdir -m 700 "$MOCK_MANAGER"
: > "$NBD_SERVER_CONFIG"
: > "$tmp/image1"
: > "$tmp/image2"
cat > "$NBD_SERVER_SYSTEMCTL" <<'MOCK'
#!/bin/bash
set -euo pipefail
unit=${!#}
case $1 in
    start) : > "$MOCK_MANAGER/$unit" ;;
    stop) rm -f -- "$MOCK_MANAGER/$unit" ;;
    show)
        if [[ -e $MOCK_MANAGER/$unit ]]; then
            printf 'ActiveState=active\nSubState=listening\n'
        else
            printf 'ActiveState=inactive\nSubState=dead\n'
        fi
        printf 'MainPID=0\nControlPID=0\nJob=0\nInvocationID=\n' ;;
    *) exit 1 ;;
esac
MOCK
chmod 700 "$NBD_SERVER_SYSTEMCTL"
expect_fail() { if "$@"; then echo "unexpected success: $*" >&2; exit 1; fi; }
request() { printf '%s\n' "$*" | "$srv" request; }
check_reply() {
    local expected=$1 actual
    shift
    actual=$(request "$@")
    [[ $actual == "$expected" ]] || { printf 'expected <%s>, got <%s>\n' "$expected" "$actual" >&2; exit 1; }
}
sid1=11111111111111111111111111111111
sid2=22222222222222222222222222222222
sid3=33333333333333333333333333333333
sid4=44444444444444444444444444444444
INVOCATION_ID=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "$srv" initialize
"$srv" add 10920 --image "$tmp/image1" --export TEST --mode native
pstate=$NBD_SERVER_PERSISTENT/10920.state
before=$(sha256sum "$pstate")
"$srv" modify 10920 --export TEST2
[[ $before == "$(sha256sum "$pstate")" ]]
# Isolated sync failure seam: test pre-rename and post-rename error return.
# No product hook and no actual power failure. Forward all other syncs.
real_sync=$(command -v sync)
mkdir -m 700 "$tmp/bin"
cat > "$tmp/bin/sync" <<'MOCK_SYNC'
#!/bin/bash
set -euo pipefail
case ${MOCK_SYNC_FAIL:-} in
    file) [[ ${!#} != */.nbd.* ]] || exit 1 ;;
    dir) [[ ${!#} != "$MOCK_SYNC_DIR" ]] || exit 1 ;;
esac
exec "$REAL_SYNC" "$@"
MOCK_SYNC
chmod 700 "$tmp/bin/sync"
before_config=$(sha256sum "$NBD_SERVER_CONFIG")
expect_fail env PATH="$tmp/bin:$PATH" REAL_SYNC="$real_sync" MOCK_SYNC_FAIL=file "$srv" modify 10920 --export FAIL
[[ $before_config == "$(sha256sum "$NBD_SERVER_CONFIG")" ]]
expect_fail env PATH="$tmp/bin:$PATH" REAL_SYNC="$real_sync" MOCK_SYNC_FAIL=dir MOCK_SYNC_DIR="$tmp" "$srv" modify 10920 --export DIRFAIL
# Rename may be visible even when directory sync fails. Restore the desired
# definition by a legitimate, successful Modify; no fake rollback.
grep -qx 'export = DIRFAIL' "$NBD_SERVER_CONFIG"
"$srv" modify 10920 --export TEST2
[[ $before == "$(sha256sum "$pstate")" ]]
echo 'PASS durable file sync failure and directory sync failure do not report success'
expect_fail "$srv" add 10921 --image "$tmp/image1" --export DUP --mode native
"$srv" publish 10920
"$srv" show 10920 | grep -q 'status=available'
expect_fail "$srv" modify 10920 --mode managed
check_reply "1 rejected $sid1 - not_published" 1 admit 10920 "$sid1" TEST2 client
# If the No rename is visible but directory sync fails, the closed
# publication authority must remain; no static Modify may pass.
expect_fail env PATH="$tmp/bin:$PATH" REAL_SYNC="$real_sync" MOCK_SYNC_FAIL=dir MOCK_SYNC_DIR="$NBD_SERVER_PERSISTENT" "$srv" unpublish 10920
grep -qx gate=closed "$NBD_SERVER_RUNTIME/port-10920/publication"
expect_fail "$srv" modify 10920 --export BAD
"$srv" unpublish 10920
"$srv" remove 10920
[[ ! -e $pstate ]]
listing=$("$srv" list)
[[ -z $listing ]]
# A bare lock may be omitted, but additional residual evidence must remain visible.
touch "$NBD_SERVER_RUNTIME/port-10920/transition"
"$srv" list | grep -q 'port=10920 .*unknown'
rm -- "$NBD_SERVER_RUNTIME/port-10920/transition"
echo 'PASS registry, publish, static separation, native control rejection (mocked)'
echo 'PASS durable No before runtime retirement; empty shell hidden, residual visible'
"$srv" add 10921 --image "$tmp/image2" --export MAN --mode managed
"$srv" publish 10921
d=$NBD_SERVER_RUNTIME/port-10921
pstate=$NBD_SERVER_PERSISTENT/10921.state
check_reply "1 admitted $sid1 - -" 1 admit 10921 "$sid1" MAN client
grep -qx protection=held "$pstate"
before=$(sha256sum "$d/$sid1.state" "$pstate" "$d/ownership")
check_reply "1 admitted $sid1 - -" 1 admit 10921 "$sid1" MAN client
[[ $before == "$(sha256sum "$d/$sid1.state" "$pstate" "$d/ownership")" ]]
check_reply "1 unavailable $sid2 - reserved" 1 status 10921 "$sid2"
[[ $before == "$(sha256sum "$d/$sid1.state" "$pstate" "$d/ownership")" ]]
expect_fail "$srv" unpublish 10921
check_reply "1 rejected $sid2 - unavailable" 1 admit 10921 "$sid2" MAN client
check_reply "1 failed $sid1 - export_not_started" 1 close 10921 "$sid1" not_executed disconnected -
grep -qx protection=clear "$pstate"
grep -qx receipt_session=$sid1 "$pstate"
echo 'PASS managed admission, retry, read-only status, held rejection, not-started clear'
check_reply "1 admitted $sid2 - -" 1 admit 10921 "$sid2" MAN client
# Controlled isolated fixture: set the existing deadline into the past.
# Do not change product clocks or configured time windows.
sed -i '7s/.*/1/' "$d/$sid2.state"
sed -i 's/^deadline=.*/deadline=1/' "$d/ownership"
check_reply "1 rejected $sid2 - session_used" 1 admit 10921 "$sid2" MAN client
grep -qx protection=clear "$pstate"
check_reply "1 admitted $sid3 - -" 1 admit 10921 "$sid3" MAN client
sed -i '7s/.*/1/' "$d/$sid3.state"
sed -i 's/^deadline=.*/deadline=1/' "$d/ownership"
"$srv" scan
grep -qx protection=clear "$pstate"
echo 'PASS event-driven expiry and scan-triggered same expiry'
check_reply "1 admitted $sid4 - -" 1 admit 10921 "$sid4" MAN client
check_reply "1 failed $sid4 - reservation_device_conflict" 1 close 10921 "$sid4" unknown connected -
grep -qx protection=blocked "$pstate"
expect_fail "$srv" unlock 10921
expect_fail "$srv" unpublish 10921
expect_fail "$srv" remove 10921
grep -qx protection=blocked "$pstate"
echo 'PASS failed reservation persists protection; untrusted same-epoch failed reservation cannot be manually cleared'
echo 'R01 deterministic smoke PASS (not native or power-loss evidence)'
