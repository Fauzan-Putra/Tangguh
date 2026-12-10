#!/usr/bin/env bash
# Tangguh source filter for published container ports (Service Contract A.7, ADR-0004, WB-B4,
# AC-6.2.3/6.2.4).
#
# Usage: tangguh-docker-user [--env FILE] [--dry-run | --remove | --status]
#   --env FILE  file with SRV_IP and SUBNET (default /etc/tangguh/site.env, a copy of
#               compose/network/site.env)
#   --dry-run   validate the input and print the rules; no change, no root needed
#   --remove    remove only Tangguh's jump and chain (rollback); other DOCKER-USER rules stay
#   --status    print the jump and Tangguh's chain
#
# Rules live in a dedicated chain TANGGUH-DOCKER-USER, reached by one jump at the top of
# DOCKER-USER. DOCKER-USER itself is never flushed, so rules of other users stay untouched.
# Packets were already DNATed, so the original destination is matched with conntrack. Only the
# Tangguh ports on SRV_IP are filtered: 53/udp, 53/tcp, 80/tcp, 8404/tcp (plus EXTRA_PORTS,
# e.g. "tcp:443" after F-2.7) are allowed from each SUBNET range and dropped from any other
# source. Other ports on SRV_IP, container egress and container-to-container traffic are not
# touched. A new chain is built and validated first, then swapped in, so a failed run leaves
# the previous rules active.
set -Eeuo pipefail

CHAIN="TANGGUH-DOCKER-USER"
NEW_CHAIN="TANGGUH-DOCKER-USER-NEW"
ENV_FILE="/etc/tangguh/site.env"
MODE="apply"
while (($#)); do
    case "$1" in
        --env) ENV_FILE="${2:?--env needs a file}"; shift 2 ;;
        --dry-run) MODE="dry-run"; shift ;;
        --remove) MODE="remove"; shift ;;
        --status) MODE="status"; shift ;;
        -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
        *) echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
    esac
done

die() { echo "ERROR: $*" >&2; exit 1; }
ipt() { iptables -w "$@"; }
chain_exists() { ipt -n -L "$1" >/dev/null 2>&1; }

# Delete every jump from DOCKER-USER to the given chain, then the chain itself.
drop_chain() {
    local c="$1"
    if chain_exists DOCKER-USER; then
        while ipt -C DOCKER-USER -j "$c" 2>/dev/null; do ipt -D DOCKER-USER -j "$c"; done
    fi
    if chain_exists "$c"; then
        ipt -F "$c"
        ipt -X "$c"
    fi
}

need_root() {
    [[ $EUID -eq 0 ]] || die "run as root (or use --dry-run)"
    command -v iptables >/dev/null || die "iptables not found"
}

if [[ "${MODE}" == "remove" ]]; then
    need_root
    drop_chain "${NEW_CHAIN}"
    drop_chain "${CHAIN}"
    echo "Removed ${CHAIN} and its jump; other DOCKER-USER rules were not changed."
    exit 0
fi
if [[ "${MODE}" == "status" ]]; then
    need_root
    ipt -S DOCKER-USER 2>/dev/null | grep -E -- "-j (${CHAIN}|${NEW_CHAIN})$" || echo "no jump to ${CHAIN}"
    ipt -S "${CHAIN}" 2>/dev/null || echo "chain ${CHAIN} not present"
    exit 0
fi

# --- validate all input before any change ---------------------------------------------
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
valid_port_spec() {
    [[ "$1" =~ ^(tcp|udp):([0-9]{1,5})$ ]] || return 1
    ((10#${BASH_REMATCH[2]} >= 1 && 10#${BASH_REMATCH[2]} <= 65535))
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
    valid_port_spec "$p" || die "invalid port spec (proto:1-65535): ${p}"
done

RULES=("-m conntrack --ctstate RELATED,ESTABLISHED -j RETURN")
for p in "${PORTS[@]}"; do
    match="-p ${p%%:*} -m conntrack --ctorigdst ${SRV_IP} --ctorigdstport ${p##*:}"
    for net in "${NETS[@]}"; do
        RULES+=("-s ${net} ${match} -j RETURN")
    done
    RULES+=("${match} -j DROP")
done
RULES+=("-j RETURN")

if [[ "${MODE}" == "dry-run" ]]; then
    echo "-N ${CHAIN}"
    for r in "${RULES[@]}"; do echo "-A ${CHAIN} ${r}"; done
    echo "-I DOCKER-USER 1 -j ${CHAIN}"
    exit 0
fi

# --- apply -----------------------------------------------------------------------------
need_root
# Docker creates DOCKER-USER when it starts; wait for it after boot.
for _ in $(seq 30); do
    chain_exists DOCKER-USER && break
    sleep 1
done
chain_exists DOCKER-USER || die "chain DOCKER-USER not found (is Docker running?)"

drop_chain "${NEW_CHAIN}"
ipt -N "${NEW_CHAIN}"
trap 'drop_chain "${NEW_CHAIN}" 2>/dev/null || true' ERR
for r in "${RULES[@]}"; do
    read -r -a args <<<"${r}"
    ipt -A "${NEW_CHAIN}" "${args[@]}"
done
trap - ERR

# Swap: new jump first, then remove the old chain, then take over the fixed name.
ipt -I DOCKER-USER 1 -j "${NEW_CHAIN}"
drop_chain "${CHAIN}"
ipt -E "${NEW_CHAIN}" "${CHAIN}"
echo "${CHAIN}: ${#RULES[@]} rules for SRV_IP=${SRV_IP}, SUBNET=${SUBNET}, ports=${PORTS[*]}"
