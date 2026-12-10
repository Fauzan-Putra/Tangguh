# Architecture Decision Records (ADR)

ADR adalah dokumen pendek yang mencatat **satu** keputusan arsitektur: konteksnya, apa yang dipilih, alternatif yang ditolak, dan konsekuensinya. Tujuannya agar anggota tim (dan AI agent) tahu *kenapa* sesuatu dibuat seperti itu, tanpa harus bertanya lagi.

## Daftar ADR

| No | Judul | Status | Pemilik |
|---|---|---|---|
| [0001](0001-single-host-docker-compose.md) | Satu host dengan Docker Compose | Accepted | Role A |
| [0002](0002-nfs-native-docker-volume.md) | NFS native di host, dikonsumsi lewat Docker volume | Accepted | Role B |
| [0003](0003-internal-domain.md) | Domain internal `.internal` | Accepted | Role A |
| [0004](0004-network-segmentation-firewall.md) | Segmentasi jaringan dan firewall berlapis | Accepted | Role B |
| [0005](0005-secrets-handling.md) | Pengelolaan rahasia | Accepted | Role B |
| [0006](0006-health-check-scope.md) | Cakupan health check `/health` | Accepted | Role A |
| [0007](0007-parallel-work-stubs-dev-mode.md) | Kerja paralel: stub dan mode pengembangan | Accepted | Role A |

Semua ADR berstatus **Proposed** sampai PRD dan Service Contract di-freeze (tag `prd-v1.0` dan `contracts-v1.0`, M0). Saat freeze, Role A mengubah statusnya menjadi **Accepted** dalam PR yang sama. ADR-0001 sampai ADR-0007 menjadi **Accepted** pada freeze 9 Desember 2026.

## Kapan Menulis ADR

Tulis ADR jika keputusan:
- sulit atau mahal untuk dibatalkan (misalnya pilihan arsitektur penyimpanan, model keamanan jaringan);
- mempengaruhi lebih dari satu role atau stack Compose;
- mengubah risiko keamanan atau menambah ketergantungan baru;
- mengubah PRD atau Service Contract setelah freeze (wajib, sebagai bagian change request).

Tidak perlu ADR untuk keputusan kecil yang mudah diubah (nama variabel, format log, pilihan flag di dalam satu konfigurasi).

## Cara Menulis

1. Salin [0000-template.md](0000-template.md) menjadi `NNNN-judul-pendek-dalam-bahasa-inggris.md` dengan nomor berikutnya (4 digit). Nama file memakai bahasa Inggris (kebab-case); isi dokumen dalam Bahasa Indonesia.
2. Isi semua bagian: Konteks, Keputusan, Alternatif yang Dipertimbangkan, Konsekuensi, Verifikasi.
3. Di bagian **Verifikasi**, beri label setiap klaim fakta: `verified (sumber resmi)`, `verified (sumber pihak ketiga)`, `prior knowledge, unverified`, atau `perlu dicek di M0/UG`. Sertakan link sumber.
4. Buka PR dengan status `Proposed`. Reviewer minimal: Role A + pemilik role yang terdampak.
5. Setelah di-merge, ubah status menjadi `Accepted` dan tambahkan baris di tabel di atas.

## Aturan

- ADR yang sudah `Accepted` **tidak diedit isinya**. Jika keputusan berubah, buat ADR baru dan ubah status ADR lama menjadi `Superseded oleh ADR-XXXX`.
- Perbaikan typo atau link rusak boleh langsung.
- Setiap ADR baru dicatat juga di entri harian [PROGRESS.md](../PROGRESS.md).
