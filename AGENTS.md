# AGENTS.md — Rules for AI Coding Agents

These rules apply to every AI agent (Kiro, Copilot, Claude, Cursor, etc.) used by any team member in this repository. They match [CONTRIBUTING.md](CONTRIBUTING.md). If they conflict, CONTRIBUTING.md and the docs under `docs/` win, and the agent must point out the conflict.

> Product name is **Tangguh** (fixed 2026-11-20). Never hardcode the product name in identifiers beyond the conventions in the Service Contract; derive names from `project_name` (`tangguh`).

## 1. Read First

Before planning or changing anything, read:

1. [docs/PROGRESS.md](docs/PROGRESS.md) — latest status, decisions, blockers.
2. [docs/work-breakdown.md](docs/work-breakdown.md) — the task you were given (WB-x), its gate, inputs, and files you may change.
3. [docs/contracts/service-contract.md](docs/contracts/service-contract.md) — names, ports, paths, schema, permissions. This is the interface between roles.
4. The ADRs relevant to the task in [docs/adr/](docs/adr/README.md).
5. [docs/PRD-tangguh.md](docs/PRD-tangguh.md) — features (F-x.y), business rules (BR-x), user stories and acceptance criteria (US-x.y / AC-x.y.z), NFRs (NFR-x.y).
6. [docs/architecture.md](docs/architecture.md) — especially §3 "Angka Kunci" (single source of truth for intervals, timeouts, retention, limits).

Do not invent requirements. If something is missing or ambiguous, ask the user instead of guessing.

## 2. Identify Your Role and Scope First

The user works as exactly one of three roles. Ask which one if it is not stated.

| Role | May change | Must not change |
|---|---|---|
| **A — Network & Traffic Engineer** | `compose/network/`, `compose/stubs/`, `configs/network/`, `tests/`, `tools/stubs/`, `docs/PRD-tangguh.md`, `docs/architecture.md`, `docs/adr/`, `.github/` | Role B and C paths |
| **B — Platform & Storage Engineer** | `scripts/`, `configs/platform/`, `compose/versions.env`, `tools/inventory.sh` | Role A and C paths |
| **C — Data & Web Engineer** | `compose/data-web/`, `docker/web/`, `configs/data-web/`, `app/` | Role A and B paths |

- Edit only paths owned by the user's role. If a change is needed in another role's path or in the Service Contract, **stop**, explain what and why, and propose it as a change for that role or as a contract change request. Do not edit it yourself.
- `docs/PROGRESS.md` and `docs/runbooks/<service>.md` may be edited by the owning role.

## 3. Language Rules

| What | Language |
|---|---|
| Documentation: `docs/`, README files, CONTRIBUTING, PR and issue descriptions and template prose, ADR content | **Bahasa Indonesia** (simple, short sentences). Common English technical terms stay in English (deploy, failover, health check, restart policy). |
| Identifiers: container, network, volume, variable, file and branch names, tags | **English** |
| Commit messages | **English**, Conventional Commits |
| Code and config comments | English |
| This file | English is allowed |

## 4. Stack

| Area | Use | Notes |
|---|---|---|
| Host | Ubuntu Server LTS, Docker Engine + Compose v2 | Native NFS server (`nfs-kernel-server`), UFW, iptables chain `DOCKER-USER` |
| DNS | Bind9 container `dns` | Zone `tangguh.internal` |
| Load balancer | HAProxy container `haproxy` | HTTP mode, round-robin, active health check on `/health` |
| Web | Apache + PHP (Debian variant) image `tangguh-web`, containers `backend1`/`backend2` | PDO PostgreSQL; docroot from NFS volume, read-only |
| Database | PostgreSQL container `db` | Volume `pgdata` (external) |
| Tests and tooling | bash, curl, dig, ab, psql; shellcheck, hadolint, gitleaks in CI | |

Image versions live only in `compose/versions.env` (Role B). Never use `latest`; never put versions in docs.

## 5. Repository Layout

```text
docs/              PRD, architecture, work-breakdown, ADRs, contracts, runbooks, PROGRESS
compose/           network/ (A), stubs/ (A), data-web/ (C), versions.env (B)
configs/           network/ (A), platform/ (B), data-web/ (C)
docker/web/        Dockerfile of tangguh-web (C)
app/               PHP demo app, becomes the root of /srv/web (C)
scripts/           bootstrap-host.sh (B)
tests/             smoke-test.sh, failover and load scripts, docs/ link checker (A)
tools/             inventory.sh (B), stubs/ (A)
evidence/          inventory output and screenshots (no secrets)
```

## 6. Design Rules (do not violate)

- **Contract values are exact.** Container, network, and volume names, ports, paths, UID/GID, and secret file names come from the Service Contract. Always write `name:` explicitly for networks and named volumes.
- **Backends are stateless.** No application data or sessions in the container writable layer. Content comes from the NFS volume mounted **read-only**; data comes from PostgreSQL.
- **`/health` never touches the database** (BR-6, ADR-0006). It is the static file `health` in the content volume.
- **HAProxy** uses the Docker resolver `127.0.0.11:53`, `init-addr none` (never `libc` together with `resolvers`), `option forwardfor`, `option redispatch`. Timing values come from architecture.md §3.
- **Published ports** are only `SRV_IP:53/udp+tcp`, `SRV_IP:80`, `SRV_IP:8404` (and `SRV_IP:443` once F-2.7 is active), plus `127.0.0.1:8081/8082` for debug. `db` and `tangguh_data` publish nothing. `DOCKER-USER` rules match the original destination with `conntrack` and must survive reboot and Docker restart.
- **PostgreSQL:** the app user `tangguh_app` has only `SELECT`/`INSERT` on `guestbook` and `USAGE` on its sequence. `pg_hba.conf` has no `trust`. Use prepared statements. Admin tasks run through `docker exec -u postgres db ...`.
- **Application input:** validate length (name 1–32, message 1–500), escape all output, redirect `303` after `POST`.
- **Every container:** `restart: unless-stopped`, pinned image tag, `json-file` log rotation (`max-size 10m`, `max-file 3`), no `privileged`, no `docker.sock` mount.
- **Numbers** (intervals, timeouts, retention, limits) come from `docs/architecture.md` §3. Do not introduce new magic numbers; add them there first.

