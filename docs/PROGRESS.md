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
- [Role C] WB-C3 (branch `feat/postgres-db-setup`): membuat `configs/data-web/postgres/pg_hba.conf`, skrip init (`01-create-app-user.sh`, `02-schema-and-grants.sql`), definisi service `db` di `compose/data-web/compose.yaml`, dan `compose/data-web/README.md`.
- [Role C] WB-C4 (branch `feat/backend-compose-dev-bind`): melengkapi `compose/data-web/compose.yaml` dengan service `backend1`/`backend2`, jaringan `tangguh_front`, dan volume NFS `web_content`, serta menambahkan override `compose.dev.yaml` dan `compose.bind.yaml`.

**Keputusan + alasan**
- Skrip `01-create-app-user.sh` memakai `psql --set` + `format(... %L)` + `\gexec` dengan `SET password_encryption = 'scram-sha-256'` — aman terhadap karakter khusus pada password secret dan menjamin autentikasi `scram-sha-256` sesuai AC-4.2.3.
- Skrip `02-schema-and-grants.sql` mencabut hak `PUBLIC` pada schema `public` dan tabel `guestbook` lalu hanya memberi `USAGE` schema, `SELECT`/`INSERT` tabel, dan `USAGE` sequence ke `tangguh_app` — memenuhi prinsip least privilege (AC-4.1.2) lintas versi PostgreSQL.
- `compose/data-web/compose.yaml` memetakan volume `pgdata` ke `/var/lib/postgresql/data` dengan asumsi `POSTGRES_IMAGE` di `compose/versions.env` memakai rilis PostgreSQL LTS (14–17); perlu disesuaikan bila Role B memilih versi mayor berbeda.
- `compose.dev.yaml` memakai sintaks mapping jaringan dengan `tangguh_front: !reset null` dan `compose.bind.yaml` memakai `volumes: !override` + `web_content: !reset null` — memastikan mode `-dev` tidak bergabung ke `tangguh_front` dan mode M1 tidak membuat volume NFS yang belum aktif ([ADR-0007](adr/0007-parallel-work-stubs-dev-mode.md)); perilaku tag `!reset`/`!override` diverifikasi di Docker Compose v2 saat UG-C.
- Opsi `addr=` pada volume NFS `web_content` memakai `${SRV_IP:-192.168.10.10}` dan tag image backend memakai `tangguh-web:${WEB_IMAGE_TAG:-0.1.0}` — tidak memakai `latest` (BR-8) dan tetap fleksibel bila `SRV_IP` diperbarui di M0.

**Blocker**
- `compose/versions.env` (WB-B1), jaringan `tangguh_front`/`tangguh_data`, volume `pgdata`, dan direktori `/etc/tangguh/secrets/` belum tersedia di VM/repo — Role B — dibutuhkan untuk validasi `docker compose config -q` dan uji runtime AC-4.1.x, AC-4.2.x, AC-5.1.x, dan AC-5.2.x pada gate UG-C.

**Berikutnya**
- [Role C] Review, commit, dan buka PR WB-C4; jalankan gate UG-C setelah PR WB-C1 sampai WB-C4 dan M0 selesai; lanjut ke WB-C7 (runbook `postgres.md` dan `web-app.md`).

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
