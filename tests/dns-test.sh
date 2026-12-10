#!/usr/bin/env bash
# DNS test (AC-1.1.1 to AC-1.1.4, AC-1.2.1, AC-1.3.1, AC-1.3.2, T-8).
#
# Usage: tests/dns-test.sh [--external example.com]
#   AC-1.3.1 (recursion allowed) is only meaningful from a client inside SUBNET.
#   AC-1.3.2 (REFUSED) is checked from a container on the default Docker bridge when docker is
#   available; that source is outside SUBNET. If the published SRV_IP is not reachable from a
#   container (e.g. a loopback SRV_IP on a laptop), the query is sent from this host instead,
#   which only proves the point when this host is outside SUBNET; inside SUBNET it is skipped.
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

EXTERNAL="example.com"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --external) EXTERNAL="$2"; shift 2 ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

need dig awk
load_site_env
EXPECTED_A="${EXPECTED_A:-${SRV_IP}}"
REVERSE_IP="${REVERSE_IP:-${EXPECTED_A}}"

in_subnet() {
    # $1 ip, $2 cidr
    awk -v ip="$1" -v cidr="$2" 'BEGIN{
        split(cidr, c, "/"); split(ip, a, "."); split(c[1], b, ".");
        ia = ((a[1]*256 + a[2])*256 + a[3])*256 + a[4];
        ib = ((b[1]*256 + b[2])*256 + b[3])*256 + b[4];
        m = 2^(32 - c[2]); exit !(int(ia / m) == int(ib / m)) }'
}

echo "== DNS test (server ${DNS_SERVER})"
ok=0; total=0
for name in ns1 www stats nfs; do
    total=$((total + 1))
    got="$(dns_a "${name}.${DOMAIN}")"
    if [[ "${got}" == "${EXPECTED_A}" ]]; then ok=$((ok + 1)); fi
    info "${name}.${DOMAIN} A -> ${got:-<kosong>}"
done
if (( ok == total )); then pass "${ok}/${total} record A benar (AC-1.1.1, AC-1.1.2, T-8)"; else fail "${ok}/${total} record A benar (AC-1.1.2, T-8)"; fi

if command -v nslookup >/dev/null 2>&1; then
    if nslookup "www.${DOMAIN}" "${DNS_SERVER}" 2>/dev/null | grep -q "Address: ${EXPECTED_A}"; then
        pass "nslookup www.${DOMAIN} -> ${EXPECTED_A} (AC-1.1.1)"
    else
        fail "nslookup www.${DOMAIN} tidak menjawab ${EXPECTED_A} (AC-1.1.1)"
    fi
fi

st="$(dns_status "xyz.${DOMAIN}" A)"
if [[ "${st}" == "NXDOMAIN" ]]; then pass "xyz.${DOMAIN} -> NXDOMAIN (AC-1.1.3)"; else fail "xyz.${DOMAIN} -> ${st:-timeout} (AC-1.1.3)"; fi

if command -v docker >/dev/null 2>&1 && docker inspect dns >/dev/null 2>&1; then
    if docker exec dns named-checkconf -z /etc/bind/named.conf >/dev/null 2>&1 \
        && docker exec dns named-checkzone "${DOMAIN}" "/etc/bind/zones/db.${DOMAIN}" >/dev/null 2>&1; then
        pass "named-checkconf dan named-checkzone di container dns bersih (AC-1.1.4)"
    else
        fail "named-checkconf/named-checkzone melaporkan error (AC-1.1.4)"
    fi
else
    skip "named-checkconf: butuh docker dan container dns (AC-1.1.4)"
fi

ptr="$(dig @"${DNS_SERVER}" +short -x "${REVERSE_IP}")"
if [[ "${ptr}" == *".${DOMAIN}." ]]; then pass "dig -x ${REVERSE_IP} -> ${ptr} (AC-1.2.1)"; else fail "dig -x ${REVERSE_IP} -> '${ptr}' (AC-1.2.1)"; fi

# True if the IP is inside any range of the comma-separated SUBNET list.
in_any_subnet() {
    local ip="$1" net
    IFS=',' read -r -a _nets <<<"$2"
    for net in "${_nets[@]}"; do in_subnet "${ip}" "${net}" && return 0; done
    return 1
}

# Recursion from inside SUBNET (AC-1.3.1).
my_ip="$(ip -4 route get "${SRV_IP}" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')"
if [[ -n "${my_ip}" ]] && [[ -n "${SUBNET:-}" ]] && in_any_subnet "${my_ip}" "${SUBNET}" && [[ "${my_ip}" != "${SRV_IP}" ]]; then
    st="$(dns_status "${EXTERNAL}" A)"
    if [[ "${st}" == "NOERROR" ]]; then pass "Rekursi dari ${my_ip} (SUBNET): ${EXTERNAL} -> NOERROR (AC-1.3.1)"; else fail "Rekursi dari SUBNET: ${EXTERNAL} -> ${st:-timeout} (AC-1.3.1)"; fi
else
    skip "Rekursi dari SUBNET: jalankan dari klien lab di ${SUBNET:-SUBNET} (AC-1.3.1)"
fi

# Recursion from outside SUBNET must be REFUSED (AC-1.3.2).
st=""
if command -v docker >/dev/null 2>&1 && docker inspect dns >/dev/null 2>&1; then
    img="$(docker inspect -f '{{.Config.Image}}' dns)"
    st="$(docker run --rm --network bridge --entrypoint dig "${img}" @"${SRV_IP}" +time=2 +tries=1 "${EXTERNAL}" A 2>/dev/null \
        | sed -n 's/.*status: \([A-Z]*\).*/\1/p' | head -n1)"
    src="container di jaringan bridge"
fi
host_in_subnet=0
if [[ -n "${my_ip}" && -n "${SUBNET:-}" ]] && in_any_subnet "${my_ip}" "${SUBNET}"; then host_in_subnet=1; fi
if [[ -z "${st}" ]] && (( host_in_subnet )); then
    # A query from this host only proves AC-1.3.2 when the host is outside SUBNET.
    skip "Rekursi dari luar SUBNET: host ini (${my_ip}) ada di SUBNET; jalankan di VPS (container di bridge) (AC-1.3.2)"
    summary
    exit $?
fi
if [[ -z "${st}" ]]; then
    st="$(dns_status "${EXTERNAL}" A)"
    src="host ini (${my_ip:-?})"
fi
if [[ "${st}" == "REFUSED" ]]; then
    pass "Rekursi dari ${src} (luar SUBNET) -> REFUSED (AC-1.3.2)"
else
    fail "Rekursi dari ${src} -> ${st:-timeout}, harus REFUSED (AC-1.3.2)"
    [[ -z "${st}" ]] && info "timeout bisa berarti DOCKER-USER sudah membuang paket dari sumber itu sebelum sampai ke Bind9"
fi

summary
