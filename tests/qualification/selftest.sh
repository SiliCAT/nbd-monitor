#!/bin/bash
# R06 runner static/selection checks, never connects to lab.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin"
# If plan execution accidentally reaches any remote tool, leave an unmistakable sentinel.
for x in ssh incus; do printf '#!/bin/bash\ntouch "%s/REMOTE_CALLED"\nexit 99\n' "$tmp" > "$tmp/bin/$x"; chmod 700 "$tmp/bin/$x"; done
export PATH="$tmp/bin:$PATH"
for f in "$here/run.sh" "$here/cases.sh" "$here/lib/common.sh" "$here/lib/evidence.sh" "$here/lib/native-queue.sh" "$here/lib/live-queue.sh" "$here/lib/p1b-pause.sh" "$here/deploy-r11-lab.sh" "$here/fault-smoke.sh"; do bash -n "$f"; done
bash "$here/run.sh" --all > "$tmp/all"
grep -q '^Q01-STATIC ' "$tmp/all"
grep -q '^Q06-COLD ' "$tmp/all"
grep -q '^Q12-NATIVE ' "$tmp/all"
grep -q 'execute=0' "$tmp/all"
bash "$here/run.sh" --group Q07 > "$tmp/q7"
grep -q '^Q03-FAULT ' "$tmp/q7"
grep -q '^Q07-RECOVERY ' "$tmp/q7"
! grep -q '^Q01-STATIC ' "$tmp/q7"
printf 'case_id\tq\tscope\tresult\trc\tseconds\treason\nQ01-STATIC\tQ01\tserver\tPASS\t0\t0\tok\nQ05-CORE\tQ05\tdevice\tFAIL\t10\t1\tbad\nQ06-COLD\tQ06\tshared\tBLOCKED\t12\t0\tdep\n' > "$tmp/previous.tsv"
bash "$here/run.sh" --regression "$tmp/previous.tsv" > "$tmp/reg"
grep -q '^Q05-CORE ' "$tmp/reg"
grep -q '^Q06-COLD ' "$tmp/reg"
! grep -q '^Q01-STATIC ' "$tmp/reg"
if bash "$here/run.sh" --group Q99; then exit 1; fi
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS plan/group/regression selection, invalid argument, no lab access'

# Exercise the actual --execute entry, not only plan mode.
# A fake dirty checkout must stop before any lock, remote command or mutation.
printf '#!/bin/bash\nprintf " M VERSION\\n"\n' > "$tmp/bin/git"
chmod 700 "$tmp/bin/git"
rc=0
bash "$here/run.sh" --all --execute --shared > "$tmp/execute" 2>&1 || rc=$?
[[ $rc == 2 ]]
grep -q '^STOP: tracked checkout dirty or version mismatch$' "$tmp/execute"
! grep -q 'command not found' "$tmp/execute"
[[ ! -e $tmp/REMOTE_CALLED ]]
# Empty regression selection is explicitly rejected before git/remote access.
head -n 2 "$tmp/previous.tsv" > "$tmp/passed.tsv"
rc=0
bash "$here/run.sh" --regression "$tmp/passed.tsv" --execute > "$tmp/empty" 2>&1 || rc=$?
[[ $rc == 2 ]]
grep -q '^No executable selection$' "$tmp/empty"
[[ ! -e $tmp/REMOTE_CALLED ]]
rm -- "$tmp/bin/git"
echo 'PASS actual execute entry, empty selection and dirty-checkout stop (offline)'

