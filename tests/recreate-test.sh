#!/usr/bin/env bash
# Recreate test (AC-2.2.4): a backend container is recreated (new container, usually a new IP)
# and HAProxy must find it again within 10 s without being restarted.
#
# Usage: tests/recreate-test.sh [--target backend1] [--force-new-ip] [--yes] [-- <recreate command...>]
#   --force-new-ip  remove the container first and park a short-lived placeholder container
#                   (tangguh-ip-placeholder_test) on the old IP, so the recreated container is
#                   guaranteed to get a different IP. Docker otherwise often reuses the address.
#   Default recreate command (stub stack):
#     docker compose -p tangguh-stubs --env-file compose/versions.env \
#       -f compose/stubs/compose.stub.yaml up -d --force-recreate --no-deps <target>
#   For the integrated stack pass Role C's command after `--`, inside a global test window.
set -uo pipefail

# shellcheck source=tests/lib/common.sh
source "$(dirname "$0")/lib/common.sh"

TARGET="backend1"; YES=0; LIMIT=10; NEW_IP=0
PLACEHOLDER="tangguh-ip-placeholder_test"
CMD=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --target) TARGET="$2"; shift 2 ;;
        --yes) YES=1; shift ;;
        --force-new-ip) NEW_IP=1; shift ;;
        --) shift; CMD=("$@"); break ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done
if (( ${#CMD[@]} == 0 )); then
    CMD=(docker compose -p tangguh-stubs --env-file "${VERSIONS_ENV:-${REPO_ROOT}/compose/versions.env}"
         -f "${REPO_ROOT}/compose/stubs/compose.stub.yaml" up -d --force-recreate --no-deps "${TARGET}")
fi

need docker
guard_container "${TARGET}" "${YES}"
[[ "$(server_status "${TARGET}")" == "UP" ]] || die "${TARGET} is not UP in HAProxy; fix that first"

# HAProxy reaches backends on tangguh_front only (Service Contract A.1). The real backends are
# also on tangguh_data, so only the address on the front network is compared and replaced.
FRONT_NET="${FRONT_NETWORK:-tangguh_front}"
ip_of() { docker inspect -f "{{with index .NetworkSettings.Networks \"${FRONT_NET}\"}}{{.IPAddress}}{{end}}" "$1" 2>/dev/null; }
haproxy_pid_before="$(docker inspect -f '{{.State.StartedAt}}' "${HAPROXY_CONTAINER:-haproxy}")"
old_id="$(docker inspect -f '{{.Id}}' "${TARGET}")"
old_ip="$(ip_of "${TARGET}")"
[[ -n "${old_ip}" ]] || die "${TARGET} is not attached to ${FRONT_NET}"

echo "== recreate ${TARGET} (old ip ${old_ip})"
start="$(now)"
if (( NEW_IP )); then
    image="$(docker inspect -f '{{.Config.Image}}' "${TARGET}")"
    trap 'docker rm -f "${PLACEHOLDER}" >/dev/null 2>&1' EXIT
    docker rm -f "${TARGET}" >/dev/null
    docker run -d --rm --name "${PLACEHOLDER}" --network "${FRONT_NET}" --ip "${old_ip}" \
        --entrypoint sleep "${image}" 60 >/dev/null || die "could not start the IP placeholder"
fi
"${CMD[@]}" >/dev/null 2>&1 || die "recreate command failed: ${CMD[*]}"
if (( NEW_IP )); then docker rm -f "${PLACEHOLDER}" >/dev/null 2>&1; fi
new_id="$(docker inspect -f '{{.Id}}' "${TARGET}")"
new_ip="$(ip_of "${TARGET}")"
info "new ip ${new_ip}"

# Wait until the container is UP in HAProxy with the new address.
seen=0
while awk -v a="${start}" -v n="$(now)" -v l="$((LIMIT + 5))" 'BEGIN{exit !(n-a<=l)}'; do
    line="$(haproxy_show_stat | awk -F, -v s="${TARGET}" '$1=="be_web" && $2==s {print $18 "," $74}')"
    if [[ "${line%%,*}" == "UP" && "${line#*,}" == "${new_ip}:80" ]]; then seen=1; break; fi
    sleep 0.2
done
t="$(elapsed "${start}")"

if [[ "${old_id}" != "${new_id}" ]]; then pass "Container ${TARGET} dibuat ulang (ID baru)"; else fail "Container ${TARGET} tidak dibuat ulang"; fi
if [[ "${old_ip}" != "${new_ip}" ]]; then info "IP berubah: ${old_ip} -> ${new_ip}"; else info "IP sama (${new_ip}); Docker memakai ulang alamat"; fi
if (( seen )) && awk -v t="${t}" -v l="${LIMIT}" 'BEGIN{exit !(t<=l)}'; then
    pass "HAProxy mengenali ${TARGET} di ${new_ip} dan UP dalam ${t} s (AC-2.2.4)"
else
    fail "HAProxy belum mengenali ${TARGET} di ${new_ip} dalam ${LIMIT} s (${t} s, AC-2.2.4)"
fi
if [[ "$(docker inspect -f '{{.State.StartedAt}}' "${HAPROXY_CONTAINER:-haproxy}")" == "${haproxy_pid_before}" ]]; then
    pass "HAProxy tidak di-restart"
else
    fail "HAProxy ter-restart selama uji"
fi
summary
