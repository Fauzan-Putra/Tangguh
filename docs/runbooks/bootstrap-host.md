# Runbook: Bootstrap Host (M0)

| Atribut | Nilai |
|---|---|
| Pemilik | Role B |
| Kapan | M0, setelah input dan persetujuan tersedia |
| Butuh | Akses `sudo` ke VM Ubuntu; akses ke Docker APT dan registry; nilai jaringan yang disetujui |
| Mencakup | WB-B1, F-6.1, AC-6.1.1 sampai AC-6.1.3 |
| Hasil dicatat di | [PROGRESS.md](../PROGRESS.md) |

Runbook ini memakai implementasi yang ada di `scripts/bootstrap-host.sh`. Jalankan dari root clone repository, dalam jendela yang disetujui tim karena skrip memasang paket, mengaktifkan layanan, mengubah keanggotaan grup, dan membuat sumber daya Docker bernama. Jangan jalankan sebelum seluruh input wajib dikonfirmasi.

Skrip memverifikasi konfigurasi IP yang sudah ada; skrip **tidak** mengatur IP statis, gateway, DNS host, firewall, export NFS, atau file sertifikat/kunci TLS. Jangan menjalankan perintah global destruktif pada VM bersama ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)).

## 0. Persiapan dan input

- [ ] Pastikan persetujuan untuk Service Contract 1.4-rc sudah diperoleh. Nilai A.1 yang tercatat saat ini adalah `SRV_IP=10.33.109.83`, `SUBNET=10.33.192.0/20,10.33.109.0/24`, dan `CLIENT_IP=10.33.203.28`; konfirmasi ulang sebelum dipakai.
- [ ] Pastikan `SRV_IP` sudah aktif pada interface yang dipilih dan default route memakai gateway yang dikonfirmasi. Atur jaringan melalui prosedur host yang disetujui, terpisah dari skrip ini.
- [ ] Service Contract A.1 mencatat dua resolver kampus (`10.13.10.13` dan `172.16.30.10`), sedangkan skrip menerima satu `DNS_UPSTREAM`. Pilih satu nilai yang disetujui. Skrip hanya memvalidasi format IPv4; skrip tidak mengatur DNS atau menguji keterjangkauannya.
- [ ] Konfirmasi daftar persis user yang boleh ditambahkan ke grup `docker`. VM memakai akun bersama `a2-6` ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)); keberadaan akun itu tidak menggantikan persetujuan keanggotaan grup. Anggota grup `docker` memiliki hak setara root.
- [ ] Pastikan `compose/versions.env` ada dan berisi empat referensi upstream serta `WEB_IMAGE_TAG`.
- [ ] Pastikan tersedia akses jaringan ke Docker APT resmi dan registry image. Arsip image yang sudah ada akan dipertahankan, bukan ditimpa.

| Variabel lingkungan | Wajib | Tujuan dan nilai |
|---|---:|---|
| `SRV_IP` | Ya | IPv4 server. Nilai A.1 saat ini `10.33.109.83`; harus sudah terpasang pada interface. |
| `SUBNET` | Ya | Daftar CIDR klien dipisahkan koma. Nilai A.1 saat ini `10.33.192.0/20,10.33.109.0/24`. |
| `GATEWAY` | Ya | IPv4 gateway yang harus cocok dengan default route interface. Gunakan nilai yang dikonfirmasi di VM. |
| `DNS_UPSTREAM` | Ya | Satu IPv4 resolver. Pilih nilai A.1 yang disetujui; skrip hanya memvalidasi sintaks. |
| `NETWORK_INTERFACE` | Ya | Nama interface yang sudah ada dan membawa `SRV_IP`. Konfirmasi di VM. |
| `TANGGUH_TEAM_USERS` | Ya | Daftar username Linux dipisahkan koma; hanya masukkan user yang disetujui dan sudah ada. |
| `TANGGUH_DOCKER_GPG_FINGERPRINT` | Ya | Fingerprint kunci primer Docker yang diverifikasi dari sumber resmi; tidak ada nilai default. |
| `CLIENT_IP` | Tidak | IPv4 klien penguji. Nilai A.1 saat ini `10.33.203.28`; periksa ulang karena dapat berubah. Jika diisi, harus berada dalam salah satu CIDR `SUBNET`. |
| `TANGGUH_VERSIONS_FILE` | Tidak | Lokasi file pin; default `compose/versions.env`. |
| `TANGGUH_IMAGE_ARCHIVE` | Tidak | Lokasi arsip absolut; default `/srv/backup/images/tangguh-base-images.tar`. |

### Fingerprint Docker

