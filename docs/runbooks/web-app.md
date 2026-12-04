# Runbook: Backend Web & Aplikasi (`backend1`, `backend2`)

| Atribut | Nilai |
|---|---|
| Pemilik | Role C (Data & Web Engineer) |
| Kapan dipakai | M1 (UG-C), IG-2 (cut-over NFS), IG-3 (cut-over HAProxy), pembaruan konten/image |
| Prasyarat | [bootstrap-host.md](bootstrap-host.md) selesai (M0), [postgres.md](postgres.md) berjalan, akses grup `docker` |
| Terkait | WB-C1, WB-C2, WB-C4, WB-C7, F-5.1 sampai F-5.4, AC-5.1.1 sampai AC-5.2.5, [Service Contract A.3](../contracts/service-contract.md#a3-nfs-role-b-spesifikasi-role-c-pemakaian), [A.5](../contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c), [A.9](../contracts/service-contract.md#a9-namespace-dan-mode-pengembangan), [ADR-0006](../adr/0006-health-check-scope.md), [ADR-0007](../adr/0007-parallel-work-stubs-dev-mode.md) |

Basis image ditentukan oleh `PHP_APACHE_IMAGE` di `compose/versions.env` (Role B) dan image `tangguh-web` selalu diberi tag versi eksplisit (bukan `latest`). Seluruh perintah Compose wajib memakai `-p tangguh-data-web` ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)).

---

## 1. Prasyarat

- [ ] Container `db` berjalan di jaringan `tangguh_data` ([postgres.md](postgres.md)).
- [ ] Berkas `compose/versions.env` memuat `PHP_APACHE_IMAGE` dan `POSTGRES_IMAGE` tanpa tag `latest`, dan `compose/network/site.env` memuat `SRV_IP` sesuai [Service Contract A.1](../contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container).
- [ ] Direktori `app/` berisi `index.php`, `health` (`OK`), dan `VERSION` ([app/README.md](../../app/README.md)).
- [ ] Untuk IG-2 ke atas: export NFS `/srv/web` dari Role B aktif dan `SRV_IP` sesuai [Service Contract A.1](../contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container).
- [ ] Untuk IG-3: stack stub Role A (`tangguh-stubs`) sudah dihentikan sebelum melepas `compose.dev.yaml`.

## 2. Langkah

Jalankan semua perintah dari akar repository.

### 2.1 Mode M1 — Pengembangan dan UG-C (dev + bind mount)

Selama stub Role A masih berjalan, gunakan ketiga berkas Compose agar backend memakai nama `-dev`, tidak bergabung ke `tangguh_front`, dan membaca `app/` secara `ro`:

1. Validasi konfigurasi Compose:
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml \
     -f compose/data-web/compose.dev.yaml \
     -f compose/data-web/compose.bind.yaml config -q
   ```
2. Bangun image `tangguh-web` dan jalankan `backend1-dev` serta `backend2-dev`:
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml \
     -f compose/data-web/compose.dev.yaml \
     -f compose/data-web/compose.bind.yaml up -d --build
   ```

### 2.2 Mode IG-2 — Cut-over NFS (bersama Role B)

1. Salin isi `app/` ke akar `/srv/web` dengan pemilik `33:33` (`www-data`) dan izin `0755`/`0644`:
   ```bash
   sudo rsync -a --delete --chown=33:33 --chmod=Du=rwx,Dg=rx,Do=rx,Fu=rw,Fg=r,Fo=r app/ /srv/web/
   ```
2. Lepas `compose.bind.yaml` dan buat ulang backend `-dev` agar memakai volume NFS `web_content` (`ro`):
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml \
     -f compose/data-web/compose.dev.yaml up -d --force-recreate backend1 backend2
   ```

### 2.3 Mode IG-3+ — Terintegrasi dengan HAProxy (bersama Role A)

1. Pastikan stub Role A (`tangguh-stubs`) sudah berhenti agar nama `backend1`/`backend2` tidak bentrok.
2. Lepas `compose.dev.yaml` sehingga container memakai nama kontrak `backend1`/`backend2` pada jaringan `tangguh_front` dan `tangguh_data`:
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml up -d --force-recreate backend1 backend2
   ```

## 3. Verifikasi (UG-C)

Pada mode M1, nama container adalah `backend1-dev` dan `backend2-dev`; mulai IG-3, ganti menjadi `backend1` dan `backend2`.

