# PROGRESS — Log Harian Proyek

Dokumen hidup (living doc). Setiap hari kerja, setiap anggota yang mengerjakan sesuatu menambah poin di entri hari itu. Entri terbaru di **atas**. Satu entri per hari; jika sudah ada, tambahkan poin ke entri yang sama.

Aturan:
- Tulis singkat: poin-poin, bukan paragraf panjang.
- Setiap keputusan harus punya alasan. Keputusan besar juga dibuat ADR dan di-link di sini.
- Blocker ditulis dengan pemilik dan apa yang dibutuhkan untuk lepas dari blocker.
- Pengujian yang memengaruhi semua role (reboot, restart Docker, matikan NFS) dicatat di sini dengan waktu mulai dan selesai ([CONTRIBUTING §6](../CONTRIBUTING.md#6-aturan-vm-bersama)).
- Jangan menulis secret, password, atau token di sini.

## Template Entri

```markdown
## YYYY-MM-DD (Hari)

**Selesai**
- [Role] Apa yang selesai (link PR/commit, ID tugas WB-x, AC yang lulus)

**Keputusan + alasan**
- Keputusan — alasan (link ADR jika ada)

**Blocker**
- Blocker — pemilik — yang dibutuhkan

**Berikutnya**
- [Role] Rencana kerja berikutnya

**Jendela uji global** (jika ada)
- Waktu, jenis uji, role yang menjalankan
```

## 2026-12-10 (Kamis)

**Selesai**
- [Role A] Freeze M0: PR #24 di-merge, tag `prd-v1.0` dan `contracts-v1.0` di `76cd47f`.
- [Role A, membantu Role B karena tenggat] WB-B2/WB-B3 sebagai kode: `configs/platform/exports`, drop-in `docker.service.d/10-tangguh-nfs.conf`, dan runbook [nfs.md](runbooks/nfs.md) (pasang, verifikasi, uji volume `web_content_test`, rollback).
- [Role A] NFS dari PR #25 dipasang di VPS: export hanya ke `SRV_IP` `ro,root_squash`, `/srv/web` `33:33`, drop-in boot order, volume uji read-only, propagasi 0,1 s.
- [Role A + Role C] UG-C dan IG-2 di VPS (stack `tangguh-data-web` dari `~/tangguh-c`): `/health` 200 + `X-Backend`, volume `web_content` NFS `ro,hard,actimeo=1`, buku tamu lintas backend, data bertahan setelah `docker rm -f db`, `db` mati → halaman 200 + pesan, `db` tanpa port publik.
- [Role A] IG-3: stub dihentikan, `backend1`/`backend2` asli di belakang HAProxy. Smoke 11/11, failover 100% HTTP 200 (DOWN 3,9 s, UP 1,6 s), recreate 1,5 s, distribusi 50/50, `ab` p95 212 ms. Bukti di [evidence/ig2-ig3-vps-20261210/](../evidence/ig2-ig3-vps-20261210/summary.txt).
- [Role A] `recreate-test.sh` hanya membandingkan alamat di `tangguh_front` (PR #26); sebelumnya gagal palsu pada backend dua jaringan.
- [Role A, membantu Role B] PR #27 firewall (`DOCKER-USER` + unit systemd + UFW, runbook) dan PR #28 `tools/inventory.sh`, assignee Role B.
- [Role C] Bab 5 laporan ([bab-role-c.md](report/bab-role-c.md)) diperbarui dengan hasil uji VPS (UG-C, IG-2, IG-3) dari [evidence/ig2-ig3-vps-20261210/](../evidence/ig2-ig3-vps-20261210/summary.txt), dan status di [docs/report/README.md](report/README.md) diperbarui.

- [Role A] IG-4 (inventaris): `tools/inventory.sh` di VPS, lima container `running`/`unless-stopped`, port publik sesuai A.7, export NFS hanya ke `SRV_IP`.
- [Role A] IG-5: reboot 19.30 WIB, kernel 6.8.0-149 → 6.8.0-155; kelima container start 15 s setelah boot, NFS terbaca, smoke 11/11, failover 100% (DOWN 3,1 s, UP 2,0 s). Bukti di [evidence/ig4-ig5-vps-20261210/](../evidence/ig4-ig5-vps-20261210/summary.txt).

- [Role A] Uji klien lab dari laptop `10.33.194.219/20`: AC-1.3.1 (rekursi `NOERROR`), AC-2.1.3 (`xff=10.33.194.219` di log kedua backend), AC-3.1.2 (mount NFS `access denied`). Port RPC/NFS diidentifikasi (`ss -tulnp`, `rpcinfo -p`) untuk Role B.
- [Role A] Cek akhir sebelum pengumpulan (20.25 WIB): kelima container `Up`, smoke test 11/11. `dns-test.sh` tidak lagi memberi FAIL palsu AC-1.3.2 dari klien di `SUBNET` (PR #34). Berkas sementara di home `a2-6` (`tangguh-b1-images.tar`, `tangguh.bundle`) dihapus; arsip resmi tetap di `/srv/backup/images/`.
- [Role A] Perbaikan UI halaman aplikasi (`app/index.php`) dan halaman 503 HAProxy: backend yang melayani jadi informasi utama, status basis data, pesan validasi per kolom, penghitung karakter, waktu dalam format Indonesia, warna per backend di buku tamu, tata letak dua kolom dan seluler. Diuji di Docker lokal dengan PostgreSQL; teks yang dicek skrip uji tidak berubah.
**Keputusan + alasan**
- Firewall host (PR #27) tidak dipasang untuk pengumpulan, PR ditahan — security review Role B menemukan sisa risiko untuk VPS bersama (swap chain, SSH preflight, rollback UFW, test otomatis); memperbaikinya butuh ±2 jam, lebih penting menyelesaikan laporan dan video. Dicatat sebagai keterbatasan (Bab 9) dan langkah 7 demo diganti dengan kontrol yang berjalan.
- IG-2 langsung dengan `compose.yaml` + `compose.dev.yaml` (bind mount M1 dilewati) — NFS sudah siap, jadi UG-C dan IG-2 sekali jalan menghemat waktu tanpa mengurangi cakupan uji.
- Tenggat 23.59 adalah batas pengumpulan (bukan presentasi live), dan dosen tidak meminta video demo — waktu dipakai untuk menyelesaikan proyek dan laporan; firewall dan reboot diberi batas waktu.
- UFW mengizinkan SSH (`22/tcp`) di `tailscale0` saja — supaya anggota yang laptopnya di luar `SUBNET` (#23) tidak terkunci, tanpa membuka layanan native lain ke tailnet (revisi atas review Role B di PR #27).

**Blocker**
- PR #27 firewall ditahan sampai temuan review selesai — Role A/B, setelah pengumpulan.

**Berikutnya**
- [Semua] Bab 4 (Role B), bab 5 dengan angka VPS (Role C), kompilasi laporan, pengumpulan sebelum 23.59.

---

## 2026-12-09 (Rabu)

**Selesai**
- [Role A, ambil alih WB-B1 atas permintaan Role B] Diagnosis Docker Hub dari VPS: `auth.docker.io` tidak diblokir, tetapi sesekali di-reset (5 dari 6 percobaan HTTP 200). Bootstrap gagal karena satu reset saat menarik empat image berturut-turut.
- [Role A] `scripts/bootstrap-host.sh`: `pull_and_save_images` hanya menarik image yang belum ada secara lokal dan mencetak digest setiap image untuk bukti WB-B1.
- [Role A] WB-B1 dieksekusi di VPS dari `ef9a136`: AC-6.1.1 sampai AC-6.1.3 lulus, arsip image 347 MB di `/srv/backup/images/`, digest keempat image sama dengan Docker Hub ([issue #7](https://github.com/Fauzan-Putra/Tangguh/issues/7#issuecomment-7537000824)). Diterima Role B.
- [Role A] UG-A di VPS (stub backend, uji dari host): 35 PASS, 0 FAIL. Failover 100% HTTP 200 (DOWN 5,5 s, UP 1,4 s), recreate 3,6 s, distribusi 50/50, `ab` p95 7 ms. Bukti di [evidence/ug-a-vps-20261209/](../evidence/ug-a-vps-20261209/summary.txt).

- [Role A] OQ-1 dijawab: tenggat Kamis, 10 Des 2026 23.59 WIB. Freeze M0: PRD 1.2 (`prd-v1.0`), Service Contract 1.4 (`contracts-v1.0`), ADR-0001 sampai ADR-0007 `Accepted`; jadwal PRD §12 dan work-breakdown §1 dipadatkan ke 9–10 Des.

**Keputusan + alasan**
- Fitur Should (v1.1: HTTPS, weighted, backup `pg_dump`/rsync, limit memori, hardening SSH) ditunda sampai IG-5 lulus — tenggat tinggal sekitar 39 jam, jadi Must dan Integration Gate didahulukan.
- UG-A diuji dari host VPS dulu (saran Role B) — laptop anggota sedang di `10.33.87.9/19`, di luar `SUBNET`, sehingga query DNS-nya ditolak ACL. AC-1.3.1 dan AC-2.1.3 dengan IP laptop diulang dari klien lab di `SUBNET`.
- Skrip tidak memverifikasi digest sendiri — pada image store containerd, `RepoDigests` ikut berpindah saat image di-tag ulang, jadi bukan bukti asal image. Digest yang dicetak dicocokkan manual dengan Docker Hub dan dicatat di issue #7.

**Berikutnya**
- [Role A] AC-1.3.1 dan AC-2.1.3 (`XFF_EXPECT=<IP laptop>`) dari laptop di `SUBNET`.
- [Role C] UG-C di VPS (`~/tangguh-c`, mode M1), lalu IG-2 bersama Role B setelah NFS (WB-B2) siap.
- [Role B] WB-B2 sampai WB-B6 (NFS, firewall, boot order, inventaris).

---

## 2026-12-08 (Selasa)

**Selesai**
- [Role A] Perbaikan CI job `Compose (config)`: memuat `compose/network/site.env` sebagai `--env-file` kedua, karena `compose/data-web/compose.yaml` butuh `SRV_IP` untuk alamat server NFS. Kesalahan ini baru terlihat di PR #12 (Role B), karena sebelum `compose/versions.env` ada, job itu dilewati. Dilaporkan Rejica.
- [Role C] Perbaikan [issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9) (branch `fix/pgdata-mount-pg17`): mengembalikan mount volume `pgdata` di `compose/data-web/compose.yaml` menjadi `pgdata:/var/lib/postgresql/data`, menambahkan batasan seri PostgreSQL 17 di `compose/data-web/README.md` dan [docs/runbooks/postgres.md](runbooks/postgres.md), serta meralat catatan 2026-12-04.
- [Role C] WB-C7 (branch `docs/report-role-c`): menulis draf bab laporan Role C di [docs/report/bab-role-c.md](report/bab-role-c.md) dan memperbarui status di [docs/report/README.md](report/README.md).

**Keputusan + alasan**
- Mount `pgdata:/var/lib/postgresql/data` dengan batasan `POSTGRES_IMAGE` seri 17 — image PostgreSQL 17 mendeklarasikan `VOLUME /var/lib/postgresql/data`; mount ke folder induk `/var/lib/postgresql` menyebabkan Docker membuat volume anonim yang menghilangkan data saat container `db` dibuat ulang (gagal AC-4.1.3). Upgrade ke seri 18+ akan membutuhkan `pg_upgrade` dan perubahan mount ke `/var/lib/postgresql` lewat change request.

**Blocker**
- Verifikasi AC-4.1.3 dan gate UG-C di VPS menunggu eksekusi WB-B1 di VPS ([issue #7](https://github.com/Fauzan-Putra/Tangguh/issues/7)) — Role B.

**Berikutnya**
- [Role C] Buka PR draf bab laporan Role C (`docs/report/bab-role-c.md`); jalankan uji UG-C di VPS (`~/tangguh-c`) begitu WB-B1 selesai dieksekusi di VPS.

---

## 2026-12-07 (Senin)

**Selesai**
- [Role A] PR #8 (forwarder kampus, `SUBNET=10.33.192.0/20,10.33.109.0/24`) dan PR #10 di-merge.
- [Role A] OQ-5 dijawab: A = Fauzan, B = Rejica, C = Dzikra; PRD §11.1 dan `.github/CODEOWNERS` diisi.
- [Role A] Aturan akun VPS bersama `a2-6` ditambahkan ke CONTRIBUTING §6; `WEB_IMAGE_TAG` dicatat di Service Contract A.8.
- [Role A] [Issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9) untuk Role C: mount `pgdata:/var/lib/postgresql` membuat data PostgreSQL 17 hilang saat `db` dibuat ulang.
- [Role A] Daftar kerja Role B (versions.env, `configs/platform/`, `bootstrap-host.sh`, `inventory.sh`, runbook) ditulis di [issue #7](https://github.com/Fauzan-Putra/Tangguh/issues/7#issuecomment-7467504910).
- [Role B] WB-B1: implementasi tersedia di [scripts/bootstrap-host.sh](../scripts/bootstrap-host.sh), [compose/versions.env](../compose/versions.env), [runbook bootstrap](runbooks/bootstrap-host.md), dan entri ini di `docs/PROGRESS.md`. Validasi lokal `bash -n`, ShellCheck, dan `git diff --check` lulus untuk perubahan terlacak; skrip dan `compose/versions.env` masih untracked sehingga tidak tercakup oleh `git diff --check`.

**Keputusan + alasan**
- Opsi branch protection "Require review from Code Owners" dimatikan setelah CODEOWNERS aktif — penulis PR tidak dihitung sebagai code owner, sehingga PR yang hanya mengubah path milik sendiri tidak akan pernah bisa di-merge. Syarat 1 approval dari non-penulis tetap berlaku.
- OQ-2, OQ-3, OQ-4, OQ-7, OQ-8 dicatat sebagai keputusan di PRD §16.1 dari hasil survei dan instalasi VPS.
- Clone repo per role di akun bersama (`~/tangguh-a/b/c`) dan perubahan hanya lewat PR dari laptop — VPS hanya menyediakan satu akun, jadi pemisahan dilakukan per folder dan lewat git.
- Arsip image yang sudah ada dipertahankan agar tidak tertimpa; skrip belum memeriksa apakah isinya sesuai dengan pin image terbaru.

**Blocker**
- [Role B] Eksekusi WB-B1 dan verifikasi VM masih pending; AC-6.1.1 (Docker Engine dan Compose v2 tanpa `sudo` untuk setiap anggota yang disetujui), AC-6.1.2 (jaringan `tangguh_front`, `tangguh_data` dan volume `pgdata` sesuai kontrak), serta AC-6.1.3 (`SRV_IP` aktif dan owner/mode direktori secrets/TLS sesuai kontrak) belum dinyatakan lulus.
- [Role B] Pull empat image upstream yang di-pin serta pembuatan dan verifikasi backup image di VM masih pending; jangan menganggap pemeriksaan ini sudah dilakukan.
- [Role B / pemilik VM] Nilai jaringan Service Contract 1.4-rc masih menunggu persetujuan Role B dan C; gateway, interface, dan satu DNS upstream yang dipilih perlu dikonfirmasi sebelum eksekusi.
- [Role B / pemilik VM] Akun VM bersama adalah `a2-6` (CONTRIBUTING §6); persetujuan keanggotaan grup `docker` tetap pending sampai daftar persis user yang berwenang untuk `TANGGUH_TEAM_USERS` dikonfirmasi.
- [Role B] `TANGGUH_DOCKER_GPG_FINGERPRINT` harus diberikan saat eksekusi dari sumber resmi Docker yang dapat diverifikasi; jangan menebak atau mengarang fingerprint.
- [Role B] Jika arsip image sudah ada, isinya belum diverifikasi terhadap pin terbaru; verifikasi manual di VM tetap diperlukan.
- Approve ulang PR #8 — Role B atau C — approval sebelumnya gugur karena merge commit konflik PROGRESS.

**Berikutnya**
- [Tim] Jawab OQ-1 (tanggal presentasi dan pengumpulan laporan) — syarat terakhir freeze M0 (PRD §15).
- [Role A] Setelah OQ-1 dijawab: tag `prd-v1.0` dan `contracts-v1.0`, status ADR menjadi `Accepted`.
- [Role B] Konfirmasi input dan persetujuan yang masih pending, jalankan WB-B1 hanya pada VM yang disetujui, lalu catat hasil AC-6.1.1 sampai AC-6.1.3 serta pull dan verifikasi backup image.

---

## 2026-12-04 (Jumat)

**Selesai**
- [Role C] Revisi PR #4 (WB-C3): mengubah mount volume `pgdata` di `compose/data-web/compose.yaml` dari `/var/lib/postgresql/data` menjadi `/var/lib/postgresql` agar kompatibel lintas versi PostgreSQL (≤ 17 maupun 18+), dan menyinkronkan branch `feat/postgres-db-setup` dengan `main`.
- [Role C] Revisi PR #5 (WB-C4): mengganti opsi volume NFS `web_content` menjadi `addr=${SRV_IP:?set SRV_IP (compose/network/site.env)}`, menambahkan `--env-file compose/network/site.env` pada semua contoh perintah di `compose/data-web/README.md`, `docs/runbooks/web-app.md`, dan `docs/runbooks/postgres.md`, serta memperbarui contoh IP `X-Forwarded-For` di `web-app.md` ke `10.33.109.50`.
- [Role A] Review PR Role C: #2, #3, #6 di-approve dan di-merge (konflik `PROGRESS.md` dan `docs/runbooks/README.md` diselesaikan); #4 dan #5 diminta revisi (mount `pgdata` untuk PostgreSQL 18+, `SRV_IP` volume NFS). Simulasi IG-3 lokal: smoke test 10 PASS, failover 100% HTTP 200.
- [Role A] Survei VPS read-only ([issue #7](https://github.com/Fauzan-Putra/Tangguh/issues/7#issuecomment-7397915561)): Ubuntu 24.04.5, 2 core, 7,8 GiB, 30 GB kosong, Docker Hub terjangkau, Docker belum ada, UFW inactive, port 53/80/8404 di `SRV_IP` kosong, Tailscale aktif, akun bersama `a2-6`.
- [Role A] Forwarder Bind9 diisi DNS kampus `10.13.10.13` dan `172.16.30.10` (F-1.3), keduanya diuji dari VPS.

**Keputusan + alasan**
- ~~Mount `pgdata:/var/lib/postgresql` — image PostgreSQL ≤ 17 menyimpan data di subdirektori `data/` dan PostgreSQL 18+ di subdirektori per versi di dalam `/var/lib/postgresql`, sehingga satu konfigurasi berjalan di semua versi.~~ *(Dikoreksi 2026-12-08 pada [issue #9](https://github.com/Fauzan-Putra/Tangguh/issues/9): keliru untuk PostgreSQL ≤ 17 karena `VOLUME /var/lib/postgresql/data` memicu pembuatan volume anonim yang menutupi `pgdata`; dikembalikan ke `pgdata:/var/lib/postgresql/data` khusus seri 17.)*
- Opsi NFS `addr=${SRV_IP:?set SRV_IP (compose/network/site.env)}` — gagal cepat bila `site.env` tidak disertakan, mencegah volume `web_content` diam-diam terbentuk dengan IP default lama.
- `SUBNET` diusulkan menjadi daftar `10.33.192.0/20,10.33.109.0/24` (Service Contract 1.4-rc) — laptop anggota mendapat `10.33.203.28/20`, di luar `10.33.109.0/24`, sehingga ACL DNS dan `DOCKER-USER` akan menolak klien uji sendiri. Usulan awal `10.33.0.0/16` dibatalkan setelah review Role B: belum dikonfirmasi kampus dan membuka resolver serta port 80/8404 untuk seluruh `/16` (BR-7).

**Blocker**
- `compose/versions.env` (WB-B1), jaringan `tangguh_data`, volume `pgdata`, dan direktori `/etc/tangguh/secrets/` masih menunggu penyelesaian WB-B1 di VPS — Role B — dibutuhkan untuk uji UG-C penuh di VPS.
- `compose/versions.env` (WB-B1), jaringan `tangguh_front`/`tangguh_data`, volume `pgdata`, dan direktori `/etc/tangguh/secrets/` masih menunggu penyelesaian WB-B1 di VPS — Role B — dibutuhkan untuk uji UG-C penuh di VPS.
- Job `compose` di `.github/workflows/ci.yml` perlu meneruskan `--env-file compose/network/site.env` saat memvalidasi `compose/data-web/compose.yaml` begitu `compose/versions.env` tersedia — Role A — dibutuhkan agar CI lulus validasi `${SRV_IP:?...}`.
- Persetujuan Service Contract 1.4-rc — Role B dan C.
- Subnet klien lain (mis. Wi-Fi gedung lain) — tim — ditambahkan ke `SUBNET` lewat change request bila dibutuhkan.

**Berikutnya**
- [Role C] Setelah PR #4 di-merge, ubah base PR #5 ke `main` dan terapkan revisi `SRV_IP` (`compose/network/site.env`) serta pembaruan contoh perintah di README & runbook.
- [Role C] Setelah PR #4 di-merge, ubah base PR #5 ke `main` agar CI berjalan, lalu jalankan gate UG-C di VPS setelah WB-B1 selesai.
- [Role B] WB-B1 di VPS; sebelum `ufw enable`, izinkan SSH dari jaringan laptop anggota dan dari `tailscale0`.

---

## 2026-12-03 (Kamis)

**Selesai**
- [Role C] WB-C1 (branch `feat/web-dockerfile-apache-config`): membuat `docker/web/Dockerfile`, `docker/web/Dockerfile.dockerignore`, konfigurasi Apache (`configs/data-web/apache/tangguh.conf`), dan OPcache (`configs/data-web/apache/opcache.ini`), serta memperbarui `docker/web/README.md`.
- [Role C] WB-C2 (branch `feat/php-guestbook-app`): membuat aplikasi PHP minimal di `app/` (`index.php`, file statis `health`, `VERSION`) dan memperbarui `app/README.md`.
- [Role C] WB-C3 (branch `feat/postgres-db-setup`): membuat `configs/data-web/postgres/pg_hba.conf`, skrip init (`01-create-app-user.sh`, `02-schema-and-grants.sql`), definisi service `db` di `compose/data-web/compose.yaml`, dan `compose/data-web/README.md`.
- [Role C] WB-C7 (branch `docs/runbooks-postgres-web-app`): menulis runbook operasional [postgres.md](runbooks/postgres.md) dan [web-app.md](runbooks/web-app.md), serta memperbarui indeks [docs/runbooks/README.md](runbooks/README.md).
- [Role C] WB-C4 (branch `feat/backend-compose-dev-bind`): melengkapi `compose/data-web/compose.yaml` dengan service `backend1`/`backend2`, jaringan `tangguh_front`, dan volume NFS `web_content`, serta menambahkan override `compose.dev.yaml` dan `compose.bind.yaml`.

**Keputusan + alasan**
- Basis image `Dockerfile` memakai `ARG PHP_APACHE_IMAGE` ber-default tag Debian ter-pin sementara — `compose/versions.env` dari WB-B1 belum ada, namun nilai dapat langsung di-override oleh Compose setelah M0 selesai.
- Build context dibatasi lewat `docker/web/Dockerfile.dockerignore` hanya ke `configs/data-web/apache/` — menjamin konten `app/` tidak ikut masuk image (BR-1) dan mencegah kebocoran file lain.
- Semua logika aplikasi digabung dalam satu berkas `app/index.php` tanpa aset CDN eksternal dan tanpa session PHP — menjaga backend stateless (BR-3), mencegah endpoint PHP tambahan terekspos di `/srv/web`, dan bekerja di jaringan lab internal tanpa ketergantungan internet (C-6).
- Koneksi `PDO` memakai `connect_timeout=2` dan `ATTR_EMULATE_PREPARES=false` — mencegah halaman utama menggantung saat `db` mati (AC-5.2.5) dan memastikan prepared statement native PostgreSQL (AC-5.2.4).
- Penghitungan panjang karakter UTF-8 memakai fallback `preg_match_all('/./us', ...)` — tetap akurat dengan `VARCHAR(32)`/`VARCHAR(500)` PostgreSQL walau ekstensi `mbstring` tidak dipasang di image web minimal.
- Skrip `01-create-app-user.sh` memakai `psql --set` + `format(... %L)` + `\gexec` dengan `SET password_encryption = 'scram-sha-256'` — aman terhadap karakter khusus pada password secret dan menjamin autentikasi `scram-sha-256` sesuai AC-4.2.3.
- Skrip `02-schema-and-grants.sql` mencabut hak `PUBLIC` pada schema `public` dan tabel `guestbook` lalu hanya memberi `USAGE` schema, `SELECT`/`INSERT` tabel, dan `USAGE` sequence ke `tangguh_app` — memenuhi prinsip least privilege (AC-4.1.2) lintas versi PostgreSQL.
- Menyusun perintah verifikasi per AC langsung di dalam runbook `postgres.md` (`AC-4.1.x`, `AC-4.2.x`) dan `web-app.md` (`AC-5.1.x`, `AC-5.2.x`, `AC-3.1.3`, `AC-2.1.3`) — memudahkan pelaksanaan gate UG-C serta uji silang runbook di M3 (NFR-5.2) tanpa bertanya ke penulis.
- `compose.dev.yaml` memakai sintaks mapping jaringan dengan `tangguh_front: !reset null` dan `compose.bind.yaml` memakai `volumes: !override` + `web_content: !reset null` — memastikan mode `-dev` tidak bergabung ke `tangguh_front` dan mode M1 tidak membuat volume NFS yang belum aktif ([ADR-0007](adr/0007-parallel-work-stubs-dev-mode.md)); terverifikasi bekerja di Docker Compose v2.
- Tag image backend memakai `tangguh-web:${WEB_IMAGE_TAG:-0.1.0}` — tidak memakai `latest` (BR-8) dan siap mengikuti `WEB_IMAGE_TAG` dari `compose/versions.env`.

**Blocker**
- `compose/versions.env` (WB-B1) belum tersedia di `main` — Role B — dibutuhkan sebelum validasi Compose final dan penyesuaian tag `PHP_APACHE_IMAGE`.
- Verifikasi `hadolint`, `gitleaks`, dan `docker build` (AC-5.1.6) belum bisa dijalankan di laptop lokal karena Docker/hadolint/gitleaks belum terpasang — Role C — akan diverifikasi lewat CI PR dan uji runtime di VM bersama.
- Uji runtime PHP/PostgreSQL (`AC-5.1.2`, `AC-5.1.4`, `AC-5.1.5`, `AC-5.2.x`) menunggu stack Compose WB-C3/WB-C4 serta Docker/VM karena `php` dan `docker` belum terpasang di laptop lokal — Role C — akan diverifikasi penuh pada gate UG-C.
- Uji silang langkah runbook pada VM nyata menunggu penyelesaian M0 (WB-B1) dan merge PR WB-C1 sampai WB-C4 — Role B / Tim — akan dijalankan pada gate UG-C dan M3.

**Berikutnya**
- [Role C] Review, commit, dan buka PR WB-C1; lanjut ke WB-C2 (aplikasi PHP di `app/`).
- [Role C] Review, commit, dan buka PR WB-C2; lanjut ke WB-C3 (PostgreSQL: `pg_hba.conf`, skrip init, service `db` di Compose).
- [Role C] Review, commit, dan buka PR WB-C7; selesaikan review/merge PR #2 sampai #5 lalu jalankan gate UG-C di VM bersama.

---

## 2026-12-01 (Selasa)

**Selesai**
- [Role A] WB-A2: stub `backend1`/`backend2` (`compose/stubs/compose.stub.yaml`, `tools/stubs/dummy-backend.cfg`), tanpa port host.
- [Role A] WB-A3 + WB-A8: Bind9 `dns` dengan zona `tangguh.internal`, zona reverse `109.33.10.in-addr.arpa`, rekursi hanya untuk `SUBNET`, `forwarders.conf` (diisi DNS kampus di M0). AC-1.1.1–AC-1.1.4, AC-1.2.1, AC-1.3.2 lulus di Docker lokal; AC-1.3.1 lulus untuk logika konfigurasi (container uji dengan ACL uji).
- [Role A] WB-A4 + WB-A9: HAProxy round-robin, health check `/health`, `redispatch`, `forwardfor`, resolver Docker `init-addr none`, statistik ber-autentikasi, halaman 503 kustom, bobot lewat env/runtime API, override HTTPS `compose.tls.yaml` + skrip sertifikat. AC-2.1.x, AC-2.2.1–AC-2.2.4, AC-2.3.x, AC-2.4.1, AC-2.5.1, AC-2.6.x lulus terhadap stub.
- [Role A] WB-A5 + WB-A6: `tests/smoke-test.sh`, `dns-test.sh`, `failover-test.sh`, `recreate-test.sh`, `distribution-test.sh`, `load-test.sh`, `tls-test.sh`, `config-test.sh` (dipakai CI). shellcheck v0.11.0 bersih.
- [Role A] WB-A7: runbook [dns.md](runbooks/dns.md), [haproxy.md](runbooks/haproxy.md), [demo.md](runbooks/demo.md); [diagrams.md](diagrams.md); kerangka laporan dan draf [bab Role A](report/bab-role-a.md).
- [Role A] UG-A (lokal, OQ-8) lulus. Bukti: [evidence/ug-a-local-20261201/](../evidence/ug-a-local-20261201/summary.txt). Failover: 100% HTTP 200, DOWN 5,8 s, UP 1,6 s; deteksi 5 percobaan maks 5,8 s.
- [Role A] WB-A1 (sebagian): `SRV_IP` diisi `10.33.109.83` (VPS kampus) di Service Contract A.1, `compose/network/site.env`, dan zona DNS.
- [Role A] Repository dijadikan **public**; branch protection `main` aktif (PR wajib, 1 approval, `ci-ok`, code owner review, berlaku untuk admin, tanpa force push), hanya squash merge, secret scanning dan push protection aktif ([CONTRIBUTING §11](../CONTRIBUTING.md#11-pengaturan-repository-sekali-oleh-pemilik-repository)).

**Keputusan + alasan**
- Stub memakai image HAProxy yang sudah di-pin, bukan `dummy_backend.py` — tidak perlu image Python tambahan di `compose/versions.env` (milik Role B).
- `fastinter 1s`, `downinter 1s`, `timeout connect 1s` — dengan nilai lama deteksi DOWN terukur ±11 s, melewati target 10 s.
- `hold nx 30s` di resolver HAProxy — dengan hold pendek, container yang berhenti tampil `MAINT (resolution)` dan health check tidak lagi menentukan status; IP baru tetap dipakai dalam 1 s.
- HTTPS sebagai override Compose dan blok `.if defined(TANGGUH_TLS)` — port 443 hanya dipublikasikan setelah F-2.7 aktif (BR-7).
- `SUBNET` sementara `10.33.109.0/24` — prefiks jaringan kampus belum dikonfirmasi.
- Repository public — branch protection tidak tersedia untuk repository private di akun gratis. Gitleaks pada seluruh riwayat bersih; IP VPS kampus (privat) ikut terlihat publik.

**Blocker**
- `compose/versions.env` belum ada — Role B — image yang dipakai uji lokal: `internetsystemsconsortium/bind9:9.20`, `haproxy:3.2.28-trixie` (usulan). Sampai berkas ini ada, cek berbasis image di CI dilewati.
- Prefiks jaringan kampus, subnet klien lain (mis. Wi-Fi), `CLIENT_IP`, dan DNS upstream kampus belum diketahui — tim/pemilik VPS — dibutuhkan untuk `SUBNET` (A.1, `acl.conf`, `DOCKER-USER`) dan `forwarders.conf`.
- Service Contract 1.3-rc (A.1, A.5 field form `name`/`message` dan format log, A.6, A.8 izin berkas TLS) — Role B dan C — perlu persetujuan sebelum tag `contracts-v1.0`.
- `docs/runbooks/bootstrap-host.md` (Role B) masih memakai contoh `192.168.10.x` dan netplan; VPS kampus kemungkinan sudah punya IP tetap — Role B.
- Tag `prd-v1.0`/`contracts-v1.0`, status ADR `Accepted`, CODEOWNERS — tim — menunggu OQ-1 sampai OQ-5 dan pembagian role.

**Berikutnya**
- [Role A] Jalankan UG-A di VPS setelah bootstrap (WB-B1): `tests/config-test.sh`, stub, `tests/smoke-test.sh --mode stub`, `tests/failover-test.sh`.
- [Role A] IG-1 dan IG-3 bersama Role C; IG-5 dalam jendela uji global.

---

## 2026-11-20 (Jumat)

**Selesai**
- [Role A] PRD ditinjau menyeluruh dan naik ke 1.2-rc; nama produk ditetapkan **Tangguh** (sebelumnya nama kerja LoadLab). Rincian perubahan di [Changelog PRD](PRD-tangguh.md#19-changelog).
- [Role A] Service Contract dipindah dari Lampiran A PRD ke [docs/contracts/service-contract.md](contracts/service-contract.md) dengan perbaikan cacat desain (lihat Changelog).
- [Role A] Struktur repository dibuat: README, CONTRIBUTING, AGENTS, template PR dan issue, CI, [architecture.md](architecture.md), [ADR 0001–0007](adr/README.md), [work-breakdown.md](work-breakdown.md), runbook bootstrap host.

**Keputusan + alasan**
- Service Contract dipisah dari PRD — perubahan antarmuka punya tag dan jalur persetujuan sendiri (`contracts-v1.0`), PRD tetap berisi hal stabil.
- Mode pengembangan `-dev` untuk Role C dan stub tanpa port host — tiga role memakai satu Docker daemon sehingga nama kontrak tidak boleh dipakai dua stack sekaligus ([ADR-0007](adr/0007-parallel-work-stubs-dev-mode.md)).
- Port 443 dimasukkan ke daftar port yang boleh dipublikasikan untuk F-2.7 (v1.1) — draf 1.1 mewajibkan HTTPS tetapi melarang port 443 ([ADR-0004](adr/0004-network-segmentation-firewall.md)).

**Blocker**
- Nilai variabel A.1 (`SRV_IP`, `SUBNET`, `CLIENT_IP`) dan spesifikasi VM belum dikonfirmasi — tim — OQ-2 dijawab sebelum M0.
- Repository GitHub belum dibuat — pemilik repository — buat repo private, atur branch protection ([CONTRIBUTING §11](../CONTRIBUTING.md#11-pengaturan-repository-sekali-oleh-pemilik-repository)).

**Berikutnya**
- [Tim] Jawab OQ-1 sampai OQ-5, OQ-7, OQ-8; assign role; isi `.github/CODEOWNERS`.
- [Role A] WB-A1: konfirmasi variabel A.1, tag `prd-v1.0` dan `contracts-v1.0`, ubah status ADR menjadi `Accepted`.
- [Role B] WB-B1: bootstrap host ([runbook](runbooks/bootstrap-host.md)).
