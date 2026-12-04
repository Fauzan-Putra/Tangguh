# Bab 3. Role A — DNS dan Load Balancing (Draf)

Status: draf dari Unit Gate A yang dijalankan di Docker lokal anggota (OQ-8) pada 1 Desember 2026, terhadap stub backend. Bukti mentah: [evidence/ug-a-local-20261201/](../../evidence/ug-a-local-20261201/summary.txt). Angka di §3.5 diganti dengan hasil IG-5 di VPS kampus setelah integrasi.

## 3.1 Tanggung Jawab

Role A (Network & Traffic Engineer) membangun dan menguji:

- DNS internal `tangguh.internal` dengan Bind9 (F-1.1 sampai F-1.4);
- load balancer HAProxy: round-robin, health check, failover, statistik, halaman 503, bobot, HTTPS (F-2.1 sampai F-2.7);
- stub backend agar HAProxy dapat diuji sebelum backend asli siap (PRD §11.3);
- skrip uji otomatis: smoke test, failover, distribusi, pembuatan ulang container, beban, DNS, TLS (F-6.6, F-6.7).

## 3.2 DNS (Bind9)

| Aspek | Implementasi |
|---|---|
| Container | `dns`, image Bind9 resmi ISC, berjalan sebagai user `bind`, log ke stdout |
| Zona forward | `tangguh.internal`: `ns1`, `www`, `stats`, `nfs` → `10.33.109.83`, TTL 300 s |
| Zona reverse | `109.33.10.in-addr.arpa`: `83` → `ns1.tangguh.internal` |
| Rekursi | Hanya untuk ACL `lab` (`SUBNET`); sumber lain mendapat `REFUSED`, jadi DNS ini bukan open resolver |
| Forwarder | `forward first` ke DNS kampus (diisi di M0); tanpa forwarder, rekursi dari root |
| Keamanan | `allow-transfer none`, `allow-update none`, versi disembunyikan, port hanya di `SRV_IP:53` agar tidak bentrok dengan `systemd-resolved` |

## 3.3 Load Balancer (HAProxy)

| Aspek | Implementasi |
|---|---|
| Algoritma | `balance roundrobin`, bobot dari `BACKEND1_WEIGHT`/`BACKEND2_WEIGHT` (default 1:1) |
| Health check | `GET /health` HTTP/1.1, harapan 200; `inter 2s`, `fastinter 1s`, `downinter 1s`, `fall 3`, `rise 2` |
| Failover | `retries 2` + `option redispatch`, `timeout connect 1s` |
| Penemuan backend | Resolver DNS Docker `127.0.0.11`, `init-addr none`; container yang dibuat ulang dengan IP baru dikenali tanpa restart HAProxy |
| IP klien | `option forwardfor` (`X-Forwarded-For`) dan `X-Forwarded-Proto` |
| Statistik | `:8404/stats`, autentikasi `userlist` dengan hash SHA-512 crypt dari `stats.env` |
| Semua backend mati | Halaman 503 "Layanan sedang dalam pemeliharaan" |
| HTTPS (v1.1) | Override `compose.tls.yaml`: port 443, sertifikat self-signed, TLS ≥ 1.2, redirect 301 |
| Hardening container | `read_only`, `cap_drop: ALL`, `no-new-privileges`, user non-root (UID 99), `mem_limit` 128m, rotasi log |

## 3.4 Stub dan Kerja Paralel

Selama M1, dua container tiruan bernama `backend1` dan `backend2` (project `tangguh-stubs`) berjalan di `tangguh_front` tanpa port host. Stub memakai image HAProxy yang sama sehingga tidak ada image tambahan yang perlu di-pin. Stub menjawab `/health` dengan `OK`, mengirim header `X-Backend`, dan mencatat `X-Forwarded-For`. Pada IG-3 stub dihentikan dan backend asli Role C memakai nama yang sama, sehingga konfigurasi HAProxy tidak berubah.

## 3.5 Hasil Uji (UG-A, Docker lokal, stub)

Lingkungan: laptop Fedora, 8 core, 15,4 GiB RAM, Docker Engine 29.7.2, Compose 5.5.1. `SRV_IP` lokal `127.0.0.2`. Hasil ini membuktikan konfigurasi, bukan kinerja VPS.

