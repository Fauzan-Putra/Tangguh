# Panduan Kontribusi

> Nama produk: **Tangguh** (ditetapkan 20 Nov 2026). Identifier teknis diturunkan dari `project_name` (`tangguh`).

Dokumen ini berisi aturan kerja tim. Tujuannya agar 3 orang bisa bekerja paralel tanpa saling menunggu (non-blocking) di **satu VM dan satu Docker daemon bersama**, dan agar semua perubahan bisa diaudit. Jika memakai AI agent, agent wajib mengikuti [AGENTS.md](AGENTS.md), yang isinya sejalan dengan dokumen ini.

## 1. Prinsip

1. **Contract-first.** [Service Contract](docs/contracts/service-contract.md) di-freeze di M0 (tag `contracts-v1.0`). Setiap role bekerja terhadap kontrak dan stub, bukan terhadap pekerjaan role lain.
2. **Semuanya sebagai kode.** Setiap layanan didefinisikan di Compose, konfigurasi, atau skrip dalam repository. Perubahan manual di VM yang tidak tercatat di repository atau runbook dilarang; jika terpaksa saat insiden, catat di [docs/PROGRESS.md](docs/PROGRESS.md) dan samakan ke repository di hari yang sama.
3. **Setiap role memiliki area sendiri** (lihat [PRD §11.4](docs/PRD-tangguh.md#114-batas-kepemilikan)). Tidak ada file yang diedit dua role.
4. **Semua bisa diaudit:** setiap perubahan lewat PR, setiap keputusan besar punya ADR, setiap hari kerja punya entri di [docs/PROGRESS.md](docs/PROGRESS.md).
5. **Docker daemon dipakai bersama.** Aturan [§6](#6-aturan-vm-bersama) berlaku untuk manusia dan AI agent.
6. **Aman secara default.** Tidak ada rahasia di repository; hanya port yang diperlukan yang dipublikasikan.

## 2. Aturan Bahasa

| Apa | Bahasa | Contoh |
|---|---|---|
| Dokumentasi (`docs/`, README, CONTRIBUTING, isi template PR dan issue, isi ADR) | **Bahasa Indonesia** sederhana | "HAProxy menandai backend DOWN setelah 3 health check gagal." |
| Istilah teknis yang umum dalam bahasa Inggris | Tetap bahasa Inggris | deploy, rollback, failover, health check, restart policy |
| Identifier: nama container, jaringan, volume, variabel, file kode dan konfigurasi, nama branch, tag | **Bahasa Inggris** | `backend1`, `tangguh_front`, `feat/haproxy-health-check` |
| Commit message | **Bahasa Inggris** (Conventional Commits) | `feat(haproxy): add redispatch on connect failure` |
| Komentar di kode dan konfigurasi | Bahasa Inggris | `# Keep nx hold short so recreated containers are picked up quickly` |
| Nama file dokumen | Bahasa Inggris, kebab-case | `0006-health-check-scope.md` |
| AGENTS.md | Bahasa Inggris (boleh), tetapi wajib menyebut aturan bahasa ini | — |

## 3. Alur Git

- **Trunk-based development.** Branch utama: `main`. Branch fitur berumur pendek (target ≤ 1 hari, maksimal 2 hari).
- Nama branch: `<type>/<short-description>` dalam bahasa Inggris, kebab-case. Contoh: `feat/nfs-export-spec`, `fix/haproxy-init-addr`, `docs/adr-0008-backup-schedule`, `chore/ci-shellcheck`.
- Rebase atau merge `main` ke branch sesering mungkin agar konflik kecil.
- Merge ke `main` lewat **squash merge**; judul squash mengikuti Conventional Commits.
- Dilarang: push langsung ke `main`, force push ke `main`, menonaktifkan hook atau check CI.

### 3.1 Conventional Commits

Format: `<type>(<scope>): <description>`

| Type | Kapan |
|---|---|
| `feat` | Fitur baru |
| `fix` | Perbaikan bug |
| `docs` | Hanya dokumentasi |
| `refactor` | Perubahan tanpa mengubah perilaku |
| `test` | Menambah/mengubah test atau skrip uji |
| `ci` | Workflow CI |
| `chore` | Tooling, pin versi image, hal kecil lain |
| `perf` | Peningkatan performa |

Scope yang disarankan: `dns`, `haproxy`, `nfs`, `db`, `web`, `app`, `platform`, `firewall`, `compose`, `stubs`, `tests`, `tools`, `docs`, `contracts`, `ci`.

Breaking change: tambahkan `!` (misalnya `feat(contracts)!: rename tangguh_front`) dan jelaskan di body. Breaking change pada contract setelah freeze butuh approval khusus ([§7](#7-aturan-contract)).

## 4. Pull Request

- Setiap perubahan ke `main` lewat PR dengan [template PR](.github/pull_request_template.md): **apa**, **kenapa**, **cara test**, dan checklist dokumentasi.
- Minimal **1 reviewer** yang approve. Untuk perubahan di file milik role lain, reviewer harus dari role pemiliknya.
- PR kecil dan fokus (target < 400 baris diff).
- CI wajib lulus sebelum merge ([§5](#5-ci-wajib-lulus)).
- PR yang mengubah stack Compose atau konfigurasi layanan wajib menyebut **gate** yang dijalankan (UG-A/B/C atau IG-n) dan melampirkan keluaran ringkas (mis. hasil `docker compose config`, `named-checkconf`, `haproxy -c`, atau `smoke-test.sh`).
- Tidak ada rahasia, tangkapan layar berisi kredensial, atau keluaran `docker inspect` mentah di deskripsi PR.

### 4.1 CODEOWNERS

File `.github/CODEOWNERS` sudah diisi sesuai penugasan role (OQ-5, 7 Des 2026): A = `@Fauzan-Putra`, B = `@Rejica`, C = `@jikra911`. GitHub otomatis meminta review dari pemilik path yang diubah. Pemetaan:

| Path | Pemilik (role) |
|---|---|
| `docs/PRD-tangguh.md`, `docs/adr/`, `docs/architecture.md`, `docs/work-breakdown.md`, `CONTRIBUTING.md`, `AGENTS.md`, `.github/` | Role A |
| `docs/contracts/` | Role A, dengan persetujuan Role B dan C untuk perubahan |
| `compose/network/`, `compose/stubs/`, `configs/network/`, `tools/stubs/`, `tests/` | Role A |
| `compose/versions.env`, `scripts/`, `configs/platform/`, `tools/inventory.sh` | Role B |
| `compose/data-web/`, `docker/web/`, `configs/data-web/`, `app/` | Role C |
| `docs/runbooks/<layanan>.md` | Role pemilik layanan |

## 5. CI (Wajib Lulus)

Workflow [ci.yml](.github/workflows/ci.yml) menjalankan job di bawah; job agregat `ci-ok` dijadikan status check wajib di branch protection.

| Check | Untuk | Tool |
|---|---|---|
| Secret scanning | Seluruh repo | `gitleaks` |
| Validasi Compose | `compose/**/*.yaml` | `docker compose config -q` (variabel dari `compose/versions.env` dan `compose/network/site.env`) |
| Lint shell | `scripts/`, `tools/`, `tests/` | `shellcheck` |
| Lint Dockerfile | `docker/web/Dockerfile` | `hadolint` |
| Konfigurasi HAProxy | `configs/network/haproxy/haproxy.cfg` | `haproxy -c` di container pinned |
| Konfigurasi Bind9 | `configs/network/bind/` | `named-checkconf`, `named-checkzone` di container pinned |
| Tautan dokumen | `*.md` | `tests/docs/check_links.py` (berkas dan anchor internal) |

Langkah yang berkas targetnya belum ada dilewati otomatis. Repo ini **public** (sejak 1 Des 2026, agar branch protection tersedia); siapa pun dapat membaca seluruh riwayat commit. Jika gitleaks atau secret scanning GitHub menemukan secret, PR tidak boleh di-merge. Jika secret sudah sempat ter-push, **rotasi secret itu segera** (menghapus commit saja tidak cukup) lalu catat di PROGRESS.md.

Pemeriksaan yang butuh VM (uji AC, failover, reboot) dijalankan manual dan hasilnya dilampirkan di PR atau `evidence/`.

## 6. Aturan VM Bersama

Tiga role memakai satu VM dan satu Docker daemon. Nama container, jaringan, volume, dan port host bersifat global. Aturan ini berlaku untuk manusia dan AI agent.

**Namespace.** Ikuti tabel di [Service Contract A.9](docs/contracts/service-contract.md#a9-namespace-dan-mode-pengembangan): stub memakai nama kontrak tanpa port host; Role C memakai `-dev` selama M1 sampai IG-2; Role B memakai `_test` dan port `9000-9099`. Nama kontrak hanya dipakai satu pemakai pada satu waktu.

**Selalu sebut project.** Setiap perintah Compose memakai `-p tangguh-network`, `-p tangguh-stubs`, atau `-p tangguh-data-web` yang sesuai dengan role-mu, dan hanya menyentuh stack-mu.

**Working tree.** Setiap anggota memakai working tree sendiri. Jangan mengedit file di working tree anggota lain; perubahan masuk lewat git.

**Akun VPS bersama.** VPS kampus hanya menyediakan satu akun, `a2-6`, yang dipakai ketiga anggota. Aturan tambahannya:

- Satu clone per role di home `a2-6`: `~/tangguh-a` (Role A), `~/tangguh-b` (Role B), `~/tangguh-c` (Role C). Hanya jalankan stack milikmu dari clone milikmu.
- Kode dan konfigurasi diubah di laptop, lewat PR. Clone di VPS hanya `git pull` (branch `main` atau branch PR yang sedang diuji), tidak di-commit atau di-push dari VPS.
- Rahasia jangan diketik di baris perintah (riwayat shell `a2-6` dipakai bersama). Masukkan nilai lewat berkas atau prompt, atau awali perintah dengan spasi bila `HISTCONTROL=ignorespace`.
- Password `sudo` hanya dipegang anggota, tidak diberikan ke AI agent. Perintah `sudo` dijalankan anggota sendiri.
- Sebelum menjalankan perintah yang memengaruhi seluruh VPS (lihat tabel di bawah dan jendela uji global), umumkan di grup dan pastikan tidak ada anggota lain yang sedang menguji.

**Dilarang** tanpa persetujuan tertulis seluruh tim (grup chat) dan catatan di PROGRESS.md:

| Perintah | Alasan |
|---|---|
| `docker system prune`, `docker volume prune`, `docker network prune`, `docker image prune -a` | Menghapus sumber daya role lain |
| `docker rm -f $(docker ps -aq)`, `docker stop $(docker ps -q)` | Menghentikan container role lain |
| `docker compose down -v` pada stack yang memakai volume bernama, `docker volume rm pgdata`, `docker volume rm web_content` | Menghapus data PostgreSQL atau konfigurasi volume |
| `ufw reset`, `ufw disable`, `iptables -F`, `iptables -X`, `nft flush ruleset` | Menghapus aturan firewall dan aturan Docker. Pengecualian: `configs/platform/docker-user.sh` (Role B) boleh membuat, mengisi ulang, dan menghapus chain miliknya sendiri `TANGGUH-DOCKER-USER` beserta satu jump ke chain itu. `DOCKER-USER` sendiri tidak di-flush |
| `systemctl restart docker`, `systemctl stop nfs-server`, `exportfs -ua`, `reboot` | Memengaruhi semua container dan semua role |
| `chown -R` atau `chmod -R` pada `/srv/web` atau `/etc/tangguh` | Merusak kontrak izin |
| Mengubah atau menampilkan isi `/etc/tangguh/secrets/*` di terminal bersama atau tangkapan layar | Kebocoran rahasia |

**Jendela uji global.** Pengujian yang memengaruhi semua role (reboot, restart Docker, matikan NFS, uji failover seluruh stack) hanya dijalankan Role B atau pemimpin IG, diumumkan di grup minimal 10 menit sebelumnya, dan dicatat di PROGRESS.md.

**Lainnya.** Jangan mempublikasikan port di luar rentang kontrak; gunakan `127.0.0.1` untuk akses debug; hentikan container uji milikmu setelah selesai.

## 7. Aturan Contract

- [Service Contract](docs/contracts/service-contract.md) adalah sumber kebenaran antarmuka antar-role. Kode dan konfigurasi mengikuti kontrak, bukan sebaliknya.
- Setelah tag `contracts-v1.0`, perubahan kontrak lewat change request: PR yang menggunakan template **change request**, di-approve Role A **dan semua role pemakai antarmuka**, dengan ADR baru jika keputusannya sulit dibatalkan. Tag berikutnya: `contracts-v1.1`, dan seterusnya.
- Selama change request belum di-merge, semua role tetap memakai versi lama (P-7).
- Nama jaringan, volume, dan container wajib ditulis eksplisit dengan `name:` agar identik dengan kontrak.
- Variabel `SRV_IP`, `SUBNET`, `CLIENT_IP` tidak di-hardcode di skrip yang dibagikan; baca dari satu berkas konfigurasi atau argumen.

## 8. Aturan Dokumentasi

### 8.1 Tiga Level Dokumentasi

| Level | Kapan | Di mana | Isi |
|---|---|---|---|
| Per PR | Setiap PR | Deskripsi PR (template) | Apa, kenapa, cara test, gate, dokumen yang diperbarui |
| Per keputusan | Setiap keputusan arsitektur yang sulit dibatalkan, lintas role, atau berdampak keamanan | `docs/adr/NNNN-*.md` | Konteks, keputusan, alternatif, konsekuensi, verifikasi ([cara menulis](docs/adr/README.md)) |
| Per hari | Setiap hari kerja | `docs/PROGRESS.md` | Selesai, keputusan + alasan, blocker, berikutnya |

### 8.2 Letak Dokumen

| Jenis | Lokasi | Pemilik |
|---|---|---|
| Kebutuhan produk (apa & kenapa, stabil) | `docs/PRD-tangguh.md` | Role A |
| Desain teknis (bagaimana, boleh berubah) | `docs/architecture.md` | Role A + semua role |
| Antarmuka antar-role | `docs/contracts/service-contract.md` | Role A, disetujui B dan C |
| Pembagian kerja | `docs/work-breakdown.md` | Role A |
| Keputusan arsitektur | `docs/adr/` | Role terkait |
| Langkah operasional manual | `docs/runbooks/` | Role terkait |
| Log harian | `docs/PROGRESS.md` | Semua |
| Cara menjalankan komponen | `README.md` di folder komponen | Pemilik komponen |
| Bukti uji dan inventaris | `evidence/` | Role penghasil bukti |
| Arsip (read-only) | `docs/archive/` | — |

### 8.3 Cara Menulis

- Bahasa Indonesia sederhana, kalimat pendek, satu ide per kalimat. Istilah teknis tetap bahasa Inggris.
- Tulis angka yang spesifik (detik, persen, port), bukan kata seperti "cepat" atau "banyak".
- Pakai ID yang sudah ada: fitur `F-x.y`, user story `US-x.y`, AC `AC-x.y.z`, NFR `NFR-x.y`, risiko `R-x`, open question `OQ-x`, gate `UG-x`/`IG-n`, tugas `WB-x`. Jangan membuat ID baru untuk hal yang sudah punya ID.
- Angka teknis (interval, timeout, retensi, batas) hanya didefinisikan di [architecture.md §3](docs/architecture.md#3-angka-kunci-single-source-of-truth). Dokumen lain mereferensikannya. Jika angka berubah, ubah di sana dulu, lalu sinkronkan dokumen lain di PR yang sama.
- Klaim fakta tentang produk pihak ketiga diberi label: `verified (sumber resmi)`, `verified (sumber pihak ketiga)`, `prior knowledge, unverified`, atau `perlu dicek di M0/UG`, dengan link sumber.
- Versi image tidak ditulis di dokumen; tulis di `compose/versions.env`.
- Diagram memakai Mermaid di dalam Markdown.
- Nama produk hanya ditulis di sedikit tempat; identifier teknis memakai `project_name`.

### 8.4 Menjaga Dokumen Tetap Sinkron

- PR yang mengubah perilaku, kontrak, atau konfigurasi layanan **wajib** memperbarui dokumen terkait di PR yang sama.
- PRD setelah freeze (`prd-v1.0`) hanya berubah lewat change request: PR + ADR baru bila perlu, approve Role A dan pemilik role terdampak, catat di Changelog PRD, buat tag baru (`prd-v1.1`, dst.).
- ADR yang sudah `Accepted` tidak diedit; buat ADR baru yang men-supersede.
- `docs/archive/` tidak boleh diubah.

## 9. Definition of Done

Sebuah item (fitur, perbaikan, atau perubahan konfigurasi) dianggap selesai jika:

- [ ] Semua acceptance criteria (Given/When/Then) terkait di PRD lulus, dan cara test-nya tertulis di PR.
- [ ] Mengikuti Service Contract; jika kontrak perlu berubah, sudah lewat proses [§7](#7-aturan-contract).
- [ ] Unit Gate role terkait lulus (UG-A/B/C) atau, untuk integrasi, Integration Gate (IG-n) lulus.
- [ ] Konfigurasi ada di repository dan dapat dibangun ulang dari awal (tanpa langkah manual yang tidak tertulis).
- [ ] Tidak ada rahasia di kode, image, log, atau dokumen; tidak ada container `privileged`, tidak ada mount `docker.sock`, tidak ada tag `latest`.
- [ ] Port yang dipublikasikan sesuai Service Contract A.1 dan A.7.
- [ ] Runbook layanan di `docs/runbooks/` diperbarui bila langkah operasional berubah.
- [ ] Dokumen terkait diperbarui (architecture.md, ADR, kontrak, README komponen).
- [ ] Entri PROGRESS.md hari itu mencatat item ini.
- [ ] PR di-review dan di-approve minimal 1 orang, lalu di-merge ke `main`.
- [ ] Bukti (keluaran uji) tersimpan di PR atau `evidence/` bila item itu ikut diaudit di laporan.

## 10. Bekerja dengan AI Agent

- AI agent bekerja **atas nama satu anggota** dan mengikuti [AGENTS.md](AGENTS.md). Anggota bertanggung jawab penuh atas apa yang dikirim ke PR: baca dan pahami setiap perubahan sebelum commit.
- Beri agent tugas yang kecil dan terbatas pada satu role, sebut ID tugas ([work-breakdown.md](docs/work-breakdown.md)), gate yang harus lulus, dan file yang boleh diubah.
- Jangan menempelkan rahasia, isi `/etc/tangguh/`, atau keluaran `docker inspect` mentah ke prompt.
- AI agent berjalan di laptop anggota. Akses ke VM hanya jika pemilik role mengizinkan, dan secara default hanya perintah baca (`docker ps`, `docker logs`, `docker compose config`) dan perintah dengan `-p` project milik role itu. Aturan [§6](#6-aturan-vm-bersama) tetap berlaku.
- Agent tidak melakukan commit, push, atau membuka PR kecuali diminta.
- Tandai di PR jika sebagian besar perubahan dibuat agent (kotak centang di template PR).

## 11. Pengaturan Repository (Sekali, oleh Pemilik Repository)

Setelah repository GitHub dibuat dan role di-assign (M0):

- [x] Visibilitas **public** (1 Des 2026). Ketiga anggota sudah menjadi collaborator.
- [x] Branch protection untuk `main`: wajib PR, minimal 1 approval, approval lama gugur saat ada commit baru, wajib status check `ci-ok` (job agregat workflow CI) lulus, wajib branch up to date, wajib semua percakapan review diselesaikan, tolak force push dan penghapusan branch. Aturan juga berlaku untuk admin, jadi pemilik repository tidak dapat meng-approve atau merge PR-nya sendiri tanpa reviewer lain.
- [x] Opsi "Require review from Code Owners" **dimatikan** (7 Des 2026). GitHub tidak menghitung penulis PR sebagai code owner, sehingga PR yang hanya mengubah path milik penulisnya akan terkunci. CODEOWNERS tetap aktif untuk meminta review otomatis dari pemilik path; aturan [§4](#4-pull-request) "perubahan di file role lain di-review pemiliknya" dijalankan lewat permintaan review itu.
- [x] Hanya izinkan **squash merge**; "Automatically delete head branches" aktif.
- [x] **Secret scanning** dan **push protection** aktif.
- [x] `.github/CODEOWNERS` diisi username GitHub anggota (PR #10).
- [ ] Label: `role-a`, `role-b`, `role-c`, `contract`, `blocker`, `ai-assisted`.
- [ ] Setelah M0: buat tag `prd-v1.0` dan `contracts-v1.0`, ubah status ADR menjadi `Accepted`.
- [ ] Setelah M5: tag `v1.0.0`.
