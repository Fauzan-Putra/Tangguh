# Bab 2. Arsitektur

Diagram lengkap (topologi, alur request, failover, pembaruan konten) ada di [diagrams.md](../diagrams.md); angka operasional dan justifikasi komponen di [architecture.md](../architecture.md). Bab ini merangkum arsitektur **sebagaimana berjalan di VPS** pada 10 Desember 2026.

## 2.1 Topologi

```mermaid
flowchart TB
    CL["Klien di jaringan kampus<br/>browser, curl, dig"]

    subgraph VPS["VPS kampus a2-6, Ubuntu 24.04, SRV_IP 10.33.109.83"]
        subgraph NETDEF["tangguh-network_default"]
            DNS["dns (Bind9)<br/>10.33.109.83:53 udp/tcp"]
        end
        subgraph FRONT["tangguh_front 172.30.10.0/24"]
            HA["haproxy<br/>10.33.109.83:80, :8404"]
            B1["backend1 Apache+PHP<br/>127.0.0.1:8081 debug"]
            B2["backend2 Apache+PHP<br/>127.0.0.1:8082 debug"]
        end
        subgraph DATA["tangguh_data 172.30.20.0/24 (internal)"]
            PG[("db PostgreSQL 17<br/>volume pgdata, tanpa port publik")]
        end
        NFS["NFS Server native<br/>/srv/web ro, root_squash, hanya SRV_IP"]
        VOL["volume web_content (NFSv4, ro)"]
    end

    CL -->|"DNS 53"| DNS
    CL -->|"HTTP 80, stats 8404"| HA
    HA --> B1
    HA --> B2
    B1 --- VOL
    B2 --- VOL
    VOL -->|"NFSv4"| NFS
    B1 -->|"SQL"| PG
    B2 -->|"SQL"| PG
```

Firewall host (UFW + chain `TANGGUH-DOCKER-USER`) dirancang di antara klien dan port yang dipublikasikan, tetapi **belum dipasang** (Bab 9.4). Diagram di [diagrams.md](../diagrams.md) menunjukkan rancangan lengkap termasuk firewall.

## 2.2 Komponen dan Alasan

| Komponen | Pilihan | Alasan |
|---|---|---|
| Isolasi layanan | Container Docker, satu Compose stack per role | Satu VPS untuk lima layanan dan tiga anggota; container memisahkan proses, jaringan, dan siklus hidup ([ADR-0001](../adr/0001-single-host-docker-compose.md)) |
| DNS | Bind9 di container, zona `tangguh.internal` + reverse | DNS otoritatif standar; port dipublikasikan ke `SRV_IP:53` agar tidak bentrok dengan `systemd-resolved` ([ADR-0003](../adr/0003-internal-domain.md)) |
| Load balancer | HAProxy, round-robin, health check `GET /health` | Health check aktif, resolver DNS Docker untuk backend yang dibuat ulang, halaman statistik |
| Backend | Dua container dari satu image `tangguh-web` (Apache + PHP 8.3) | Identik dan stateless; perbedaan hanya `BACKEND_NAME` |
| Konten | NFS Server native, dikonsumsi lewat volume Docker bertipe NFS, read-only | Satu sumber konten; kernel NFS di host lebih sederhana daripada NFS di container ([ADR-0002](../adr/0002-nfs-native-docker-volume.md)) |
| Data | PostgreSQL 17 di container, volume `pgdata` | Satu sumber data untuk kedua backend; data bertahan saat container dibuat ulang |
| Rahasia | Berkas di `/etc/tangguh/secrets/` (Docker secret / `env_file`) | Tidak ada rahasia di repository maupun image ([ADR-0005](../adr/0005-secrets-handling.md)) |

## 2.3 Alur Request

1. Klien me-resolve `www.tangguh.internal` ke Bind9 di `10.33.109.83:53` → `10.33.109.83`.
2. Klien mengirim HTTP ke HAProxy di `10.33.109.83:80`.
3. HAProxy memilih backend secara bergantian di antara backend yang lulus health check, menambahkan `X-Forwarded-For`, dan meneruskan request lewat `tangguh_front`.
4. Backend membaca berkas dari `/var/www/lab` (volume NFS, read-only) dan, untuk buku tamu, menulis/membaca PostgreSQL lewat `tangguh_data`.
5. Respons membawa header `X-Backend` sehingga backend yang melayani terlihat.

Bila satu backend gagal tiga health check berturut-turut (interval 1 s setelah gagal pertama), HAProxy menandainya DOWN dan semua request diarahkan ke backend lain; request yang sedang jatuh ke backend mati dikirim ulang (`retries 2`, `option redispatch`). Hasil terukur ada di Bab 6.

## 2.4 Segmentasi dan Kontrol Keamanan yang Berjalan

| Kontrol | Implementasi | Bukti |
|---|---|---|
| Port publik minimal | Hanya `10.33.109.83:53/80/8404`; debug backend `127.0.0.1:8081/8082` | inventaris (Bab 6.6) |
| Database terisolasi | `db` hanya di `tangguh_data` (`internal: true`), tanpa port publik; `pg_hba` `scram-sha-256` hanya dari `172.30.20.0/24` | `docker port db` kosong |
| Rekursi DNS terbatas | ACL Bind9 hanya untuk `SUBNET`; sumber lain `REFUSED` | `dns-test.sh` |
| NFS | Export hanya ke `SRV_IP`, `ro`, `root_squash`; backend tidak bisa menulis | `exportfs -v`, `Read-only file system` |
| Statistik | Basic Auth dengan hash SHA-512 crypt | 401 tanpa kredensial |
| Rahasia | Berkas `root:docker` / `root:root` dengan mode 0400–0640 | AC-6.1.3 |
| Firewall host | **Belum dipasang** (PR #27 ditahan) | Bab 9.4 |

## 2.5 Boot dan Pemulihan

Docker menunggu `nfs-server` saat boot (drop-in `docker.service.d/10-tangguh-nfs.conf`), sehingga volume NFS sudah bisa di-mount saat backend dijalankan. Semua container memakai `restart: unless-stopped`. Pada uji reboot, kelima container kembali berjalan ±15 detik setelah boot tanpa intervensi (Bab 6).
