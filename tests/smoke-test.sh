#!/usr/bin/env bash
# Smoke test for Tangguh (F-6.6, AC-6.6.1). Prints PASS/FAIL/SKIP per check and exits 0
# only if nothing failed.
#
# Usage: tests/smoke-test.sh [--mode integrated|stub] [--strict] [-h]
#   --mode stub        against the stub stack (M1, UG-A): content and guestbook checks are skipped
#   --mode integrated  against the real stack (IG-3, IG-5); default
#   --strict           a SKIP also makes the exit code non-zero
#
# Run on the VM host for the full set (propagation and guestbook use 127.0.0.1:8081/8082 and
# `sudo` on /srv/web). From a lab client the host-only checks are skipped.
#
# Environment (all optional):
#   SITE_ENV            file with SRV_IP/SUBNET/CLIENT_IP (default compose/network/site.env)
#   SRV_IP, DNS_SERVER  override the values from SITE_ENV
#   EXPECTED_A          IP that every A record must have (default SRV_IP)
#   WWW_IP              address used for HTTP (default: what the lab DNS returns for www)
#   STATS_PASSWORD_FILE stats password (default /etc/tangguh/secrets/stats_password)
#   XFF_EXPECT          client IP that must appear in the backend log (AC-2.1.3)
#   GB_NAME_FIELD, GB_MESSAGE_FIELD   guestbook form fields (default name, message)
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

MODE="integrated"
STRICT=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode) MODE="${2:-}"; shift 2 ;;
        --strict) STRICT=1; shift ;;
        -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done
[[ "${MODE}" == "stub" || "${MODE}" == "integrated" ]] || die "--mode must be stub or integrated"

need dig curl awk
load_site_env
EXPECTED_A="${EXPECTED_A:-${SRV_IP}}"
TOKEN="smoke$(date +%s)$$"

have_docker=0
if command -v docker >/dev/null 2>&1 && docker inspect haproxy >/dev/null 2>&1; then
    have_docker=1
fi
on_host=0
if curl -s -o /dev/null --max-time 2 http://127.0.0.1:8081/health 2>/dev/null; then
    on_host=1
fi

echo "== Tangguh smoke test (mode=${MODE}, DNS=${DNS_SERVER}, SRV_IP=${SRV_IP})"

# 1. DNS ---------------------------------------------------------------------------------
echo "-- DNS"
dns_ok=1
for name in ns1 www stats nfs; do
    got="$(dns_a "${name}.${DOMAIN}")"
    if [[ "${got}" == "${EXPECTED_A}" ]]; then
        info "${name}.${DOMAIN} -> ${got}"
    else
        dns_ok=0
        info "${name}.${DOMAIN} -> '${got}' (expected ${EXPECTED_A})"
    fi
done
if (( dns_ok )); then pass "DNS: semua A record = ${EXPECTED_A} (AC-1.1.1, AC-1.1.2)"; else fail "DNS: A record salah atau tidak dijawab (AC-1.1.2)"; fi

status="$(dns_status "xyz-${TOKEN}.${DOMAIN}" A)"
if [[ "${status}" == "NXDOMAIN" ]]; then pass "DNS: nama tidak ada -> NXDOMAIN (AC-1.1.3)"; else fail "DNS: nama tidak ada -> '${status:-timeout}' (AC-1.1.3)"; fi

WWW_IP="${WWW_IP:-$(www_ip)}"
export WWW_IP

# 2. Health ------------------------------------------------------------------------------
echo "-- Health"
body="$(curl_www /health -w '\n%{http_code}' 2>/dev/null)"
code="${body##*$'\n'}"
if [[ "${code}" == "200" && "${body%%$'\n'*}" == OK* ]]; then
    pass "Health: GET /health lewat www -> 200 OK"
else
    fail "Health: GET /health lewat www -> ${code:-tidak ada respons}"
fi

# 3. Distribution ------------------------------------------------------------------------
echo "-- Distribusi"
declare -A counts=()
prev=""; alternating=1; total=100
for ((i = 0; i < total; i++)); do
    b="$(x_backend)"
    counts["${b:-none}"]=$(( ${counts["${b:-none}"]:-0} + 1 ))
    if [[ -n "${prev}" && "${b}" == "${prev}" ]]; then alternating=0; fi
    prev="${b}"
done
c1="${counts[backend-1]:-0}"; c2="${counts[backend-2]:-0}"
info "backend-1=${c1} backend-2=${c2} lainnya=$(( total - c1 - c2 ))"
if (( c1 >= 45 && c1 <= 55 && c2 >= 45 && c2 <= 55 )); then
    pass "Distribusi: 100 request, tiap backend 45-55 (AC-2.1.1, T-2)"
else
    fail "Distribusi: di luar 45-55 (AC-2.1.1)"
fi
if (( alternating )); then pass "Distribusi: X-Backend bergantian (AC-2.1.2)"; else fail "Distribusi: X-Backend tidak bergantian (AC-2.1.2)"; fi

