# tests/

Pemilik: **Role A**. Skrip uji yang dijalankan terhadap stub (UG-A) dan terhadap stack terintegrasi (IG-5).

| Berkas | Fungsi | Tugas |
|---|---|---|
| `smoke-test.sh` | PASS/FAIL per pemeriksaan: DNS, distribusi, health, propagasi, buku tamu; exit 0 jika semua lulus (AC-6.6.1) | WB-A5 |
| uji failover dan beban | 60 detik dengan `docker stop` pada detik ke-20; `ab -l -n 1000 -c 20` | WB-A6 |
| `docs/check_links.py` | Memeriksa tautan relatif dan anchor di semua berkas Markdown (dipakai CI) | — |

`SRV_IP`, `SUBNET`, dan `CLIENT_IP` dibaca dari argumen atau satu berkas konfigurasi, tidak di-hardcode. Nilai ambang (interval, timeout) dari [architecture.md §3](../docs/architecture.md#3-angka-kunci-single-source-of-truth).
