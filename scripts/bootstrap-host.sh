#!/usr/bin/env bash

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -Eeuo pipefail
  umask 077
fi

SCRIPT_NAME="${0##*/}"
readonly SCRIPT_NAME
readonly FRONT_NETWORK="tangguh_front"
readonly FRONT_SUBNET="172.30.10.0/24"
readonly DATA_NETWORK="tangguh_data"
readonly DATA_SUBNET="172.30.20.0/24"
readonly PGDATA_VOLUME="pgdata"
readonly SECRETS_DIR="/etc/tangguh/secrets"
readonly TLS_DIR="/etc/tangguh/tls"

CURRENT_TEMP_ARCHIVE=""
CURRENT_TEMP_SECRET_FILES=()

SRV_IP="${SRV_IP:-}"
SUBNET="${SUBNET:-}"
GATEWAY="${GATEWAY:-}"
DNS_UPSTREAM="${DNS_UPSTREAM:-}"
NETWORK_INTERFACE="${NETWORK_INTERFACE:-}"
CLIENT_IP="${CLIENT_IP:-}"
ALLOWED_CLIENT_CIDRS=()
TEAM_USERS="${TANGGUH_TEAM_USERS:-}"
VERSIONS_FILE="${TANGGUH_VERSIONS_FILE:-compose/versions.env}"
IMAGE_ARCHIVE="${TANGGUH_IMAGE_ARCHIVE:-/srv/backup/images/tangguh-base-images.tar}"
DOCKER_GPG_FINGERPRINT="${TANGGUH_DOCKER_GPG_FINGERPRINT:-}"