Ambil key dari endpoint resmi Docker dan periksa fingerprint kunci primer dengan GnuPG. Langkah ini dapat dilakukan di workstation tepercaya yang memiliki `curl` dan GnuPG; tidak perlu mengubah VM. Cocokkan hasilnya dengan sumber resmi Docker; jangan gunakan nilai dari blog atau mirror yang tidak diverifikasi. Jika fingerprint primer yang berwenang tidak dapat dipastikan, hentikan persiapan dan jangan menebak nilainya.

Sumber: [dokumentasi instalasi Docker untuk Ubuntu](https://docs.docker.com/engine/install/ubuntu/) dan [key Docker resmi](https://download.docker.com/linux/ubuntu/gpg) (**verified (sumber resmi)**).

```bash
curl -fsSL https://download.docker.com/linux/ubuntu/gpg |
  gpg --batch --no-options --with-colons --show-keys --fingerprint -
```

Ambil fingerprint kunci primer (bukan fingerprint subkey) setelah verifikasi, lalu set `TANGGUH_DOCKER_GPG_FINGERPRINT` pada perintah eksekusi. Skrip menolak input yang kosong, format yang salah, atau fingerprint yang tidak cocok dengan keyring.

## 1. Jalankan skrip

Jalankan dari root clone yang memuat `compose/versions.env`. Ganti placeholder hanya dengan nilai yang telah disetujui. Nilai IP/CIDR pada contoh berasal dari A.1 versi 1.4-rc dan tetap harus dikonfirmasi sebelum digunakan. Hapus baris `CLIENT_IP` jika tidak diperlukan.

```bash
sudo env \
  SRV_IP='10.33.109.83' \
  SUBNET='10.33.192.0/20,10.33.109.0/24' \
  GATEWAY='<IPv4 gateway yang dikonfirmasi>' \
  DNS_UPSTREAM='<satu IPv4 resolver yang disetujui>' \
  NETWORK_INTERFACE='<nama interface yang dikonfirmasi>' \
  CLIENT_IP='10.33.203.28' \
  TANGGUH_TEAM_USERS='<daftar username yang disetujui, dipisahkan koma>' \
  TANGGUH_DOCKER_GPG_FINGERPRINT='<fingerprint primer yang diverifikasi>' \
  bash scripts/bootstrap-host.sh
```

Skrip juga menerima `--srv-ip`, `--subnet`, `--gateway`, `--dns-upstream`, `--interface`, `--team-users`, `--client-ip`, `--versions-file`, dan `--image-archive`. Fingerprint hanya diterima lewat `TANGGUH_DOCKER_GPG_FINGERPRINT`. Jalankan `bash scripts/bootstrap-host.sh --help` untuk ringkasan opsi.

## 2. Pemeriksaan jaringan dan paket

Sebelum perubahan, skrip memeriksa OS Ubuntu, format input, daftar CIDR (termasuk duplikat jaringan), keanggotaan `CLIENT_IP` jika diberikan, IP persis pada `NETWORK_INTERFACE`, dan gateway pada default route interface tersebut. CIDR klien bukan subnet interface server. Skrip tidak menerapkan konfigurasi IP statis.

Untuk Docker, skrip menolak paket yang tidak kompatibel dan instalasi parsial. Jalur host baru hanya berlaku jika kelima paket Docker belum terpasang dan tidak ada binary/service Docker yang sudah ada; skrip memasang prasyarat APT lalu lima paket resmi: `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, dan `docker-compose-plugin`. Pada instalasi lengkap, skrip hanya memverifikasi prasyarat dan paket; tidak memasang atau menaikkan versi paket Docker. Kedua jalur memvalidasi repository/keyring, menjalankan `apt-get update`, dan memastikan versi paket terpasang tersedia dari repository resmi, lalu mengaktifkan layanan Docker. Metadata APT saat ini tidak membuktikan asal historis unduhan paket.

NFS adalah tahap terpisah: skrip menjalankan `apt-get install -y nfs-kernel-server nfs-common` dan mengaktifkan `nfs-kernel-server` pada setiap eksekusi. APT dapat memasang atau memperbarui paket NFS sesuai kandidat repository. Export NFS dikonfigurasi pada WB-B2, bukan oleh skrip ini.

## 3. Sumber daya host dan Docker

- Skrip menambahkan hanya user yang disebut di `TANGGUH_TEAM_USERS` ke grup `docker`.
- Skrip membuat atau memverifikasi `tangguh_front` (`172.30.10.0/24`) dan `tangguh_data` (`172.30.20.0/24`, `internal=true`), lalu membuat atau memverifikasi volume `pgdata`. Subnet Docker ini tetap terpisah dari CIDR klien A.1.
- Skrip membuat `/etc/tangguh`, `/etc/tangguh/secrets`, dan `/etc/tangguh/tls` dengan owner `root:docker` dan mode `0750`. Skrip tidak membuat atau mengubah isi sertifikat/kunci TLS; file TLS dikerjakan Role A.
- File rahasia yang belum ada dibuat secara acak. File yang sudah ada tidak ditimpa; skrip menolak symlink dan file non-regular, memeriksa konsistensi pasangan `stats_password`/`stats.env` bila keduanya ada, lalu memastikan owner/mode yang diwajibkan A.8. Jika path tidak aman atau pasangan tidak konsisten, skrip berhenti. Jangan tampilkan atau salin isi file rahasia.
- Skrip tidak mengatur firewall, export NFS, atau layanan aplikasi.

## 4. Pin, pull, dan arsip image

`compose/versions.env` memuat `BIND9_IMAGE`, `HAPROXY_IMAGE`, `POSTGRES_IMAGE`, `PHP_APACHE_IMAGE`, dan `WEB_IMAGE_TAG`. Empat referensi pertama adalah image upstream yang divalidasi dan ditarik. `WEB_IMAGE_TAG` adalah tag image lokal `tangguh-web` yang dibangun Role C; skrip tidak menarik atau menyimpan image tersebut sebagai image upstream.

Jika target arsip belum ada, skrip menyimpan empat image upstream dengan `docker save` ke `/srv/backup/images/tangguh-base-images.tar` (atau path `TANGGUH_IMAGE_ARCHIVE`). Jika arsip sudah ada, skrip tetap menarik image yang di-pin, mempertahankan arsip lama, lalu berhenti tanpa membandingkan isi arsip dengan pin saat ini. Arsip baru juga perlu diverifikasi setelah dibuat.

## 5. Verifikasi setelah eksekusi

Jalankan pemeriksaan berikut dan catat hasil aktual di [PROGRESS.md](../PROGRESS.md). Jangan menandai AC sebagai lulus sebelum bukti VM tersedia.

| AC / pemeriksaan | Perintah | Hasil yang diharapkan |
|---|---|---|
| AC-6.1.1 | `docker version && docker compose version` sebagai setiap user yang disetujui, tanpa `sudo` | Kedua perintah berhasil setelah sesi login memuat grup `docker`. |
| AC-6.1.2 | `docker network inspect tangguh_front tangguh_data --format '{{.Name}} subnet={{range .IPAM.Config}}{{.Subnet}}{{end}} internal={{.Internal}}'` | `tangguh_front`: `172.30.10.0/24`, internal false; `tangguh_data`: `172.30.20.0/24`, internal true. |
| AC-6.1.2 | `docker volume inspect pgdata` | Volume bernama `pgdata` ada. |
| AC-6.1.3 | `ip -o -4 addr show dev "$NETWORK_INTERFACE"` dan `ip -4 route show default dev "$NETWORK_INTERFACE"` | Output memuat `SRV_IP` dan default route `via` sama persis dengan `GATEWAY`. |
| Direktori | `sudo stat -c '%U:%G %a %n' /etc/tangguh /etc/tangguh/secrets /etc/tangguh/tls` | Ketiga direktori menunjukkan `root:docker` dan mode `750`. |
| File rahasia | `sudo stat -c '%U:%G %a %n' /etc/tangguh/secrets/db_password /etc/tangguh/secrets/db_admin_password /etc/tangguh/secrets/stats_password /etc/tangguh/secrets/stats.env` | `db_password` `root:docker 444`; `db_admin_password` `root:root 400`; `stats_password` dan `stats.env` `root:docker 640`. Periksa metadata saja, jangan tampilkan isi file. |

Verifikasi image dan arsip tanpa memuat arsip ke daemon:

```bash
set -a; . compose/versions.env; set +a
docker image inspect "$BIND9_IMAGE" "$HAPROXY_IMAGE" "$POSTGRES_IMAGE" "$PHP_APACHE_IMAGE" >/dev/null
ARCHIVE="${TANGGUH_IMAGE_ARCHIVE:-/srv/backup/images/tangguh-base-images.tar}"
sudo test -s "$ARCHIVE"
sudo tar -xOf "$ARCHIVE" manifest.json
```

`docker image inspect` harus berhasil untuk keempat image. `manifest.json` harus mencantumkan tag yang sama dengan empat referensi di `compose/versions.env`. Jika arsip lama tidak cocok, jangan menimpanya; minta persetujuan untuk memakai path arsip baru dan ulangi verifikasi. Skrip sendiri tidak memverifikasi isi arsip yang sudah ada.
