# Bab 5. Role C — Data dan Web (Draf)

Status: draf berdasarkan implementasi WB-C1 sampai WB-C4, WB-C7, perbaikan [issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9), validasi CI (`main`), serta uji Docker lokal saat review PR #4 dan PR #5. Angka verifikasi di §5.6 akan dilengkapi dengan hasil Unit Gate C (UG-C) dan IG-5 di VPS kampus beserta tautan berkas bukti di `evidence/`.

## 5.1 Tanggung Jawab

Role C (Data & Web Engineer — Dzikra) membangun dan mendokumentasikan:

- database PostgreSQL dalam container `db` dengan volume persisten `pgdata`, skema `guestbook`, autentikasi `scram-sha-256`, dan hak akses minimal (F-4.1 sampai F-4.3);
- image `tangguh-web` berbasis Apache + PHP varian Debian dengan ekstensi `pdo_pgsql` dan OPcache (F-5.1);
- dua container backend stateless (`backend1`, `backend2`) yang membaca konten dari volume NFS `web_content` secara read-only (F-5.1, pemakaian F-3.2);
- aplikasi PHP demo: panel status backend, file statis `/health`, dan buku tamu PostgreSQL dengan graceful degradation (F-5.2 sampai F-5.4);
- konfigurasi Compose bertahap (`compose.yaml`, `compose.dev.yaml`, `compose.bind.yaml`) agar kerja paralel di satu Docker daemon tidak bertabrakan (A.9, [ADR-0007](../adr/0007-parallel-work-stubs-dev-mode.md));
- runbook operasional [postgres.md](../runbooks/postgres.md) dan [web-app.md](../runbooks/web-app.md) (NFR-5.1).

## 5.2 Database (PostgreSQL)

| Aspek | Implementasi |
|---|---|
| Container & image | `db`, memakai `POSTGRES_IMAGE` seri 17 dari `compose/versions.env` (tanpa tag `latest`), `restart: unless-stopped`, rotasi log `json-file` (`10m`, `3`) |
| Isolasi jaringan | Hanya terhubung ke `tangguh_data` (`internal: true`); tidak mempublikasikan port ke host (AC-4.2.1, BR-7) |
| Persistensi data | Volume `pgdata` (`external: true`, `name: pgdata`) di-mount ke `/var/lib/postgresql/data` sesuai deklarasi `VOLUME` PostgreSQL seri 17 (AC-4.1.3, BR-3) |
| Autentikasi (`pg_hba.conf`) | Tanpa entri `trust`; hanya `local all postgres peer` untuk admin lewat `docker exec -u postgres db` dan `host tangguh tangguh_app 172.30.20.0/24 scram-sha-256` (AC-4.2.3) |
| Inisialisasi | Skrip idempoten di `configs/data-web/postgres/init/`: `01-create-app-user.sh` membuat role `tangguh_app` memakai password dari `/run/secrets/db_password`, lalu `02-schema-and-grants.sql` membuat tabel `guestbook` milik `postgres` |
| Least privilege | Hak `PUBLIC` pada schema `public` dan tabel `guestbook` dicabut; `tangguh_app` hanya mendapat `USAGE` schema, `SELECT` dan `INSERT` pada `guestbook`, serta `USAGE` pada `guestbook_id_seq` (AC-4.1.2) |
| Rahasia | Secret berbasis file `/etc/tangguh/secrets/db_admin_password` dan `/etc/tangguh/secrets/db_password` dipasang ke `/run/secrets/` ([ADR-0005](../adr/0005-secrets-handling.md), BR-9) |

## 5.3 Image Web dan Konfigurasi Apache (`tangguh-web`)

