# Product Requirements Document (PRD) — Tangguh

## Platform Web Hosting Berketersediaan Tinggi Berbasis Container dengan Load Balancing dan Penyimpanan Terpusat pada Satu Ubuntu Server

> **Nama produk:** **Tangguh** (ditetapkan 20 November 2026). Dalam bahasa Indonesia, "tangguh" berarti kuat dan tahan banting, sesuai nilai utama produk: situs tetap melayani pengunjung walau salah satu komponen gagal. Semua identifier teknis (domain internal, nama container, nama database, path) diturunkan dari satu konvensi `project_name` (default `tangguh`, lihat [Service Contract A.8](contracts/service-contract.md#a8-konvensi)). Mengganti nama berarti search-and-replace satu kata, lalu change request ([§15](#15-change-control)) karena nama container dan path termasuk kontrak.

| Atribut | Nilai |
|---|---|
| Versi dokumen | **1.2 (freeze `prd-v1.0`, 9 Desember 2026)** |
| Tanggal | 20 November 2026 |
| Status | Frozen. Perubahan hanya lewat change request ([§15](#15-change-control)) |
| Konteks | Proyek semester praktikum Administrasi dan Manajemen Jaringan |
| Pemilik dokumen | Role A (Network & Traffic Engineer): Fauzan (`@Fauzan-Putra`) |
| Dokumen pendamping | [Service Contract](contracts/service-contract.md), [Arsitektur](architecture.md), [ADR](adr/README.md), [Work Breakdown](work-breakdown.md) |
| Tim | 3 anggota, 3 role (lihat [§11](#11-roles--ownership)) |
| Target selesai | Kamis, 10 Desember 2026 pukul 23.59 WIB (OQ-1) |
| Draf sebelumnya | 1.1-draft (20 Nov 2026), digantikan oleh versi ini; salinan di [archive/](archive/PRD-loadlab-v1.1-draft.md) (lihat [§19](#19-changelog)) |

> **Aturan isi PRD:** PRD ini berisi hal yang stabil, yaitu *apa* yang dibangun, *kenapa*, dan *siapa memiliki apa*. Alamat, port, nama container, path, dan skema yang menjadi antarmuka antar-role berada di [Service Contract](contracts/service-contract.md) (sebelumnya Service Contract). Dokumen itu menjadi dasar kerja paralel, dibekukan dengan tag `contracts-v1.0`, dan perubahannya tunduk pada change control ([§15](#15-change-control)). Angka teknis yang mudah disetel ada di [architecture.md §3](architecture.md#3-angka-kunci-single-source-of-truth). Isi file konfigurasi final dan versi image berada di `configs/`, `compose/`, dan `docs/runbooks/`.

---

## Daftar Isi

1. [Ringkasan](#1-ringkasan)
2. [Latar Belakang & Masalah](#2-latar-belakang--masalah)
3. [Tujuan & Sasaran Terukur](#3-tujuan--sasaran-terukur)
4. [Scope & Non-Goals](#4-scope--non-goals)
5. [Personas](#5-personas)
6. [Fitur](#6-fitur)
7. [User Stories & Acceptance Criteria](#7-user-stories--acceptance-criteria)
8. [Non-Functional Requirements](#8-non-functional-requirements-nfr)
9. [Constraints](#9-constraints)
10. [Arsitektur Logis (Ringkas)](#10-arsitektur-logis-ringkas)
11. [Roles & Ownership](#11-roles--ownership)
12. [Milestones](#12-milestones)
13. [Risiko & Mitigasi](#13-risiko--mitigasi)
14. [Success Metrics & SLO](#14-success-metrics--slo)
15. [Change Control](#15-change-control)
16. [Open Questions & Decision Log](#16-open-questions--decision-log)
17. [Glossary](#17-glossary)
18. [Referensi](#18-referensi)
19. [Changelog](#19-changelog)
- [Service Contract (dokumen terpisah)](contracts/service-contract.md)
- [Lampiran B — Skenario Demo](#lampiran-b--skenario-demo)

---

## 1. Ringkasan

Tangguh adalah platform web hosting yang menjaga ketersediaan di tingkat layanan, dijalankan pada **satu Ubuntu Server**. Setiap komponen dipisahkan menjadi container Docker yang terhubung lewat jaringan Docker terisolasi: **Bind9** (DNS internal), **HAProxy** (load balancer), dua **backend web** (Apache + PHP), dan **PostgreSQL**. **NFS Server** berjalan native di host sebagai sumber tunggal konten yang dibaca kedua backend. Trafik klien dibagi HAProxy ke dua backend; jika satu backend berhenti, HAProxy mengeluarkannya dari pool secara otomatis dan situs tetap melayani pengunjung.

Karena seluruh sistem berada di satu host, Tangguh tidak menangani kegagalan host itu sendiri ([§4.2](#42-non-goals--wont)). Nilai yang dibuktikan adalah ketersediaan di tingkat layanan, pemisahan tanggung jawab antar-komponen, keamanan jaringan antar-layanan, dan reproduksibilitas lewat Docker Compose.

| Komponen | Fungsi | Dijalankan sebagai | Pemilik |
|---|---|---|---|
| Bind9 | DNS internal `tangguh.internal` | Container `dns` | Role A |
| HAProxy | Load balancer, health check, statistik | Container `haproxy` | Role A |
| Backend web (2 instance) | Apache + PHP, aplikasi demo | Container `backend1`, `backend2` | Role C |
| PostgreSQL | Database aplikasi | Container `db` | Role C |
| NFS Server | Sumber tunggal konten | Native (kernel NFS) di host | Role B |
| Docker Engine + Compose, UFW | Platform dan keamanan host | Host | Role B |

Pekerjaan dibagi kepada tiga anggota sehingga **setiap anggota menyelesaikan bagiannya sendiri tanpa menunggu anggota lain**. Kuncinya adalah kontrak layanan yang dibekukan di awal (Service Contract), satu stack Docker Compose per role, stub untuk setiap ketergantungan, dan satu titik integrasi di akhir ([§11](#11-roles--ownership)).

## 2. Latar Belakang & Masalah

- Web server tunggal adalah *single point of failure* pada level layanan: satu proses mati berarti situs tidak dapat diakses.
- Jika konten disalin manual ke tiap server, isi situs mudah berbeda antar server (inkonsistensi).
- Tanpa DNS internal, layanan hanya bisa diakses lewat alamat IP yang sulit diingat dan sulit dipindahkan.
- Tanpa pemisahan jaringan, database dan backend dapat terekspos langsung ke jaringan lab, sehingga permukaan serangan lebih luas dari yang diperlukan.
- Dengan hanya satu VM, beberapa layanan dan tiga anggota tim harus berbagi satu host. Container Docker memberi isolasi proses, jaringan, dan siklus hidup yang terpisah sehingga layanan dapat dikembangkan, dijalankan ulang, dan dibangun ulang tanpa saling mengganggu.

## 3. Tujuan & Sasaran Terukur

### 3.1 Tujuan Produk

- **G1.** Situs tetap tersedia ketika salah satu backend gagal (failover otomatis).
- **G2.** Trafik dibagi merata ke minimal dua backend.
- **G3.** Semua backend menyajikan konten identik dari satu sumber (NFS), dan data aplikasi konsisten karena disimpan di satu PostgreSQL.
- **G4.** Semua layanan yang menghadap klien dapat diakses lewat nama domain internal (Bind9).
- **G5.** Layanan internal (backend, database) tidak terekspos ke jaringan lab; hanya port yang memang diperlukan yang dipublikasikan, dan batasannya tetap berlaku setelah reboot.
- **G6.** Seluruh stack dapat dibangun ulang secara konsisten lewat Docker Compose dan runbook host.
- **G7.** Setiap anggota dapat menyelesaikan bagiannya secara paralel, lalu seluruhnya terintegrasi pada satu titik integrasi.

### 3.2 Sasaran Terukur

Semua sasaran punya metode pengukuran di [§8](#8-non-functional-requirements-nfr) dan [§14](#14-success-metrics--slo).

| ID | Sasaran | Target |
|---|---|---|
| T-1 | Ketersediaan saat satu backend dimatikan | ≥ 99% request HTTP 200 selama uji 60 detik; backend ditandai DOWN ≤ 10 detik |
| T-2 | Pembagian beban (2 backend, bobot sama) | 45–55% request per backend dari 100 request |
| T-3 | Propagasi perubahan konten (NFS → kedua backend) | ≤ 5 detik |
| T-4 | Konsistensi data aplikasi | 100% entri yang ditulis lewat satu backend tampil di backend lain |
| T-5 | Pemulihan setelah reboot VM | Semua container `running` dan volume NFS terpasang ≤ 3 menit tanpa intervensi |
| T-6 | Reproduksibilitas | Stack dibangun ulang pada VM bersih ≤ 30 menit (image sudah tersedia lokal) |
| T-7 | Uji beban `ab -l -n 1000 -c 20` (`-l` agar panjang respons dinamis tidak dihitung gagal) | 0 request gagal; p95 < 1 detik |
| T-8 | Resolusi DNS | 100% record di Service Contract A.2 ter-resolve benar |

## 4. Scope & Non-Goals

### 4.1 In Scope

- Satu domain internal `tangguh.internal` yang dilayani Bind9 (zona forward, dan reverse sebagai Should).
- Tiga role yang bekerja paralel pada satu Docker daemon bersama, dengan kontrak layanan, stub, mode pengembangan terisolasi, dan gerbang uji ([§11](#11-roles--ownership)).
- HAProxy sebagai load balancer HTTP (L7) dengan health check, failover, dan halaman statistik.
- Dua container backend (Apache + PHP) dengan aplikasi demo: halaman status, endpoint `/health`, dan buku tamu.
- NFS Server native di host sebagai sumber tunggal konten, dikonsumsi backend lewat Docker volume bertipe NFS (read-only).
- PostgreSQL dalam container dengan volume persisten.
- Dua jaringan Docker terpisah (`tangguh_front`, `tangguh_data`), firewall UFW dengan aturan `DOCKER-USER`, hardening SSH dasar, backup terjadwal (Should), skrip inventaris layanan dan smoke test.
- Laporan proyek, slide presentasi, skrip demo, dan diagram topologi.

### 4.2 Non-Goals / Won't

| Item | Alasan |
|---|---|
| Ketahanan terhadap kegagalan host (VM mati, disk rusak) | Hanya satu VM. Keterbatasan ini dianalisis di laporan beserta pengembangan lanjutan (multi-host, replikasi). |
| HA untuk HAProxy, Bind9, NFS, dan PostgreSQL (Keepalived, DNS sekunder, replikasi) | Di luar scope dan sumber daya satu VM. Dibahas sebagai pengembangan lanjutan. |
| Orkestrator (Docker Swarm, Kubernetes) | Docker Compose cukup untuk satu host. |
| Stack monitoring terpisah (Prometheus, Grafana, Zabbix) | Statistik HAProxy, log container, dan skrip inventaris cukup untuk scope ini. |
| WAF, IDS/IPS, SIEM | Di luar tema ketersediaan dan penyimpanan terpusat. |
| PKI penuh dan sertifikat publik (Let's Encrypt) | Jaringan lab internal tanpa domain publik. HTTPS memakai sertifikat self-signed (Should). |
| CMS, penyimpanan file pengguna, mail server | Aplikasi demo cukup untuk membuktikan arsitektur. |
| Akses dari internet | Lab bersifat internal. |

## 5. Personas

### Persona 1: Rina (21 tahun, pengunjung situs)
- Membuka situs lewat nama domain dan mengisi buku tamu.
- Butuh situs yang selalu bisa dibuka, tanpa tahu ada berapa server di belakangnya.

### Persona 2: Bima (22 tahun, administrator jaringan)
- Mengelola seluruh stack lewat SSH.
- Butuh satu tempat untuk memperbarui konten, melihat status backend secara real-time, dan memulihkan layanan dengan cepat.

### Persona 3: Reviewer Teknis
- Memeriksa bahwa sistem benar-benar berjalan sesuai rancangan.
- Butuh bukti yang mudah diperiksa: status container, port yang terbuka, hasil uji failover, dan demo singkat yang meyakinkan.

## 6. Fitur

### 6.1 Model Akses

| Aktor | Siapa | Boleh | Tidak boleh |
|---|---|---|---|
| `admin` | Anggota tim dan reviewer dengan akses SSH (sudo, grup `docker`) | Mengonfigurasi stack, mengubah konten di `/srv/web` (lewat `sudo`, karena pemiliknya `33:33`), melihat halaman statistik | - |
| `client` | Pengunjung (browser/curl) dari subnet lab | Membuka situs dan mengirim entri buku tamu | Mengakses backend, database, atau NFS secara langsung |
| `backend` | Container Apache (aktor sistem) | Membaca konten dari volume NFS (read-only); membaca/menulis tabel `guestbook` | Menulis ke konten, mengubah skema database |

### 6.2 Aturan Bisnis

- **BR-1.** Semua backend menyajikan konten dari satu sumber yang sama: export NFS `/srv/web`. Image backend hanya berisi runtime (Apache, PHP), bukan konten.
- **BR-2.** Konten hanya diubah oleh `admin` di host (direktori `/srv/web`). Backend memount volume NFS secara read-only.
- **BR-3.** Backend bersifat stateless: tidak ada data aplikasi atau sesi di *writable layer* container. Seluruh data aplikasi ada di PostgreSQL, yang disimpan di volume bernama `pgdata` dan dideklarasikan `external` (dibuat Role B saat bootstrap) agar tidak terhapus tak sengaja oleh `docker compose down -v`.
- **BR-4.** HAProxy menandai backend DOWN setelah 3 health check gagal berturut-turut (interval 2 detik) dan UP kembali setelah 2 berhasil berturut-turut. Request yang gagal tersambung diteruskan ulang ke backend lain (*redispatch*).
- **BR-5.** Jika semua backend DOWN, HAProxy mengembalikan HTTP 503 (halaman kustom pada v1.1), bukan timeout koneksi.
- **BR-6.** Health check `/health` memeriksa proses web dan keterjangkauan konten (file ada di volume NFS), tetapi **tidak** memeriksa database. Dengan begitu gangguan database tidak mengeluarkan semua backend sekaligus.
- **BR-7.** Isolasi jaringan: hanya port 53 (UDP/TCP), 80, 8404, dan 443 (hanya setelah F-2.7 aktif) pada `SRV_IP` yang dipublikasikan ke jaringan lab, dan hanya `SUBNET` yang boleh mengaksesnya. Backend dan PostgreSQL tidak dipublikasikan (backend hanya di loopback `127.0.0.1` untuk debug). Jaringan `tangguh_data` bersifat internal. NFS hanya menerima mount dari host Docker (`SRV_IP`). Aturan firewall bertahan setelah reboot dan restart Docker.
- **BR-8.** Semua container memakai restart policy `unless-stopped`, image dengan versi yang di-pin (bukan `latest`), dan rotasi log (`json-file`, `max-size` 10m, `max-file` 3) agar log tidak memenuhi disk VM. Layanan Docker dimulai setelah `nfs-server`.
- **BR-9.** Rahasia (password database, kredensial halaman statistik, kunci privat TLS) disimpan di luar repository: `/etc/tangguh/secrets/` dan `/etc/tangguh/tls/`. Rahasia diinjeksi ke container lewat Docker secret (file) atau `env_file`, sesuai [Service Contract A.8](contracts/service-contract.md#a8-konvensi). Rahasia tidak ada di repository, image, laporan, atau tangkapan layar.
- **BR-10.** Tidak ada container `privileged` dan tidak ada mount `docker.sock` ke container aplikasi.
- **BR-11.** Docker daemon dipakai bersama oleh tiga role, sehingga nama container, jaringan, volume, dan port host adalah namespace global. Nama yang ditetapkan di Service Contract hanya dipakai oleh stack terintegrasi atau stub. Sumber daya pengembangan dan pengujian memakai sufiks `-dev` atau `_test` ([Service Contract A.9](contracts/service-contract.md#a9-namespace-dan-mode-pengembangan)). Perintah yang menyentuh sumber daya milik role lain dilarang ([CONTRIBUTING §6](../CONTRIBUTING.md#6-aturan-vm-bersama)).

### 6.3 Daftar Fitur

Kolom **Rilis**: v1.0 (Must, wajib lulus di Integration Gate) atau v1.1 (Should, dikerjakan setelah semua Must lulus). Prioritas memakai MoSCoW. Kolom **Role** menunjukkan pemilik fitur.

#### F-1 Name Resolution (DNS)

| ID | Fitur | Prioritas | Rilis | Role |
|---|---|---|---|---|
| F-1.1 | Bind9 dalam container dengan zona forward `tangguh.internal` dan record sesuai Service Contract A.2 | Must | v1.0 | A |
| F-1.2 | Zona reverse untuk subnet lab | Should | v1.1 | A |
| F-1.3 | Forwarder ke DNS upstream agar klien tetap bisa me-resolve domain eksternal | Should | v1.1 | A |
| F-1.4 | Rekursi hanya diizinkan untuk subnet lab | Should | v1.1 | A |

#### F-2 Load Balancing

| ID | Fitur | Prioritas | Rilis | Role |
|---|---|---|---|---|
| F-2.1 | Round-robin ke 2 backend lewat satu alamat `www.tangguh.internal` | Must | v1.0 | A |
| F-2.2 | Health check otomatis dan failover/recovery backend | Must | v1.0 | A |
| F-2.3 | Halaman statistik HAProxy dengan autentikasi | Must | v1.0 | A |
| F-2.4 | Meneruskan IP klien asli ke backend (`X-Forwarded-For`) | Must | v1.0 | A |
| F-2.5 | Halaman HTTP 503 kustom saat semua backend DOWN | Should | v1.1 | A |
| F-2.6 | Weighted balancing (mis. bobot 3:1) | Should | v1.1 | A |
| F-2.7 | HTTPS di HAProxy (port 443, sertifikat self-signed, kunci privat di `/etc/tangguh/tls/`) dan redirect HTTP→HTTPS | Should | v1.1 | A |
| F-2.8 | Sticky session berbasis cookie | Could | — | A |

#### F-3 Penyimpanan Terpusat (NFS)

| ID | Fitur | Prioritas | Rilis | Role |
|---|---|---|---|---|
| F-3.1 | NFS Server native: export `/srv/web` read-only, hanya ke host Docker (`root_squash`) | Must | v1.0 | B |
| F-3.2 | Docker volume `web_content` bertipe NFS (`ro`, `hard`, `actimeo=1`) yang di-mount kedua backend pada `/var/www/lab` | Must | v1.0 | B (spesifikasi), C (pemakaian) |
| F-3.3 | Backup konten terjadwal (rsync + cron) ke `/srv/backup/web` | Should | v1.1 | B |

#### F-4 Database

| ID | Fitur | Prioritas | Rilis | Role |
|---|---|---|---|---|
| F-4.1 | PostgreSQL dalam container `db` dengan volume persisten `pgdata`; database `tangguh` dan user `tangguh_app` dengan hak minimal | Must | v1.0 | C |
| F-4.2 | Akses hanya dari container backend lewat jaringan internal `tangguh_data` dan `pg_hba.conf` (scram-sha-256); tidak dipublikasikan ke host | Must | v1.0 | C |
| F-4.3 | Tabel `guestbook` sesuai skema Service Contract A.4 | Must | v1.0 | C |
| F-4.4 | Backup terjadwal `pg_dump` (cron, simpan 7 terbaru) | Should | v1.1 | C |
| F-4.5 | Prosedur restore yang teruji | Should | v1.1 | C |

#### F-5 Web Backend & Aplikasi

| ID | Fitur | Prioritas | Rilis | Role |
|---|---|---|---|---|
| F-5.1 | Dua container backend independen (`backend1`, `backend2`) dari satu image `tangguh-web` yang dibangun dari Dockerfile di repository | Must | v1.0 | C |
| F-5.2 | Halaman utama menampilkan nama backend, hostname container, waktu server, dan versi konten | Must | v1.0 | C |
| F-5.3 | Endpoint `/health` (HTTP 200 jika sehat) dan header respons `X-Backend` | Must | v1.0 | C |
| F-5.4 | Buku tamu: form kirim entri dan daftar 10 entri terbaru dari PostgreSQL | Must | v1.0 | C |

#### F-6 Platform, Keamanan & Operasi

| ID | Fitur | Prioritas | Rilis | Role |
|---|---|---|---|---|
| F-6.1 | Bootstrap host: IP statis, Docker Engine + Compose v2, paket `nfs-kernel-server` dan `nfs-common`, akses user, jaringan Docker, volume `pgdata`, direktori rahasia dan TLS, pin versi image | Must | v1.0 | B |
| F-6.2 | Firewall UFW default deny dan aturan `DOCKER-USER` (persisten setelah reboot dan restart Docker) untuk port yang dipublikasikan container | Must | v1.0 | B |
| F-6.3 | Hardening SSH dasar (tanpa login root) | Should | v1.1 | B |
| F-6.4 | Restart policy semua container dan urutan boot (Docker setelah `nfs-server`) | Must | v1.0 | B (urutan boot), A/C (restart policy di stack masing-masing) |
| F-6.5 | Skrip inventaris layanan (`tools/inventory.sh`) sebagai bukti laporan | Must | v1.0 | B |
| F-6.6 | Smoke test otomatis (`tests/smoke-test.sh`) untuk DNS, distribusi, health, propagasi, database | Must | v1.0 | A |
| F-6.7 | Uji beban `ab -l` untuk 1 backend vs 2 backend | Should | v1.1 | A |
| F-6.8 | Batas memori/CPU per container | Should | v1.1 | A, C (stack masing-masing) |

#### F-7 Deliverable

| ID | Fitur | Prioritas | Rilis | Role |
|---|---|---|---|---|
| F-7.1 | Laporan proyek: satu bab per role, dikompilasi Role A | Must | v1.0 | A, B, C |
| F-7.2 | Slide presentasi | Must | v1.0 | A, B, C |
| F-7.3 | Skrip demo dan gladi ([Lampiran B](#lampiran-b--skenario-demo)) | Must | v1.0 | A |
| F-7.4 | Diagram topologi dan alur trafik | Must | v1.0 | A |

#### Won't

Ketahanan terhadap kegagalan host, HA untuk HAProxy/Bind9/NFS/PostgreSQL, orkestrator, stack monitoring terpisah, WAF/IDS/SIEM (lihat [§4.2](#42-non-goals--wont)).

### 6.4 Perilaku Saat Komponen Gagal (Graceful Degradation)

| Komponen yang gagal | Dampak | Perilaku yang diharapkan |
|---|---|---|
| Satu container backend | Tidak terlihat oleh pengunjung | HAProxy menandai DOWN ≤ 10 detik dan menyalurkan trafik ke backend lain |
| Semua backend | Situs tidak dapat dilayani | HAProxy menjawab HTTP 503 (bukan timeout); halaman statistik tetap bisa dibuka |
| Container `db` | Hanya buku tamu terdampak | Halaman utama dan `/health` tetap HTTP 200; area buku tamu menampilkan "Buku tamu sedang tidak tersedia" |
| NFS Server | Konten tidak dapat dibaca | Mount `hard` membuat akses tertahan; `/health` gagal merespons sehingga HAProxy mengeluarkan backend (503). Pulih otomatis setelah NFS kembali. |
| Container `haproxy` | Seluruh situs tidak dapat diakses | Restart policy menjalankannya kembali; selama belum pulih, ini *single point of failure* yang dibahas di laporan |
| Container `dns` | Akses lewat nama gagal; akses lewat IP tetap berjalan | Restart policy menjalankannya kembali; DNS sekunder dibahas sebagai pengembangan lanjutan |
| Reboot VM | Semua layanan berhenti sesaat | Semua container dan volume NFS kembali otomatis ≤ 3 menit (T-5) |
| VM mati | Seluruh sistem mati | Di luar scope ([§4.2](#42-non-goals--wont)) |

## 7. User Stories & Acceptance Criteria

Setiap fitur Must dan Should tercakup oleh satu user story. Acceptance criteria (AC) ditulis dalam format Given/When/Then dan dapat dites dengan perintah di terminal. Nilai (IP, port, nama container) mengacu ke [Service Contract](contracts/service-contract.md). Perintah `docker` dijalankan di host. Di mana AC berbunyi "klien lab" atau "`CLIENT_IP`", pengujinya adalah mesin di `SUBNET` selain `SRV_IP`. Selama M1 sampai IG-2, nama `backend1`/`backend2` pada AC yang menguji backend Role C dibaca sebagai `backend1-dev`/`backend2-dev` ([Service Contract A.9](contracts/service-contract.md#a9-namespace-dan-mode-pengembangan)).

### Epic 1: Name Resolution

**US-1.1 (F-1.1)** — Sebagai klien, saya ingin mengakses layanan lewat nama domain agar tidak perlu menghafal IP.
- **AC-1.1.1** Given klien memakai DNS server lab (`SRV_IP`), When menjalankan `nslookup www.tangguh.internal`, Then jawaban berisi A record dengan IP sesuai Service Contract A.2.
- **AC-1.1.2** Given semua record pada Service Contract A.2, When setiap record di-query dengan `dig +short`, Then 100% menghasilkan IP yang benar (T-8).
- **AC-1.1.3** Given nama yang tidak ada (`xyz.tangguh.internal`), When di-query, Then dijawab `NXDOMAIN`, bukan timeout.
- **AC-1.1.4** Given konfigurasi Bind9 final, When `docker exec dns named-checkconf` dan `named-checkzone` dijalankan, Then keduanya tanpa error.

**US-1.2 (F-1.2, Should)** — Sebagai admin, saya ingin reverse lookup agar log dan diagnosis menampilkan nama host.
- **AC-1.2.1** Given zona reverse aktif, When `dig -x <SRV_IP> +short`, Then hasilnya nama host server dalam domain `tangguh.internal`.

**US-1.3 (F-1.3, F-1.4, Should)** — Sebagai admin, saya ingin DNS lab tetap berguna untuk domain luar tanpa menjadi open resolver.
- **AC-1.3.1** Given jaringan lab punya akses internet, When klien lab me-resolve domain eksternal lewat DNS lab, Then jawaban diterima (forwarder berfungsi).
- **AC-1.3.2** Given query rekursif untuk domain eksternal dari sumber di luar `SUBNET` (mis. container uji di jaringan Docker lain), When dikirim ke `SRV_IP:53`, Then dijawab `REFUSED`.

### Epic 2: Load Balancing

**US-2.1 (F-2.1, F-2.4)** — Sebagai pengunjung, saya ingin satu alamat yang membagi beban ke beberapa server agar situs tetap cepat.
- **AC-2.1.1** Given kedua backend UP, When 100 request berurutan dikirim ke `http://www.tangguh.internal/`, Then masing-masing backend menerima 45–55 request (T-2), terbukti dari header `X-Backend`.
- **AC-2.1.2** Given kedua backend UP, When dua request berurutan dikirim, Then header `X-Backend` bergantian antara `backend-1` dan `backend-2`.
- **AC-2.1.3** Given request dari klien `CLIENT_IP`, When dicek dengan `docker logs backend1` / `backend2`, Then `CLIENT_IP` tercatat lewat header `X-Forwarded-For` (bukan hanya IP HAProxy).

**US-2.2 (F-2.2)** — Sebagai pengunjung, saya ingin situs tetap terbuka walau salah satu server mati.
- **AC-2.2.1** Given kedua backend UP dan klien mengirim 1 request tiap 0,2 detik selama 60 detik, When `docker stop backend1` dijalankan pada detik ke-20, Then ≥ 99% request tetap HTTP 200 (T-1) dan backend1 ditandai DOWN ≤ 10 detik.
- **AC-2.2.2** Given backend1 DOWN, When `docker start backend1` dijalankan, Then ditandai UP ≤ 10 detik dan kembali menerima trafik.
- **AC-2.2.3** Given semua backend dihentikan, When klien membuka situs, Then respons HTTP 503 diterima (bukan timeout koneksi).
- **AC-2.2.4** Given container backend dibuat ulang (mis. `docker compose up -d --force-recreate`) dan mendapat IP baru, When HAProxy berjalan, Then HAProxy mengenali backend ≤ 10 detik tanpa restart HAProxy (resolver Docker, Service Contract A.6).

**US-2.3 (F-2.3)** — Sebagai admin, saya ingin melihat status backend secara real-time agar cepat mendiagnosis masalah.
- **AC-2.3.1** Given halaman `http://stats.tangguh.internal:8404/stats`, When dibuka tanpa kredensial, Then respons HTTP 401; dengan kredensial benar, halaman menampilkan kedua backend berstatus UP.
- **AC-2.3.2** Given satu backend dihentikan, When halaman statistik dimuat ulang, Then backend tersebut tampil DOWN ≤ 10 detik setelah dihentikan.

**US-2.4 (F-2.5, Should)** — Sebagai pengunjung, saya ingin pesan yang jelas saat layanan down.
- **AC-2.4.1** Given semua backend DOWN, When situs dibuka, Then respons HTTP 503 dengan isi "Layanan sedang dalam pemeliharaan".

**US-2.5 (F-2.6, Should)** — Sebagai admin, saya ingin mengatur proporsi trafik agar server yang lebih kuat menerima lebih banyak beban.
- **AC-2.5.1** Given bobot backend1:backend2 = 3:1, When 100 request dikirim, Then backend1 menerima 70–80 request.

**US-2.6 (F-2.7, Should)** — Sebagai pengunjung, saya ingin koneksi terenkripsi.
- **AC-2.6.1** Given HTTPS aktif (port 443 dipublikasikan dan diizinkan di `DOCKER-USER`), When `curl -k -I https://www.tangguh.internal/`, Then HTTP 200 dengan TLS ≥ 1.2.
- **AC-2.6.2** Given request ke `http://www.tangguh.internal/`, When dikirim, Then dialihkan (301) ke HTTPS.

### Epic 3: Penyimpanan Terpusat

**US-3.1 (F-3.1)** — Sebagai admin, saya ingin satu sumber konten yang aman agar semua backend selalu identik.
- **AC-3.1.1** Given export aktif, When `exportfs -v` dijalankan di host, Then `/srv/web` hanya diekspor ke `SRV_IP` dengan opsi `ro` dan `root_squash`.
- **AC-3.1.2** Given klien dengan IP selain host Docker (`CLIENT_IP`), When mencoba `mount` ke `SRV_IP:/srv/web`, Then ditolak (`access denied`) atau tidak terjangkau.
- **AC-3.1.3** Given backend berjalan, When `docker exec backend1 touch /var/www/lab/x`, Then gagal dengan `Read-only file system`.

**US-3.2 (F-3.2)** — Sebagai admin, saya ingin perubahan konten tampil di semua backend dengan cepat.
- **AC-3.2.1** Given file dibuat atau diubah di `/srv/web` pada host, When diperiksa dengan `curl` ke `127.0.0.1:8081` dan `127.0.0.1:8082`, Then perubahan terlihat di kedua backend ≤ 5 detik (T-3).
- **AC-3.2.2** Given volume `web_content`, When `docker volume inspect web_content`, Then `driver_opts` memuat tipe `nfs` dan opsi `ro`, `hard`, `actimeo=1`.

**US-3.3 (F-3.3, Should)** — Sebagai admin, saya ingin backup konten otomatis.
- **AC-3.3.1** Given job cron backup, When dijalankan, Then `diff -r /srv/web /srv/backup/web` tidak menunjukkan perbedaan.

### Epic 4: Database

**US-4.1 (F-4.1, F-4.3)** — Sebagai backend, saya ingin database dengan hak minimal dan data yang awet agar aplikasi berjalan aman.
- **AC-4.1.1** Given container `db` berjalan, When container klien sekali pakai di jaringan `tangguh_data` menjalankan `psql -h db -U tangguh_app -d tangguh -c '\dt'` (perintah lengkap di runbook), Then tabel `guestbook` tampil.
- **AC-4.1.2** Given koneksi sebagai `tangguh_app` dari klien yang sama, When mencoba `DELETE`, `DROP TABLE`, atau `CREATE ROLE`, Then ditolak (`permission denied`); hanya `SELECT` dan `INSERT` pada `guestbook` yang diizinkan.
- **AC-4.1.3** Given entri sudah tersimpan di `guestbook`, When container `db` dihapus (`docker rm -f db`) lalu dibuat ulang dari Compose, Then entri tetap ada (volume `pgdata`).

**US-4.2 (F-4.2)** — Sebagai admin, saya ingin database tidak bisa diakses dari luar jaringan aplikasi.
- **AC-4.2.1** Given `CLIENT_IP`, When mencoba terhubung ke port 5432 pada `SRV_IP`, Then ditolak atau timeout (port tidak dipublikasikan).
- **AC-4.2.2** Given koneksi dari container backend dengan password salah, When mencoba terhubung, Then ditolak.
- **AC-4.2.3** Given `pg_hba.conf` aktif, When diperiksa, Then tidak ada entri `trust`; satu-satunya entri `host` adalah `tangguh_app` ke database `tangguh` dari subnet `tangguh_data` (`scram-sha-256`); entri `local` hanya untuk user `postgres` dengan metode `peer`.
- **AC-4.2.4** Given container backend berjalan sebagai `www-data`, When `docker exec backend1 cat /run/secrets/db_password`, Then berhasil; dan When pengguna host di luar grup `docker` mencoba membaca `/etc/tangguh/secrets/`, Then ditolak.

**US-4.3 (F-4.4, F-4.5, Should)** — Sebagai admin, saya ingin backup dan restore yang teruji.
- **AC-4.3.1** Given job cron backup, When dijalankan, Then terbentuk file `tangguh_YYYYMMDD.sql.gz` dan hanya 7 file terbaru yang disimpan.
- **AC-4.3.2** Given file backup, When di-restore ke database uji `tangguh_restore_test`, Then jumlah baris `guestbook` sama dengan database asal.

### Epic 5: Web Backend & Aplikasi

**US-5.1 (F-5.1, F-5.2, F-5.3)** — Sebagai admin, saya ingin dua backend independen yang mudah dibedakan saat demo.
- **AC-5.1.1** Given kedua container aktif, When `curl -I http://127.0.0.1:8081/` dan `:8082/`, Then keduanya HTTP 200 dengan header `X-Backend: backend-1` dan `backend-2`.
- **AC-5.1.2** Given halaman utama dibuka, When dimuat, Then menampilkan nama backend, hostname container, waktu server, dan isi file `VERSION` dari konten.
- **AC-5.1.3** Given dua container berjalan, When `docker stop backend1`, Then backend2 tetap berjalan, dan log masing-masing dapat dibuka terpisah lewat `docker logs`.
- **AC-5.1.4** Given `/health` diminta, When `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8081/health`, Then `200`.
- **AC-5.1.5** Given container `db` dihentikan, When `/health` diminta, Then tetap `200` (BR-6).
- **AC-5.1.6** Given repository, When `docker compose build` dijalankan, Then image `tangguh-web` terbangun dari Dockerfile dengan tag versi (bukan `latest`).

**US-5.2 (F-5.4)** — Sebagai pengunjung, saya ingin mengisi buku tamu agar bisa meninggalkan pesan.
- **AC-5.2.1** Given form dengan nama 1–32 karakter dan pesan 1–500 karakter, When dikirim, Then server menjawab redirect `303` ke `GET /` (agar refresh tidak mengirim ulang entri), entri tersimpan di PostgreSQL, dan tampil di 10 entri terbaru pada halaman dari **kedua** backend (T-4).
- **AC-5.2.2** Given nama kosong atau pesan lebih dari 500 karakter, When dikirim, Then muncul pesan validasi dan tidak ada entri tersimpan.
- **AC-5.2.3** Given pesan berisi HTML atau `<script>`, When ditampilkan, Then tampil sebagai teks biasa (di-escape).
- **AC-5.2.4** Given pesan berisi `' OR 1=1 --`, When dikirim, Then tersimpan sebagai teks biasa tanpa efek SQL (prepared statement).
- **AC-5.2.5** Given container `db` dihentikan, When halaman utama dibuka, Then HTTP 200, area buku tamu menampilkan "Buku tamu sedang tidak tersedia", dan bagian lain halaman tetap tampil.

### Epic 6: Platform, Keamanan & Operasi

**US-6.1 (F-6.1)** — Sebagai anggota tim, saya ingin host yang siap pakai agar bisa langsung bekerja paralel.
- **AC-6.1.1** Given bootstrap selesai, When setiap anggota menjalankan `docker version` dan `docker compose version`, Then keduanya berhasil tanpa `sudo`.
- **AC-6.1.2** Given bootstrap selesai, When `docker network inspect tangguh_front tangguh_data`, Then kedua jaringan ada dengan subnet sesuai Service Contract A.1, `tangguh_data` berstatus `Internal: true`, dan `docker volume inspect pgdata` berhasil.
- **AC-6.1.3** Given bootstrap selesai, When memeriksa `SRV_IP` dan direktori `/etc/tangguh/secrets/`, Then IP statis aktif dan direktori `/etc/tangguh/secrets/` dan `/etc/tangguh/tls/` ada dengan pemilik dan izin sesuai Service Contract A.8.

**US-6.2 (F-6.2)** — Sebagai admin, saya ingin hanya port yang diperlukan yang terbuka.
- **AC-6.2.1** Given UFW aktif, When `ufw status verbose`, Then default `deny (incoming)` dan SSH hanya dari `SUBNET`.
- **AC-6.2.2** Given semua container berjalan, When `docker ps --format '{{.Names}}: {{.Ports}}'`, Then port yang dipublikasikan hanya 53 (UDP/TCP), 80, dan 8404 pada `SRV_IP` (ditambah 443 jika F-2.7 aktif), serta `127.0.0.1:8081`/`8082` untuk debug.
- **AC-6.2.3** Given klien penguji (`CLIENT_IP`), When mencoba terhubung ke port 53, 80, 8404 (dan 443 jika aktif), Then berhasil; ke port 2049, 5432, 8081, 8082 pada `SRV_IP`, Then ditolak atau timeout.
- **AC-6.2.4** Given aturan `DOCKER-USER` terpasang, When VM di-reboot atau `systemctl restart docker` dijalankan, Then `iptables -S DOCKER-USER` masih memuat aturan pembatas sumber dan AC-6.2.3 tetap lulus. Selain itu, When sumber di luar `SUBNET` (disimulasikan, mis. container uji di jaringan Docker lain) mencoba port 80 pada `SRV_IP`, Then ditolak.

**US-6.3 (F-6.3, Should)** — Sebagai admin, saya ingin SSH yang lebih aman.
- **AC-6.3.1** Given konfigurasi SSH, When `sshd -T`, Then `permitrootlogin no`.

**US-6.4 (F-6.4)** — Sebagai admin, saya ingin semua layanan pulih otomatis setelah reboot.
- **AC-6.4.1** Given VM di-reboot, When boot selesai, Then semua container berstatus `running` dan volume NFS dapat dibaca ≤ 3 menit tanpa intervensi (T-5).
- **AC-6.4.2** Given semua container, When `docker inspect -f '{{.HostConfig.RestartPolicy.Name}}'`, Then `unless-stopped`.
- **AC-6.4.3** Given konfigurasi systemd, When `systemctl show docker -p After`, Then memuat `nfs-server.service`.

**US-6.5 (F-6.5)** — Sebagai reviewer, saya ingin bukti bahwa tiap layanan berjalan sebagaimana dirancang.
- **AC-6.5.1** Given semua layanan terpasang, When `tools/inventory.sh` dijalankan, Then terbentuk file `evidence/inventory-<tanggal>.txt` berisi, untuk setiap layanan: status (`running`/`active`), image dan tag (atau paket dan versi untuk NFS), restart policy, serta port yang dipublikasikan atau didengarkan.

**US-6.6 (F-6.6)** — Sebagai tim, kami ingin pengujian otomatis agar integrasi cepat diverifikasi.
- **AC-6.6.1** Given semua layanan aktif, When `tests/smoke-test.sh` dijalankan, Then mencetak PASS/FAIL per pemeriksaan (DNS, distribusi, health, propagasi konten, buku tamu) dan exit code 0 jika semua lulus.

**US-6.7 (F-6.7, Should)** — Sebagai tim, kami ingin bukti manfaat load balancing.
- **AC-6.7.1** Given `ab -l -n 1000 -c 20 http://www.tangguh.internal/`, When dijalankan dengan 2 backend, Then 0 request gagal (termasuk tanpa respons non-2xx) dan p95 < 1 detik (T-7). Hasil 1 backend vs 2 backend dicatat di laporan sebagai informasi.

**US-6.8 (F-6.8, Should)** — Sebagai admin, saya ingin satu container tidak menghabiskan sumber daya VM.
- **AC-6.8.1** Given semua container, When `docker inspect -f '{{.HostConfig.Memory}}'`, Then semua bernilai lebih dari 0.

### Epic 7: Deliverable

**US-7.1 (F-7.1, F-7.4)** — Sebagai reviewer, saya ingin laporan yang lengkap dan mudah diperiksa.
- **AC-7.1.1** Given laporan final, When diperiksa, Then memuat bab per role, tabel inventaris layanan (nama, image/paket, port, protokol, status, peran), diagram topologi dan alur trafik, hasil uji, troubleshooting, serta analisis keterbatasan (satu host, SPOF) dan pengembangan lanjutan.
- **AC-7.1.2** Given laporan dan bukti, When diperiksa, Then tidak ada password atau kredensial yang terlihat (BR-9).

**US-7.2 (F-7.2, F-7.3)** — Sebagai tim, kami ingin demo yang singkat dan terlatih.
- **AC-7.2.1** Given skrip demo (Lampiran B), When gladi dilakukan, Then seluruh langkah selesai ≤ 10 menit tanpa error, minimal satu kali gladi utuh sebelum presentasi.

## 8. Non-Functional Requirements (NFR)

### 8.1 Performance

| ID | Requirement | Target | Metode pengukuran |
|---|---|---|---|
| NFR-1.1 | Waktu deteksi backend gagal | ≤ 10 detik | Hentikan container backend, catat waktu sampai halaman statistik/`show stat` menandai DOWN; 5 percobaan, nilai maksimum yang dipakai. |
| NFR-1.2 | Distribusi beban (bobot sama) | 45–55% per backend | 100 request berurutan; hitung header `X-Backend`. |
| NFR-1.3 | Propagasi konten | ≤ 5 detik | Buat file bertimestamp di `/srv/web`; polling `curl` ke `127.0.0.1:8081` dan `:8082` tiap 0,5 detik; 10 percobaan, nilai maksimum. |
| NFR-1.4 | Throughput dan latensi | 0 request gagal; p95 < 1 detik | `ab -l -n 1000 -c 20` (`-l` karena halaman memuat waktu dan entri dinamis); persentil dari keluaran `ab`. Spesifikasi VM dicatat bersama hasil. |

### 8.2 Reliability

| ID | Requirement | Target | Metode pengukuran |
|---|---|---|---|
| NFR-2.1 | Ketersediaan saat satu backend mati | ≥ 99% HTTP 200 selama 60 detik | Loop `curl` 0,2 detik; `docker stop` satu backend pada detik ke-20. |
| NFR-2.2 | Pemulihan setelah reboot | Semua container `running` dan volume NFS terbaca ≤ 3 menit | Reboot; jalankan `tools/inventory.sh` dan AC-3.2.1. |
| NFR-2.3 | Graceful degradation | Sesuai [§6.4](#64-perilaku-saat-komponen-gagal-graceful-degradation) | Hentikan `db`, lalu jalankan AC-5.1.5 dan AC-5.2.5. |
| NFR-2.4 | Konsistensi data | 100% entri tampil di kedua backend | Kirim 10 entri lewat `www`; baca halaman dari port 8081 dan 8082. |
| NFR-2.5 | Ketahanan data | Data `guestbook` bertahan setelah container `db` dibuat ulang; restore backup berhasil | AC-4.1.3 dan AC-4.3.2. |

### 8.3 Security

| ID | Requirement | Target | Metode pengukuran |
|---|---|---|---|
| NFR-3.1 | Default-deny dan permukaan serangan minimal | Port dipublikasikan sama dengan Service Contract A.7; aturan bertahan setelah reboot | `ufw status verbose`, `iptables -S DOCKER-USER`, `docker ps` (kolom Ports), uji dari `CLIENT_IP` (AC-6.2.x). |
| NFR-3.2 | Isolasi jaringan | Backend dan `db` tidak dapat dijangkau dari `CLIENT_IP`; `tangguh_data` internal; NFS hanya untuk host Docker | AC-3.1.2, AC-4.2.1, AC-6.1.2. |
| NFR-3.3 | Tidak ada rahasia (termasuk kunci privat TLS) di repository, image, dan laporan | 0 temuan | `gitleaks` di CI pada setiap PR; `docker history` pada image; pemeriksaan manual sebelum pengumpulan laporan. |
| NFR-3.4 | Validasi input dan pencegahan injeksi | Input divalidasi; query memakai prepared statement; output di-escape | AC-5.2.2 sampai AC-5.2.4. |
| NFR-3.5 | Least privilege | User DB hanya `SELECT`/`INSERT`; tidak ada container `privileged`; tidak ada mount `docker.sock` ke container aplikasi | AC-4.1.2; `docker inspect -f '{{.HostConfig.Privileged}}'` dan `docker inspect` pada mounts. |
| NFR-3.6 | Halaman statistik terlindungi | Autentikasi wajib; hanya dari subnet lab | AC-2.3.1. |
| NFR-3.7 | Supply chain image | Hanya image resmi/terverifikasi dengan tag versi ter-pin | Tinjau `compose/versions.env` dan `docker image ls`; tidak ada tag `latest`. |
| NFR-3.8 | TLS (jika F-2.7 aktif) | TLS ≥ 1.2 | `curl -k -v` atau `openssl s_client`. |

### 8.4 Compatibility

| ID | Requirement | Target | Metode pengukuran |
|---|---|---|---|
| NFR-4.1 | Klien | Browser modern (Chrome, Firefox, Edge) dan `curl` | Uji manual skenario US-2.1 dan US-5.2. |
| NFR-4.2 | Platform | Ubuntu Server (LTS) dengan Docker Engine dan Docker Compose v2; versi dicatat di runbook | `lsb_release -a`, `docker version`, `docker compose version`. |

### 8.5 Operability

| ID | Requirement | Target | Metode pengukuran |
|---|---|---|---|
| NFR-5.1 | Seluruh stack terdefinisi sebagai kode | Setiap layanan didefinisikan di file Compose/konfigurasi dalam repository; runbook host di `docs/runbooks/` | Checklist M3. |
| NFR-5.2 | Dapat direproduksi | Stack dibangun ulang pada VM bersih/snapshot ≤ 30 menit oleh anggota selain penulis runbook (T-6) | Uji silang di M3; catat waktu. |
| NFR-5.3 | Log dapat diperiksa dan tidak memenuhi disk | Log tiap container tersedia lewat `docker logs` dan dirotasi (`max-size` 10m, `max-file` 3); log host lewat `journalctl` | `docker inspect -f '{{.HostConfig.LogConfig}}'`; checklist M3. |
| NFR-5.4 | Inventaris layanan otomatis | `tools/inventory.sh` menghasilkan bukti sesuai AC-6.5.1 | Jalankan di IG-4 dan M3. |

## 9. Constraints

| ID | Constraint | Dampak ke desain |
|---|---|---|
| C-1 | **Satu VM** Ubuntu Server; spesifikasi dan versi belum diketahui (OQ-2). | Semua komponen berada di satu host; ketahanan terhadap kegagalan host di luar scope. Total memori container dijaga sesuai RAM VM (F-6.8). |
| C-2 | **Docker Engine + Docker Compose v2** sebagai mekanisme pemisahan layanan dan kerja paralel. | Satu stack Compose per role; jaringan Docker terisolasi; tanpa orkestrator. |
| C-3 | **Akses ke registry image** dari VM diperlukan (atau image diimpor manual); belum dipastikan (OQ-3). | Semua image di-pin dan ditarik di M0; cadangan lewat `docker save`/`docker load`. |
| C-4 | **Waktu:** tenggat Kamis, 10 Desember 2026 pukul 23.59 WIB (OQ-1, diketahui 9 Desember). | Jadwal dipadatkan ([§12](#12-milestones)); Must dibatasi ketat, Should hanya jika IG-5 lulus dan waktu tersisa. |
| C-5 | **Tim 3 orang.** | Tiga role dengan batas kepemilikan jelas, kerja paralel lewat kontrak ([§11](#11-roles--ownership)). |
| C-6 | **Jaringan lab internal**, tanpa domain publik. | Domain privat `tangguh.internal`; TLS self-signed; tanpa Let's Encrypt. |
| C-7 | **Anggota tim di grup `docker`** memiliki hak setara root di host. | Diterima untuk lingkungan lab; dicatat sebagai risiko (R-14). |

## 10. Arsitektur Logis (Ringkas)

```mermaid
flowchart LR
    CL["Klien<br/>browser / curl"]
    subgraph VM["Satu Ubuntu Server (SRV_IP)"]
        DNS["dns<br/>Bind9 :53"]
        HA["haproxy<br/>:80 dan :8404<br/>(:443 pada v1.1)"]
        subgraph FRONT["jaringan tangguh_front"]
            B1["backend1<br/>Apache + PHP :80"]
            B2["backend2<br/>Apache + PHP :80"]
        end
        subgraph DATA["jaringan tangguh_data (internal)"]
            PG[("db<br/>PostgreSQL")]
        end
        NFS["NFS Server (native)<br/>/srv/web, ro"]
    end
    CL -->|"1. resolve www"| DNS
    CL -->|"2. HTTP"| HA
    HA -->|"round-robin + health check"| B1
    HA -->|"round-robin + health check"| B2
    B1 -->|"volume NFS (ro)"| NFS
    B2 -->|"volume NFS (ro)"| NFS
    B1 -->|"SQL"| PG
    B2 -->|"SQL"| PG
```

| Kebutuhan | Solusi | Rujukan |
|---|---|---|
| Penamaan layanan untuk klien | Bind9 (container `dns`), zona `tangguh.internal` | Service Contract A.2 |
| Penemuan layanan antar-container | DNS bawaan Docker pada jaringan user-defined (`backend1`, `backend2`, `db`) | Service Contract A.1 |
| Pembagian beban dan failover | HAProxy (round-robin, health check `/health`, resolver Docker) | Service Contract A.6 |
| Web backend | Dua container dari satu image Apache + PHP | Service Contract A.5 |
| Konten bersama | NFS server native, Docker volume bertipe NFS (ro) | Service Contract A.3 |
| Data aplikasi | PostgreSQL dalam container, volume `pgdata` | Service Contract A.4 |
| Keamanan jaringan | Dua jaringan Docker, UFW default deny, aturan `DOCKER-USER`, port minimal dipublikasikan | Service Contract A.7 |

**Segmentasi jaringan:**

| Jaringan | Anggota | Sifat |
|---|---|---|
| `tangguh_front` | `haproxy`, `backend1`, `backend2` | Bridge user-defined; jalur trafik web |
| `tangguh_data` | `backend1`, `backend2`, `db` | Bridge user-defined dengan `internal: true`; tidak ada rute keluar dan tidak ada port yang dipublikasikan |

## 11. Roles & Ownership

Tiga role, masing-masing memiliki satu stack/area sendiri sehingga pekerjaan dapat berjalan paralel. Kolom "Orang" diisi pada M0 (OQ-5, dijawab 7 Des 2026).

### 11.1 Role

| Role | Orang | Tanggung jawab utama | Layanan dan artefak |
|---|---|---|---|
| **A — Network & Traffic Engineer** | Fauzan (`@Fauzan-Putra`) | Container `dns` (Bind9) dan `haproxy` (balancing, health check, statistik, 503, TLS), smoke test, uji failover dan beban, pimpinan integrasi, pemilik PRD dan change control, kompilasi laporan | `compose/network/`; `configs/network/`; `tests/`; `compose/stubs/` |
| **B — Platform & Storage Engineer** | Rejica (`@Rejica`) | Bootstrap host (Docker, Compose, jaringan Docker, IP statis, rahasia), NFS Server native dan spesifikasi volume NFS, UFW + `DOCKER-USER`, hardening SSH, boot order, backup konten (rsync + cron), skrip inventaris | `scripts/bootstrap-host.sh`; `configs/platform/`; `tools/inventory.sh` |
| **C — Data & Web Engineer** | Dzikra (`@jikra911`) | Container `db` (PostgreSQL: skema, hak akses, `pg_hba`, backup `pg_dump`), container `backend1`/`backend2`, image `tangguh-web`, aplikasi PHP demo (halaman utama, `/health`, buku tamu) | `compose/data-web/`; `docker/web/`; `configs/data-web/`; `app/` |

### 11.2 Prinsip Kerja Paralel

Target: **tidak ada role yang menunggu role lain** untuk menyelesaikan pekerjaannya, kecuali pada dua titik terjadwal: bootstrap host di M0 dan Integration Gate di M2.

- **P-1 Contract-first.** Nama container, jaringan, port, path, user, skema, dan format antarmuka dibekukan di Service Contract pada M0 (tag `contracts-v1.0`). Setelah itu tidak ada pertanyaan antar-role yang harus dijawab sebelum bekerja.
- **P-2 Satu stack per role.** Setiap role memiliki file Compose dan project name sendiri (`tangguh-network`, `tangguh-data-web`). Container dapat dibangun, dihentikan, dan dibangun ulang tanpa memengaruhi stack role lain.
- **P-3 Stub-first.** Setiap ketergantungan pada role lain punya stub ([§11.3](#113-ketergantungan-dan-stub)). Unit Gate setiap role dijalankan terhadap stub, bukan terhadap layanan role lain.
- **P-4 Batas kepemilikan.** Setiap role hanya mengubah file, direktori, dan container miliknya ([§11.4](#114-batas-kepemilikan)). Tidak ada file konfigurasi yang diedit dua role.
- **P-5 Satu titik sinkronisasi.** Integrasi terjadi hanya di Integration Gate (M2). Di antara M1 dan M2 tidak ada serah-terima.
- **P-6 Antarmuka lewat dokumen, bukan lewat orang.** Nilai yang dibutuhkan role lain dibaca dari Service Contract, bukan ditanyakan lewat chat.
- **P-7 Perubahan kontrak lewat change request.** Jika sebuah role perlu mengubah antarmuka, ia mengajukan perubahan ([§15](#15-change-control)); sampai disetujui, semua role tetap memakai versi lama.
- **P-8 Isolasi di Docker daemon bersama.** Tiga role memakai satu daemon, sehingga nama dan port kontrak hanya boleh dipakai satu pemakai pada satu waktu: stub (M1) atau stack terintegrasi (mulai IG-3). Selama M1, Role C menjalankan backend dengan override `-dev` ([Service Contract A.9](contracts/service-contract.md#a9-namespace-dan-mode-pengembangan)), Role B memakai prefiks `_test`, dan stub tidak mempublikasikan port ke host. Unit Gate boleh dijalankan di Docker lokal anggota (OQ-8) selama perilakunya setara.

> **Bootstrap host (M0)** adalah satu-satunya pekerjaan yang harus selesai sebelum kerja paralel dimulai. Role B mengerjakannya (F-6.1) sementara Role A dan C menyiapkan konfigurasi dan Dockerfile masing-masing. Hasilnya diverifikasi dengan AC-6.1.x.

### 11.3 Ketergantungan dan Stub

| Role | Membutuhkan dari role lain | Stub selama M1 | Diganti layanan asli pada | Diverifikasi oleh |
|---|---|---|---|---|
| A | Container `backend1`/`backend2` (C) | `compose/stubs/compose.stub.yaml` (project `tangguh-stubs`): dua container dummy bernama `backend1` dan `backend2` pada `tangguh_front`, meniru kontrak A.5 (`/health`, header `X-Backend`), tanpa mempublikasikan port ke host | IG-3 | AC-2.1.x, AC-2.2.x, AC-2.3.x |
| A | Bootstrap host (B) | - (selesai di M0) | - | AC-6.1.x |
| B | Klien NFS, yaitu Docker daemon dan container backend (C) | Container uji `alpine` (`nfs-test`) yang memakai volume `web_content_test` bertipe NFS dan membaca `/data` | IG-2 | AC-3.1.x, AC-3.2.1 |
| C | Volume NFS `web_content` (B) | Override `compose.bind.yaml`: bind mount `./app` (read-only) ke `/var/www/lab` | IG-2 | AC-5.1.x, AC-5.2.x |
| C | HAProxy dan DNS (A) | Tidak diperlukan; backend dev diuji langsung di `127.0.0.1:8081` dan `:8082`, nama internal `db` di-resolve DNS Docker | - | - |

Nama container dummy sama dengan nama container asli, sehingga HAProxy tidak perlu diubah saat stub diganti (AC-2.2.4). Karena nama itu global di daemon, stub dan backend asli tidak boleh berjalan bersamaan dengan nama yang sama: selama M1 backend asli berjalan sebagai `backend1-dev`/`backend2-dev` dan baru memakai nama kontrak pada IG-3 ([P-8](#112-prinsip-kerja-paralel)). Karena Role C memiliki PostgreSQL sendiri (`db` tidak punya padanan di stack lain), tidak ada stub database.

Role C memegang tiga berkas Compose yang dilepas bertahap: `compose.yaml` (kontrak final), `compose.dev.yaml` (nama `-dev`, tanpa `tangguh_front`), dan `compose.bind.yaml` (konten dari `./app`). M1 memakai ketiganya; IG-2 melepas `compose.bind.yaml`; IG-3 melepas `compose.dev.yaml`.

### 11.4 Batas Kepemilikan

| Role | Mengubah (hanya miliknya) |
|---|---|
| A | `compose/network/`, `configs/network/` (Bind9, HAProxy), `compose/stubs/`, `tools/stubs/`, `tests/`, bagian integrasi `docs/`; sertifikat TLS self-signed (dibuat skrip, disimpan di `/etc/tangguh/tls/`, tidak di repository); rahasia `stats_password` |
| B | `scripts/bootstrap-host.sh`, `compose/versions.env`, `/etc/exports`, direktori `/srv/web` (kepemilikan dan izin), `/srv/backup/web`, `configs/platform/` (UFW, `DOCKER-USER`, drop-in systemd, `sshd`), `tools/inventory.sh`, direktori `/etc/tangguh/secrets/` dan `/etc/tangguh/tls/`, jaringan Docker dan volume `pgdata` |
| C | `compose/data-web/` (`compose.yaml`, `compose.dev.yaml`, `compose.bind.yaml`), `docker/web/`, `configs/data-web/` (PostgreSQL, Apache), `app/` (isi aplikasi disalin ke `/srv/web` saat IG-2), skrip backup `pg_dump`; rahasia `db_password` dan `db_admin_password` (nilainya dibuat bersama Role B saat bootstrap) |

### 11.5 Unit Gate dan Integration Gate

**Unit Gate (UG)** adalah syarat lulus setiap role sebelum integrasi. Seluruhnya dijalankan terhadap stub.

| Gate | Syarat lulus |
|---|---|
| **UG-A** | `docker compose config` valid; `named-checkconf`/`named-checkzone` bersih; semua record Service Contract A.2 ter-resolve (AC-1.1.x); HAProxy dengan dua dummy backend lulus AC-2.1.x sampai AC-2.3.x termasuk AC-2.2.4; `smoke-test.sh` versi awal berjalan terhadap stub. |
| **UG-B** | Bootstrap host lulus AC-6.1.x; `exportfs -v` sesuai AC-3.1.1; container uji membaca volume `web_content_test`, penulisan ditolak, propagasi ≤ 5 detik (AC-3.1.3, AC-3.2.1); UFW dan `DOCKER-USER` terverifikasi dengan container uji yang mempublikasikan port, termasuk setelah `systemctl restart docker` yang dijalankan dalam jendela uji global (AC-6.2.4); drop-in boot order terpasang (AC-6.4.3); backup rsync berjalan; `inventory.sh` berjalan. |
| **UG-C** | Image `tangguh-web` terbangun (AC-5.1.6); kedua backend `-dev` aktif dengan konten bind mount (AC-5.1.x); skema dan hak akses PostgreSQL sesuai (AC-4.1.x, AC-4.2.x termasuk keterbacaan secret); buku tamu berfungsi (AC-5.2.x); backup dan restore `pg_dump` teruji. |

**Integration Gate (IG)** dijalankan berurutan, masing-masing ≤ setengah hari. Inilah satu-satunya titik sinkronisasi antar-role setelah M0.

| Langkah | Pemimpin | Isi | Lulus bila |
|---|---|---|---|
| IG-1 Cut-over DNS | A | Klien dan host memakai Bind9 untuk domain `tangguh.internal` saja (routing domain di resolver masing-masing), sehingga resolusi domain eksternal dan `docker pull` tidak bergantung pada Bind9 sebelum forwarder (F-1.3) aktif; entri stub `/etc/hosts` dihapus | AC-1.1.2 |
| IG-2 Cut-over NFS | B (dibantu C) | C menyalin `app/` ke `/srv/web` (dengan `sudo`, pemilik `33:33`); C melepas `compose.bind.yaml` sehingga volume `web_content` bertipe NFS dipakai, lalu membuat ulang kedua backend `-dev` | AC-3.2.x, AC-5.1.x |
| IG-3 Cut-over HAProxy | A (dibantu C) | Stack stub dihentikan; C melepas `compose.dev.yaml` sehingga backend asli berjalan dengan nama kontrak `backend1`/`backend2` pada `tangguh_front`; HAProxy tidak diubah | `smoke-test.sh` PASS, AC-2.2.4 |
| IG-4 Verifikasi firewall dan inventaris | B | Periksa `ufw status`, port yang dipublikasikan, dan `tools/inventory.sh` | AC-6.2.x, AC-6.5.1 |
| IG-5 Uji menyeluruh | A (semua hadir) | Failover, distribusi, propagasi, buku tamu, reboot, beban, restore | T-1 sampai T-8 |

### 11.6 Matriks RACI

R = Responsible (mengerjakan), A = Accountable (memutuskan/approve), C = Consulted, I = Informed.

| Aktivitas | Role A | Role B | Role C |
|---|---|---|---|
| PRD, scope, change control | A/R | C | C |
| Service Contract | A/R | C | C |
| Bootstrap host, jaringan Docker, volume `pgdata`, direktori rahasia | C | A/R | C |
| Bind9 (container `dns`, zona, record) | A/R | I | I |
| HAProxy (balancing, health check, statistik) | A/R | I | C |
| NFS Server dan spesifikasi volume NFS | C | A/R | C |
| UFW, `DOCKER-USER`, boot order, SSH | C | A/R | I |
| PostgreSQL (`db`) dan backup `pg_dump` | I | I | A/R |
| Image `tangguh-web`, backend, aplikasi PHP | C | I | A/R |
| Backup konten (rsync) | I | A/R | I |
| Skrip inventaris layanan | C | A/R | C |
| Smoke test, uji failover dan beban | A/R | R | R |
| Integration Gate | A/R | R | R |
| Bab laporan per role | R (bab sendiri) | R (bab sendiri) | R (bab sendiri) |
| Kompilasi laporan, slide, dan skrip demo | A/R | C | C |
| Diagram topologi | A/R | C | C |
| Gladi dan presentasi | A/R | R | R |

> **Risiko jalur kritis:** Role C memegang pekerjaan paling banyak (PostgreSQL, image web, dua backend, aplikasi). Mitigasi: aplikasi PHP dibuat minimal, prioritas Must lebih dulu, dan Role A serta B membantu pengujian dan runbook Role C setelah UG masing-masing lulus.

## 12. Milestones

Tenggat (OQ-1): Kamis, 10 Desember 2026 pukul 23.59 WIB. Jadwal semula 8 hari kerja; karena tenggat baru diketahui 9 Desember, M1 sampai M5 dipadatkan ke 9–10 Desember. Fitur Should (v1.1) hanya dikerjakan setelah IG-5 lulus.

| Milestone | Waktu | Exit criteria |
|---|---|---|
| **M0 — Freeze, Kontrak & Bootstrap** | 4–9 Des | PRD dibekukan (tag `prd-v1.0`) dan Service Contract dibekukan (tag `contracts-v1.0`); role di-assign; bootstrap host selesai (AC-6.1.x); image di-pin dan ditarik; OQ-1 sampai OQ-5, OQ-7, dan OQ-8 dijawab (OQ-6 paling lambat M3); repository GitHub, CODEOWNERS, dan branch protection aktif ([CONTRIBUTING](../CONTRIBUTING.md)). |
| **M1 — Build Paralel** | 9 Des pagi–siang | UG-A, UG-B, UG-C lulus masing-masing; runbook per layanan ditulis; setiap role mulai menulis bab laporannya. |
| **M2 — Integration Gate** | 9 Des sore–malam | IG-1 sampai IG-4 lulus; `smoke-test.sh` PASS. |
| **M3 — Uji & Hardening** | 10 Des pagi | IG-5 lulus (T-1 sampai T-8 terukur dan dicatat); fitur Should dikerjakan sesuai waktu; uji silang runbook (NFR-5.2). |
| **M4 — Laporan & Gladi** | 10 Des siang–sore | Laporan dikompilasi; slide dan diagram selesai; gladi demo utuh ≤ 10 menit. |
| **M5 — Presentasi** | 10 Des, paling lambat 23.59 WIB | Tag `v1.0.0`; laporan dikumpulkan. |

## 13. Risiko & Mitigasi

| ID | Risiko | Kemungkinan | Dampak | Mitigasi |
|---|---|---|---|---|
| R-1 | Satu host membuat arsitektur terlihat kurang nyata (NFS dan Docker di mesin yang sama; tidak ada ketahanan host) | Tinggi | Sedang | Dinyatakan terbuka sebagai batasan ([§4.2](#42-non-goals--wont)); dibahas di laporan beserta arsitektur multi-host sebagai pengembangan lanjutan. |
| R-2 | Docker mem-bypass aturan UFW untuk port yang dipublikasikan; aturan `DOCKER-USER` hilang atau salah cocok (chain menerima paket yang sudah di-DNAT) | Tinggi | Tinggi | Hanya 53/80/8404 (dan 443 pada v1.1) yang dipublikasikan (BR-7); backend dan `db` tidak dipublikasikan; aturan `DOCKER-USER` oleh Role B mencocokkan tujuan asli lewat `conntrack` dan dipasang persisten (Service Contract A.7); diuji di AC-6.2.x termasuk setelah restart Docker. |
| R-3 | Port 53 pada host bentrok dengan `systemd-resolved` | Tinggi | Sedang | Port dipublikasikan spesifik ke `SRV_IP:53`, bukan `0.0.0.0:53` (Service Contract A.2). |
| R-4 | Registry image tidak dapat dijangkau atau terkena batas pull | Sedang | Tinggi | Semua image di-pin dan ditarik di M0; cadangan `docker save`/`docker load` (OQ-3). |
| R-5 | Cache atribut NFS dan OPcache PHP membuat konten terlambat tersinkron (cache atribut NFS default dapat mencapai 60 detik) | Sedang | Sedang | `actimeo=1` pada kontrak A.3; OPcache `revalidate_freq` ≤ 2 detik pada image (A.5); diukur di NFR-1.3. |
| R-6 | Ketidakcocokan UID/GID pada konten NFS (`Permission denied`) | Sedang | Sedang | Kontrak: pemilik numerik `33:33` (user `www-data` pada image Apache berbasis Debian), mode 0755/0644, mount `ro` sehingga backend tidak perlu menulis. |
| R-7 | Failover tidak berjalan karena health check salah (di-cache atau bergantung DB) | Rendah | Tinggi | BR-6; diuji di UG-A dengan stub dan diulang di IG-3 dengan backend asli. |
| R-8 | Container backend tertahan saat NFS mati (mount `hard`) | Sedang | Sedang | `/health` berada di volume sehingga HAProxy mendeteksi lewat timeout dan mengeluarkan backend; didokumentasikan (§6.4). |
| R-9 | Beban Role C paling berat | Sedang | Sedang | Aplikasi minimal; Must lebih dulu; Role A dan B membantu pengujian dan runbook. |
| R-10 | Rahasia bocor lewat laporan, tangkapan layar, `docker inspect`, atau layer image | Sedang | Sedang | BR-9: Docker secret/`env_file` dari `/etc/tangguh/secrets/`; tidak ada rahasia di Dockerfile; sensor tangkapan layar; pemeriksaan sebelum pengumpulan. |
| R-11 | RAM VM kecil untuk lima container + NFS | Sedang | Sedang | Batas memori per container (F-6.8); catat spesifikasi VM (OQ-2); aplikasi ringan. |
| R-12 | Perbedaan pendapat atau perubahan scope di tengah jalan | Sedang | Tinggi | PRD freeze dan change control (§15). |
| R-13 | `docker compose down -v` atau `docker volume prune` menghapus data PostgreSQL | Sedang | Tinggi | `pgdata` dideklarasikan `external` (BR-3); backup `pg_dump` terjadwal; larangan di runbook. |
| R-14 | Hak grup `docker` setara root; satu anggota dapat memengaruhi stack lain di satu daemon | Sedang | Sedang | Batas kepemilikan dan project name per role (P-2, P-4); nama container dikontrak; dicatat sebagai batasan lab. |
| R-15 | Urutan boot salah: container backend start sebelum NFS siap | Sedang | Sedang | Drop-in systemd `After=nfs-server.service` pada `docker.service` (F-6.4, AC-6.4.3); diuji dengan reboot (T-5). |
| R-16 | Tabrakan nama container, volume, jaringan, atau port host antar-role di satu Docker daemon (mis. stub dan backend asli sama-sama bernama `backend1`) | Tinggi | Sedang | BR-11 dan P-8: mode pengembangan `-dev`, sufiks `_test`, stub tanpa port host, tabel pemakai nama di Service Contract A.9; perintah destruktif global dilarang ([CONTRIBUTING §6](../CONTRIBUTING.md#6-aturan-vm-bersama)). |
| R-17 | Host atau klien kehilangan resolusi DNS eksternal (`docker pull`, `apt`) setelah dialihkan ke Bind9 yang belum punya forwarder | Sedang | Tinggi | IG-1 memakai routing domain `tangguh.internal` saja; resolver cadangan tetap aktif; forwarder (F-1.3) diaktifkan lebih dulu bila Bind9 dijadikan resolver utama. |
| R-18 | Container tidak dapat membaca secret karena Compose memasang secret berbasis file dengan pemilik dan izin dari host | Sedang | Sedang | Pemilik dan mode per file ditetapkan di Service Contract A.8; diuji di AC-4.2.4 pada UG-C. |
| R-19 | Kunci privat sertifikat TLS self-signed ikut ter-commit | Rendah | Tinggi | Kunci dibuat skrip ke `/etc/tangguh/tls/`; `.gitignore` memblokir `*.key`/`*.pem`; gitleaks di CI (NFR-3.3). |

## 14. Success Metrics & SLO

| SLI | SLO (v1.0) | Sumber data |
|---|---|---|
| Ketersediaan saat satu backend mati (T-1) | ≥ 99% HTTP 200 selama 60 detik | Loop `curl` (NFR-2.1) |
| Waktu deteksi backend gagal | ≤ 10 detik | Statistik HAProxy (NFR-1.1) |
| Pembagian beban (T-2) | 45–55% per backend | Header `X-Backend` (NFR-1.2) |
| Propagasi konten (T-3) | ≤ 5 detik | Polling `curl` (NFR-1.3) |
| Konsistensi data (T-4) | 100% | Uji buku tamu (NFR-2.4) |
| Pemulihan setelah reboot (T-5) | ≤ 3 menit | `inventory.sh` dan AC-3.2.1 (NFR-2.2) |
| Reproduksibilitas (T-6) | ≤ 30 menit | Uji silang (NFR-5.2) |
| Beban `ab` (T-7) | 0 gagal; p95 < 1 detik | Keluaran `ab` (NFR-1.4) |
| Resolusi DNS (T-8) | 100% record benar | `dig` (AC-1.1.2) |

**Definisi sukses demo:** skrip demo 10 menit ([Lampiran B](#lampiran-b--skenario-demo)) berjalan tanpa error fatal, semua SLO di atas terpenuhi, dan setiap role dapat mendemonstrasikan bagiannya.

## 15. Change Control

1. **Freeze.** Pada M0, setelah role dan OQ-1 sampai OQ-5, OQ-7, dan OQ-8 selesai, PRD diberi tag `prd-v1.0` dan Service Contract diberi tag `contracts-v1.0` (git tag pada repository). Status semua ADR berubah dari `Proposed` menjadi `Accepted` dalam PR yang sama.
2. **Setelah freeze**, PRD berubah hanya lewat **change request** (PR dengan template yang sesuai):
   - mengubah PRD dan menambahkan catatan alasan di [§16.1](#161-keputusan-yang-sudah-diambil), serta ADR baru jika keputusannya sulit dibatalkan ([docs/adr/](adr/README.md));
   - disetujui Role A (pemilik dokumen) **dan** role yang terdampak;
   - dicatat di [§19 Changelog](#19-changelog) dengan tag baru (`prd-v1.1`, dan seterusnya).
3. **Perubahan Service Contract** (nama container, jaringan, port, path, skema, opsi volume, pemilik dan izin rahasia) diperlakukan sebagai change request dan **harus disetujui semua role yang memakai antarmuka tersebut**; tag baru `contracts-v1.1`, dan seterusnya. Selama belum disetujui, semua role tetap memakai versi lama (P-7).
4. **Bukan change request:** perbaikan typo/format, serta perubahan isi file konfigurasi, Dockerfile, atau runbook yang tidak mengubah fitur, AC, NFR, atau Service Contract. Menaikkan versi image yang di-pin dicatat di `compose/versions.env` dan diinformasikan ke seluruh tim.

## 16. Open Questions & Decision Log

### 16.1 Keputusan yang sudah diambil

| Pertanyaan | Keputusan | Referensi |
|---|---|---|
| Bagaimana menjalankan beberapa layanan dan tiga anggota pada satu VM? | Docker Compose: setiap layanan berjalan sebagai container, satu stack per role, jaringan Docker terpisah. | C-1, C-2, §11, [ADR-0001](adr/0001-single-host-docker-compose.md) |
| Di mana NFS Server berjalan? | Native di host (kernel `nfsd`), bukan container. Container NFS memerlukan mode `privileged` dan modul kernel host, bertentangan dengan BR-10. Backend memakai Docker volume bertipe NFS (di-mount oleh Docker daemon di host). | A.3, [ADR-0002](adr/0002-nfs-native-docker-volume.md) |
| Bagaimana backend menemukan `db` dan HAProxy menemukan backend? | DNS bawaan Docker pada jaringan user-defined; Bind9 hanya untuk nama yang menghadap klien. | §10, A.1 |
| Segmentasi jaringan? | Dua jaringan: `tangguh_front` (HAProxy, backend) dan `tangguh_data` (backend, `db`; internal). | §10 |
| Orkestrator? | Docker Compose saja; Swarm/Kubernetes di luar scope. | §4.2 |
| Nama domain internal? | `tangguh.internal`. Bukan `.local`, karena `.local` dicadangkan untuk mDNS (RFC 6762) dan dapat bentrok dengan resolver klien. `.internal` dicadangkan ICANN untuk penggunaan privat sehingga tidak akan didelegasikan di internet publik. | A.2, [ADR-0003](adr/0003-internal-domain.md) |
| Nama produk? | **Tangguh**, nama yang menyampaikan nilai utama (tahan banting, layanan tetap hidup). Identifier teknis diturunkan dari `project_name`. | Header dokumen |
| Bagaimana tiga role bekerja paralel pada satu Docker daemon tanpa tabrakan? | Stub per ketergantungan, tiga berkas Compose untuk Role C yang dilepas bertahap, sufiks `-dev`/`_test`, dan perintah destruktif global dilarang. | P-8, A.9, [ADR-0007](adr/0007-parallel-work-stubs-dev-mode.md) |
| Cakupan health check? | `/health` memeriksa proses web dan konten NFS, bukan database. | BR-6, [ADR-0006](adr/0006-health-check-scope.md) |
| Bagaimana rahasia dikelola? | File di `/etc/tangguh/secrets/` dan `/etc/tangguh/tls/` di luar repository, dengan pemilik dan izin per file. | BR-9, A.8, [ADR-0005](adr/0005-secrets-handling.md) |
| Bagaimana firewall dipertahankan karena Docker melewati UFW? | Minimalkan port yang dipublikasikan, batasi sumber lewat `DOCKER-USER` (cocok tujuan asli lewat `conntrack`), UFW untuk layanan native. | A.7, [ADR-0004](adr/0004-network-segmentation-firewall.md) |
| Algoritma balancing? | Round-robin sebagai default; weighted sebagai Should. | A.6 |
| Akses NFS untuk backend? | Read-only. | BR-2, A.3 |
| Jumlah role? | 3 role dengan batas kepemilikan dan stub per ketergantungan. | §11 |
| Spesifikasi VPS dan akses (OQ-2)? | VPS kampus VMware: Ubuntu 24.04.5 LTS, 2 core, 7,8 GiB RAM, disk 40 GB (30 GB kosong). Satu akun bersama `a2-6` dengan `sudo` (pakai password) dan grup `docker`. Survei 4 Des 2026. | [issue #7](https://github.com/Fauzan-Putra/Tangguh/issues/7), C-1, CONTRIBUTING §6 |
| Akses internet ke registry (OQ-3)? | Ya. Docker Hub dan arsip Ubuntu terjangkau dari VPS; koneksi ke Docker Hub sempat putus sesaat, jadi image dicadangkan dengan `docker save` (R-4). | issue #7 |
| Repository Git (OQ-4)? | Ya: `github.com/Fauzan-Putra/Tangguh`, **public** (agar branch protection tersedia), dengan gitleaks dan secret scanning. | CONTRIBUTING §5, §11 |
| Sumber Docker Engine (OQ-7)? | Repositori apt resmi Docker; terpasang Engine 29.10.1 dan Compose v5.8.1 (4 Des 2026). | issue #7, runbook bootstrap |
| Docker di laptop dan AI agent (OQ-8)? | Ya. Unit Gate A dan uji gabungan A+C dijalankan di Docker laptop anggota. AI agent berjalan di laptop, tidak memegang password `sudo` VPS; perintah `sudo` dijalankan anggota. | AGENTS.md, CONTRIBUTING §6, §10 |
| Target selesai (OQ-1)? | Kamis, 10 Desember 2026 pukul 23.59 WIB. Diketahui 9 Desember; jadwal §12 dipadatkan dan Should ditunda sampai IG-5 lulus. | §12, C-4 |
| Siapa memegang tiap role (OQ-5)? | A: Fauzan (`@Fauzan-Putra`), B: Rejica (`@Rejica`), C: Dzikra (`@jikra911`). Diputuskan 7 Des 2026. | §11.1, `.github/CODEOWNERS` |

### 16.2 Masih terbuka

| ID | Pertanyaan | Pemilik keputusan | Target | Default sementara |
|---|---|---|---|---|
| OQ-6 | Format laporan (template atau format tertentu) | Role A | M3 | Ikuti template yang tersedia, jika ada |

## 17. Glossary

| Istilah | Arti |
|---|---|
| Container / Image | Container: proses terisolasi yang berjalan dari sebuah image. Image: paket baca-saja berisi runtime dan aplikasi. |
| Docker Compose | Alat untuk mendefinisikan dan menjalankan beberapa container dari satu file `compose.yaml`. |
| Jaringan Docker (bridge, internal) | Jaringan virtual antar-container. Jaringan `internal` tidak punya rute keluar dari host. |
| Volume | Penyimpanan persisten yang dikelola Docker di luar *writable layer* container. |
| Restart policy | Aturan Docker untuk menjalankan ulang container (di sini `unless-stopped`). |
| `DOCKER-USER` | Chain iptables tempat administrator menaruh aturan yang diperiksa sebelum aturan bawaan Docker. |
| Load balancer / Reverse proxy | Perangkat lunak yang membagi trafik masuk ke beberapa backend. HAProxy adalah load balancer. |
| Backend | Server yang sebenarnya memproses request (di sini container Apache + PHP). |
| Health check | Pemeriksaan berkala (di sini `GET /health`) untuk menentukan apakah backend sehat. |
| Failover / Redispatch | Pengalihan otomatis trafik dari komponen yang gagal / pengiriman ulang request ke backend lain. |
| Round-robin / Weighted | Pembagian beban bergiliran / dengan bobot. |
| Sticky session | Pengikatan klien ke backend tertentu (biasanya lewat cookie). |
| NFS, export, mount | Network File System; direktori yang dibagikan server; pemasangannya di klien. |
| `root_squash` | Opsi NFS yang memetakan root klien menjadi user tak berhak di server. |
| Zona DNS / A record / NXDOMAIN | Basis data record untuk satu domain; record nama→IPv4; jawaban bahwa nama tidak ada. |
| SPOF | Single point of failure: satu komponen yang kegagalannya mematikan seluruh layanan. |
| Stub | Pengganti sementara untuk layanan role lain agar pekerjaan bisa jalan tanpa menunggu. |
| Service Contract | Service Contract: kesepakatan antarmuka antar-role. |
| Unit Gate / Integration Gate | Syarat lulus per role terhadap stub / titik integrasi bersama di M2. |
| SLI / SLO | Indikator yang diukur / target angkanya. |
| ADR | Architecture Decision Record: catatan pendek satu keputusan arsitektur beserta alasannya ([docs/adr/](adr/README.md)). |
| Compose override | Berkas Compose tambahan (`-f`) yang menimpa sebagian definisi berkas dasar, dipakai untuk mode `-dev` dan bind mount. |
| Mode pengembangan (`-dev`) | Cara menjalankan stack milik satu role dengan nama dan jaringan terpisah agar tidak bertabrakan dengan stack role lain di daemon yang sama. |
| `conntrack` | Modul iptables yang memungkinkan aturan mencocokkan alamat dan port tujuan asli sebelum NAT. |

## 18. Referensi

- [Service Contract](contracts/service-contract.md) — kontrak layanan antar-role.
- [architecture.md](architecture.md), [docs/adr/](adr/README.md), [work-breakdown.md](work-breakdown.md) — desain teknis, keputusan, dan pembagian kerja.
- [Docker Documentation](https://docs.docker.com/) — Compose, jaringan, volume (driver `local` bertipe NFS), restart policy, dan *packet filtering and firewalls* (interaksi Docker dengan iptables/UFW).
- [HAProxy Documentation](https://docs.haproxy.org/) — konfigurasi `defaults`, `backend`, health check, `resolvers`, statistik.
- [PostgreSQL Documentation](https://www.postgresql.org/docs/) — `pg_hba.conf`, hak akses, `pg_dump`.
- [BIND 9 Administrator Reference Manual](https://bind9.readthedocs.io/)
- [Ubuntu Server documentation](https://documentation.ubuntu.com/server/) — NFS, UFW, dan administrasi sistem.
- [nfs(5) manual page](https://man7.org/linux/man-pages/man5/nfs.5.html) — opsi mount, termasuk `actimeo` dan `hard`.
- [RFC 6762 — Multicast DNS](https://www.rfc-editor.org/rfc/rfc6762) — dasar pemilihan `.internal` alih-alih `.local`.
- [ICANN — Identification of a top-level domain for private use](https://itp.cdn.icann.org/en/files/root-system/identification-tld-private-use-24-01-2024-en.pdf) — `.internal` dicadangkan untuk penggunaan privat.
- [Docker with iptables](https://docs.docker.com/engine/network/firewall-iptables/) — chain `DOCKER-USER` dan pencocokan tujuan asli lewat `conntrack`.

## 19. Changelog

| Versi | Tanggal | Perubahan |
|---|---|---|
| 1.0-draft | 20 Nov 2026 | Draf awal: arsitektur native, tiga role dengan kontrak layanan, stub, Unit Gate, dan Integration Gate. |
| 1.1-draft | 20 Nov 2026 | Revisi: (1) arsitektur dipindah ke Docker Compose pada satu VM (batasan C-1); NFS Server tetap native, backend memakai volume NFS; dua jaringan Docker; port yang dipublikasikan diminimalkan. (2) Role B menjadi Platform & Storage Engineer (bootstrap host, NFS, firewall, boot order). (3) Kontrak layanan, stub, Unit Gate, Integration Gate, AC, NFR, dan risiko disesuaikan dengan Docker. (4) Keterangan yang bersifat administratif mata kuliah dihapus dari dokumen; PRD hanya memuat kebutuhan produk. (5) Sasaran T-6 diganti menjadi reproduksibilitas; ditambahkan fitur bootstrap host, boot order, dan batas sumber daya. |
| 1.2-rc | 20 Nov 2026 | Peninjauan menyeluruh menuju freeze: (1) nama produk ditetapkan **Tangguh** (menggantikan nama kerja LoadLab). (2) Service Contract dipindah dari Lampiran A ke `docs/contracts/service-contract.md` dengan tag `contracts-v1.0`; ditambah dokumen pendamping (architecture, ADR, work-breakdown, CONTRIBUTING, AGENTS). (3) Perbaikan cacat desain: tabrakan nama container stub vs backend asli di satu Docker daemon (P-8, BR-11, A.9, tiga berkas Compose Role C); port 443 untuk F-2.7 belum ada di daftar port yang dipublikasikan; aturan `DOCKER-USER` harus mencocokkan tujuan asli (`conntrack`) dan persisten; `pg_hba` tidak memuat jalur admin sehingga AC-4.1.1 tidak dapat dijalankan, ditambah peran `postgres`, `db_admin_password`, dan klien uji di jaringan `tangguh_data`; pemilik dan izin file secret agar terbaca container; kunci privat TLS tidak boleh di repository; HAProxy tidak dapat membaca file password statistik saat runtime (memakai hash lewat `env_file`) dan `init-addr` tidak boleh memakai `libc` bersama resolvers; nama volume `web_content` dan jaringan harus eksplisit (`name:`) agar AC-3.2.2 benar; pembuat volume `pgdata` belum ditetapkan; IG-1 dapat memutus DNS eksternal host; `ab` perlu `-l` untuk halaman dinamis; pola redirect setelah POST; rotasi log; paket `nfs-common`; OPcache pada R-5; OQ-6/OQ-8 dan syarat M0 disesuaikan. (4) Risiko R-16 sampai R-19 ditambahkan. |
| 1.2 | 9 Des 2026 | Freeze `prd-v1.0`. OQ-1 sampai OQ-5, OQ-7, OQ-8 dijawab (§16.1): target selesai 10 Des 2026 23.59 WIB, spesifikasi VPS kampus, registry, repository GitHub, sumber Docker, kerja di laptop, penugasan role. §12 dipadatkan ke 9–10 Des; C-4 diperbarui. Semua ADR menjadi `Accepted`. |

---

## Lampiran B — Skenario Demo

Skrip demo (≤ 10 menit). Pembagian: tiap role memperagakan bagiannya.

1. **DNS** — `nslookup www.tangguh.internal` dan `dig` seluruh record; tunjukkan `docker ps` (Role A).
2. **Distribusi beban** — refresh halaman atau loop `curl`: `X-Backend` bergantian; tunjukkan halaman statistik HAProxy (Role A).
3. **Konten terpusat** — ubah `VERSION` di `/srv/web`; kedua backend menampilkan versi baru ≤ 5 detik; coba tulis dari backend (`docker exec`) → ditolak (Role B).
4. **Data konsisten** — kirim entri buku tamu; entri tampil di kedua backend; tunjukkan baris di PostgreSQL (Role C).
5. **Failover** — loop `curl` berjalan; `docker stop backend1`; situs tetap 200, statistik menunjukkan DOWN; `docker start backend1`, kembali UP (Role A, C).
6. **Ketahanan data** — `docker rm -f db`, bangun ulang dari Compose; data buku tamu tetap ada (Role C).
7. **Keamanan** — dari klien, akses langsung ke 8081, 2049, dan 5432 ditolak; `ufw status` dan `docker ps` kolom Ports (Role B).
8. **Bukti layanan** — jalankan `tools/inventory.sh` dan tampilkan hasilnya (Role B).
