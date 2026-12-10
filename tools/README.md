# tools/

| Path | Pemilik | Isi |
|---|---|---|
| `inventory.sh` | Role B | Menulis `evidence/inventory-<tanggal>.txt`: status, image dan tag (atau paket dan versi untuk NFS), restart policy, port (AC-6.5.1). Menolak menimpa file evidence. Tugas WB-B6 |
| `tests/inventory-test.sh` | Role B | Menguji argumen, isi laporan, dan penolakan overwrite dengan perintah Docker tiruan; tidak memeriksa layanan VPS. |
| `stubs/` | Role A | `dummy-backend.cfg`: backend tiruan yang berjalan di image HAProxy (WB-A2): `/health` → `OK`, header `X-Backend`, log `X-Forwarded-For`. Dipakai oleh `compose/stubs/compose.stub.yaml` |

Skrip harus lulus `shellcheck` dan tidak mencetak rahasia.
