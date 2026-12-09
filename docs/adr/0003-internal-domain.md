# ADR-0003: Domain Internal `.internal`

| Atribut | Nilai |
|---|---|
| Status | Accepted (9 Des 2026, freeze `prd-v1.0`) |
| Tanggal | 2026-11-20 |
| Pemilik | Role A |
| Terkait | F-1.1, G4, T-8, C-6 |

## Konteks

- Jaringan lab tidak punya domain publik (C-6), jadi layanan perlu domain privat.
- Domain `.local` dicadangkan untuk multicast DNS (RFC 6762) dan dapat bentrok dengan resolver klien (mis. `avahi`, `systemd-resolved`).
- Domain buatan seperti `.lab` atau `.test` berisiko didelegasikan di internet kelak.

## Keputusan

Kita memakai `tangguh.internal` (`<project_name>.internal`). Nama host: `ns1`, `www`, `stats`, `nfs`.

## Alternatif yang Dipertimbangkan

| Alternatif | Kelebihan | Kekurangan | Alasan ditolak |
|---|---|---|---|
| `.local` | Umum di contoh praktikum | Bentrok dengan mDNS | Risiko resolusi tidak konsisten |
| `.lab`, `.test` | Mudah diingat | Bukan pencadangan resmi untuk penggunaan privat (`.test` dicadangkan RFC 6761 untuk pengujian) | `.internal` lebih tepat sebagai TLD privat |
| Subdomain domain publik | Bisa memakai sertifikat publik | Butuh domain publik dan delegasi | Melanggar C-6 |

## Konsekuensi

- **Positif:** tidak akan didelegasikan di root DNS publik; nama tetap stabil.
- **Negatif / trade-off:** tidak ada sertifikat publik untuk `.internal`, sehingga HTTPS memakai self-signed (F-2.7).
- **Tindak lanjut:** routing domain di resolver klien dan host pada IG-1 ([Service Contract A.2](../contracts/service-contract.md#a2-dns-role-a)).

## Verifikasi

| Klaim | Status | Sumber |
|---|---|---|
| ICANN mengidentifikasi `INTERNAL` sebagai string untuk penggunaan privat/internal yang tidak akan dipasang di DNS publik | verified (sumber resmi) | https://itp.cdn.icann.org/en/files/root-system/identification-tld-private-use-24-01-2024-en.pdf |
| Board ICANN memutuskan mencadangkan `.internal` secara permanen (29 Juli 2024) | verified (sumber pihak ketiga) | https://en.wikipedia.org/wiki/.internal |
| `.local` dicadangkan untuk mDNS | prior knowledge, unverified | https://www.rfc-editor.org/rfc/rfc6762 |
