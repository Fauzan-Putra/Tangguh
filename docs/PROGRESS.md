# PROGRESS — Log Harian Proyek

Dokumen hidup (living doc). Setiap hari kerja, setiap anggota yang mengerjakan sesuatu menambah poin di entri hari itu. Entri terbaru di **atas**. Satu entri per hari; jika sudah ada, tambahkan poin ke entri yang sama.

Aturan:
- Tulis singkat: poin-poin, bukan paragraf panjang.
- Setiap keputusan harus punya alasan. Keputusan besar juga dibuat ADR dan di-link di sini.
- Blocker ditulis dengan pemilik dan apa yang dibutuhkan untuk lepas dari blocker.
- Pengujian yang memengaruhi semua role (reboot, restart Docker, matikan NFS) dicatat di sini dengan waktu mulai dan selesai ([CONTRIBUTING §6](../CONTRIBUTING.md#6-aturan-vm-bersama)).
- Jangan menulis secret, password, atau token di sini.

## Template Entri

```markdown
## YYYY-MM-DD (Hari)

**Selesai**
- [Role] Apa yang selesai (link PR/commit, ID tugas WB-x, AC yang lulus)

**Keputusan + alasan**
- Keputusan — alasan (link ADR jika ada)

**Blocker**
- Blocker — pemilik — yang dibutuhkan

**Berikutnya**
- [Role] Rencana kerja berikutnya

**Jendela uji global** (jika ada)
- Waktu, jenis uji, role yang menjalankan
```

## 2026-12-03 (Kamis)

**Selesai**
- [Role C] WB-C1 (branch `feat/web-dockerfile-apache-config`): membuat `docker/web/Dockerfile`, `docker/web/Dockerfile.dockerignore`, konfigurasi Apache (`configs/data-web/apache/tangguh.conf`), dan OPcache (`configs/data-web/apache/opcache.ini`), serta memperbarui `docker/web/README.md`.

**Keputusan + alasan**
- Basis image `Dockerfile` memakai `ARG PHP_APACHE_IMAGE` ber-default tag Debian ter-pin sementara — `compose/versions.env` dari WB-B1 belum ada, namun nilai dapat langsung di-override oleh Compose setelah M0 selesai.
- Build context dibatasi lewat `docker/web/Dockerfile.dockerignore` hanya ke `configs/data-web/apache/` — menjamin konten `app/` tidak ikut masuk image (BR-1) dan mencegah kebocoran file lain.

**Blocker**
- `compose/versions.env` (WB-B1) belum tersedia di `main` — Role B — dibutuhkan sebelum validasi Compose final dan penyesuaian tag `PHP_APACHE_IMAGE`.
- Verifikasi `hadolint`, `gitleaks`, dan `docker build` (AC-5.1.6) belum bisa dijalankan di laptop lokal karena Docker/hadolint/gitleaks belum terpasang — Role C — akan diverifikasi lewat CI PR dan uji runtime di VM bersama.

**Berikutnya**
- [Role C] Review, commit, dan buka PR WB-C1; lanjut ke WB-C2 (aplikasi PHP di `app/`).

## 2026-11-20 (Jumat)

**Selesai**
- [Role A] PRD ditinjau menyeluruh dan naik ke 1.2-rc; nama produk ditetapkan **Tangguh** (sebelumnya nama kerja LoadLab). Rincian perubahan di [Changelog PRD](PRD-tangguh.md#19-changelog).
- [Role A] Service Contract dipindah dari Lampiran A PRD ke [docs/contracts/service-contract.md](contracts/service-contract.md) dengan perbaikan cacat desain (lihat Changelog).
- [Role A] Struktur repository dibuat: README, CONTRIBUTING, AGENTS, template PR dan issue, CI, [architecture.md](architecture.md), [ADR 0001–0007](adr/README.md), [work-breakdown.md](work-breakdown.md), runbook bootstrap host.

**Keputusan + alasan**
- Service Contract dipisah dari PRD — perubahan antarmuka punya tag dan jalur persetujuan sendiri (`contracts-v1.0`), PRD tetap berisi hal stabil.
- Mode pengembangan `-dev` untuk Role C dan stub tanpa port host — tiga role memakai satu Docker daemon sehingga nama kontrak tidak boleh dipakai dua stack sekaligus ([ADR-0007](adr/0007-parallel-work-stubs-dev-mode.md)).
- Port 443 dimasukkan ke daftar port yang boleh dipublikasikan untuk F-2.7 (v1.1) — draf 1.1 mewajibkan HTTPS tetapi melarang port 443 ([ADR-0004](adr/0004-network-segmentation-firewall.md)).

**Blocker**
- Nilai variabel A.1 (`SRV_IP`, `SUBNET`, `CLIENT_IP`) dan spesifikasi VM belum dikonfirmasi — tim — OQ-2 dijawab sebelum M0.
- Repository GitHub belum dibuat — pemilik repository — buat repo private, atur branch protection ([CONTRIBUTING §11](../CONTRIBUTING.md#11-pengaturan-repository-sekali-oleh-pemilik-repository)).

**Berikutnya**
- [Tim] Jawab OQ-1 sampai OQ-5, OQ-7, OQ-8; assign role; isi `.github/CODEOWNERS`.
- [Role A] WB-A1: konfirmasi variabel A.1, tag `prd-v1.0` dan `contracts-v1.0`, ubah status ADR menjadi `Accepted`.
- [Role B] WB-B1: bootstrap host ([runbook](runbooks/bootstrap-host.md)).
