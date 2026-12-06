#!/bin/bash
# R08 real native queue probe. Invoked only by the fixed lab qualification runner.
# No writes to product state, no new units, no product test seam. Raw sockets send no data.
set -euo pipefail
export LC_ALL=C
umask 077
p=${1:-} image=${2:-} mode=${3:-}
[[ $p =~ ^[0-9]+$ && $p -ge 11040 && $p -le 11299 && $p != 11120 ]]
[[ $image =~ ^/srv/images\.nbd/M2\.[a-zA-Z0-9]{8}/Q03-NQ-[A-Z]+-[0-9]+\.qcow2$ ]]
[[ $mode == flush || $mode == stop-start || $mode == restart ]]
d=/run/nbd-server/port-$p
ps=/var/lib/nbd-server/resources/$p.state
unit=nbd-export@$p.service
sock=nbd-export@$p.socket
bad() { printf 'NQ INCONCLUSIVE: %s\n' "$*" >&2; exit 11; }
unsafe() { printf 'NQ SAFETY STOP: %s\n' "$*" >&2; exit 13; }
check() { "$@" || bad "check failed: $*"; }
# Every native operation is scoped to the newly allocated, exact registered image.
[[ -f $image && ! -L $image && -f $ps && ! -L $ps && -f $d/lock && ! -L $d/lock && -f $d/publication && ! -L $d/publication ]] || unsafe 'unsafe paths'
[[ $(stat -c %u "$ps") == 0 && $(stat -c %u "$d/lock") == 0 ]]
exec 7</run/nbd-server/registry.lock
flock -x -w 10 7 || bad 'G busy'
exec 8<"$d/lock"
flock -x -w 10 8 || bad 'R busy'
native_inflight=0
cleanup() {
    local rc=$?
    trap - EXIT
    exec 3>&- 4>&-
    flock -u 8 || :
    flock -u 7 || :
    if ((native_inflight)); then
        echo 'NQ SAFETY STOP: submitted native operation not confirmed settled' >&2
        exit 13
    fi
    exit "$rc"
}
trap cleanup EXIT
prop() { systemctl show --no-pager -p "$2" --value "$1"; }
quiet() {
    local a m c j
    a=$(prop "$unit" ActiveState) && m=$(prop "$unit" MainPID) && c=$(prop "$unit" ControlPID) && j=$(prop "$unit" Job) || return 1
    [[ ( $a == inactive || $a == failed ) && $m == 0 && $c == 0 && ( -z $j || $j == 0 ) ]]
}
nojob() { local j; j=$(prop "$1" Job) || return 1; [[ -z $j || $j == 0 ]]; }
down() {
    local a l; a=$(prop "$sock" ActiveState) && l=$(ss -H -lnt "sport = :$p") || return 1
    [[ ( $a == inactive || $a == failed ) && -z $l ]] && nojob "$sock" && quiet
}
up() {
    local a; a=$(prop "$sock" ActiveState) || return 1
    [[ $a == active ]] && nojob "$sock"
}
wait_for() {
    local i
    for ((i=0;i<20;i++)); do "$@" && return 0; sleep 0.25; done
    return 1
}
listener() {
    # IPv4 listener identity and queue. /proc/net/tcp: state 0A, inode field 10.
    local hex; printf -v hex '%04X' "$p"
    awk -v h="$hex" '$2=="00000000:"h && $4=="0A"{print $10;n++} END{if(n!=1)exit 1}' /proc/net/tcp
}
queued() {
    local l; l=$(ss -H -lnt "sport = :$p") || return 1
    printf '%s\n' "$l"
    awk 'NF{n++; if($1!="LISTEN" || $2<2)bad=1}END{exit(n!=1||bad)}' <<< "$l"
}
hashes() {
    local f
    sha256sum "$ps" "$d/publication" "$d/ownership" || return 1
    for f in "$d/current" "$d"/*.state "$d"/runs/*.state; do
        [[ ! -f $f ]] || sha256sum "$f" || return 1
    done
}
grep -Fxq "image=$image" "$d/publication" || unsafe 'publication image mismatch'
grep -Fxq mode=managed "$d/publication" || unsafe 'not managed'
grep -Fxq gate=open "$d/publication" || bad 'original gate not open'
grep -Fxq publish=yes "$ps" || unsafe 'not published'
[[ ! -e $d/transition && ! -L $d/transition ]] || unsafe 'unexpected transition'
rid=$(sed -n 's/^resource_id=//p' "$ps")
[[ $rid =~ ^[a-f0-9]{32}$ ]]
grep -Fxq "resource_id=$rid" "$d/publication" && grep -Fxq "resource_id=$rid" "$d/ownership" || unsafe 'identity mismatch'
for key in boot epoch publication; do
    value=$(sed -n "s/^$key=//p" "$d/publication")
    [[ $value =~ ^[a-f0-9]{32}$ ]] || unsafe "invalid $key"
    grep -Fxq "$key=$value" "$d/ownership" || unsafe "owner $key mismatch"
    if [[ $key != publication ]]; then grep -Fxq "$key=$value" /run/nbd-server/boot || unsafe "runtime $key mismatch"; fi
done
grep -Fxq mode=managed "$d/ownership" || unsafe 'owner mode'
identity=$(stat -Lc '%d:%i' -- "$image") || unsafe 'image identity unreadable'
grep -Fxq "dev=${identity%:*}" "$d/publication" && grep -Fxq "ino=${identity#*:}" "$d/publication" || unsafe 'image identity changed'
if [[ $mode == flush ]]; then
    grep -Fxq protection=clear "$ps" && grep -Fxq kind=idle "$d/ownership" && [[ ! -e $d/current ]] || unsafe 'flush precondition'
else
    grep -Fxq protection=blocked "$ps" && grep -Fxq protect_reason=server_exit_unconfirmed "$ps" || unsafe 'not the new fault sample'
    grep -Fxq kind=occupied "$d/ownership" || unsafe 'unexpected ownership'
    sid=$(sed -n 's/^protect_session=//p' "$ps")
    [[ $sid =~ ^[a-f0-9]{32}$ && $(cat "$d/current") == "$sid" ]] || unsafe 'fault identity'
    [[ $(sed -n '6p' "$d/$sid.state") == blocked && $(sed -n '15p' "$d/$sid.state") == failed ]] || unsafe 'fault state'
    for key in boot epoch publication session; do
        if [[ $key == session ]]; then value=$sid; else value=$(sed -n "s/^$key=//p" "$d/publication"); fi
        grep -Fxq "protect_$key=$value" "$ps" || unsafe "protected $key mismatch"
    done
    grep -Fxq "protect_image=$image" "$ps" || unsafe 'protected image mismatch'
    grep -Fxq "session=$sid" "$d/ownership" || unsafe 'protected owner mismatch'
fi
check quiet
check up
old=$(listener) || bad 'listener identity missing'
[[ $old =~ ^[1-9][0-9]*$ ]] || bad 'invalid inode'
baseline=$(hashes) || bad 'initial hash'
printf 'NQ mode=%s port=%s original_listener_inode=%s\n%s\n' "$mode" "$p" "$old" "$baseline"
# Two raw, same-host TCP probes are deliberately queued behind a held R.
# The product Export has not acquired a Run. No NBD negotiation is sent.
exec 3<>"/dev/tcp/127.0.0.1/$p" || bad 'probe1 connect'
exec 4<>"/dev/tcp/127.0.0.1/$p" || bad 'probe2 connect'
wait_for queued || bad 'two pending connections not observed'
# Observe the actual activated wrapper, NOT a QEMU. It is blocked before Acquire.
wrapper() {
    local pid args
    pid=$(prop "$unit" MainPID) || return 1
    [[ $pid =~ ^[1-9][0-9]*$ ]] || return 1
    args=$(tr '\0' ' ' < "/proc/$pid/cmdline") || return 1
    [[ $args == *"/usr/local/libexec/nbd-server export $p "* || $args == *"/usr/local/libexec/nbd-server export $p" ]] || return 1
    printf 'WRAPPER pid=%s cmdline=%s\n' "$pid" "$args"
}
wait_for wrapper || bad 'blocked export wrapper not observed'
[[ $(hashes) == "$baseline" ]] || unsafe 'authority changed while holding R'
# Stop/Restart is asynchronous ONLY to let go of R before systemd waits for Finish.
# Never call a blocking native stop/restart while holding R.
if [[ $mode == stop-start ]]; then
    native_inflight=1
    systemctl stop --no-block "$sock" || bad 'stop submission failed'
elif [[ $mode == restart ]]; then
    native_inflight=1
    systemctl restart --no-block "$sock" || bad 'restart submission failed'
fi
flock -u 8
# No admission is sent during this window. Existing protection/absence of admission
# rejects any wrapper that runs before systemd stops it.
if [[ $mode == stop-start ]]; then
    wait_for down || bad 'native stop did not finish'
    native_inflight=0
    printf 'NQ_STOP_BOUNDARY listener=absent protection=%s\n' "$(sed -n 's/^protection=//p' "$ps")"
    [[ $(hashes) == "$baseline" ]] || unsafe 'authority changed at stop boundary'
elif [[ $mode == restart ]]; then
    # Requiring a different inode + settled jobs avoids accepting the pre-restart listener.
    restored() { local x; x=$(listener) && [[ $x != "$old" ]] && up && quiet; }
    wait_for restored || bad 'restart not settled with new listener'
    native_inflight=0
else
    wait_for quiet || bad 'denied activation did not settle'
fi
# Distinguish received data (including NBD greeting), EOF, reset, timeout, unknown error.
# dd only consumes one byte, never sends traffic; LC_ALL=C makes reset diagnostic stable.
tmp=$(mktemp -d /tmp/M2-nq.XXXXXXXX)
probe_closed() {
    local fd=$1 rc=0
    timeout 5s dd bs=1 count=1 status=none <&"$fd" >"$tmp/$fd.byte" 2>"$tmp/$fd.err" || rc=$?
    printf 'NQ_PROBE fd=%s rc=%s bytes=%s\n' "$fd" "$rc" "$(wc -c < "$tmp/$fd.byte")"
    cat "$tmp/$fd.err"
    [[ ! -s $tmp/$fd.byte ]] || unsafe 'unauthorized data/greeting observed'
    if [[ $rc == 0 ]]; then echo 'PEER_EOF'
    elif [[ $rc == 1 ]] && grep -Fq 'Connection reset by peer' "$tmp/$fd.err"; then echo 'PEER_RESET'
    else bad 'no definite peer closure'; fi
}
probe_closed 3
probe_closed 4
exec 3>&- 4>&-
# Retain raw diagnostics on remote /tmp; all results also in local case log.
printf 'probe_artifacts=%s\n' "$tmp"
if [[ $mode == stop-start ]]; then
    # Deliberately separate the stop boundary from restoration. No simulated product
    # transition or claim of crash recovery; keep blocked on any failure.
    native_inflight=1
    systemctl start --no-block "$sock" || bad 'native restore submission failed; preserve Blocked'
    wait_for up || bad 'restore not settled'
    wait_for quiet || bad 'service not quiet after restore'
    native_inflight=0
fi
wait_for quiet || bad 'service not quiet'
flock -x -w 10 8 || bad 'R reacquire'
check quiet
check up
final=$(listener) || bad 'final listener missing'
if [[ $mode == flush ]]; then [[ $final == "$old" ]] || bad 'listener changed during FlushPending test'
else [[ $final != "$old" ]] || bad 'listener replacement not observed'; fi
[[ $(hashes) == "$baseline" ]] || unsafe 'authority changed across native experiment'
q=$(ss -H -lnt "sport = :$p") || bad 'final queue read'
printf '%s\n' "$q"
awk 'NF{n++;if($1!="LISTEN"||$2!=0)bad=1}END{exit(n!=1||bad)}' <<< "$q" || bad 'final queue not empty'
printf 'NQ_NATIVE_PASS mode=%s original_inode=%s final_inode=%s authority=unchanged\n' "$mode" "$old" "$final"
