# Runbook: HAProxy (container `haproxy`) dan Stub Backend

| Atribut | Nilai |
|---|---|
| Pemilik | Role A |
| Kapan dipakai | M1 (UG-A, dengan stub), IG-3, IG-5, saat insiden |
| Prasyarat | Bootstrap host selesai; `compose/versions.env` berisi `HAPROXY_IMAGE`; `/etc/tangguh/secrets/stats.env` dan `stats_password` ada ([A.8](../contracts/service-contract.md#a8-konvensi)) |
| Terkait | F-2.1 sampai F-2.7, F-6.6, F-6.7; AC-2.x, AC-6.6.1, AC-6.7.1; [Service Contract A.6](../contracts/service-contract.md#a6-haproxy-role-a); [ADR-0006](../adr/0006-health-check-scope.md) |

## Berkas

| Berkas | Isi |
|---|---|
| `configs/network/haproxy/haproxy.cfg` | Frontend `fe_web` (:80, :443 bila TLS), backend `be_web`, statistik `fe_stats` (:8404), resolver Docker |
| `configs/network/haproxy/errors/503-tangguh.http` | Halaman 503 "Layanan sedang dalam pemeliharaan" (F-2.5) |
| `configs/network/tls/make-selfsigned-cert.sh` | Membuat `tangguh.crt` dan `tangguh.key` di `/etc/tangguh/tls` (F-2.7) |
| `compose/network/compose.yaml` | Service `haproxy` (dan `dns`) |
| `compose/network/compose.tls.yaml` | Override HTTPS: port 443, sertifikat, `TANGGUH_TLS=1` |
| `compose/stubs/compose.stub.yaml` | Stub `backend1`/`backend2` (project `tangguh-stubs`) |
| `tools/stubs/dummy-backend.cfg` | Backend tiruan: `/health` → `OK`, header `X-Backend`, log `X-Forwarded-For` |

Nilai waktu ada di [architecture.md §3.2](../architecture.md#32-parameter-operasional). Pengguna halaman statistik adalah `admin`; kata sandinya di `/etc/tangguh/secrets/stats_password`.

## 1. Menjalankan

Variabel yang dipakai di bawah:

```bash
cd ~/tangguh
NET="docker compose -p tangguh-network --env-file compose/versions.env --env-file compose/network/site.env -f compose/network/compose.yaml"
STUB="docker compose -p tangguh-stubs --env-file compose/versions.env -f compose/stubs/compose.stub.yaml"
```

**M1 (dengan stub):**

```bash
$STUB up -d                  # backend1, backend2 tiruan, tanpa port host
$NET up -d                   # dns + haproxy
```

**IG-3 (cut-over ke backend asli):** jalankan berurutan bersama Role C.

```bash
$STUB down                   # stub berhenti; nama backend1/backend2 bebas
# Role C: docker compose -p tangguh-data-web ... -f compose.yaml up -d   (tanpa compose.dev.yaml)
tests/smoke-test.sh          # HAProxy tidak diubah dan tidak di-restart
```

`$STUB down` aman karena stack stub tidak memakai volume. Jangan menjalankan `down -v` pada stack lain.

## 2. Mengubah konfigurasi

1. Ubah `haproxy.cfg`, lalu `tests/config-test.sh` (menjalankan `haproxy -c`).
2. Muat ulang tanpa memutus koneksi yang sedang berjalan: `docker kill -s USR2 haproxy` (reload master-worker). Bila ragu, `docker restart haproxy` (situs mati ±1 detik).
3. Angka baru (interval, timeout) ditulis dulu di architecture.md §3.2.

## 3. Operasi harian

```bash
# Status backend dari runtime API (sama dengan halaman statistik)
docker exec haproxy sh -c 'echo "show stat" | socat stdio /var/lib/haproxy/admin.sock' \
  | awk -F, '$1=="be_web"{print $2, $18, $74}'

# Keluarkan backend dengan rapi untuk pemeliharaan, lalu kembalikan
docker exec haproxy sh -c 'echo "set server be_web/backend1 state drain" | socat stdio /var/lib/haproxy/admin.sock'
docker exec haproxy sh -c 'echo "set server be_web/backend1 state ready" | socat stdio /var/lib/haproxy/admin.sock'

# Bobot sementara (hilang saat restart); permanen lewat BACKEND1_WEIGHT/BACKEND2_WEIGHT
docker exec haproxy sh -c 'echo "set weight be_web/backend1 3" | socat stdio /var/lib/haproxy/admin.sock'
```

Halaman statistik: `http://stats.tangguh.internal:8404/stats` (pengguna `admin`).

## 4. HTTPS (F-2.7, v1.1)

Aktifkan hanya setelah Role B mengizinkan 443 di `DOCKER-USER`.

```bash
sudo configs/network/tls/make-selfsigned-cert.sh          # /etc/tangguh/tls/tangguh.{crt,key}
$NET -f compose/network/compose.tls.yaml up -d haproxy
tests/tls-test.sh                                         # AC-2.6.1, AC-2.6.2
```

Kunci dibuat `root:99` mode 0440 (HAProxy di image berjalan sebagai UID/GID 99). Nonaktifkan dengan `$NET up -d haproxy` (tanpa override).

## 5. Verifikasi (UG-A, IG-3, IG-5)

| Perintah | AC |
|---|---|
| `tests/config-test.sh` | AC-1.1.4, validasi HAProxy dan Compose |
| `tests/smoke-test.sh --mode stub` (M1) atau `tests/smoke-test.sh` (IG-3 dan seterusnya) | AC-6.6.1, AC-1.1.x, AC-2.1.x, AC-2.3.1 |
| `tests/failover-test.sh` | AC-2.2.1, AC-2.2.2, AC-2.3.2, T-1 |
| `tests/failover-test.sh --detect-trials 5` | NFR-1.1 |
| `tests/recreate-test.sh --force-new-ip` | AC-2.2.4 |
| `$STUB stop` lalu buka situs (atau IG: hentikan kedua backend) | AC-2.2.3, AC-2.4.1 (503 kustom) |
| `tests/distribution-test.sh --weights 3:1` | AC-2.5.1 |
| `tests/load-test.sh --compare` | AC-6.7.1, T-7 |
| `tests/tls-test.sh` | AC-2.6.1, AC-2.6.2 |

Uji yang menghentikan `backend1`/`backend2` milik Role C (setelah IG-3) wajib memakai `--yes` dan hanya dijalankan dalam jendela uji global yang diumumkan ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)). Hasil tersimpan di `evidence/`.

## 6. Troubleshooting

| Gejala | Penyebab umum | Tindakan |
|---|---|---|
| Semua request 503 | Kedua backend DOWN atau belum ada di `tangguh_front` | `show stat`; `docker network inspect tangguh_front`; backend harus bernama `backend1`/`backend2` |
| Backend `MAINT (resolution)` | Nama tidak ditemukan di DNS Docker > 30 s | Container belum dibuat atau tidak di `tangguh_front` |
| Statistik selalu 401 dengan kata sandi benar | `stats.env` berisi hash dari kata sandi lain, atau `$` di-interpolasi | Buat ulang hash (runbook bootstrap §6); nilai harus dalam tanda kutip tunggal |
| `haproxy` gagal start: `cannot bind socket` | Port 80/8404 di `SRV_IP` dipakai proses lain | `sudo ss -ltnp 'sport = :80'` |
| `X-Forwarded-For` di log backend selalu `172.x.0.1` | Request dari host lewat docker-proxy | Normal untuk uji dari host; uji AC-2.1.3 dari klien lab dengan `XFF_EXPECT=<IP klien>` |
| HTTPS gagal: `No Private Key found` | Kunci tidak di-mount sebagai `tangguh.crt.key` atau tidak terbaca UID 99 | Periksa `compose.tls.yaml` dan izin `tangguh.key` |

## 7. Rollback

```bash
git checkout <commit-sebelumnya> -- configs/network/haproxy
docker kill -s USR2 haproxy || docker restart haproxy
```
