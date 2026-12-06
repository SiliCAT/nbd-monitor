#!/bin/bash
# R06 L1 qualification runner. Explicit --execute, no deployment or repair.
set -euo pipefail
export LC_ALL=C GIT_PAGER=cat
umask 077
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
source "$HERE/lib/common.sh"
source "$HERE/cases.sh"
usage() {
    echo 'run.sh --list | --all | --group Q01,Q05 | --regression RESULTS.tsv [--group Q...] [--execute] [--shared]'
    echo 'Default is plan only. --execute uses fixed Sandbox00 / ct:nbd-test-r04. --shared adds approved restart/scan windows.'
}
selection= all=0 execute=0 shared=0 regression=
while (($#)); do
    case $1 in
        --list|--all) all=1; shift ;;
        --group) [[ $# -ge 2 && $2 =~ ^Q(0[1-9]|1[012])(,Q(0[1-9]|1[012]))*$ ]] || { usage; exit 2; }; selection=$2; shift 2 ;;
        --regression) [[ $# -ge 2 && -f $2 ]] || { usage; exit 2; }; regression=$2; shift 2 ;;
        --execute) execute=1; shift ;;
        --shared) shared=1; shift ;;
        --help|-h) usage; exit 0 ;;
        *) usage; exit 2 ;;
    esac
done
[[ $all == 1 || -n $selection || -n $regression ]] || { usage; exit 2; }
declare -A selected_old=() seen=()
if [[ -n $regression ]]; then
    while IFS=$'\t' read -r id qs scope result rc secs reason; do
        [[ $id == case_id ]] && continue
        [[ $id =~ ^[A-Z0-9-]+$ ]] || exit 2
        case $result in FAIL|INCONCLUSIVE|BLOCKED|'SAFETY STOP') selected_old[$id]=1 ;; PASS|DEFERRED) ;; *) exit 2 ;; esac
    done < "$regression"
