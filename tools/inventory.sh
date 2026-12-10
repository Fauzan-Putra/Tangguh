#!/usr/bin/env bash
# Service inventory for Tangguh (F-6.5, AC-6.5.1, WB-B6).
#
# Usage: tools/inventory.sh [--out FILE] [--stdout]
#   Writes evidence/inventory-<YYYYMMDD-HHMMSS>.txt (or --out FILE) and prints the path.
#   --stdout  print the report instead of writing a file
#
# For every Tangguh container: status, image and tag, image digest, restart policy, published
# ports. For native services (nfs-server, docker, ufw, tangguh-docker-user): systemd state and
# package version, plus the listening sockets of the host. Runs without sudo (UFW status and
# the DOCKER-USER rule count are added when `sudo -n` works). Never prints secrets, environment
# variables, or raw `docker inspect` output (BR-9, AC-7.1.2).
set -Eeuo pipefail
umask 077

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT=""
OUT_WAS_SET=0
TO_STDOUT=0
OUT_TEMP=""

die() {
    echo "ERROR: $*" >&2
    exit 2
}

cleanup() {
    if [[ -n "$OUT_TEMP" ]]; then
        rm -f -- "$OUT_TEMP"
    fi
}
trap cleanup EXIT

while (($#)); do
    case "$1" in
        --out)
            ((OUT_WAS_SET == 0)) || die "--out may be specified only once"
            (($# >= 2)) && [[ -n "$2" && "$2" != --* ]] || die "--out needs a non-empty file path"
            OUT="$2"
            OUT_WAS_SET=1
            shift 2
            ;;
        --stdout)
            ((TO_STDOUT == 0)) || die "--stdout may be specified only once"
            TO_STDOUT=1
            shift
            ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

if ((TO_STDOUT && OUT_WAS_SET)); then
    die "--stdout and --out cannot be used together"
fi

if ((!TO_STDOUT)); then
    if ((OUT_WAS_SET == 0)); then
        mkdir -p "${REPO_ROOT}/evidence"
        OUT="${REPO_ROOT}/evidence/inventory-$(date +%Y%m%d-%H%M%S).txt"
    elif [[ ! -d "$(dirname -- "$OUT")" ]]; then
        die "output directory does not exist: $(dirname -- "$OUT")"
    fi
    [[ ! -e "$OUT" && ! -L "$OUT" ]] || die "refusing to overwrite existing output: $OUT"
    OUT_TEMP="$(mktemp "${OUT}.tmp.XXXXXXXX")"
fi

command -v docker >/dev/null 2>&1 || die "docker not found"

CONTAINERS=(dns haproxy backend1 backend2 db)
SERVICES=(docker nfs-server tangguh-docker-user ufw)
PACKAGES=(docker-ce docker-compose-plugin nfs-kernel-server nfs-common ufw)

pkg_version() {
    dpkg-query -W -f='${Version}' "$1" 2>/dev/null || echo "-"
}

service_state() {
    local output=""

    if output="$(systemctl "$1" "$2" 2>/dev/null)"; then
        :
    fi

    printf '%s\n' "${output:-unknown}"
}

report() {
    local c state image digest restart ports s export_found
    echo "# Tangguh service inventory"
    echo "# Generated: $(date -Is)  Host: $(hostname)  Kernel: $(uname -r)"
    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        echo "# OS: $(. /etc/os-release && echo "${PRETTY_NAME}")"
    fi
    echo "# Repo: $(git -C "${REPO_ROOT}" log -1 --format='%h %s' 2>/dev/null || echo '-')"
    echo
    echo "## Containers"
    printf '%-10s %-9s %-40s %-16s %s\n' NAME STATUS IMAGE RESTART PORTS
    for c in "${CONTAINERS[@]}"; do
        if ! docker inspect "$c" >/dev/null 2>&1; then
            printf '%-10s %-9s %-40s %-16s %s\n' "$c" missing - - -
            continue
        fi
        state="$(docker inspect -f '{{.State.Status}}{{if .State.Health}}/{{.State.Health.Status}}{{end}}' "$c")"
        image="$(docker inspect -f '{{.Config.Image}}' "$c")"
        restart="$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "$c")"
        ports="$(docker port "$c" 2>/dev/null | awk '{print $3 "->" $1}' | sort -u | paste -sd, -)"
        printf '%-10s %-9s %-40s %-16s %s\n' "$c" "$state" "$image" "$restart" "${ports:-none}"
    done
    echo
    echo "## Image digests"
    for c in "${CONTAINERS[@]}"; do
        docker inspect "$c" >/dev/null 2>&1 || continue
        image="$(docker inspect -f '{{.Config.Image}}' "$c")"
        digest="$(docker image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$image" 2>/dev/null | grep -m1 '@sha256:' || true)"
        [[ -n "$digest" ]] || digest="local build $(docker image inspect -f '{{.Id}}' "$image" 2>/dev/null | cut -c1-19)"
        printf '%-10s %s\n' "$c" "$digest"
    done
    echo
    echo "## Docker networks and volumes"
    for s in tangguh_front tangguh_data; do
        if docker network inspect "$s" >/dev/null 2>&1; then
            docker network inspect -f '{{.Name}} {{range .IPAM.Config}}{{.Subnet}}{{end}} internal={{.Internal}}' "$s"
        else
            echo "$s missing"
        fi
    done
    for s in pgdata web_content; do
        if docker volume inspect "$s" >/dev/null 2>&1; then
            docker volume inspect -f '{{.Name}} driver={{.Driver}} type={{with .Options}}{{index . "type"}}{{else}}local{{end}}' "$s"
        else
            echo "$s missing"
        fi
    done
    echo
    echo "## Native services"
    printf '%-22s %-10s %s\n' SERVICE ACTIVE ENABLED
    for s in "${SERVICES[@]}"; do
        printf '%-22s %-10s %s\n' "$s" "$(service_state is-active "$s")" "$(service_state is-enabled "$s")"
    done
    echo
    echo "## Packages"
    for s in "${PACKAGES[@]}"; do
        printf '%-22s %s\n' "$s" "$(pkg_version "$s")"
    done
    echo "docker engine          $(docker version -f '{{.Server.Version}}' 2>/dev/null || echo -)"
    echo "docker compose         $(docker compose version --short 2>/dev/null || echo -)"
    echo
    echo "## NFS export"
    export_found=0
    if [[ -r /etc/exports ]]; then
        if grep -vE '^[[:space:]]*(#|$)' /etc/exports; then
            export_found=1
        fi
    fi
    for s in /etc/exports.d/*.exports; do
        [[ -f "$s" ]] || continue
        if grep -vE '^[[:space:]]*(#|$)' "$s"; then
            export_found=1
        fi
    done
    ((export_found)) || echo "(no configured NFS exports found)"
    echo
    echo "## Listening sockets (host)"
    ss -H -tuln 2>/dev/null | awk '{print $1, $5}' | sort -u
    echo
    echo "## Firewall"
    if sudo -n true 2>/dev/null; then
        sudo -n ufw status verbose 2>/dev/null | sed -n '1,30p' || echo "ufw: -"
        echo "DOCKER-USER rules tagged tangguh: $(sudo -n iptables -S DOCKER-USER 2>/dev/null | grep -c tangguh || true)"
    else
        echo "(UFW and DOCKER-USER need sudo: run 'sudo -v' first to include them)"
    fi
}

if ((TO_STDOUT)); then
    report
    exit 0
fi

if ! report >"$OUT_TEMP"; then
    die "could not generate complete inventory"
fi
# Link creation is atomic and fails if another process created OUT in the meantime.
if ! ln -- "$OUT_TEMP" "$OUT"; then
    die "could not publish inventory without overwriting a file: $OUT"
fi
rm -f -- "$OUT_TEMP"
OUT_TEMP=""
echo "Inventory: ${OUT}"
