## Apa

<!-- Ringkas perubahan dalam 1-3 poin. Sebut ID terkait: WB-x / F-x.y / US-x.y / AC-x.y.z / ADR-NNNN. -->

-

## Kenapa

<!-- Masalah atau kebutuhan apa yang diselesaikan. Link ke issue, AC, atau ADR. -->

-

## Cara Test

<!-- Langkah yang bisa diulang reviewer + hasilnya. Untuk fitur: AC Given/When/Then mana yang dites. -->

- Role pembuat: <!-- A / B / C -->
- Gate yang dijalankan: <!-- UG-A / UG-B / UG-C / IG-n / tidak ada -->
- [ ] Pemeriksaan otomatis: <!-- perintah, mis. `docker compose -f ... config -q`, `shellcheck`, `haproxy -c`, `named-checkconf` -->
- [ ] Uji perilaku (AC): <!-- daftar AC + hasil. Tulis juga AC yang belum bisa diuji dan alasannya -->
- [ ] Keluaran ringkas dilampirkan (tanpa rahasia dan tanpa `docker inspect` mentah)

## Dampak ke Docker Daemon Bersama (isi jika mengubah Compose, jaringan, volume, firewall, atau port)

- Nama sumber daya yang dibuat/diubah: <!-- container, jaringan, volume, port host -->
- [ ] Sesuai tabel namespace Service Contract A.9 (`-dev`, `_test`, port `9000-9099` bila uji)
- [ ] Perintah Compose memakai `-p <project>` yang benar dan hanya menyentuh stack role ini
- [ ] Port yang dipublikasikan sesuai Service Contract A.1 dan A.7
- [ ] Tidak ada container `privileged`, mount `docker.sock`, atau tag `latest`
- [ ] Restart policy `unless-stopped` dan rotasi log ada

## Checklist

- [ ] Judul PR mengikuti Conventional Commits (bahasa Inggris), misalnya `feat(haproxy): add redispatch on connect failure`
- [ ] Hanya mengubah file milik role pembuat (atau reviewer dari role pemilik sudah dilibatkan)
- [ ] Mengikuti Service Contract (atau ini change request kontrak yang di-approve semua role pemakai)
- [ ] Tidak ada rahasia, kunci privat, token, atau password di kode, konfigurasi, log, deskripsi PR, maupun tangkapan layar
- [ ] CI lulus (gitleaks, Compose, shellcheck, hadolint, konfigurasi, tautan dokumen)
- [ ] Dibantu AI agent: <!-- ya / tidak. Jika ya: saya sudah membaca dan memahami setiap perubahan -->

## Dokumentasi

- [ ] Tidak perlu perubahan dokumentasi, **atau** dokumen berikut sudah diperbarui:
  - [ ] `docs/architecture.md`
  - [ ] ADR baru/diperbarui: <!-- ADR-NNNN -->
  - [ ] `docs/contracts/service-contract.md` (hanya lewat change request)
  - [ ] `docs/runbooks/`
  - [ ] README komponen
- [ ] Entri hari ini di `docs/PROGRESS.md` sudah ditambah
- [ ] PRD tidak diubah, **atau** ini change request resmi (ADR bila perlu + approval Role A dan role terdampak + Changelog PRD)