| Uji | AC / target | Hasil |
|---|---|---|
| Validasi `named-checkconf -z`, `haproxy -c` (HTTP, TLS, stub), `docker compose config` | AC-1.1.4 | Lulus (`tests/config-test.sh`, 10 PASS) |
| Record A dan NXDOMAIN | AC-1.1.1–AC-1.1.3, T-8 | 4/4 benar, `NXDOMAIN` |
| Reverse lookup | AC-1.2.1 | `ns1.tangguh.internal.` |
| Rekursi dari sumber di luar `SUBNET` | AC-1.3.2 | `REFUSED` |
| Rekursi dan forwarder dari sumber yang diizinkan | AC-1.3.1 (logika konfigurasi) | `NOERROR` (container uji terpisah dengan ACL uji) |
| Distribusi 100 request | AC-2.1.1, AC-2.1.2, T-2 | 50/50, selalu bergantian |
| Bobot 3:1 | AC-2.5.1 | backend1 75% |
| `X-Forwarded-For` di log backend | AC-2.1.3 | Tercatat |
| Failover 60 s, stop pada detik 20 | AC-2.2.1, T-1 | 100% HTTP 200 (233 request); DOWN 5,8 s; UP 1,6 s |
| Deteksi, 5 percobaan | NFR-1.1 | DOWN 5,7–5,8 s; UP 1,7–3,8 s (maks dipakai) |
| Container dibuat ulang dengan IP baru | AC-2.2.4 | IP berubah, UP dalam 3,9 s (termasuk waktu membuat ulang) tanpa restart HAProxy |
| Semua backend mati | AC-2.2.3, AC-2.4.1 | HTTP 503 dengan halaman kustom; statistik tetap terbuka |
| Statistik | AC-2.3.1 | 401 tanpa kredensial; 200 dan kedua backend UP dengan kredensial |
| HTTPS | AC-2.6.1, AC-2.6.2 | 200, TLS 1.2/1.3, redirect 301 |
| Beban `ab -l -n 1000 -c 20` | AC-6.7.1, T-7 | 0 gagal, p95 6 ms (stub; ulangi di VPS dengan backend asli) |
| Smoke test (mode stub) | AC-6.6.1 | 8 PASS, 0 FAIL, 2 SKIP (propagasi dan buku tamu tidak berlaku untuk stub) |

## 3.6 Masalah dan Penyelesaian

| Masalah | Penyebab | Penyelesaian |
|---|---|---|
| Deteksi DOWN awalnya ±11 s (target ≤ 10 s) | Interval check 2 s tetap dipakai saat backend mulai gagal, ditambah `timeout connect 2s` | `fastinter 1s`, `downinter 1s`, `timeout connect 1s` → ±5,8 s |
| Backend sempat tampil `MAINT (resolution)`, bukan `DOWN` | Nama container hilang dari DNS Docker saat container berhenti; `hold nx` pendek membuat resolver yang menentukan status | `hold nx 30s`: health check yang menentukan DOWN/UP; IP baru tetap dipakai dalam 1 s |
| HAProxy tidak menemukan kunci TLS | HAProxy mencari kunci terpisah bernama `<crt>.key` | Kunci di-mount sebagai `tangguh.crt.key` |
| Container tidak bisa membaca konfigurasi di laptop Fedora | SELinux | Opsi mount `,z` (diabaikan di Ubuntu tanpa SELinux) |

## 3.7 Keterbatasan

- `haproxy` dan `dns` masing-masing satu instance: jika container mati, `restart: unless-stopped` menyalakannya kembali, tetapi selama itu situs atau resolusi nama terputus (SPOF, PRD §6.4).
- Uji TLS < 1.2 ditolak bergantung pada klien OpenSSL yang masih mau mencoba versi lama; kebijakan kripto sistem dapat menolaknya lebih dulu.
- Pembatasan sumber ke `SUBNET` untuk port 53/80/8404 bergantung pada `DOCKER-USER` (Role B); HAProxy dan Bind9 sendiri tidak membatasi query otoritatif.