| Aspek | Implementasi |
|---|---|
| Basis image | `ARG PHP_APACHE_IMAGE` varian Debian dari `compose/versions.env` sehingga UID/GID `www-data` adalah `33:33`, selaras dengan kepemilikan export NFS `/srv/web` (A.3, A.5) |
| Tag image | `tangguh-web:${WEB_IMAGE_TAG:-0.1.0}` dengan `WEB_IMAGE_TAG` ter-pin di `compose/versions.env`, tanpa `latest` (AC-5.1.6, BR-8) |
| Ekstensi & build | Memasang `libpq5` + `libpq-dev`, membangun `pdo_pgsql` dan `opcache`, lalu menghapus `libpq-dev`; `docker/web/Dockerfile.dockerignore` membatasi context hanya ke `configs/data-web/apache/` sehingga konten `app/` tidak ikut masuk image (BR-1) |
| Docroot & `/health` | `DocumentRoot /var/www/lab`, `Options -Indexes`, `AllowOverride None`; blok `<Files "health">` menyajikan `/health` sebagai `text/plain` dengan `Cache-Control: no-store` |
| Header `X-Backend` | `PassEnv BACKEND_NAME` dan `Header always set X-Backend "%{BACKEND_NAME}e"` melalui `mod_headers` agar header muncul pada semua respons termasuk `/health` statis (A.5, AC-5.1.1) |
| Log akses | `LogFormat` mencatat `%{X-Forwarded-For}i` dan mengirim `CustomLog`/`ErrorLog` ke `/proc/self/fd/1` dan `/proc/self/fd/2` (`docker logs`, AC-2.1.3) |
| OPcache | `opcache.enable=1`, `opcache.validate_timestamps=1`, `opcache.revalidate_freq=2` agar perubahan konten NFS terlihat ≤ 5 detik (T-3, R-5, [architecture.md §3.2](../architecture.md#32-parameter-operasional)) |

## 5.4 Aplikasi Demo dan Graceful Degradation

| Aspek | Implementasi |
|---|---|
| Berkas di `app/` | `index.php` (halaman status & buku tamu), `health` (teks statis `OK`), dan `VERSION` (`v1`); seluruh isi `app/` disalin ke `/srv/web` pada IG-2 |
| Panel status | Menampilkan `BACKEND_NAME`, hostname container, waktu server, dan isi berkas `VERSION` (AC-5.1.2) |
| Keamanan buku tamu | Validasi nama 1–32 karakter (setelah trim) dan pesan 1–500 karakter (penghitungan UTF-8 tanpa bergantung `mbstring`), query memakai PDO prepared statement (`ATTR_EMULATE_PREPARES=false`), seluruh output di-escape dengan `htmlspecialchars(..., ENT_QUOTES \| ENT_SUBSTITUTE, 'UTF-8')`, serta redirect HTTP `303` ke `GET /` setelah `POST` (AC-5.2.1 sampai AC-5.2.4, NFR-3.4) |
| Stateless & offline | Tanpa session PHP (BR-3) dan tanpa aset CDN eksternal agar berjalan stabil di jaringan lab internal (C-6) |
| Graceful degradation | Koneksi PDO memakai `connect_timeout=2`; jika `db` mati, `GET /` tetap HTTP `200` dengan panel status utuh dan area buku tamu menampilkan "Buku tamu sedang tidak tersedia" (AC-5.2.5), sementara `/health` tetap HTTP `200` karena tidak menyentuh DB (AC-5.1.5, BR-6, [ADR-0006](../adr/0006-health-check-scope.md)) |

## 5.5 Kerja Paralel dan Mode Compose Bertahap

Agar stack Role C tidak bertabrakan dengan stub Role A di satu Docker daemon bersama ([Service Contract A.9](../contracts/service-contract.md#a9-namespace-dan-mode-pengembangan), [ADR-0007](../adr/0007-parallel-work-stubs-dev-mode.md)), definisi layanan dibagi menjadi tiga berkas yang dilepas bertahap dengan project `-p tangguh-data-web`:

1. **M1 (UG-C):** `compose.yaml` + `compose.dev.yaml` + `compose.bind.yaml` — container memakai nama `backend1-dev`/`backend2-dev`, dilepas dari `tangguh_front` lewat `tangguh_front: !reset null`, dan `/var/www/lab` memakai bind mount read-only ke `app/` (`volumes: !override`, `web_content: !reset null`).
2. **IG-2 (Cut-over NFS):** `compose.yaml` + `compose.dev.yaml` — `compose.bind.yaml` dilepas sehingga backend `-dev` membaca volume NFS `web_content` (`ro`, `hard`, `actimeo=1`, alamat `${SRV_IP:?...}` dari `compose/network/site.env`).
3. **IG-3+ (Terintegrasi):** `compose.yaml` saja — `compose.dev.yaml` dilepas setelah stub Role A berhenti sehingga backend memakai nama kontrak `backend1`/`backend2` pada `tangguh_front` dan `tangguh_data` dengan port debug hanya di `127.0.0.1:8081` dan `127.0.0.1:8082`.

## 5.6 Status Verifikasi dan Hasil Uji

| Pemeriksaan / Uji | AC / Target | Status Saat Ini | Catatan / Bukti |
|---|---|---|---|
| Lint Dockerfile, skrip init, secret, tautan, dan 3 kombinasi `docker compose config -q` | AC-5.1.6, NFR-3.3 | Lulus (CI `main`) | `hadolint`, `shellcheck`, `gitleaks`, `check_links.py`, dan `Compose (config)` hijau di CI |
| Init DB, tabel `guestbook`, hak minimal `tangguh_app`, `pg_hba.conf`, dan password salah ditolak | AC-4.1.1, AC-4.1.2, AC-4.2.2, AC-4.2.3 | Lulus (Docker lokal review PR #4) | Diulang di VPS saat UG-C; bukti menyusul di `evidence/` |
| Ketahanan data setelah `docker rm -f db` | AC-4.1.3, NFR-2.5 | Terverifikasi pada reproduksi [issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9) | Diulang di VPS saat UG-C setelah WB-B1 |
| Isolasi port `db` (5432) dan izin `/etc/tangguh/secrets/` untuk `www-data` vs non-`docker` | AC-4.2.1, AC-4.2.4 | Menunggu UG-C di VPS | Diverifikasi setelah WB-B1 selesai di VPS |
| Mode M1 (`-dev` + bind `ro`), header `X-Backend`, `/health`, buku tamu, dan `db` mati | AC-5.1.1–AC-5.1.5, AC-5.2.1–AC-5.2.5 | Lulus simulasi lokal (review PR #5); menunggu UG-C di VPS | Simulasi IG-3 lokal: smoke test 10/10 PASS, failover 100% HTTP 200 (DOWN 5,0 s, UP 2,9 s), `ab -l -n 1000 -c 20` 0 gagal (p95 141 ms) |
| Cut-over NFS (`web_content` `ro`, propagasi ≤ 5 s) dan integrasi penuh | AC-3.1.3, AC-3.2.1, AC-3.2.2, T-3, T-4 | Menunggu IG-2 & IG-5 di VPS | Bukti akan dicatat di `evidence/` |

## 5.7 Masalah dan Penyelesaian

| Masalah | Penyebab | Penyelesaian |
|---|---|---|
| Data PostgreSQL 17 hilang saat `docker rm -f db` ([issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9)) | Revisi PR #4 sempat memindahkan mount ke `pgdata:/var/lib/postgresql`; image PostgreSQL 17 mendeklarasikan `VOLUME /var/lib/postgresql/data` sehingga Docker membuat volume anonim yang menutupi `pgdata` | Mount dikembalikan ke `pgdata:/var/lib/postgresql/data` (PR #14) dan batasan seri 17 dicatat di `compose/data-web/README.md` serta `docs/runbooks/postgres.md` |
| Volume NFS `web_content` sempat mengarah ke IP default lama (`192.168.10.10`) | `compose.yaml` awal memakai fallback `${SRV_IP:-192.168.10.10}` sementara perintah hanya memuat `compose/versions.env` | Diubah menjadi `${SRV_IP:?set SRV_IP (compose/network/site.env)}` (PR #5), seluruh contoh perintah ditambah `--env-file compose/network/site.env`, dan CI `Compose (config)` diperbarui Role A (PR #13) |
| Panjang karakter UTF-8 di aplikasi PHP tanpa ekstensi `mbstring` | Image PHP minimal tidak mengaktifkan `mbstring` secara default | `app/index.php` memakai fungsi `utf8Length()` dengan fallback `preg_match_all('/./us', ...)` agar batas 32/500 karakter tetap selaras dengan `VARCHAR` PostgreSQL |

## 5.8 Keterbatasan

- Container `db` berjalan sebagai satu instance tanpa replikasi (di luar scope satu host, PRD §4.2); kegagalan `db` mematikan fitur buku tamu, meski halaman utama dan `/health` tetap dilayani (BR-6).
- Mount `pgdata:/var/lib/postgresql/data` mengikat `POSTGRES_IMAGE` pada seri PostgreSQL 17; peningkatan ke seri 18+ membutuhkan prosedur `pg_upgrade` dan perubahan titik mount ke `/var/lib/postgresql` lewat change request.
- Backup terjadwal `pg_dump` dengan retensi 7 berkas serta uji restore (WB-C5) dan batas memori/CPU container (WB-C6) termasuk fitur Should v1.1 yang dikerjakan setelah seluruh fitur Must lulus Integration Gate.