usage() {
  cat <<EOF
Usage: sudo $SCRIPT_NAME [options]

Required options (environment variables are also accepted):
  --srv-ip IP                 Confirmed static address of the server
  --subnet CIDR[,CIDR...]     Confirmed allowed client CIDRs
  --gateway IP                Confirmed default gateway
  --dns-upstream IP           Confirmed upstream DNS resolver
  --interface NAME            Confirmed network interface
  --team-users USER[,USER...] Approved VM users to add to the docker group

Optional inputs:
  --client-ip IP              Confirmed test client address
  --versions-file PATH        Image pin file (default: compose/versions.env)
  --image-archive PATH        Docker image archive (default:
                              /srv/backup/images/tangguh-base-images.tar)
  -h, --help                  Show this help

Environment equivalents:
  SRV_IP, SUBNET, GATEWAY, DNS_UPSTREAM, NETWORK_INTERFACE, CLIENT_IP,
  TANGGUH_TEAM_USERS, TANGGUH_VERSIONS_FILE, TANGGUH_IMAGE_ARCHIVE,
  TANGGUH_DOCKER_GPG_FINGERPRINT

Static IP configuration is never changed by this script.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

warn() {
  printf 'WARNING: %s\n' "$*" >&2
}

on_error() {
  local exit_code=$?
  local line_number="${1:-unknown}"
  if [[ -n "$CURRENT_TEMP_ARCHIVE" ]]; then
    rm -f -- "$CURRENT_TEMP_ARCHIVE"
    CURRENT_TEMP_ARCHIVE=""
  fi
  cleanup_temp_secret_files
  printf 'ERROR: %s failed at line %s (exit %s)\n' "$SCRIPT_NAME" "$line_number" "$exit_code" >&2
  exit "$exit_code"
}

on_exit() {
  if [[ -n "$CURRENT_TEMP_ARCHIVE" ]]; then
    rm -f -- "$CURRENT_TEMP_ARCHIVE"
  fi
  cleanup_temp_secret_files
}

untrack_temp_secret_file() {
  local target="$1"
  local path
  local -a remaining=()

  for path in "${CURRENT_TEMP_SECRET_FILES[@]:-}"; do
    if [[ -n "$path" && "$path" != "$target" ]]; then
      remaining+=("$path")
    fi
  done
  CURRENT_TEMP_SECRET_FILES=("${remaining[@]:-}")
  return 0
}

cleanup_temp_secret_files() {
  local path

  for path in "${CURRENT_TEMP_SECRET_FILES[@]:-}"; do
    [[ -n "$path" ]] || continue
    if rm -f -- "$path"; then
      untrack_temp_secret_file "$path"
    else
      warn "Could not remove temporary secret file: $path"
    fi
  done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
trap 'on_error "$LINENO"' ERR
trap on_exit EXIT

while (($#)); do
  case "$1" in
    --srv-ip)
      [[ $# -ge 2 ]] || die "Missing value for --srv-ip"
      SRV_IP="$2"
      shift 2
      ;;
    --subnet)
      [[ $# -ge 2 ]] || die "Missing value for --subnet"
      SUBNET="$2"
      shift 2
      ;;
    --gateway)
      [[ $# -ge 2 ]] || die "Missing value for --gateway"
      GATEWAY="$2"
      shift 2
      ;;
    --dns-upstream)
      [[ $# -ge 2 ]] || die "Missing value for --dns-upstream"
      DNS_UPSTREAM="$2"
      shift 2
      ;;
    --interface)
      [[ $# -ge 2 ]] || die "Missing value for --interface"
      NETWORK_INTERFACE="$2"
      shift 2
      ;;
    --team-users)
      [[ $# -ge 2 ]] || die "Missing value for --team-users"
      TEAM_USERS="$2"
      shift 2
      ;;
    --client-ip)
      [[ $# -ge 2 ]] || die "Missing value for --client-ip"
      CLIENT_IP="$2"
      shift 2
      ;;
    --versions-file)
      [[ $# -ge 2 ]] || die "Missing value for --versions-file"
      VERSIONS_FILE="$2"
      shift 2
      ;;
    --image-archive)
      [[ $# -ge 2 ]] || die "Missing value for --image-archive"
      IMAGE_ARCHIVE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1"
      ;;
  esac
done
fi
require_root() {
  [[ $EUID -eq 0 ]] || die "Run as root or with sudo."
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command is missing: $1"
}

valid_ipv4() {
  local ip="$1"
  local octet
  local -a octets

  [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  IFS=. read -r -a octets <<<"$ip"
  ((${#octets[@]} == 4)) || return 1
  for octet in "${octets[@]}"; do
    [[ "$octet" =~ ^[0-9]{1,3}$ ]] || return 1
    ((10#$octet <= 255)) || return 1
  done
  return 0
}

ip_to_int() {
  local ip="$1"
  local a b c d
  IFS=. read -r a b c d <<<"$ip"
  printf '%d\n' "$(( (10#$a << 24) + (10#$b << 16) + (10#$c << 8) + 10#$d ))"
}

validate_cidr() {
  local cidr="$1"
  local ip="${cidr%/*}"
  local prefix="${cidr#*/}"

  [[ "$cidr" == */* ]] || return 1
  valid_ipv4 "$ip" || return 1
  [[ "$prefix" =~ ^[0-9]+$ ]] || return 1
  ((10#$prefix >= 0 && 10#$prefix <= 32)) || return 1
  return 0
}

canonical_cidr_key() {
  local cidr="$1"
  local ip="${cidr%/*}"
  local prefix="${cidr#*/}"
  local ip_int mask network_int

  validate_cidr "$cidr" || return 1
  ip_int="$(ip_to_int "$ip")"
  if ((10#$prefix == 0)); then
    mask=0
  else
    mask=$(( (0xffffffff << (32 - 10#$prefix)) & 0xffffffff ))
  fi
  network_int=$((ip_int & mask))
  printf '%d.%d.%d.%d/%d\n' \
    "$(( (network_int >> 24) & 255 ))" \
    "$(( (network_int >> 16) & 255 ))" \
    "$(( (network_int >> 8) & 255 ))" \
    "$(( network_int & 255 ))" \
    "$((10#$prefix))"
}

ip_in_cidr() {
  local ip="$1"
  local cidr="$2"
  local subnet_ip="${cidr%/*}"
  local prefix="${cidr#*/}"
  local ip_int subnet_int mask

  ip_int="$(ip_to_int "$ip")"
  subnet_int="$(ip_to_int "$subnet_ip")"
  if ((10#$prefix == 0)); then
    mask=0
  else
    mask=$(( (0xffffffff << (32 - 10#$prefix)) & 0xffffffff ))
  fi
  (( (ip_int & mask) == (subnet_int & mask) ))
}

cidrs_overlap() {
  local cidr_a="$1"
  local cidr_b="$2"
  local ip_a="${cidr_a%/*}"
  local ip_b="${cidr_b%/*}"
  local prefix_a="${cidr_a#*/}"
  local prefix_b="${cidr_b#*/}"
  local smaller_prefix mask ip_a_int ip_b_int

  [[ "$cidr_a" == */* && "$cidr_b" == */* ]] || return 1
  if ((10#$prefix_a <= 10#$prefix_b)); then
    smaller_prefix=$((10#$prefix_a))
  else
    smaller_prefix=$((10#$prefix_b))
  fi
  if ((smaller_prefix == 0)); then
    mask=0
  else
    mask=$(( (0xffffffff << (32 - smaller_prefix)) & 0xffffffff ))
  fi
  ip_a_int="$(ip_to_int "$ip_a")"
  ip_b_int="$(ip_to_int "$ip_b")"
  (( (ip_a_int & mask) == (ip_b_int & mask) ))
}

parse_allowed_client_cidrs() {
  local cidr
  local canonical_key
  local -a cidrs
  local -A seen_cidr_strings=() seen_networks=()

  [[ "$SUBNET" != ,* && "$SUBNET" != *, && "$SUBNET" != *,,* ]] ||
    die "SUBNET contains an empty CIDR entry."

  IFS=',' read -r -a cidrs <<<"$SUBNET"
  ((${#cidrs[@]} > 0)) || die "SUBNET must contain at least one IPv4 CIDR."

  ALLOWED_CLIENT_CIDRS=()
  for cidr in "${cidrs[@]}"; do
    [[ -n "$cidr" ]] || die "SUBNET contains an empty CIDR entry."
    validate_cidr "$cidr" ||
      die "SUBNET contains an invalid IPv4 CIDR: $cidr"
    if [[ -n "${seen_cidr_strings[$cidr]+x}" ]]; then
      die "Duplicate SUBNET CIDR '$cidr'; it was already provided as '${seen_cidr_strings[$cidr]}'."
    fi
    canonical_key="$(canonical_cidr_key "$cidr")" ||
      die "Could not calculate canonical network key for SUBNET CIDR: $cidr"
    if [[ -n "${seen_networks[$canonical_key]+x}" ]]; then
      die "Duplicate SUBNET network: CIDR '$cidr' represents the same network as '${seen_networks[$canonical_key]}'."
    fi
    seen_cidr_strings["$cidr"]="$cidr"
    seen_networks["$canonical_key"]="$cidr"
    ALLOWED_CLIENT_CIDRS+=("$cidr")
  done
}

preflight_required_inputs() {
  [[ -n "$SRV_IP" ]] || die "SRV_IP is required; confirm it in M0 before bootstrapping."
  [[ -n "$SUBNET" ]] || die "SUBNET is required; confirm it in M0 before bootstrapping."
  [[ -n "$GATEWAY" ]] || die "GATEWAY is required; static network details are not confirmed."
  [[ -n "$DNS_UPSTREAM" ]] || die "DNS_UPSTREAM is required; confirm the upstream resolver."
  [[ -n "$NETWORK_INTERFACE" ]] || die "NETWORK_INTERFACE is required; the interface is not confirmed."
  [[ -n "$TEAM_USERS" ]] || die "TANGGUH_TEAM_USERS is required; approved team users are not confirmed."

  valid_ipv4 "$SRV_IP" || die "SRV_IP is not a valid IPv4 address: $SRV_IP"
  valid_ipv4 "$GATEWAY" || die "GATEWAY is not a valid IPv4 address: $GATEWAY"
  valid_ipv4 "$DNS_UPSTREAM" || die "DNS_UPSTREAM is not a valid IPv4 address: $DNS_UPSTREAM"

  parse_allowed_client_cidrs

  if [[ -n "$CLIENT_IP" ]]; then
    valid_ipv4 "$CLIENT_IP" || die "CLIENT_IP is not a valid IPv4 address."
    local cidr
    local client_in_allowlist=false
    for cidr in "${ALLOWED_CLIENT_CIDRS[@]}"; do
      if ip_in_cidr "$CLIENT_IP" "$cidr"; then
        client_in_allowlist=true
        break
      fi
    done
    [[ "$client_in_allowlist" == "true" ]] ||
      die "CLIENT_IP is outside all confirmed SUBNET CIDRs: $SUBNET"
  fi

  require_command ip
  ip link show dev "$NETWORK_INTERFACE" >/dev/null 2>&1 ||
    die "Network interface does not exist: $NETWORK_INTERFACE"
  ip -o -4 addr show dev "$NETWORK_INTERFACE" |
    awk -v expected_ip="$SRV_IP" '
      $3 == "inet" {
        split($4, address, "/")
        if (address[1] == expected_ip) {
          found = 1
        }
      }
      END { exit found ? 0 : 1 }
    ' ||
    die "SRV_IP $SRV_IP is not assigned to $NETWORK_INTERFACE. Static IP configuration is a separately controlled operation."
  ip -4 route show default |
    awk -v expected_gateway="$GATEWAY" -v expected_interface="$NETWORK_INTERFACE" '
      $1 == "default" {
        gateway_match = 0
        interface_match = 0
        for (i = 1; i < NF; i++) {
          if ($i == "via" && $(i + 1) == expected_gateway) {
            gateway_match = 1
          }
          if ($i == "dev" && $(i + 1) == expected_interface) {
            interface_match = 1
          }
        }
        if (gateway_match && interface_match) {
          found = 1
        }
      }
      END { exit found ? 0 : 1 }
    ' ||
    die "Confirmed gateway $GATEWAY is not present in routes for $NETWORK_INTERFACE."
}

preflight_os() {
  [[ -r /etc/os-release ]] || die "Cannot identify the host operating system."
  # shellcheck disable=SC1091
  . /etc/os-release
  [[ "${ID:-}" == "ubuntu" ]] || die "This bootstrap script requires Ubuntu Server; detected ID=${ID:-unknown}."
  [[ "${VERSION_ID:-}" =~ ^(20|22|24|26)\. ]] ||
    warn "Ubuntu version $VERSION_ID is not an explicitly checked LTS line; continuing only with apt-compatible packages."
}

preflight_tools() {
  for command_name in apt-get apt-cache ip dpkg dpkg-query systemctl getent install mktemp mv rm grep tr tar; do
    require_command "$command_name"
  done
}

preflight_archive_target() {
  [[ -n "$IMAGE_ARCHIVE" ]] ||
    die "Image archive target path is empty."
  [[ "$IMAGE_ARCHIVE" == /* ]] ||
    die "Image archive target must be an absolute path: $IMAGE_ARCHIVE"
  if [[ -e "$IMAGE_ARCHIVE" || -L "$IMAGE_ARCHIVE" ]]; then
    warn "Existing image archive is preserved; contents cannot be verified against compose/versions.env: $IMAGE_ARCHIVE"
  fi

  local archive_dir
  archive_dir="$(dirname "$IMAGE_ARCHIVE")"
  if [[ -e "$archive_dir" && ! -d "$archive_dir" ]]; then
    die "Image archive parent path is not a directory: $archive_dir"
  fi
}

require_docker_packages() {
  local package
  local -a packages=(ca-certificates curl gnupg lsb-release openssl)

  for package in "${packages[@]}"; do
    docker_package_is_installed "$package" ||
      die "Required Docker APT prerequisite package is missing: $package"
  done

  for command_name in curl gpg lsb_release openssl; do
    require_command "$command_name"
  done
}

install_docker_prerequisites() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get install -y ca-certificates curl gnupg lsb-release openssl
  require_docker_packages
}

reject_docker_apt_source_symlinks() {
  local source_file

  for source_file in \
    /etc/apt/sources.list.d/docker.list \
    /etc/apt/sources.list.d/docker.sources; do
    [[ ! -L "$source_file" ]] ||
      die "Docker APT repository path must not be a symbolic link: $source_file"
  done
}

validate_team_users() {
  local raw="${TEAM_USERS//,/ }"
  local user
  local -a users

  read -r -a users <<<"$raw"
  ((${#users[@]} > 0)) || die "Approved team user list is empty."
  for user in "${users[@]}"; do
    [[ "$user" =~ ^[a-z_][a-z0-9_-]*[$]?$ ]] || die "Invalid approved team username: $user"
    [[ "$user" != "root" ]] || die "The root account must not be added to the docker group."
    getent passwd "$user" >/dev/null 2>&1 || die "Approved team user does not exist: $user"
  done
}

validate_docker_apt_repository() {
  local codename="$1"
  local architecture="$2"
  local keyring="/etc/apt/keyrings/docker.gpg"
  local -a repository_files
  local fingerprint_output primary_fingerprint primary_count

  reject_docker_apt_source_symlinks
  repository_files=()
  [[ ! -e /etc/apt/sources.list.d/docker.sources ]] ||
    repository_files+=("/etc/apt/sources.list.d/docker.sources")
  [[ ! -e /etc/apt/sources.list.d/docker.list ]] ||
    repository_files+=("/etc/apt/sources.list.d/docker.list")

  ((${#repository_files[@]} > 0)) ||
    return 1
  (( ${#repository_files[@]} == 1 )) ||
    die "Conflicting Docker APT repository files exist; inspect /etc/apt/sources.list.d/ manually."

  local repository_file="${repository_files[0]}"
  [[ ! -L "$repository_file" ]] ||
    die "Docker APT repository file must not be a symbolic link: $repository_file"
  [[ -f "$repository_file" ]] ||
    die "Docker APT repository file is not a regular file: $repository_file"
  if [[ "$repository_file" == */docker.sources ]]; then
    local types_value uris_value suites_value components_value architectures_value signed_by_value
    local unexpected_field duplicate_field
    unexpected_field="$(awk '
      /^[[:space:]]*#/ || /^[[:space:]]*$/{next}
      /^[^:]+:/{
        key=$1
        sub(/:$/, "", key)
        key=tolower(key)
        if (key!="types" && key!="uris" && key!="suites" &&
            key!="components" && key!="architectures" && key!="signed-by") {
          print key
          exit
        }
        next
      }
      {print "malformed"; exit}
    ' "$repository_file")"
    [[ -z "$unexpected_field" ]] ||
      die "Existing Docker APT .sources entry contains an unexpected or malformed field."
    duplicate_field="$(awk -F: '
      /^[[:space:]]*#/ || /^[[:space:]]*$/{next}
      {
        key=tolower($1)
        count[key]++
        if (count[key]>1) {print key; exit}
      }
    ' "$repository_file")"
    [[ -z "$duplicate_field" ]] ||
      die "Existing Docker APT .sources entry contains duplicate fields."
    types_value="$(awk -F: 'tolower($1)=="types"{sub(/^[^:]*:[[:space:]]*/, ""); print}' "$repository_file")"
    uris_value="$(awk -F: 'tolower($1)=="uris"{sub(/^[^:]*:[[:space:]]*/, ""); print}' "$repository_file")"
    suites_value="$(awk -F: 'tolower($1)=="suites"{sub(/^[^:]*:[[:space:]]*/, ""); print}' "$repository_file")"
    components_value="$(awk -F: 'tolower($1)=="components"{sub(/^[^:]*:[[:space:]]*/, ""); print}' "$repository_file")"
    architectures_value="$(awk -F: 'tolower($1)=="architectures"{sub(/^[^:]*:[[:space:]]*/, ""); print}' "$repository_file")"
    signed_by_value="$(awk -F: 'tolower($1)=="signed-by"{sub(/^[^:]*:[[:space:]]*/, ""); print}' "$repository_file")"

    [[ "$types_value" == "deb" ]] ||
      die "Existing Docker APT .sources entry is missing Types: deb or is malformed."
    [[ "$uris_value" == "https://download.docker.com/linux/ubuntu" ]] ||
      die "Existing Docker APT .sources URI conflicts with the official Ubuntu Docker repository."
    [[ "$suites_value" == "$codename" ]] ||
      die "Existing Docker APT .sources suite conflicts with Ubuntu codename $codename."
    [[ "$components_value" == "stable" ]] ||
      die "Existing Docker APT .sources components must be exactly stable."
    [[ "$architectures_value" == "$architecture" ]] ||
      die "Existing Docker APT .sources architecture conflicts with $architecture."
    case "$signed_by_value" in
      /etc/apt/keyrings/docker.gpg|/etc/apt/keyrings/docker.asc)
        keyring="$signed_by_value"
        ;;
      *)
        die "Existing Docker APT .sources Signed-By must point to a supported Docker keyring."
        ;;
    esac
  else
    local source_line_count source_line
    source_line_count=0
    source_line=""
    while IFS= read -r source_line || [[ -n "$source_line" ]]; do
      source_line="${source_line#"${source_line%%[![:space:]]*}"}"
      source_line="${source_line%"${source_line##*[![:space:]]}"}"
      [[ -z "$source_line" || "$source_line" == "#"* ]] && continue
      source_line_count=$((source_line_count + 1))
      case "$source_line" in
        "deb [arch=$architecture signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $codename stable")
          keyring="/etc/apt/keyrings/docker.gpg"
          ;;
        "deb [arch=$architecture signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $codename stable")
          keyring="/etc/apt/keyrings/docker.asc"
          ;;
        *)
          die "Malformed legacy Docker APT source or conflicting repository/keyring option."
          ;;
      esac
    done <"$repository_file"
    [[ "$source_line_count" -eq 1 ]] ||
      die "Docker APT .list must contain exactly one active Docker repository entry."
  fi

  [[ -e "$keyring" ]] ||
    die "Docker APT repository keyring is missing: $keyring"

  [[ ! -L "$keyring" ]] ||
    die "Docker APT repository keyring must not be a symbolic link: $keyring"
  [[ -f "$keyring" ]] ||
    die "Docker APT repository keyring is not a regular file: $keyring"
  [[ -s "$keyring" ]] ||
    die "Docker APT repository keyring is empty: $keyring"
  [[ "$DOCKER_GPG_FINGERPRINT" =~ ^[0-9A-Fa-f]{40}$|^[0-9A-Fa-f]{64}$ ]] ||
    die "Unresolved requirement: set TANGGUH_DOCKER_GPG_FINGERPRINT to the official Docker APT signing fingerprint obtained from Docker's official documentation or a verifiable source."

  local gnupg_home
  gnupg_home="$(mktemp -d)" ||
    die "Could not create temporary GnuPG home."
  if ! fingerprint_output="$(gpg --homedir "$gnupg_home" --batch --no-options --with-colons --import-options show-only --import "$keyring" 2>/dev/null)"; then
    rm -rf -- "$gnupg_home"
    die "Docker APT repository keyring cannot be parsed as an OpenPGP keyring."
  fi
  rm -rf -- "$gnupg_home"
  primary_count="$(awk -F: '$1=="pub"{count++} END{print count+0}' <<<"$fingerprint_output")"
  [[ "$primary_count" == "1" ]] ||
    die "Docker APT repository keyring must contain exactly one primary public key."
  primary_fingerprint="$(awk -F: '
    $1=="pub"{primary=1; next}
    $1=="sub"{primary=0}
    primary && $1=="fpr"{print toupper($10); exit}
  ' <<<"$fingerprint_output")"
  [[ "$primary_fingerprint" =~ ^[0-9A-F]{40}$|^[0-9A-F]{64}$ ]] ||
    die "Docker APT repository keyring primary fingerprint could not be verified."
  if [[ "$primary_fingerprint" != "${DOCKER_GPG_FINGERPRINT^^}" ]]; then
    die "Docker APT repository primary fingerprint does not match TANGGUH_DOCKER_GPG_FINGERPRINT."
  fi
  return 0
}

validate_docker_keyring() {
  local keyring="${1:-/etc/apt/keyrings/docker.gpg}"
  local fingerprint_output primary_fingerprint primary_count

  [[ -e "$keyring" ]] || return 1
  [[ ! -L "$keyring" ]] ||
    die "Existing Docker APT keyring must not be a symbolic link: $keyring"
  [[ -f "$keyring" ]] || die "Existing Docker APT keyring is not a regular file: $keyring"
  [[ -s "$keyring" ]] || die "Existing Docker APT keyring is empty: $keyring"
  [[ "$DOCKER_GPG_FINGERPRINT" =~ ^[0-9A-Fa-f]{40}$|^[0-9A-Fa-f]{64}$ ]] ||
    die "Unresolved requirement: set TANGGUH_DOCKER_GPG_FINGERPRINT to the official Docker APT signing fingerprint obtained from Docker's official documentation or a verifiable source."

  local gnupg_home
  gnupg_home="$(mktemp -d)" ||
    die "Could not create temporary GnuPG home."
  if ! fingerprint_output="$(gpg --homedir "$gnupg_home" --batch --no-options --with-colons --import-options show-only --import "$keyring" 2>/dev/null)"; then
    rm -rf -- "$gnupg_home"
    die "Existing Docker APT keyring cannot be parsed as an OpenPGP keyring."
  fi
  rm -rf -- "$gnupg_home"
  primary_count="$(awk -F: '$1=="pub"{count++} END{print count+0}' <<<"$fingerprint_output")"
  [[ "$primary_count" == "1" ]] ||
    die "Existing Docker APT keyring must contain exactly one primary public key."
  primary_fingerprint="$(awk -F: '
    $1=="pub"{primary=1; next}
    $1=="sub"{primary=0}
    primary && $1=="fpr"{print toupper($10); exit}
  ' <<<"$fingerprint_output")"
  [[ "$primary_fingerprint" =~ ^[0-9A-F]{40}$|^[0-9A-F]{64}$ ]] ||
    die "Existing Docker APT keyring primary fingerprint could not be verified."
  [[ "$primary_fingerprint" == "${DOCKER_GPG_FINGERPRINT^^}" ]] ||
    die "Existing Docker APT keyring fingerprint does not match TANGGUH_DOCKER_GPG_FINGERPRINT."
  return 0
}

docker_package_is_installed() {
  local package="$1"
  dpkg-query -W -f='${Status}' "$package" 2>/dev/null |
    grep -Fxq 'install ok installed'
}

docker_package_installation_state() {
  local package installed_count=0
  local -a packages=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)

  dpkg-query -W -f='${Status}' dpkg 2>/dev/null |
    grep -Fxq 'install ok installed' ||
    die "Cannot verify the installed package database."

  for package in "${packages[@]}"; do
    if docker_package_is_installed "$package"; then
      installed_count=$((installed_count + 1))
    fi
  done

  if ((installed_count == 0)); then
    printf 'fresh\n'
  elif ((installed_count == ${#packages[@]})); then
    printf 'complete\n'
  else
    printf 'partial\n'
  fi
}

docker_runtime_is_present() {
  if command -v docker >/dev/null 2>&1; then
    return 0
  fi
  if systemctl cat docker.service >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

docker_package_exact_version_available_from_official_repository() {
  local package="$1"
  local codename="$2"
  local installed_version policy_output

  docker_package_is_installed "$package" ||
    die "Required Docker package is not installed: $package"
  installed_version="$(dpkg-query -W -f='${Version}' "$package")"
  policy_output="$(apt-cache policy "$package" 2>/dev/null)" ||
    die "Cannot determine official repository availability for Docker package: $package"

  awk -v installed="$installed_version" -v codename="$codename" '
    {
      line=$0
      if (line ~ /^[[:space:]]+\*\*\*[[:space:]]+/) {
        sub(/^[[:space:]]+\*\*\*[[:space:]]+/, "", line)
        split(line, fields, /[[:space:]]+/)
        stanza=fields[1]
        matched=(stanza == installed)
        next
      }

      sub(/^[[:space:]]+/, "", line)
      field_count=split(line, fields, /[[:space:]]+/)
      if (field_count >= 2 &&
          fields[field_count] ~ /^[0-9]+$/ &&
          fields[1] != "Installed:" &&
          fields[1] != "Candidate:" &&
          fields[1] != "Version") {
        stanza=fields[1]
        matched=(stanza == installed)
        next
      }

      if (matched &&
          index($0, "https://download.docker.com/linux/ubuntu") &&
          index($0, codename "/stable")) {
        official_candidate=1
      }
    }
    END { exit official_candidate ? 0 : 1 }
  ' <<<"$policy_output" ||
    die "Exact installed version $installed_version of Docker package $package is not available from the validated official Docker Ubuntu stable repository for $codename."
}

reject_incompatible_docker_packages() {
  local package

  for package in docker.io podman-docker; do
    if docker_package_is_installed "$package"; then
      die "Incompatible Docker package is installed: $package. Remove or replace it with the official Docker packages and retry."
    fi
  done
}

verify_docker_package_repository_availability() {
  local package
  local codename="$1"
  local -a packages=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)

  reject_incompatible_docker_packages

  for package in "${packages[@]}"; do
    docker_package_exact_version_available_from_official_repository "$package" "$codename"
  done
}

install_docker() {
  export DEBIAN_FRONTEND=noninteractive

  [[ "$DOCKER_GPG_FINGERPRINT" =~ ^[0-9A-Fa-f]{40}$|^[0-9A-Fa-f]{64}$ ]] ||
    die "Unresolved requirement: set TANGGUH_DOCKER_GPG_FINGERPRINT to the official Docker APT signing fingerprint obtained from Docker's official documentation or a verifiable source."

  reject_docker_apt_source_symlinks
  reject_incompatible_docker_packages
  local initial_package_state package_state
  initial_package_state="$(docker_package_installation_state)"
  package_state="$initial_package_state"
  case "$package_state" in
    partial)
      die "A partial official Docker package installation was found; refusing to install or upgrade Docker packages."
      ;;
    fresh)
      if docker_runtime_is_present; then
        die "A Docker command or service already exists without the complete official package set; refusing to replace an unverified installation."
      fi
      install_docker_prerequisites
      ;;
    complete)
      require_docker_packages
      ;;
    *)
      die "Could not determine Docker package installation state."
      ;;
  esac

  reject_incompatible_docker_packages
  local codename architecture keyring repo_list
  local -a repository_files
  codename="$(lsb_release -cs)"
  architecture="$(dpkg --print-architecture)"
  keyring="/etc/apt/keyrings/docker.gpg"
  repo_list="/etc/apt/sources.list.d/docker.sources"

  repository_files=()
  [[ ! -e /etc/apt/sources.list.d/docker.sources ]] ||
    repository_files+=("/etc/apt/sources.list.d/docker.sources")
  [[ ! -e /etc/apt/sources.list.d/docker.list ]] ||
    repository_files+=("/etc/apt/sources.list.d/docker.list")

  if ((${#repository_files[@]} > 0)); then
    if [[ -e /etc/apt/sources.list.d/docker.sources &&
          -e /etc/apt/sources.list.d/docker.list ]]; then
      die "Conflicting Docker APT repository files exist; existing configuration was preserved."
    fi
    validate_docker_apt_repository "$codename" "$architecture"
  else
    if [[ ! -e "$keyring" && ! -L "$keyring" ]] &&
       [[ -e /etc/apt/keyrings/docker.asc || -L /etc/apt/keyrings/docker.asc ]]; then
      keyring="/etc/apt/keyrings/docker.asc"
    fi

    if [[ -e "$keyring" || -L "$keyring" ]]; then
      validate_docker_keyring "$keyring"
    else
      install -d -m 0755 /etc/apt/keyrings
      local key_tmp
      key_tmp="$(mktemp)"
      if ! curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "$key_tmp"; then
        rm -f -- "$key_tmp"
        die "Could not download the Docker APT signing key."
      fi
      if ! gpg --batch --dearmor --output "$keyring" "$key_tmp"; then
        rm -f -- "$key_tmp"
        rm -f -- "$keyring"
        die "Could not create the Docker APT keyring."
      fi
      rm -f -- "$key_tmp"
      chmod 0644 "$keyring"
      validate_docker_keyring
    fi

    reject_docker_apt_source_symlinks
    [[ ! -e /etc/apt/sources.list.d/docker.sources &&
       ! -e /etc/apt/sources.list.d/docker.list ]] ||
      die "Docker APT repository configuration appeared during setup; existing configuration was preserved."
    cat >"$repo_list" <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $codename
Components: stable
Architectures: $architecture
Signed-By: $keyring
EOF
    chmod 0644 "$repo_list"
    validate_docker_apt_repository "$codename" "$architecture"
  fi

  apt-get update

  package_state="$(docker_package_installation_state)"
  if [[ "$initial_package_state" == "complete" &&
        "$package_state" != "complete" ]]; then
    die "Docker package state changed after a complete installation was detected; refusing package installation."
  fi
  case "$package_state" in
    fresh)
      if docker_runtime_is_present; then
        die "A Docker command or service appeared during setup; refusing to replace an unverified installation."
      fi
      apt-get install -y docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin
      ;;
    complete) ;;
    partial)
      die "A partial official Docker package installation was found; refusing to install or upgrade Docker packages."
      ;;
    *)
      die "Could not determine Docker package installation state."
      ;;
  esac

  verify_docker_package_repository_availability "$codename"
  systemctl enable --now docker
  docker version >/dev/null
  docker compose version >/dev/null
}

install_nfs_packages() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get install -y nfs-kernel-server nfs-common
  systemctl enable --now nfs-kernel-server
}

add_team_users_to_docker() {
  local raw="${TEAM_USERS//,/ }"
  local user
  local -a users

  read -r -a users <<<"$raw"
  for user in "${users[@]}"; do
    id -nG "$user" | tr ' ' '\n' | grep -Fxq docker ||
      usermod -aG docker "$user"
  done
}

prepare_secret_directories() {
  local directory

  for directory in /etc/tangguh "$SECRETS_DIR" "$TLS_DIR"; do
    [[ ! -L "$directory" ]] ||
      die "Tangguh data directory must not be a symbolic link: $directory"
    if [[ -e "$directory" ]]; then
      [[ -d "$directory" ]] ||
        die "Tangguh data directory path is not a directory: $directory"
    fi
  done

  install -d -m 0750 -o root -g docker /etc/tangguh
  install -d -m 0750 -o root -g docker "$SECRETS_DIR"
  install -d -m 0750 -o root -g docker "$TLS_DIR"

  for directory in /etc/tangguh "$SECRETS_DIR" "$TLS_DIR"; do
    [[ ! -L "$directory" && -d "$directory" ]] ||
      die "Tangguh data directory is not a real directory: $directory"
  done

  chown root:docker /etc/tangguh "$SECRETS_DIR" "$TLS_DIR"
  chmod 0750 /etc/tangguh "$SECRETS_DIR" "$TLS_DIR"
}

validate_secret_destination() {
  local destination="$1"

  [[ ! -L "$destination" ]] ||
    die "Secret destination must not be a symbolic link: $destination"
  if [[ -e "$destination" ]]; then
    [[ -f "$destination" ]] ||
      die "Secret destination is not a regular file: $destination"
  fi
}

install_secret_temp_if_missing() {
  local temporary="$1"
  local destination="$2"

  validate_secret_destination "$destination"
  if [[ -e "$destination" ]]; then
    rm -f -- "$temporary"
    untrack_temp_secret_file "$temporary"
    return 0
  fi

  if ! mv -nT "$temporary" "$destination"; then
    rm -f -- "$temporary"
    untrack_temp_secret_file "$temporary"
    die "Could not safely install secret file: $destination"
  fi
  if [[ -e "$temporary" || -L "$temporary" ]]; then
    rm -f -- "$temporary"
  fi
  validate_secret_destination "$destination"
  [[ -e "$destination" ]] ||
    die "Secret destination was not created: $destination"
  untrack_temp_secret_file "$temporary"
}

generate_secret_if_missing() {
  local name="$1"
  local mode="$2"
  local owner="$3"
  local destination="$SECRETS_DIR/$name"

  validate_secret_destination "$destination"
  [[ -e "$destination" ]] && return 0

  local temporary
  temporary="$(mktemp "$SECRETS_DIR/.${name}.tmp.XXXXXX")"
  CURRENT_TEMP_SECRET_FILES+=("$temporary")
  openssl rand -base64 "$4" >"$temporary"
  chown "$owner" "$temporary"
  chmod "$mode" "$temporary"
  install_secret_temp_if_missing "$temporary" "$destination"
}

set_secret_file_permissions() {
  local destination="$1"
  local owner="$2"
  local mode="$3"

  validate_secret_destination "$destination"
  if [[ -e "$destination" ]]; then
    chown "$owner" "$destination"
    validate_secret_destination "$destination"
    chmod "$mode" "$destination"
  fi
}

prepare_secret_files() {
  local stats_env="$SECRETS_DIR/stats.env"
  local stats_password="$SECRETS_DIR/stats_password"
  local secret_name

  for secret_name in db_password db_admin_password stats_password stats.env; do
    validate_secret_destination "$SECRETS_DIR/$secret_name"
  done

  generate_secret_if_missing db_password 0444 root:docker 24
  generate_secret_if_missing db_admin_password 0400 root:root 24

  if [[ -e "$stats_env" && ! -e "$stats_password" ]]; then
    die "Inconsistent secrets: $stats_env exists but $stats_password is missing; existing files are preserved."
  fi

  if [[ -e "$stats_password" && -e "$stats_env" ]]; then
    local existing_env_line existing_hash salt computed_hash
    validate_secret_destination "$stats_env"
    validate_secret_destination "$stats_password"
    existing_env_line="$(cat "$stats_env")"
    if [[ "$existing_env_line" =~ ^STATS_PASSWORD_HASH=\'([^\']+)\'$ ]]; then
      existing_hash="${BASH_REMATCH[1]}"
    else
      die "Existing $stats_env has an invalid format; existing secret files are preserved."
    fi
    if [[ "$existing_hash" =~ ^\$6\$([^$]+)\$[./0-9A-Za-z]+$ ]]; then
      salt="${BASH_REMATCH[1]}"
    else
      die "Existing $stats_env contains an unsupported or malformed password hash; existing files are preserved."
    fi
    validate_secret_destination "$stats_password"
    computed_hash="$(openssl passwd -6 -salt "$salt" -stdin <"$stats_password")"
    [[ "$computed_hash" == "$existing_hash" ]] ||
      die "Inconsistent secrets: $stats_env does not match $stats_password; existing files are preserved."
  elif [[ -e "$stats_password" && ! -e "$stats_env" ]]; then
    local temporary hash_file hash
    validate_secret_destination "$stats_password"
    temporary="$(mktemp "$SECRETS_DIR/.stats.env.tmp.XXXXXX")"
    CURRENT_TEMP_SECRET_FILES+=("$temporary")
    hash_file="$(mktemp)"
    CURRENT_TEMP_SECRET_FILES+=("$hash_file")
    openssl passwd -6 -stdin <"$stats_password" >"$hash_file"
    hash="$(cat "$hash_file")"
    rm -f -- "$hash_file"
    untrack_temp_secret_file "$hash_file"
    printf "STATS_PASSWORD_HASH='%s'\n" "$hash" >"$temporary"
    chown root:docker "$temporary"
    chmod 0640 "$temporary"
    install_secret_temp_if_missing "$temporary" "$stats_env"
  elif [[ ! -e "$stats_password" && ! -e "$stats_env" ]]; then
    generate_secret_if_missing stats_password 0640 root:docker 18
    local temporary hash_file hash
    validate_secret_destination "$stats_password"
    temporary="$(mktemp "$SECRETS_DIR/.stats.env.tmp.XXXXXX")"
    CURRENT_TEMP_SECRET_FILES+=("$temporary")
    hash_file="$(mktemp)"
    CURRENT_TEMP_SECRET_FILES+=("$hash_file")
    openssl passwd -6 -stdin <"$stats_password" >"$hash_file"
    hash="$(cat "$hash_file")"
    rm -f -- "$hash_file"
    untrack_temp_secret_file "$hash_file"
    printf "STATS_PASSWORD_HASH='%s'\n" "$hash" >"$temporary"
    chown root:docker "$temporary"
    chmod 0640 "$temporary"
    install_secret_temp_if_missing "$temporary" "$stats_env"
  fi

  set_secret_file_permissions "$SECRETS_DIR/db_password" root:docker 0444
  set_secret_file_permissions "$SECRETS_DIR/db_admin_password" root:root 0400
  set_secret_file_permissions "$stats_password" root:docker 0640
  set_secret_file_permissions "$stats_env" root:docker 0640
}

check_docker_resource_conflicts() {
  require_command docker
  local network_id network_name subnet
  local -a network_ids
  local -a subnets

  mapfile -t network_ids < <(docker network ls -q)
  for network_id in "${network_ids[@]}"; do
    network_name="$(docker network inspect "$network_id" --format '{{.Name}}')"
    mapfile -t subnets < <(
      docker network inspect "$network_id" \
        --format '{{range .IPAM.Config}}{{if .Subnet}}{{.Subnet}}{{"\n"}}{{end}}{{end}}'
    )
    for subnet in "${subnets[@]}"; do
      [[ -n "$subnet" ]] || continue
      if [[ "$network_name" == "$FRONT_NETWORK" ||
            "$network_name" == "$DATA_NETWORK" ]]; then
        continue
      fi
      if [[ "$subnet" == "$FRONT_SUBNET" || "$subnet" == "$DATA_SUBNET" ]]; then
        die "Docker network CIDR $subnet already belongs to a different Docker network."
      fi
      if cidrs_overlap "$subnet" "$FRONT_SUBNET"; then
        die "Docker network $network_name CIDR $subnet overlaps $FRONT_SUBNET."
      fi
      if cidrs_overlap "$subnet" "$DATA_SUBNET"; then
        die "Docker network $network_name CIDR $subnet overlaps $DATA_SUBNET."
      fi
    done
  done

  # Routes on Tangguh-owned Docker bridges are expected during idempotent reruns.
  # Their subnets are verified separately by create_or_verify_network.
  local -A own_bridges=()
  local own_name own_id own_bridge route_cidr route_rest route_dev

  for own_name in "$FRONT_NETWORK" "$DATA_NETWORK"; do
    if own_id="$(docker network inspect --format '{{.Id}}' "$own_name" 2>/dev/null)"; then
      own_bridge="$(docker network inspect --format '{{index .Options "com.docker.network.bridge.name"}}' "$own_name")"
      if [[ -z "$own_bridge" || "$own_bridge" == "<no value>" ]]; then
        own_bridge="br-${own_id:0:12}"
      fi
      own_bridges["$own_bridge"]=1
    fi
  done

  while read -r route_cidr route_rest; do
    route_dev="$(awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit }}' <<<"$route_rest")"
    if [[ -n "$route_dev" && -n "${own_bridges[$route_dev]:-}" ]]; then
      continue
    fi
    [[ "$route_cidr" == *"/"* ]] || continue
    validate_cidr "$route_cidr" || continue
    if cidrs_overlap "$route_cidr" "$FRONT_SUBNET"; then
      die "Host route $route_cidr conflicts with Docker subnet $FRONT_SUBNET."
    fi
    if cidrs_overlap "$route_cidr" "$DATA_SUBNET"; then
      die "Host route $route_cidr conflicts with Docker subnet $DATA_SUBNET."
    fi
  done < <(ip -4 route show)
}

create_or_verify_network() {
  local name="$1"
  local subnet="$2"
  local internal="$3"

  if docker network inspect "$name" >/dev/null 2>&1; then
    local existing_subnet existing_internal existing_driver
    existing_subnet="$(docker network inspect "$name" --format '{{range .IPAM.Config}}{{.Subnet}}{{end}}')"
    existing_internal="$(docker network inspect "$name" --format '{{.Internal}}')"
    existing_driver="$(docker network inspect "$name" --format '{{.Driver}}')"

    [[ "$existing_driver" == "bridge" ]] ||
      die "Existing Docker network $name uses driver $existing_driver; expected bridge."
    [[ "$existing_subnet" == "$subnet" ]] ||
      die "Existing Docker network $name has subnet $existing_subnet, expected $subnet."
    [[ "$existing_internal" == "$internal" ]] ||
      die "Existing Docker network $name has internal=$existing_internal; expected internal=$internal."
    printf 'Verified existing Docker network %s.\n' "$name"
  else
    if [[ "$internal" == "true" ]]; then
      docker network create --driver bridge --internal --subnet "$subnet" "$name"
    else
      docker network create --driver bridge --subnet "$subnet" "$name"
    fi
    printf 'Created Docker network %s.\n' "$name"
  fi
}

create_or_verify_volume() {
  if docker volume inspect "$PGDATA_VOLUME" >/dev/null 2>&1; then
    local existing_driver
    existing_driver="$(docker volume inspect "$PGDATA_VOLUME" --format '{{.Driver}}')"
    [[ "$existing_driver" == "local" ]] ||
      die "Existing Docker volume $PGDATA_VOLUME uses driver $existing_driver; expected local."
    printf 'Verified existing Docker volume %s.\n' "$PGDATA_VOLUME"
  else
    docker volume create "$PGDATA_VOLUME"
    printf 'Created Docker volume %s.\n' "$PGDATA_VOLUME"
  fi
}

trim_value() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

declare -A IMAGE_REFERENCES=()
declare -A SEEN_ENV_KEYS=()

parse_versions_file() {
  [[ -f "$VERSIONS_FILE" ]] ||
    die "Required image pin file is missing: $VERSIONS_FILE"

  local line key value
  local line_number=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line_number=$((line_number + 1))
    line="${line%$'\r'}"
    [[ -n "$(trim_value "$line")" ]] || continue
    [[ "$line" != '#'* ]] || continue
    [[ "$line" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] ||
      die "Invalid line $line_number in $VERSIONS_FILE."
    key="${line%%=*}"
    if [[ -n "${SEEN_ENV_KEYS[$key]:-}" ]]; then
      die "Duplicate key $key in $VERSIONS_FILE at line $line_number; first defined at line ${SEEN_ENV_KEYS[$key]}."
    fi
    SEEN_ENV_KEYS["$key"]="$line_number"
    value="${line#*=}"
    value="$(trim_value "$value")"
    if [[ "$value" == \"*\" && "$value" == *\" ]]; then
      value="${value#\"}"
      value="${value%\"}"
    elif [[ "$value" == \'*\' && "$value" == *\' ]]; then
      value="${value#\'}"
      value="${value%\'}"
    fi
    value="$(trim_value "$value")"
    [[ "$value" != *'$'* ]] ||
      die "Shell expansion is not allowed in an image reference in $VERSIONS_FILE."
    IMAGE_REFERENCES["$key"]="$value"
  done <"$VERSIONS_FILE"

  local required
  for required in BIND9_IMAGE HAPROXY_IMAGE POSTGRES_IMAGE PHP_APACHE_IMAGE; do
    [[ -n "${IMAGE_REFERENCES[$required]:-}" ]] ||
      die "Missing required image reference $required in $VERSIONS_FILE."
  done
  [[ -n "${IMAGE_REFERENCES[WEB_IMAGE_TAG]:-}" ]] ||
    die "Missing required image tag WEB_IMAGE_TAG in $VERSIONS_FILE."
}

validate_web_image_tag() {
  local tag="$1"

  [[ -n "$tag" && "$tag" != *[[:space:]]* ]] ||
    die "WEB_IMAGE_TAG is empty or contains whitespace."
  [[ "$tag" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] ||
    die "WEB_IMAGE_TAG contains invalid Docker tag characters or has an invalid length: $tag"
  [[ "$tag" != "latest" ]] ||
    die "The latest WEB_IMAGE_TAG is forbidden."
}

validate_pinned_image_reference() {
  local reference="$1"
  local name_part
  local digest=""
  local tag=""
  local final_component
  local component
  local -a name_components

  [[ -n "$reference" && "$reference" != *[[:space:]]* ]] ||
    die "Empty or whitespace-containing image reference."
  [[ "$reference" != *@* ]] || {
    name_part="${reference%%@*}"
    digest="${reference#*@}"
    [[ "$digest" != *@* ]] ||
      die "Image reference contains multiple digest separators: $reference"
  }
  [[ -n "${name_part:-}" ]] || name_part="$reference"

  [[ "$name_part" != /* && "$name_part" != */ ]] ||
    die "Image name is malformed: $reference"
  [[ "$name_part" =~ ^[A-Za-z0-9._:/-]+$ ]] ||
    die "Image name contains invalid characters: $reference"
  [[ "$name_part" != *"//"* ]] ||
    die "Image name is malformed: $reference"

  final_component="${name_part##*/}"
  if [[ "$name_part" == *:* && "$name_part" != "${name_part%:*}" &&
        "$final_component" == *:* ]]; then
    tag="${final_component#*:}"
  fi

  local repository_name_part="$name_part"
  if [[ -n "$tag" ]]; then
    repository_name_part="${name_part%:*}"
  fi

  IFS=/ read -r -a name_components <<<"$repository_name_part"
  ((${#name_components[@]} > 0)) ||
    die "Image repository name is empty: $reference"

  local start_component=0
  local first_component="${name_components[0]}"
  if [[ "$first_component" == *.* || "$first_component" == *:* ||
        "$first_component" == "localhost" ]]; then
    start_component=1

    if [[ "$first_component" == *:* ]]; then
      local registry_host="${first_component%:*}"
      local registry_port="${first_component##*:}"
      [[ -n "$registry_host" && "$registry_host" =~ ^[A-Za-z0-9.-]+$ ]] ||
        die "Registry hostname is invalid: $reference"
      [[ "$registry_port" =~ ^[0-9]{1,5}$ ]] ||
        die "Registry port is invalid: $reference"
      ((10#$registry_port >= 1 && 10#$registry_port <= 65535)) ||
        die "Registry port is invalid: $reference"
    fi
  fi

  ((start_component < ${#name_components[@]})) ||
    die "Image repository name is empty: $reference"

  for ((component=start_component; component<${#name_components[@]}; component++)); do
    local repository_component="${name_components[$component]}"
    [[ -n "$repository_component" ]] ||
      die "Image repository contains an empty component: $reference"
    [[ "$repository_component" =~ ^[a-z0-9]+(([._]|__|-+)[a-z0-9]+)*$ ]] ||
      die "Invalid lowercase Docker repository name component: $repository_component"
  done

  if [[ -n "$digest" ]]; then
    [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] ||
      die "SHA-256 digest is malformed: $reference"
  fi

  if [[ -n "$tag" ]]; then
    [[ "$tag" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] ||
      die "Image tag format is invalid: $reference"
    [[ "$tag" != "latest" ]] ||
      die "latest image tag is forbidden: $reference"
  elif [[ -z "$digest" ]]; then
    die "Image reference has no explicit tag or SHA-256 digest: $reference"
  fi
}

validate_image_references() {
  local key
  for key in BIND9_IMAGE HAPROXY_IMAGE POSTGRES_IMAGE PHP_APACHE_IMAGE; do
    validate_pinned_image_reference "${IMAGE_REFERENCES[$key]}"
  done
  validate_web_image_tag "${IMAGE_REFERENCES[WEB_IMAGE_TAG]}"
  if grep -nE '(^|[=:])latest([[:space:]#]|$)' "$VERSIONS_FILE" >/dev/null; then
    die "latest image tag is forbidden in $VERSIONS_FILE."
  fi
}

# Print the digest of a local image: its RepoDigest for the same repository,
# or the image ID when no RepoDigest exists. Fails when the image is absent.
local_image_digest() {
  local reference="$1"
  local repository="${reference%:*}"
  local digest

  docker image inspect "$reference" >/dev/null 2>&1 || return 1
  while IFS= read -r digest; do
    if [[ "$digest" == "$repository@sha256:"* ]]; then
      printf '%s\n' "$digest"
      return 0
    fi
  done < <(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$reference")
  docker image inspect --format 'id {{.Id}}' "$reference"
}

pull_and_save_images() {
  local key archive_dir archive_tmp digest
  local -a references

  preflight_archive_target

  for key in BIND9_IMAGE HAPROXY_IMAGE POSTGRES_IMAGE PHP_APACHE_IMAGE; do
    references+=("${IMAGE_REFERENCES[$key]}")
  done

  # Pull only images that are missing locally, so a rerun does not depend on
  # Docker Hub (auth.docker.io resets intermittently from the campus VPS).
  # Images may also be loaded beforehand from a docker save archive. This
  # script does not verify digests; compare the printed digests with Docker Hub
  # when recording WB-B1 evidence.
  for reference in "${references[@]}"; do
    if digest="$(local_image_digest "$reference")"; then
      printf 'Using local pinned image %s (%s); pull skipped.\n' "$reference" "$digest"
      continue
    fi
    printf 'Pulling pinned image %s\n' "$reference"
    docker pull "$reference"
    digest="$(local_image_digest "$reference")"
    printf 'Pulled pinned image %s (%s).\n' "$reference" "$digest"
  done

  if [[ -e "$IMAGE_ARCHIVE" || -L "$IMAGE_ARCHIVE" ]]; then
    warn "Existing image archive was found after pulls and is preserved; contents cannot be verified against compose/versions.env: $IMAGE_ARCHIVE"
    return 0
  fi

  archive_dir="$(dirname "$IMAGE_ARCHIVE")"
  install -d -m 0755 -o root -g docker "$archive_dir"
  archive_tmp="$(mktemp "$archive_dir/.tangguh-base-images.tmp.XXXXXX")"
  CURRENT_TEMP_ARCHIVE="$archive_tmp"
  docker save --output "$archive_tmp" "${references[@]}"

  [[ ! -e "$IMAGE_ARCHIVE" && ! -L "$IMAGE_ARCHIVE" ]] ||
    die "Image archive appeared during operation; preserving existing file: $IMAGE_ARCHIVE"

  chown root:docker "$archive_tmp"
  chmod 0644 "$archive_tmp"
  mv -n "$archive_tmp" "$IMAGE_ARCHIVE"
  if [[ -e "$archive_tmp" ]]; then
    die "Could not create image archive without overwriting an existing file: $IMAGE_ARCHIVE"
  fi
  CURRENT_TEMP_ARCHIVE=""
  printf 'Saved pinned image archive to %s.\n' "$IMAGE_ARCHIVE"
}

main() {
  require_root
  preflight_archive_target
  preflight_os
  preflight_required_inputs
  validate_team_users
  preflight_tools
  parse_versions_file
  validate_image_references
  install_docker
  require_command openssl
  install_nfs_packages
  add_team_users_to_docker
  prepare_secret_directories
  prepare_secret_files
  check_docker_resource_conflicts
  create_or_verify_network "$FRONT_NETWORK" "$FRONT_SUBNET" false
  create_or_verify_network "$DATA_NETWORK" "$DATA_SUBNET" true
  create_or_verify_volume
  pull_and_save_images

  printf 'Bootstrap preflight and resource setup completed.\n'
  printf 'Static network configuration was not modified; SRV_IP, gateway, DNS upstream, and interface must already be established and verified separately.\n'
  printf 'AC-6.1.1 and AC-6.1.2 require the documented VM verification steps; directory creation and active-IP preflight do not alone fully satisfy AC-6.1.3.\n'
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
