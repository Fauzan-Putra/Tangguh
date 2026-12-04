#!/usr/bin/env bash
# Shared helpers for the scripts in tests/. Source it; do not run it.
# shellcheck shell=bash

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${TESTS_DIR}/.." && pwd)"
export TESTS_DIR REPO_ROOT

# Site values (Service Contract A.1). SITE_ENV may point to another file for local tests.
SITE_ENV="${SITE_ENV:-${REPO_ROOT}/compose/network/site.env}"
load_site_env() {
    if [[ -f "${SITE_ENV}" ]]; then
        # Values already set in the environment win over the file.
        while IFS='=' read -r key value; do
            [[ -z "${key}" || "${key}" == \#* ]] && continue
            if [[ -z "${!key:-}" ]]; then
                export "${key}=${value}"
            fi
        done < "${SITE_ENV}"
    fi
    : "${SRV_IP:?SRV_IP is not set (compose/network/site.env)}"
    DNS_SERVER="${DNS_SERVER:-${SRV_IP}}"
    DOMAIN="${DOMAIN:-tangguh.internal}"
    export DNS_SERVER DOMAIN
}

# Result counters and output -------------------------------------------------------------
PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0
if [[ -t 1 ]]; then
    C_GREEN=$'\e[32m'; C_RED=$'\e[31m'; C_YELLOW=$'\e[33m'; C_RESET=$'\e[0m'
else
    C_GREEN=""; C_RED=""; C_YELLOW=""; C_RESET=""
fi

# If RESULT_LOG is set, every PASS/FAIL/SKIP line is also appended to that file.
_result() {
    local color="$1" word="$2"; shift 2
    printf '%s%s%s %s\n' "${color}" "${word}" "${C_RESET}" "$*"
    if [[ -n "${RESULT_LOG:-}" ]]; then printf '%s %s\n' "${word}" "$*" >> "${RESULT_LOG}"; fi
}
pass() { PASS_COUNT=$((PASS_COUNT + 1)); _result "${C_GREEN}" PASS "$@"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); _result "${C_RED}" FAIL "$@"; }
skip() { SKIP_COUNT=$((SKIP_COUNT + 1)); _result "${C_YELLOW}" SKIP "$@"; }
info() { printf '     %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 2; }

# Prints the summary and returns 0 only when nothing failed (and nothing skipped if strict).
summary() {
    local strict="${1:-0}"
    printf '\nRingkasan: %d PASS, %d FAIL, %d SKIP\n' "${PASS_COUNT}" "${FAIL_COUNT}" "${SKIP_COUNT}"
    if (( FAIL_COUNT > 0 )); then return 1; fi
    if [[ "${strict}" == "1" ]] && (( SKIP_COUNT > 0 )); then return 1; fi
    return 0
}

need() {
    local cmd
    for cmd in "$@"; do
        command -v "${cmd}" >/dev/null 2>&1 || die "command not found: ${cmd}"
    done
}

# DNS and HTTP helpers --------------------------------------------------------------------
# Resolve a name through the lab DNS server (not the local resolver).
dns_a() { dig @"${DNS_SERVER}" +short +time=2 +tries=1 "$1" A | grep -E '^[0-9.]+$' | head -n1; }
dns_status() { dig @"${DNS_SERVER}" +time=2 +tries=1 "$@" | sed -n 's/.*status: \([A-Z]*\).*/\1/p' | head -n1; }

# Address of www.<domain> from the lab DNS, falling back to SRV_IP if DNS gives nothing.
www_ip() {
    local ip
    ip="$(dns_a "www.${DOMAIN}")"
    printf '%s' "${ip:-${SRV_IP}}"
}

# curl to http://www.<domain><path> pinned to the address returned by the lab DNS.
curl_www() {
    local path="$1"; shift
    curl -sS --max-time 10 --resolve "www.${DOMAIN}:80:${WWW_IP}" "$@" "http://www.${DOMAIN}${path}"
}

# Value of the X-Backend header for one request.
x_backend() {
    curl_www / -o /dev/null -D - 2>/dev/null | tr -d '\r' | awk -F': ' 'tolower($1)=="x-backend"{print $2}'
}

# Stats user and password. STATS_PASSWORD wins; else STATS_PASSWORD_FILE (default A.8 path).
stats_password() {
    if [[ -n "${STATS_PASSWORD:-}" ]]; then
        printf '%s' "${STATS_PASSWORD}"
        return 0
    fi
    local f="${STATS_PASSWORD_FILE:-/etc/tangguh/secrets/stats_password}"
    [[ -r "${f}" ]] || return 1
    tr -d '\n' < "${f}"
}

# curl to the stats page without putting the password on the command line.
curl_stats() {
    local path="$1" pw
    pw="$(stats_password)" || return 1
    printf 'user = "%s:%s"\n' "${STATS_USER:-admin}" "${pw}" \
        | curl -sS --max-time 5 --config - "http://${SRV_IP}:8404${path}"
}

# HAProxy runtime API through `docker exec` (host only). Prints CSV of `show stat`.
haproxy_show_stat() {
    docker exec "${HAPROXY_CONTAINER:-haproxy}" sh -c \
        'echo "show stat" | socat stdio /var/lib/haproxy/admin.sock'
}

# Status column (e.g. UP, DOWN, "UP 1/3") of one server in be_web.
server_status() {
    haproxy_show_stat | awk -F, -v s="$1" '$1=="be_web" && $2==s {print $18}'
}

now() { date +%s.%N; }
elapsed() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.1f", b-a}'; }

# Wait until the server status matches a regex. Prints seconds waited; returns 1 on timeout.
wait_status() {
    local server="$1" regex="$2" timeout="${3:-30}" start
    start="$(now)"
    while true; do
        if [[ "$(server_status "${server}")" =~ ${regex} ]]; then
            elapsed "${start}"
            return 0
        fi
        if awk -v a="${start}" -v b="$(now)" -v t="${timeout}" 'BEGIN{exit !(b-a>t)}'; then
            elapsed "${start}"
            return 1
        fi
        sleep 0.1
    done
}

# Refuse to stop containers that belong to another role's stack unless --yes is given
# (CONTRIBUTING §6, jendela uji global).
guard_container() {
    local name="$1" yes="$2" project
    project="$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "${name}" 2>/dev/null)" \
        || die "container ${name} not found"
    if [[ "${project}" != "tangguh-stubs" && "${yes}" != "1" ]]; then
        die "${name} belongs to project '${project}'. Announce the global test window, then rerun with --yes."
    fi
}

evidence_file() {
    local name="$1" dir="${EVIDENCE_DIR:-${REPO_ROOT}/evidence}"
    mkdir -p "${dir}"
    printf '%s/%s-%s.txt' "${dir}" "${name}" "$(date +%Y%m%d-%H%M%S)"
}
