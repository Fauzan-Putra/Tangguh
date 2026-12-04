# Arsitektur — Tangguh

| Atribut | Nilai |
|---|---|
| Status | Draft, mengikuti PRD 1.2-rc |
| Pemilik | Role A (Network & Traffic Engineer), dengan kontribusi Role B dan C |
| Terakhir diperbarui | 20 November 2026 |

Dokumen ini berisi **bagaimana** sistem dibangun. Isinya boleh berubah selama implementasi tanpa change request PRD, selama tidak mengubah fitur, acceptance criteria, atau NFR di [PRD](PRD-tangguh.md). Nilai antarmuka antar-role (nama, port, path, skema) ada di [Service Contract](contracts/service-contract.md) dan berubah lewat change request. Keputusan besar dicatat di [adr/](adr/README.md).

**Label verifikasi** yang dipakai di dokumen ini dan di ADR:
- **verified (sumber resmi)** — dicek di dokumentasi resmi produk terkait, dengan tautan sumber, pada 20 Nov 2026.
- **verified (sumber pihak ketiga)** — dicek di sumber non-resmi.
- **prior knowledge, unverified** — dari pengetahuan sebelumnya, belum dicek. Wajib dicek sebelum dijadikan dasar keputusan.
- **perlu dicek di M0/UG** — sengaja ditunda ke pengujian di VM nyata.

---

## Daftar Isi

