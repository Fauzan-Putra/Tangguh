# Bab 1. Pendahuluan

## 1.1 Latar Belakang

Situs web yang hanya dilayani satu web server berhenti total ketika proses server itu mati. Konten yang disalin manual ke beberapa server mudah berbeda isinya. Tanpa DNS internal, layanan hanya bisa diakses lewat alamat IP. Tanpa pemisahan jaringan, database ikut terlihat dari jaringan lab.

Proyek ini menjawab masalah itu dengan sumber daya yang tersedia untuk praktikum: **satu VPS kampus** (Ubuntu 24.04.5 LTS, 2 core, 7,8 GiB RAM, IP `10.33.109.83`) yang dipakai bersama oleh tiga anggota tim.

## 1.2 Tangguh

Tangguh adalah platform web hosting yang menjaga ketersediaan di tingkat layanan. Setiap komponen berjalan dalam container Docker yang terpisah dan terhubung lewat dua jaringan Docker:

| Komponen | Fungsi | Berjalan sebagai |
|---|---|---|
| Bind9 | DNS internal `tangguh.internal` | Container `dns` |
| HAProxy | Load balancer HTTP, health check, failover, statistik | Container `haproxy` |
| Apache + PHP (2 instance) | Aplikasi demo: halaman status, `/health`, buku tamu | Container `backend1`, `backend2` |
| PostgreSQL 17 | Data buku tamu | Container `db` |
| NFS Server | Sumber tunggal konten web (`/srv/web`) | Native di host |
| UFW + `DOCKER-USER` | Firewall host dan port container | Host |

Pengunjung membuka `http://www.tangguh.internal/`. Nama itu di-resolve oleh Bind9 ke `10.33.109.83`. HAProxy membagi request secara bergantian ke kedua backend dan mengeluarkan backend yang gagal health check. Kedua backend membaca konten yang sama dari NFS (read-only) dan menyimpan buku tamu di satu PostgreSQL. Akibatnya, pengunjung tidak melihat perbedaan antar backend dan situs tetap jalan ketika satu backend mati.

## 1.3 Tujuan

| ID | Tujuan | Target terukur |
|---|---|---|
| G1 | Situs tetap tersedia saat satu backend gagal | ≥ 99% request HTTP 200 selama uji 60 detik; backend ditandai DOWN ≤ 10 detik (T-1) |
| G2 | Trafik dibagi merata ke dua backend | 45–55% per backend dari 100 request (T-2) |
| G3 | Konten identik dan data konsisten | Perubahan konten terlihat di kedua backend ≤ 5 detik (T-3); entri buku tamu terlihat di kedua backend (T-4) |
| G4 | Akses lewat nama domain internal | Semua record `tangguh.internal` ter-resolve benar (T-8) |
| G5 | Layanan internal tidak terekspos | Hanya port 53, 80, 8404 yang dipublikasikan, dan hanya untuk jaringan klien kampus |
| G6 | Dapat dibangun ulang | Seluruh stack didefinisikan di Docker Compose dan skrip di repository |
| G7 | Tiga anggota bekerja paralel | Kontrak layanan, stub, dan gerbang uji per role |

Target lengkap, termasuk pemulihan setelah reboot (T-5) dan uji beban (T-7), ada di [PRD §3.2](../PRD-tangguh.md#32-sasaran-terukur). Hasilnya dibahas di Bab 6.

## 1.4 Ruang Lingkup

**Termasuk:** DNS internal, load balancing dan failover dua backend, penyimpanan konten terpusat lewat NFS, database dalam container dengan volume persisten, dua jaringan Docker (`tangguh_front`, `tangguh_data` yang `internal`), firewall host, skrip inventaris dan smoke test, runbook, dan laporan ini.

**Tidak termasuk:** ketahanan terhadap kegagalan host (hanya satu VPS), HA untuk HAProxy, Bind9, NFS, dan PostgreSQL, orkestrator (Swarm/Kubernetes), stack monitoring terpisah, dan akses dari internet. Keterbatasan ini dibahas di Bab 9.

## 1.5 Pembagian Peran

| Role | Anggota | Tanggung jawab |
|---|---|---|
| A — Network & Traffic Engineer | Fauzan (`@Fauzan-Putra`) | Bind9, HAProxy, stub backend, skrip uji, kontrak layanan, kompilasi laporan |
| B — Platform & Storage Engineer | Rejica (`@Rejica`) | Bootstrap host, NFS Server, firewall, boot order, inventaris |
| C — Data & Web Engineer | Dzikra (`@jikra911`) | PostgreSQL, image `tangguh-web`, backend, aplikasi PHP |

## 1.6 Metode Kerja

- **Kontrak dulu.** Alamat, port, nama container, opsi NFS, dan skema database ditulis di [Service Contract](../contracts/service-contract.md) dan dibekukan (tag `contracts-v1.0`). Setiap role bekerja terhadap kontrak, bukan menunggu pekerjaan role lain.
- **Stub dan gerbang uji.** Role A menguji HAProxy terhadap backend tiruan sebelum backend asli siap. Setiap role lulus Unit Gate (UG-A/B/C) sendiri, lalu sistem digabung bertahap lewat Integration Gate IG-1 sampai IG-5.
- **Semua sebagai kode.** Konfigurasi layanan, firewall, dan NFS ada di repository [github.com/Fauzan-Putra/Tangguh](https://github.com/Fauzan-Putra/Tangguh). Perubahan masuk lewat pull request dengan review dan CI (ShellCheck, hadolint, `named-checkconf`, `haproxy -c`, `docker compose config`, gitleaks).
- **Bukti tercatat.** Keluaran uji disimpan di `evidence/`, keputusan di ADR, dan kemajuan harian di `docs/PROGRESS.md`.

## 1.7 Sistematika Laporan

| Bab | Isi |
|---|---|
| 2 | Arsitektur: topologi, alur trafik, segmentasi jaringan, keputusan desain |
| 3 | Role A: DNS dan load balancing |
| 4 | Role B: platform, NFS, firewall |
| 5 | Role C: database, image web, aplikasi |
| 6 | Hasil uji terintegrasi di VPS |
| 7 | Inventaris layanan |
| 8 | Masalah dan penyelesaian |
| 9 | Keterbatasan dan pengembangan lanjutan |
