#!/usr/bin/env bash
# Static checks for Role A configuration (UG-A, CI). Does not touch running containers.
#
# Usage: tests/config-test.sh
#   - zone files and acl.conf match compose/network/site.env (Service Contract A.1, A.2)
#   - SOA serials use YYYYMMDDNN
#   - named-checkconf/named-checkzone in BIND9_IMAGE        (AC-1.1.4)
#   - haproxy -c for haproxy.cfg (HTTP and TLS) and the stub in HAPROXY_IMAGE
#   - docker compose config for compose/network and compose/stubs
# Images come from the environment or from VERSIONS_ENV (default compose/versions.env).
# Checks that need an image are skipped when the image variable is not set.
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

need awk grep
load_site_env
VERSIONS_ENV="${VERSIONS_ENV:-${REPO_ROOT}/compose/versions.env}"
if [[ -f "${VERSIONS_ENV}" ]]; then
    while IFS='=' read -r key value; do
        [[ -z "${key}" || "${key}" == \#* ]] && continue
        [[ -z "${!key:-}" ]] && export "${key}=${value}"
    done < "${VERSIONS_ENV}"
fi

BIND_DIR="${REPO_ROOT}/configs/network/bind"
HA_DIR="${REPO_ROOT}/configs/network/haproxy"
FWD_ZONE="${BIND_DIR}/zones/db.${DOMAIN}"

echo "== Static checks (SRV_IP=${SRV_IP}, SUBNET=${SUBNET:-?})"

# Zone content vs. site.env -----------------------------------------------------------------
bad="$(awk -v ip="${SRV_IP}" '$2=="IN" && $3=="A" && $4!=ip {print $1"="$4}' "${FWD_ZONE}" | tr '\n' ' ')"
count="$(awk '$2=="IN" && $3=="A"' "${FWD_ZONE}" | wc -l)"
missing=""
for name in ns1 www stats nfs; do
    awk -v n="${name}" '$1==n && $2=="IN" && $3=="A"{f=1} END{exit !f}' "${FWD_ZONE}" || missing+="${name} "
done
if [[ -z "${bad}" && -z "${missing}" ]]; then
    pass "Zona ${DOMAIN}: ${count} record A = SRV_IP ${SRV_IP}, record A.2 lengkap"
else
    fail "Zona ${DOMAIN}: berbeda dari SRV_IP (${bad:-ok}) atau kurang record (${missing:-ok})"
fi

IFS=. read -r o1 o2 o3 o4 <<<"${SRV_IP}"
rev_zone="${o3}.${o2}.${o1}.in-addr.arpa"
rev_file="${BIND_DIR}/zones/db.${o1}.${o2}.${o3}"
if [[ -f "${rev_file}" ]] && grep -q "zone \"${rev_zone}\"" "${BIND_DIR}/named.conf" \
    && awk -v o="${o4}" '$1==o && $2=="IN" && $3=="PTR"{f=1} END{exit !f}' "${rev_file}"; then
    pass "Zona reverse ${rev_zone}: PTR ${o4} ada"
else
    fail "Zona reverse ${rev_zone} atau PTR ${o4} tidak ada (F-1.2)"
fi

acl_missing=""
IFS=',' read -r -a subnets <<<"${SUBNET:-}"
for net in "${subnets[@]}"; do
    grep -qE "^[[:space:]]*${net//./\\.};" "${BIND_DIR}/acl.conf" || acl_missing+="${net} "
done
acl_count="$(grep -cE '^[[:space:]]*[0-9.]+/[0-9]+;' "${BIND_DIR}/acl.conf")"
if (( ${#subnets[@]} > 0 )) && [[ -z "${acl_missing}" ]] && (( acl_count == ${#subnets[@]} )); then
    pass "acl.conf sama dengan SUBNET (${SUBNET})"
else
    fail "acl.conf berbeda dengan SUBNET ${SUBNET:-?}: kurang '${acl_missing}', ${acl_count} rentang di acl.conf (F-1.4)"
fi

serial_bad=0
for f in "${BIND_DIR}"/zones/db.*; do
    s="$(awk '/; serial/{print $1; exit}' "${f}")"
    [[ "${s}" =~ ^20[0-9]{2}(0[1-9]|1[0-2])(0[1-9]|[12][0-9]|3[01])[0-9]{2}$ ]] || { serial_bad=1; info "$(basename "${f}"): serial '${s}'"; }
done
if (( serial_bad == 0 )); then pass "SOA serial berformat YYYYMMDDNN"; else fail "SOA serial tidak berformat YYYYMMDDNN"; fi

if grep -rnE '(image:|_IMAGE=).*:latest\b' "${REPO_ROOT}/compose" >/dev/null 2>&1; then
    fail "Tag latest ditemukan di compose/ (BR-8)"
else
    pass "Tidak ada tag latest di compose/"
fi

# Image-based checks ----------------------------------------------------------------------
if [[ -n "${BIND9_IMAGE:-}" ]] && command -v docker >/dev/null 2>&1; then
    if out="$(docker run --rm --network none --entrypoint sh -v "${BIND_DIR}:/etc/bind:ro,z" "${BIND9_IMAGE}" -c \
        "named-checkconf -z /etc/bind/named.conf" 2>&1)"; then
        pass "named-checkconf -z bersih (${BIND9_IMAGE}) (AC-1.1.4)"
    else
        fail "named-checkconf -z gagal"; info "${out}"
    fi
else
    skip "named-checkconf: BIND9_IMAGE belum di-set (compose/versions.env, Role B)"
fi

if [[ -n "${HAPROXY_IMAGE:-}" ]] && command -v docker >/dev/null 2>&1; then
    tmp="$(mktemp -d)"
    trap 'rm -rf "${tmp}"' EXIT
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1 \
        -subj "/CN=ci" -keyout "${tmp}/tangguh.key" -out "${tmp}/tangguh.crt" >/dev/null 2>&1
    chmod 0644 "${tmp}/tangguh.key" "${tmp}/tangguh.crt"
    run_c() {
        docker run --rm --network none -e STATS_PASSWORD_HASH='$6$ci$placeholder' \
            -e BACKEND1_WEIGHT=1 -e BACKEND2_WEIGHT=1 -e BACKEND_NAME=backend-1 "$@" 2>&1
    }
    if out="$(run_c -v "${HA_DIR}:/usr/local/etc/haproxy:ro,z" "${HAPROXY_IMAGE}" haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg)"; then
        pass "haproxy -c haproxy.cfg (HTTP) bersih (${HAPROXY_IMAGE})"
    else
        fail "haproxy -c haproxy.cfg (HTTP) gagal"; info "${out}"
    fi
    if out="$(run_c -e TANGGUH_TLS=1 -v "${HA_DIR}:/usr/local/etc/haproxy:ro,z" \
        -v "${tmp}/tangguh.crt:/etc/haproxy-tls/tangguh.crt:ro,z" -v "${tmp}/tangguh.key:/etc/haproxy-tls/tangguh.crt.key:ro,z" \
        "${HAPROXY_IMAGE}" haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg)"; then
        pass "haproxy -c haproxy.cfg (TLS, F-2.7) bersih"
    else
        fail "haproxy -c haproxy.cfg (TLS) gagal"; info "${out}"
    fi
    if out="$(run_c -v "${REPO_ROOT}/tools/stubs/dummy-backend.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro,z" "${HAPROXY_IMAGE}" haproxy -c -f /usr/local/etc/haproxy/haproxy.cfg)"; then
        pass "haproxy -c dummy-backend.cfg (stub) bersih"
    else
        fail "haproxy -c dummy-backend.cfg gagal"; info "${out}"
    fi
else
    skip "haproxy -c: HAPROXY_IMAGE belum di-set (compose/versions.env, Role B)"
fi

if [[ -n "${BIND9_IMAGE:-}" && -n "${HAPROXY_IMAGE:-}" ]] && docker compose version >/dev/null 2>&1; then
    sec="$(mktemp -d)"
    printf "STATS_PASSWORD_HASH='\$6\$ci\$placeholder'\n" > "${sec}/stats.env"
    : > "${sec}/tangguh.crt"; : > "${sec}/tangguh.key"
    export TANGGUH_SECRETS_DIR="${sec}" TANGGUH_TLS_DIR="${sec}"
    base=(docker compose --env-file "${SITE_ENV}")
    [[ -f "${VERSIONS_ENV}" ]] && base+=(--env-file "${VERSIONS_ENV}")
    ok=1
    "${base[@]}" -p tangguh-network -f "${REPO_ROOT}/compose/network/compose.yaml" config -q || ok=0
    "${base[@]}" -p tangguh-network -f "${REPO_ROOT}/compose/network/compose.yaml" -f "${REPO_ROOT}/compose/network/compose.tls.yaml" config -q || ok=0
    "${base[@]}" -p tangguh-stubs -f "${REPO_ROOT}/compose/stubs/compose.stub.yaml" config -q || ok=0
    rm -rf "${sec}"
    if (( ok )); then pass "docker compose config: network, network+tls, stubs valid"; else fail "docker compose config gagal"; fi
else
    skip "docker compose config: image belum di-set atau docker compose tidak ada"
fi

summary
