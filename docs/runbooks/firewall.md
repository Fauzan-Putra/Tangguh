# Runbook: Firewall Host (UFW + `DOCKER-USER`)

| Atribut | Nilai |
|---|---|
| Pemilik | Role B |
| Kapan dipakai | WB-B4 (UG-B), IG-4, IG-5 (reboot), saat insiden |
| Prasyarat | WB-B1 selesai; stack `tangguh-network` berjalan; Tailscale aktif di VPS (`tailscale0`) |
| Terkait | F-6.2; AC-6.2.1 sampai AC-6.2.4; [Service Contract A.7](../contracts/service-contract.md#a7-firewall-dan-port-yang-dipublikasikan-role-b); [ADR-0004](../adr/0004-network-segmentation-firewall.md); issue #22, #23 |

## Cara kerja

| Lapisan | Berkas | Melindungi |
|---|---|---|
| `DOCKER-USER` | `configs/platform/docker-user.sh` → `/usr/local/sbin/tangguh-docker-user` | Port yang dipublikasikan container (53, 80, 8404). UFW tidak berlaku untuk port ini karena Docker memasang aturan iptables sendiri |
| Unit systemd | `configs/platform/tangguh-docker-user.service` | Memasang ulang aturan setiap Docker start (reboot, `systemctl restart docker`) |
| UFW | `configs/platform/ufw.sh` | Layanan native: SSH, `rpcbind` (111), `nfsd` (2049) |

Aturan `DOCKER-USER` (dicocokkan dengan tujuan asli lewat `conntrack`, karena paket sudah di-DNAT):

1. koneksi yang sudah berjalan → lanjut;
2. dari tiap rentang `SUBNET` ke `SRV_IP` port 53/udp, 53/tcp, 80/tcp, 8404/tcp → lanjut;
3. semua paket lain dengan tujuan asli `SRV_IP` → **DROP**;
4. sisanya (egress container, antar-container) → lanjut.

Lihat aturannya tanpa memasang: `configs/platform/docker-user.sh --env compose/network/site.env --dry-run`.

UFW: `default deny incoming`, `allow outgoing`, `22/tcp` dari tiap rentang `SUBNET`, dan `22/tcp` di `tailscale0`. Port lain lewat Tailscale tetap ditolak. Port 111 dan 2049 tidak dibuka; mount NFS host ke dirinya sendiri lewat `lo`.

> **Akses Tailscale.** Hanya SSH (`22/tcp`) di `tailscale0` yang diizinkan, supaya anggota yang laptopnya di luar `SUBNET` (mis. `10.33.64.0/19`, #23) tetap bisa SSH ke `100.98.61.116`. Ini tambahan dari A.7 ("SSH dari `SUBNET`"); matikan dengan `--no-tailscale` bila tim memutuskan lain.

## 0. Sebelum mulai (wajib)

1. Umumkan jendela uji di grup: firewall memengaruhi semua role.
2. Pastikan SSH lewat Tailscale jalan. Dari laptop, di **terminal kedua**: `ssh a2-6@100.98.61.116`. Biarkan sesi itu terbuka sampai selesai.
3. Jalankan dari root clone yang sudah memuat `compose/network/site.env` versi `main`.

## 1. Pasang `DOCKER-USER` (satu perintah per baris)

```bash
sudo install -m 0644 -o root -g root compose/network/site.env /etc/tangguh/site.env
sudo install -m 0755 -o root -g root configs/platform/docker-user.sh /usr/local/sbin/tangguh-docker-user
sudo install -m 0644 -o root -g root configs/platform/tangguh-docker-user.service /etc/systemd/system/tangguh-docker-user.service
sudo systemctl daemon-reload
sudo systemctl enable --now tangguh-docker-user
sudo iptables -S DOCKER-USER
```

Harapan: 11 aturan berlabel `tangguh` untuk dua rentang `SUBNET`. Docker **tidak** di-restart.

## 2. Pasang UFW

```bash
sudo configs/platform/ufw.sh --enable
```

Dengan `--enable`, skrip **lebih dulu** memeriksa sesi SSH yang sedang aktif. Bila ada sesi dari alamat yang tidak akan diizinkan (mis. laptop di `10.33.87.x`), skrip berhenti **tanpa mengubah aturan UFW apa pun**, supaya tidak terkunci. Sambung ulang lewat Tailscale atau dari `SUBNET`, lalu ulangi. `--force` hanya dipakai bila sudah yakin ada sesi lain yang aman.

## 3. Verifikasi

| AC | Dari | Perintah | Harapan |
|---|---|---|---|
| AC-6.2.1 | VPS | `sudo ufw status verbose` | `deny (incoming)`; 22/tcp hanya dari rentang `SUBNET` dan `22/tcp on tailscale0` |
| Tailscale hanya SSH | laptop via Tailscale | `nc -zv -w 3 100.98.61.116 22`; `nc -zv -w 3 100.98.61.116 111`; `nc -zv -w 3 100.98.61.116 2049` | 22 berhasil; 111 dan 2049 timeout |
| — | VPS | `tests/smoke-test.sh --mode integrated` | 11 PASS (uji dari host tidak melewati `DOCKER-USER`) |
| AC-6.2.2 | VPS | `docker ps --format '{{.Names}}: {{.Ports}}'` | hanya `SRV_IP:53/80/8404` dan `127.0.0.1:8081/8082` |
| AC-6.2.3 | laptop di `SUBNET` | `dig @10.33.109.83 www.tangguh.internal +short`; `curl -sI http://10.33.109.83/`; `curl -s -o /dev/null -w '%{http_code}\n' http://10.33.109.83:8404/stats` | berhasil (`401` untuk stats tanpa kredensial) |
| AC-6.2.3 | laptop di `SUBNET` | `nc -zv -w 3 10.33.109.83 5432`; `nc -zv -w 3 10.33.109.83 2049`; `nc -zv -w 3 10.33.109.83 8081`; `nc -zv -w 3 10.33.109.83 8082` | ditolak atau timeout |
| AC-6.2.4 (sumber luar) | VPS | `docker run --rm busybox:1.37 wget -q -T 3 -O- http://10.33.109.83/health` (container di bridge default, di luar `SUBNET`) | timeout |
| AC-6.2.4 (persisten) | VPS, IG-5 | reboot (atau `sudo systemctl restart docker` di jendela uji), lalu `sudo iptables -S DOCKER-USER` dan `systemctl is-active tangguh-docker-user` | aturan tetap ada; `active` |

Catatan: setelah firewall aktif, `tests/dns-test.sh` bagian AC-1.3.2 (query dari container di bridge default) mendapat timeout, bukan `REFUSED`, karena paket sudah dibuang di `DOCKER-USER`. Bukti `REFUSED` dari Bind9 diambil sebelum firewall (UG-A 9 Des, IG-3 10 Des).

## 4. Masalah umum

| Gejala | Penyebab | Tindakan |
|---|---|---|
| Laptop tidak bisa `dig`/`curl` ke `SRV_IP` | IP laptop di luar `SUBNET` (cek `ip -4 addr`) | Pindah ke jaringan `10.33.192.0/20`, atau ubah `SUBNET` lewat change request (#23), lalu pasang ulang langkah 1 |
| SSH baru ditolak | Sumber di luar `SUBNET` dan bukan Tailscale | SSH ke `100.98.61.116` lewat Tailscale |
| Aturan hilang setelah reboot | Unit tidak aktif | `systemctl status tangguh-docker-user`; `sudo systemctl enable --now tangguh-docker-user` |
| `tangguh-docker-user` gagal: `chain DOCKER-USER not found` | Docker belum siap | `sudo systemctl restart tangguh-docker-user` setelah `docker info` berhasil |

## 5. Rollback

```bash
sudo systemctl disable --now tangguh-docker-user
sudo iptables -F DOCKER-USER
```

`iptables -F DOCKER-USER` termasuk pengecualian CONTRIBUTING §6. Mematikan UFW (`sudo ufw disable`) memengaruhi semua role: hanya saat insiden, umumkan dulu, dan catat di PROGRESS.
