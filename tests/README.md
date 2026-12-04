# tests/

Pemilik: **Role A**. Skrip uji yang dijalankan terhadap stub (UG-A) dan terhadap stack terintegrasi (IG-3, IG-5). Semua skrip mencetak `PASS`/`FAIL`/`SKIP` dan keluar dengan kode 0 hanya bila tidak ada `FAIL`. Bantuan: `<skrip> -h`.

| Skrip | Fungsi | AC / target | Butuh |
|---|---|---|---|
| `config-test.sh` | Validasi statis: zona vs `site.env`, serial, `named-checkconf -z`, `haproxy -c` (HTTP, TLS, stub), `docker compose config`. Dipakai CI | AC-1.1.4 | docker (opsional) |
| `smoke-test.sh` | DNS, health, distribusi, `X-Forwarded-For`, statistik, propagasi konten, buku tamu. `--mode stub` untuk M1 | AC-6.6.1 | dig, curl; di host VPS untuk cek 8081/8082 |
| `dns-test.sh` | Record A, NXDOMAIN, reverse, rekursi dari dalam/luar `SUBNET`, `named-checkconf` | AC-1.1.x, AC-1.2.1, AC-1.3.x, T-8 | dig |
| `failover-test.sh` | Lalu lintas 60 s, `docker stop` pada detik 20, `docker start` pada detik 40; `--detect-trials 5` untuk NFR-1.1 | AC-2.2.1, AC-2.2.2, AC-2.3.2, T-1 | docker (host) |
| `recreate-test.sh` | Container dibuat ulang (`--force-new-ip` menjamin IP baru), HAProxy mengenalinya tanpa restart | AC-2.2.4 | docker (host) |
| `distribution-test.sh` | 100 request, 1:1 atau `--weights 3:1` lewat runtime API | AC-2.1.1, AC-2.5.1 | curl |
| `load-test.sh` | `ab -l -n 1000 -c 20`; `--compare` untuk 1 vs 2 backend | AC-6.7.1, T-7 | ab |
| `tls-test.sh` | HTTPS 200, TLS ≥ 1.2, redirect 301 | AC-2.6.1, AC-2.6.2 | curl, openssl |
| `lib/common.sh` | Fungsi bersama (dimuat, tidak dijalankan) | — | — |
| `docs/check_links.py` | Tautan relatif dan anchor di semua Markdown (CI) | — | python3 |

## Nilai yang dipakai

- `SRV_IP`, `SUBNET` (daftar CIDR dipisah koma), `CLIENT_IP` dibaca dari `compose/network/site.env` (salinan Service Contract A.1). Ganti sementara dengan variabel lingkungan, mis. `SRV_IP=... tests/dns-test.sh`, atau `SITE_ENV=<berkas lain>`.
- `EXPECTED_A` (default `SRV_IP`): IP yang harus dijawab record A. `WWW_IP`: alamat untuk HTTP bila berbeda dengan jawaban DNS (uji lokal).
- `STATS_PASSWORD_FILE` (default `/etc/tangguh/secrets/stats_password`). Kata sandi dikirim ke curl lewat stdin, tidak lewat argumen.
- Ambang (10 s, 99%, 45–55%, p95 1 s) dari [architecture.md §3](../docs/architecture.md#3-angka-kunci-single-source-of-truth).

## Keamanan VM bersama

Skrip yang menghentikan container (`failover`, `recreate`, `load --compare`) menolak container di luar project `tangguh-stubs` kecuali diberi `--yes`. Pakai `--yes` hanya dalam jendela uji global yang diumumkan ([CONTRIBUTING §6](../CONTRIBUTING.md#6-aturan-vm-bersama)). Hasil uji ditulis ke `evidence/<uji>-<waktu>.txt`.

## Uji lokal (OQ-8)

Di laptop, pakai alamat loopback agar tidak bentrok dengan layanan lain, lalu jalankan stub dan stack Role A:

```bash
printf 'SRV_IP=127.0.0.2\nSUBNET=10.33.192.0/20,10.33.109.0/24\nCLIENT_IP=\n' > /tmp/site-local.env
export SITE_ENV=/tmp/site-local.env EXPECTED_A=10.33.109.83 WWW_IP=127.0.0.2
tests/smoke-test.sh --mode stub
```

`docker network create` untuk `tangguh_front` diperlukan sekali di laptop (di VPS dibuat Role B).
