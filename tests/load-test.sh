#!/usr/bin/env bash
# Load test with ApacheBench (F-6.7, AC-6.7.1, NFR-1.4, T-7).
#
# Usage: tests/load-test.sh [--requests 1000] [--concurrency 20] [--compare] [--yes]
#   Runs `ab -l -n 1000 -c 20` against http://www.<domain>/ and checks: 0 failed requests,
#   0 non-2xx responses, p95 < 1000 ms.
#   --compare  also runs the test with only one backend (docker stop backend2, then start it
#              again) and records both results for the report. Outside the stub stack this
#              needs --yes inside an announced global test window (CONTRIBUTING §6).
# Results (with the VM spec) are written to evidence/load-<timestamp>.txt.
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

N=1000; C=20; COMPARE=0; YES=0; P95_LIMIT_MS=1000
while [[ $# -gt 0 ]]; do
    case "$1" in
        --requests) N="$2"; shift 2 ;;
        --concurrency) C="$2"; shift 2 ;;
        --compare) COMPARE=1; shift ;;
        --yes) YES=1; shift ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

need ab curl dig awk
load_site_env
WWW_IP="${WWW_IP:-$(www_ip)}"; export WWW_IP
OUT="$(evidence_file load)"
RESULT_LOG="${OUT}"

{
    echo "Tangguh load test $(date -Iseconds): ab -l -n ${N} -c ${C} http://www.${DOMAIN}/ (address ${WWW_IP})"
    echo "Host: $(uname -n), CPU: $(nproc) core, RAM: $(awk '/MemTotal/{printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
} | tee "${OUT}"

# Runs ab once; prints "failed non2xx p95 rps".
run_ab() {
    local label="$1" raw failed non2xx p95 rps
    raw="$(ab -l -q -n "${N}" -c "${C}" -H "Host: www.${DOMAIN}" "http://${WWW_IP}/" 2>&1)"
    printf '\n--- %s\n%s\n' "${label}" "${raw}" >> "${OUT}"
    failed="$(awk '/^Failed requests:/{print $3}' <<<"${raw}")"
    non2xx="$(awk '/^Non-2xx responses:/{print $3}' <<<"${raw}")"
    p95="$(awk '$1=="95%"{print $2}' <<<"${raw}")"
    rps="$(awk '/^Requests per second:/{print $4}' <<<"${raw}")"
    printf '%s %s %s %s\n' "${failed:-?}" "${non2xx:-0}" "${p95:-?}" "${rps:-?}"
}

check() {
    local label="$1" failed="$2" non2xx="$3" p95="$4" rps="$5"
    info "${label}: failed=${failed} non-2xx=${non2xx} p95=${p95} ms rps=${rps}"
    if [[ "${failed}" == "0" && "${non2xx}" == "0" && "${p95}" =~ ^[0-9]+$ ]] && (( p95 < P95_LIMIT_MS )); then
        pass "${label}: 0 gagal, p95 ${p95} ms < ${P95_LIMIT_MS} ms (AC-6.7.1, T-7)"
    else
        fail "${label}: gagal=${failed}, non-2xx=${non2xx}, p95=${p95} ms (AC-6.7.1, T-7)"
    fi
}

read -r f n p r < <(run_ab "2 backend")
check "2 backend" "${f}" "${n}" "${p}" "${r}"

if (( COMPARE )); then
    need docker
    guard_container backend2 "${YES}"
    trap 'docker start backend2 >/dev/null 2>&1' EXIT
    docker stop backend2 >/dev/null
    wait_status backend2 '^(DOWN|MAINT)' 30 >/dev/null || die "backend2 did not go DOWN"
    read -r f1 n1 p1 r1 < <(run_ab "1 backend")
    docker start backend2 >/dev/null
    wait_status backend2 '^UP$' 30 >/dev/null || info "backend2 is not UP yet"
    info "1 backend: failed=${f1} non-2xx=${n1} p95=${p1} ms rps=${r1} (informasi untuk laporan)"
    printf '\nPerbandingan: 2 backend p95=%s ms rps=%s | 1 backend p95=%s ms rps=%s\n' "${p}" "${r}" "${p1}" "${r1}" >> "${OUT}"
fi
echo "Bukti: ${OUT}"
summary