## 7. Forbidden

Never add, suggest as default, or run:

- Container with `privileged: true`, mount of `/var/run/docker.sock` into an application container, image tag `latest`.
- Docker Swarm, Kubernetes, Keepalived, DB replication, secondary DNS (out of scope, PRD §4.2).
- Secrets in code, Compose files, Dockerfiles, `.env` committed to git, logs, docs, PR text, or screenshots. This includes TLS private keys (`*.key`, `*.pem`).
- Publishing `db`, `backend1`/`backend2` (except `127.0.0.1` debug), or NFS (2049) to the lab network.
- Global destructive commands on the shared VM (below).

If a task seems to need any of these, stop and ask the user.

## 8. Shared VM Rules

The VM has **one Docker daemon shared by three people**. Names and host ports are global. Assume anything you did not create belongs to someone else.

- Follow the namespace table in [Service Contract A.9](docs/contracts/service-contract.md#a9-namespace-dan-mode-pengembangan): stub = contract names without host ports; Role C in M1 = `-dev` names; Role B tests = `_test` names and ports `9000-9099`.
- Always pass the project: `docker compose -p tangguh-network|tangguh-stubs|tangguh-data-web ...`. Operate only on the user's own stack.
- **Never run** (unless the user states that the whole team agreed): `docker system prune`, `docker volume prune`, `docker network prune`, `docker image prune -a`, `docker rm -f $(docker ps -aq)`, `docker stop $(docker ps -q)`, `docker compose down -v` on stacks using named volumes, `docker volume rm pgdata|web_content`, `ufw reset|disable`, `iptables -F|-X`, `nft flush ruleset`, `systemctl restart docker`, `systemctl stop nfs-server`, `exportfs -ua`, `reboot`, recursive `chown`/`chmod` on `/srv/web` or `/etc/tangguh`.
- Default access to the VM is **read-only** (`docker ps`, `docker logs`, `docker compose config`, `docker inspect` for non-secret fields). Do not print the contents of `/etc/tangguh/secrets/*` or `/etc/tangguh/tls/*`.
- Prefer running Unit Gates on the user's laptop Docker (OQ-8) when behavior is equivalent. Run Integration Gates on the VM only when the user asks.

## 9. Workflow Rules

- Follow the user's instructions on whether to edit files or only propose changes. **Never commit, push, or open PRs unless asked.**
- Trunk-based: short-lived branches named `<type>/<short-description>` (English, kebab-case).
- Conventional Commits in English: `feat(haproxy): add redispatch on connect failure`.
- Keep changes small and scoped to one task (WB-x). No unrequested refactors.
- Before finishing, run the checks that apply and report what you ran and the results:

| Area | Check |
|---|---|
| Any Compose file | `docker compose -f <file> config -q` (with `--env-file compose/versions.env`) |
| Shell scripts | `shellcheck <file>` |
| Dockerfile | `hadolint docker/web/Dockerfile` |
| HAProxy config | `haproxy -c -f configs/network/haproxy/haproxy.cfg` in the pinned image |
| Bind9 config | `named-checkconf` and `named-checkzone` in the pinned image |
| Docs | `python3 tests/docs/check_links.py` |
| Secrets | `gitleaks detect` when available |

- Behavior checks use the acceptance criteria (AC-x.y.z) named in the task. State which AC you verified and how; state clearly which could not be verified on this machine.

## 10. Documentation Rules

- Update related docs in the same change: architecture.md, ADRs, Service Contract (only via change request), runbooks, component README.
- Add a short entry (Indonesian) to `docs/PROGRESS.md` for the day: done, decisions + reasons, blockers, next.
- Write a new ADR (from `docs/adr/0000-template.md`) for decisions that are hard to reverse, cross roles, or affect security. Never edit an `Accepted` ADR's content; supersede it.
- PRD and Service Contract are frozen after tags `prd-v1.0` and `contracts-v1.0`. Do not edit them except through a change request approved by Role A and all affected roles.
- Never modify `docs/archive/`.
- Label third-party facts as `verified (sumber resmi)`, `verified (sumber pihak ketiga)`, `prior knowledge, unverified`, or `perlu dicek di M0/UG`, with a source link.
- Use existing IDs (F-x.y, US-x.y, AC-x.y.z, NFR-x.y, R-x, OQ-x, UG-x, IG-n, WB-x); do not create duplicates.

## 11. When You Are Unsure

Stop and ask when: a value is not in the contract; a task needs another role's file; a command could affect other people's containers, volumes, or firewall rules; a requirement conflicts with another document; or a result cannot be verified. Report the conflict with file and line references rather than silently choosing.
