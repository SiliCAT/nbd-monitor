# shellcheck shell=bash
# Fixed L1 only. No environment override of addresses, production paths or product.
readonly PRODUCT=c923c60050e419240ae24e6c3dd7ecede2d3fcac
readonly SERVER=ct:nbd-test-r04 CLIENT=silicat@172.16.16.190 DATA=172.19.19.38
readonly HIST=/srv/images.nbd/R04.E9t3Ymh1 SIZE=134217728
readonly SRV=/usr/local/libexec/nbd-server CLI=/usr/local/libexec/nbd-monitor
readonly PERSIST=/var/lib/nbd-server/resources RUNTIME=/run/nbd-server
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=10 -o ServerAliveCountMax=3 "$CLIENT")
die() { echo "STOP: $*" >&2; exit 2; }
fail() { echo "ASSERTION: $*" >&2; exit 10; }
uncertain() { echo "INCONCLUSIVE: $*" >&2; exit 11; }
blocked() { echo "BLOCKED: $*" >&2; exit 12; }
safety() { echo "SAFETY STOP: $*" >&2; touch "$OUT/STOP"; exit 13; }
# Timeouts only protect test orchestration, never replace product deadlines.
# On uncertain remote execution stop new mutations, because a remote child may survive.
transport_result() { local rc=$1; if [[ $rc == 124 || $rc == 137 || $rc == 255 ]]; then touch "$OUT/STOP"; fi; return "$rc"; }
S() { local rc=0; timeout 240s incus exec "$SERVER" -- "$@" || rc=$?; transport_result "$rc"; }
C() { local cmd rc=0; printf -v cmd '%q ' sudo -n "$@"; timeout 240s "${SSH[@]}" "$cmd" || rc=$?; transport_result "$rc"; }
N() { S "$SRV" "$@"; }
sid() { tr -d '-' < /proc/sys/kernel/random/uuid; }
field() { S sed -n "s/^$2=//p" "$1"; }
line() { S sed -n "${3}p" "$RUNTIME/port-$1/$2.state"; }
view() { local p=$1 v k; shift; v=$(N show "$p") || return 1; printf '%s\n' "$v"; for k in "$@"; do [[ " $v " == *" $k "* ]] || return 1; done; }
expect_view() { view "$@" || fail "view $*"; }
wait_view() { local i; for ((i=0;i<45;i++)); do view "$@" && return 0; [[ ! -e $OUT/STOP ]] || return 1; sleep 1; done; return 1; }
expect_reject() { local rc=0; "$@" || rc=$?; [[ ! -e $OUT/STOP ]] || safety 'transport failed'; [[ $rc == 1 ]] || fail "expected rc=1, got $rc: $*"; }
ctl() {
    local verb=$1 p=$2 id=$3; shift 3
    local r v kind returned run reason extra
    r=$(C timeout 12s bash -c 'exec 3<>"/dev/tcp/$1/11120"; shift; printf "%s\n" "$*" >&3; IFS= read -r r <&3; printf "%s\n" "$r"' bash "$DATA" 1 "$verb" "$p" "$id" "$@") || return 1
    echo "CONTROL $verb $p -> $r" >&2
    read -r v kind returned run reason extra <<< "$r"
    [[ $v == 1 && $returned == "$id" && ( $run == - || $run =~ ^[a-f0-9]{32}$ ) && $reason =~ ^[a-z_-]+$ && -z $extra ]] || return 1
    printf '%s\n' "$r"
}
reply() { local expected=$1 actual; shift; actual=$(ctl "$@") || uncertain "control $*"; [[ $actual == "$expected" ]] || fail "expected $expected got $actual"; }
hash_core() {
    S bash -se -- "$1" <<'HASH'
set -euo pipefail
p=$1; d=/run/nbd-server/port-$p
sha256sum /var/lib/nbd-server/resources/"$p".state
for f in "$d"/publication "$d"/ownership "$d"/current "$d"/*.state "$d"/runs/*.state; do [[ ! -f $f ]] || sha256sum "$f"; done
HASH
}
free_client() {
    C bash -se <<'FREE'
set -euo pipefail
[[ -b /dev/nbd0 && $(cat /sys/class/block/nbd0/size) == 0 && ! -e /sys/class/block/nbd0/pid ]]
[[ -z $(ls -A /sys/class/block/nbd0/holders) && -z $(lsblk -nr -o MOUNTPOINTS /dev/nbd0 | tr -d '[:space:]') ]]
a=$(systemctl show -p ActiveState --value nbd@nbd0.service)
[[ $a == inactive || $a == failed ]]
j=$(systemctl show -p Job --value nbd@nbd0.service)
[[ -z $j || $j == 0 ]]
FREE
}
observer_off() {
    local a; a=$(C systemctl show -p ActiveState --value nbd-monitor@nbd0.service) || return 1
    [[ $a == inactive || $a == failed ]]
}
history_hash() { S bash -se <<'HASH'
set -euo pipefail
for p in {10930..10937}; do sha256sum "/var/lib/nbd-server/resources/$p.state"; done
HASH
}
verify_code() {
    local f expected actual
    while IFS= read -r f; do
        [[ $f != server/etc/nbd-server.conf ]] || continue
        expected=$(git show "$PRODUCT:$f" | sha256sum); expected=${expected%% *}
        actual=$(S sha256sum "/${f#server/}"); actual=${actual%% *}
        [[ $actual == "$expected" && $(S stat -c %u:%g "/${f#server/}") == 0:0 ]] || return 1
    done < <(git ls-tree -r --name-only "$PRODUCT" server/)
    for f in etc/nbd-monitor.conf usr/local/libexec/nbd-monitor etc/systemd/system/nbd@.service.d/monitor.conf etc/systemd/system/nbd@.service.d/timeout.conf etc/systemd/system/nbd-monitor@.service; do
        expected=$(git show "$PRODUCT:client/$f" | sha256sum); expected=${expected%% *}
        actual=$(C sha256sum "/$f"); actual=${actual%% *}
        [[ $actual == "$expected" && $(C stat -c %u:%g "/$f") == 0:0 ]] || return 1
    done
}
# Verify historical definitions and immutable protection on every case; reject any foreign or unknown registry.
# New M2 resources must refer to explicit test directories; do not authorize orphan conflicts.
inventory() {
    S bash -se -- "$HIST" <<'INV' || return 1
set -euo pipefail
h=$1
awk -v h="$h" '
BEGIN{n=split("native core observer reserve expire close fault late",names)}
/^\[[0-9]+\]$/{p=substr($0,2,length($0)-2); if(seen[p]++)exit 1; next}
/^image = /{
  path=substr($0,9)
  if(p>=10930&&p<=10937){if(path!=h"/"names[p-10929]".qcow2")exit 1; ok[p]=1}
  else if(p<11040||p>11299||p==11120||path!~/^\/srv\/images\.nbd\/M2\.[a-zA-Z0-9]+\/[a-zA-Z0-9.-]+\.qcow2$/)exit 1
}
END{for(p=10930;p<=10937;p++)if(!ok[p])exit 1}' /etc/nbd-server.conf
INV
    local listing
    listing=$(N list) || return 1
    printf '%s\n' "$listing"
    # An unknown/orphan may conceal a shared conflict. Conservative stop, not a repair.
    [[ $listing != *'reason=unknown'* && $listing != *'resource_id=-'* ]] || return 1
}
guard_shared() {
    [[ ! -e $OUT/STOP ]] || safety 'previous shared stop'
    inventory || safety 'registry or resource authority unknown'
    [[ $(history_hash) == "$(cat "$OUT/history.sha256")" ]] || safety 'historical protection changed'
    S systemctl is-active --quiet nbd-initialize.service || safety 'initialize inactive'
    S systemctl is-active --quiet nbd-scan.timer || safety 'scan timer inactive'
    S systemctl is-active --quiet nbd-control.socket || safety 'control socket inactive'
    # Fail closed on code/unit files changed since the audited preflight.
    [[ $(installed_hashes) == "$(cat "$OUT/installed.sha256")" ]] || safety 'installed code or loaded unit layout changed'
    S findmnt --mountpoint /srv/images.nbd >/dev/null || safety 'image volume missing'
    [[ $(S ip -4 -o addr show scope global | awk '$4 ~ /^172\.19\.19\./ {split($4,a,"/"); print a[1]}') == "$DATA" ]] || safety 'server address changed'
}
installed_hashes() {
    S sha256sum /usr/local/libexec/nbd-server /usr/local/libexec/nbd-resource.sh /usr/local/libexec/nbd-observer.sh \
       /etc/systemd/system/nbd-{initialize.service,control.socket,control@.service,export@.socket,export@.service,scan.service,scan.timer,observer-scan.service} || return 1
    C sha256sum /usr/local/libexec/nbd-monitor /etc/nbd-monitor.conf \
       /etc/systemd/system/nbd@.service.d/{monitor.conf,timeout.conf} /etc/systemd/system/nbd-monitor@.service || return 1
    S systemctl cat nbd-initialize.service nbd-control.socket nbd-control@.service nbd-export@.socket nbd-export@.service nbd-scan.service nbd-scan.timer nbd-observer-scan.service || return 1
    C systemctl cat nbd@nbd0.service nbd-monitor@nbd0.service
}
preflight() {
    [[ $(S hostname) == nbd-test-r04 ]] || die 'server hostname mismatch'
    C hostname
    [[ $(C ip -4 -o addr show scope global | awk '$4 ~ /^172\.16\.16\.190\//{n++}END{print n+0}') == 1 ]] || die 'client address mismatch'
    [[ $(C hostname | tr '[:upper:]' '[:lower:]') == sandbox00 ]] || die 'client hostname mismatch'
    [[ $(C ip route get "$DATA") == *'src 172.19.19.190'* ]] || die 'client data route mismatch'
    [[ $(S ip -4 -o addr show scope global | awk '$4 ~ /^172\.19\.19\./{split($4,a,"/"); print a[1]}') == "$DATA" ]] || die 'server address mismatch'
    S findmnt --mountpoint /srv/images.nbd
    S findmnt -T "$PERSIST"
    S findmnt -T /etc
    S findmnt -T /run
    S df -h /srv/images.nbd "$PERSIST"
    S bash -se <<'TOOLS'
set -euo pipefail
for x in qemu-img bash flock sync ss stat sha256sum systemctl; do command -v "$x"; done
[[ -d /etc/nbd-observer.d && ! -L /etc/nbd-observer.d && $(stat -c %u:%a /etc/nbd-observer.d) == 0:700 ]]
TOOLS
    C bash -se <<'TOOLS'
set -euo pipefail
for x in /usr/sbin/nbd-client /usr/sbin/blockdev bash dd sha256sum systemctl; do command -v "$x"; done
systemctl cat nbd@nbd0.service nbd-monitor@nbd0.service
[[ -f /etc/nbdtab && ! -L /etc/nbdtab && $(stat -c %u /etc/nbdtab) == 0 ]]
# No automatic starts; all other active mappings are forbidden on this lab client.
[[ $(systemctl is-enabled nbd@nbd0.service 2>/dev/null || :) == disabled ]]
[[ $(systemctl is-enabled nbd-monitor@nbd0.service 2>/dev/null || :) == disabled ]]
awk '$1~/^nbd[0-9]+$/ && $1!="nbd0"{bad=1}END{exit bad}' /etc/nbdtab
for d in /sys/class/block/nbd*; do
    [[ -e $d ]] || continue
    [[ ${d##*/} =~ ^nbd[0-9]+$ ]] || continue
    [[ $(cat "$d/size") == 0 && ! -e $d/pid && -z $(ls -A "$d/holders") ]]
