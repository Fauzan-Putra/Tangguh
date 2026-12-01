#!/usr/bin/env bash
# Create the self-signed TLS certificate for HAProxy (F-2.7, Service Contract A.8).
#
# Usage: sudo configs/network/tls/make-selfsigned-cert.sh [output_dir]
#   output_dir  default /etc/tangguh/tls (must already exist; created by Role B at M0)
#
# Output:
#   tangguh.crt  certificate, root:root 0644
#   tangguh.key  private key, root:<HAPROXY_GID> 0440 (HAProxy runs as uid/gid 99 in the image)
#
# The private key never goes into the repository. Existing files are kept unless FORCE=1.
set -euo pipefail

OUT_DIR="${1:-/etc/tangguh/tls}"
DOMAIN="${DOMAIN:-tangguh.internal}"
DAYS="${DAYS:-825}"
HAPROXY_GID="${HAPROXY_GID:-99}"
CRT="${OUT_DIR}/tangguh.crt"
KEY="${OUT_DIR}/tangguh.key"

if [[ ! -d "${OUT_DIR}" ]]; then
    echo "ERROR: ${OUT_DIR} does not exist (Role B creates it during bootstrap)." >&2
    exit 1
fi

if [[ -e "${CRT}" || -e "${KEY}" ]] && [[ "${FORCE:-0}" != "1" ]]; then
    echo "ERROR: ${CRT} or ${KEY} already exists. Run with FORCE=1 to replace them." >&2
    exit 1
fi

tmp_key="$(mktemp "${OUT_DIR}/.tangguh.key.XXXXXX")"
tmp_crt="$(mktemp "${OUT_DIR}/.tangguh.crt.XXXXXX")"
trap 'rm -f "${tmp_key}" "${tmp_crt}"' EXIT

umask 077
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
    -days "${DAYS}" \
    -subj "/O=Tangguh/CN=www.${DOMAIN}" \
    -addext "subjectAltName=DNS:www.${DOMAIN},DNS:stats.${DOMAIN},DNS:${DOMAIN}" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=serverAuth" \
    -keyout "${tmp_key}" -out "${tmp_crt}" 2>/dev/null

chmod 0644 "${tmp_crt}"
chmod 0440 "${tmp_key}"
if [[ "$(id -u)" -eq 0 ]]; then
    chown root:root "${tmp_crt}"
    chown "root:${HAPROXY_GID}" "${tmp_key}"
else
    echo "WARNING: not running as root; ownership of the key is not changed." >&2
fi

mv -f "${tmp_crt}" "${CRT}"
mv -f "${tmp_key}" "${KEY}"
trap - EXIT

echo "Created ${CRT} and ${KEY}"
openssl x509 -in "${CRT}" -noout -subject -enddate -ext subjectAltName
