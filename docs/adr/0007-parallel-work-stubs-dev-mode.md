# ADR-0007: Kerja Paralel dengan Stub dan Mode Pengembangan

| Atribut | Nilai |
|---|---|
| Status | Accepted (9 Des 2026, freeze `prd-v1.0`) |
| Tanggal | 2026-11-20 |
| Pemilik | Role A |
| Terkait | G7, P-1 sampai P-8, BR-11, R-16, UG-A/B/C, IG-1 sampai IG-5 |

## Konteks

- Tiga role harus bekerja paralel pada **satu Docker daemon**. Nama container, volume, jaringan, dan port host bersifat global di daemon.
- Draf 1.1 menetapkan stub `backend1`/`backend2` bernama sama dengan backend asli. Jika Role A menjalankan stub dan Role C menjalankan backend asli dengan `container_name` yang sama, perintah kedua gagal atau saling menimpa.
- Role B menguji NFS dan firewall; uji tidak boleh memakai nama kontrak (`web_content`, port 80/8081).
- Anggota memakai AI agent yang dapat menjalankan perintah Docker; tanpa aturan tegas, agent dapat menghapus sumber daya role lain.

## Keputusan

1. **Contract-first.** Service Contract dibekukan di M0 (`contracts-v1.0`).
2. **Stub per ketergantungan** dan Unit Gate (UG-A/B/C) dijalankan terhadap stub.
3. **Satu pemakai per nama kontrak per waktu.** Selama M1: stub memakai `backend1`/`backend2` tanpa port host; Role C memakai `backend1-dev`/`backend2-dev`; Role B memakai `_test` dan port `9000-9099`.
4. **Tiga berkas Compose Role C**, dilepas bertahap: `compose.yaml` (kontrak final), `compose.dev.yaml` (nama `-dev`, tanpa `tangguh_front`), `compose.bind.yaml` (konten dari `./app`). IG-2 melepas `compose.bind.yaml`; IG-3 melepas `compose.dev.yaml`.
5. **Satu titik integrasi** (Integration Gate); tidak ada serah-terima di antara M1 dan M2.
6. **Perintah destruktif global dilarang** dan semua perintah Docker memakai `-p` project ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama), [AGENTS.md](../../AGENTS.md)).
7. Unit Gate A dan C boleh dijalankan di Docker lokal anggota (OQ-8).

## Alternatif yang Dipertimbangkan

| Alternatif | Kelebihan | Kekurangan | Alasan ditolak |
|---|---|---|---|
| Menjalankan stub dan backend asli bergantian | Tanpa konfigurasi tambahan | Satu role menunggu role lain; tidak paralel | Melanggar G7 |
| Menghapus `container_name` dan memakai alias jaringan | Tidak bentrok nama | Dua container beralias sama pada `tangguh_front` bercampur di DNS Docker; HAProxy dapat memilih stub atau backend asli | Hasil uji tidak deterministik |
| Satu VM per anggota | Isolasi penuh | Tidak tersedia | Melanggar C-1 |
| Hanya Docker lokal tanpa VM bersama | Tidak ada tabrakan | NFS, firewall, dan reboot tidak dapat diuji | Dipakai sebagian (OQ-8), VM tetap wajib untuk IG |

## Konsekuensi

- **Positif:** tiga role dapat menjalankan stack-nya bersamaan; perpindahan ke produksi hanya melepas override.
- **Negatif / trade-off:** tiga berkas Compose untuk Role C lebih rumit; perilaku mode `-dev` harus dijaga setara dengan terintegrasi; disiplin penamaan dan `-p` wajib.
- **Tindak lanjut:** tabel pemakai nama di [Service Contract A.9](../contracts/service-contract.md#a9-namespace-dan-mode-pengembangan); CI memvalidasi `docker compose config` semua berkas.

## Verifikasi

| Klaim | Status | Sumber |
|---|---|---|
| Nama container unik per Docker daemon | prior knowledge, unverified | https://docs.docker.com/reference/cli/docker/container/run/ |
| Compose menggabungkan beberapa `-f`; berkas belakangan menimpa berkas sebelumnya | prior knowledge, unverified | https://docs.docker.com/compose/how-tos/multiple-compose-files/merge/ |
| Detail penghapusan jaringan dari berkas dasar (`!override`/`!reset`) | perlu dicek di UG-C pada versi Compose yang dipasang | https://docs.docker.com/reference/compose-file/merge/ |
