#!/bin/bash
# R10 probe: observe two real pending TCP connections during an active QEMU.
# No NBD handshake/data sent, no service state changes or authority writes.
set -euo pipefail
export LC_ALL=C
umask 077
p=$1 image=$2 sid=$3 run=$4 token=$5
[[ $p =~ ^[0-9]+$ && $p -ge 11040 && $p -le 11299 && $p != 11120 ]]
[[ $image =~ ^/srv/images\.nbd/M2\.[a-zA-Z0-9]{8}/Q03-NQ-(NORMAL|FAULT)-[0-9]+\.qcow2$ ]]
[[ $sid =~ ^[a-f0-9]{32}$ && $run =~ ^[a-f0-9]{32}$ && $token =~ ^/tmp/M2-liveq\.[a-zA-Z0-9]{8}$ ]]
[[ -d $token && ! -L $token && $(stat -c %u:%a "$token") == 0:700 ]]
d=/run/nbd-server/port-$p; ps=/var/lib/nbd-server/resources/$p.state
unit=nbd-export@$p.service; sock=nbd-export@$p.socket
bad() { echo "LIVEQ INCONCLUSIVE: $*" >&2; exit 11; }
unsafe() { echo "LIVEQ SAFETY STOP: $*" >&2; exit 13; }
cleanup() { local rc=$?; trap - EXIT; exec 3>&- 4>&-; printf '%s\n' "$rc" > "$token/finished"; exit "$rc"; }
trap cleanup EXIT
prop() { systemctl show --no-pager -p "$2" --value "$1"; }
listener() {
    local hex; printf -v hex '%04X' "$p"
    awk -v h="$hex" '$2=="00000000:"h && $4=="0A"{print $10;n++} END{if(n!=1)exit 1}' /proc/net/tcp
}
queue() {
    local l; l=$(ss -H -lnt "sport = :$p") || return 1
    awk 'NF{n++;if($1!="LISTEN"||$2!~/^[0-9]+$/)bad=1; q=$2}END{if(n!=1||bad)exit 1;print q}' <<< "$l"
}
quiet() {
    local a m c j sa sub sj
    a=$(prop "$unit" ActiveState) && m=$(prop "$unit" MainPID) && c=$(prop "$unit" ControlPID) && j=$(prop "$unit" Job) &&
    sa=$(prop "$sock" ActiveState) && sub=$(prop "$sock" SubState) && sj=$(prop "$sock" Job) || return 1
    [[ ( $a == inactive || $a == failed ) && $m == 0 && $c == 0 && ( -z $j || $j == 0 ) && $sa == active && $sub == listening && ( -z $sj || $sj == 0 ) ]]
}
[[ -f $image && ! -L $image && -f $d/publication && ! -L $d/publication ]] || unsafe 'missing image/publication'
grep -Fxq "image=$image" "$d/publication" && grep -Fxq gate=open "$d/publication" &&
grep -Fxq protection=held "$ps" && grep -Fxq "protect_session=$sid" "$ps" &&
grep -Fxq kind=occupied "$d/ownership" && grep -Fxq "invocation=$run" "$d/ownership" &&
[[ $(cat "$d/current") == "$sid" && $(sed -n '3p' "$d/$sid.state") == "$run" && $(sed -n '6p' "$d/$sid.state") == active ]] || unsafe 'active authority mismatch'
pid=$(prop "$unit" MainPID)
[[ $pid =~ ^[1-9][0-9]*$ && $(prop "$unit" InvocationID) == "$run" && $(basename "$(readlink -f "/proc/$pid/exe")") == qemu-nbd ]] || unsafe 'active QEMU mismatch'
grep -Fxq "pid=$pid" "$d/ownership" || unsafe 'pid mismatch'
# Linux stat field 22, accounting for parenthesized comm.
start=$(sed 's/^.*) //' "/proc/$pid/stat" | awk '{print $20}')
grep -Fxq "start=$start" "$d/ownership" || unsafe 'start mismatch'
old=$(listener) || bad 'listener missing'
[[ $(queue) == 0 ]] || bad 'nonempty initial accept queue'
printf 'LIVEQ run=%s pid=%s start=%s listener=%s\n' "$run" "$pid" "$start" "$old"
# Read-only exact identity checks, no stop/kill in this helper.
original_live() {
    local s
    [[ -r /proc/$pid/stat ]] || return 1
    s=$(sed 's/^.*) //' "/proc/$pid/stat" 2>/dev/null | awk '{print $20}') || return 1
    [[ $s == "$start" ]]
}
exec 3<>"/dev/tcp/127.0.0.1/$p" || bad 'probe1 connect'
exec 4<>"/dev/tcp/127.0.0.1/$p" || bad 'probe2 connect'
# If QEMU accepts these connections instead, do NOT call this a FlushPending test.
for ((i=0;i<12;i++)); do
    original_live || bad 'original QEMU exited before trigger'
    n=$(queue) || bad 'queue observation failed'
    if [[ $n == 2 ]]; then break; fi
    sleep 0.25
done
ss -lntp "sport = :$p"; ss -ntp "sport = :$p"
[[ $n == 2 && $(queue) == 2 ]] && original_live || bad 'two probes not both pending while QEMU active'
printf 'LIVEQ_READY queue=2 uptime=%s\n' "$(cat /proc/uptime)"
: > "$token/ready"
# Track queue until original process exits. A drop while still live is separately
# logged; no claim of exclusively FlushPending if QEMU may have accepted.
early_drop=0
for ((i=0;i<300;i++)); do
    [[ ! -e $token/cancel ]] || bad 'operator cancelled probe'
    original_live || break
    n=$(queue) || { original_live && bad 'queue read while live'; break; }
    if [[ $n != 2 ]] && original_live; then
        printf 'LIVEQ queue_changed_while_live=%s uptime=%s\n' "$n" "$(cat /proc/uptime)"
        early_drop=1
    fi
    sleep 0.5
done
original_live && bad 'original QEMU did not exit inside probe window'
# Only the original service is expected. No new admission until probes closed.
for ((i=0;i<30;i++)); do
    quiet && break
    sleep 0.5
done
quiet || bad 'service/socket not settled'
[[ $(listener) == "$old" ]] || unsafe 'listener replaced without requested restart'
bytes_seen=0
for fd in 3 4; do
    rc=0
    timeout 5s dd bs=1 count=1 status=none <&"$fd" > "$token/$fd.byte" 2>"$token/$fd.err" || rc=$?
    bytes=$(wc -c < "$token/$fd.byte")
    printf 'LIVEQ_PROBE fd=%s rc=%s bytes=%s\n' "$fd" "$rc" "$bytes"
    cat "$token/$fd.err"
    if [[ $bytes != 0 ]]; then
        # A greeting is not evidence of actual NBD data access. It does mean
        # this connection was accepted and the queue-only premise is lost.
        bytes_seen=1; continue
    fi
    if [[ $rc == 0 ]]; then echo PEER_EOF
    elif [[ $rc == 1 ]] && grep -Fq 'Connection reset by peer' "$token/$fd.err"; then echo PEER_RESET
    else bad 'no definite peer close'; fi
done
[[ $(queue) == 0 ]] || bad 'nonempty final queue'
[[ $early_drop == 0 && $bytes_seen == 0 ]] || bad 'possible accepted connection; not a queue-only proof'
printf 'LIVEQ_PASS original_inode=%s final_inode=%s queue=2-to-0 raw_artifacts=%s\n' "$old" "$(listener)" "$token"
