# tools/

| Path | Pemilik | Isi |
|---|---|---|
| `inventory.sh` | Role B | Menulis `evidence/inventory-<tanggal>.txt`: status, image dan tag (atau paket dan versi untuk NFS), restart policy, port (AC-6.5.1). Tugas WB-B6 |
| `stubs/` | Role A | `dummy_backend.py`, backend tiruan untuk stub (WB-A2) |

Skrip harus lulus `shellcheck` dan tidak mencetak rahasia.
