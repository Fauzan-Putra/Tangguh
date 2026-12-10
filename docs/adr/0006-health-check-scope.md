# ADR-0006: Cakupan Health Check `/health`

| Atribut | Nilai |
|---|---|
| Status | Accepted (9 Des 2026, freeze `prd-v1.0`) |
| Tanggal | 2026-11-20 |
| Pemilik | Role A (konsumsi), Role C (implementasi) |
| Terkait | BR-4, BR-6, F-2.2, F-5.3, T-1, R-7, R-8 |

## Konteks

- HAProxy mengeluarkan backend dari pool berdasarkan health check. Jika `/health` ikut memeriksa database, gangguan database membuat **semua** backend DOWN sekaligus dan situs menjawab 503, padahal halaman utama dapat tetap melayani tanpa buku tamu.
- Backend bergantung pada volume NFS untuk konten. Jika NFS tidak terbaca, backend memang tidak layak melayani.

## Keputusan

`/health` adalah file statis `health` (teks `OK`) di volume konten. Respons 200 membuktikan proses Apache hidup dan volume NFS terbaca. `/health` tidak menyentuh PostgreSQL. Gangguan database ditangani di aplikasi: area buku tamu menampilkan "Buku tamu sedang tidak tersedia" dan halaman tetap HTTP 200 (AC-5.2.5).

## Alternatif yang Dipertimbangkan

| Alternatif | Kelebihan | Kekurangan | Alasan ditolak |
|---|---|---|---|
| `/health` memeriksa database | Mendeteksi masalah database | Satu gangguan database mematikan semua backend | Melanggar G1 pada skenario database |
| TCP check saja | Sederhana | Tidak mendeteksi NFS atau aplikasi macet | Tidak cukup untuk BR-6 |
| Dua endpoint (`/health`, `/ready`) | Pemisahan liveness dan readiness | Kompleksitas lebih besar dari yang dibutuhkan | YAGNI untuk lab |

## Konsekuensi

- **Positif:** gangguan database tidak memengaruhi failover; ketersediaan halaman utama terjaga.
- **Negatif / trade-off:** HAProxy tidak mengetahui buku tamu sedang rusak; hanya terlihat di halaman dan log.
- **Tindak lanjut:** AC-5.1.5 dan NFR-2.3 menguji skenario `db` dihentikan.

## Verifikasi

| Klaim | Status | Sumber |
|---|---|---|
| Dengan mount NFS `hard`, akses ke file di volume tertahan saat server NFS mati, sehingga health check habis waktu | prior knowledge, unverified | https://man7.org/linux/man-pages/man5/nfs.5.html (perlu dicek di UG: matikan `nfs-server`, ukur DOWN) |
| `retries` dan `option redispatch` meneruskan ulang request yang gagal tersambung | prior knowledge, unverified | https://docs.haproxy.org/3.0/configuration.html (bagian `option redispatch` dan `retries`; diuji di AC-2.2.1) |
