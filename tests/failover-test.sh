#!/usr/bin/env bash
# Failover test (AC-2.2.1, AC-2.2.2, AC-2.3.2, NFR-1.1, NFR-2.1, T-1).
#
# Usage:
#   tests/failover-test.sh [--target backend1] [--duration 60] [--stop-at 20] [--start-at 40]
#                          [--interval 0.2] [--yes]
#   tests/failover-test.sh --detect-trials 5 [--target backend1] [--yes]
#
# Default mode: sends 1 request every --interval seconds to http://www.<domain>/ for
# --duration seconds, runs `docker stop <target>` at --stop-at and `docker start <target>`
# at --start-at, then reports the share of HTTP 200 and how long HAProxy took to mark the
# target DOWN and UP again (read from the HAProxy runtime API, the same data as the stats page).
# --detect-trials N: only N stop/start cycles without traffic; reports the maximum (NFR-1.1).
#
# Run on the VM host (needs docker). Containers outside the stub stack are only stopped with
# --yes, inside an announced global test window (CONTRIBUTING §6).
# A summary is written to evidence/failover-<timestamp>.txt.
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

TARGET="backend1"; DURATION=60; STOP_AT=20; START_AT=40; INTERVAL=0.2; YES=0; TRIALS=0
LIMIT_DOWN=10; LIMIT_UP=10; MIN_OK_PCT=99
while [[ $# -gt 0 ]]; do
    case "$1" in
        --target) TARGET="$2"; shift 2 ;;
        --duration) DURATION="$2"; shift 2 ;;
        --stop-at) STOP_AT="$2"; shift 2 ;;
        --start-at) START_AT="$2"; shift 2 ;;
        --interval) INTERVAL="$2"; shift 2 ;;
        --detect-trials) TRIALS="$2"; shift 2 ;;
        --yes) YES=1; shift ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

need docker curl dig awk
load_site_env
WWW_IP="${WWW_IP:-$(www_ip)}"; export WWW_IP
guard_container "${TARGET}" "${YES}"
[[ "$(server_status "${TARGET}")" == "UP" ]] || die "${TARGET} is not UP in HAProxy; fix that first"

OUT="$(evidence_file failover)"
RESULT_LOG="${OUT}"
log() { printf '%s\n' "$*" | tee -a "${OUT}"; }
log "Tangguh failover test $(date -Iseconds) target=${TARGET} www=${WWW_IP}"

# --detect-trials mode ------------------------------------------------------------------
if (( TRIALS > 0 )); then
    max_down=0; max_up=0
    for ((t = 1; t <= TRIALS; t++)); do
        docker stop "${TARGET}" >/dev/null
        d="$(wait_status "${TARGET}" '^(DOWN|MAINT)' 30)" || d="timeout(${d})"
        docker start "${TARGET}" >/dev/null
        u="$(wait_status "${TARGET}" '^UP$' 30)" || u="timeout(${u})"
        log "trial ${t}: DOWN after ${d} s, UP after ${u} s"
        max_down="$(awk -v a="${max_down}" -v b="${d//[!0-9.]/}" 'BEGIN{print (b>a)?b:a}')"
        max_up="$(awk -v a="${max_up}" -v b="${u//[!0-9.]/}" 'BEGIN{print (b>a)?b:a}')"
        sleep 3
    done
    log "max DOWN ${max_down} s (limit ${LIMIT_DOWN}), max UP ${max_up} s (limit ${LIMIT_UP})"
    if awk -v d="${max_down}" -v u="${max_up}" -v ld="${LIMIT_DOWN}" -v lu="${LIMIT_UP}" 'BEGIN{exit !(d<=ld && u<=lu)}'; then
        pass "Deteksi: maks DOWN ${max_down} s, maks UP ${max_up} s dari ${TRIALS} percobaan (NFR-1.1)"
    else
        fail "Deteksi: melewati batas ${LIMIT_DOWN} s (NFR-1.1)"
    fi
    echo "Bukti: ${OUT}"
    summary
    exit $?
fi

# Traffic mode ----------------------------------------------------------------------------
REQ_LOG="$(mktemp)"
trap 'rm -f "${REQ_LOG}"; docker start "${TARGET}" >/dev/null 2>&1' EXIT

traffic() {
    local start end code
    start="$(now)"
    end="$(awk -v a="${start}" -v d="${DURATION}" 'BEGIN{printf "%.3f", a+d}')"
    while awk -v e="${end}" -v n="$(now)" 'BEGIN{exit !(n<e)}'; do
        code="$(curl_www / -o /dev/null -w '%{http_code}' --max-time 10 2>/dev/null)"
        printf '%s %s\n' "$(elapsed "${start}")" "${code:-000}" >> "${REQ_LOG}"
        sleep "${INTERVAL}"
    done
}

traffic &
TRAFFIC_PID=$!
T0="$(now)"
at() { while awk -v a="${T0}" -v t="$1" -v n="$(now)" 'BEGIN{exit !(n-a<t)}'; do sleep 0.05; done; }

at "${STOP_AT}"
log "t=$(elapsed "${T0}") docker stop ${TARGET}"
docker stop "${TARGET}" >/dev/null &
down_s="$(wait_status "${TARGET}" '^(DOWN|MAINT)' 30)"; down_rc=$?
log "${TARGET} marked $(server_status "${TARGET}") after ${down_s} s"

at "${START_AT}"
log "t=$(elapsed "${T0}") docker start ${TARGET}"
docker start "${TARGET}" >/dev/null
up_s="$(wait_status "${TARGET}" '^UP$' 30)"; up_rc=$?
log "${TARGET} marked UP after ${up_s} s"

wait "${TRAFFIC_PID}"
total="$(wc -l < "${REQ_LOG}")"
ok="$(awk '$2=="200"' "${REQ_LOG}" | wc -l)"
pct="$(awk -v o="${ok}" -v t="${total}" 'BEGIN{printf "%.2f", (t>0)?100*o/t:0}')"
log "requests=${total} http200=${ok} (${pct}%)"
awk '$2!="200"{print "  non-200 at t=" $1 " code=" $2}' "${REQ_LOG}" | tee -a "${OUT}"

if awk -v p="${pct}" -v m="${MIN_OK_PCT}" 'BEGIN{exit !(p>=m)}'; then
    pass "Failover: ${pct}% HTTP 200 dari ${total} request (AC-2.2.1, T-1)"
else
    fail "Failover: ${pct}% HTTP 200 (< ${MIN_OK_PCT}%) (AC-2.2.1, T-1)"
fi
if (( down_rc == 0 )) && awk -v d="${down_s}" -v l="${LIMIT_DOWN}" 'BEGIN{exit !(d<=l)}'; then
    pass "Failover: ${TARGET} ditandai DOWN dalam ${down_s} s (AC-2.2.1, AC-2.3.2, NFR-1.1)"
else
    fail "Failover: ${TARGET} tidak DOWN dalam ${LIMIT_DOWN} s (${down_s} s)"
fi
if (( up_rc == 0 )) && awk -v d="${up_s}" -v l="${LIMIT_UP}" 'BEGIN{exit !(d<=l)}'; then
    pass "Recovery: ${TARGET} UP kembali dalam ${up_s} s (AC-2.2.2)"
else
    fail "Recovery: ${TARGET} tidak UP dalam ${LIMIT_UP} s (${up_s} s)"
fi
echo "Bukti: ${OUT}"
summary