| AC | Perintah | Hasil yang diharapkan |
|---|---|---|
| AC-5.1.6 | `docker images tangguh-web` | Tag versi ter-pin tampil (bukan `latest`) |
| AC-5.1.1 | `curl -sI http://127.0.0.1:8081/` dan `curl -sI http://127.0.0.1:8082/` | Keduanya `HTTP/1.1 200 OK` dengan header `X-Backend: backend-1` dan `X-Backend: backend-2` |
| AC-5.1.2 | `curl -s http://127.0.0.1:8081/` | Menampilkan nama backend, hostname container, waktu server, dan isi `VERSION` |
| AC-5.1.3 | `docker stop backend1-dev` lalu `curl -sI http://127.0.0.1:8082/` dan `docker logs --tail 5 backend2-dev` | `backend2-dev` tetap `200 OK`; log masing-masing terpisah. Jalankan kembali `docker start backend1-dev` setelah uji |
| AC-5.1.4 | `curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8081/health` | `200` (dan body berisi `OK`, header `X-Backend` ada) |
| AC-5.2.1 | `curl -si -X POST -d 'name=Budi&message=Halo+Tangguh' http://127.0.0.1:8081/` lalu `curl -s http://127.0.0.1:8082/` | Respons `POST` adalah `303 See Other` ke `/`; entri tampil di kedua backend (T-4) |
| AC-5.2.2 | `curl -si -X POST -d 'name=&message=tes' http://127.0.0.1:8081/` | Respons `400`, muncul pesan validasi, dan entri tidak masuk DB |
| AC-5.2.3 | Kirim pesan `<script>alert(1)</script>`, lalu `curl -s http://127.0.0.1:8081/` | Tampil sebagai `&lt;script&gt;alert(1)&lt;/script&gt;` (di-escape) |
| AC-5.2.4 | Kirim pesan `' OR 1=1 --` | Tersimpan sebagai teks biasa tanpa error SQL |
| AC-5.1.5 & AC-5.2.5 | `docker stop db`, cek `/health` dan `GET /` di `127.0.0.1:8081`, lalu `docker start db` | `/health` tetap `200`; `GET /` tetap `200` dengan panel status tampil dan teks `Buku tamu sedang tidak tersedia` |
| AC-3.1.3 | `docker exec backend1-dev touch /var/www/lab/x` | Gagal dengan `Read-only file system` |
| AC-2.1.3 | `curl -s -H 'X-Forwarded-For: 10.33.109.50' http://127.0.0.1:8081/health` lalu `docker logs --tail 5 backend1-dev` | Log akses mencatat `xff="10.33.109.50"` |

## 4. Troubleshooting

| Gejala | Penyebab umum | Tindakan |
|---|---|---|
| Header `X-Backend` kosong atau bernilai `backend-unset` | Variabel `BACKEND_NAME` tidak terpasang atau `mod_headers` tidak aktif | Periksa `docker compose ... config` pada service backend dan `docker exec <container> apache2ctl -M \| grep headers` |
| Halaman menampilkan `Buku tamu sedang tidak tersedia` padahal `db` aktif | Secret `/run/secrets/db_password` tidak terbaca `www-data` atau password tidak cocok | Cek `docker logs --tail 20 <backend>` dan uji `docker exec <backend> test -r /run/secrets/db_password`; pastikan mode `0444` sesuai A.8 |
| Perubahan file di `/srv/web` butuh > 5 detik untuk tampil | Opsi NFS volume lama masih ter-cache atau `opcache.revalidate_freq` > 2 | Cek `docker volume inspect web_content` (harus memuat `actimeo=1`) dan `docker exec <backend> php -i \| grep opcache.revalidate_freq` |
| `name "/backend1" is already in use` saat M1 | Menjalankan `compose.yaml` tanpa `compose.dev.yaml` ketika stub Role A aktif | Tambahkan `-f compose/data-web/compose.dev.yaml` ([Service Contract A.9](../contracts/service-contract.md#a9-namespace-dan-mode-pengembangan)) |
| Perubahan opsi NFS pada `web_content` tidak berlaku | Docker tidak memperbarui `driver_opts` volume yang sudah ada | Hentikan backend, koordinasikan dengan tim sesuai [CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama) sebelum menghapus dan membuat ulang hanya volume `web_content` (bukan `pgdata`), lalu `up -d` ulang |

## 5. Rollback

Untuk kembali ke mode atau revisi sebelumnya tanpa memengaruhi stack Role A/B dan tanpa menyentuh volume `pgdata`:

1. Jika cut-over IG-3 bermasalah, kembali ke mode `-dev` (IG-2):
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml \
     -f compose/data-web/compose.dev.yaml up -d --force-recreate backend1 backend2
   ```
2. Jika cut-over NFS (IG-2) bermasalah, kembali ke bind mount M1:
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml \
     -f compose/data-web/compose.dev.yaml \
     -f compose/data-web/compose.bind.yaml up -d --force-recreate backend1 backend2
   ```
3. Jika pembaruan image `tangguh-web` atau `app/` bermasalah, kembalikan berkas lewat `git checkout <commit> -- docker/web configs/data-web/apache app`, bangun ulang image dengan `--build`, dan salin ulang `app/` ke `/srv/web` bila sudah melewati IG-2.
4. Catat penyebab dan langkah rollback di [PROGRESS.md](../PROGRESS.md).
