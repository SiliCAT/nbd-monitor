#!/bin/bash
# R11 fixed L1 lab only. No production target, no environment override.
# Default is read-only; explicit --execute required. Never repairs old state.
set -euo pipefail
export LC_ALL=C GIT_PAGER=cat
umask 077
execute=0
case "$#:$*" in
    0:) ;;
    1:--execute) execute=1 ;;
    1:--help|1:-h) echo 'deploy-r11-lab.sh [--execute] (default read-only fixed-lab preflight)'; exit 0 ;;
    *) echo 'usage: deploy-r11-lab.sh [--execute]' >&2; exit 2 ;;
esac
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
cd "$REPO"
source "$HERE/lib/common.sh"
source "$HERE/cases.sh"
readonly OLD=c923c60050e419240ae24e6c3dd7ecede2d3fcac
[[ $(git status --porcelain --untracked-files=no) == '' && $(cat VERSION) == 0.1.0 ]] || die 'tracked checkout dirty or version mismatch'
git diff --quiet "$PRODUCT" HEAD -- server/ client/ VERSION || die 'checkout differs from pinned R11 product'
for x in incus ssh timeout git sha256sum flock; do command -v "$x" >/dev/null || die "missing $x"; done
exec 9>/tmp/nbd-m2-ct-nbd-test-r04.lock
flock -xn 9 || die 'another local qualification/deployment holds lab lock'
OUT=$(mktemp -d /tmp/NBD-R11-DEPLOY.XXXXXXXX); readonly OUT; export OUT
CASE=R11-DEPLOY
echo "Evidence directory: $OUT"
set +e
( set -euo pipefail; preflight "$OLD"; quiet_shared ) > "$OUT/preflight.log" 2>&1
rc=$?
set -e
cat "$OUT/preflight.log"
((rc==0)) && [[ ! -e $OUT/STOP ]] || die 'old lab preflight failed; inspect evidence'
# Require all data entrances closed; even published Clear/idle is NOT sufficient
# for the two-file replacement window. No legal active or reserved resource.
quiet_install_window() {
    S bash -se <<'QUIET'
set -euo pipefail
l=$(/usr/local/libexec/nbd-server list)
[[ -n $l ]]
while IFS= read -r row; do
    [[ $row == port=* && $row == *' ownership=idle '* && $row == *' gate=unknown '* && $row == *' status=unavailable '* && $row != *'reason=unknown'* ]]
    [[ $row == *' publish=no protection=clear '* || $row == *' publish=yes protection=blocked '* || $row == *' publish=yes protection=held '* ]]
    p=${row#port=}; p=${p%% *}; [[ $p =~ ^[0-9]+$ ]]
    [[ -z $(ss -H -lnt "sport = :$p") ]]
done <<< "$l"
units=$(systemctl list-units --all --plain --no-legend 'nbd-export@*.service' 'nbd-export@*.socket' 'nbd-control@*.service')
while read -r u _; do
    [[ -n $u ]] || continue
    a=$(systemctl show -p ActiveState --value "$u")
    [[ $a == inactive || $a == failed ]]
    j=$(systemctl show -p Job --value "$u"); [[ -z $j || $j == 0 ]]
    if [[ $u == *.service ]]; then
        [[ $(systemctl show -p MainPID --value "$u") == 0 && $(systemctl show -p ControlPID --value "$u") == 0 ]]
    fi
done <<< "$units"
QUIET
}
quiet_install_window || die 'data/control native window not quiet'
all_persistent > "$OUT/authority.before"
echo "PLAN old=$OLD new=$PRODUCT target=$SERVER; two server scripts only; no unit/config/client/state changes"
if ((execute==0)); then echo 'Read-only preflight PASS; no remote file written or service changed.'; exit 0; fi
stage=$(S mktemp -d /usr/local/libexec/.nbd-r11.XXXXXXXX)
[[ $stage =~ ^/usr/local/libexec/\.nbd-r11\.[a-zA-Z0-9]{8}$ ]] || safety 'unexpected staging path'
printf 'stage=%s\n' "$stage" | tee "$OUT/stage"
old_s=$(git show "$OLD:server/usr/local/libexec/nbd-server" | sha256sum); old_s=${old_s%% *}
old_r=$(git show "$OLD:server/usr/local/libexec/nbd-resource.sh" | sha256sum); old_r=${old_r%% *}
new_s=$(git show "$PRODUCT:server/usr/local/libexec/nbd-server" | sha256sum); new_s=${new_s%% *}
new_r=$(git show "$PRODUCT:server/usr/local/libexec/nbd-resource.sh" | sha256sum); new_r=${new_r%% *}
S bash -c 'umask 077; cat > "$1"' bash "$stage/nbd-server" < server/usr/local/libexec/nbd-server
S bash -c 'umask 077; cat > "$1"' bash "$stage/nbd-resource.sh" < server/usr/local/libexec/nbd-resource.sh
free_client && observer_off && quiet_install_window || safety 'window changed after staging'
echo 'Begin replacement; if interrupted, do not start control/scan until both hashes and authority are verified.'
# No product state mutation; control/scan stay stopped if replacement fails.
S bash -se -- "$stage" "$old_s" "$old_r" "$new_s" "$new_r" <<'INSTALL'
set -euo pipefail
stage=$1; base=/usr/local/libexec
[[ $stage =~ ^/usr/local/libexec/\.nbd-r11\.[a-zA-Z0-9]{8}$ && -d $stage && ! -L $stage && $(stat -c %u:%a "$stage") == 0:700 ]]
hash_is() { local h; [[ -f $1 && ! -L $1 && $(stat -c %u:%g "$1") == 0:0 ]] && h=$(sha256sum "$1") && [[ ${h%% *} == "$2" ]]; }
hash_is "$base/nbd-server" "$2"; hash_is "$base/nbd-resource.sh" "$3"
hash_is "$stage/nbd-server" "$4"; hash_is "$stage/nbd-resource.sh" "$5"
bash -n "$stage/nbd-server"; bash -n "$stage/nbd-resource.sh"
cp -p -- "$base/nbd-server" "$stage/old.nbd-server"
cp -p -- "$base/nbd-resource.sh" "$stage/old.nbd-resource.sh"
systemctl stop nbd-control.socket nbd-scan.timer
systemctl stop nbd-scan.service nbd-observer-scan.service
for u in nbd-control.socket nbd-scan.timer nbd-scan.service nbd-observer-scan.service; do
    a=$(systemctl show -p ActiveState --value "$u")
    [[ $a == inactive || $a == failed ]]
    j=$(systemctl show -p Job --value "$u"); [[ -z $j || $j == 0 ]]
done
units=$(systemctl list-units --all --plain --no-legend 'nbd-export@*.service' 'nbd-export@*.socket' 'nbd-control@*.service')
while read -r u _; do
    [[ -n $u ]] || continue
    a=$(systemctl show -p ActiveState --value "$u"); [[ $a == inactive || $a == failed ]]
    j=$(systemctl show -p Job --value "$u"); [[ -z $j || $j == 0 ]]
    if [[ $u == *.service ]]; then
        [[ $(systemctl show -p MainPID --value "$u") == 0 && $(systemctl show -p ControlPID --value "$u") == 0 ]]
    fi
done <<< "$units"
hash_is "$base/nbd-server" "$2"; hash_is "$base/nbd-resource.sh" "$3"
chmod 755 "$stage/nbd-server"; chmod 644 "$stage/nbd-resource.sh"
mv -fT -- "$stage/nbd-resource.sh" "$base/nbd-resource.sh"
mv -fT -- "$stage/nbd-server" "$base/nbd-server"
hash_is "$base/nbd-server" "$4"; hash_is "$base/nbd-resource.sh" "$5"
sync -- "$base/nbd-server" "$base/nbd-resource.sh" "$base"
echo "FILES_REPLACED backups=$stage; control/scan still paused"
INSTALL
[[ ! -e $OUT/STOP ]] || safety 'replacement transport uncertain'
verify_code || safety 'new full code verification failed; keep control/scan paused'
all_persistent > "$OUT/authority.after"
cmp -s "$OUT/authority.before" "$OUT/authority.after" || safety 'persistent authority changed; keep control/scan paused'
S systemctl start nbd-control.socket nbd-scan.timer
installed_hashes > "$OUT/installed.sha256"
guard_shared
free_client && observer_off || safety 'client state changed'
echo "R11_DEPLOY_PASS product=$PRODUCT backups=$stage evidence=$OUT"