fi
selected() {
    local id=$1 groups=$2 q
    if [[ -n $regression && ! ${selected_old[$id]+yes} && -z $selection ]]; then return 1; fi
    if [[ -n $selection ]]; then
        for q in ${groups//,/ }; do [[ ",$selection," != *",$q,"* ]] || return 0; done
        [[ -n $regression && ${selected_old[$id]+yes} ]] || return 1
    fi
    return 0
}
plan=()
while IFS='|' read -r id groups scope fn title; do
    [[ $id =~ ^[A-Z0-9-]+$ && ! ${seen[$id]+yes} ]] || exit 2
    seen[$id]=1
    if selected "$id" "$groups"; then
        plan+=("$id|$groups|$scope|$fn|$title")
        printf '%-24s %-20s %-10s %s\n' "$id" "$groups" "$scope" "$title"
    fi
done <<< "$CASES"
for id in "${!selected_old[@]}"; do [[ ${seen[$id]+yes} ]] || { echo "Unknown previous case $id"; exit 2; }; done
printf 'Selected=%s execute=%s shared=%s\n' "${#plan[@]}" "$execute" "$shared"
((execute)) || exit 0
( (${#plan[@]} > 0) ) || exit 2
cd "$REPO"
[[ -z $(git status --porcelain --untracked-files=no) && $(cat VERSION) == 0.1.0 ]] || die 'tracked checkout dirty or version mismatch'
git cat-file -e "$PRODUCT^{commit}"
git diff --quiet "$PRODUCT" HEAD -- server/ client/ VERSION || die 'product differs from R06 pinned M1 candidate'
for x in incus ssh timeout git sha256sum flock tee awk sed; do command -v "$x" >/dev/null || die "missing $x"; done
# One management station runner at a time. Remote exclusive administrative use is a prerequisite.
exec 9>"/tmp/nbd-m2-ct-nbd-test-r04.lock"
flock -xn 9 || die 'another local qualification runner holds the lab lock'
OUT=$(mktemp -d "/tmp/NBD-M2-$(date +%Y%m%d-%H%M%S).XXXXXXXX")
readonly OUT
export OUT
printf 'Evidence directory: %s\n' "$OUT"
printf 'case_id\tq\tscope\tresult\trc\tseconds\treason\n' > "$OUT/results.tsv"
printf 'port\tcase_id\timage\n' > "$OUT/allocations.tsv"
printf 'product=%s\ntools=%s\nserver=%s\nclient=%s\ndata=%s\n' "$PRODUCT" "$(git rev-parse HEAD)" "$SERVER" "$CLIENT" "$DATA" > "$OUT/run-info"
# Preflight is deliberately read-only. No automatic repair of a changed site.
set +e
( set -euo pipefail; preflight ) > "$OUT/preflight.log" 2>&1
rc=$?
set -e
cat "$OUT/preflight.log"
if ((rc)); then
    for line in "${plan[@]}"; do
        IFS='|' read -r id groups scope fn title <<< "$line"
        printf '%s\t%s\t%s\tBLOCKED\t%s\t0\tpreflight_failed\n' "$id" "$groups" "$scope" "$rc" >> "$OUT/results.tsv"
    done
    cat "$OUT/results.tsv"; echo "STOP: inspect $OUT/preflight.log"; exit 2
fi
# Setup only the new private image directory, not any existing resource.
IMG=$(S mktemp -d /srv/images.nbd/M2.XXXXXXXX)
[[ $IMG =~ ^/srv/images\.nbd/M2\.[a-zA-Z0-9]{8}$ ]] || die 'unexpected image directory'
readonly IMG
printf 'images=%s\n' "$IMG" >> "$OUT/run-info"
# Reusable cases never mutate old images. All affected ports are registered in allocations.tsv before mutation.
bad=0
for line in "${plan[@]}"; do
    IFS='|' read -r CASE groups scope fn title <<< "$line"
    export CASE
    log="$OUT/$CASE.log"; start=$SECONDS
    result= reason= rc=0
    printf '\n===== %s %s =====\n' "$CASE" "$title"
    if [[ $scope == deferred ]]; then
        result=DEFERRED reason=$title
    elif [[ $scope == shared && $shared == 0 ]]; then
        result=DEFERRED reason=requires_explicit_shared_window
    elif [[ -e $OUT/STOP ]]; then
        result=BLOCKED reason=shared_safety_stop
    else
        # No "if (case)" or "case || ..." around subshell: Bash errexit remains effective.
        set +e
        ( set -euo pipefail
          guard_shared
          if [[ $scope == device || $scope == shared ]]; then free_client || blocked 'client_not_free'; fi
          "$fn"
        ) > "$log" 2>&1
        rc=$?
        # Always collect evidence, including on failure. No destructive cleanup.
        ( set +e; evidence ) >> "$log" 2>&1
        set -e
        case $rc in
            0) result=PASS reason=assertions_satisfied ;;
            10) result=FAIL reason=assertion_failed ;;
            11) result=INCONCLUSIVE reason=insufficient_evidence ;;
            12) result=BLOCKED reason=precondition_failed ;;
            13) result='SAFETY STOP'; reason=unsafe_state; touch "$OUT/STOP" ;;
            *) result=INCONCLUSIVE reason=unexpected_command_failure ;;
        esac
        # A transport failure or failed shared restoration always overrides a local outcome.
        if [[ -e $OUT/STOP ]]; then result='SAFETY STOP'; reason=shared_state_or_transport_uncertain; fi
        cat "$log"
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$CASE" "$groups" "$scope" "$result" "$rc" "$((SECONDS-start))" "$reason" >> "$OUT/results.tsv"
    printf 'RESULT %s %s %s\n' "$CASE" "$result" "$reason"
    case $result in PASS|DEFERRED) ;; *) bad=1 ;; esac
done
cat "$OUT/results.tsv"
awk -F '\t' 'NR>1{n[$4]++} END{for(k in n)print k,n[k]}' "$OUT/results.tsv" | sort
echo "Evidence: $OUT; images: $IMG. No automatic cleanup/unlock."
exit "$bad"
