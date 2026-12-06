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
