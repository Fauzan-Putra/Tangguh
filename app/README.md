# app/

Pemilik: **Role C**. Aplikasi PHP demo. **Isi direktori ini disalin langsung ke akar `/srv/web`** pada IG-2 (`sudo rsync -a --chown=33:33 app/ /srv/web/`), sehingga `app/index.php` menjadi `/srv/web/index.php`.

Berkas minimal ([A.3](../docs/contracts/service-contract.md#a3-nfs-role-b-spesifikasi-role-c-pemakaian), [A.5](../docs/contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c)):

| Berkas | Fungsi |
|---|---|
| `index.php` | Halaman status (nama backend, hostname, waktu, `VERSION`) dan buku tamu (`GET`/`POST /`) |
| `health` | Teks `OK`; dilayani statis sebagai `/health` (tidak menyentuh database) |
| `VERSION` | Teks bebas, mis. `v1` |

Aturan: prepared statement, escape semua output, validasi nama 1–32 dan pesan 1–500, `303` setelah `POST`, rahasia hanya dibaca dari `DB_PASS_FILE`. Tugas: WB-C2. Gate: UG-C.

## Variabel Lingkungan

Nilai default mengikuti [Service Contract A.4](../docs/contracts/service-contract.md#a4-postgresql-role-c) dan [A.5](../docs/contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c):

- `BACKEND_NAME` — nama backend yang tampil di halaman status (`backend-1` atau `backend-2`).
- `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER` — parameter koneksi PostgreSQL (`db`, `5432`, `tangguh`, `tangguh_app`).
- `DB_PASS_FILE` — path berkas rahasia password database (`/run/secrets/db_password`).

Jika koneksi database gagal, `GET /` tetap menjawab HTTP 200 dengan panel status lengkap dan menampilkan pesan `Buku tamu sedang tidak tersedia` (AC-5.2.5), sedangkan `/health` tetap menjawab HTTP 200 tanpa menyentuh database (AC-5.1.5, [ADR-0006](../docs/adr/0006-health-check-scope.md)).
