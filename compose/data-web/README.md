# compose/data-web/

Pemilik: **Role C**. Stack Docker Compose untuk layanan database PostgreSQL (`db`) dan backend web (`backend1`, `backend2`).

Spesifikasi: [Service Contract A.1](../../docs/contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container), [A.4](../../docs/contracts/service-contract.md#a4-postgresql-role-c), [A.8](../../docs/contracts/service-contract.md#a8-konvensi), [A.9](../../docs/contracts/service-contract.md#a9-namespace-dan-mode-pengembangan). Tugas: WB-C3, WB-C4. Gate: UG-C.

## Menjalankan Layanan Database (WB-C3)

Prasyarat dari M0 (Role B): jaringan `tangguh_data`, volume `pgdata`, berkas rahasia di `/etc/tangguh/secrets/` (`db_admin_password`, `db_password`), dan `compose/versions.env` (`POSTGRES_IMAGE`).

Validasi konfigurasi dari akar repository:

```bash
docker compose --env-file compose/versions.env -p tangguh-data-web -f compose/data-web/compose.yaml config -q
```

Jalankan service `db`:

```bash
docker compose --env-file compose/versions.env -p tangguh-data-web -f compose/data-web/compose.yaml up -d db
```

Catatan penting:
- Skrip di [configs/data-web/postgres/init/](../../configs/data-web/postgres/init/02-schema-and-grants.sql) hanya berjalan otomatis saat volume `pgdata` masih kosong.
- Administrasi database dijalankan lewat `docker exec -u postgres db ...` (autentikasi `peer` di socket lokal sesuai [pg_hba.conf](../../configs/data-web/postgres/pg_hba.conf)).
- Jangan menjalankan `docker volume rm pgdata` atau perintah destruktif global di VM bersama ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)).
