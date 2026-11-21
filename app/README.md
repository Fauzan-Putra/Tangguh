# app/

Pemilik: **Role C**. Aplikasi PHP demo. **Isi direktori ini disalin langsung ke akar `/srv/web`** pada IG-2 (`sudo rsync -a --chown=33:33 app/ /srv/web/`), sehingga `app/index.php` menjadi `/srv/web/index.php`.

Berkas minimal ([A.3](../docs/contracts/service-contract.md#a3-nfs-role-b-spesifikasi-role-c-pemakaian), [A.5](../docs/contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c)):

| Berkas | Fungsi |
|---|---|
| `index.php` | Halaman status (nama backend, hostname, waktu, `VERSION`) dan buku tamu (`GET`/`POST /`) |
| `health` | Teks `OK`; dilayani statis sebagai `/health` (tidak menyentuh database) |
| `VERSION` | Teks bebas, mis. `v1` |

Aturan: prepared statement, escape semua output, validasi nama 1–32 dan pesan 1–500, `303` setelah `POST`, rahasia hanya dibaca dari `DB_PASS_FILE`. Tugas: WB-C2. Gate: UG-C.
