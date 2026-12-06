#!/bin/bash
# R06 runner static/selection checks, never connects to lab.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin"
# If plan execution accidentally reaches any remote tool, leave an unmistakable sentinel.
for x in ssh incus; do printf '#!/bin/bash\ntouch "%s/REMOTE_CALLED"\nexit 99\n' "$tmp" > "$tmp/bin/$x"; chmod 700 "$tmp/bin/$x"; done
export PATH="$tmp/bin:$PATH"
for f in "$here/run.sh" "$here/cases.sh" "$here/lib/common.sh" "$here/fault-smoke.sh"; do bash -n "$f"; done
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
OUT=$tmp; export OUT
guard_shared() { [[ ! -e $OUT/bad_shared ]] || safety 'mock shared failure'; }
free_client() { [[ ! -e $OUT/busy ]]; }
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
[[ ! -e $tmp/REMOTE_CALLED ]]
echo 'PASS local FAIL continuation, errexit, device dependency, post-case shared safety stop, evidence collection'
