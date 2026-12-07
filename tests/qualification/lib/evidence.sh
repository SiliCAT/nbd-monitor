# shellcheck shell=bash
# Evidence only; all remote scripts are read-only. Preserve raw snapshots separately.
case_clocks() {
    local s c
    s=$(S date +%s) || return 1
    c=$(C date +%s) || return 1
    [[ $s =~ ^[0-9]+$ && $c =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$s" > "$OUT/$CASE.server.since" || return 1
    printf '%s\n' "$c" > "$OUT/$CASE.client.since"
}
evidence_ports() {
    local p c image
    PORT_ARGS=()
    # Never let ssh/incus consume the ledger's stdin. Read all rows before transport.
    while IFS=$'\t' read -r -u 7 p c image; do
        [[ $c == "$CASE" ]] || continue
        [[ $p =~ ^[0-9]+$ && $p -ge 11040 && $p -le 11299 && $p != 11120 && -n $image ]] || return 1
        PORT_ARGS+=("$p" "$image")
    done 7< "$OUT/allocations.tsv"
}
capture_server() {
    local since=$1; shift
    S bash -se -- "$since" "$@" <<'SERVER'
# Use explicit error aggregation, including under a conditional caller.
set -uo pipefail
since=$1; shift
bad=0
units=(-u nbd-scan.service -u nbd-observer-scan.service -u 'nbd-control@*.service' -u nbd-initialize.service -u nbd-scan.timer -u nbd-control.socket)
printf 'SERVER_CLOCK '; date -Is || bad=1
printf 'SERVER_BOOT\n'; cat /run/nbd-server/boot || bad=1
while (($#)); do
    p=$1 image=$2; shift 2
    port_bad=0
    printf '===== port=%s image=%s =====\n' "$p" "$image"
    for f in /var/lib/nbd-server/resources/"$p".state /run/nbd-server/port-"$p"/publication /run/nbd-server/port-"$p"/ownership /run/nbd-server/port-"$p"/current /run/nbd-server/port-"$p"/*.state /run/nbd-server/port-"$p"/runs/*.state /run/nbd-observer/"$p".*.state; do
        if [[ -f $f ]]; then printf '%s\n' "--- $f"; cat "$f" || port_bad=1
        elif [[ -e $f || -L $f ]]; then printf 'UNREADABLE %s\n' "$f"; port_bad=1
        fi
    done
    for f in /var/lib/nbd-server/resources/"$p".state /run/nbd-server/port-"$p"/publication /run/nbd-server/port-"$p"/ownership /run/nbd-server/port-"$p"/current; do
        [[ -e $f || -L $f ]] || printf 'ABSENT %s\n' "$f"
    done
    # Historical manual review evidence is not a protection authority.
    if [[ -e /var/lib/nbd-server/resources/unlock || -L /var/lib/nbd-server/resources/unlock ]]; then
        if [[ ! -d /var/lib/nbd-server/resources/unlock || -L /var/lib/nbd-server/resources/unlock || $(stat -c %u:%a /var/lib/nbd-server/resources/unlock) != 0:700 ]]; then port_bad=1
        else
            for f in /var/lib/nbd-server/resources/unlock/*.audit; do
                [[ -e $f || -L $f ]] || continue
                if [[ ! -f $f || -L $f || $(stat -c %u:%a "$f") != 0:600 ]]; then port_bad=1; continue; fi
                if grep -Fxq "port=$p" "$f"; then printf '%s\n' "--- $f"; cat "$f" || port_bad=1; else [[ $? == 1 ]] || port_bad=1; fi
            done
        fi
    fi
    systemctl show "nbd-export@$p.service" "nbd-export@$p.socket" -p Id -p ActiveState -p SubState -p Result -p InvocationID -p MainPID -p ControlPID || port_bad=1
    units+=(-u "nbd-export@$p.service" -u "nbd-export@$p.socket")
    if ((port_bad)); then bad=1; else printf 'EVIDENCE_PORT_OK %s\n' "$p"; fi
done
# No per-unit tail cap, no -b (may cross a restart); old volatile journal can disappear.
if [[ $since =~ ^[0-9]+$ ]]; then
    journalctl --since="@$since" "${units[@]}" --no-pager -o short-iso-precise && echo EVIDENCE_SERVER_JOURNAL_OK || bad=1
else
    echo 'EVIDENCE_SERVER_WINDOW_MISSING'; bad=1
fi
exit "$bad"
SERVER
}
capture_client() {
    C bash -se -- "$1" <<'CLIENT'
set -uo pipefail
bad=0
printf 'CLIENT_CLOCK '; date -Is || bad=1
lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS /dev/nbd0 || bad=1
systemctl show nbd@nbd0.service nbd-monitor@nbd0.service -p Id -p ActiveState -p InvocationID -p Result -p ExecStopPost || bad=1
for f in /run/nbd-monitor/nbd0/{context,stopped,final}; do
    if [[ -f $f ]]; then echo "--- $f"; cat "$f" || bad=1
    elif [[ -e $f || -L $f ]]; then echo "UNREADABLE $f"; bad=1
    else echo "ABSENT $f"; fi
done
if [[ $1 =~ ^[0-9]+$ ]]; then
    journalctl --since="@$1" -u nbd@nbd0.service -u nbd-monitor@nbd0.service --no-pager -o short-iso-precise && echo EVIDENCE_CLIENT_JOURNAL_OK || bad=1
else
    echo EVIDENCE_CLIENT_WINDOW_MISSING; bad=1
fi
exit "$bad"
CLIENT
}
# Capture before controlled container restart, before volatile old journal can vanish.
evidence_before_restart() {
    local since
    evidence_ports || return 1
    since=$(cat "$OUT/$CASE.server.since") || return 1
    capture_server "$since" "${PORT_ARGS[@]}" > "$OUT/$CASE.server-before-restart.log" 2>&1 || return 1
    verify_port_receipts "$OUT/$CASE.server-before-restart.log" || return 1
    grep -Fxq EVIDENCE_SERVER_JOURNAL_OK "$OUT/$CASE.server-before-restart.log"
}
verify_port_receipts() {
    local log=$1 i p n
    for ((i=0;i<${#PORT_ARGS[@]};i+=2)); do
        p=${PORT_ARGS[i]}
        n=$(grep -Fxc "EVIDENCE_PORT_OK $p" "$log" || :)
        [[ $n == 1 ]] || return 1
    done
    n=$(grep -c '^EVIDENCE_PORT_OK ' "$log" || :)
    [[ $n == "$((${#PORT_ARGS[@]}/2))" ]]
}
evidence() {
    local since_s= since_c= s_rc=0 c_rc=0 complete=1 expected=0 observed=0
    if evidence_ports; then expected=$((${#PORT_ARGS[@]}/2)); else PORT_ARGS=(); complete=0; fi
    if [[ -f $OUT/$CASE.server.since ]]; then since_s=$(cat "$OUT/$CASE.server.since") || complete=0; fi
    if [[ -f $OUT/$CASE.client.since ]]; then since_c=$(cat "$OUT/$CASE.client.since") || complete=0; fi
    capture_server "$since_s" "${PORT_ARGS[@]}" > "$OUT/$CASE.server.log" 2>&1 || s_rc=$?
    capture_client "$since_c" > "$OUT/$CASE.client.log" 2>&1 || c_rc=$?
    observed=$(grep -c '^EVIDENCE_PORT_OK ' "$OUT/$CASE.server.log" || :)
    if ((s_rc || c_rc)); then complete=0; fi
    verify_port_receipts "$OUT/$CASE.server.log" || complete=0
    grep -Fxq EVIDENCE_SERVER_JOURNAL_OK "$OUT/$CASE.server.log" || complete=0
    grep -Fxq EVIDENCE_CLIENT_JOURNAL_OK "$OUT/$CASE.client.log" || complete=0
    local state=COMPLETE
    ((complete)) || state=INCOMPLETE
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$CASE" "$expected" "$observed" "$s_rc" "$c_rc" "$state" >> "$OUT/evidence.tsv" || return 1
    printf 'EVIDENCE %s %s ports=%s/%s server_rc=%s client_rc=%s\n' "$CASE" "$state" "$observed" "$expected" "$s_rc" "$c_rc"
    ((complete))
}
