# Runbook: Bootstrap Host (M0)

| Atribut | Nilai |
|---|---|
| Pemilik | Role B (nama TBD) |
| Kapan | Hari 1 (M0), sebelum kerja paralel dimulai |
| Butuh | Akses `sudo` ke VM; akses internet ke registry image (OQ-3); nilai `SRV_IP`, `SUBNET`, gateway, dan DNS upstream dari dosen/lab |
| Mencakup | WB-B1, F-6.1, AC-6.1.1 sampai AC-6.1.3 |
| Hasil dicatat di | [PROGRESS.md](../PROGRESS.md) entri hari M0 |

Runbook ini menjadi dasar `scripts/bootstrap-host.sh`. Setelah langkah berjalan, ubah menjadi skrip yang idempotent dan uji ulang pada VM bersih (NFR-5.2). Jangan menulis rahasia ke file di dalam repo, ke grup chat, atau ke shell history.

**Aturan keras:** langkah di sini hanya menyentuh host dan sumber daya kontrak. Jangan menjalankan perintah global destruktif ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)).

---

## 0. Persiapan

- [ ] Nilai variabel [A.1](../contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container) dikonfirmasi: `SRV_IP = ________`, `SUBNET = ________`, `CLIENT_IP = ________`.
- [ ] Spesifikasi VM dicatat (OQ-2): CPU `__`, RAM `__ GB`, disk `__ GB`, versi Ubuntu `________`.
- [ ] Nama pengguna ketiga anggota di VM sudah ada dan dapat `sudo` (atau diputuskan lain).

```bash
export SRV_IP="192.168.10.10"        # ganti jika berbeda
export SUBNET="192.168.10.0/24"
```

## 1. IP Statis

Contoh netplan (nama antarmuka, gateway, dan DNS upstream diganti sesuai VM). Gunakan `netplan try` agar konfigurasi dibatalkan otomatis jika koneksi SSH terputus.

```yaml
# /etc/netplan/01-tangguh.yaml
network:
  version: 2
  ethernets:
    <IFACE>:
      dhcp4: false
      addresses: [192.168.10.10/24]
      routes:
        - to: default
          via: <GATEWAY>
      nameservers:
        addresses: [<UPSTREAM_DNS>]
```

```bash
sudo chmod 600 /etc/netplan/01-tangguh.yaml
sudo netplan try
ip -4 addr show <IFACE> | grep "$SRV_IP"
```

## 2. Docker Engine dan Compose v2

Ikuti dokumentasi resmi untuk Ubuntu (repositori apt resmi Docker, OQ-7): <https://docs.docker.com/engine/install/ubuntu/>. Langkah instalasi berubah antar versi, jadi tidak disalin ke sini.

```bash
docker version
docker compose version
```

- [ ] Versi Docker Engine dan Compose dicatat di PROGRESS.md: `Engine ____ / Compose ____`.

## 3. Akses Pengguna

```bash
sudo usermod -aG docker <username>     # ulangi untuk setiap anggota
# logout dan login ulang, lalu:
docker version && docker compose version    # harus berhasil tanpa sudo (AC-6.1.1)
```

Anggota grup `docker` setara root di host (C-7); hanya tambahkan anggota tim.

## 4. Paket NFS

```bash
sudo apt-get update
sudo apt-get install -y nfs-kernel-server nfs-common
```

Konfigurasi export dikerjakan di WB-B2 (runbook `nfs.md`), bukan di M0.

## 5. Jaringan dan Volume Docker

Nama dan subnet mengikuti kontrak A.1.

```bash
docker network create --driver bridge --subnet 172.30.10.0/24 tangguh_front
docker network create --driver bridge --internal --subnet 172.30.20.0/24 tangguh_data
docker volume create pgdata
```

```bash
docker network inspect tangguh_front tangguh_data \
  --format '{{.Name}} subnet={{range .IPAM.Config}}{{.Subnet}}{{end}} internal={{.Internal}}'
docker volume inspect pgdata --format '{{.Name}}'
```

- [ ] `tangguh_data` menunjukkan `internal=true` (AC-6.1.2).
- [ ] Jika subnet bentrok dengan jaringan yang sudah ada (`ip route`, `docker network ls`), jangan dipaksakan: ubah nilainya di A.1 lewat PR sebelum tag `contracts-v1.0`.

