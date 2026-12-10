# Runbook: Skrip Demo dan Gladi (≤ 10 menit)

| Atribut | Nilai |
|---|---|
| Pemilik | Role A (F-7.3), semua role memperagakan bagiannya |
| Kapan | Gladi di M4 (minimal satu kali utuh), presentasi di M5 |
| Prasyarat | IG-1 sampai IG-5 lulus; dua terminal: **T1** di VPS (SSH), **T2** di laptop klien di `SUBNET` dengan DNS `10.33.109.83`; browser di laptop klien |
| Terkait | [PRD Lampiran B](../PRD-tangguh.md#lampiran-b--skenario-demo), AC-7.2.1 |

Jangan menampilkan isi `/etc/tangguh/secrets/` atau keluaran `docker inspect` mentah di layar. Ketik kata sandi statistik di browser, bukan di terminal.

## Persiapan (sebelum audiens masuk, ±5 menit)

```bash
# T1 (VPS)
cd ~/tangguh
tests/smoke-test.sh                       # semua PASS
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
```

- [ ] Browser T2 membuka `http://www.tangguh.internal/` dan `http://stats.tangguh.internal:8404/stats` (sudah login).
- [ ] Ukuran font terminal besar; riwayat shell tidak memuat rahasia.

## Urutan Demo

| No | Waktu | Role | Langkah | Perintah | Yang ditunjukkan |
|---|---|---|---|---|---|
| 1 | 0:00–1:00 | A | DNS | T2: `nslookup www.tangguh.internal`; `dig +short ns1.tangguh.internal stats.tangguh.internal nfs.tangguh.internal`; `dig -x 10.33.109.83 +short` | Semua nama → `10.33.109.83`; reverse → `ns1` |
| 2 | 1:00–2:30 | A | Distribusi beban | T2: `for i in $(seq 6); do curl -sI http://www.tangguh.internal/ \| grep -i x-backend; done` | `backend-1`/`backend-2` bergantian; halaman statistik menunjukkan sesi di kedua backend |
| 3 | 2:30–4:00 | B | Konten terpusat | T1: `echo "v2-demo" \| sudo tee /srv/web/VERSION`; T2: muat ulang browser beberapa kali; T1: `docker exec backend1 touch /var/www/lab/x` | Versi baru di kedua backend ≤ 5 s; penulisan ditolak `Read-only file system` |
| 4 | 4:00–5:00 | C | Data konsisten | Browser: kirim entri buku tamu; T1: `curl -s 127.0.0.1:8081/ \| grep <nama>` dan `:8082` | Entri sama di kedua backend |
| 5 | 5:00–7:00 | A, C | Failover | T2: `while true; do curl -s -o /dev/null -w '%{http_code} ' http://www.tangguh.internal/; sleep 0.2; done`; T1: `docker stop backend1`, tunggu DOWN di statistik, lalu `docker start backend1` | Loop tetap `200`; statistik: backend1 DOWN (±6 s) lalu UP (±2 s) |
| 6 | 7:00–8:00 | C | Ketahanan data | T1: `docker rm -f db` lalu perintah Compose Role C untuk membuat ulang `db`; muat ulang browser | Entri buku tamu tetap ada |
| 7 | 8:00–9:00 | B | Keamanan (kontrol yang berjalan) | T1: `docker ps --format '{{.Names}}: {{.Ports}}'`; `docker network inspect -f '{{.Name}} internal={{.Internal}}' tangguh_data`; `curl -m 3 http://10.33.109.83:8081/`; `curl -m 3 http://10.33.109.83:5432/` | Hanya 53, 80, 8404 di `SRV_IP` dan 8081/8082 di `127.0.0.1`; `db` tanpa port publik; `tangguh_data` internal; 8081 dan 5432 lewat IP VPS ditolak. Firewall host (UFW + `DOCKER-USER`) belum dipasang (PR #27, keterbatasan Bab 9) |
| 8 | 9:00–10:00 | B | Bukti layanan | T1: `tools/inventory.sh` lalu tampilkan berkas hasilnya | Status, image, restart policy, port tiap layanan |

Pemulihan setelah demo: kembalikan `VERSION` ke isi semula (`sudo tee`), pastikan `backend1` dan `db` `running`, jalankan `tests/smoke-test.sh`.

## Rencana Cadangan

| Masalah saat demo | Tindakan cepat |
|---|---|
| Nama tidak ter-resolve di laptop klien | Pakai `curl --resolve www.tangguh.internal:80:10.33.109.83 ...` dan jelaskan; periksa DNS adapter |
| Jaringan kampus ke VPS bermasalah | Jalankan langkah 1, 2, 5 dari T1 dengan `dig @10.33.109.83` dan `curl --resolve`; tunjukkan hasil uji di `evidence/` |
| Backend tidak UP setelah `docker start` | `docker logs backend1`; tunjukkan bahwa situs tetap dilayani backend2 |

## Catatan Gladi

| Tanggal | Durasi | Langkah bermasalah | Perbaikan |
|---|---|---|---|
| | | | |
