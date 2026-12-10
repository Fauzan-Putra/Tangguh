#!/usr/bin/env bash
# Fill the DOCKER-USER chain for Tangguh (Service Contract A.7, ADR-0004, WB-B4, AC-6.2.3/6.2.4).
#
# Usage: tangguh-docker-user [--env FILE] [--dry-run]
#   --env FILE  file with SRV_IP and SUBNET (default /etc/tangguh/site.env, a copy of
#               compose/network/site.env)
#   --dry-run   print the rules instead of applying them (no root needed)
#
# Packets that reach DOCKER-USER were already DNATed, so the original destination is matched
# with conntrack. Only traffic whose original destination is SRV_IP is filtered: published
# ports 53/udp, 53/tcp, 80/tcp, 8404/tcp (plus EXTRA_PORTS, e.g. "tcp:443" after F-2.7) are
# allowed from each SUBNET range, everything else to SRV_IP is dropped. Container egress and
# container-to-container traffic are not touched. Only the DOCKER-USER chain is flushed
# (CONTRIBUTING §6 exception).
set -Eeuo pipefail

ENV_FILE="/etc/tangguh/site.env"
DRY_RUN=0
while (($#)); do
    case "$1" in
        --env) ENV_FILE="${2:?--env needs a file}"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
        *) echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
    esac
done

die() { echo "ERROR: $*" >&2; exit 1; }

read_value() {
    local key="$1" line
    line="$(grep -E "^${key}=" "${ENV_FILE}" | tail -n1)" || return 1
    printf '%s\n' "${line#*=}"
}

valid_ipv4() {
    local ip="$1" o
    [[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
    for o in "${BASH_REMATCH[@]:1}"; do ((10#$o <= 255)) || return 1; done
}

valid_cidr() {
    local cidr="$1"
    [[ "$cidr" == */* ]] || return 1
    valid_ipv4 "${cidr%/*}" || return 1
    [[ "${cidr#*/}" =~ ^[0-9]{1,2}$ ]] && ((10#${cidr#*/} <= 32))
}

[[ -r "${ENV_FILE}" ]] || die "cannot read ${ENV_FILE}"
SRV_IP="$(read_value SRV_IP)" || die "SRV_IP missing in ${ENV_FILE}"
SUBNET="$(read_value SUBNET)" || die "SUBNET missing in ${ENV_FILE}"
valid_ipv4 "${SRV_IP}" || die "SRV_IP is not an IPv4 address: ${SRV_IP}"
IFS=',' read -r -a NETS <<<"${SUBNET}"
((${#NETS[@]} > 0)) || die "SUBNET is empty"
for net in "${NETS[@]}"; do valid_cidr "${net}" || die "invalid CIDR in SUBNET: ${net}"; done

PORTS=(udp:53 tcp:53 tcp:80 tcp:8404)
if [[ -n "${EXTRA_PORTS:-}" ]]; then
    read -r -a extra <<<"${EXTRA_PORTS//,/ }"
    PORTS+=("${extra[@]}")
fi
for p in "${PORTS[@]}"; do
    [[ "$p" =~ ^(tcp|udp):[0-9]{1,5}$ ]] || die "invalid port spec (proto:port): ${p}"
done

RULES=()
RULES+=("-m conntrack --ctstate RELATED,ESTABLISHED -m comment --comment tangguh -j RETURN")
for net in "${NETS[@]}"; do
    for p in "${PORTS[@]}"; do
        RULES+=("-s ${net} -p ${p%%:*} -m conntrack --ctorigdst ${SRV_IP} --ctorigdstport ${p##*:} -m comment --comment tangguh -j RETURN")
    done
done
RULES+=("-m conntrack --ctorigdst ${SRV_IP} -m comment --comment tangguh -j DROP")
RULES+=("-j RETURN")

if ((DRY_RUN)); then
    echo "-F DOCKER-USER"
    for r in "${RULES[@]}"; do echo "-A DOCKER-USER ${r}"; done
    exit 0
fi

[[ $EUID -eq 0 ]] || die "run as root (or use --dry-run)"
command -v iptables >/dev/null || die "iptables not found"

# Docker creates DOCKER-USER when it starts; wait for it after boot.
for _ in $(seq 30); do
    iptables -w -n -L DOCKER-USER >/dev/null 2>&1 && break
    sleep 1
done
iptables -w -n -L DOCKER-USER >/dev/null 2>&1 || die "chain DOCKER-USER not found (is Docker running?)"

iptables -w -F DOCKER-USER
for r in "${RULES[@]}"; do
    read -r -a args <<<"${r}"
    iptables -w -A DOCKER-USER "${args[@]}"
done
echo "DOCKER-USER: ${#RULES[@]} rules for SRV_IP=${SRV_IP}, SUBNET=${SUBNET}"