source "$here/lib/common.sh"
source "$here/lib/evidence.sh"
OUT=$tmp; export OUT
guard_shared() { [[ ! -e $OUT/bad_shared ]] || safety 'mock shared failure'; }
free_client() { [[ ! -e $OUT/busy ]]; }
case_clocks() { :; }
evidence() { echo evidence >> "$OUT/evidence-count"; }
mock_fail() { fail 'synthetic local failure'; }
mock_ok() { touch "$OUT/later"; }
mock_errexit() { false; touch "$OUT/must_not_exist"; }
mock_shared() { touch "$OUT/bad_shared"; }
execute_case mock_fail server "$tmp/one"; [[ $result == FAIL && ! -e $OUT/STOP ]]
execute_case mock_ok server "$tmp/two"; [[ $result == PASS && -e $OUT/later ]]
execute_case mock_errexit server "$tmp/three"; [[ $result == INCONCLUSIVE && ! -e $OUT/must_not_exist ]]
touch "$OUT/busy"
execute_case mock_ok device "$tmp/four"; [[ $result == BLOCKED && ! -e $OUT/STOP ]]
execute_case mock_shared server "$tmp/five"; [[ $result == 'SAFETY STOP' && -e $OUT/STOP ]]
[[ $(wc -l < "$OUT/evidence-count") == 5 ]]
rm -f "$OUT/STOP" "$OUT/bad_shared" "$OUT/busy"
evidence() { return 1; }
execute_case mock_ok server "$tmp/six"; [[ $result == INCONCLUSIVE && $reason == evidence_incomplete && $rc == 11 ]]
execute_case mock_fail server "$tmp/seven"; [[ $result == FAIL ]]
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS local FAIL continuation, errexit, device dependency, post-case shared safety stop, evidence collection'

# Re-source evidence implementation to exercise the real collector. Remote stubs consume
# all stdin (the original F02 failure) and assert exactly one server/client batch.
source "$here/lib/evidence.sh"
CASE=MOCK-MULTI
printf 'port\tcase_id\timage\n11040\tMOCK-MULTI\t/a\n11041\tOTHER\t/b\n11042\tMOCK-MULTI\t/c\n11043\tMOCK-MULTI\t/d\n' > "$OUT/allocations.tsv"
printf '123\n' > "$OUT/$CASE.server.since"
printf '456\n' > "$OUT/$CASE.client.since"
printf 'case_id\texpected_ports\tcaptured_ports\tserver_rc\tclient_rc\tstatus\n' > "$OUT/evidence.tsv"
S() {
    local script; script=$(cat)
    bash -n <<< "$script" || return 1
    [[ $1 == bash && $2 == -se && $3 == -- && $4 == 123 ]] || return 1
    shift 4
    [[ "$*" == '11040 /a 11042 /c 11043 /d' ]] || return 1
    echo server >> "$OUT/calls"
    echo EVIDENCE_PORT_OK 11040
    [[ ! -e $OUT/omit ]] || { echo EVIDENCE_SERVER_JOURNAL_OK; return 0; }
    echo EVIDENCE_PORT_OK 11042
    echo EVIDENCE_PORT_OK 11043
    echo EVIDENCE_SERVER_JOURNAL_OK
}
C() {
    local script; script=$(cat); bash -n <<< "$script" || return 1
    [[ "$*" == 'bash -se -- 456' ]] || return 1
    echo client >> "$OUT/calls"
    echo EVIDENCE_CLIENT_JOURNAL_OK
}
evidence
grep -Fxq $'MOCK-MULTI\t3\t3\t0\t0\tCOMPLETE' "$OUT/evidence.tsv"
[[ $(wc -l < "$OUT/calls") == 2 ]]
evidence_before_restart
[[ -s $OUT/$CASE.server-before-restart.log ]]
touch "$OUT/omit"
if evidence; then echo 'missing port accepted'; exit 1; fi
grep -Fxq $'MOCK-MULTI\t3\t1\t0\t0\tINCOMPLETE' "$OUT/evidence.tsv"
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS R08 multi-port evidence, stdin-draining transport, bounded journal windows, pre-restart snapshot and incomplete receipt rejection'

bash "$here/run.sh" --case Q09-HISTORY-RETIRE,Q10-CONTROL-RETRY > "$tmp/exact"
grep -q '^Q09-HISTORY-RETIRE ' "$tmp/exact"
grep -q '^Q10-CONTROL-RETRY ' "$tmp/exact"
grep -q '^Selected=2 ' "$tmp/exact"
bash "$here/run.sh" --regression "$tmp/previous.tsv" --case Q09-REPEAT > "$tmp/union"
grep -q '^Selected=3 ' "$tmp/union"
if bash "$here/run.sh" --case Q99-MISSING; then exit 1; fi
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS exact case selection, regression union and unknown ID rejection'

bash "$here/run.sh" --case Q03-NQ-FLUSH,Q03-NQ-RESET > "$tmp/nq"
grep -q '^Q03-NQ-FLUSH .*device ' "$tmp/nq"
grep -q '^Q03-NQ-RESET .*shared ' "$tmp/nq"
grep -q '^Selected=2 execute=0 shared=0' "$tmp/nq"
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS NQ plan selection and helper syntax; no native lab operation'

