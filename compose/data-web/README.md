# compose/data-web/

Pemilik: **Role C**. Stack Docker Compose untuk layanan database PostgreSQL (`db`) dan backend web (`backend1`, `backend2`).

Spesifikasi: [Service Contract A.1](../../docs/contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container), [A.3](../../docs/contracts/service-contract.md#a3-nfs-role-b-spesifikasi-role-c-pemakaian), [A.4](../../docs/contracts/service-contract.md#a4-postgresql-role-c), [A.5](../../docs/contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c), [A.8](../../docs/contracts/service-contract.md#a8-konvensi), [A.9](../../docs/contracts/service-contract.md#a9-namespace-dan-mode-pengembangan). Tugas: WB-C3, WB-C4. Gate: UG-C.

## Prasyarat (M0 — Role B)

- Jaringan Docker `tangguh_front` dan `tangguh_data` (subnet sesuai A.1).
- Volume Docker `pgdata` (`external: true`).
- Berkas rahasia di `/etc/tangguh/secrets/` (`db_admin_password`, `db_password`) dengan pemilik dan izin sesuai A.8.
- Berkas `compose/versions.env` berisi `POSTGRES_IMAGE` dan `PHP_APACHE_IMAGE` (serta `WEB_IMAGE_TAG` bila disetel).
- Berkas `compose/network/site.env` berisi `SRV_IP` sesuai Service Contract A.1.

## Mode Penggunaan Bertahap ([ADR-0007](../../docs/adr/0007-parallel-work-stubs-dev-mode.md))

Seluruh perintah dijalankan dari akar repository dengan `-p tangguh-data-web`:

| Periode | Berkas Compose | Perilaku |
|---|---|---|
| **M1 (UG-C)** | `-f compose.yaml -f compose.dev.yaml -f compose.bind.yaml` | Container `backend1-dev`/`backend2-dev`, tanpa `tangguh_front`, konten bind mount `ro` dari `app/` |
| **IG-2 (Cut-over NFS)** | `-f compose.yaml -f compose.dev.yaml` | Container `backend1-dev`/`backend2-dev`, tanpa `tangguh_front`, konten dari volume NFS `web_content` (`ro`) |
| **IG-3+ (Terintegrasi)** | `-f compose.yaml` | Nama kontrak `backend1`/`backend2` di `tangguh_front` + `tangguh_data`, konten dari volume NFS `web_content` (`ro`) |

Contoh menjalankan mode M1 (dengan build image `tangguh-web`):

```bash
docker compose --env-file compose/versions.env --env-file compose/network/site.env \
  -p tangguh-data-web \
  -f compose/data-web/compose.yaml \
  -f compose/data-web/compose.dev.yaml \
  -f compose/data-web/compose.bind.yaml \
  up -d --build
```

## Validasi Konfigurasi

Validasi ketiga kombinasi berkas Compose:

```bash
docker compose --env-file compose/versions.env --env-file compose/network/site.env \
  -p tangguh-data-web \
  -f compose/data-web/compose.yaml config -q

docker compose --env-file compose/versions.env --env-file compose/network/site.env \
  -p tangguh-data-web \
  -f compose/data-web/compose.yaml \
  -f compose/data-web/compose.dev.yaml config -q

docker compose --env-file compose/versions.env --env-file compose/network/site.env \
  -p tangguh-data-web \
  -f compose/data-web/compose.yaml \
  -f compose/data-web/compose.dev.yaml \
  -f compose/data-web/compose.bind.yaml config -q
```

## Catatan Penting

- `POSTGRES_IMAGE` di `compose/versions.env` harus **seri 17** karena volume `pgdata` di-mount ke `/var/lib/postgresql/data` (mount ke `/var/lib/postgresql` pada seri 17 memicu volume anonim yang menghilangkan data saat container dibuat ulang). Naik ke seri 18+ membutuhkan `pg_upgrade` dan perubahan mount ke `/var/lib/postgresql`, serta dikerjakan sebagai change request.
- Skrip di [configs/data-web/postgres/init/](../../configs/data-web/postgres/init/02-schema-and-grants.sql) hanya berjalan otomatis saat volume `pgdata` masih kosong.
- Administrasi database dijalankan lewat `docker exec -u postgres db ...` (autentikasi `peer` di socket lokal sesuai [pg_hba.conf](../../configs/data-web/postgres/pg_hba.conf)).
- Alamat server NFS pada `web_content` wajib berasal dari `SRV_IP` di `compose/network/site.env` (`${SRV_IP:?set SRV_IP (compose/network/site.env)}`). Jika opsi NFS berubah setelah volume dibuat, koordinasikan dengan tim sesuai [CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama) sebelum menghapus dan membuat ulang hanya volume `web_content` (bukan `pgdata`).
- Jangan menjalankan `docker volume rm pgdata` atau perintah destruktif global di VM bersama ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)).
