# Runbook: PostgreSQL (`db`)

| Atribut | Nilai |
|---|---|
| Pemilik | Role C (Data & Web Engineer) |
| Kapan dipakai | M1 (UG-C), operasi harian admin DB, pemulihan container `db` |
| Prasyarat | [bootstrap-host.md](bootstrap-host.md) selesai (M0), akses grup `docker`, working tree repository di akar proyek |
| Terkait | WB-C3, WB-C7, F-4.1 sampai F-4.3, AC-4.1.1 sampai AC-4.2.4, [Service Contract A.4](../contracts/service-contract.md#a4-postgresql-role-c), [A.8](../contracts/service-contract.md#a8-konvensi), [ADR-0005](../adr/0005-secrets-handling.md) |

Versi image PostgreSQL ditentukan oleh variabel `POSTGRES_IMAGE` di `compose/versions.env` (Role B). Jangan mencetak isi `/etc/tangguh/secrets/*` ke layar atau menjalankan perintah destruktif global ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)).

---

## 1. Prasyarat

- [ ] Jaringan `tangguh_data` (`internal=true`) dan volume `pgdata` sudah ada (`docker network inspect tangguh_data`, `docker volume inspect pgdata`).
- [ ] Berkas `/etc/tangguh/secrets/db_admin_password` (`root:root`, `0400`) dan `/etc/tangguh/secrets/db_password` (`root:docker`, `0444`) tersedia sesuai [Service Contract A.8](../contracts/service-contract.md#a8-konvensi).
- [ ] Berkas `compose/versions.env` memuat `POSTGRES_IMAGE` **seri 17** tanpa tag `latest` (karena `pgdata` di-mount ke `/var/lib/postgresql/data`; naik ke seri 18+ membutuhkan `pg_upgrade` dan mount baru `/var/lib/postgresql` lewat change request), dan `compose/network/site.env` memuat `SRV_IP` sesuai [Service Contract A.1](../contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container).
- [ ] Konfigurasi `configs/data-web/postgres/pg_hba.conf` dan skrip init di `configs/data-web/postgres/init/` (`01-create-app-user.sh` bermode eksekusi, `02-schema-and-grants.sql`) sudah ada di working tree.

## 2. Langkah

Jalankan semua perintah dari akar repository dengan `-p tangguh-data-web`.

### 2.1 Validasi dan jalankan container `db`

1. Validasi berkas Compose terlebih dahulu:
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml config -q
   ```
2. Jalankan service `db`:
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml up -d db
   ```
3. Periksa log startup untuk memastikan inisialisasi berjalan bersih (skrip di `/docker-entrypoint-initdb.d/` hanya dijalankan saat volume `pgdata` masih kosong):
   ```bash
   docker logs --tail 50 db
   ```

### 2.2 Operasi administrasi harian dan migrasi manual

- Masuk sebagai superuser `postgres` lewat socket lokal (autentikasi `peer`):
  ```bash
  docker exec -it -u postgres db psql -d tangguh
  ```
- Jalankan skrip migrasi skema setelah volume `pgdata` sudah terisi:
  ```bash
  docker exec -i -u postgres db psql -v ON_ERROR_STOP=1 -d tangguh < <berkas-migrasi.sql>
  ```
- Backup manual cepat (prosedur cron retensi 7 berkas dan uji restore ditambahkan pada WB-C5 v1.1):
  ```bash
  docker exec -u postgres db pg_dump -d tangguh | gzip > /tmp/tangguh_manual.sql.gz
  ```

## 3. Verifikasi (UG-C)

Muat variabel `POSTGRES_IMAGE` terlebih dahulu agar klien uji sekali pakai memakai image yang di-pin:

```bash
set -a; . compose/versions.env; set +a
```

| AC | Perintah | Hasil yang diharapkan |
|---|---|---|
| AC-4.1.1 | `docker run --rm --network tangguh_data -e PGPASSWORD="$(cat /etc/tangguh/secrets/db_password)" "$POSTGRES_IMAGE" psql -h db -U tangguh_app -d tangguh -c '\dt'` | Tabel `guestbook` tampil dengan pemilik `postgres` |
| AC-4.1.2 | Uji `DELETE FROM guestbook;`, `DROP TABLE guestbook;`, dan `CREATE ROLE test_role;` dengan klien yang sama sebagai `tangguh_app` | Semuanya ditolak (`permission denied`); `SELECT` dan `INSERT` pada `guestbook` berhasil |
| AC-4.1.3 | Masukkan 1 baris uji ke `guestbook`, jalankan `docker rm -f db`, lalu `docker compose --env-file compose/versions.env --env-file compose/network/site.env -p tangguh-data-web -f compose/data-web/compose.yaml up -d db` dan `SELECT count(*) FROM guestbook;` | Baris uji tetap ada (volume `pgdata` bertahan) |
| AC-4.2.1 | `docker ps --filter name=^/db$ --format '{{.Names}}: {{.Ports}}'` dan uji koneksi TCP ke `SRV_IP:5432` dari `CLIENT_IP` | Kolom `Ports` kosong; koneksi dari `CLIENT_IP` ditolak atau timeout |
| AC-4.2.2 | Jalankan klien uji di `tangguh_data` dengan `PGPASSWORD="salah"` | Autentikasi ditolak (`password authentication failed`) |
| AC-4.2.3 | `docker exec -u postgres db cat /etc/postgresql/pg_hba.conf` | Tidak ada entri `trust`; hanya `local all postgres peer` dan `host tangguh tangguh_app 172.30.20.0/24 scram-sha-256` |
| AC-4.2.4 | Dari user host non-`docker`: `ls /etc/tangguh/secrets/`; dari backend (lihat [web-app.md](web-app.md)): `docker exec backend1-dev cat /run/secrets/db_password >/dev/null && echo OK` | User non-`docker` ditolak; backend `www-data` mencetak `OK` |

## 4. Troubleshooting

| Gejala | Penyebab umum | Tindakan |
|---|---|---|
| `ERROR: database application secret not readable` saat init pertama | Izin `/etc/tangguh/secrets/db_password` bukan `0444` atau direktori belum dibuat Role B | Periksa `ls -l /etc/tangguh/secrets`; koordinasi dengan Role B agar sesuai A.8 |
| `role "tangguh_app" does not exist` atau tabel `guestbook` tidak ada | Volume `pgdata` sudah berisi data sebelum skrip init terpasang sehingga `/docker-entrypoint-initdb.d/` dilewati | Jalankan ulang SQL/pembuatan role secara manual lewat `docker exec -u postgres db psql -d tangguh`; jangan jalankan `docker volume rm pgdata` tanpa persetujuan tim |
| `no pg_hba.conf entry for host ...` | Container pemanggil tidak berada di subnet `172.30.20.0/24` (`tangguh_data`) | Pastikan container klien/backend terhubung ke jaringan `tangguh_data` |
| Data hilang setelah `docker rm -f db` dan `up -d db` | `pgdata` ter-mount ke `/var/lib/postgresql` pada image PostgreSQL 17 sehingga Docker membuat volume anonim di `/var/lib/postgresql/data` | Pastikan `compose/data-web/compose.yaml` memakai `pgdata:/var/lib/postgresql/data` dan cek `docker inspect db --format '{{range .Mounts}}{{.Name}} -> {{.Destination}}{{"\n"}}{{end}}'` tidak memuat volume anonim |
| `password authentication failed` padahal password benar | Hash role bukan `scram-sha-256` atau ada karakter CR/LF berlebih pada berkas secret | Pastikan berkas secret tanpa CRLF, lalu perbarui password lewat `docker exec -u postgres db` dengan `SET password_encryption = 'scram-sha-256';` |

## 5. Rollback

Untuk mengembalikan konfigurasi `db` ke commit sebelumnya tanpa menghapus data `pgdata` dan tanpa menyentuh stack role lain:

1. Hentikan hanya container `db` (jangan memakai `-v` dan jangan menghapus volume `pgdata`):
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml stop db
   ```
2. Kembalikan berkas konfigurasi `compose/data-web/compose.yaml` dan `configs/data-web/postgres/` ke revisi yang stabil lewat `git checkout <commit> -- ...`.
3. Jalankan ulang service `db`:
   ```bash
   docker compose --env-file compose/versions.env --env-file compose/network/site.env \
     -p tangguh-data-web \
     -f compose/data-web/compose.yaml up -d db
   ```
4. Catat insiden dan tindakan rollback di [PROGRESS.md](../PROGRESS.md).
