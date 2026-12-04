#!/usr/bin/env bash
# HTTPS test (F-2.7, AC-2.6.1, AC-2.6.2, NFR-3.8). Run after the TLS override is active.
#
# Usage: tests/tls-test.sh
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

need curl openssl dig
load_site_env
WWW_IP="${WWW_IP:-$(www_ip)}"
HOST="www.${DOMAIN}"

code="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 5 --resolve "${HOST}:443:${WWW_IP}" "https://${HOST}/")"
if [[ "${code}" == "200" ]]; then pass "HTTPS: GET https://${HOST}/ -> 200 (AC-2.6.1)"; else fail "HTTPS: GET https://${HOST}/ -> ${code} (AC-2.6.1)"; fi

tls_ok() { openssl s_client -connect "${WWW_IP}:443" -servername "${HOST}" "$1" </dev/null >/dev/null 2>&1; }
if tls_ok -tls1_2 && tls_ok -tls1_3; then pass "TLS 1.2 dan 1.3 diterima (AC-2.6.1, NFR-3.8)"; else fail "TLS 1.2/1.3 tidak diterima (AC-2.6.1)"; fi
if tls_ok -tls1_1 || tls_ok -tls1; then fail "TLS < 1.2 masih diterima (NFR-3.8)"; else pass "TLS 1.0/1.1 ditolak (NFR-3.8)"; fi

hdr="$(curl -s -o /dev/null -D - --max-time 5 --resolve "${HOST}:80:${WWW_IP}" "http://${HOST}/" | tr -d '\r')"
status="$(awk 'NR==1{print $2}' <<<"${hdr}")"
loc="$(awk -F': ' 'tolower($1)=="location"{print $2}' <<<"${hdr}")"
if [[ "${status}" == "301" && "${loc}" == "https://${HOST}/" ]]; then
    pass "HTTP -> 301 ${loc} (AC-2.6.2)"
else
    fail "HTTP -> ${status} ${loc} (AC-2.6.2)"
fi
summary
