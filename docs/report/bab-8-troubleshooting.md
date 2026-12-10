# Bab 8. Masalah dan Penyelesaian

Masalah yang benar-benar ditemui selama pengerjaan, urut menurut tahap. Sumber: `docs/PROGRESS.md`, pull request, dan issue di repository. Masalah yang khusus satu layanan juga dibahas di bab role masing-masing (Bab 3–5).

## 8.1 Lingkungan dan Akses VPS

| Masalah | Penyebab | Penyelesaian | Referensi |
|---|---|---|---|
| `git clone`/`git pull` dan `docker pull` dari VPS gagal `Connection reset by peer` | Koneksi TLS ke GitHub dan `auth.docker.io` sesekali diputus jaringan kampus (5 dari 6 percobaan berhasil); tidak ada proxy | Perintah dibungkus loop percobaan ulang; bila tetap gagal, repo dikirim sebagai `git bundle` dan image sebagai `docker save` lewat `scp`; skrip bootstrap tidak menarik ulang image yang sudah ada | issue #7, PR #20 |
| Perintah panjang terpotong saat di-paste ke SSH, sehingga `sudo` hanya berlaku untuk separuh perintah | Terminal menyisipkan pemutus baris pada baris yang sangat panjang | Nilai disimpan dulu ke berkas (`~/bootstrap.env`) atau variabel dengan beberapa perintah pendek | PROGRESS 8 Des |
| Satu akun VPS (`a2-6`) untuk tiga anggota | Penyediaan VPS kampus | Satu clone per role (`~/tangguh-a/b/c`), perubahan hanya lewat PR, perintah global diumumkan dulu | CONTRIBUTING §6 |
| Laptop anggota mendapat `10.33.87.9/19`, di luar `SUBNET` | Kampus memakai beberapa rentang klien | Uji dijalankan dari host VPS; change request rentang klien | #23 |

## 8.2 Bootstrap Host (WB-B1)

| Masalah | Penyebab | Penyelesaian | Referensi |
|---|---|---|---|
| Validasi gateway selalu gagal | `ip route show dev ens160` tidak mencetak kata `dev`, sedangkan pemeriksaan mencarinya | Pakai `ip -4 route show default` | PR #15 |
| `Signed-By must be exactly /etc/apt/keyrings/docker.gpg` | Docker diinstal mengikuti dokumentasi resmi terbaru yang memakai `docker.asc` | Terima `.asc` dan `.gpg`, cek fingerprint pada keyring yang dirujuk | PR #17 |
| `gpg` gagal membaca keyring | `gpg --no-options` tanpa `--homedir` tidak membuat `/root/.gnupg` | Homedir sementara `mktemp -d` | PR #17 |
| Bootstrap berhenti diam-diam setelah pemeriksaan CIDR | `cidrs_overlap` mengembalikan 1 saat tidak ada tumpang tindih; di bawah `set -e` itu menghentikan skrip | Ganti `a && die` dengan `if a; then die; fi` | PR #18 |
| Rerun bootstrap gagal `Host route 172.30.10.0/24 conflicts` | Route bridge milik `tangguh_front`/`tangguh_data` sendiri ikut dicek | Lewati route pada bridge jaringan Tangguh | PR #19 |
| Digest `haproxy:3.2.28-trixie` di laptop berbeda dengan Docker Hub | Tag di-push ulang oleh pembuat image; VPS sudah memakai versi terbaru | Digest keempat image di VPS dicocokkan dengan registry dan dicatat | issue #7 |

## 8.3 Database dan Aplikasi

| Masalah | Penyebab | Penyelesaian | Referensi |
|---|---|---|---|
| Data PostgreSQL hilang setelah `docker rm -f db` | Volume `pgdata` di-mount ke `/var/lib/postgresql`, sedangkan image seri 17 mendeklarasikan `VOLUME /var/lib/postgresql/data`; Docker membuat volume anonim yang menutupi `pgdata` | Mount dikembalikan ke `/var/lib/postgresql/data`; `POSTGRES_IMAGE` dikunci di seri 17 | issue #9, PR #14 |
| Volume NFS mengarah ke IP contoh lama | Compose memakai nilai bawaan `${SRV_IP:-192.168.10.10}` | Wajibkan `SRV_IP` dari `compose/network/site.env` | PR #5 |
| CI `Compose (config)` gagal di PR Role B | Job baru jalan setelah `compose/versions.env` ada, tetapi belum memuat `site.env` | `--env-file compose/network/site.env` di CI | PR #13 |

## 8.4 Integrasi dan Uji

| Masalah | Penyebab | Penyelesaian | Referensi |
|---|---|---|---|
| Deteksi DOWN ±11 s (target ≤ 10 s) | Interval health check 2 s dipakai juga saat backend mulai gagal | `fastinter 1s`, `downinter 1s`, `timeout connect 1s` → 3,1–5,8 s | Bab 3 |
| Smoke test pertama setelah IG-3: "X-Backend tidak bergantian" | Uji dijalankan sebelum `backend2` lulus dua health check (`rise 2`) | Tunggu kedua backend UP; ulang → 11/11 | `evidence/ig2-ig3-vps-20261210` |
| Uji recreate gagal palsu pada backend asli | Backend asli ada di dua jaringan; skrip menggabungkan kedua IP dan menaruh placeholder di jaringan yang salah | Hanya alamat `tangguh_front` yang dipakai → 1,5 s | PR #26 |
| `backend1` hilang setelah perintah uji recreate terpotong | `--force-new-ip` menghapus container dulu, perintah pembuat ulangnya tidak sampai | Buat ulang dengan Compose; perintah disimpan di variabel sebelum dijalankan | PROGRESS 10 Des |

## 8.5 Firewall

| Masalah | Penyebab | Keputusan | Referensi |
|---|---|---|---|
| Rancangan firewall pertama mem-flush seluruh `DOCKER-USER`, DROP ke semua port `SRV_IP`, membuka semua port lewat Tailscale | Desain awal terlalu luas untuk VPS bersama | Direvisi: chain sendiri, hanya port Tangguh, Tailscale hanya SSH dan opsional (CR #31) | PR #27 |
| Sisa risiko: swap chain belum atomik, cek SSH belum *fail-closed*, belum ada rollback UFW dan test otomatis | Ditemukan pada security review Role B | Firewall **tidak dipasang** untuk pengumpulan; dicatat di Bab 9 | PR #27 [HOLD] |
