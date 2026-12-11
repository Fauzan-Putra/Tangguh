# Runbook: NFS Server (`/srv/web`)

| Atribut | Nilai |
|---|---|
| Pemilik | Role B |
| Kapan dipakai | WB-B2/WB-B3 (UG-B), IG-2, IG-5 (reboot), saat insiden |
| Prasyarat | WB-B1 selesai (paket `nfs-kernel-server`, `nfs-common`; `nfs-server` aktif) |
| Terkait | F-3.1, F-3.2, F-6.4; AC-3.1.x, AC-3.2.x, AC-6.4.3; [Service Contract A.3](../contracts/service-contract.md#a3-nfs-role-b-spesifikasi-role-c-pemakaian); [ADR-0002](../adr/0002-nfs-native-docker-volume.md) |

## Berkas

| Berkas di repo | Tujuan di host |
|---|---|
| `configs/platform/exports` | `/etc/exports.d/tangguh.exports` |
| `configs/platform/docker.service.d/10-tangguh-nfs.conf` | `/etc/systemd/system/docker.service.d/10-tangguh-nfs.conf` |

## 1. Pasang dan migrasi konfigurasi export

Prosedur ini memindahkan konfigurasi Tangguh dari `/etc/exports` ke fragment `/etc/exports.d/tangguh.exports`.

**Prasyarat:** Pastikan tidak ada konfigurasi export lain yang akan tertimpa. Backup konfigurasi sebelum migrasi. Jangan menjalankan `exportfs -ra` sebelum definisi lama Tangguh di `/etc/exports` dihapus. Jalankan prosedur ini dari root clone repository pada host yang berwenang dan dalam maintenance window yang telah disepakati tim.

Dari root clone repository, siapkan direktori dan backup konfigurasi:

```bash
set -Eeuo pipefail

sudo install -d -m 0755 -o 33 -g 33 /srv/web

BACKUP="/etc/exports.pre-tangguh-fragment.$(date +%Y%m%d-%H%M%S)"
sudo cp -a /etc/exports "$BACKUP"
echo "Backup created: $BACKUP"

sudo install -d -m 0755 /etc/exports.d
if sudo test -e /etc/exports.d/tangguh.exports; then
    echo "ERROR: /etc/exports.d/tangguh.exports already exists; inspect and back it up before proceeding." >&2
    exit 1
fi

sudo install -m 0644 -o root -g root configs/platform/exports /etc/exports.d/tangguh.exports
```

Selanjutnya, edit `/etc/exports`:

```bash
sudoedit /etc/exports
```

Hapus **hanya** baris export lama milik Tangguh berikut:

```text
/srv/web 10.33.109.83(ro,sync,no_subtree_check,root_squash)
```

Pertahankan komentar dan seluruh konfigurasi export milik pihak lain. Pastikan tidak ada definisi `/srv/web` yang duplikat di `/etc/exports` dan `/etc/exports.d/` sebelum melanjutkan.

Setelah dipastikan hanya ada satu definisi `/srv/web`, terapkan dan verifikasi:

```bash
set -Eeuo pipefail
sudo exportfs -ra
sudo exportfs -v
```

Harapan: hanya satu export `/srv/web` dengan client `10.33.109.83` dan opsi `ro,sync,no_subtree_check,root_squash`.

Jika validasi gagal, hentikan deployment dan lakukan rollback pada Bagian 5. Jangan restart Docker.

Pasang Docker NFS dependency drop-in dari root clone repository:

```bash
set -Eeuo pipefail

DROPIN_SOURCE="configs/platform/docker.service.d/10-tangguh-nfs.conf"
DROPIN_DEST="/etc/systemd/system/docker.service.d/10-tangguh-nfs.conf"

test -f "$DROPIN_SOURCE"

if sudo test -e "$DROPIN_DEST"; then
    if sudo cmp -s "$DROPIN_SOURCE" "$DROPIN_DEST"; then
        echo "Existing Docker NFS drop-in matches repository."
    else
        echo "ERROR: existing Docker NFS drop-in differs. Back up and review before replacement." >&2
        exit 1
    fi
else
    sudo install -D -m 0644 "$DROPIN_SOURCE" "$DROPIN_DEST"
fi

sudo systemctl daemon-reload
```

`daemon-reload` hanya membaca ulang unit systemd; Docker tidak di-restart dan container tetap berjalan. Urutan baru berlaku pada boot berikutnya.

### Sinkronisasi konten awal (WB-B2)

Salin konten aplikasi ke akar `/srv/web`. Jalankan setelah direktori dan export NFS disiapkan.

Pastikan source dan destination benar sebelum menggunakan `--delete`.

**Preflight dan dry-run:**

```bash
set -Eeuo pipefail

test -d app
test -f app/health
grep -qx 'OK' app/health
sudo test -d /srv/web

sudo rsync -an --delete --exclude README.md \
  --chown=33:33 --chmod=D0755,F0644 app/ /srv/web/
```

Periksa seluruh output dry-run. Pastikan source adalah direktori `app/` dari repository yang benar dan destination adalah `/srv/web/`. Jika daftar perubahan sudah benar dan tidak menghapus konten yang masih diperlukan, jalankan:

```bash
set -Eeuo pipefail
sudo rsync -a --delete --exclude README.md \
  --chown=33:33 --chmod=D0755,F0644 app/ /srv/web/
```

## 2. Verifikasi

| AC | Perintah | Harapan |
|---|---|---|
| AC-3.1.1 | `sudo exportfs -v` | `/srv/web 10.33.109.83(...ro...root_squash...)`, tidak ada klien lain |
| Izin (A.3) | `stat -c '%a %u:%g %n' /srv/web /srv/web/*` | Direktori 755, file 644, pemilik/grup `33:33` sesuai ketentuan Service Contract A.3 |
| AC-6.4.3 | `[[ "$(systemctl show docker -p After)" == *nfs-server.service* ]] && echo PASS` | `nfs-server.service` tercantum sebagai dependency Docker |
| AC-3.1.2 | Dari laptop di luar host yang diizinkan: `sudo mount -t nfs4 10.33.109.83:/srv/web /mnt` | Server menolak mount (`access denied`), karena export hanya mengizinkan `SRV_IP`. Timeout tidak dianggap bukti kelulusan. |

Untuk uji AC-3.1.2, pastikan direktori mount `/mnt` tersedia dan lakukan hanya dari klien yang memang berada di luar daftar host yang diizinkan. Lepaskan mount setelah pengujian bila mount berhasil karena konfigurasi server belum sesuai harapan.

## 3. Uji volume (WB-B3, tanpa menyentuh `web_content`)

Memakai volume `web_content_test` dan container `nfs-test` (nama uji, Service Contract A.9). Jalankan dari root clone repository pada Docker host:

```bash
set -Eeuo pipefail

if docker volume inspect web_content_test >/dev/null 2>&1; then
    echo "ERROR: web_content_test already exists; do not reuse or remove it without confirming ownership." >&2
    exit 1
fi
if docker container inspect nfs-test >/dev/null 2>&1; then
    echo "ERROR: nfs-test already exists; do not reuse or remove it without confirming ownership." >&2
    exit 1
fi

test -f compose/network/site.env
test -f compose/versions.env

mapfile -t SRV_IP_VALUES < <(
    awk -F= '$1 == "SRV_IP" { gsub(/[[:space:]]/, "", $2); print $2 }' compose/network/site.env
)
if (( ${#SRV_IP_VALUES[@]} != 1 )) || [[ -z "${SRV_IP_VALUES[0]}" ]]; then
    echo "ERROR: compose/network/site.env must define exactly one non-empty SRV_IP." >&2
    exit 1
fi
SRV_IP="${SRV_IP_VALUES[0]}"

set -a
. compose/versions.env
set +a
: "${HAPROXY_IMAGE:?HAPROXY_IMAGE is not set in compose/versions.env}"

docker volume create --driver local \
  --opt type=nfs \
  --opt "o=addr=$SRV_IP,nfsvers=4,ro,hard,actimeo=1" \
  --opt device=:/srv/web \
  web_content_test

docker run -d --name nfs-test \
  -v web_content_test:/data:ro \
  "$HAPROXY_IMAGE" sleep infinity

health_output="$(docker exec nfs-test cat /data/health)"
printf '%s\n' "$health_output"
if [[ "$health_output" != "OK" ]]; then
    echo "FAIL: /data/health did not contain OK." >&2
    exit 1
fi

if output="$(docker exec nfs-test touch /data/x 2>&1)"; then
    echo "FAIL: NFS volume is unexpectedly writable." >&2
    exit 1
elif grep -Fq "Read-only file system" <<< "$output"; then
    echo "PASS: NFS volume is read-only."
else
    echo "FAIL: unexpected error from read-only test:" >&2
    echo "$output" >&2
    exit 1
fi

docker volume inspect -f '{{.Driver}} {{.Options}}' web_content_test
```

Harapan: `cat` mencetak `OK`; `touch` gagal dengan `Read-only file system` (AC-3.1.3 pada volume uji); inspeksi menunjukkan driver `local`, `type=nfs`, `ro`, `hard`, dan `actimeo=1` (AC-3.2.2 pada volume uji).

Propagasi (≤ 5 detik, AC-3.2.1 pada volume uji):

```bash
(
    set -Eeuo pipefail

    probe_name=".nfs-probe-$(date +%s)-$$"
    host_probe="/srv/web/$probe_name"

    cleanup() {
        sudo rm -f -- "$host_probe"
    }
    trap cleanup EXIT

    printf '%s\n' "$probe_name" | sudo tee "$host_probe" >/dev/null
    start_ns="$(date +%s%N)"
    deadline_ns=$((start_ns + 5000000000))

    while ! docker exec nfs-test grep -qx "$probe_name" "/data/$probe_name" 2>/dev/null; do
        now_ns="$(date +%s%N)"
        if (( now_ns >= deadline_ns )); then
            echo "FAIL: NFS propagation exceeded 5 seconds." >&2
            exit 1
        fi
        sleep 0.1
    done

    end_ns="$(date +%s%N)"
    awk -v start="$start_ns" -v end="$end_ns" \
        'BEGIN { printf "terlihat setelah %.3f s\n", (end-start)/1000000000 }'
)
```

Harapan: file probe yang dibuat pada host terlihat dari container dalam waktu maksimal 5 detik. File probe dihapus otomatis oleh `trap` saat blok pengujian selesai.

### Pembersihan resource uji

Jalankan hanya jika `nfs-test` dan `web_content_test` dibuat oleh sesi pengujian ini. Jangan hapus resource dengan nama yang sama apabila kepemilikannya belum dipastikan.

```bash
set -Eeuo pipefail
docker rm -f nfs-test
docker volume rm web_content_test
```

## 4. Masalah umum

| Gejala | Penyebab | Tindakan |
|---|---|---|
| `mount.nfs: access denied` saat volume dipakai | Export `/srv/web` belum dikonfigurasi dengan benar atau alamat klien tidak diizinkan | `sudo exportfs -v`; periksa `/etc/exports` dan `/etc/exports.d/tangguh.exports` |
| Container backend gagal start setelah reboot: `no such file or directory` / timeout mount | Docker start sebelum NFS | Periksa drop-in (AC-6.4.3); `sudo systemctl status nfs-server` |
| Backend `403`/`404` untuk semua berkas | Pemilik/izin `/srv/web` salah | Periksa izin dan jalankan ulang `rsync` dengan `--chown=33:33 --chmod=D0755,F0644` setelah dry-run ditinjau |
| Opsi volume tidak berubah setelah edit Compose | Docker tidak memperbarui volume yang sudah ada | Hentikan pemakai volume, lalu buat ulang volume sesuai prosedur A.3 setelah memastikan tidak ada layanan yang masih menggunakannya. Jangan hapus volume production secara langsung. |

## 5. Rollback

Gunakan backup `/etc/exports` yang dibuat sebelum migrasi. Ganti placeholder timestamp berikut dengan path backup aktual yang dicetak saat proses instalasi.

Sebelum memulihkan backup, bandingkan kondisi `/etc/exports` saat ini dengan backup. Jika ada perubahan export lain setelah migrasi, jangan langsung menimpa file; rekonsiliasi perubahan tersebut secara manual agar konfigurasi role lain tidak hilang.

```bash
set -Eeuo pipefail

BACKUP="/etc/exports.pre-tangguh-fragment.TIMESTAMP"
if [[ "$BACKUP" == *TIMESTAMP* ]]; then
    echo "ERROR: replace TIMESTAMP with the actual backup filename before running rollback." >&2
    exit 1
fi
sudo test -f "$BACKUP"

sudo cp -a "$BACKUP" /etc/exports
sudo rm -f /etc/exports.d/tangguh.exports
sudo exportfs -ra
sudo exportfs -v
```

Harapan: konfigurasi export kembali ke kondisi sebelum migrasi. Pastikan output `sudo exportfs -v` sesuai dengan isi backup dan tidak ada export milik role lain yang hilang.

Rollback ini hanya mengembalikan konfigurasi export. Jangan menghapus Docker NFS dependency drop-in sebagai bagian dari rollback ini karena dependency tersebut merupakan konfigurasi terpisah dan telah digunakan pada pengujian IG-5.

Jika drop-in perlu dihapus, lakukan sebagai prosedur rollback terpisah setelah memverifikasi konfigurasi sebelumnya dan memastikan tidak ada layanan yang bergantung padanya. Jangan menjalankan `exportfs -ua` karena perintah tersebut mencabut seluruh export, termasuk yang mungkin dimiliki role lain.

Simpan backup sampai validasi deployment dan acceptance testing selesai.

## 6. Hasil validasi reboot IG-5 (10 Desember 2026)

Uji reboot IG-5 telah dilaksanakan pada VPS kampus `a2-6` (`10.33.109.83`) pada 10 Desember 2026 oleh anggota tim yang berwenang.

**Evidence utama:**
- `evidence/ig4-ig5-vps-20261210/summary.txt`
- `evidence/ig4-ig5-vps-20261210/inventory-20261210-122657.txt` (sebelum reboot)
- `evidence/ig4-ig5-vps-20261210/inventory-20261210-124921.txt` (sesudah reboot)
- `evidence/ig4-ig5-vps-20261210/failover-20261210-123246.txt`

### 6.1 Kondisi pengujian

- Host: `a2-6` (`10.33.109.83`)
- Repository clone: `~/tangguh-a`
- Branch: `main`
- Commit: `dddb2d3`
- Waktu reboot dimulai: 10 Desember 2026, 19:30:13 WIB (12:30:13 UTC)
- Timestamp system boot berdasarkan `uptime -s`: 19:30:23 WIB (12:30:23 UTC). Timestamp ini bukan waktu SSH kembali dapat diakses.

Firewall UFW dan DOCKER-USER tidak diterapkan selama pengujian karena keputusan tim untuk menunda deployment PR #27. AC-6.2.1, AC-6.2.3, dan AC-6.2.4 tidak diuji.

### 6.2 Hasil setelah reboot

**Native services:**

| Service | Waktu aktif (UTC) | Hasil |
|---|---|---|
| `nfs-server` | 12:30:33 | Active |
| `docker` | 12:30:39 | Active |

NFS aktif sebelum Docker, sesuai dependency boot order pada AC-6.4.3.

**Docker containers:**

| Container | Waktu mulai (UTC) | Hasil |
|---|---|---|
| `dns` | 12:30:37 | Running |
| `haproxy` | 12:30:37 | Running |
| `db` | 12:30:37 | Running |
| `backend1` | 12:30:38 | Running |
| `backend2` | 12:30:38 | Running |

Container terakhir mulai berjalan pada 12:30:38 UTC, yaitu 25 detik setelah perintah reboot pada 12:30:13 UTC dan 15 detik setelah timestamp system boot pada 12:30:23 UTC. Seluruh container mulai berjalan dalam target pemulihan maksimal 180 detik. Waktu SSH kembali dapat diakses tidak dicatat secara eksplisit.

Seluruh container menggunakan restart policy `unless-stopped`, sesuai AC-6.4.2.

### 6.3 Validasi NFS dan aplikasi

Setelah reboot, pengujian menghasilkan:

| Pemeriksaan | Hasil |
|---|---|
| Backend 1 health check | `OK` |
| Backend 2 health check | `OK` |
| Pembacaan `VERSION` melalui NFS volume | `v1` |
| Propagasi file antar-backend pada IG-2/IG-3 | 0,0 detik |
| NFS server | Active |

Hasil tersebut menunjukkan bahwa backend dapat kembali mengakses konten melalui volume NFS setelah reboot.

### 6.4 Hasil integration dan failover test

Integration smoke test menghasilkan:
- 11 PASS
- 0 FAIL
- 0 SKIP

Failover test menghasilkan:
- 242 request.
- 242 HTTP 200 (100%).
- Backend 1 terdeteksi DOWN dalam 3,1 detik.
- Backend 1 pulih kembali dalam 2,0 detik.

### 6.5 Status acceptance criteria

| Acceptance Criteria | Status | Evidence |
|---|---|---|
| AC-6.4.1 — Pemulihan setelah reboot maksimal 180 detik | PASS | IG-5 |
| AC-6.4.2 — Restart policy container | PASS | Inventory IG-4 |
| AC-6.4.3 — NFS aktif sebelum Docker | PASS | IG-5 |
| AC-6.5.1 — Inventaris layanan | PASS | Inventory IG-4 |
| AC-6.2.2 — Pemetaan port container | PASS untuk port mapping | Inventory IG-4 |
| AC-6.2.1 — Firewall filtering | PENDING | Firewall belum diterapkan |
| AC-6.2.3 — Aturan firewall host | PENDING | Firewall belum diterapkan |
| AC-6.2.4 — Persistensi firewall | PENDING | Firewall belum diterapkan |

### 6.6 Catatan dan keterbatasan

1. Hasil IG-5 membuktikan pemulihan service dan container setelah reboot pada konfigurasi host saat pengujian dilakukan.
2. Bukti pengujian ini belum membuktikan penerapan perubahan lokal terbaru pada `configs/platform/exports` ke `/etc/exports.d/tangguh.exports`.
3. Konfigurasi export NFS terbaru perlu diverifikasi setelah deployment terkoordinasi.
4. Firewall belum diterapkan. UFW berstatus inactive dan unit `tangguh-docker-user` belum terpasang. Temuan exposure RPC/NFS pada wildcard listening sockets dicatat sebagai keterbatasan keamanan yang memerlukan tindak lanjut.
5. Seluruh hasil pengujian merujuk pada evidence yang tersedia di repository, bukan pengujian ulang.