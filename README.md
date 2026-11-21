# Tangguh

Platform web hosting berketersediaan tinggi berbasis container, dengan load balancing dan penyimpanan terpusat pada satu Ubuntu Server. Jika satu server web berhenti, situs tetap melayani pengunjung.

Proyek semester mata kuliah Administrasi dan Manajemen Jaringan (tim 3 orang). Seluruh sistem berjalan di satu VM Ubuntu Server dan dibangun ulang dengan Docker Compose.

- **Akses:** `http://www.tangguh.internal` (jaringan lab; DNS dilayani Bind9 di VM).
- **Status:** PRD 1.2-rc, menuju freeze `prd-v1.0` dan `contracts-v1.0` di M0. Belum ada kode; struktur dan dokumen dasar sudah siap.

## Arsitektur Singkat

| Bagian | Teknologi | Dijalankan sebagai | Pemilik |
|---|---|---|---|
| DNS internal `tangguh.internal` | Bind9 | Container `dns` | Role A |
| Load balancer, health check, statistik | HAProxy | Container `haproxy` | Role A |
| Web backend (2 instance) | Apache + PHP | Container `backend1`, `backend2` | Role C |
| Database | PostgreSQL | Container `db` | Role C |
| Konten bersama | NFS Server | Native di host, volume NFS (read-only) | Role B |
| Host, firewall, boot, inventaris | Docker Engine + Compose, UFW, `DOCKER-USER` | Host | Role B |

Detail ada di [docs/architecture.md](docs/architecture.md). Satu host berarti kegagalan host berada di luar scope; yang dijaga adalah ketersediaan di tingkat layanan ([PRD §4.2](docs/PRD-tangguh.md#42-non-goals--wont)).

## Dokumentasi

| Dokumen | Isi |
|---|---|
| [docs/PRD-tangguh.md](docs/PRD-tangguh.md) | Product Requirements Document (apa dan kenapa) |
| [docs/contracts/service-contract.md](docs/contracts/service-contract.md) | Kontrak antarmuka antar-role: alamat, jaringan, port, path, skema, izin |
| [docs/architecture.md](docs/architecture.md) | Desain teknis, angka kunci, alur, keamanan, mode Compose |
| [docs/work-breakdown.md](docs/work-breakdown.md) | Tugas per role dengan AC, file, dan gate; template perintah untuk AI agent |
| [docs/adr/](docs/adr/README.md) | Architecture Decision Records |
| [docs/runbooks/](docs/runbooks/README.md) | Langkah operasional (bootstrap host, per layanan) |
| [docs/PROGRESS.md](docs/PROGRESS.md) | Log harian proyek |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Aturan kerja tim, termasuk aturan VM bersama |
| [AGENTS.md](AGENTS.md) | Aturan untuk AI agent |

## Struktur Repo

```text
docs/              PRD, arsitektur, kontrak, ADR, runbook, PROGRESS, arsip
compose/           network/ (A), stubs/ (A), data-web/ (C), versions.env (B)
configs/           network/ (A), platform/ (B), data-web/ (C)
docker/web/        Dockerfile image tangguh-web (C)
app/               aplikasi PHP demo, menjadi akar /srv/web (C)
scripts/           bootstrap-host.sh (B)
tests/             smoke test, uji failover dan beban, pemeriksa tautan dokumen (A)
tools/             inventory.sh (B), stubs/ (A)
evidence/          keluaran inventaris dan bukti uji (tanpa rahasia)
.github/           CI, template PR dan issue, CODEOWNERS
```

Folder komponen punya `README.md` berisi pemilik, isi, dan gate-nya. Pohon lengkap ada di [Service Contract A.8](docs/contracts/service-contract.md#a8-konvensi).

## Role dan Titik Mulai

| Role | Tanggung jawab | Mulai dari |
|---|---|---|
| **A — Network & Traffic Engineer** | Bind9, HAProxy, stub, smoke test, uji failover dan beban, pemimpin integrasi, PRD, laporan | WB-A1 lalu WB-A2 sampai WB-A7 |
| **B — Platform & Storage Engineer** | Bootstrap host, NFS, UFW dan `DOCKER-USER`, boot order, backup konten, inventaris | WB-B1 ([runbook](docs/runbooks/bootstrap-host.md)) lalu WB-B2 sampai WB-B6 |
| **C — Data & Web Engineer** | PostgreSQL, image `tangguh-web`, dua backend, aplikasi PHP | WB-C1 sampai WB-C4 |

Setiap role bekerja terhadap kontrak dan stub, sehingga tidak ada yang menunggu role lain kecuali pada bootstrap host (M0) dan Integration Gate (M2).

## Mulai Berkontribusi

1. Baca [docs/PROGRESS.md](docs/PROGRESS.md), [CONTRIBUTING.md](CONTRIBUTING.md), dan [aturan VM bersama](CONTRIBUTING.md#6-aturan-vm-bersama).
2. Ambil tugas dari [docs/work-breakdown.md](docs/work-breakdown.md) sesuai role-mu.
3. Kerjakan di branch pendek (`feat/...`, `fix/...`), buka PR dengan template, minta 1 reviewer.
4. Periksa tautan dokumen sebelum PR: `python3 tests/docs/check_links.py`.

### Dengan AI Agent

Berikan agent [AGENTS.md](AGENTS.md) dan satu tugas WB-x dengan template di [work-breakdown §7](docs/work-breakdown.md#7-template-perintah-untuk-ai-agent). Agent hanya mengubah file milik role-mu dan tidak menjalankan perintah destruktif di VM bersama. Kamu tetap bertanggung jawab atas isi PR.

## Keamanan

Rahasia (password database, kredensial statistik, kunci TLS) berada di `/etc/tangguh/` di VM, **tidak pernah** di repository. CI menjalankan gitleaks pada setiap PR. Jika rahasia sempat ter-push, rotasi segera ([CONTRIBUTING §5](CONTRIBUTING.md#5-ci-wajib-lulus)).
