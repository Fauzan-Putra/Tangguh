# Bab 6. Hasil Uji Terintegrasi (Draf)

Status: hasil IG-1 sampai IG-5 di VPS kampus pada 9–10 Desember 2026. Firewall host (UFW + `DOCKER-USER`) **tidak dipasang** untuk pengumpulan ini (keputusan tim 10 Des, PR #27 ditahan sampai temuan security review selesai), sehingga AC-6.2.1, AC-6.2.3, dan AC-6.2.4 tidak diuji.

## 6.1 Lingkungan Uji

| Item | Nilai |
|---|---|
| Host | VPS kampus `a2-6`, VMware, Ubuntu 24.04.5 LTS, kernel 6.8, 2 core, 7,8 GiB RAM |
| Alamat | `SRV_IP=10.33.109.83/24`, gateway `10.33.109.254` |
| Docker | Engine 29.10.1, Compose v5.8.1 (repositori resmi Docker) |
| Image | `internetsystemsconsortium/bind9:9.20`, `haproxy:3.2.28-trixie`, `postgres:17.12-trixie`, `tangguh-web:0.1.0` (dibangun dari `php:8.3.37-apache-trixie`). Digest keempat image dasar dicocokkan dengan Docker Hub ([issue #7](https://github.com/Fauzan-Putra/Tangguh/issues/7)) |
| Klien uji | Host VPS sendiri (`10.33.109.83`, di dalam `SUBNET`). Laptop anggota saat itu mendapat `10.33.87.9/19`, di luar `SUBNET` ([#23](https://github.com/Fauzan-Putra/Tangguh/issues/23)) |
| Skrip | `tests/*.sh` di repository; keluaran lengkap di `evidence/` |

Karena klien uji adalah host itu sendiri, angka latensi tidak mencakup jaringan Wi-Fi atau LAN kampus.

## 6.2 Urutan Integrasi

| Gate | Isi | Tanggal | Hasil |
|---|---|---|---|
| WB-B1 | Bootstrap host: Docker, NFS, jaringan, volume, rahasia, arsip image | 9 Des | Lulus (AC-6.1.1–6.1.3) |
| UG-A | DNS + HAProxy dengan stub backend | 9 Des | 35 PASS, 0 FAIL, 3 SKIP (propagasi dan buku tamu tidak berlaku untuk stub; AC-1.3.1 harus dari klien lab) |
| UG-B (NFS) | Export `/srv/web`, volume uji read-only | 10 Des | Lulus |
| UG-C + IG-2 | `db` + backend `-dev` membaca konten dari NFS | 10 Des | Lulus |
| IG-3 | Stub dihentikan, backend asli di belakang HAProxy | 10 Des | Smoke test 11/11 |
| IG-4 | Inventaris (firewall ditunda) | 10 Des | Inventaris lulus (AC-6.5.1); firewall tidak dipasang |
| IG-5 | Uji menyeluruh termasuk reboot | 10 Des | Pulih 15 s setelah boot; smoke 11/11; failover 100% |

IG-1 (DNS) tercakup di UG-A: Bind9 sudah melayani `tangguh.internal` di `SRV_IP` sejak 9 Desember.

## 6.3 Sasaran Terukur (T-1 sampai T-8)

| ID | Sasaran | Target | Hasil | Status | Bukti |
|---|---|---|---|---|---|
| T-1 | Ketersediaan saat satu backend dimatikan | ≥ 99% HTTP 200; DOWN ≤ 10 s | **100%** (241/241); DOWN **3,9 s**; UP **1,6 s**. Setelah reboot: 100% (242/242), DOWN 3,1 s, UP 2,0 s | Lulus | `ig2-ig3-…/failover-…`, `ig4-ig5-…/failover-…` |
| T-2 | Pembagian beban 1:1 | 45–55% per backend | **50/50** dari 100 request, selalu bergantian | Lulus | `ig2-ig3-vps-20261210/summary.txt` |
| T-3 | Propagasi konten NFS → kedua backend | ≤ 5 s | **0,0–0,1 s** (smoke test); ≤ 3 s (uji manual) | Lulus | idem |
| T-4 | Konsistensi data | 100% entri terlihat di kedua backend | Entri yang ditulis lewat `backend1` tampil di `backend2` | Lulus | idem |
| T-5 | Pemulihan setelah reboot | Semua container `running` dan NFS terbaca ≤ 3 menit | Boot 12:30:23 UTC; kelima container start 12:30:37–38 (**±15 s**); `/health` dan `VERSION` dari NFS terbaca; tanpa intervensi | Lulus | `ig4-ig5-vps-20261210/summary.txt` |
| T-6 | Reproduksibilitas | Stack dibangun ulang ≤ 30 menit | Bootstrap + build image + `up -d` di VPS selesai dalam satu sesi; tidak diukur terpisah | Sebagian | issue #7, PROGRESS |
| T-7 | Beban `ab -l -n 1000 -c 20` | 0 gagal; p95 < 1 s | **0 gagal; p95 212 ms**; 136 request/detik | Lulus | `ig2-ig3-vps-20261210/load-…` |
| T-8 | Resolusi DNS | 100% record A.2 benar | 4/4 record A, reverse, NXDOMAIN benar | Lulus | `ug-a-vps-20261209/summary.txt` |

## 6.4 Acceptance Criteria Utama

| Area | AC | Hasil |
|---|---|---|
| DNS | AC-1.1.1–1.1.4, 1.2.1, 1.3.2 | Record A, reverse, NXDOMAIN, `named-checkconf` bersih; rekursi dari luar `SUBNET` → `REFUSED`. AC-1.3.1 (rekursi dari klien lab) **menunggu** laptop di `SUBNET`; rekursi dan forwarder dari host VPS → `NOERROR` |
| Load balancer | AC-2.1.1–2.1.3, 2.2.1, 2.2.2, 2.2.4, 2.3.1 | Distribusi 50/50; `X-Forwarded-For` tercatat dengan klien **host VPS** (`xff=10.33.109.83`), sedangkan uji dengan IP laptop sebagai klien **menunggu** laptop di `SUBNET`; failover 100%, backend yang dibuat ulang dengan IP baru dikenali dalam 1,5 s tanpa restart HAProxy, statistik 401 tanpa kredensial |
| NFS | AC-3.1.1, 3.1.3, 3.2.1, 3.2.2 | Export hanya ke `SRV_IP` `ro,root_squash`; tulis dari backend → `Read-only file system`; volume `web_content` bertipe NFS `ro,hard,actimeo=1`. AC-3.1.2 (mount dari laptop) **menunggu** |
| Database | AC-4.1.3, 4.2.1 | Data tetap ada setelah `docker rm -f db`; `db` tanpa port publik |
| Aplikasi | AC-5.1.1, 5.1.5, 5.2.1, 5.2.5 | `/health` 200 + `X-Backend`; buku tamu `303` lalu tampil; saat `db` mati halaman tetap 200 dengan pesan "Buku tamu sedang tidak tersedia" |
| Platform | AC-6.1.1–6.1.3, 6.2.2, 6.4.1–6.4.3 | Docker tanpa `sudo`; jaringan dan volume sesuai kontrak; port publik hanya 53/80/8404 di `SRV_IP` + `127.0.0.1:8081/8082`; semua container `unless-stopped`; Docker menunggu `nfs-server` (setelah reboot: `nfs-server` aktif 12:30:33, Docker 12:30:39); pulih otomatis setelah reboot |
| Firewall | AC-6.2.1, 6.2.3, 6.2.4 | **Tidak diuji**: firewall host tidak dipasang (PR #27 ditahan). Kontrol yang berjalan: port publik minimal, `db` tanpa port, port debug hanya `127.0.0.1`, `tangguh_data` internal |
| Inventaris | AC-6.5.1 | Lulus (§6.6) |

## 6.5 Analisis

**Failover.** HAProxy menandai backend DOWN dalam 3,9 detik dan UP lagi dalam 1,6 detik, jauh di bawah target 10 detik. Tidak ada request yang gagal karena `retries 2` dan `option redispatch` mengirim ulang request yang jatuh ke backend mati. Angka di VPS sejalan dengan uji stub (DOWN 5,5 s di VPS, 5,8 s di laptop).

**Beban: dua backend tidak menambah throughput.** Dengan dua backend p95 212 ms dan 136 request/detik; dengan satu backend p95 207 ms dan 138 request/detik. Pada uji stub (tanpa PHP dan database) angkanya sekitar 5.000 request/detik. Artinya batasnya ada pada sumber daya bersama: 2 core CPU yang dipakai bersama oleh kedua backend dan satu `db` yang ditanya di setiap halaman. Di satu host, manfaat dua backend adalah **ketersediaan**, bukan kecepatan. Penambahan kapasitas butuh host kedua (Bab 9).

**Propagasi konten.** Perubahan di `/srv/web` terlihat dalam ≤ 0,1 detik, lebih cepat dari perkiraan terburuk 3,5 detik di [architecture.md §3.2](../architecture.md#32-parameter-operasional) (cache atribut NFS `actimeo=1` + OPcache `revalidate_freq=2`). Berkas uji adalah berkas statis, jadi OPcache tidak terlibat; perubahan pada `index.php` bisa butuh sampai 2 detik tambahan.

**Satu FAIL yang dicatat.** Smoke test pertama setelah IG-3 melaporkan `X-Backend tidak bergantian` (distribusi 52/48). Uji dijalankan sekitar 10 detik setelah backend dibuat, sebelum `backend2` lulus dua health check (`rise 2`). Diulang setelah kedua backend UP: 11/11 PASS.

## 6.6 Inventaris Layanan (Bab 7)

Dari `tools/inventory.sh` di VPS setelah reboot, 10 Des 2026 19:49 WIB (berkas lengkap: [inventory-20261210-124921.txt](../../evidence/ig4-ig5-vps-20261210/inventory-20261210-124921.txt)). Hasil sebelum reboot (19:26 WIB) sama.

| Layanan | Jenis | Image / paket | Status | Restart | Port / protokol | Peran |
|---|---|---|---|---|---|---|
| `dns` | Container | `internetsystemsconsortium/bind9:9.20` | running | `unless-stopped` | `10.33.109.83:53` UDP/TCP | DNS `tangguh.internal`, rekursi untuk `SUBNET` |
| `haproxy` | Container | `haproxy:3.2.28-trixie` | running | `unless-stopped` | `10.33.109.83:80`, `:8404` TCP | Load balancer, statistik |
| `backend1` | Container | `tangguh-web:0.1.0` | running | `unless-stopped` | `127.0.0.1:8081` (debug) | Apache + PHP |
| `backend2` | Container | `tangguh-web:0.1.0` | running | `unless-stopped` | `127.0.0.1:8082` (debug) | Apache + PHP |
| `db` | Container | `postgres:17.12-trixie` | running | `unless-stopped` | tidak dipublikasikan | Buku tamu |
| NFS Server | Native | `nfs-kernel-server` 1:2.6.4-3ubuntu5.1 | active, enabled | systemd | 2049 TCP (export hanya `10.33.109.83`) | Konten `/srv/web` |
| Docker Engine | Native | `docker-ce` 29.10.1, Compose 5.8.1 | active, enabled | systemd | — | Platform container |
| UFW | Native | `ufw` 0.36.2 | aturan **tidak aktif** | — | — | Ditunda (PR #27) |

Jaringan: `tangguh_front` 172.30.10.0/24, `tangguh_data` 172.30.20.0/24 (`internal=true`). Volume: `pgdata` (local), `web_content` (NFS).

## 6.7 Belum Diuji

- AC-6.2.1, AC-6.2.3, AC-6.2.4 (firewall host): tidak dipasang untuk pengumpulan ini.
- AC-1.3.1 dan AC-2.1.3 dengan IP laptop sebagai `X-Forwarded-For`, AC-3.1.2: butuh klien di `10.33.192.0/20`; semua uji dijalankan dari host VPS.
- Fitur Should v1.1 (HTTPS, bobot 3:1 di backend asli, backup `pg_dump`, limit memori) tidak diuji di VPS karena tenggat; HTTPS dan bobot sudah lulus di uji lokal (Bab 3).