# 4. X-Forwarded-For in backend logs ----------------------------------------------------
echo "-- X-Forwarded-For"
if (( have_docker )); then
    curl_www "/?xff=${TOKEN}" -o /dev/null 2>/dev/null
    curl_www "/?xff=${TOKEN}" -o /dev/null 2>/dev/null
    sleep 1
    line="$( (docker logs --since 2m backend1 2>&1; docker logs --since 2m backend2 2>&1) | grep -F "xff=${TOKEN}" | tail -n1)"
    haproxy_ip="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' haproxy)"
    if [[ -z "${line}" ]]; then
        fail "XFF: request penanda tidak ditemukan di log backend (AC-2.1.3)"
    else
        ips="$(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' <<<"${line}" | sort -u | tr '\n' ' ')"
        info "log: ${line:0:160}"
        if [[ -n "${XFF_EXPECT:-}" ]]; then
            if grep -qwF "${XFF_EXPECT}" <<<"${line}"; then pass "XFF: ${XFF_EXPECT} tercatat di log backend (AC-2.1.3)"; else fail "XFF: ${XFF_EXPECT} tidak ada di log backend (AC-2.1.3)"; fi
        else
            other=""
            for ip in ${ips}; do [[ " ${haproxy_ip} " == *" ${ip} "* ]] || other="${ip}"; done
            if [[ -n "${other}" ]]; then pass "XFF: IP klien (${other}) tercatat, bukan hanya IP HAProxy (AC-2.1.3)"; else fail "XFF: hanya IP HAProxy di log (AC-2.1.3)"; fi
        fi
    fi
else
    skip "XFF: butuh akses docker di host (AC-2.1.3)"
fi

# 5. Stats page --------------------------------------------------------------------------
echo "-- Statistik"
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://${SRV_IP}:8404/stats")"
if [[ "${code}" == "401" ]]; then pass "Statistik: tanpa kredensial -> 401 (AC-2.3.1)"; else fail "Statistik: tanpa kredensial -> ${code} (AC-2.3.1)"; fi
if csv="$(curl_stats '/stats;csv' 2>/dev/null)" && [[ -n "${csv}" ]]; then
    up="$(awk -F, '$1=="be_web" && ($2=="backend1" || $2=="backend2") && $18=="UP"' <<<"${csv}" | wc -l)"
    if (( up == 2 )); then pass "Statistik: dengan kredensial, backend1 dan backend2 UP (AC-2.3.1)"; else fail "Statistik: hanya ${up} backend UP (AC-2.3.1)"; fi
else
    skip "Statistik: password statistik tidak terbaca (STATS_PASSWORD_FILE)"
fi

# 6. Content propagation -----------------------------------------------------------------
echo "-- Propagasi konten"
if [[ "${MODE}" == "stub" ]]; then
    skip "Propagasi: tidak berlaku untuk stub (AC-3.2.1, IG-2)"
elif (( ! on_host )); then
    skip "Propagasi: butuh 127.0.0.1:8081/8082 di host VM (AC-3.2.1)"
elif ! sudo -n true 2>/dev/null; then
    skip "Propagasi: butuh sudo tanpa password untuk menulis /srv/web (AC-3.2.1)"
else
    f="/srv/web/.smoke-${TOKEN}.txt"
    printf '%s\n' "${TOKEN}" | sudo -n tee "${f}" >/dev/null && sudo -n chown 33:33 "${f}"
    start="$(now)"; seen=0
    while awk -v a="${start}" -v b="$(now)" 'BEGIN{exit !(b-a<=5)}'; do
        b1="$(curl -s --max-time 1 "http://127.0.0.1:8081/.smoke-${TOKEN}.txt")"
        b2="$(curl -s --max-time 1 "http://127.0.0.1:8082/.smoke-${TOKEN}.txt")"
        if [[ "${b1}" == "${TOKEN}" && "${b2}" == "${TOKEN}" ]]; then seen=1; break; fi
        sleep 0.5
    done
    t="$(elapsed "${start}")"
    sudo -n rm -f "${f}"
    if (( seen )); then pass "Propagasi: file baru terlihat di kedua backend dalam ${t} s (AC-3.2.1, T-3)"; else fail "Propagasi: tidak terlihat di kedua backend dalam 5 s (AC-3.2.1)"; fi
fi

# 7. Guestbook ---------------------------------------------------------------------------
echo "-- Buku tamu"
if [[ "${MODE}" == "stub" ]]; then
    skip "Buku tamu: tidak berlaku untuk stub (AC-5.2.1)"
elif (( ! on_host )); then
    skip "Buku tamu: butuh 127.0.0.1:8081/8082 di host VM (AC-5.2.1, T-4)"
else
    code="$(curl_www / -o /dev/null -w '%{http_code}' \
        --data-urlencode "${GB_NAME_FIELD:-name}=smoke-test" \
        --data-urlencode "${GB_MESSAGE_FIELD:-message}=${TOKEN}" 2>/dev/null)"
    if [[ "${code}" == "303" ]]; then pass "Buku tamu: POST / -> 303 (AC-5.2.1)"; else fail "Buku tamu: POST / -> ${code} (harus 303, AC-5.2.1)"; fi
    sleep 1
    if curl -s --max-time 5 http://127.0.0.1:8081/ | grep -qF "${TOKEN}" \
        && curl -s --max-time 5 http://127.0.0.1:8082/ | grep -qF "${TOKEN}"; then
        pass "Buku tamu: entri tampil di backend1 dan backend2 (AC-5.2.1, T-4)"
    else
        fail "Buku tamu: entri tidak tampil di kedua backend (AC-5.2.1, T-4)"
    fi
fi

summary "${STRICT}"
