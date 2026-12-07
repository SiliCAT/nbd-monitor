#!/bin/bash
# P1-B: real installed code, exact process-local timing seams only.
# Invoked by the runner in the fixed lab; no authority edits or global changes.
set -euo pipefail
export LC_ALL=C
umask 077
mode=$1 p=$2 image=$3 token=$4 pub=$5 sid=$6 run=$7 oldh=$8
[[ $p =~ ^[0-9]+$ && $p -ge 11040 && $p -le 11299 && $p != 11120 ]]
[[ $image =~ ^/srv/images\.nbd/M2\.[a-zA-Z0-9]{8}/Q(03-PUBLISH-REVERSE|08-LATE-SNAPSHOT)-[0-9]+\.qcow2$ && $image == */"Q"*"-$p.qcow2" ]]
[[ $token =~ ^/tmp/M2-p1b\.[a-zA-Z0-9]{8}$ && -d $token && ! -L $token && $(stat -c %u:%a "$token") == 0:700 ]]
[[ $pub =~ ^[a-f0-9]{32}$ && -f $image && ! -L $image ]]
d=/run/nbd-server/port-$p
[[ -f $d/publication && ! -L $d/publication ]]
grep -Fxq "image=$image" "$d/publication"
grep -Fxq "publication=$pub" "$d/publication"
grep -Fxq gate=open "$d/publication"
# Preserve exact executable paths; the shim delegates every other invocation.
case $mode in
    unpublish)
        [[ $image == */Q03-PUBLISH-REVERSE-"$p".qcow2 && $sid == - && $run == - && $oldh == - ]]
        grep -Fxq protection=clear "/var/lib/nbd-server/resources/$p.state"
        grep -Fxq kind=idle "$d/ownership"
        [[ ! -e $d/current ]]
        ;;
    observer)
        [[ $image == */Q08-LATE-SNAPSHOT-"$p".qcow2 && $sid =~ ^[a-f0-9]{32}$ && $run =~ ^[a-f0-9]{32}$ ]]
        [[ $oldh =~ ^/run/nbd-observer/$p\.[a-f0-9]{32}\.[a-f0-9]{32}\.[a-f0-9]{32}\.$pub\.$sid\.$run\.state\.lock$ ]]
        [[ -f $oldh && ! -L $oldh && $(stat -c %u:%a "$oldh") == 0:600 ]]
        [[ $(cat "$d/current") == "$sid" && $(sed -n '3p' "$d/$sid.state") == "$run" && $(sed -n '6p' "$d/$sid.state") == active ]]
        ;;
    *) exit 13 ;;
esac
finish() { local rc=$?; trap - EXIT; printf '%s\n' "$rc" > "$token/finished"; exit "$rc"; }
trap finish EXIT
# No shell sources from product records. Only the private trusted shim file.
cat > "$token/shim" <<'SHIM'
#!/bin/bash
set -euo pipefail
pause() {
    [[ ! -e $P1B_TOKEN/ready && ! -e $P1B_TOKEN/cancel ]] || return 1
    printf 'P1B_PAUSE mode=%s uptime=%s target=%s\n' "$P1B_MODE" "$(cat /proc/uptime)" "$1" >&2
    printf '%s\n' "$1" > "$P1B_TOKEN/ready"
    # A cancel/timeout never executes the intercepted native operation.
    for ((i=0;i<1900;i++)); do
        [[ ! -e $P1B_TOKEN/cancel ]] || return 1
        if [[ -f $P1B_TOKEN/release ]]; then
            printf 'P1B_RESUME mode=%s uptime=%s\n' "$P1B_MODE" "$(cat /proc/uptime)" >&2
            return 0
        fi
        sleep 0.1
    done
    echo 'P1B_PAUSE_TIMEOUT' >&2; return 1
}
case ${0##*/} in
    systemctl)
        if [[ $# == 2 && $1 == stop && $2 == "nbd-export@$P1B_PORT.socket" ]]; then
            [[ $P1B_MODE == unpublish ]]
            d=/run/nbd-server/port-$P1B_PORT
            grep -Fxq gate=closed "$d/publication"
            grep -Fxq "publication=$P1B_PUB" "$d/publication"
            grep -Fxq protection=clear "/var/lib/nbd-server/resources/$P1B_PORT.state"
            grep -Fxq kind=idle "$d/ownership"
            pause "$2" || exit 1
            # Do not stop if the expected protected exclusion has failed.
            grep -Fxq gate=closed "$d/publication"
            grep -Fxq "publication=$P1B_PUB" "$d/publication"
            grep -Fxq protection=clear "/var/lib/nbd-server/resources/$P1B_PORT.state"
            grep -Fxq kind=idle "$d/ownership"
            [[ ! -e $d/current ]]
        fi
        exec /usr/bin/systemctl "$@"
        ;;
    flock)
        # Exact H operation, after the real snapshot released R. Other R/G
        # calls and real H acquisition continue without fabricated results.
        if [[ $# == 4 && $1 == -xn && $2 == -E && $3 == 75 && $4 =~ ^[0-9]+$ ]]; then
            target=$(readlink "/proc/self/fd/$4") || exit 1
            if [[ $target == "$P1B_H" ]]; then
                [[ $P1B_MODE == observer ]]
                pause "$target" || exit 75
            fi
        fi
        exec /usr/bin/flock "$@"
        ;;
    *) exit 13 ;;
esac
SHIM
chmod 700 "$token/shim"
base=(env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C P1B_TOKEN="$token" P1B_MODE="$mode" P1B_PORT="$p" P1B_PUB="$pub" P1B_H="$oldh")
if [[ $mode == unpublish ]]; then
    cp -- "$token/shim" "$token/systemctl"
    "${base[@]}" NBD_SERVER_SYSTEMCTL="$token/systemctl" /usr/local/libexec/nbd-server unpublish "$p"
else
    cp -- "$token/shim" "$token/flock"
    # Direct invocation of the genuine request handler (not a new TCP service).
    # It uses the same authority and observation files as the live socket.
    printf '1 heartbeat %s %s\n' "$p" "$sid" |
        "${base[@]}" PATH="$token:/usr/sbin:/usr/bin:/sbin:/bin" /usr/local/libexec/nbd-server request
fi