done
while read -r u _; do
    [[ -z $u ]] && continue
    a=$(systemctl show -p ActiveState --value "$u"); [[ $a == inactive || $a == failed ]]
done < <(systemctl list-units --all --plain --no-legend 'nbd@*.service' 'nbd-monitor@*.service')
TOOLS
    verify_code || die 'installed file hash mismatch'
    inventory || die 'registry baseline mismatch'
    for p in {10930..10934}; do view "$p" publish=no protection=clear ownership=idle || die "historical port $p changed"; done
    for p in {10935..10937}; do view "$p" publish=yes protection=blocked ownership=idle status=unavailable || die "historical protection $p changed"; done
    history_hash > "$OUT/history.sha256"
    installed_hashes > "$OUT/installed.sha256"
    S cat "$RUNTIME/boot"
    S systemctl show nbd-scan.service nbd-observer-scan.service -p After -p Before -p Wants
    C systemctl show nbd@nbd0.service -p ExecStart -p ExecStop -p ExecStartPre -p ExecStopPost
    local native_unit
    native_unit=$(C systemctl cat nbd@nbd0.service)
    [[ $native_unit == *'ExecStart=/usr/sbin/nbd-client %i'* && $native_unit == *'ExecStop=/usr/sbin/nbd-client -d /dev/%i'* ]] || die 'unexpected native template'
    [[ $(S systemctl show -p After --value nbd-observer-scan.service) == *nbd-scan.service* ]] || die 'observer ordering mismatch'
    guard_shared
    free_client || die 'nbd0 not confirmed free'
    observer_off || die 'observer not stopped'
    C cat /etc/nbdtab > "$OUT/nbdtab.before"
    # Accept only historical R04 mapping, blank, or a known previous M2 mapping to this exact lab.
    awk -v h="$DATA" '$1=="nbd0" {n++; if($2!=h || !($3~/^R04(NATIVE|CORE|OBS|RESERVE|EXPIRE|CLOSE|FAULT|LATE)$/ && $4~/^port=1093[0-7]$/ || $3~/^M2[0-9]+$/ && $4~/^port=11[0-2][0-9][0-9]$/))bad=1} END{exit bad||n>1}' "$OUT/nbdtab.before"
    echo 'PASS preflight: fixed lab, exact product, historical protection, idle device'
}
# Allocate before mutation; never select any existing state/lock/definition/socket.
allocate() {
    local p n
    for ((p=11040;p<=11299;p++)); do
        ((p!=11120)) || continue
        if awk -F '\t' -v p="$p" '$1==p{f=1}END{exit !f}' "$OUT/allocations.tsv"; then continue; fi
        if S bash -se -- "$p" <<'PORT'
set -euo pipefail
p=$1
for f in "/var/lib/nbd-server/resources/$p.state" "/run/nbd-server/port-$p" "/etc/nbd-observer.d/$p.conf"; do [[ ! -e $f && ! -L $f ]]; done
! grep -Fxq "[$p]" /etc/nbd-server.conf
[[ -z $(ss -H -lnt "sport = :$p") ]]
for unit in "nbd-export@$p.socket" "nbd-export@$p.service"; do
  a=$(systemctl show -p ActiveState --value "$unit"); [[ $a == inactive || $a == failed ]]
  j=$(systemctl show -p Job --value "$unit"); [[ -z $j || $j == 0 ]]
done
PORT
        then
            [[ ! -e $OUT/STOP ]] || safety 'allocation transport'
            P=$p; NAME=M2$p; IMAGE=$IMG/$CASE-$p.qcow2
            printf '%s\t%s\t%s\n' "$P" "$CASE" "$IMAGE" >> "$OUT/allocations.tsv"
            S bash -se -- "$IMAGE" <<'IMAGE'
set -euo pipefail
[[ ! -e $1 && ! -L $1 ]]
qemu-img create -f qcow2 "$1" 128M
IMAGE
            return 0
        fi
        [[ ! -e $OUT/STOP ]] || safety 'allocation transport'
    done
    blocked 'no unused experiment port'
}
add() { local mode=$1 observe=${2:-no} r; N add "$P" --image "$IMAGE" --export "$NAME" --mode "$mode"; expect_view "$P" publish=no protection=clear ownership=idle; if [[ $mode == managed ]]; then
    r=$(field "$PERSIST/$P.state" resource_id); [[ $r =~ ^[a-f0-9]{32}$ ]] || uncertain 'resource id'
    S bash -se -- "$P" "$r" "$observe" <<'OBS'
set -euo pipefail
umask 077
set -o noclobber
printf 'schema=1\nport=%s\nresource_id=%s\nobserve=%s\n' "$1" "$2" "$3" > "/etc/nbd-observer.d/$1.conf"
OBS
fi; }
new_resource() { allocate; add "$@"; }
publish() { N publish "$P"; expect_view "$P" publish=yes protection=clear ownership=idle status=available; }
unpublish() { N unpublish "$P"; expect_view "$P" publish=no protection=clear ownership=idle status=unavailable; }
bind_client() {
    free_client || blocked 'device busy'
    observer_off || blocked 'observer running'
    # Check actual publication and image, not just the capacity of a device.
    [[ $(field "$RUNTIME/port-$P/publication" image) == "$IMAGE" && $(field "$RUNTIME/port-$P/publication" export) == "$NAME" ]] || safety 'publication image mismatch'
    C bash -se -- "$DATA" "$P" "$NAME" <<'TAB'
set -euo pipefail
[[ -b /dev/nbd0 && $(cat /sys/class/block/nbd0/size) == 0 && ! -e /sys/class/block/nbd0/pid ]]
awk -v h="$1" '$1=="nbd0"{n++;if($2!=h||!($3~/^R04(NATIVE|CORE|OBS|RESERVE|EXPIRE|CLOSE|FAULT|LATE)$/&&$4~/^port=1093[0-7]$/||$3~/^M2[0-9]+$/&&$4~/^port=11[0-2][0-9][0-9]$/))bad=1} END{exit bad||n>1}' /etc/nbdtab
f=$(mktemp /etc/.nbdtab.M2.XXXXXXXX); trap 'rm -f -- "$f"' EXIT
awk '$1!="nbd0"' /etc/nbdtab > "$f"
printf 'nbd0 %s %s port=%s\n' "$1" "$3" "$2" >> "$f"
chmod --reference=/etc/nbdtab "$f"; chown --reference=/etc/nbdtab "$f"
mv -fT -- "$f" /etc/nbdtab
cat /etc/nbdtab
TAB
}
start_core() {
    bind_client
    C systemctl start nbd@nbd0.service
    expect_view "$P" protection=held ownership=occupied phase=active
    SESSION=$(S cat "$RUNTIME/port-$P/current")
    RUN=$(line "$P" "$SESSION" 3)
    NATIVE=$(C systemctl show -p InvocationID --value nbd@nbd0.service)
    [[ $SESSION =~ ^[a-f0-9]{32}$ && $RUN =~ ^[a-f0-9]{32}$ && $NATIVE =~ ^[a-f0-9]{32}$ ]] || safety 'invalid active identity'
    C bash -se -- "$SESSION" "$NATIVE" "$DATA" "$P" "$SIZE" <<'CONNECTED'
set -euo pipefail
mapfile -t a < /run/nbd-monitor/nbd0/context
[[ ${#a[@]} == 6 && ${a[1]} == "$2" && ${a[2]} == "$1" && ${a[3]} == "$3" && ${a[4]} == "$4" && ${a[5]} == admitted ]]
[[ $(blockdev --getsize64 /dev/nbd0) == "$5" && -r /sys/class/block/nbd0/pid ]]
CONNECTED
}
data_io() {
    expect_view "$P" protection=held ownership=occupied phase=active "session=$SESSION" "run=$RUN"
    [[ $(field "$RUNTIME/port-$P/publication" image) == "$IMAGE" ]] || safety 'data identity changed'
    C bash -se -- "$SIZE" "$NATIVE" "$SESSION" <<'IO'
set -euo pipefail
[[ $(systemctl show -p InvocationID --value nbd@nbd0.service) == "$2" && $(systemctl show -p ActiveState --value nbd@nbd0.service) == active ]]
mapfile -t a < /run/nbd-monitor/nbd0/context; [[ ${a[2]} == "$3" ]]
[[ $(blockdev --getsize64 /dev/nbd0) == "$1" && -r /sys/class/block/nbd0/pid ]]
[[ -z $(lsblk -nr -o MOUNTPOINTS /dev/nbd0 | tr -d '[:space:]') && -z $(ls -A /sys/class/block/nbd0/holders) ]]
f=$(mktemp -d /tmp/M2-io.XXXXXXXX); trap 'rm -rf -- "$f"' EXIT
dd if=/dev/urandom of="$f/w" bs=4096 count=1 status=none
dd if="$f/w" of=/dev/nbd0 bs=4096 seek=1024 count=1 conv=fsync,notrunc status=none
dd if=/dev/nbd0 of="$f/r" bs=4096 skip=1024 count=1 iflag=direct status=none
cmp "$f/w" "$f/r"; sha256sum "$f/w" "$f/r"
IO
}
stop_core() {
    C bash -se -- "$NATIVE" <<'STOP'
set -euo pipefail
[[ $(systemctl show -p InvocationID --value nbd@nbd0.service) == "$1" ]]
[[ -z $(lsblk -nr -o MOUNTPOINTS /dev/nbd0 | tr -d '[:space:]') && -z $(ls -A /sys/class/block/nbd0/holders) ]]
systemctl stop nbd@nbd0.service
STOP
    free_client || fail 'device did not release'
}
normal() {
    local f; f=$(C cat /run/nbd-monitor/nbd0/final)
    printf '%s\n' "$f"
    [[ $f == "$(printf '%s\n' "$NATIVE" "$SESSION" "$RUN" normal - success disconnected)" ]] || fail 'current client final mismatch'
    wait_view "$P" protection=clear ownership=idle status=available || fail 'normal server not clear'
    [[ $(field "$PERSIST/$P.state" receipt_kind) == normal && $(field "$PERSIST/$P.state" receipt_session) == "$SESSION" && $(field "$PERSIST/$P.state" receipt_run) == "$RUN" && $(line "$P" "$SESSION" 23) == done && $(field "$RUNTIME/port-$P/runs/$RUN.state" released) == yes ]] || fail 'normal receipt/handoff/release mismatch'
}
wait_deadline() {
    local d u now rem
    d=$(line "$1" "$2" 7); [[ $d =~ ^[1-9][0-9]*$ ]] || uncertain 'deadline missing'
    u=$(S awk '{print $1}' /proc/uptime); now=$((10#${u%.*}*100+10#${u#*.})); rem=$((d-now))
    ((rem<=12000)) || uncertain 'unexpected deadline'
    printf 'deadline_cs=%s now_cs=%s remaining_cs=%s\n' "$d" "$now" "$rem"
    if ((rem>0)); then sleep "$(((rem+99)/100+1))"; fi
}
evidence() {
    local p
    while IFS=$'\t' read -r p c image; do
        [[ $c == "$CASE" && $p =~ ^[0-9]+$ ]] || continue
        echo "===== port=$p image=$image ====="
        S bash -c 'p=$1; for f in /var/lib/nbd-server/resources/$p.state /run/nbd-server/port-$p/publication /run/nbd-server/port-$p/ownership /run/nbd-server/port-$p/current /run/nbd-server/port-$p/*.state /run/nbd-server/port-$p/runs/*.state /run/nbd-observer/$p.*.state; do [[ -f $f ]] || continue; echo "--- $f"; cat "$f"; done' bash "$p"
        S systemctl show "nbd-export@$p.service" -p ActiveState -p SubState -p Result -p InvocationID -p MainPID -p ControlPID
        S journalctl -b -u "nbd-export@$p.service" -u "nbd-export@$p.socket" --no-pager -n 40
    done < "$OUT/allocations.tsv"
    C lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS /dev/nbd0
    C systemctl show nbd@nbd0.service -p ActiveState -p InvocationID -p Result -p ExecStopPost
    C bash -c 'for f in /run/nbd-monitor/nbd0/{context,stopped,final}; do [[ ! -f $f ]] || { echo "--- $f"; cat "$f"; }; done'
    C journalctl -b -u nbd@nbd0.service -u nbd-monitor@nbd0.service --no-pager -n 35
    S journalctl -b -u nbd-scan.service -u nbd-observer-scan.service --no-pager -n 30
    S journalctl -b -u 'nbd-control@*.service' --no-pager -n 40
}

# Keep invocation unconditional: testing a function as an if/|| condition suppresses
# errexit in nested Bash functions. Return a classified result in parent variables.
execute_case() {
    local fn=$1 scope=$2 log=$3 post=0
    set +e
    ( set -euo pipefail
      guard_shared
      if [[ $scope == device || $scope == shared ]]; then free_client || blocked 'client_not_free'; fi
      "$fn"
    ) > "$log" 2>&1
    rc=$?
    ( set +e; evidence ) >> "$log" 2>&1
    # Check shared invariants even after the last case and after local failures.
    if [[ ! -e $OUT/STOP ]]; then
        ( set -euo pipefail; guard_shared ) >> "$log" 2>&1
        post=$?
        if ((post)); then touch "$OUT/STOP"; fi
    fi
    set -e
    case $rc in
        0) result=PASS reason=assertions_satisfied ;;
        10) result=FAIL reason=assertion_failed ;;
        11) result=INCONCLUSIVE reason=insufficient_evidence ;;
        12) result=BLOCKED reason=precondition_failed ;;
        13) result='SAFETY STOP'; reason=unsafe_state; touch "$OUT/STOP" ;;
        *) result=INCONCLUSIVE reason=unexpected_command_failure ;;
    esac
    if [[ -e $OUT/STOP ]]; then result='SAFETY STOP'; reason=shared_state_or_transport_uncertain; fi
}
