# Runbooks

Runbook adalah langkah operasional yang dapat diulang oleh anggota lain tanpa bertanya ke penulisnya (NFR-5.2). Satu layanan satu runbook: `docs/runbooks/<layanan>.md`. Pemilik layanan menulis runbook-nya selama M1 dan anggota lain mengujinya di M3 (uji silang).

## Daftar

| Runbook | Pemilik | Status |
|---|---|---|
| [bootstrap-host.md](bootstrap-host.md) | Role B | Draft, dijalankan di M0 |
| [`nfs.md`](nfs.md) | Role B | WB-B2, WB-B3 |
| `firewall.md` | Role B | Belum dibuat (WB-B8) |
| [dns.md](dns.md) | Role A | Draft, diuji di UG-A lokal |
| [haproxy.md](haproxy.md) | Role A | Draft, diuji di UG-A lokal (termasuk stub dan HTTPS) |
| [demo.md](demo.md) | Role A | Draft skrip demo dan gladi (F-7.3) |
| [postgres.md](postgres.md) | Role C | Draft (WB-C7) |
| [web-app.md](web-app.md) | Role C | Draft (WB-C7) |

## Template

Salin ke `docs/runbooks/<layanan>.md`:

````markdown
# Runbook: <Layanan>

| Atribut | Nilai |
|---|---|
| Pemilik | Role X |
| Kapan dipakai | M1 / saat insiden / ... |
| Prasyarat | Hasil runbook lain, akses, variabel |
| Terkait | Fitur (F-x.y), AC, ADR |

## 1. Prasyarat
- [ ] ...

## 2. Langkah
1. ... (perintah lengkap, dengan `-p <project>` untuk Docker Compose)

## 3. Verifikasi
Perintah dan keluaran yang diharapkan, dengan ID AC yang dibuktikan.

## 4. Troubleshooting
| Gejala | Penyebab umum | Tindakan |
|---|---|---|

## 5. Rollback
Cara kembali ke keadaan sebelumnya tanpa menyentuh stack role lain.
````

Aturan: jangan menulis rahasia; jangan memakai perintah yang dilarang di [CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama); sebut versi paket atau image yang dipakai dengan menunjuk `compose/versions.env`.
