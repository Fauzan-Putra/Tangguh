# Bab 5. Role C — Data dan Web

Status: diperbarui 10 Desember 2026 dengan hasil UG-C, IG-2, dan IG-3 di VPS kampus. Bukti mentah: [ig2-ig3-vps-20261210/summary.txt](../../evidence/ig2-ig3-vps-20261210/summary.txt), [failover-20261210-060909.txt](../../evidence/ig2-ig3-vps-20261210/failover-20261210-060909.txt), dan [load-20261210-061855.txt](../../evidence/ig2-ig3-vps-20261210/load-20261210-061855.txt).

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
2. **IG-2 (Cut-over NFS):** `compose.yaml` + `compose.dev.yaml` — `compose.bind.yaml` dilepas sehingga backend `-dev` membaca volume NFS `web_content` (`ro`, `hard`, `actimeo=1`, alamat `${SRV_IP:?...}` dari `compose/network/site.env`). Di VPS kampus (10 Des), karena NFS sudah siap lebih dulu, UG-C dan IG-2 dijalankan langsung pada mode ini tanpa mengurangi cakupan uji.
3. **IG-3+ (Terintegrasi):** `compose.yaml` saja — `compose.dev.yaml` dilepas setelah stub Role A berhenti sehingga backend memakai nama kontrak `backend1`/`backend2` pada `tangguh_front` dan `tangguh_data` dengan port debug hanya di `127.0.0.1:8081` dan `127.0.0.1:8082`.

## 5.6 Hasil Uji (VPS Kampus — UG-C, IG-2, dan IG-3)

Lingkungan: VPS kampus `a2-6` (`10.33.109.83`), Ubuntu 24.04.5 LTS, 2 core, 7,8 GiB RAM, Docker 29.10.1, working tree `~/tangguh-c`, image mengikuti `compose/versions.env`. Pengujian dilaksanakan pada 10 Desember 2026 (12:39–13:19 WIB) dari host VPS.

### 5.6.1 Unit Gate C dan IG-2 (Backend `-dev` + Volume NFS `web_content`)

