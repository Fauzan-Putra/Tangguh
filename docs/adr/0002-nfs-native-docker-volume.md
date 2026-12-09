# ADR-0002: NFS Native di Host, Dikonsumsi Lewat Docker Volume

| Atribut | Nilai |
|---|---|
| Status | Accepted (9 Des 2026, freeze `prd-v1.0`) |
| Tanggal | 2026-11-20 |
| Pemilik | Role B |
| Terkait | F-3.1, F-3.2, BR-1, BR-2, BR-10, T-3, R-5, R-6, R-8, R-15 |

## Konteks

- Kedua backend harus menyajikan konten identik dari satu sumber (G3).
- Menjalankan NFS Server di dalam container umumnya membutuhkan mode `privileged` dan modul kernel host (`nfsd`), sehingga bertentangan dengan BR-10.
- Backend perlu volume yang dapat di-mount tanpa memberi container hak mount.

## Keputusan

1. NFS Server berjalan **native** di host (`nfs-kernel-server`), NFSv4, export `/srv/web` dengan `ro,sync,no_subtree_check,root_squash` hanya untuk `SRV_IP`.
2. Backend memakai **Docker volume** `web_content` (driver `local`, tipe NFS) dengan opsi `addr=<SRV_IP>,nfsvers=4,ro,hard,actimeo=1`. Docker daemon di host melakukan mount, jadi container tidak membutuhkan hak tambahan.
3. Konten dimiliki `33:33`, mode 0755/0644. Backend memounting `ro` sehingga UID tidak perlu cocok untuk menulis.
4. `docker.service` dimulai setelah `nfs-server.service` lewat drop-in systemd.

## Alternatif yang Dipertimbangkan

| Alternatif | Kelebihan | Kekurangan | Alasan ditolak |
|---|---|---|---|
| Container NFS Server | Semua layanan seragam sebagai container | Butuh `privileged` dan modul kernel host | Melanggar BR-10 |
| Mount NFS di host lalu bind mount ke container | Sederhana | Dua lapis konfigurasi; mount tidak tercermin di Compose | Volume tipe NFS lebih mudah diaudit lewat `docker volume inspect` |
| `rsync` konten ke tiap backend | Tanpa NFS | Konten dapat berbeda antar server | Tidak memenuhi G3 dan tujuan praktikum |
| Image berisi konten | Reproduksibel | Perubahan konten butuh build ulang; tidak ada sumber tunggal | Melanggar BR-1 |

## Konsekuensi

- **Positif:** sumber konten tunggal; backend tetap tanpa hak khusus; propagasi ≤ 5 detik terukur (T-3).
- **Negatif / trade-off:** mount `hard` membuat akses tertahan saat NFS mati (R-8); Docker tidak memperbarui opsi volume yang sudah ada, sehingga perubahan opsi butuh volume dibuat ulang; NFS dan Docker di satu host berarti tidak ada ketahanan terhadap kegagalan host (R-1).
- **Tindak lanjut:** UG-B menguji volume `web_content_test`; IG-2 menguji `web_content` dengan backend `-dev`; uji reboot (T-5).

## Verifikasi

| Klaim | Status | Sumber |
|---|---|---|
| Volume driver `local` mendukung `type: nfs` lewat `driver_opts` | prior knowledge, unverified | https://docs.docker.com/engine/storage/volumes/ (perlu dicek di UG-B) |
| Cache atribut NFS default dapat mencapai 60 detik (`acregmax`); `actimeo` menyetel semuanya | prior knowledge, unverified | https://man7.org/linux/man-pages/man5/nfs.5.html |
| Container NFS Server membutuhkan `privileged` | prior knowledge, unverified | perlu dicek di M0 jika keputusan ini dipertanyakan |
| Mount dilakukan Docker daemon di host sehingga sumber koneksi NFS adalah `SRV_IP` | perlu dicek di M0/UG | UG-B: `exportfs -v` dan log `nfsd` |