r10=Q03-NQ-NORMAL,Q03-NQ-FAULT,Q03-PUBLISH-RACE,Q04-FOREIGN-FAULT,Q08-LATE-HEARTBEAT,Q09-R-DEADLINE,Q06-COLD-HELD
bash "$here/run.sh" --case "$r10" > "$tmp/r10"
grep -q '^Selected=7 execute=0 shared=0$' "$tmp/r10"
[[ $(grep '^Q' "$tmp/r10" | tail -1 | awk '{print $1}') == Q06-COLD-HELD ]]
for id in ${r10//,/ }; do grep -q "^$id " "$tmp/r10"; done
grep -q '^Q04-FOREIGN-FAULT .*shared ' "$tmp/r10"
grep -q '^Q06-COLD-HELD .*shared ' "$tmp/r10"
# Validate the actual registered function names and all embedded Bash here-docs.
source "$here/cases.sh"
while IFS='|' read -r id groups scope fn title; do
    [[ $scope == deferred ]] || declare -F "$fn" >/dev/null
done <<< "$CASES"
# All embedded remote Bash programs in cases.sh must parse independently.
awk -v dest="$tmp" '/<<\047[A-Z]+\047/{split($0,a,"\047"); end=a[2]; file=dest "/heredoc-" ++n; next} end!="" {if($0==end){close(file);end="";next} print > file} END{if(end!="")exit 1}' "$here/cases.sh"
for f in "$tmp"/heredoc-*; do bash -n "$f"; done
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS R10 exact plan, shared scopes, cold Held last, registered functions and remote syntax'

r11=Q07-REFUSE,Q07-UNLOCK-IDLE,Q07-UNLOCK-OCCUPIED,Q07-LEGACY
bash "$here/run.sh" --case "$r11" > "$tmp/r11"
grep -q '^Selected=4 execute=0 shared=0$' "$tmp/r11"
[[ $(grep '^Q' "$tmp/r11" | tail -1 | awk '{print $1}') == Q07-LEGACY ]]
grep -q '^Q07-LEGACY .*shared ' "$tmp/r11"
for id in ${r11//,/ }; do grep -q "^$id " "$tmp/r11"; done
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS R11 directed selection and shared legacy window'

bash "$here/deploy-r11-lab.sh" --help > "$tmp/deploy-help"
grep -q 'read-only' "$tmp/deploy-help"
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS R11 deploy syntax and no remote help'

# R12: test actual uncertain transport wrapper with an isolated fake timeout.
# Do not shadow timeout for other qualification tests.
(
    mkdir "$tmp/transport"
    OUT="$tmp/transport"
    # Call real common.sh functions in a fresh shell (S/C are mocked above).
    bash -c 'set -euo pipefail; source "$1"; OUT=$2; timeout() { return 124; }; rc=0; S systemctl start nbd-control.socket 2>"$OUT/err" || rc=$?; [[ $rc == 124 && -e $OUT/STOP ]]; grep -Fq "rc=124 command=systemctl start nbd-control.socket" "$OUT/err"' bash "$here/lib/common.sh" "$OUT"
)
grep -q -- '--verify-current' "$tmp/deploy-help"
rc=0
bash "$here/deploy-r11-lab.sh" --verify-current --execute > "$tmp/deploy-invalid" 2>&1 || rc=$?
[[ $rc == 2 && ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS R12 transport diagnostic, STOP preservation and verify-only CLI exclusion'

bash "$here/run.sh" --case Q03-PUBLISH-REVERSE,Q08-LATE-SNAPSHOT > "$tmp/p1b"
grep -q '^Selected=2 execute=0 shared=0$' "$tmp/p1b"
grep -q '^Q03-PUBLISH-REVERSE .*server ' "$tmp/p1b"
grep -q '^Q08-LATE-SNAPSHOT .*device ' "$tmp/p1b"
awk '/^cat > .*<<\047SHIM\047$/{on=1;next} /^SHIM$/{on=0;done=1} on{print} END{if(!done||on)exit 1}' "$here/lib/p1b-pause.sh" > "$tmp/p1b-shim"
bash -n "$tmp/p1b-shim"
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS P1-B exact selection and remote timing shim syntax'

# Real descriptor inheritance through the extracted process-local H shim.
# Only a disposable local lock: no lab transport, product authority or units.
mkdir "$tmp/pause-test"
install -m 700 "$tmp/p1b-shim" "$tmp/pause-test/flock"
touch "$tmp/pause-test/h"
(
    exec 8<"$tmp/pause-test/h"
    env P1B_MODE=observer P1B_H="$tmp/pause-test/h" P1B_TOKEN="$tmp/pause-test" "$tmp/pause-test/flock" -xn -E 75 8
) > "$tmp/pause-test/log" 2>&1 & pause_job=$!
for ((i=0;i<50;i++)); do [[ ! -s $tmp/pause-test/ready ]] || break; sleep .1; done
[[ -s $tmp/pause-test/ready ]] || { touch "$tmp/pause-test/cancel"; wait "$pause_job" || :; exit 1; }
[[ $(cat "$tmp/pause-test/ready") == "$tmp/pause-test/h" ]]
/usr/bin/flock -xn "$tmp/pause-test/h" /bin/true
touch "$tmp/pause-test/release"
wait "$pause_job"
grep -q '^P1B_RESUME mode=observer ' "$tmp/pause-test/log"
rm -- "$tmp/pause-test/ready" "$tmp/pause-test/release"
(
    exec 8<"$tmp/pause-test/h"
    env P1B_MODE=observer P1B_H="$tmp/pause-test/h" P1B_TOKEN="$tmp/pause-test" "$tmp/pause-test/flock" -xn -E 75 8
) > "$tmp/pause-test/cancel.log" 2>&1 & pause_job=$!
for ((i=0;i<50;i++)); do [[ ! -s $tmp/pause-test/ready ]] || break; sleep .1; done
touch "$tmp/pause-test/cancel"
rc=0; wait "$pause_job" || rc=$?
[[ $rc == 75 && -s $tmp/pause-test/ready ]]
! grep -q '^P1B_RESUME ' "$tmp/pause-test/cancel.log"
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS P1-B real H descriptor barrier, delegation and cancel (local fixture)'

# P1-B heartbeat establishment: actual retry orchestration, local fixtures.
(
    OUT="$tmp/hb-precondition"; mkdir "$OUT"
    P=11095 SESSION=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa RUN=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    observer_off() { :; }
    sleep() { :; }
    p1b_heartbeat_fact() { cat "$OUT/fact"; }
    N() {
        printf 'port=%s protection=held ownership=occupied phase=active session=%s run=%s observation=%s\n' "$P" "$SESSION" "$RUN" "$(cat "$OUT/view")"
    }
    reply() {
        [[ $* == "1 active $SESSION $RUN - heartbeat $P $SESSION" ]] || exit 99
        echo attempt >> "$OUT/attempts"
        case $(cat "$OUT/mode") in
            retry)
                if [[ $(wc -l < "$OUT/attempts") == 2 ]]; then echo 101 > "$OUT/fact"; echo healthy > "$OUT/view"; fi ;;
            stale) : ;;
            transport) touch "$OUT/STOP" ;;
        esac
    }
    echo retry > "$OUT/mode"; echo - > "$OUT/fact"; echo awaiting > "$OUT/view"
    p1b_establish_heartbeat old
    [[ $(wc -l < "$OUT/attempts") == 2 ]]
    echo stale > "$OUT/mode"; echo 101 > "$OUT/fact"; echo healthy > "$OUT/view"; : > "$OUT/attempts"
    rc=0; (p1b_establish_heartbeat new) || rc=$?
    [[ $rc == 11 && $(wc -l < "$OUT/attempts") == 5 && ! -e $OUT/STOP ]]
    echo transport > "$OUT/mode"; : > "$OUT/attempts"
    rc=0; (p1b_establish_heartbeat old) || rc=$?
    [[ $rc == 13 && -e $OUT/STOP && $(wc -l < "$OUT/attempts") == 1 ]]
    rm -- "$OUT/STOP"
    N() { echo 'protection=held ownership=occupied phase=active session=wrong run=wrong observation=healthy'; }
    echo stale > "$OUT/mode"; : > "$OUT/attempts"
    rc=0; (p1b_establish_heartbeat new) || rc=$?
    [[ $rc == 13 && -e $OUT/STOP && $(wc -l < "$OUT/attempts") == 1 ]]
)
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS P1-B bounded heartbeat establishment, stale healthy rejection, transport and identity stop (local fixtures)'