| Pemeriksaan / Uji | AC / Target | Hasil | Bukti |
|---|---|---|---|
| Validasi statis & CI (`hadolint`, `shellcheck`, `gitleaks`, `check_links.py`, 3 kombinasi `docker compose config -q`) | AC-5.1.6, NFR-3.3 | **Lulus (CI `main`)** | Workflow CI hijau |
| Status container, `/health`, dan header `X-Backend` (`127.0.0.1:8081` & `:8082`) | AC-5.1.1, AC-5.1.4 | **Lulus (VPS)** — keduanya `HTTP/1.1 200 OK` dengan `X-Backend: backend-1` dan `backend-2` | `ig2-ig3-vps-20261210/summary.txt` |
| Volume NFS `web_content` dan akses read-only | AC-3.1.3, AC-3.2.2 | **Lulus (VPS)** — `type=nfs`, `addr=10.33.109.83,nfsvers=4,ro,hard,actimeo=1`, `device=:/srv/web`; `touch /var/www/lab/x` ditolak (`Read-only file system`) | idem |
| Propagasi konten `/srv/web` → kedua backend | AC-3.2.1, T-3 | **Lulus (VPS)** — `0,0 s` (smoke test) dan `≤ 3 s` (uji manual berkas `.probe`), di bawah target ≤ 5 s | idem |
| Buku tamu lintas backend (`POST` ke `backend1-dev`, baca di `backend2-dev`) | AC-5.2.1, AC-5.2.4, T-4 | **Lulus (VPS)** — respons `303` ke `/`, entri `halo-dari-ig2` tampil di `backend2-dev` | idem |
| Ketahanan data `db` setelah `docker rm -f db` dan `up -d db` | AC-4.1.3, NFR-2.5 | **Lulus (VPS)** — entri `halo-dari-ig2` tetap ada di `pgdata` (membuktikan perbaikan [issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9)) | idem |
| Graceful degradation saat `db` dihentikan | AC-5.1.5, AC-5.2.5, NFR-2.3 | **Lulus (VPS)** — `GET /` tetap HTTP `200` dengan pesan "Buku tamu sedang tidak tersedia", `/health` tetap HTTP `200` | idem |
| Isolasi port `db` (5432 tidak dipublikasikan) | AC-4.2.1, BR-7 | **Lulus (VPS)** — `docker port db` kosong dan `ss -ltn \| grep -c ':5432'` = `0` | idem |
| Init DB, tabel `guestbook`, hak minimal `tangguh_app`, `pg_hba.conf`, dan password salah ditolak | AC-4.1.1, AC-4.1.2, AC-4.2.2, AC-4.2.3 | **Lulus (Docker lokal review PR #4)** — `DELETE`/`UPDATE`/`DROP TABLE`/`CREATE ROLE`/`CREATE TABLE` ditolak, tanpa `trust`, password salah ditolak | Review PR #4 |

### 5.6.2 Integrasi IG-3 (Backend Kontrak Final `backend1`/`backend2` di Belakang HAProxy)

| Uji | AC / Target | Hasil (VPS) | Bukti |
|---|---|---|---|
| Smoke test terintegrasi (`tests/smoke-test.sh --mode integrated`) | AC-6.6.1, AC-2.1.3, T-2 sampai T-4 | **11 PASS, 0 FAIL** (run 2 setelah kedua backend UP); log Apache mencatat `xff="10.33.109.83"` | `ig2-ig3-vps-20261210/summary.txt` |
| Distribusi 100 request (`tests/distribution-test.sh`) | AC-2.1.1, AC-2.1.2, T-2 | **50/50** (`backend-1` 50%, `backend-2` 50%), 12/12 request berurutan bergantian | idem |
| Failover 60 s (`tests/failover-test.sh`, stop `backend1` di detik 20) | AC-2.2.1, AC-2.2.2, T-1 | **100% HTTP 200** (241/241), DOWN **3,9 s**, UP **1,6 s** | `ig2-ig3-vps-20261210/failover-20261210-060909.txt` |
| Recreate `backend1` dengan IP baru (`tests/recreate-test.sh`) | AC-2.2.4 | IP berubah `172.30.10.3` → `172.30.10.5`, dikenali HAProxy dalam **1,5 s** tanpa restart HAProxy | `ig2-ig3-vps-20261210/summary.txt` |
| Beban `ab -l -n 1000 -c 20` (`tests/load-test.sh --compare`) | AC-6.7.1, T-7 | **2 backend:** `0` gagal, **p95 212 ms**, `136,14 rps` (< 1.000 ms); **1 backend:** `0` gagal, p95 `207 ms`, `138,33 rps` | `ig2-ig3-vps-20261210/load-20261210-061855.txt` |
| Port yang dipublikasikan dan restart policy | AC-6.2.2, AC-6.4.2 | **Lulus (VPS)** — backend hanya di `127.0.0.1:8081/8082`, `db` tanpa port publik, seluruh container `unless-stopped` | `ig2-ig3-vps-20261210/summary.txt` |

Pada uji beban dengan backend PHP + PostgreSQL asli, throughput 1 backend dan 2 backend hampir sama (~137 request/detik) karena kedua container berbagi 2 core CPU dan satu instance `db` yang di-query pada setiap halaman. Dengan demikian, manfaat utama dua container backend di satu VPS adalah **ketersediaan layanan** (failover 100% HTTP 200), bukan peningkatan kapasitas throughput (dibahas lanjut di Bab 6 dan Bab 9).

## 5.7 Masalah dan Penyelesaian

| Masalah | Penyebab | Penyelesaian |
|---|---|---|
| Data PostgreSQL 17 hilang saat `docker rm -f db` ([issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9)) | Revisi PR #4 sempat memindahkan mount ke `pgdata:/var/lib/postgresql`; image PostgreSQL 17 mendeklarasikan `VOLUME /var/lib/postgresql/data` sehingga Docker membuat volume anonim yang menutupi `pgdata` | Mount dikembalikan ke `pgdata:/var/lib/postgresql/data` (PR #14), batasan seri 17 dicatat di `compose/data-web/README.md` dan `docs/runbooks/postgres.md`, lalu lulus AC-4.1.3 di VPS |
| Volume NFS `web_content` sempat mengarah ke IP default lama (`192.168.10.10`) | `compose.yaml` awal memakai fallback `${SRV_IP:-192.168.10.10}` sementara perintah hanya memuat `compose/versions.env` | Diubah menjadi `${SRV_IP:?set SRV_IP (compose/network/site.env)}` (PR #5), seluruh contoh perintah ditambah `--env-file compose/network/site.env`, dan CI `Compose (config)` diperbarui Role A (PR #13) |
| Panjang karakter UTF-8 di aplikasi PHP tanpa ekstensi `mbstring` | Image PHP minimal tidak mengaktifkan `mbstring` secara default | `app/index.php` memakai fungsi `utf8Length()` dengan fallback `preg_match_all('/./us', ...)` agar batas 32/500 karakter tetap selaras dengan `VARCHAR` PostgreSQL |

## 5.8 Keterbatasan

- Container `db` berjalan sebagai satu instance tanpa replikasi (di luar scope satu host, PRD §4.2); kegagalan `db` mematikan fitur buku tamu, meski halaman utama dan `/health` tetap dilayani (BR-6).
- Mount `pgdata:/var/lib/postgresql/data` mengikat `POSTGRES_IMAGE` pada seri PostgreSQL 17; peningkatan ke seri 18+ membutuhkan prosedur `pg_upgrade` dan perubahan titik mount ke `/var/lib/postgresql` lewat change request.
- Beberapa pemeriksaan negatif terpisah (validasi input kosong/> 500 karakter `AC-5.2.2`, escape `<script>` `AC-5.2.3`, dan penolakan baca `/etc/tangguh/secrets/` oleh user non-`docker` `AC-4.2.4`) diverifikasi lewat review kode/uji lokal, bukan log terpisah di `ig2-ig3-vps-20261210/summary.txt`; hak minimal `tangguh_app` dan `pg_hba.conf` (`AC-4.1.1`, `AC-4.1.2`, `AC-4.2.2`, `AC-4.2.3`) diverifikasi di Docker lokal review PR #4.
- Backup terjadwal `pg_dump` dengan retensi 7 berkas serta uji restore (WB-C5) dan batas memori/CPU container (WB-C6) adalah fitur Should v1.1 yang ditunda karena tenggat pengumpulan 10 Desember 23.59 WIB.
