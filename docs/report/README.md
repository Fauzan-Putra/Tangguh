# Laporan Proyek — Kerangka dan Status

Pemilik kompilasi: Role A (F-7.1). Setiap role menulis babnya sendiri di folder ini. Format akhir mengikuti template mata kuliah bila ada (OQ-6); isi disusun di Markdown dulu agar bisa direview lewat PR.

## Kerangka (AC-7.1.1)

| Bab | Isi | Penulis | Berkas | Status |
|---|---|---|---|---|
| 1. Pendahuluan | Latar belakang, tujuan, scope (ringkasan PRD §1–§4) | Role A | [bab-1-pendahuluan.md](bab-1-pendahuluan.md) | Draf |
| 2. Arsitektur | Topologi, alur trafik, segmentasi, keputusan (ADR) | Role A | [bab-2-arsitektur.md](bab-2-arsitektur.md) (diagram rinci di [diagrams.md](../diagrams.md)) | Selesai |
| 3. Role A — DNS dan Load Balancing | Bind9, HAProxy, stub, hasil uji | Role A | [bab-role-a.md](bab-role-a.md) | Diperbarui dengan hasil VPS (UG-A, IG-3) |
| 4. Role B — Platform dan Storage | Bootstrap, NFS, firewall, boot order, inventaris | Role B | `bab-role-b.md` | Belum |
| 5. Role C — Data dan Web | PostgreSQL, image, backend, aplikasi | Role C | [bab-role-c.md](bab-role-c.md) | Draf; UG-C dan IG-2 sudah diuji di VPS (10 Des), angka di [evidence/ig2-ig3-vps-20261210](../../evidence/ig2-ig3-vps-20261210/summary.txt) belum dimasukkan ke bab |
| 6. Hasil Uji Terintegrasi | T-1 sampai T-8 dari IG-5, dengan bukti di `evidence/` | Role A (semua) | [bab-6-hasil-uji.md](bab-6-hasil-uji.md) | Selesai (IG-1–IG-5; firewall tidak diuji) |
| 7. Inventaris Layanan | Tabel nama, image/paket, port, protokol, status, peran (dari `tools/inventory.sh`) | Role B | [bab 6 §6.6](bab-6-hasil-uji.md#66-inventaris-layanan-bab-7) | Selesai (dari `tools/inventory.sh`) |
| 8. Troubleshooting | Masalah yang ditemui dan penyelesaiannya (dari PROGRESS dan runbook) | Semua | [bab-8-troubleshooting.md](bab-8-troubleshooting.md) | Selesai (Role A, dari PROGRESS dan PR) |
| 9. Keterbatasan dan Pengembangan | Satu host, SPOF HAProxy/DNS/NFS/DB, usulan multi-host | Role A | [bab-9-keterbatasan.md](bab-9-keterbatasan.md) | Draf |

## Aturan

- Tidak ada kata sandi, hash, kunci, atau keluaran `docker inspect` mentah (AC-7.1.2). Sensor tangkapan layar sebelum dimasukkan.
- Angka hasil uji diambil dari berkas di `evidence/`, sebut nama berkasnya.
- Rujuk ID yang ada (F-x.y, AC-x.y.z, T-x, R-x) agar reviewer bisa menelusuri ke PRD.