## 6. Direktori dan File Rahasia

Pemilik dan mode mengikuti [A.8](../contracts/service-contract.md#a8-konvensi).

```bash
sudo install -d -m 0750 -o root -g docker /etc/tangguh /etc/tangguh/secrets /etc/tangguh/tls

sudo bash <<'EOF'
set -euo pipefail
umask 077
cd /etc/tangguh/secrets
openssl rand -base64 24 > db_password
openssl rand -base64 24 > db_admin_password
openssl rand -base64 18 > stats_password
printf "STATS_PASSWORD_HASH='%s'\n" "$(openssl passwd -6 -stdin < stats_password)" > stats.env
chown root:docker db_password stats_password stats.env
chown root:root   db_admin_password
chmod 0444 db_password
chmod 0640 stats_password stats.env
chmod 0400 db_admin_password
EOF

ls -l /etc/tangguh/secrets
```

- [ ] Tidak ada isi file yang ditampilkan di layar atau dikirim lewat chat. Role A membaca `stats_password` langsung di VM; Role C tidak perlu membaca `db_admin_password`.
- [ ] Kunci TLS dibuat nanti oleh Role A (WB-A9) ke `/etc/tangguh/tls/`.

## 7. Pin dan Tarik Image

Tulis `compose/versions.env` dengan variabel `BIND9_IMAGE`, `HAPROXY_IMAGE`, `POSTGRES_IMAGE`, `PHP_APACHE_IMAGE` (lihat [A.8](../contracts/service-contract.md#a8-konvensi)). Pilih tag spesifik dari registry resmi (bukan `latest`; untuk PHP pilih varian Debian) dan simpan **referensi lengkap** di berkas itu. Jangan menyalin angka versi ke dokumen lain.

```bash
set -a; . compose/versions.env; set +a
for img in "$BIND9_IMAGE" "$HAPROXY_IMAGE" "$POSTGRES_IMAGE" "$PHP_APACHE_IMAGE"; do docker pull "$img"; done

# cadangan jika registry tidak terjangkau (R-4)
sudo install -d -m 0755 -o root -g docker /srv/backup/images
sudo docker save -o /srv/backup/images/tangguh-base-images.tar \
  "$BIND9_IMAGE" "$HAPROXY_IMAGE" "$POSTGRES_IMAGE" "$PHP_APACHE_IMAGE"
```

- [ ] Semua image tertarik dan tag tidak mengandung `latest`: `grep -n latest compose/versions.env` tidak menghasilkan apa pun.
- [ ] Jika registry tidak dapat dijangkau (OQ-3), impor image dengan `docker load` dari berkas cadangan di mesin lain dan catat di PROGRESS.md.

## 8. Verifikasi (Exit Bootstrap)

| AC | Perintah | Hasil yang diharapkan |
|---|---|---|
| AC-6.1.1 | `docker version && docker compose version` (tanpa `sudo`, oleh setiap anggota) | Berhasil |
| AC-6.1.2 | `docker network inspect tangguh_front tangguh_data` dan `docker volume inspect pgdata` | Subnet sesuai A.1; `tangguh_data` `Internal: true`; volume ada |
| AC-6.1.3 | `ip -4 addr` dan `ls -ld /etc/tangguh/secrets /etc/tangguh/tls` | `SRV_IP` aktif; direktori ada, `drwxr-x--- root docker` |

Catat hasil dan nilai variabel final di [PROGRESS.md](../PROGRESS.md), lalu beri tahu Role A agar tag `contracts-v1.0` dapat dibuat.

## Troubleshooting

| Gejala | Penyebab umum | Tindakan |
|---|---|---|
| SSH terputus setelah `netplan` | Gateway atau antarmuka salah | Gunakan `netplan try`; ia membatalkan sendiri setelah batas waktu |
| `docker: permission denied` | Belum logout/login setelah `usermod` | Login ulang atau `newgrp docker` |
| `docker network create` gagal: `Pool overlaps` | Subnet bentrok dengan jaringan lain | Periksa `ip route` dan `docker network ls`; ajukan perubahan A.1 |
| `docker pull` gagal | Tidak ada akses registry atau terkena batas pull | Gunakan `docker load` dari cadangan (OQ-3, R-4) |
