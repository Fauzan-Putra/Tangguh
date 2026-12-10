#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf -- "$TEST_ROOT"' EXIT
mkdir -p "$TEST_ROOT/bin"

cat >"$TEST_ROOT/bin/docker" <<'MOCK'
#!/usr/bin/env bash
set -Eeuo pipefail
command="$1"
case "$command" in
    inspect)
        if [[ "${2:-}" == "-f" ]]; then
            format="$3"
            container="$4"
        else
            container="$2"
            format=""
        fi
        case "$container" in dns|haproxy|backend1|backend2|db) ;; *) exit 1 ;; esac
        [[ -n "$format" ]] || exit 0
        case "$format" in
            *State.Status*) echo running ;;
            *Config.Image*) echo "example/$container:1.0" ;;
            *RestartPolicy*) echo unless-stopped ;;
            *) exit 1 ;;
        esac
        ;;
    image)
        [[ "$2" == "inspect" ]] || exit 1
        if [[ "$3" == *RepoDigests* ]]; then
            echo "example/image@sha256:0123456789abcdef"
        else
            echo "sha256:0123456789abcdef"
        fi
        ;;
    network)
        [[ "$2" == "inspect" ]] || exit 1
        echo "${5:-$3} 172.30.10.0/24 internal=false"
        ;;
    volume)
        [[ "$2" == "inspect" ]] || exit 1
        echo "${5:-$3} driver=local type=nfs"
        ;;
    port)
        case "$2" in
            backend1) echo "80/tcp -> 127.0.0.1:8081" ;;
            backend2) echo "80/tcp -> 127.0.0.1:8082" ;;
        esac
        ;;
    version) echo "29.0.0" ;;
    compose) echo "Docker Compose version v2.40.0" ;;
    *) exit 1 ;;
esac
MOCK
cat >"$TEST_ROOT/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
case "$1:$2" in
    is-active:docker|is-active:nfs-server)
        echo active
        ;;
    is-enabled:docker|is-enabled:nfs-server)
        echo enabled
        ;;
    is-active:tangguh-docker-user)
        echo inactive
        exit 3
        ;;
    is-enabled:tangguh-docker-user)
        echo not-found
        exit 4
        ;;
    is-active:ufw)
        exit 1
        ;;
    is-enabled:ufw)
        echo enabled
        ;;
    *)
        exit 1
        ;;
esac
MOCK
cat >"$TEST_ROOT/bin/dpkg-query" <<'MOCK'
#!/usr/bin/env bash
echo 1.0-1
MOCK
cat >"$TEST_ROOT/bin/ss" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat >"$TEST_ROOT/bin/sudo" <<'MOCK'
#!/usr/bin/env bash
exit 1
MOCK
chmod +x "$TEST_ROOT/bin/"*
PATH="$TEST_ROOT/bin:$PATH"
export PATH

if "$REPO_ROOT/tools/inventory.sh" --out >"$TEST_ROOT/no-arg.out" 2>&1; then
    echo "FAIL: --out without a value was accepted" >&2
    exit 1
fi
if "$REPO_ROOT/tools/inventory.sh" --stdout --out "$TEST_ROOT/unused" >/dev/null 2>&1; then
    echo "FAIL: conflicting output modes were accepted" >&2
    exit 1
fi
if "$REPO_ROOT/tools/inventory.sh" --unknown >/dev/null 2>&1; then
    echo "FAIL: unknown argument was accepted" >&2
    exit 1
fi

REPORT="$TEST_ROOT/inventory.txt"
"$REPO_ROOT/tools/inventory.sh" --out "$REPORT" >/dev/null
grep -q '^backend1 .*running .*example/backend1:1.0 .*unless-stopped .*127.0.0.1:8081->80/tcp$' "$REPORT"
grep -q '^nfs-kernel-server .*1.0-1$' "$REPORT"
grep -q 'tangguh_front 172.30.10.0/24 internal=false' "$REPORT"
grep -Eq '^tangguh-docker-user[[:space:]]+inactive[[:space:]]+not-found$' "$REPORT" || {
    echo "FAIL: inactive/not-found service state was not preserved" >&2
    exit 1
}

grep -Eq '^ufw[[:space:]]+unknown[[:space:]]+enabled$' "$REPORT" || {
    echo "FAIL: failed systemctl command was not reported as unknown" >&2
    exit 1
}

printf 'preserve this file\n' >"$TEST_ROOT/existing.txt"
if "$REPO_ROOT/tools/inventory.sh" --out "$TEST_ROOT/existing.txt" >/dev/null 2>&1; then
    echo "FAIL: inventory overwrote an existing file" >&2
    exit 1
fi
[[ "$(cat "$TEST_ROOT/existing.txt")" == "preserve this file" ]]

echo "PASS: inventory validates arguments, writes report content, and never overwrites output"
