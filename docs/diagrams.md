# Diagram Topologi dan Alur Trafik — Tangguh

Pemilik: Role A (F-7.4). Diagram ini dipakai di laporan dan slide. Nilai alamat dari [Service Contract A.1](contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container); jika A.1 berubah, ubah diagram di PR yang sama.

## 1. Topologi

> Status 10 Des 2026: node `UFW + DOCKER-USER` adalah rancangan; firewall host belum dipasang di VPS (PR #27, laporan Bab 9.4). Komponen lain berjalan seperti diagram.

```mermaid
flowchart TB
    subgraph LAN["Jaringan kampus SUBNET 10.33.192.0/20 + 10.33.109.0/24"]
        CL["Klien / penguji<br/>browser, curl, dig"]
    end

    subgraph VPS["VPS kampus Ubuntu Server, SRV_IP 10.33.109.83"]
        FW["UFW + DOCKER-USER<br/>hanya SUBNET ke 53, 80, 8404 (443 v1.1)<br/>SSH 22 dari SUBNET"]

        subgraph NETDEF["tangguh-network_default"]
            DNS["dns (Bind9)<br/>SRV_IP:53 udp/tcp<br/>zona tangguh.internal + reverse"]
        end

        subgraph FRONT["tangguh_front 172.30.10.0/24"]
            HA["haproxy<br/>SRV_IP:80, :8404 (:443 v1.1)<br/>round-robin, health check /health"]
            B1["backend1<br/>Apache + PHP<br/>127.0.0.1:8081 (debug)"]
            B2["backend2<br/>Apache + PHP<br/>127.0.0.1:8082 (debug)"]
        end

        subgraph DATA["tangguh_data 172.30.20.0/24, internal"]
            PG[("db PostgreSQL :5432<br/>volume pgdata")]
        end

        NFS["NFS Server native<br/>/srv/web ro, root_squash<br/>hanya untuk SRV_IP"]
        VOL["volume web_content<br/>tipe NFS, ro"]
    end

    CL -->|"DNS 53"| FW
    CL -->|"HTTP 80 / stats 8404"| FW
    FW --> DNS
    FW --> HA
    HA --> B1
    HA --> B2
    B1 --- VOL
    B2 --- VOL
    VOL -->|"NFSv4 2049"| NFS
    B1 -->|"SQL"| PG
    B2 -->|"SQL"| PG
```

| Komponen | Alamat dan port | Terjangkau dari klien | Pemilik |
|---|---|---|---|
| `dns` | `10.33.109.83:53` UDP/TCP | Ya (`SUBNET`) | Role A |
| `haproxy` | `10.33.109.83:80`, `:8404` (`:443` v1.1) | Ya (`SUBNET`) | Role A |
| `backend1`, `backend2` | `:80` di `tangguh_front` dan `tangguh_data`; debug `127.0.0.1:8081/8082` | Tidak | Role C |
| `db` | `:5432` di `tangguh_data` | Tidak | Role C |
| NFS | `2049`, hanya `SRV_IP` | Tidak | Role B |

## 2. Alur Request Normal

```mermaid
sequenceDiagram
    autonumber
    participant C as Klien
    participant D as dns
    participant H as haproxy
    participant B as backend1 / backend2
    participant P as db

    C->>D: A www.tangguh.internal?
    D-->>C: 10.33.109.83 (TTL 300)
    C->>H: GET / ke 10.33.109.83:80
    H->>B: GET / + X-Forwarded-For (round-robin)
    B->>P: SELECT 10 entri terbaru
    P-->>B: baris guestbook
    B-->>H: 200 + X-Backend: backend-N
    H-->>C: 200
```

## 3. Alur Failover

```mermaid
sequenceDiagram
    participant C as Klien
    participant H as haproxy
    participant B1 as backend1
    participant B2 as backend2

    loop tiap 2 s (1 s setelah gagal)
        H->>B1: GET /health
        H->>B2: GET /health
    end
    Note over B1: docker stop backend1
    H-xB1: check gagal 1, 2, 3
    Note over H: backend1 DOWN (terukur ±5,8 s di UG-A)
    C->>H: GET /
    H->>B2: diteruskan ke backend2 (redispatch bila koneksi ke backend1 gagal)
    B2-->>C: 200
    Note over B1: docker start backend1
    H->>B1: check berhasil 2 kali
    Note over H: backend1 UP (terukur ±2 s di UG-A)
```

## 4. Alur Pembaruan Konten

```mermaid
flowchart LR
    A["Admin: sudo ubah /srv/web"] --> N["NFS export /srv/web"]
    N -->|"cache atribut ≤ 1 s (actimeo=1)"| V["volume web_content di host"]
    V --> B1["backend1 (OPcache ≤ 2 s)"]
    V --> B2["backend2 (OPcache ≤ 2 s)"]
    B1 --> R["Konten baru di kedua backend ≤ 5 s (T-3)"]
    B2 --> R
```
