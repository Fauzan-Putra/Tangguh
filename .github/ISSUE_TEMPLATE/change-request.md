---
name: Change request (PRD atau Service Contract)
about: Usulan perubahan fitur, AC, NFR, atau antarmuka setelah freeze
title: "[CR] judul singkat"
labels: "contract"
---

## Perubahan yang diusulkan

- Dokumen: <!-- PRD / Service Contract / keduanya -->
- Bagian: <!-- mis. A.3 opsi volume, F-2.7, AC-6.2.3 -->
- Isi perubahan:

## Alasan

<!-- Masalah apa yang muncul dengan versi sekarang? Sertakan bukti. -->

## Dampak

- Role terdampak: <!-- A / B / C -->
- Stack, file, dan AC yang ikut berubah:
- Risiko dan alternatif yang ditolak:

## Persetujuan (Service Contract: semua role pemakai antarmuka)

- [ ] Role A
- [ ] Role B
- [ ] Role C

## Tindak lanjut

- [ ] ADR baru jika keputusannya sulit dibatalkan
- [ ] Catatan di PRD §16.1 dan Changelog; tag baru (`prd-v1.x` / `contracts-v1.x`)