1. [Prinsip Desain](#1-prinsip-desain)
2. [Diagram Komponen](#2-diagram-komponen)
3. [Angka Kunci (Single Source of Truth)](#3-angka-kunci-single-source-of-truth)
4. [Komponen & Justifikasi](#4-komponen--justifikasi)
5. [Alur Utama](#5-alur-utama)
6. [Desain Keamanan](#6-desain-keamanan)
7. [Lingkungan Kerja dan Mode Compose](#7-lingkungan-kerja-dan-mode-compose)
8. [Operasi dan Observability](#8-operasi-dan-observability)
9. [Tech Stack](#9-tech-stack)
10. [Yang Tidak Dipakai](#10-yang-tidak-dipakai)

---

## 1. Prinsip Desain

1. **Satu host, ketersediaan di tingkat layanan.** Kegagalan host berada di luar scope ([PRD §4.2](PRD-tangguh.md#42-non-goals--wont)). Yang dijaga adalah kegagalan satu container backend.
2. **Satu tanggung jawab per container.** Setiap layanan dipisah menjadi container sendiri, kecuali NFS yang berjalan native karena container NFS membutuhkan `privileged` ([ADR-0002](adr/0002-nfs-native-docker-volume.md)).
3. **Backend stateless.** Konten dari NFS (read-only), data dari PostgreSQL. Tidak ada state di *writable layer* container.
4. **Health check tidak bergantung pada database** ([ADR-0006](adr/0006-health-check-scope.md)). Gangguan database tidak boleh mengeluarkan semua backend sekaligus.
5. **Contract-first dan kerja paralel.** Antarmuka dibekukan lebih dulu, setiap ketergantungan punya stub ([ADR-0007](adr/0007-parallel-work-stubs-dev-mode.md)).
6. **Secure by default.** Port dipublikasikan seminimal mungkin, sumbernya dibatasi di `DOCKER-USER`, rahasia berada di luar repository ([ADR-0004](adr/0004-network-segmentation-firewall.md), [ADR-0005](adr/0005-secrets-handling.md)).
7. **Semuanya sebagai kode.** Compose, konfigurasi, skrip, dan runbook ada di repository; hasil yang tidak dapat direproduksi tidak dihitung selesai.

## 2. Diagram Komponen

```mermaid
flowchart TB
    CL["Klien<br/>browser / curl<br/>CLIENT_IP"]

    subgraph VM["Satu Ubuntu Server (SRV_IP)"]
        subgraph FW["Lapisan firewall host"]
            UFW["UFW: default deny, SSH dari SUBNET"]
            DU["DOCKER-USER: hanya SUBNET ke 53, 80, 8404"]
        end

        subgraph DOCKER["Docker Engine"]
            DNS["dns<br/>Bind9"]
            HA["haproxy"]
            subgraph FRONT["tangguh_front 172.30.10.0/24"]
                B1["backend1<br/>Apache + PHP"]
                B2["backend2<br/>Apache + PHP"]
            end
            subgraph DATA["tangguh_data 172.30.20.0/24 (internal)"]
                PG[("db<br/>PostgreSQL<br/>volume pgdata")]
            end
            VOL["volume web_content<br/>tipe NFS, ro"]
        end

        NFS["NFS Server (native)<br/>/srv/web, ro, root_squash"]
        SEC["/etc/tangguh/secrets, /etc/tangguh/tls"]
    end

    CL -->|"53 resolve www"| DU
    CL -->|"80 / 8404"| DU
    DU --> DNS
    DU --> HA
    HA -->|"GET /health tiap 2 s, round-robin"| B1
    HA -->|"GET /health tiap 2 s, round-robin"| B2
    B1 --- VOL
    B2 --- VOL
    VOL -->|"NFSv4 2049, dari SRV_IP"| NFS
    B1 -->|"SQL, scram-sha-256"| PG
    B2 -->|"SQL, scram-sha-256"| PG
    SEC -.->|"secret file"| B1
    SEC -.->|"secret file"| PG
    SEC -.->|"env_file"| HA
```

Hanya `dns` dan `haproxy` yang dapat dijangkau dari jaringan lab. Port debug `127.0.0.1:8081` dan `127.0.0.1:8082` hanya untuk pengguna di host. `db` tidak punya port yang dipublikasikan dan berada di jaringan `internal`.

## 3. Angka Kunci (Single Source of Truth)

Dokumen lain (PRD, kontrak, ADR, konfigurasi, skrip uji) harus memakai angka dari tabel ini. Jika angka berubah, ubah di sini dulu, lalu sinkronkan dokumen lain dalam PR yang sama. Nilai yang berbentuk antarmuka (nama, port, path) tetap bersumber di Service Contract.

### 3.1 Target (dari PRD §3.2)

| ID | Item | Nilai |
|---|---|---|
| T-1 | Ketersediaan saat satu backend dimatikan | ≥ 99% HTTP 200 selama 60 detik; DOWN terdeteksi ≤ 10 detik |
| T-2 | Distribusi beban (bobot sama) | 45–55% per backend dari 100 request |
| T-3 | Propagasi konten | ≤ 5 detik |
| T-4 | Konsistensi data | 100% entri tampil di kedua backend |
| T-5 | Pemulihan setelah reboot | ≤ 3 menit |
| T-6 | Reproduksibilitas | ≤ 30 menit, VM bersih, image tersedia lokal |
| T-7 | `ab -l -n 1000 -c 20` | 0 gagal; p95 < 1 detik |
| T-8 | Resolusi DNS | 100% record benar |

### 3.2 Parameter Operasional

| Area | Item | Nilai | Catatan |
|---|---|---|---|
| HAProxy | Health check | `GET /health` HTTP/1.1, harapan 200; `inter 2s`, `fastinter 1s`, `downinter 1s`, `fall 3`, `rise 2`, `timeout check 1s` | Deteksi DOWN terukur maks 5,8 s, UP maks 3,8 s (UG-A lokal, 5 percobaan); target 10 s |
| HAProxy | Timeout | `connect 1s`, `client 30s`, `server 30s`, `http-request 10s`, `http-keep-alive 2s` | `connect 1s` mempercepat retry ke backend yang mati |
| HAProxy | Retry | `retries 2`, `option redispatch` | Request yang gagal tersambung diteruskan ulang ke backend lain |
| HAProxy | Resolusi nama | `timeout resolve 1s`, `resolve_retries 3`, `hold nx/refused/timeout/other 30s` | IP baru dipakai ≤ 1 s (AC-2.2.4); hold 30 s membuat health check, bukan resolver, yang menentukan DOWN |
| HAProxy | Statistik | `stats refresh 2s`; pengguna `admin` | |
| HAProxy | Bobot default | `BACKEND1_WEIGHT=1`, `BACKEND2_WEIGHT=1` | Uji 3:1 lewat runtime API (AC-2.5.1) |
| TLS (v1.1) | Versi minimum, umur sertifikat | TLS 1.2; self-signed EC P-256, 825 hari | F-2.7, NFR-3.8 |
| DNS | TTL record | 300 s | |
| DNS | SOA serial | `YYYYMMDDNN` | Naikkan setiap mengubah zona |
| NFS | Opsi mount | `ro`, `hard`, `actimeo=1`, `nfsvers=4` | `actimeo=1` membatasi cache atribut menjadi 1 detik |
| NFS | Opsi export | `ro,sync,no_subtree_check,root_squash`, hanya `SRV_IP` | |
| PHP | OPcache | `validate_timestamps=1`, `revalidate_freq` ≤ 2 | Propagasi terburuk ≈ 1 s (NFS) + 2 s (OPcache) + 0,5 s (polling) = 3,5 s |
| Aplikasi | Nama buku tamu | 1–32 karakter (setelah trim) | |
| Aplikasi | Pesan buku tamu | 1–500 karakter | |
| Aplikasi | Daftar entri | 10 terbaru | |
| Aplikasi | Respons sukses `POST /` | `303` ke `GET /` | |
| Backup | Konten (rsync) | cron harian 02:00 ke `/srv/backup/web` | Jadwal usulan, boleh disetel Role B |
| Backup | PostgreSQL (`pg_dump`) | cron harian 02:15, `tangguh_YYYYMMDD.sql.gz`, simpan 7 terbaru | Jadwal usulan, boleh disetel Role C |
| Operasi | Rotasi log container | `json-file`, `max-size 10m`, `max-file 3` | |
| Operasi | Waktu reboot ke layanan pulih | ≤ 180 s | T-5 |
| Pengujian | Failover | Request tiap 0,2 s selama 60 s, `docker stop` pada detik ke-20 | |
| Pengujian | Deteksi/propagasi | 5 percobaan (deteksi), 10 percobaan (propagasi), nilai maksimum yang dipakai | NFR-1.1, NFR-1.3 |
| Port uji Role B | Rentang host | `9000-9099` | [A.9](contracts/service-contract.md#a9-namespace-dan-mode-pengembangan) |

### 3.3 Usulan Batas Sumber Daya (ditinjau setelah OQ-2)

Angka awal untuk F-6.8; ganti dengan hasil ukur setelah spesifikasi VM diketahui. Status: **prior knowledge, unverified**.

| Container | `mem_limit` usulan |
|---|---|
| `dns` | 128m (diterapkan) |
| `haproxy` | 128m (diterapkan) |
| stub `backend1`, `backend2` | 64m (diterapkan) |
| `backend1`, `backend2` | 256m masing-masing |
| `db` | 512m |
| Total container | ≈ 1,3 GB, di luar kebutuhan OS, NFS server, dan cache NFS |

## 4. Komponen & Justifikasi

| Komponen | Pilihan | Alasan | Alternatif yang ditolak |
|---|---|---|---|
| Isolasi layanan | Docker Compose, satu stack per role | Satu VM, tiga anggota; isolasi proses, jaringan, dan siklus hidup tanpa orkestrator ([ADR-0001](adr/0001-single-host-docker-compose.md)) | Banyak VM (tidak tersedia), Swarm/Kubernetes (berlebihan untuk satu host) |
| DNS internal | Bind9 container | Sesuai tujuan praktikum administrasi DNS; zona forward, reverse, rekursi terbatas | dnsmasq (kurang sesuai tujuan belajar zona dan ACL) |
| Domain | `tangguh.internal` | Dicadangkan ICANN untuk penggunaan privat; tidak bentrok dengan mDNS `.local` ([ADR-0003](adr/0003-internal-domain.md)) | `.local`, `.lab`, `.test` |
| Load balancer | HAProxy | Health check aktif, `redispatch`, statistik bawaan, resolver DNS Docker | Nginx OSS (health check aktif terbatas), Traefik (lebih berat) |
| Web backend | Apache + PHP (image resmi Debian) | Sederhana, cukup untuk aplikasi demo, UID `www-data` 33 selaras dengan kontrak NFS | PHP-FPM + Nginx (dua proses per container) |
| Konten bersama | NFS native + Docker volume tipe NFS | Sumber konten tunggal; mount dilakukan Docker daemon sehingga container tidak butuh hak khusus ([ADR-0002](adr/0002-nfs-native-docker-volume.md)) | Container NFS (butuh `privileged`), `rsync` antar-container (inkonsisten) |
| Database | PostgreSQL container, volume `pgdata` | Hak akses granular, `pg_hba`, `pg_dump`; volume `external` | SQLite di NFS (tidak aman untuk tulis paralel) |
| Firewall | UFW + chain `DOCKER-USER` | Docker melewati UFW untuk port yang dipublikasikan ([ADR-0004](adr/0004-network-segmentation-firewall.md)) | UFW saja (tidak efektif untuk port container) |

## 5. Alur Utama

### 5.1 Request normal

```mermaid
sequenceDiagram
    participant C as Klien
    participant D as dns (Bind9)
    participant H as haproxy
    participant B as backend1/2
    participant P as db (PostgreSQL)

    C->>D: A www.tangguh.internal?
    D-->>C: SRV_IP
    C->>H: GET / (SRV_IP:80)
    H->>B: GET / + X-Forwarded-For (round-robin)
    B->>P: SELECT 10 entri terbaru
    P-->>B: baris guestbook
    B-->>H: 200 + X-Backend: backend-N
    H-->>C: 200
```

### 5.2 Failover satu backend

```mermaid
sequenceDiagram
    participant C as Klien
    participant H as haproxy
    participant B1 as backend1
    participant B2 as backend2

    Note over H,B1: health check GET /health tiap 2 s
    C->>H: GET /
    H->>B1: request
    Note over B1: docker stop backend1
    H->>B1: check gagal ke-1, ke-2, ke-3 (≈ 7 s)
    Note over H: backend1 ditandai DOWN
    C->>H: GET /
    H->>B2: request (redispatch jika koneksi ke B1 gagal)
    B2-->>H: 200
    H-->>C: 200
    Note over B1: docker start backend1
    H->>B1: check berhasil 2 kali berturut-turut
    Note over H: backend1 UP, kembali menerima trafik
```

### 5.3 Pembaruan konten

1. Admin mengubah file di `/srv/web` (dengan `sudo`, pemilik `33:33`).
2. NFS server mengekspor perubahan; klien NFS di host memperbarui atribut dalam ≤ 1 detik (`actimeo=1`).
3. Apache membaca file; OPcache memvalidasi ulang timestamp dalam ≤ 2 detik.
4. Kedua backend menampilkan konten baru ≤ 5 detik (T-3).

### 5.4 Boot setelah reboot

1. `nfs-server.service` aktif dan mengekspor `/srv/web`.
2. `docker.service` mulai setelah `nfs-server.service` (drop-in systemd, AC-6.4.3).
3. Aturan `DOCKER-USER` dipasang kembali ([Service Contract A.7](contracts/service-contract.md#a7-firewall-dan-port-yang-dipublikasikan-role-b)).
4. Container dengan `restart: unless-stopped` dijalankan Docker; volume `web_content` di-mount saat container backend start.
5. `tools/inventory.sh` dan AC-3.2.1 memverifikasi pemulihan ≤ 3 menit (T-5).

### 5.5 Kegagalan komponen

Lihat tabel perilaku di [PRD §6.4](PRD-tangguh.md#64-perilaku-saat-komponen-gagal-graceful-degradation).

## 6. Desain Keamanan

| Lapisan | Kontrol | Sumber |
|---|---|---|
| Permukaan jaringan | Hanya `SRV_IP:53/80/8404` (443 pada v1.1); backend dan `db` tidak dipublikasikan; debug hanya di loopback | BR-7, A.7 |
| Sumber akses | `DOCKER-USER` hanya mengizinkan `SUBNET`, dicocokkan lewat `conntrack` pada tujuan asli | A.7, [ADR-0004](adr/0004-network-segmentation-firewall.md) |
| Segmentasi | `tangguh_data` bersifat `internal`; hanya backend dan `db` | A.1 |
| NFS | Export hanya ke `SRV_IP`, `ro`, `root_squash`; port 2049 tidak dibuka ke jaringan lab | A.3 |
| Database | User aplikasi hanya `SELECT`/`INSERT`; `scram-sha-256`; tanpa `trust` | A.4 |
| Aplikasi | Prepared statement, escape output, validasi panjang, `303` setelah POST | NFR-3.4 |
| Rahasia | File di luar repository; pemilik dan mode per file; kunci TLS tidak di repository; gitleaks di CI | BR-9, A.8, [ADR-0005](adr/0005-secrets-handling.md) |
| Hak container | Tidak ada `privileged`; tidak ada mount `docker.sock`; tag image di-pin | BR-8, BR-10 |
| Host | Hardening SSH (tanpa login root) pada v1.1 | F-6.3 |

**Batas kepercayaan.** Anggota grup `docker` setara root di host (C-7). Kontrol di atas melindungi dari klien lab, bukan dari sesama admin; karena itu `docker inspect` yang menampilkan `STATS_PASSWORD_HASH` diterima sebagai batasan lab, dengan hash, bukan kata sandi, yang tampil.

## 7. Lingkungan Kerja dan Mode Compose

| Lingkungan | Dipakai untuk | Catatan |
|---|---|---|
| VM Ubuntu bersama | Bootstrap host, NFS, firewall, Integration Gate, uji reboot | Satu Docker daemon bersama; tunduk pada [CONTRIBUTING §6](../CONTRIBUTING.md#6-aturan-vm-bersama) |
| Laptop anggota | Menulis kode dan konfigurasi, Unit Gate A dan C bila Docker lokal tersedia (OQ-8) | Port 53 dan 80 di laptop dapat dipetakan ke port lain; perilaku konfigurasi harus setara |

| Mode | Perintah (ilustrasi) | Dipakai oleh | Periode |
|---|---|---|---|
| Stub | `docker compose -p tangguh-stubs --env-file compose/versions.env -f compose/stubs/compose.stub.yaml up -d` | Role A | M1 |
| Role A | `docker compose -p tangguh-network --env-file compose/versions.env --env-file compose/network/site.env -f compose/network/compose.yaml up -d` | Role A | M1 dan seterusnya |
| Role A, HTTPS | `... -f compose/network/compose.yaml -f compose/network/compose.tls.yaml up -d` | Role A | Setelah F-2.7 aktif |
| Role C, M1 | `docker compose -p tangguh-data-web -f compose.yaml -f compose.dev.yaml -f compose.bind.yaml up -d` | Role C | M1 |
| Role C, IG-2 | `... -f compose.yaml -f compose.dev.yaml up -d` | Role C | IG-2 |
| Role C, terintegrasi | `... -f compose.yaml up -d` | Role C | IG-3 dan seterusnya |

Semua perintah dijalankan dari direktori masing-masing atau dengan jalur `-f` lengkap; image diambil dari `compose/versions.env` (`--env-file`). Rincian pemakaian nama ada di [A.9](contracts/service-contract.md#a9-namespace-dan-mode-pengembangan).

## 8. Operasi dan Observability

| Kebutuhan | Cara |
|---|---|
| Status backend real-time | Halaman `http://stats.tangguh.internal:8404/stats` (autentikasi) |
| Log container | `docker logs <nama>`; log akses Apache mencatat `X-Forwarded-For` |
| Log host | `journalctl -u docker -u nfs-server` |
| Inventaris dan bukti | `tools/inventory.sh` menulis `evidence/inventory-<tanggal>.txt` |
| Pemeriksaan otomatis | `tests/smoke-test.sh` (DNS, distribusi, health, propagasi, buku tamu) |
| Backup dan restore | rsync konten (Role B), `pg_dump` (Role C); restore diuji di AC-4.3.2 |
| Tanpa stack monitoring terpisah | Dibahas sebagai pengembangan lanjutan ([PRD §4.2](PRD-tangguh.md#42-non-goals--wont)) |

## 9. Tech Stack

Versi image tidak ditulis di dokumen; sumber kebenarannya `compose/versions.env`.

| Area | Pakai |
|---|---|
| OS | Ubuntu Server LTS |
| Container | Docker Engine + Docker Compose v2 (repositori resmi Docker, OQ-7) |
| DNS | Bind9 |
| Load balancer | HAProxy |
| Web | Apache + PHP (varian Debian), PDO PostgreSQL |
| Database | PostgreSQL |
| Penyimpanan bersama | `nfs-kernel-server` (host), `nfs-common` (host), Docker volume `local` tipe NFS |
| Firewall | UFW + iptables chain `DOCKER-USER` |
| Uji | bash, `curl`, `dig`/`nslookup`, `ab` (ApacheBench), `psql` |
| CI | GitHub Actions: gitleaks, shellcheck, hadolint, `docker compose config`, validasi konfigurasi HAProxy dan Bind9, pemeriksa tautan dokumen |

## 10. Yang Tidak Dipakai

Docker Swarm, Kubernetes, Keepalived, replikasi PostgreSQL, DNS sekunder, Prometheus/Grafana/Zabbix, WAF/IDS/SIEM, Let's Encrypt, container `privileged`, mount `docker.sock`, tag `latest`. Alasan ada di [PRD §4.2](PRD-tangguh.md#42-non-goals--wont).
