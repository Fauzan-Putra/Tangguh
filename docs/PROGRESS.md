# PROGRESS — Log Harian Proyek

Dokumen hidup (living doc). Setiap hari kerja, setiap anggota yang mengerjakan sesuatu menambah poin di entri hari itu. Entri terbaru di **atas**. Satu entri per hari; jika sudah ada, tambahkan poin ke entri yang sama.

Aturan:
- Tulis singkat: poin-poin, bukan paragraf panjang.
- Setiap keputusan harus punya alasan. Keputusan besar juga dibuat ADR dan di-link di sini.
- Blocker ditulis dengan pemilik dan apa yang dibutuhkan untuk lepas dari blocker.
- Pengujian yang memengaruhi semua role (reboot, restart Docker, matikan NFS) dicatat di sini dengan waktu mulai dan selesai ([CONTRIBUTING §6](../CONTRIBUTING.md#6-aturan-vm-bersama)).
- Jangan menulis secret, password, atau token di sini.

## Template Entri

```markdown
## YYYY-MM-DD (Hari)

**Selesai**
- [Role] Apa yang selesai (link PR/commit, ID tugas WB-x, AC yang lulus)

**Keputusan + alasan**
- Keputusan — alasan (link ADR jika ada)

**Blocker**
- Blocker — pemilik — yang dibutuhkan

**Berikutnya**
- [Role] Rencana kerja berikutnya

**Jendela uji global** (jika ada)
- Waktu, jenis uji, role yang menjalankan
```

## 2026-12-03 (Kamis)

**Selesai**
- [Role C] WB-C2 (branch `feat/php-guestbook-app`): membuat aplikasi PHP minimal di `app/` (`index.php`, file statis `health`, `VERSION`) dan memperbarui `app/README.md`.

**Keputusan + alasan**
- Semua logika aplikasi digabung dalam satu berkas `app/index.php` tanpa aset CDN eksternal dan tanpa session PHP — menjaga backend stateless (BR-3), mencegah endpoint PHP tambahan terekspos di `/srv/web`, dan bekerja di jaringan lab internal tanpa ketergantungan internet (C-6).
- Koneksi `PDO` memakai `connect_timeout=2` dan `ATTR_EMULATE_PREPARES=false` — mencegah halaman utama menggantung saat `db` mati (AC-5.2.5) dan memastikan prepared statement native PostgreSQL (AC-5.2.4).
- Penghitungan panjang karakter UTF-8 memakai fallback `preg_match_all('/./us', ...)` — tetap akurat dengan `VARCHAR(32)`/`VARCHAR(500)` PostgreSQL walau ekstensi `mbstring` tidak dipasang di image web minimal.

**Blocker**
- Uji runtime PHP/PostgreSQL (`AC-5.1.2`, `AC-5.1.4`, `AC-5.1.5`, `AC-5.2.x`) menunggu stack Compose WB-C3/WB-C4 serta Docker/VM karena `php` dan `docker` belum terpasang di laptop lokal — Role C — akan diverifikasi penuh pada gate UG-C.

**Berikutnya**
- [Role C] Review, commit, dan buka PR WB-C2; lanjut ke WB-C3 (PostgreSQL: `pg_hba.conf`, skrip init, service `db` di Compose).

## 2026-11-20 (Jumat)

**Selesai**
- [Role A] PRD ditinjau menyeluruh dan naik ke 1.2-rc; nama produk ditetapkan **Tangguh** (sebelumnya nama kerja LoadLab). Rincian perubahan di [Changelog PRD](PRD-tangguh.md#19-changelog).
- [Role A] Service Contract dipindah dari Lampiran A PRD ke [docs/contracts/service-contract.md](contracts/service-contract.md) dengan perbaikan cacat desain (lihat Changelog).
- [Role A] Struktur repository dibuat: README, CONTRIBUTING, AGENTS, template PR dan issue, CI, [architecture.md](architecture.md), [ADR 0001–0007](adr/README.md), [work-breakdown.md](work-breakdown.md), runbook bootstrap host.

**Keputusan + alasan**
- Service Contract dipisah dari PRD — perubahan antarmuka punya tag dan jalur persetujuan sendiri (`contracts-v1.0`), PRD tetap berisi hal stabil.
- Mode pengembangan `-dev` untuk Role C dan stub tanpa port host — tiga role memakai satu Docker daemon sehingga nama kontrak tidak boleh dipakai dua stack sekaligus ([ADR-0007](adr/0007-parallel-work-stubs-dev-mode.md)).
- Port 443 dimasukkan ke daftar port yang boleh dipublikasikan untuk F-2.7 (v1.1) — draf 1.1 mewajibkan HTTPS tetapi melarang port 443 ([ADR-0004](adr/0004-network-segmentation-firewall.md)).

**Blocker**
- Nilai variabel A.1 (`SRV_IP`, `SUBNET`, `CLIENT_IP`) dan spesifikasi VM belum dikonfirmasi — tim — OQ-2 dijawab sebelum M0.
- Repository GitHub belum dibuat — pemilik repository — buat repo private, atur branch protection ([CONTRIBUTING §11](../CONTRIBUTING.md#11-pengaturan-repository-sekali-oleh-pemilik-repository)).

**Berikutnya**
- [Tim] Jawab OQ-1 sampai OQ-5, OQ-7, OQ-8; assign role; isi `.github/CODEOWNERS`.
- [Role A] WB-A1: konfirmasi variabel A.1, tag `prd-v1.0` dan `contracts-v1.0`, ubah status ADR menjadi `Accepted`.
- [Role B] WB-B1: bootstrap host ([runbook](runbooks/bootstrap-host.md)).
