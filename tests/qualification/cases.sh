# shellcheck shell=bash
# Stable IDs, Q coverage, affected scope, function, expected business.
# All cases use new resources; deferred rows are visible, not empty test placeholders.
CASES='Q01-STATIC|Q01,Q04|server|case_static|static add modify publish reject unpublish remove
Q01-ADD-RACE|Q01,Q04|server|case_add_race|concurrent distinct Add registry commits
Q04-ALIAS|Q04|server|case_alias|hardlink identity conflict rejection
Q03-RESERVE-RACE|Q03,Q05,Q10|server|case_reserve_race|real concurrent Admission and idempotence
Q09-EXPIRY|Q05,Q09,Q10|server|case_expiry|real 30s reservation and idle Scan
Q05-CORE|Q05,Q10,Q12|device|case_core|actual Core data and current normal receipt
Q05-REPLAY|Q05,Q09,Q10|device|case_replay|old Confirm cannot clear newer Held and exact historical expiry
Q08-OBSERVER|Q08,Q10|device|case_observer|real Observer crash Gap Recovery and Core normal
Q08-H-LOCK|Q08,Q09|device|case_h_lock|held observation lock does not block independent expiry
Q03-FAULT|Q03,Q07,Q10|device|case_fault|real QEMU abnormal exit and obsolete Unlock argument rejection
Q05-CLOSING|Q05,Q07,Q09|device|case_closing|actual raw native facts and real 120s close timeout
Q10-READONLY|Q09,Q10|server|case_readonly|Status show check do not advance an active reservation
Q09-SCALE|Q01,Q04,Q09|server|case_scale|eight distinct registered and published resources initial scale sample
Q09-HISTORY-RETIRE|Q05,Q09|device|case_history_retire|real normal history expiry and business triggered retirement
Q09-REPEAT|Q05,Q08,Q09,Q12|device|case_repeat|six consecutive actual Core cycles one resource
Q04-UNRELATED-R|Q03,Q04,Q09|device|case_unrelated_r|other resource lock held during actual normal exit
Q10-CONTROL-RETRY|Q05,Q10|shared|case_control_retry|controlled listener outage during actual admit and finalize
Q03-NQ-FLUSH|Q03,Q07|device|case_nq_flush|real pending TCP connections rejected and native FlushPending observed
Q03-NQ-RESET|Q03,Q07|shared|case_nq_reset|new Blocked sample native Stop Start and Restart comparison
Q06-INIT-RESTART|Q06,Q09|shared|case_init_restart|same Epoch ordinary Initialize restart
Q09-EVENT-EXPIRY|Q03,Q09,Q10|shared|case_event_expiry|paused Scan stale reservation and rejected actual Export
Q06-COLD|Q02,Q06|shared|case_cold|controlled container restart persistent identities
Q03-NQ-NORMAL|Q03,Q05,Q07|device|case_nq_normal|active QEMU pending TCP probes and normal exit
Q03-NQ-FAULT|Q03,Q07|device|case_nq_fault|active QEMU pending TCP probes and abnormal exit
Q03-PUBLISH-RACE|Q03,Q04|server|case_publish_race|concurrent Unpublish and Admission mutually exclusive
Q04-FOREIGN-FAULT|Q04,Q05|shared|case_foreign_fault|missing unused image while independent Core exits
Q08-LATE-HEARTBEAT|Q08,Q09|device|case_late_heartbeat|old Session heartbeat cannot refresh current observation
Q09-R-DEADLINE|Q03,Q09|server|case_r_deadline|real R hold across admission deadline
Q06-COLD-HELD|Q02,Q06,Q07|shared|case_cold_held|reserved Held preserved over controlled new epoch
Q07-REFUSE|Q07,Q05|device|case_unlock_refuse|real active and reserved Held reject valid resource Unlock
Q07-UNLOCK-IDLE|Q07,Q05|device|case_unlock_idle|new close timeout native release manual Clear same publication
Q07-UNLOCK-OCCUPIED|Q07,Q03|device|case_unlock_occupied|new failed QEMU conservative ownership manual release and Clear
Q07-LEGACY|Q07,Q06,Q02|shared|case_unlock_legacy|new legacy Blocked and Held across controlled epoch then legal Unlock
Q03-PUBLISH-REVERSE|Q03,Q04|server|case_publish_reverse|controlled closed Gate before actual socket stop and overlapping Admission
Q08-LATE-SNAPSHOT|Q08,Q09|device|case_late_snapshot|controlled old H write after genuine new Core starts
Q02-POWERLOSS|Q02,Q06|deferred|-|actual isolated storage power loss and target storage matrix
Q03-INDEPENDENT|Q03,Q04|deferred|-|second independent client and data queue matrix
Q07-RECOVERY|Q07|deferred|-|remaining full recovery matrix and separately approved historical samples
Q09-IO|Q02,Q09|deferred|-|real persistent I/O stalls and full deadline fault matrix
Q10-NETWORK|Q08,Q10|deferred|-|scoped packet loss keepalive and delayed traffic injection need reviewed window
Q10-CENTRAL|Q10|deferred|-|central log receiver evidence and agreed mapping
Q11-INSTALL|Q11|deferred|-|clean install repeat install migration rollback
Q12-NATIVE|Q03,Q12|deferred|-|clean Native systemd client and other target topology'
case_static() {
    new_resource native
    local rid; rid=$(field "$PERSIST/$P.state" resource_id)
    N modify "$P" --export "${NAME}X"
    [[ $(field "$PERSIST/$P.state" resource_id) == "$rid" ]] || fail 'Modify changed Resource ID'
    NAME=${NAME}X
    publish
    expect_reject N modify "$P" --mode managed
    expect_reject N remove "$P"
    local id; id=$(sid)
    reply "1 rejected $id - not_published" admit "$P" "$id" "$NAME" m2
    unpublish
    N remove "$P"
    S test ! -e "$PERSIST/$P.state" || fail 'retired persistent file remains'
    S test -f "$IMAGE" || safety 'Remove deleted external image'
    local listing; listing=$(N list); [[ " $listing " != *"port=$P "* ]] || fail 'empty runtime shell shown'
}
case_add_race() {
    allocate; local a=$P ai=$IMAGE an=$NAME
    allocate; local b=$P bi=$IMAGE bn=$NAME ja jb ra=0 rb=0
    N add "$a" --image "$ai" --export "$an" --mode native & ja=$!
    N add "$b" --image "$bi" --export "$bn" --mode native & jb=$!
    wait "$ja" || ra=$?; wait "$jb" || rb=$?
    echo "ADD_RACE rc=$ra,$rb"
    [[ $ra == 0 && $rb == 0 ]] || fail 'distinct concurrent Add did not both commit'
    expect_view "$a" protection=clear publish=no ownership=idle
    expect_view "$b" protection=clear publish=no ownership=idle
    [[ $(field "$PERSIST/$a.state" resource_id) != "$(field "$PERSIST/$b.state" resource_id)" ]] || safety 'duplicated identity'
    N remove "$a"; N remove "$b"
}
case_alias() {
    new_resource native; local a=$P original=$IMAGE
    allocate; local alias="$IMG/$CASE-$P.alias.qcow2"
    S ln -- "$original" "$alias"
    [[ $(S stat -Lc %d:%i "$original") == "$(S stat -Lc %d:%i "$alias")" ]] || uncertain 'alias not identical'
    local rc=0
    N add "$P" --image "$alias" --export "$NAME" --mode native || rc=$?
    [[ $rc != 0 ]] || safety 'same inode admitted under two resources'
    [[ $rc == 1 ]] || uncertain 'unexpected alias result'
    S test ! -e "$PERSIST/$P.state" || fail 'alias rejection left persistent state'
    N remove "$a"
}
reservation_close() {
    local id=$1
    reply "1 failed $id - export_not_started" close "$P" "$id" not_executed disconnected -
    expect_view "$P" protection=clear ownership=idle status=available phase=released
    [[ $(field "$PERSIST/$P.state" receipt_kind) == not_started && $(field "$PERSIST/$P.state" receipt_session) == "$id" && $(line "$P" "$id" 23) == done ]] || fail 'reservation receipt'
}
case_reserve_race() {
    new_resource managed; publish
    local a b ja jb x y w ra=0 rb=0 before
    a=$(sid); b=$(sid)
    ctl admit "$P" "$a" "$NAME" m2-a > "$OUT/$CASE.a" & ja=$!
    ctl admit "$P" "$b" "$NAME" m2-b > "$OUT/$CASE.b" & jb=$!
    wait "$ja" || ra=$?; wait "$jb" || rb=$?
    [[ $ra == 0 && $rb == 0 ]] || uncertain 'race transport'
    x=$(cat "$OUT/$CASE.a"); y=$(cat "$OUT/$CASE.b")
    if [[ $x == "1 admitted $a - -" && $y == "1 rejected $b - unavailable" ]]; then w=$a; who=m2-a
    elif [[ $y == "1 admitted $b - -" && $x == "1 rejected $a - unavailable" ]]; then w=$b; who=m2-b
    else
        [[ $x != *' admitted '* || $y != *' admitted '* ]] || safety 'two distinct admissions succeeded'
        fail "unexpected race: $x / $y"
    fi
    expect_view "$P" protection=held ownership=reserved "session=$w"
    before=$(hash_core "$P")
    reply "1 admitted $w - -" admit "$P" "$w" "$NAME" "$who"
    [[ $before == "$(hash_core "$P")" ]] || fail 'same admission retry mutated state'
    expect_reject N unpublish "$P"
    reservation_close "$w"; unpublish
}
case_expiry() {
    new_resource managed; publish
    local id; id=$(sid)
    reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2
    wait_deadline "$P" "$id"
    wait_view "$P" protection=clear ownership=idle phase=released status=available || fail 'idle expiry'
    [[ $(line "$P" "$id" 15) == not_started && $(line "$P" "$id" 16) == admission_timeout && $(line "$P" "$id" 23) == done ]] || fail 'expiry facts'
    [[ $(field "$PERSIST/$P.state" receipt_kind) == not_started ]] || fail 'expiry receipt'
    reply "1 rejected $id - session_used" admit "$P" "$id" "$NAME" m2
    unpublish
}
case_core() {
    new_resource managed no; publish; start_core
    expect_view "$P" observation=disabled
    data_io
    local r; r=$(C "$CLI" report nbd0)
    [[ $r == "port=$P status=unavailable reason=active" ]] || fail 'report active'
    stop_core; normal; unpublish
}
case_replay() {
    new_resource managed no; publish; start_core; data_io; stop_core; normal
    local old=$SESSION oldrun=$RUN new before r u ended now rem
    new=$(sid)
    reply "1 admitted $new - -" admit "$P" "$new" "$NAME" m2
    before=$(hash_core "$P")
    reply "1 complete $old $oldrun -" confirm "$P" "$old" "$oldrun"
    [[ $before == "$(hash_core "$P")" ]] || safety 'old Confirm changed newer Held'
    reservation_close "$new"
    ended=$(line "$P" "$old" 17); u=$(S awk '{print $1}' /proc/uptime)
    [[ $ended =~ ^[1-9][0-9]*$ ]] || uncertain 'old ended missing'
    now=$((10#${u%.*}*100+10#${u#*.})); rem=$((ended+15000-now))
    echo "replay_ended=$ended now=$now remaining_cs=$rem"
    ((rem<=15000)) || uncertain 'replay window invalid'
    if ((rem>0)); then sleep "$(((rem+99)/100+1))"; fi
    before=$(hash_core "$P")
    r=$(ctl confirm "$P" "$old" "$oldrun") || uncertain 'late historical control'
    [[ $r == "1 rejected $old "*" invalid_session" ]] || fail "historical response remained eligible: $r"
    [[ $before == "$(hash_core "$P")" ]] || fail 'late history modified current'
    unpublish
}
case_observer() {
    new_resource managed yes; publish; start_core
    C systemctl start nbd-monitor@nbd0.service
    wait_view "$P" observation=healthy protection=held ownership=occupied || fail 'observer startup'
    local before; before=$(hash_core "$P")
    # Kill only the exact optional worker (not Core or nbd-client).
    C bash -se <<'KILL'
set -euo pipefail
p=$(systemctl show -p MainPID --value nbd-monitor@nbd0.service)
[[ $p =~ ^[1-9][0-9]*$ ]]
grep -aFq '/usr/local/libexec/nbd-monitor' "/proc/$p/cmdline"
systemctl kill --kill-whom=main --signal=SIGKILL nbd-monitor@nbd0.service
KILL
    wait_view "$P" observation=gap protection=held ownership=occupied phase=active || fail 'gap after worker crash'
    [[ $before == "$(hash_core "$P")" ]] || safety 'observer crash changed core'
    data_io
    C systemctl start nbd-monitor@nbd0.service
    wait_view "$P" observation=healthy "session=$SESSION" "run=$RUN" || fail 'observer recovery'
    stop_core; normal
    C systemctl is-active --quiet nbd-monitor@nbd0.service || fail 'core stop stopped observer'
    C systemctl stop nbd-monitor@nbd0.service
    unpublish
}
lock_busy() {
    local rc=0
    S flock -xn -E 75 "$1" true || rc=$?
    [[ $rc == 75 ]] || fail "H lock conflict expected, rc=$rc"
}
case_h_lock() {
    new_resource managed yes; publish; start_core
    C systemctl start nbd-monitor@nbd0.service
    wait_view "$P" observation=healthy protection=held || fail 'observer not healthy'
    local a=$P ai=$IMAGE an=$NAME lock path token job i before id
    path=$(S bash -se -- "$a" "$SESSION" "$RUN" <<'FIND'
set -euo pipefail
shopt -s nullglob
f=(/run/nbd-observer/"$1".*."$2"."$3".state.lock)
[[ ${#f[@]} == 1 && -f ${f[0]} && ! -L ${f[0]} ]]
printf '%s\n' "${f[0]}"
FIND
)
    [[ $path == /run/nbd-observer/"$a".*.state.lock ]] || uncertain 'H path'
    token=$(S mktemp -d /tmp/M2-hold.XXXXXXXX)
    # Bounded lock holder waits for explicit release, with readiness handshake.
    S bash -se -- "$path" "$token" <<'HOLD' &
set -euo pipefail
exec 8<"$1"; flock -x -w 10 8
: > "$2/ready"
for ((i=0;i<180;i++)); do [[ ! -e $2/release ]] || exit 0; sleep 1; done
exit 1
HOLD
    job=$!
    trap 'S touch "$token/release" || touch "$OUT/STOP"; wait "$job" || : ' EXIT
    for ((i=0;i<15;i++)); do if S test -f "$token/ready"; then break; fi; sleep 1; done
    ((i<15)) || uncertain 'H lock handshake'
    lock_busy "$path"
    before=$(hash_core "$a")
    new_resource managed no; publish; id=$(sid)
    reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2
    wait_deadline "$P" "$id"
    wait_view "$P" protection=clear ownership=idle phase=released || fail 'expiry under H lock'
    lock_busy "$path"
    [[ $before == "$(hash_core "$a")" ]] || safety 'H contention changed active core'
    unpublish
    S touch "$token/release"; wait "$job" || uncertain 'H holder ended unexpectedly'
    trap - EXIT
    P=$a IMAGE=$ai NAME=$an
    wait_view "$P" observation=healthy || fail 'observation did not recover'
    data_io; stop_core; normal; C systemctl stop nbd-monitor@nbd0.service; unpublish
}
case_fault() {
    new_resource managed no; publish; start_core; data_io
    S bash -se -- "$P" "$IMAGE" "$RUN" <<'FAULT'
set -euo pipefail
p=$1; d=/run/nbd-server/port-$p; unit=nbd-export@$p.service
pid=$(systemctl show -p MainPID --value "$unit"); inv=$(systemctl show -p InvocationID --value "$unit")
[[ $pid =~ ^[1-9][0-9]*$ && $inv == "$3" ]]
grep -Fx "image=$2" "$d/publication"
grep -Fx "invocation=$inv" "$d/ownership"; grep -Fx "pid=$pid" "$d/ownership"
grep -Fx kind=occupied "$d/ownership"
grep -Fx protection=held "/var/lib/nbd-server/resources/$p.state"
[[ $(basename "$(readlink -f "/proc/$pid/exe")") == qemu-nbd ]]
systemctl kill --kill-whom=main --signal=SIGKILL "$unit"
FAULT
    wait_view "$P" protection=blocked status=unavailable || fail 'QEMU abnormal exit not blocked'
    local id r rc=0 f; id=$(sid)
    r=$(ctl admit "$P" "$id" "$NAME" m2-denied) || uncertain 'blocked admit'
    [[ $r == "1 rejected $id "* ]] || safety 'blocked new admission not rejected'
    expect_reject N unpublish "$P"
    expect_reject N unlock "$P" "$SESSION"
    C systemctl stop nbd@nbd0.service || rc=$?
    echo "FAULT_STOP_RC=$rc"
    free_client || fail 'fault client device remains'
    f=$(C cat /run/nbd-monitor/nbd0/final); printf '%s\n' "$f"
    [[ $f == "$(printf '%s\n' "$NATIVE" "$SESSION" "$RUN" failed server_exit_unconfirmed success disconnected)" ]] || fail 'failed identity/facts mismatch'
    expect_view "$P" protection=blocked status=unavailable
}
# Deliberate manual control path, not automatic client Finalize evidence.
case_closing() {
    new_resource managed no; publish; bind_client
    local id r run
    id=$(sid); reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2-manual
    C /usr/sbin/nbd-client nbd0
    expect_view "$P" protection=held ownership=occupied "session=$id"
    run=$(line "$P" "$id" 3); [[ $run =~ ^[a-f0-9]{32}$ ]] || uncertain 'native run'
    C bash -se -- "$SIZE" <<'DETACH'
set -euo pipefail
[[ $(blockdev --getsize64 /dev/nbd0) == "$1" && -r /sys/class/block/nbd0/pid ]]
[[ -z $(lsblk -nr -o MOUNTPOINTS /dev/nbd0 | tr -d '[:space:]') && -z $(ls -A /sys/class/block/nbd0/holders) ]]
/usr/sbin/nbd-client -d /dev/nbd0
DETACH
    free_client || fail 'manual detach not free'
    wait_view "$P" ownership=idle protection=held || fail 'native release not verified'
    [[ $(field "$RUNTIME/port-$P/runs/$run.state" released) == yes ]] || fail 'native release'
    reply "1 ready $id $run -" close "$P" "$id" success disconnected -
    wait_deadline "$P" "$id"
    wait_view "$P" protection=blocked ownership=idle phase=blocked || fail 'closing not blocked'
    reply "1 failed $id $run close_timeout" confirm "$P" "$id" "$run"
    expect_reject N unpublish "$P"
    [[ $(field "$PERSIST/$P.state" protect_reason) == close_timeout ]] || fail 'persistent timeout reason'
}
case_readonly() {
    new_resource managed; publish
    local id query before after
    id=$(sid); query=$(sid)
    reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2
    before=$(hash_core "$P")
    N show "$P"; N check "$P"
    reply "1 unavailable $query - reserved" status "$P" "$query"
    after=$(hash_core "$P")
    [[ $before == "$after" ]] || fail 'query changed core'
    reservation_close "$id"; unpublish
}
case_scale() {
    local -a ports=(); local i start=$SECONDS p
    for ((i=0;i<8;i++)); do new_resource managed; publish; ports+=("$P"); done
    echo "SCALE registered_published=8 setup_seconds=$((SECONDS-start))"
    S free -m; S du -sh "$RUNTIME" /run/nbd-observer "$PERSIST"; S df -h "$IMG" /run
    S systemctl show nbd-scan.service -p ExecMainStartTimestampMonotonic -p ExecMainExitTimestampMonotonic -p CPUUsageNSec -p MemoryPeak
    start=$SECONDS; N list; echo "LIST_SECONDS=$((SECONDS-start))"
    for p in "${ports[@]}"; do P=$p; unpublish; done
}
quiet_shared() {
    free_client || blocked 'shared window client not free'
    observer_off || blocked 'shared window observer not stopped'
    local listing; listing=$(N list) || safety 'list failure'
    local held
    # R10's exact, immutable, un-published legacy Held is the ONLY allowed
    # exception. It is not a live reservation; do not exempt any other Held.
    while IFS= read -r held; do
        [[ $held != *'protection=held'* ]] && continue
        [[ $held == 'port=11085 resource_id=fab2f0351a2845739e6a0a2fa3473666 publish=yes protection=held ownership=idle gate=unknown status=unavailable reason=held mode=managed phase=- session=- run=- observation=not_applicable' ]] || blocked 'unexpected held resource'
        [[ $(field "$PERSIST/11085.state" protect_epoch) != "$(field "$RUNTIME/boot" epoch)" ]] || blocked '11085 not legacy'
        S test ! -e "$RUNTIME/port-11085/publication" || blocked '11085 publication exists'
        S test ! -e "$RUNTIME/port-11085/current" || blocked '11085 current exists'
        [[ $(S systemctl show -p ActiveState --value nbd-export@11085.socket) == inactive ]] || blocked '11085 listener active'
        [[ $(S sha256sum "$PERSIST/11085.state") == 'e766aced83ca9614d9cbf5e971905ca13cc9913e6ce6979b89c52e75fdea83f1  /var/lib/nbd-server/resources/11085.state' ]] || safety '11085 fixed authority mismatch'
    done <<< "$listing"
    S bash -se <<'QUIET'
set -euo pipefail
while read -r u _; do
    [[ -n $u ]] || continue
    a=$(systemctl show -p ActiveState --value "$u")
    [[ $a == inactive || $a == failed ]]
    [[ $(systemctl show -p MainPID --value "$u") == 0 && $(systemctl show -p ControlPID --value "$u") == 0 ]]
    j=$(systemctl show -p Job --value "$u"); [[ -z $j || $j == 0 ]]
done < <(systemctl list-units --all --plain --no-legend 'nbd-export@*.service')
QUIET
}
all_persistent() { S bash -se <<'HASH'
set -euo pipefail
sha256sum /etc/nbd-server.conf /var/lib/nbd-server/resources/*.state
# Manual audit records are immutable and must survive a real new epoch too.
if [[ -e /var/lib/nbd-server/resources/unlock || -L /var/lib/nbd-server/resources/unlock ]]; then
    [[ -d /var/lib/nbd-server/resources/unlock && ! -L /var/lib/nbd-server/resources/unlock && $(stat -c %u:%a /var/lib/nbd-server/resources/unlock) == 0:700 ]]
    shopt -s nullglob
    for f in /var/lib/nbd-server/resources/unlock/*.audit; do
        [[ -f $f && ! -L $f && $(stat -c %u:%a "$f") == 0:600 ]]
        sha256sum "$f"
    done
fi
HASH
}
case_init_restart() {
    quiet_shared
    local before epoch
    epoch=$(field "$RUNTIME/boot" epoch); before=$(all_persistent)
    S systemctl restart nbd-initialize.service
    [[ $(field "$RUNTIME/boot" epoch) == "$epoch" && $(all_persistent) == "$before" ]] || safety 'ordinary init restart changed authority'
    guard_shared
}
case_event_expiry() {
    quiet_shared
    new_resource managed; publish; bind_client
    local id q before rc=0
    id=$(sid); q=$(sid)
    # Restore only the test infrastructure, never the resource state.
    trap 'S systemctl start nbd-scan.timer || touch "$OUT/STOP"' EXIT
    S systemctl stop nbd-scan.timer
    S systemctl stop nbd-scan.service nbd-observer-scan.service
    [[ $(S systemctl show -p ActiveState --value nbd-scan.timer) == inactive ]] || safety 'timer not stopped'
    reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2
    wait_deadline "$P" "$id"
    before=$(hash_core "$P")
    reply "1 unavailable $q - reserved" status "$P" "$q"
    [[ $before == "$(hash_core "$P")" ]] || fail 'overdue status mutated state'
    C /usr/sbin/nbd-client nbd0 || rc=$?
    echo "EXPIRED_EXPORT_RC=$rc"
    [[ $rc != 0 ]] || safety 'expired data export succeeded'
    free_client || safety 'expired export left client connected'
    expect_view "$P" protection=clear ownership=idle phase=released
    [[ $(line "$P" "$id" 15) == not_started && $(line "$P" "$id" 23) == done ]] || fail 'expired transaction facts'
    S systemctl start nbd-scan.timer
    trap - EXIT
    unpublish
}
case_cold() {
    quiet_shared
    new_resource managed; publish
    local before epoch i rc=0 blocked_ports p
    blocked_ports=$(N list | awk '/protection=blocked/{sub(/^port=/,"",$1);print $1}')
    epoch=$(field "$RUNTIME/boot" epoch); before=$(all_persistent)
    printf 'BEFORE_RESTART epoch=%s\n%s\n' "$epoch" "$before"
    # Capture volatile journal before restart; if incomplete, do not restart.
    evidence_before_restart || uncertain 'pre-restart evidence incomplete'
    # Only the fixed dedicated container, after all old evidence is logged.
    timeout 120s incus restart "$SERVER" || rc=$?
    [[ $rc == 0 ]] || safety "container restart rc=$rc"
    for ((i=0;i<30;i++)); do if S systemctl is-active --quiet nbd-initialize.service; then break; fi; sleep 2; done
    ((i<30)) || safety 'initialize not active after restart'
    [[ $(field "$RUNTIME/boot" epoch) != "$epoch" && $(all_persistent) == "$before" ]] || safety 'cold restart authority mismatch'
    guard_shared
    verify_code || safety 'code changed on restart'
    expect_view "$P" publish=yes protection=clear ownership=idle status=available
    for p in $blocked_ports; do
        expect_view "$p" protection=blocked status=unavailable
        [[ $(S systemctl show -p ActiveState --value "nbd-export@$p.socket") == inactive ]] || safety 'historical blocked listener opened'
    done
    start_core; data_io; stop_core; normal; unpublish
}

# Keep completed round facts before a subsequent round can retire them.
round_snapshot() {
    local tag=$1
    [[ $tag =~ ^[a-zA-Z0-9-]+$ ]] || return 1
    S bash -se -- "$P" "$SESSION" "$RUN" <<'ROUND' > "$OUT/$CASE.$tag.round"
set -euo pipefail
p=$1; d=/run/nbd-server/port-$p
printf 'Session=%s Run=%s\n' "$2" "$3"
for f in "/var/lib/nbd-server/resources/$p.state" "$d/ownership" "$d/publication" "$d/current" "$d/$2.state" "$d/runs/$3.state"; do
    [[ -f $f && ! -L $f ]]
    printf '%s\n' "--- $f"; cat "$f"
done
ROUND
    C cat /run/nbd-monitor/nbd0/final >> "$OUT/$CASE.$tag.round"
    printf 'ROUND_EVIDENCE %s session=%s run=%s native=%s\n' "$tag" "$SESSION" "$RUN" "$NATIVE"
}
case_history_retire() {
    new_resource managed no; publish; start_core; data_io; stop_core; normal
    local old=$SESSION oldrun=$RUN new ended u now rem i before r
    round_snapshot old
    ended=$(line "$P" "$old" 17)
    u=$(S awk '{print $1}' /proc/uptime)
    [[ $ended =~ ^[1-9][0-9]*$ ]] || uncertain 'history ended missing'
    now=$((10#${u%.*}*100+10#${u#*.})); rem=$((ended+15000-now))
    ((rem<=15000)) || uncertain 'unexpected replay window'
    if ((rem>0)); then sleep "$(((rem+99)/100+1))"; fi
    S test -f "$RUNTIME/port-$P/$old.state" || fail 'current terminal removed'
    S test -f "$RUNTIME/port-$P/runs/$oldrun.state" || fail 'current terminal native reference removed'
    before=$(hash_core "$P")
    reply "1 complete $old $oldrun -" confirm "$P" "$old" "$oldrun"
    [[ $before == "$(hash_core "$P")" ]] || fail 'current terminal replay mutated state'
    # Successful admission is the cleanup trigger; response may precede cleanup.
    new=$(sid)
    reply "1 admitted $new - -" admit "$P" "$new" "$NAME" m2-history
    # Keep the polling on the server to avoid consuming the real reservation window.
    S bash -se -- "$P" "$old" "$oldrun" <<'RETIRED' || fail 'eligible historical pair not retired'
set -euo pipefail
d=/run/nbd-server/port-$1
for ((i=0;i<10;i++)); do
    if [[ ! -e $d/$2.state && ! -L $d/$2.state && ! -e $d/runs/$3.state && ! -L $d/runs/$3.state ]]; then exit 0; fi
    sleep 1
done
exit 1
RETIRED
    expect_view "$P" protection=held ownership=reserved "session=$new"
    before=$(hash_core "$P")
    r=$(ctl confirm "$P" "$old" "$oldrun") || uncertain 'retired Confirm response'
    [[ $r == "1 rejected $old "*" invalid_session" ]] || fail 'retired Confirm not rejected'
    [[ $before == "$(hash_core "$P")" ]] || safety 'retired Confirm changed current'
    reservation_close "$new"; unpublish
}
case_repeat() {
    new_resource managed no; publish
    local i start=$SECONDS rid sid_set= run_set= inv_set=
    rid=$(field "$PERSIST/$P.state" resource_id)
    for ((i=1;i<=6;i++)); do
        start_core
        [[ " $sid_set " != *" $SESSION "* && " $run_set " != *" $RUN "* && " $inv_set " != *" $NATIVE "* ]] || safety 'reused native or managed identity'
        sid_set+=" $SESSION"; run_set+=" $RUN"; inv_set+=" $NATIVE"
        [[ $(field "$PERSIST/$P.state" resource_id) == "$rid" ]] || safety 'resource identity changed'
        data_io; stop_core; normal; round_snapshot "cycle-$i"
        printf 'CYCLE %s/6 elapsed=%ss\n' "$i" "$((SECONDS-start))"
    done
    S bash -se -- "$P" <<'COUNTS'
set -euo pipefail
d=/run/nbd-server/port-$1
shopt -s nullglob
s=("$d"/*.state); r=("$d"/runs/*.state)
printf 'remaining_sessions=%s remaining_runs=%s\n' "${#s[@]}" "${#r[@]}"
du -sh "$d" /run/nbd-observer /var/lib/nbd-server/resources
COUNTS
    unpublish
}
case_unrelated_r() {
    new_resource managed no; publish
    local a=$P token lock job i before
    before=$(hash_core "$a")
    new_resource managed no; publish; start_core; data_io
    lock="$RUNTIME/port-$a/lock"
    token=$(S mktemp -d /tmp/M2-rlock.XXXXXXXX)
    S bash -se -- "$lock" "$token" <<'HOLD' &
set -euo pipefail
exec 8<"$1"; flock -x -w 10 8
: > "$2/ready"
for ((i=0;i<210;i++)); do [[ ! -e $2/release ]] || exit 0; sleep 1; done
exit 1
HOLD
    job=$!
    trap 'S touch "$token/release" || touch "$OUT/STOP"; wait "$job" || :' EXIT
    for ((i=0;i<15;i++)); do if S test -f "$token/ready"; then break; fi; sleep 1; done
    ((i<15)) || uncertain 'R lock handshake'
    lock_busy "$lock"
    stop_core; normal
    lock_busy "$lock"
    S touch "$token/release"; wait "$job" || uncertain 'R holder ended unexpectedly'
    trap - EXIT
    [[ $before == "$(hash_core "$a")" ]] || safety 'unrelated R resource authority changed'
    unpublish
    P=$a; unpublish
}
# Shared listener failure, NOT packet loss or a lost-response experiment.
control_off() {
    S bash -se <<'OFF'
set -euo pipefail
systemctl stop nbd-control.socket
[[ $(systemctl show -p ActiveState --value nbd-control.socket) == inactive ]]
[[ -z $(ss -H -lnt 'sport = :11120') ]]
OFF
}
control_on() {
    S bash -se <<'ON'
set -euo pipefail
systemctl start nbd-control.socket
systemctl is-active --quiet nbd-control.socket
[[ -n $(ss -H -lnt 'sport = :11120') ]]
ON
}
case_control_retry() {
    quiet_shared
    new_resource managed no; publish; bind_client
    local pending old_native retry_session retry_native
    old_native=$(C systemctl show -p InvocationID --value nbd@nbd0.service)
    # Restore only infrastructure on exit; never force detach or clear protection.
    trap 'control_on || touch "$OUT/STOP"' EXIT
    control_off
    pending=$(C bash -se -- "$old_native" "$DATA" "$P" <<'ADMIT'
set -euo pipefail
old=$1; host=$2; port=$3
systemctl start --no-block nbd@nbd0.service
for ((i=0;i<12;i++)); do
    if [[ -f /run/nbd-monitor/nbd0/context ]]; then
        mapfile -t a < /run/nbd-monitor/nbd0/context
        if [[ ${#a[@]} == 6 && ${a[1]} != "$old" && ${a[1]} =~ ^[a-f0-9]{32}$ && ${a[2]} =~ ^[a-f0-9]{32}$ && ${a[3]} == "$host" && ${a[4]} == "$port" && ${a[5]} == pending ]]; then
            j=$(journalctl --no-pager -o cat "_SYSTEMD_INVOCATION_ID=${a[1]}")
            if [[ $j == *"session=${a[2]} event=admit_retry_begin "* ]]; then
                [[ $(cat /sys/class/block/nbd0/size) == 0 && ! -e /sys/class/block/nbd0/pid ]]
                printf '%s %s\n' "${a[1]}" "${a[2]}"; exit 0
            fi
        fi
    fi
    sleep 1
done
exit 11
ADMIT
    ) || { control_on || safety 'control restore failed'; uncertain 'admit retry not observed inside window'; }
    read -r retry_native retry_session <<< "$pending"
    [[ $retry_native =~ ^[a-f0-9]{32}$ && $retry_session =~ ^[a-f0-9]{32}$ ]] || uncertain 'retry identity invalid'
    echo "ADMIT_RETRY_NATIVE=$retry_native SESSION=$retry_session"
    control_on
    # Wait for the same original start; never invoke a second start.
    C bash -se -- "$retry_native" <<'ACTIVE'
set -euo pipefail
for ((i=0;i<20;i++)); do
    [[ $(systemctl show -p InvocationID --value nbd@nbd0.service) == "$1" ]] || exit 11
    a=$(systemctl show -p ActiveState --value nbd@nbd0.service)
    [[ $a != failed && $a != inactive ]] || exit 11
    [[ $a != active ]] || exit 0
    sleep 1
done
exit 11
ACTIVE
    verify_core_started
    [[ $SESSION == "$retry_session" && $NATIVE == "$retry_native" ]] || safety 'admit retry replaced identity'
    C bash -se -- "$NATIVE" "$SESSION" <<'LOG'
set -euo pipefail
j=$(journalctl --no-pager -o cat "_SYSTEMD_INVOCATION_ID=$1")
[[ $j == *"session=$2 event=admit_retry_recovered "* ]]
printf '%s\n' "$j" | grep -F "session=$2 event=admit_retry_recovered "
LOG
    data_io
    local listing
    listing=$(N list) || safety 'list failure'
    [[ $(awk '/protection=held/{n++}END{print n+0}' <<< "$listing") == 1 ]] || safety 'unexpected other Held'
    expect_view "$P" protection=held ownership=occupied "session=$SESSION" "run=$RUN"
    control_off
    C bash -se -- "$NATIVE" "$SESSION" <<'FINALIZE'
set -euo pipefail
[[ $(systemctl show -p InvocationID --value nbd@nbd0.service) == "$1" ]]
[[ -z $(lsblk -nr -o MOUNTPOINTS /dev/nbd0 | tr -d '[:space:]') && -z $(ls -A /sys/class/block/nbd0/holders) ]]
systemctl stop --no-block nbd@nbd0.service
for ((i=0;i<20;i++)); do
    j=$(journalctl --no-pager -o cat "_SYSTEMD_INVOCATION_ID=$1")
    if [[ $j == *"session=$2 event=close_retry_begin "* ]]; then
        [[ $(cat /sys/class/block/nbd0/size) == 0 && ! -e /sys/class/block/nbd0/pid ]]
        printf '%s\n' "$j" | grep -F "session=$2 event=close_retry_begin "
        exit 0
    fi
    sleep 1
done
exit 11
FINALIZE
    control_on
    C bash -se -- "$NATIVE" "$SESSION" <<'FINAL'
set -euo pipefail
for ((i=0;i<90;i++)); do
    a=$(systemctl show -p ActiveState --value nbd@nbd0.service)
    if [[ $a == inactive || $a == failed ]]; then
        j=$(journalctl --no-pager -o cat "_SYSTEMD_INVOCATION_ID=$1")
        [[ $j == *"session=$2 event=close_retry_recovered "* ]]
        printf '%s\n' "$j" | grep -F "session=$2 event=close_retry_recovered "
        [[ $a == inactive ]]; exit $?
    fi
    sleep 1
done
exit 11
FINAL
    free_client || fail 'client did not release after retry'
    normal; round_snapshot retry
    trap - EXIT
    unpublish
}

# NQ experiments operate only on fresh allocated images; never fabricate a product
# transition or perform Unlock on the frozen product.
nq_native() {
    local mode=$1 rc=0
    S bash -se -- "$P" "$IMAGE" "$mode" < "$HERE/lib/native-queue.sh" || rc=$?
    [[ ! -e $OUT/STOP ]] || safety 'NQ transport uncertainty'
    case $rc in
        0) ;;
        13) safety 'NQ native authority or unauthorized data violation' ;;
        *) uncertain "NQ $mode did not obtain conclusive evidence rc=$rc" ;;
    esac
}
case_nq_flush() {
    new_resource managed no; publish
    nq_native flush
    expect_view "$P" protection=clear ownership=idle status=available
    # Actual legal next round on the SAME resource after denied probes were closed.
    start_core; data_io; stop_core; normal; unpublish
}
case_nq_reset() {
    quiet_shared
    # Reuse exact R07 fault procedure on a NEW allocation, never the old samples.
    case_fault
    local before
    before=$(hash_core "$P")
    nq_native stop-start
    [[ $before == "$(hash_core "$P")" ]] || safety 'Stop/Start changed Blocked authority'
    nq_native restart
    [[ $before == "$(hash_core "$P")" ]] || safety 'Restart changed Blocked authority'
    expect_view "$P" protection=blocked ownership=occupied status=unavailable
    local id r; id=$(sid)
    r=$(ctl admit "$P" "$id" "$NAME" m2-nq) || uncertain 'post-reset denied admission transport'
    [[ $r == "1 rejected $id "* ]] || safety 'post-reset admission accepted'
    # Keep Blocked sample and its original Publication. No product Unlock exists.
}

# R10: real active QEMU queue, not the R08 denied-wrapper simulation.
case_nq_live() {
    local mode=$1 token job i rc=0 ready=0 old oldrun oldpub
    new_resource managed no; publish; start_core; data_io
    old=$SESSION; oldrun=$RUN; oldpub=$(field "$RUNTIME/port-$P/publication" publication)
    token=$(S mktemp -d /tmp/M2-liveq.XXXXXXXX)
    [[ $token =~ ^/tmp/M2-liveq\.[a-zA-Z0-9]{8}$ ]] || safety 'bad probe token'
    S bash -se -- "$P" "$IMAGE" "$SESSION" "$RUN" "$token" < "$HERE/lib/live-queue.sh" & job=$!
    trap 'S touch "$token/cancel" || touch "$OUT/STOP"; probe_rc=0; wait "$job" || probe_rc=$?; if [[ $probe_rc == 13 ]]; then touch "$OUT/STOP"; fi' EXIT
    for ((i=0;i<15;i++)); do
        if S test -f "$token/finished"; then break; fi
        if S test -f "$token/ready"; then ready=1; break; fi
        sleep 1
    done
    if ((ready==0)); then
        S touch "$token/cancel" || safety 'probe cancel failed'
        wait "$job" || rc=$?
        trap - EXIT
        [[ ! -e $OUT/STOP && $rc != 13 ]] || safety 'probe uncertain authority/transport'
        # No intended exit trigger yet. Close probes, then normal legitimate stop
        # of the known original client. Do not declare the target scenario PASS.
        stop_core; normal; unpublish
        uncertain "active accept queue not established rc=$rc"
    fi
    if [[ $mode == normal ]]; then
        stop_core
    else
        # Same strict fault target checks as R07, scoped to original live Run.
        S bash -se -- "$P" "$IMAGE" "$RUN" "$SESSION" <<'FAULT'
set -euo pipefail
p=$1; d=/run/nbd-server/port-$p; unit=nbd-export@$p.service
pid=$(systemctl show -p MainPID --value "$unit")
[[ $pid =~ ^[1-9][0-9]*$ && $(systemctl show -p InvocationID --value "$unit") == "$3" ]]
grep -Fx "image=$2" "$d/publication"
grep -Fx "invocation=$3" "$d/ownership"; grep -Fx "pid=$pid" "$d/ownership"
grep -Fx "session=$4" "$d/ownership"; grep -Fx kind=occupied "$d/ownership"
grep -Fx protection=held "/var/lib/nbd-server/resources/$p.state"
[[ $(cat "$d/current") == "$4" && $(basename "$(readlink -f "/proc/$pid/exe")") == qemu-nbd ]]
systemctl kill --kill-whom=main --signal=SIGKILL "$unit"
FAULT
        wait_view "$P" protection=blocked status=unavailable || fail 'fault did not block'
        local stop_rc=0
        C systemctl stop nbd@nbd0.service || stop_rc=$?
        echo "FAULT_STOP_RC=$stop_rc"
        free_client || safety 'fault client remains attached'
        [[ $(C cat /run/nbd-monitor/nbd0/final) == "$(printf '%s\n' "$NATIVE" "$SESSION" "$RUN" failed server_exit_unconfirmed success disconnected)" ]] || fail 'fault final mismatch'
    fi
    wait "$job" || rc=$?
    trap - EXIT
    [[ ! -e $OUT/STOP && $rc != 13 ]] || safety 'live queue authority/transport violation'
    [[ $(field "$RUNTIME/port-$P/publication" publication) == "$oldpub" ]] || safety 'publication changed'
    if [[ $mode == normal ]]; then
        normal; round_snapshot queue-normal
        if ((rc)); then unpublish; uncertain "queue-only evidence incomplete rc=$rc"; fi
        start_core
        [[ $SESSION != "$old" && $RUN != "$oldrun" ]] || safety 'old identity reused'
        data_io; stop_core; normal; unpublish
    else
        expect_view "$P" protection=blocked ownership=occupied status=unavailable "session=$old" "run=$oldrun"
        local id r; id=$(sid); r=$(ctl admit "$P" "$id" "$NAME" m2-nq-fault) || uncertain 'fault admission reply'
        [[ $r == "1 rejected $id "* ]] || safety 'fault admitted a new round'
        ((rc==0)) || uncertain "fault queue-only evidence incomplete rc=$rc"
    fi
}
case_nq_normal() { case_nq_live normal; }
case_nq_fault() { case_nq_live fault; }

case_publish_race() {
    new_resource managed no; publish
    local i id r a b ra rb
    for ((i=1;i<=3;i++)); do
        id=$(sid); ra=0; rb=0
        N unpublish "$P" > "$OUT/$CASE.$i.unpublish" 2>&1 & a=$!
        ctl admit "$P" "$id" "$NAME" m2-publish-race > "$OUT/$CASE.$i.admit" & b=$!
        wait "$a" || ra=$?; wait "$b" || rb=$?
        cat "$OUT/$CASE.$i.unpublish"
        [[ ! -e $OUT/STOP && $rb == 0 ]] || safety 'race transport uncertainty'
        r=$(cat "$OUT/$CASE.$i.admit")
        printf 'PUBLISH_RACE round=%s unpublish_rc=%s reply=%s\n' "$i" "$ra" "$r"
        if [[ $ra == 0 && $r == "1 admitted $id "* ]]; then safety 'conflicting successful authorizations'; fi
        if [[ $ra == 0 && $r == "1 rejected $id - not_published" ]]; then
            expect_view "$P" publish=no protection=clear ownership=idle status=unavailable
            [[ $(S systemctl show -p ActiveState --value "nbd-export@$P.socket") == inactive ]] || safety 'unpublished socket active'
        elif [[ $ra == 1 && $r == "1 admitted $id - -" ]]; then
            grep -Fq resource_in_use "$OUT/$CASE.$i.unpublish" || fail 'unexpected Unpublish refusal'
            expect_view "$P" publish=yes protection=held ownership=reserved "session=$id"
            reservation_close "$id"; unpublish
        else fail "unexpected race outcome rc=$ra reply=$r"; fi
        ((i==3)) || publish
    done
    # Both possible outcomes are legal; log actual winners, not pretend coverage.
}

case_foreign_fault() {
    new_resource managed no; publish
    local a=$P ai=$IMAGE before identity moved
    before=$(hash_core "$a"); identity=$(S stat -Lc %d:%i "$ai")
    moved="$ai.R10-hidden"
    new_resource managed no; publish; start_core; data_io
    # Deliberate path-only fault, on the exact fresh unused A image.
    local hide_rc=0
    S bash -se -- "$a" "$ai" "$moved" "$identity" <<'HIDE' || hide_rc=$?
set -euo pipefail
p=$1; d=/run/nbd-server/port-$p
exec 8<"$d/lock"; flock -x -w 10 8
grep -Fxq "image=$2" "$d/publication"
grep -Fxq protection=clear "/var/lib/nbd-server/resources/$p.state"
grep -Fxq kind=idle "$d/ownership"
[[ ! -e $d/current && -f $2 && ! -L $2 && ! -e $3 && ! -L $3 && $(stat -Lc %d:%i "$2") == "$4" ]]
a=$(systemctl show -p ActiveState --value "nbd-export@$p.service")
[[ $a == inactive || $a == failed ]]
[[ $(systemctl show -p MainPID --value "nbd-export@$p.service") == 0 && $(systemctl show -p ControlPID --value "nbd-export@$p.service") == 0 ]]
j=$(systemctl show -p Job --value "nbd-export@$p.service"); [[ -z $j || $j == 0 ]]
l=$(ss -H -lnt "sport = :$p"); awk 'NF{n++;if($1!="LISTEN"||$2!=0)bad=1}END{exit(n!=1||bad)}' <<< "$l"
mv -T -- "$2" "$3"
[[ ! -e $2 && $(stat -Lc %d:%i "$3") == "$4" ]]
HIDE
    ((hide_rc==0)) || safety "image-hide operation incomplete rc=$hide_rc; inspect before restoration"
    # Explicit restore only if exact same image and no transport uncertainty.
    restore_foreign() {
        [[ ! -e $OUT/STOP ]] || return 1
        S bash -se -- "$a" "$ai" "$moved" "$identity" <<'RESTORE'
set -euo pipefail
d=/run/nbd-server/port-$1
exec 8<"$d/lock"; flock -x -w 10 8
grep -Fxq "image=$2" "$d/publication"
grep -Fxq protection=clear "/var/lib/nbd-server/resources/$1.state"
grep -Fxq kind=idle "$d/ownership"
[[ ! -e $2 && ! -L $2 && -f $3 && ! -L $3 && $(stat -Lc %d:%i "$3") == "$4" ]]
mv -T -- "$3" "$2"
[[ $(stat -Lc %d:%i "$2") == "$4" ]]
RESTORE
    }
    trap 'restore_foreign || touch "$OUT/STOP"' EXIT
    expect_view "$a" status=unavailable reason=unknown
    local id r; id=$(sid)
    r=$(ctl admit "$a" "$id" "M2$a" m2-missing) || uncertain 'missing image reply'
    [[ $r == "1 rejected $id "* ]] || safety 'missing image admitted'
    data_io; stop_core; normal
    [[ $before == "$(hash_core "$a")" ]] || safety 'foreign fault altered authority'
    trap - EXIT
    restore_foreign || safety 'foreign image restore failed'
    expect_view "$a" status=available
    unpublish
    P=$a; unpublish
}

case_late_heartbeat() {
    new_resource managed yes; publish; start_core; data_io
    local old=$SESSION oldrun=$RUN before obs oldobs
    reply "1 active $SESSION $RUN -" heartbeat "$P" "$SESSION"
    wait_view "$P" observation=healthy || fail 'old heartbeat not applied'
    stop_core; normal; round_snapshot old-observer
    start_core; data_io
    [[ $SESSION != "$old" && $RUN != "$oldrun" ]] || safety 'observer identity reused'
    reply "1 active $SESSION $RUN -" heartbeat "$P" "$SESSION"
    wait_view "$P" observation=healthy || fail 'new heartbeat not applied'
    # No worker running; scanner can legitimately update gap at its own deadline.
    # Read the atomically replaced observation file and compare last_cs/source
    # rather than the whole file (the scanner may independently set gap).
    obs=$(S bash -se -- "$P" "$SESSION" "$RUN" <<'FIND'
set -euo pipefail
shopt -s nullglob
a=(/run/nbd-observer/"$1".*."$2"."$3".state)
[[ ${#a[@]} == 1 && -f ${a[0]} && ! -L ${a[0]} ]]
printf '%s\n' "${a[0]}"
FIND
)
    before=$(hash_core "$P")
    oldobs=$(S sed -n '/^last_cs=/p;/^last_source=/p' "$obs")
    [[ $oldobs == *last_source=heartbeat* ]] || fail 'new observation missing'
    local r; r=$(ctl heartbeat "$P" "$old") || uncertain 'late heartbeat reply'
    [[ $r == "1 rejected $old "*" invalid_session" ]] || fail "old heartbeat not rejected: $r"
    [[ $before == "$(hash_core "$P")" ]] || safety 'late heartbeat changed core'
    [[ $oldobs == "$(S sed -n '/^last_cs=/p;/^last_source=/p' "$obs")" ]] || fail 'old heartbeat refreshed new observation'
    reply "1 active $SESSION $RUN -" heartbeat "$P" "$SESSION"
    wait_view "$P" observation=healthy || fail 'current heartbeat recovery'
    data_io; stop_core; normal; unpublish
}

case_r_deadline() {
    new_resource managed no; publish
    local id
    id=$(sid); reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2-r-deadline
    # Acquire R promptly after actual admit. Real time measured inside server.
    local hold_rc=0
    S bash -se -- "$P" "$id" <<'HOLD' || hold_rc=$?
set -euo pipefail
p=$1; d=/run/nbd-server/port-$p; ps=/var/lib/nbd-server/resources/$p.state
exec 8<"$d/lock"; flock -x -w 5 8
[[ $(cat "$d/current") == "$2" && $(sed -n '6p' "$d/$2.state") == reserved ]]
grep -Fxq protection=held "$ps"
deadline=$(sed -n '7p' "$d/$2.state")
tick() { local u; read -r u _ < /proc/uptime; now=$((10#${u%.*}*100+10#${u#*.})); }
tick
[[ $deadline =~ ^[1-9][0-9]*$ && $now -lt $deadline && $((deadline-now)) -le 3000 ]]
before=$(sha256sum "$ps" "$d/current" "$d/$2.state" "$d/ownership")
echo "R_DEADLINE_HELD start=$now deadline=$deadline"
# Hold past expiry and at least two nominal scan intervals.
while :; do tick; ((now>=deadline+1200)) && break; sleep 0.5; done
[[ $before == "$(sha256sum "$ps" "$d/current" "$d/$2.state" "$d/ownership")" ]] || { echo 'authority mutated under R'; exit 13; }
echo "R_DEADLINE_RELEASE now=$now deadline=$deadline"
HOLD
    [[ $hold_rc != 13 ]] || safety 'authority mutated under R'
    ((hold_rc==0)) || uncertain "R deadline hold rc=$hold_rc"
    wait_view "$P" protection=clear ownership=idle phase=released status=available || fail 'no expiry after R release'
    [[ $(line "$P" "$id" 16) == admission_timeout && $(line "$P" "$id" 23) == done && $(field "$PERSIST/$P.state" receipt_session) == "$id" && $(field "$PERSIST/$P.state" receipt_kind) == not_started ]] || fail 'deadline release mismatch'
    reply "1 rejected $id - session_used" admit "$P" "$id" "$NAME" m2-r-deadline
    unpublish
}

case_cold_held() {
    quiet_shared
    new_resource managed no; publish
    local id epoch before rc=0 i p blocked_ports r
    blocked_ports=$(N list | awk '/protection=blocked/{sub(/^port=/,"",$1);print $1}')
    # No active NBD device; stop only scan infrastructure to avoid a normal
    # expiry before the planned cold restart, not changing any deadline.
    local restarting=0
    trap 'if ((restarting)) || [[ -e $OUT/STOP ]]; then touch "$OUT/STOP"; else S systemctl start nbd-scan.timer || touch "$OUT/STOP"; fi' EXIT
    S systemctl stop nbd-scan.timer
    S systemctl stop nbd-scan.service nbd-observer-scan.service
    [[ $(S systemctl show -p ActiveState --value nbd-scan.timer) == inactive ]] || safety 'scan timer still active'
    id=$(sid); reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2-cold-held
    expect_view "$P" protection=held ownership=reserved phase=reserved "session=$id"
    epoch=$(field "$RUNTIME/boot" epoch); before=$(all_persistent)
    printf 'COLD_HELD_BEFORE epoch=%s session=%s\n%s\n' "$epoch" "$id" "$before"
    evidence_before_restart || uncertain 'pre-restart held evidence incomplete'
    # Recheck exact persistent reservation immediately before restart.
    [[ $(field "$PERSIST/$P.state" protect_session) == "$id" && $(field "$PERSIST/$P.state" protection) == held ]] || safety 'held disappeared before cold restart'
    free_client || safety 'client active before cold restart'
    restarting=1
    timeout 120s incus restart "$SERVER" || rc=$?
    [[ $rc == 0 ]] || safety "container restart rc=$rc"
    for ((i=0;i<30;i++)); do if S systemctl is-active --quiet nbd-initialize.service; then break; fi; sleep 2; done
    ((i<30)) || safety 'initialize not active'
    [[ $(field "$RUNTIME/boot" epoch) != "$epoch" && $(all_persistent) == "$before" ]] || safety 'cold held persistent authority changed'
    S systemctl start nbd-scan.timer
    trap - EXIT
    guard_shared; verify_code || safety 'code changed on restart'
    expect_view "$P" publish=yes protection=held ownership=idle status=unavailable phase=-
    S test ! -e "$RUNTIME/port-$P/current" || safety 'old current resurrected'
    S test ! -e "$RUNTIME/port-$P/$id.state" || safety 'old session resurrected'
    S test ! -e "$RUNTIME/port-$P/publication" || safety 'legacy held republished'
    [[ $(S systemctl show -p ActiveState --value "nbd-export@$P.socket") == inactive ]] || safety 'held listener active'
    for p in $blocked_ports; do
        expect_view "$p" protection=blocked status=unavailable
        [[ $(S systemctl show -p ActiveState --value "nbd-export@$p.socket") == inactive ]] || safety 'historical blocked listener opened'
    done
    local new; new=$(sid); r=$(ctl admit "$P" "$new" "$NAME" m2-cold-new) || uncertain 'legacy held admission reply'
    [[ $r == "1 rejected $new "* ]] || safety 'legacy Held admitted'
    [[ $(all_persistent) == "$before" ]] || safety 'rejected legacy request changed persistence'
    echo "COLD_HELD_PASS new_epoch=$(field "$RUNTIME/boot" epoch) preserved_session=$id"
}

# R11 positive Unlock cases may act only on a freshly allocated resource of
# THIS case; old historical samples (including 11085) are never authorized.
unlock_target() {
    [[ $CASE == Q07-* && $P =~ ^[0-9]+$ && $P != 11041 && $P != 11052 && $P != 11053 && $P != 11078 && $P != 11085 &&
       $IMAGE == "$IMG/$CASE-$P.qcow2" ]] || safety 'invalid Unlock target'
    grep -Fxq "$(printf '%s\t%s\t%s' "$P" "$CASE" "$IMAGE")" "$OUT/allocations.tsv" || safety 'Unlock outside allocation ledger'
}
unlock_must_deny() {
    unlock_target
    local rc=0 before
    before=$(hash_core "$P")
    N unlock "$P" "$@" || rc=$?
    [[ ! -e $OUT/STOP && $rc != 0 ]] || safety 'illegal Unlock accepted or transport uncertain'
    [[ $rc == 1 ]] || uncertain "unexpected Unlock refusal rc=$rc"
    [[ $before == "$(hash_core "$P")" ]] || safety 'refused Unlock changed authority'
}
case_unlock_refuse() {
    new_resource managed no; publish
    start_core; data_io
    unlock_must_deny
    unlock_must_deny "$SESSION"
    data_io; stop_core; normal
    unlock_must_deny
    local id; id=$(sid)
    reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2-unlock-refuse
    # One remote batch to keep the genuine 30s reservation window.
    unlock_target
    local rc=0
    S bash -se -- "$P" "$id" <<'RESERVED' || rc=$?
set -euo pipefail
p=$1; d=/run/nbd-server/port-$p; ps=/var/lib/nbd-server/resources/$p.state
[[ $(cat "$d/current") == "$2" && $(sed -n '6p' "$d/$2.state") == reserved ]]
deadline=$(sed -n '7p' "$d/$2.state")
tick() { local u; read -r u _ < /proc/uptime; now=$((10#${u%.*}*100+10#${u#*.})); }
tick; ((now<deadline)) || exit 11
before=$(sha256sum "$ps" "$d/ownership" "$d/current" "$d/$2.state")
rc=0; /usr/local/libexec/nbd-server unlock "$p" || rc=$?
[[ $rc != 0 ]] || exit 13
[[ $rc == 1 ]] || exit 11
tick; ((now<deadline)) || exit 11
[[ $before == "$(sha256sum "$ps" "$d/ownership" "$d/current" "$d/$2.state")" ]] || exit 13
echo 'UNLOCK_RESERVED_DENIED'
RESERVED
    [[ ! -e $OUT/STOP && $rc != 13 ]] || safety 'reserved Unlock safety failure'
    ((rc==0)) || uncertain "reserved negative test rc=$rc"
    reservation_close "$id"; unpublish
}
unlock_listener() {
    S bash -se -- "$P" <<'LISTENER'
set -euo pipefail
printf -v hex '%04X' "$1"
awk -v h="$hex" '$2=="00000000:"h && $4=="0A"{print $10;n++}END{if(n!=1)exit 1}' /proc/net/tcp
LISTENER
}
# Capture the original and later independently named audit; receipt is checked
# separately, so a pre-commit audit never masquerades as successful Unlock.
unlock_apply() {
    local oldsid=$1 oldrun=$2 kind=$3 original=$4 basis=$5 raw=$6
    local path b e p rid epoch reason rc=0 v
    unlock_target
    free_client || safety 'Unlock external test client not free'
    observer_off || safety 'Unlock observer not stopped'
    [[ $(field "$PERSIST/$P.state" protect_session) == "$oldsid" && $(field "$PERSIST/$P.state" protection) == "$original" &&
       $(field "$PERSIST/$P.state" protect_image) == "$IMAGE" ]] || safety 'protected object mismatch before Unlock'
    b=$(field "$PERSIST/$P.state" protect_boot); e=$(field "$PERSIST/$P.state" protect_epoch)
    p=$(field "$PERSIST/$P.state" protect_publication); rid=$(field "$PERSIST/$P.state" resource_id)
    epoch=$(field "$RUNTIME/boot" epoch); reason=$(field "$PERSIST/$P.state" protect_reason)
    for v in "$b" "$e" "$p" "$rid" "$oldsid" "$epoch"; do [[ $v =~ ^[a-f0-9]{32}$ ]] || safety 'invalid Unlock evidence identity'; done
    path="$PERSIST/unlock/$rid.$b.$e.$p.$oldsid.$epoch.audit"
    S test ! -e "$path" || safety 'unexpected prior audit in new sample'
    S cat "$PERSIST/$P.state" > "$OUT/$CASE.$P.protection-before"
    S systemctl show --all "nbd-export@$P.service" -p ActiveState -p SubState -p MainPID -p ControlPID -p Job -p ControlGroup -p KillMode -p SendSIGKILL
    S systemctl show --all "nbd-export@$P.socket" -p ActiveState -p SubState -p Job -p Accept -p FlushPending
    S ss -H -ant "sport = :$P"
    N unlock "$P" > "$OUT/$CASE.$P.unlock.log" 2>&1 || rc=$?
    cat "$OUT/$CASE.$P.unlock.log"
    [[ ! -e $OUT/STOP ]] || safety 'Unlock transport uncertain'
    if ((rc)); then
        if grep -Eq 'unlock_native_not_quiet|unlock_handoff_native_not_quiet' "$OUT/$CASE.$P.unlock.log"; then
            uncertain 'native quiet boundary not established; preserve sample, no automatic retry'
        fi
        fail "Unlock returned rc=$rc"
    fi
    [[ $(field "$PERSIST/$P.state" receipt_kind) == "$kind" && $(field "$PERSIST/$P.state" receipt_session) == "$oldsid" &&
       $(field "$PERSIST/$P.state" receipt_run) == "$oldrun" && $(field "$PERSIST/$P.state" receipt_boot) == "$b" &&
       $(field "$PERSIST/$P.state" receipt_epoch) == "$e" && $(field "$PERSIST/$P.state" receipt_publication) == "$p" ]] || safety 'Unlock receipt identity mismatch'
    S bash -se -- "$path" "$P" "$rid" "$oldsid" "$oldrun" "$original" "$reason" "$basis" "$raw" "$b" "$e" "$p" "$epoch" "$IMAGE" <<'AUDIT' > "$OUT/$CASE.$P.audit"
set -euo pipefail
f=$1
[[ -f $f && ! -L $f && $(stat -c %u:%a "$f") == 0:600 ]]
for expected in "port=$2" "resource_id=$3" "protect_session=$4" "run=$5" "protection=$6" "protect_reason=$7" "basis=$8" "released=$9" "protect_boot=${10}" "protect_epoch=${11}" "protect_publication=${12}" "audit_epoch=${13}" "protect_image=${14}" uid=0; do
    grep -Fxq "$expected" "$f"
done
cat "$f"
AUDIT
    cat "$OUT/$CASE.$P.audit"
    echo "UNLOCK_AUDIT_OK port=$P kind=$kind session=$oldsid run=$oldrun"
}
unlock_manual_round() {
    local oldsid=$1 oldrun=$2 basis=$3 raw=$4 inode pub rh orig after
    expect_view "$P" protection=blocked phase=blocked "session=$oldsid" "run=$oldrun"
    inode=$(unlock_listener); [[ $inode =~ ^[1-9][0-9]*$ ]] || uncertain 'original listener missing'
    pub=$(S sha256sum "$RUNTIME/port-$P/publication")
    rh=$(S sha256sum "$RUNTIME/port-$P/runs/$oldrun.state")
    orig=$(S sed '6d;23d' "$RUNTIME/port-$P/$oldsid.state")
    unlock_apply "$oldsid" "$oldrun" manual blocked "$basis" "$raw"
    expect_view "$P" publish=yes protection=clear ownership=idle gate=open status=available phase=released "session=$oldsid" "run=$oldrun"
    [[ $inode == "$(unlock_listener)" && $pub == "$(S sha256sum "$RUNTIME/port-$P/publication")" &&
       $rh == "$(S sha256sum "$RUNTIME/port-$P/runs/$oldrun.state")" &&
       $orig == "$(S sed '6d;23d' "$RUNTIME/port-$P/$oldsid.state")" &&
       $(line "$P" "$oldsid" 23) == done && $(line "$P" "$oldsid" 15) == failed ]] || safety 'Unlock changed raw facts/publication or incomplete handoff'
    echo "UNLOCK_NATIVE_UNCHANGED inode=$inode session=$oldsid run=$oldrun"
    unlock_must_deny
    start_core
    [[ $SESSION != "$oldsid" && $RUN != "$oldrun" ]] || safety 'old identities reused'
    local before r; before=$(hash_core "$P")
    r=$(ctl confirm "$P" "$oldsid" "$oldrun") || uncertain 'late old confirm'
    [[ $r == "1 rejected $oldsid "*" invalid_session" ]] || fail 'old failed Confirm not rejected'
    [[ $before == "$(hash_core "$P")" ]] || safety 'old confirm changed new Held'
    unlock_must_deny
    data_io; stop_core; normal
    [[ $rh == "$(S sha256sum "$RUNTIME/port-$P/runs/$oldrun.state")" && $(line "$P" "$oldsid" 15) == failed ]] || safety 'failed history rewritten or retired'
    unpublish
}
case_unlock_idle() {
    case_closing
    local oldsid oldrun
    oldsid=$(S cat "$RUNTIME/port-$P/current"); oldrun=$(line "$P" "$oldsid" 3)
    unlock_manual_round "$oldsid" "$oldrun" native_released yes
}
case_unlock_occupied() {
    case_fault
    unlock_manual_round "$SESSION" "$RUN" manual_native_release no
}
unlock_legacy_round() {
    local oldsid=$1 original=$2 new r
    expect_view "$P" publish=yes "protection=$original" ownership=idle gate=unknown status=unavailable phase=-
    S test ! -e "$RUNTIME/port-$P/current" || safety 'old legacy current exists'
    S test ! -e "$RUNTIME/port-$P/publication" || safety 'legacy publication exists'
    [[ $(S systemctl show -p ActiveState --value "nbd-export@$P.socket") == inactive ]] || safety 'legacy listener active'
    unlock_apply "$oldsid" - legacy_unlock "$original" legacy_idle -
    expect_view "$P" publish=yes protection=clear ownership=idle gate=unknown status=unavailable phase=-
    S test ! -e "$RUNTIME/port-$P/current" || safety 'Unlock reconstructed old current'
    S test ! -e "$RUNTIME/port-$P/publication" || safety 'Unlock published legacy resource'
    S test ! -e "$RUNTIME/port-$P/$oldsid.state" || safety 'Unlock reconstructed old Session'
    [[ $(S systemctl show -p ActiveState --value "nbd-export@$P.socket") == inactive ]] || safety 'Unlock opened legacy listener'
    new=$(sid); r=$(ctl admit "$P" "$new" "$NAME" m2-legacy-unpublished) || uncertain 'legacy unpublished admission'
    [[ $r == "1 rejected $new - not_published" ]] || safety 'legacy admitted before formal publish'
    # This is a separate, explicitly authorized B02 business, not Unlock.
    publish; start_core; data_io; stop_core; normal; unpublish
}
case_unlock_legacy() {
    quiet_shared
    case_fault
    local bp=$P bi=$IMAGE bn=$NAME bs=$SESSION
    quiet_shared
    new_resource managed no; publish
    local hp=$P hi=$IMAGE hn=$NAME hs before epoch rc=0 i restarting=0
    trap 'if ((restarting)) || [[ -e $OUT/STOP ]]; then touch "$OUT/STOP"; else S systemctl start nbd-scan.timer || touch "$OUT/STOP"; fi' EXIT
    S systemctl stop nbd-scan.timer
    S systemctl stop nbd-scan.service nbd-observer-scan.service
    [[ $(S systemctl show -p ActiveState --value nbd-scan.timer) == inactive ]] || safety 'scan timer still active'
    hs=$(sid); reply "1 admitted $hs - -" admit "$P" "$hs" "$NAME" m2-unlock-legacy
    expect_view "$P" protection=held ownership=reserved phase=reserved "session=$hs"
    epoch=$(field "$RUNTIME/boot" epoch); before=$(all_persistent)
    printf 'LEGACY_BEFORE epoch=%s\n%s\n' "$epoch" "$before"
    evidence_before_restart || uncertain 'legacy pre-restart evidence incomplete'
    [[ $(field "$PERSIST/$hp.state" protect_session) == "$hs" && $(field "$PERSIST/$hp.state" protection) == held ]] || safety 'new Held lost'
    free_client || safety 'client active before legacy restart'
    restarting=1
    timeout 120s incus restart "$SERVER" || rc=$?
    [[ $rc == 0 ]] || safety "legacy restart rc=$rc"
    for ((i=0;i<30;i++)); do if S systemctl is-active --quiet nbd-initialize.service; then break; fi; sleep 2; done
    ((i<30)) || safety 'initialize not active'
    [[ $(field "$RUNTIME/boot" epoch) != "$epoch" && $(all_persistent) == "$before" ]] || safety 'legacy restart authority mismatch'
    S systemctl start nbd-scan.timer; trap - EXIT
    guard_shared; verify_code || safety 'code changed across epoch'
    P=$bp; IMAGE=$bi; NAME=$bn
    unlock_legacy_round "$bs" blocked
    P=$hp; IMAGE=$hi; NAME=$hn
    unlock_legacy_round "$hs" held
    echo 'UNLOCK_LEGACY_BOTH_PASS'
}

# P1-B: controlled interleaving on real installed code, not statistical races.
p1b_target() {
    [[ $P =~ ^[0-9]+$ && $P -ge 11040 && $P -le 11299 && $P != 11120 && $IMAGE == "$IMG/$CASE-$P.qcow2" ]] || safety 'P1B target mismatch'
    grep -Fxq "$(printf '%s\t%s\t%s' "$P" "$CASE" "$IMAGE")" "$OUT/allocations.tsv" || safety 'P1B outside current allocation'
}
p1b_abort() {
    local rc=0
    # The token is private to this exact helper. Cancel does not restore Gate
    # or execute the withheld operation. A closed Gate may remain after abort.
    S touch "$token/cancel" || touch "$OUT/STOP"
    wait "$job" || rc=$?
    if [[ $CASE == Q03-PUBLISH-REVERSE || $rc == 13 ]]; then touch "$OUT/STOP"; fi
    cat "$OUT/$CASE.paused.log"
}
p1b_start() {
    local mode=$1 sid=$2 run=$3 h=$4 pub i
    p1b_target
    pub=$(field "$RUNTIME/port-$P/publication" publication)
    [[ $pub =~ ^[a-f0-9]{32}$ ]] || safety 'P1B publication unknown'
    token=$(S mktemp -d /tmp/M2-p1b.XXXXXXXX)
    [[ $token =~ ^/tmp/M2-p1b\.[a-zA-Z0-9]{8}$ ]] || safety 'P1B token invalid'
    S bash -se -- "$mode" "$P" "$IMAGE" "$token" "$pub" "$sid" "$run" "$h" < "$HERE/lib/p1b-pause.sh" > "$OUT/$CASE.paused.log" 2>&1 & job=$!
    trap p1b_abort EXIT
    for ((i=0;i<15;i++)); do
        if S test -f "$token/finished"; then uncertain 'P1B exited before barrier'; fi
        if S test -f "$token/ready"; then break; fi
        sleep 1
    done
    [[ ! -e $OUT/STOP && $i -lt 15 ]] || safety 'P1B barrier unconfirmed'
    printf 'P1B_READY token=%s target=%s\n' "$token" "$(S cat "$token/ready")"
}
p1b_resume() {
    local rc=0 finished
    [[ ! -e $OUT/STOP ]] || safety 'P1B transport uncertain'
    S test ! -e "$token/finished" || uncertain 'P1B barrier expired'
    S touch "$token/release"
    wait "$job" || rc=$?
    trap - EXIT
    cat "$OUT/$CASE.paused.log"
    [[ ! -e $OUT/STOP ]] || safety 'P1B resume transport uncertain'
    finished=$(S cat "$token/finished") || safety 'P1B completion unknown'
    if [[ $rc != 0 || $finished != 0 ]]; then
        if [[ $CASE == Q03-PUBLISH-REVERSE || $rc == 13 ]]; then safety "P1B interrupted authority transaction rc=$rc finished=$finished"; fi
        uncertain "P1B helper rc=$rc finished=$finished"
    fi
    grep -q '^P1B_RESUME ' "$OUT/$CASE.paused.log" || uncertain 'P1B resume receipt missing'
}
case_publish_reverse() {
    new_resource managed no; publish
    local token job before id r pub
    pub=$(field "$RUNTIME/port-$P/publication" publication)
    p1b_start unpublish - - -
    [[ $(S cat "$token/ready") == "nbd-export@$P.socket" ]] || safety 'wrong stop target'
    # Genuine product unpublish holds G and released R before native stop.
    [[ $(field "$RUNTIME/port-$P/publication" gate) == closed && $(field "$RUNTIME/port-$P/publication" publication) == "$pub" &&
       $(field "$PERSIST/$P.state" publish) == yes && $(field "$PERSIST/$P.state" protection) == clear &&
       $(S systemctl show -p ActiveState --value "nbd-export@$P.socket") == active ]] || safety 'closed-gate intermediate state not established'
    before=$(hash_core "$P")
    id=$(sid); r=$(ctl admit "$P" "$id" "$NAME" m2-p1b-reverse) || uncertain 'overlapping Admission reply unknown'
    [[ $r == "1 rejected $id - not_published" ]] || safety "Admission crossed closed Gate: $r"
    [[ $before == "$(hash_core "$P")" ]] || safety 'denied Admission changed authority'
    S test ! -e "$token/finished" || uncertain 'Unpublish ended before admission evidence'
    echo "P1B_REVERSE_OVERLAP publication=$pub gate=closed durable_publish=yes native_socket=active admission=not_published"
    p1b_resume
    expect_view "$P" publish=no protection=clear ownership=idle status=unavailable
    S test ! -e "$RUNTIME/port-$P/publication" || safety 'retired Publication present'
    [[ $(S systemctl show -p ActiveState --value "nbd-export@$P.socket") == inactive ]] || safety 'unpublished native listener active'
    reply "1 rejected $id - not_published" admit "$P" "$id" "$NAME" m2-p1b-reverse
    # Separate legitimate republish verifies clean new Publication and reservation.
    publish
    [[ $(field "$RUNTIME/port-$P/publication" publication) != "$pub" ]] || safety 'Publication reused'
    id=$(sid); reply "1 admitted $id - -" admit "$P" "$id" "$NAME" m2-p1b-reverse
    reservation_close "$id"; unpublish
}
p1b_obs_path() {
    S bash -se -- "$P" "$1" "$2" <<'OBS'
set -euo pipefail
shopt -s nullglob
a=(/run/nbd-observer/"$1".*."$2"."$3".state)
[[ ${#a[@]} == 1 && -f ${a[0]} && ! -L ${a[0]} ]]
printf '%s\n' "${a[0]}"
OBS
}
p1b_obs_time() { S sed -n 's/^last_cs=//p' "$1"; }
# Read one atomic H record. Missing is expected; malformed evidence is not.
p1b_heartbeat_fact() {
    S bash -se -- "$P" "$SESSION" "$RUN" <<'HBFACT'
set -euo pipefail
shopt -s nullglob
a=(/run/nbd-observer/"$1".*."$2"."$3".state)
if ((${#a[@]} == 0)); then printf '%s\n' -; exit 0; fi
[[ ${#a[@]} == 1 && -f ${a[0]} && ! -L ${a[0]} && $(stat -c '%u:%a' "${a[0]}") == 0:600 ]]
record=$(cat "${a[0]}")
for key in "schema=1" "port=$1" "session=$2" "run=$3" expectation=yes; do
    grep -Fxq "$key" <<< "$record" || exit 13
done
last=$(sed -n 's/^last_cs=//p' <<< "$record")
source=$(sed -n 's/^last_source=//p' <<< "$record")
if [[ $last == - && $source == export ]]; then printf '%s\n' -;
elif [[ $last =~ ^(0|[1-9][0-9]{0,12})$ && $source == heartbeat ]]; then printf '%s\n' "$last";
else exit 1; fi
HBFACT
}
p1b_read_heartbeat_fact() {
    local rc=0 fact
    fact=$(p1b_heartbeat_fact) || rc=$?
    [[ ! -e $OUT/STOP && $rc != 13 ]] || safety 'P1B H identity/transport unknown'
    ((rc == 0)) || uncertain 'P1B H fact unreadable'
    [[ $fact == - || $fact =~ ^(0|[1-9][0-9]{0,12})$ ]] || uncertain 'P1B H fact invalid'
    printf '%s\n' "$fact"
}
# active is not an H write receipt. Both R snapshot and H acquisition may
# legitimately skip a sample. Retry only before measuring the interleaving.
p1b_establish_heartbeat() {
    local stage=$1 baseline fact v i key deadline=$((SECONDS+60))
    observer_off || safety 'unexpected observer worker'
    baseline=$(p1b_read_heartbeat_fact) || exit "$?"
    for ((i=1;i<=5 && SECONDS<deadline;i++)); do
        [[ ! -e $OUT/STOP ]] || safety 'P1B heartbeat transport uncertain'
        reply "1 active $SESSION $RUN -" heartbeat "$P" "$SESSION"
        sleep 2
        fact=$(p1b_read_heartbeat_fact) || exit "$?"
        v=$(N show "$P") || safety 'P1B Core view unavailable'
        [[ ! -e $OUT/STOP ]] || safety 'P1B heartbeat transport uncertain'
        printf 'P1B_HEARTBEAT stage=%s attempt=%s baseline=%s last_cs=%s view=%s\n' "$stage" "$i" "$baseline" "$fact" "$v"
        for key in protection=held ownership=occupied phase=active "session=$SESSION" "run=$RUN"; do
            [[ " $v " == *" $key "* ]] || safety "P1B Core changed during $stage heartbeat: $key"
        done
        if [[ $fact != - && ( $baseline == - || $fact -gt $baseline ) && " $v " == *" observation=healthy "* ]]; then
            return 0
        fi
    done
    uncertain "P1B $stage heartbeat precondition not established within retry budget"
}
case_late_snapshot() {
    new_resource managed yes; publish; start_core; data_io
    observer_off || safety 'unexpected observer worker'
    local old=$SESSION oldrun=$RUN oldh newh token job oldtime after before newtime
    p1b_establish_heartbeat old
    oldh=$(p1b_obs_path "$old" "$oldrun")
    p1b_start observer "$old" "$oldrun" "$oldh.lock"
    [[ $(S cat "$token/ready") == "$oldh.lock" ]] || safety 'wrong H target'
    # Genuine R snapshot is complete before H; old request has replied active.
    grep -Fxq "1 active $old $oldrun -" "$OUT/$CASE.paused.log" || uncertain 'old heartbeat reply missing'
    stop_core; normal
    oldtime=$(p1b_obs_time "$oldh")
    [[ $oldtime =~ ^[0-9]+$ ]] || uncertain 'old observation time missing'
    start_core
    [[ $SESSION != "$old" && $RUN != "$oldrun" ]] || safety 'old identity reused'
    p1b_establish_heartbeat new
    newh=$(p1b_obs_path "$SESSION" "$RUN")
    [[ $newh != "$oldh" ]] || safety 'old H path reused'
    before=$(hash_core "$P")
    newtime=$(S sed -n '/^last_cs=/p;/^last_source=/p' "$newh")
    [[ $newtime == *last_source=heartbeat* ]] || uncertain 'new heartbeat fact missing'
    p1b_resume
    after=$(p1b_obs_time "$oldh")
    # A real delayed write to the OLD record is permitted; prove it happened.
    [[ $after =~ ^[0-9]+$ && $after -gt $oldtime ]] || uncertain 'old snapshot did not complete a proven delayed heartbeat write'
    [[ $before == "$(hash_core "$P")" ]] || safety 'late observer changed new Core'
    [[ $newtime == "$(S sed -n '/^last_cs=/p;/^last_source=/p' "$newh")" ]] || safety 'late snapshot refreshed new observation'
    [[ $(field "$oldh" session) == "$old" && $(field "$oldh" run) == "$oldrun" &&
       $(field "$newh" session) == "$SESSION" && $(field "$newh" run) == "$RUN" ]] || safety 'observation identity changed'
    printf 'P1B_LATE_WRITE old_session=%s old_run=%s old_last_cs=%s new_old_last_cs=%s new_session=%s new_run=%s\n' "$old" "$oldrun" "$oldtime" "$after" "$SESSION" "$RUN"
    reply "1 active $SESSION $RUN -" heartbeat "$P" "$SESSION"
    wait_view "$P" observation=healthy || fail 'current heartbeat not healthy'
    data_io; stop_core; normal; unpublish
}
