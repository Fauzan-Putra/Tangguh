#!/usr/bin/env bash
# UFW for native host services (Service Contract A.7 point 4, ADR-0004, WB-B4, AC-6.2.1).
#
# Usage: sudo configs/platform/ufw.sh [--env FILE] [--no-tailscale] [--enable [--force]] [--dry-run]
#   --env FILE      file with SUBNET (default compose/network/site.env of this clone)
#   --no-tailscale  do not allow SSH on tailscale0
#   --enable        run `ufw --force enable` after adding the rules. The SSH session check
#                   runs first: when a current SSH session comes from an address that the
#                   new rules would not allow, nothing is changed (unless --force is given).
#   --dry-run       print the ufw commands only (no root needed)
#
# Rules: default deny incoming, default allow outgoing, 22/tcp from every SUBNET range, 22/tcp
# on tailscale0 only (SSH admin access when a laptop is outside SUBNET, see #23). rpcbind (111)
# and nfsd (2049) stay closed to the network; the NFS mount from the host to itself uses lo.
# Never runs `ufw reset` or `ufw disable` (CONTRIBUTING §6). Re-running is safe: ufw skips
# rules that already exist.
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE="${REPO_ROOT}/compose/network/site.env"
TAILSCALE=1; ENABLE=0; FORCE=0; DRY_RUN=0
TS_IFACE="${TS_IFACE:-tailscale0}"
while (($#)); do
    case "$1" in
        --env) ENV_FILE="${2:?--env needs a file}"; shift 2 ;;
        --no-tailscale) TAILSCALE=0; shift ;;
        --enable) ENABLE=1; shift ;;
        --force) FORCE=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
        *) echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
    esac
done

die() { echo "ERROR: $*" >&2; exit 1; }

ip_to_int() {
    local a b c d
    IFS=. read -r a b c d <<<"$1"
    echo $(( (10#$a << 24) | (10#$b << 16) | (10#$c << 8) | 10#$d ))
}
valid_ipv4() {
    local o
    [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
    for o in "${BASH_REMATCH[@]:1}"; do ((10#$o <= 255)) || return 1; done
}
in_cidr() {
    local ip="$1" net="${2%/*}" bits="${2#*/}" mask
    mask=$(( bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF ))
    (( ($(ip_to_int "$ip") & mask) == ($(ip_to_int "$net") & mask) ))
}

[[ -r "${ENV_FILE}" ]] || die "cannot read ${ENV_FILE}"
SUBNET="$(grep -E '^SUBNET=' "${ENV_FILE}" | tail -n1 | cut -d= -f2-)"
[[ -n "${SUBNET}" ]] || die "SUBNET missing in ${ENV_FILE}"
IFS=',' read -r -a NETS <<<"${SUBNET}"
valid_cidr() {
    [[ "$1" == */* ]] || return 1
    valid_ipv4 "${1%/*}" || return 1
    [[ "${1#*/}" =~ ^[0-9]{1,2}$ ]] && ((10#${1#*/} <= 32))
}
for net in "${NETS[@]}"; do
    valid_cidr "$net" || die "invalid CIDR in SUBNET: ${net}"
done

CMDS=(
    "ufw default deny incoming"
    "ufw default allow outgoing"
)
for net in "${NETS[@]}"; do
    CMDS+=("ufw allow from ${net} to any port 22 proto tcp comment tangguh-ssh")
done
if ((TAILSCALE)); then
    CMDS+=("ufw allow in on ${TS_IFACE} to any port 22 proto tcp comment tangguh-tailscale-ssh")
fi

if ((DRY_RUN)); then
    printf '%s\n' "${CMDS[@]}"
    ((ENABLE)) && echo "ufw --force enable"
    exit 0
fi

[[ $EUID -eq 0 ]] || die "run with sudo (or use --dry-run)"
command -v ufw >/dev/null || die "ufw not installed"

if ((ENABLE)); then
    # Peers of established SSH sessions on this host.
    blocked=()
    while read -r peer; do
        [[ -n "$peer" ]] || continue
        ok=0
        for net in "${NETS[@]}"; do in_cidr "$peer" "$net" && ok=1 && break; done
        if ((!ok && TAILSCALE)) && ip -4 -o addr show dev "${TS_IFACE}" 2>/dev/null | grep -q inet &&
            in_cidr "$peer" 100.64.0.0/10; then
            ok=1
        fi
        ((ok)) || blocked+=("$peer")
    done < <(ss -Htn state established '( sport = :22 )' 2>/dev/null |
             awk '{print $NF}' | sed -E 's/^\[?(::ffff:)?//; s/\]?:[0-9]+$//' | grep -E '^[0-9.]+$' | sort -u)
    if ((${#blocked[@]})) && ((!FORCE)); then
        echo "Current SSH sessions from ${blocked[*]} would not be allowed for NEW connections." >&2
        die "no UFW change made. Reconnect from SUBNET or Tailscale, or rerun with --enable --force."
    fi
fi

for c in "${CMDS[@]}"; do
    read -r -a args <<<"$c"
    "${args[@]}"
done

if ((ENABLE)); then
    ufw --force enable
fi
ufw status verbose
