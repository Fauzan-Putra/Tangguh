#!/usr/bin/env bash
# Create least-privilege application role (tangguh_app) during initial DB bootstrap.
# Runs once via /docker-entrypoint-initdb.d/ when the pgdata volume is empty.
# Contract reference: docs/contracts/service-contract.md (A.4, A.8).

set -euo pipefail

SECRET_FILE="/run/secrets/db_password"

if [ ! -r "${SECRET_FILE}" ]; then
    echo "ERROR: database application secret not readable at ${SECRET_FILE}" >&2
    exit 1
fi

APP_PASSWORD="$(tr -d '\r\n' < "${SECRET_FILE}")"
if [ -z "${APP_PASSWORD}" ]; then
    echo "ERROR: database application secret at ${SECRET_FILE} is empty" >&2
    exit 1
fi

psql -v ON_ERROR_STOP=1 \
    --username "${POSTGRES_USER}" \
    --dbname "${POSTGRES_DB}" \
    --set=app_pass="${APP_PASSWORD}" <<'EOSQL'
SET password_encryption = 'scram-sha-256';
SELECT format(
    'CREATE ROLE tangguh_app WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT PASSWORD %L',
    :'app_pass'
)
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'tangguh_app')
\gexec
EOSQL
