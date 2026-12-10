#!/usr/bin/env bash
# UFW for native host services (Service Contract A.7 point 4, ADR-0004, WB-B4, AC-6.2.1).
#
# Usage: sudo configs/platform/ufw.sh [--env FILE] [--tailscale-ssh] [--enable] [--force] [--dry-run]
#   --env FILE       file with SUBNET (default compose/network/site.env of this clone)
#   --tailscale-ssh  also allow 22/tcp on tailscale0. NOT part of Service Contract A.7; use
#                    only after the change request for it is approved (see #31)
#   --enable         run `ufw --force enable` after adding the rules
#   --force          skip the SSH session check below
#   --dry-run        validate the input and print the ufw commands; no change, no root needed
#
# Rules: default deny incoming, default allow outgoing, 22/tcp from every SUBNET range.
# rpcbind (111) and nfsd (2049) stay closed to the network; the NFS mount from the host to
# itself uses lo. Never runs `ufw reset` or `ufw disable` (CONTRIBUTING §6). Re-running is
# safe: ufw skips rules that already exist.
#
# SSH safety check: before ANY change (also without --enable), every established SSH session
# (IPv4 and IPv6) must come from an address the new rules allow: a SUBNET range, loopback,
# or, with --tailscale-ssh, the Tailscale ranges 100.64.0.0/10 and fd7a:115c:a1e0::/48.
# Otherwise the script stops without changing anything.
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE="${REPO_ROOT}/compose/network/site.env"
TAILSCALE=0; ENABLE=0; FORCE=0; DRY_RUN=0
TS_IFACE="${TS_IFACE:-tailscale0}"
while (($#)); do
    case "$1" in
        --env) ENV_FILE="${2:?--env needs a file}"; shift 2 ;;
        --tailscale-ssh) TAILSCALE=1; shift ;;
        --enable) ENABLE=1; shift ;;
        --force) FORCE=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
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
valid_cidr() {
    [[ "$1" == */* ]] || return 1
    valid_ipv4 "${1%/*}" || return 1
    [[ "${1#*/}" =~ ^[0-9]{1,2}$ ]] && ((10#${1#*/} <= 32))
}
in_cidr4() {
    local ip="$1" net="${2%/*}" bits="${2#*/}" mask
    mask=$(( bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF ))
    (( ($(ip_to_int "$ip") & mask) == ($(ip_to_int "$net") & mask) ))
}

# --- validate input --------------------------------------------------------------------
[[ -r "${ENV_FILE}" ]] || die "cannot read ${ENV_FILE}"
SUBNET="$(grep -E '^SUBNET=' "${ENV_FILE}" | tail -n1 | cut -d= -f2-)"
[[ -n "${SUBNET}" ]] || die "SUBNET missing in ${ENV_FILE}"
IFS=',' read -r -a NETS <<<"${SUBNET}"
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

# --- SSH safety check, before any change -----------------------------------------------
peer_allowed() {
    local peer="$1" net
    if [[ "$peer" == *:* ]]; then
        peer="${peer,,}"
        [[ "$peer" == "::1" ]] && return 0
        if [[ "$peer" == ::ffff:* ]]; then
            peer_allowed "${peer#::ffff:}"
            return
        fi
        ((TAILSCALE)) && [[ "$peer" == fd7a:115c:a1e0:* ]] && return 0
        return 1
    fi
    valid_ipv4 "$peer" || return 1
    in_cidr4 "$peer" 127.0.0.0/8 && return 0
    for net in "${NETS[@]}"; do in_cidr4 "$peer" "$net" && return 0; done
    ((TAILSCALE)) && in_cidr4 "$peer" 100.64.0.0/10 && return 0
    return 1
}

if ((!FORCE)); then
    command -v ss >/dev/null || die "ss not found; cannot check SSH sessions (use --force to skip)"
    blocked=()
    while read -r peer; do
        [[ -n "$peer" ]] || continue
        peer_allowed "$peer" || blocked+=("$peer")
    done < <(ss -Htn state established '( sport = :22 )' |
             awk '{print $NF}' | sed -E 's/%[^]]*//; s/^\[//; s/\]?:[0-9]+$//' | sort -u)
    if ((${#blocked[@]})); then
        echo "SSH sessions from ${blocked[*]} are not covered by the new rules." >&2
        die "no UFW change made. Reconnect from SUBNET (or Tailscale with --tailscale-ssh), or use --force."
    fi
fi

# --- apply -----------------------------------------------------------------------------
for c in "${CMDS[@]}"; do
    read -r -a args <<<"$c"
    "${args[@]}"
done
if ((ENABLE)); then
    ufw --force enable
fi
ufw status verbose
