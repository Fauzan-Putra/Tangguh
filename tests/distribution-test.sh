#!/usr/bin/env bash
# Distribution test (AC-2.1.1, AC-2.5.1, NFR-1.2).
#
# Usage: tests/distribution-test.sh [--requests 100] [--weights 1:1|3:1]
#   --weights 1:1  each backend must get 45-55% (default, T-2)
#   --weights 3:1  backend1 must get 70-80%     (F-2.6, AC-2.5.1)
#   --weights also sets the weights through the HAProxy runtime API for the duration of the
#   test (needs docker on the host) and restores 1:1 afterwards. Use --no-set to only measure,
#   e.g. when the weights come from BACKEND1_WEIGHT/BACKEND2_WEIGHT in Compose.
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

N=100; WEIGHTS="1:1"; SET=1
while [[ $# -gt 0 ]]; do
    case "$1" in
        --requests) N="$2"; shift 2 ;;
        --weights) WEIGHTS="$2"; shift 2 ;;
        --no-set) SET=0; shift ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done
case "${WEIGHTS}" in
    1:1) lo=45; hi=55 ;;
    3:1) lo=70; hi=80 ;;
    *) die "--weights must be 1:1 or 3:1" ;;
esac

need curl dig awk
load_site_env
WWW_IP="${WWW_IP:-$(www_ip)}"; export WWW_IP

runtime() {
    docker exec "${HAPROXY_CONTAINER:-haproxy}" sh -c "echo '$1' | socat stdio /var/lib/haproxy/admin.sock" >/dev/null
}
if (( SET )) && [[ "${WEIGHTS}" != "1:1" ]]; then
    need docker
    runtime "set weight be_web/backend1 ${WEIGHTS%%:*}"
    runtime "set weight be_web/backend2 ${WEIGHTS##*:}"
    trap 'runtime "set weight be_web/backend1 100%"; runtime "set weight be_web/backend2 100%"' EXIT
    info "bobot sementara backend1:backend2 = ${WEIGHTS} (runtime API)"
fi

declare -A counts=()
for ((i = 0; i < N; i++)); do
    b="$(x_backend)"
    counts["${b:-none}"]=$(( ${counts["${b:-none}"]:-0} + 1 ))
done
c1="${counts[backend-1]:-0}"; c2="${counts[backend-2]:-0}"
p1=$(( 100 * c1 / N )); p2=$(( 100 * c2 / N ))
info "backend-1=${c1} (${p1}%) backend-2=${c2} (${p2}%) dari ${N}"

if [[ "${WEIGHTS}" == "1:1" ]]; then
    if (( p1 >= lo && p1 <= hi && p2 >= lo && p2 <= hi )); then
        pass "Distribusi 1:1: tiap backend ${lo}-${hi}% (AC-2.1.1, NFR-1.2)"
    else
        fail "Distribusi 1:1 di luar ${lo}-${hi}% (AC-2.1.1)"
    fi
else
    if (( p1 >= lo && p1 <= hi )); then
        pass "Distribusi ${WEIGHTS}: backend1 ${p1}% (${lo}-${hi}%) (AC-2.5.1)"
    else
        fail "Distribusi ${WEIGHTS}: backend1 ${p1}%, harus ${lo}-${hi}% (AC-2.5.1)"
    fi
fi
summary
