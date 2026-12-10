# Service Contract — Tangguh

> Dokumen ini adalah antarmuka antar-role (sebelumnya Lampiran A PRD). Nilai di sini dibaca oleh Role A, B, dan C tanpa bertanya lewat chat ([PRD P-6](../PRD-tangguh.md#112-prinsip-kerja-paralel)). Dibekukan dengan tag `contracts-v1.0` pada M0. Setelah itu perubahan hanya lewat change request yang disetujui **semua role pemakai antarmuka** ([PRD §15](../PRD-tangguh.md#15-change-control)).

| Atribut | Nilai |
|---|---|
| Versi | 1.4 (freeze `contracts-v1.0`, 9 Des 2026). Perubahan lewat change request ([PRD §15](../PRD-tangguh.md#15-change-control)) |
| Pemilik | Role A (Network & Traffic Engineer) |
| Konsumen | Role A, B, C; AI agent yang bekerja atas nama mereka |
| Terkait | [PRD](../PRD-tangguh.md), [architecture.md](../architecture.md), [ADR](../adr/README.md) |

Variabel (`SRV_IP`, `SUBNET`, `CLIENT_IP`) diisi sekali di M0, sebelum tag `contracts-v1.0`. Salinan yang dibaca Compose dan skrip uji ada di `compose/network/site.env`; keduanya harus sama.

## Daftar Isi

- [A.1 Registry Alamat, Jaringan, dan Container](#a1-registry-alamat-jaringan-dan-container)
- [A.2 DNS (Role A)](#a2-dns-role-a)
- [A.3 NFS (Role B spesifikasi; Role C pemakaian)](#a3-nfs-role-b-spesifikasi-role-c-pemakaian)
- [A.4 PostgreSQL (Role C)](#a4-postgresql-role-c)
- [A.5 Backend Web dan Aplikasi (Role C)](#a5-backend-web-dan-aplikasi-role-c)
- [A.6 HAProxy (Role A)](#a6-haproxy-role-a)
- [A.7 Firewall dan Port yang Dipublikasikan (Role B)](#a7-firewall-dan-port-yang-dipublikasikan-role-b)
- [A.8 Konvensi](#a8-konvensi)
- [A.9 Namespace dan Mode Pengembangan](#a9-namespace-dan-mode-pengembangan)
- [Riwayat Perubahan Kontrak](#riwayat-perubahan-kontrak)

---

## A.1 Registry Alamat, Jaringan, dan Container

| Variabel | Nilai | Status |
|---|---|---|
| `SRV_IP` (IP VPS kampus) | `10.33.109.83` | Dari pemilik VPS (1 Des 2026) |
| `SUBNET` (jaringan klien yang boleh mengakses) | `10.33.192.0/20,10.33.109.0/24` | Daftar CIDR dipisah koma. Hanya rentang yang terbukti dipakai (survei 4 Des 2026, issue #7): laptop anggota `10.33.192.0/20` dan segmen VPS `10.33.109.0/24`. Rentang lain ditambahkan lewat change request |
| `CLIENT_IP` (klien penguji di `SUBNET`) | `10.33.203.28` | Laptop anggota (DHCP); periksa ulang sebelum jendela uji |
| DNS upstream kampus (forwarder F-1.3) | `10.13.10.13`, `172.16.30.10` | Keduanya terverifikasi dari VPS (4 Des 2026) |

| Jaringan Docker | Nama (`name:`) | Subnet | Sifat | Dibuat oleh |
|---|---|---|---|---|
| Front | `tangguh_front` | `172.30.10.0/24` | Bridge | Role B (M0); stack lain memakainya sebagai `external: true` dengan `name: tangguh_front` |
| Data | `tangguh_data` | `172.30.20.0/24` | Bridge, `internal: true` | Role B (M0); stack lain memakainya sebagai `external: true` dengan `name: tangguh_data` |

| Volume Docker | Nama (`name:`) | Dibuat oleh | Catatan |
|---|---|---|---|
| Data PostgreSQL | `pgdata` | Role B (M0) | `external: true`; tidak terhapus oleh `docker compose down -v` |
| Konten web | `web_content` | Role C (lewat `compose.yaml`) | Tipe NFS, spesifikasi di [A.3](#a3-nfs-role-b-spesifikasi-role-c-pemakaian) |

Compose menambahkan awalan nama project pada volume dan jaringan jika `name:` tidak ditulis. Karena AC dan skrip uji memakai nama di atas, **`name:` wajib ditulis eksplisit** pada setiap jaringan dan volume bernama.

| Container | Image (tag di-pin di `compose/versions.env`) | Jaringan | Port dipublikasikan | Pemilik |
|---|---|---|---|---|
| `dns` | Image Bind9 resmi | default project `tangguh-network` | `SRV_IP:53/udp`, `SRV_IP:53/tcp` | A |
| `haproxy` | Image HAProxy resmi | `tangguh_front` | `SRV_IP:80`, `SRV_IP:8404`, dan `SRV_IP:443` (hanya setelah F-2.7) | A |
| `backend1` | `tangguh-web` (dibangun dari `docker/web/Dockerfile`) | `tangguh_front`, `tangguh_data` | `127.0.0.1:8081→80` (debug) | C |
| `backend2` | `tangguh-web` | `tangguh_front`, `tangguh_data` | `127.0.0.1:8082→80` (debug) | C |
| `db` | Image PostgreSQL resmi | `tangguh_data` | tidak ada | C |

Nama container (`backend1`, `backend2`, `db`) berfungsi sebagai nama host di dalam jaringan Docker lewat DNS bawaan Docker. Layanan native: NFS Server (port 2049, hanya dari `SRV_IP`) dan SSH (port 22, dari `SUBNET`).

Project Compose: `tangguh-network` (Role A), `tangguh-stubs` (Role A), `tangguh-data-web` (Role C).

## A.2 DNS (Role A)

- Container `dns` dengan zona `tangguh.internal`. Direktori `configs/network/bind/` di-mount ke `/etc/bind` di container; berkas utama `/etc/bind/named.conf`, zona di `/etc/bind/zones/`. TTL 300 detik. SOA serial format `YYYYMMDDNN`.
- Port dipublikasikan **spesifik ke `SRV_IP`** (`SRV_IP:53:53/udp` dan `/tcp`) agar tidak bentrok dengan `systemd-resolved` yang mendengarkan di `127.0.0.53`.
- Rekursi hanya untuk `SUBNET` (F-1.4). Forwarder ke DNS upstream bersifat opsional (F-1.3).
- **Cara klien dan host memakai Bind9 (IG-1):** gunakan routing domain `tangguh.internal` ke `SRV_IP` di resolver masing-masing (mis. `resolvectl domain <iface> ~tangguh.internal` dan `resolvectl dns <iface> <SRV_IP>` pada host dengan `systemd-resolved`), sementara resolver lama tetap untuk domain lain. Jangan menjadikan Bind9 satu-satunya resolver sebelum F-1.3 aktif, karena `docker pull` dan `apt` akan gagal.

| Nama | Tipe | Nilai |
|---|---|---|
| `ns1.tangguh.internal` | A | `SRV_IP` |
| `www.tangguh.internal` | A | `SRV_IP` (HAProxy) |
| `stats.tangguh.internal` | A | `SRV_IP` (HAProxy, port 8404) |
| `nfs.tangguh.internal` | A | `SRV_IP` |

Nama container internal tidak ada di Bind9 karena tidak dapat dijangkau dari luar host; penemuannya dilakukan DNS Docker. Selama M1, entri `www`/`stats` yang dibutuhkan untuk uji dituliskan ke `/etc/hosts` klien sebagai stub (dihapus pada IG-1).

## A.3 NFS (Role B spesifikasi; Role C pemakaian)

| Parameter | Nilai |
|---|---|
| Server | Native di host (`nfs-kernel-server`), NFSv4. Klien: paket `nfs-common` terpasang di host |
| Direktori export | `/srv/web` |
| Opsi export | `ro,sync,no_subtree_check,root_squash`, hanya untuk `SRV_IP` |
| Pemilik dan izin | UID/GID numerik `33:33`; direktori 0755, file 0644. Admin mengubah konten lewat `sudo` (mis. `sudo rsync -a --chown=33:33 app/ /srv/web/`) |
| Struktur konten | Isi direktori `app/` di repository disalin langsung ke akar `/srv/web`: `index.php`, `health` (teks `OK`), `VERSION` (teks bebas, mis. `v1`), dan berkas pendukung PHP |
| Volume Docker | `web_content` (driver `local`, tipe NFS), mount `ro` di `/var/www/lab` pada `backend1` dan `backend2` |
| Boot order | Drop-in `docker.service.d/10-tangguh-nfs.conf` dengan `After=nfs-server.service` dan `Wants=nfs-server.service` |

```yaml
volumes:
  web_content:
    name: web_content
    driver: local
    driver_opts:
      type: nfs
      o: "addr=10.33.109.83,nfsvers=4,ro,hard,actimeo=1"
      device: ":/srv/web"
```

Dengan `addr=` berupa IP, mount dilakukan oleh Docker daemon di host, sehingga sumber koneksi NFS adalah `SRV_IP`. Docker tidak memperbarui opsi volume yang sudah ada; jika opsi berubah, hapus volume `web_content` (aman, hanya konfigurasi) dan buat ulang.

Selama M1, Role C memakai override `compose.bind.yaml` yang mengganti volume dengan bind mount `./app` (lihat [A.9](#a9-namespace-dan-mode-pengembangan)). Role B menguji dengan volume `web_content_test`, bukan `web_content`.

## A.4 PostgreSQL (Role C)

| Parameter | Nilai |
|---|---|
| Container / host internal | `db`, port 5432, hanya di `tangguh_data` |
| Volume data | `pgdata` (bernama, `external: true`, dibuat Role B) |
| Database | `tangguh` |
| Superuser dan pemilik objek | `postgres`; password dari `db_admin_password` (`POSTGRES_PASSWORD_FILE=/run/secrets/db_admin_password`). Tabel dimiliki `postgres`, bukan user aplikasi |
| User aplikasi | `tangguh_app`: hanya `SELECT`, `INSERT` pada `guestbook`, dan `USAGE` pada sequence-nya. Tanpa `CREATE`, `DELETE`, `UPDATE`, atau atribut role |
| Akses | `pg_hba.conf` kustom, dimuat lewat `hba_file`; isi di bawah. Tanpa `trust` |
| Inisialisasi | Skrip di `/docker-entrypoint-initdb.d/` (hanya berjalan saat volume `pgdata` masih kosong). Skrip `.sh` membuat role `tangguh_app` dengan password dari `/run/secrets/db_password`, lalu skrip `.sql` membuat tabel dan hak akses. Perubahan skema setelah volume terisi dilakukan dengan skrip migrasi manual yang dicatat di runbook |
| Operasi admin | Lewat `docker exec -u postgres db ...` (autentikasi `peer` di socket lokal), termasuk `pg_dump` dan restore uji |
| Klien uji | Container sekali pakai di jaringan `tangguh_data`, mis. `docker run --rm --network tangguh_data -e PGPASSWORD="$(cat /etc/tangguh/secrets/db_password)" <image postgres yang di-pin> psql -h db -U tangguh_app -d tangguh` |
| Konfigurasi backend | `DB_HOST=db`, `DB_PORT=5432`, `DB_NAME=tangguh`, `DB_USER=tangguh_app`, `DB_PASS_FILE=/run/secrets/db_password` |

```text
# configs/data-web/postgres/pg_hba.conf
local   all        postgres                          peer
host    tangguh    tangguh_app    172.30.20.0/24     scram-sha-256
```

```sql
CREATE TABLE guestbook (
    id         SERIAL PRIMARY KEY,
    name       VARCHAR(32)  NOT NULL,
    message    VARCHAR(500) NOT NULL,
    backend    VARCHAR(32)  NOT NULL,
    created_at TIMESTAMPTZ  NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT ON guestbook TO tangguh_app;
GRANT USAGE ON SEQUENCE guestbook_id_seq TO tangguh_app;
```

## A.5 Backend Web dan Aplikasi (Role C)

| Parameter | backend1 | backend2 |
|---|---|---|
| Container | `backend1` | `backend2` |
| Image | `tangguh-web:<tag>` | `tangguh-web:<tag>` |
| Port internal | 80 | 80 |
| Port debug (host loopback) | `127.0.0.1:8081` | `127.0.0.1:8082` |
| Variabel lingkungan | `BACKEND_NAME=backend-1` | `BACKEND_NAME=backend-2` |
| Header respons | `X-Backend: backend-1` | `X-Backend: backend-2` |
| Docroot | `/var/www/lab` (volume `web_content`, `ro`) | sama |
| Restart policy | `unless-stopped` | `unless-stopped` |
| Log | stdout/stderr (`docker logs backend1`) | `docker logs backend2` |

- Image dibangun dari Dockerfile di `docker/web/`: basis image Apache + PHP resmi **varian Debian** (bukan Alpine, karena `www-data` Alpine ber-UID 82 dan kontrak mengasumsikan `33`), ditambah ekstensi PDO PostgreSQL. Image tidak berisi konten situs.
- Header `X-Backend` diset oleh Apache (`mod_headers`) dari `BACKEND_NAME`, bukan oleh PHP, sehingga muncul di semua respons termasuk `/health`.
- OPcache: `opcache.validate_timestamps=1` dan `opcache.revalidate_freq` ≤ 2 agar perubahan konten terlihat sesuai T-3.
- Endpoint: `GET /` (halaman status dan buku tamu), `POST /` (kirim entri; sukses dijawab `303` ke `GET /`), `GET /health` (file statis `health` di volume, HTTP 200 berisi teks `OK`).
- Form `POST /` memakai `application/x-www-form-urlencoded` dengan field `name` dan `message` (dipakai `tests/smoke-test.sh`). Entri baru tampil apa adanya (setelah escape HTML) di daftar 10 entri terbaru.
- Log akses ke stdout mencatat baris request lengkap dan `X-Forwarded-For` (AC-2.1.3), mis. `LogFormat "%h %{X-Forwarded-For}i %t \"%r\" %>s %b"`. Smoke test mencari request penanda `/?xff=<token>` di `docker logs`.
- Backend berjalan sebagai `www-data` dan membaca `/run/secrets/db_password` ([A.8](#a8-konvensi)).

## A.6 HAProxy (Role A)

| Parameter | Nilai |
|---|---|
| Container | `haproxy`, jaringan `tangguh_front`, konfigurasi di-mount dari `configs/network/haproxy/haproxy.cfg` |
| Port dipublikasikan | `SRV_IP:80` dan `SRV_IP:8404` (`SRV_IP:443` hanya setelah F-2.7) |
| Mode dan algoritma | `mode http`, `balance roundrobin` |
| Health check | `GET /health`, harapan status 200 |
| Interval dan ambang | `inter 2s fall 3 rise 2`, `timeout check 1s`; `fastinter 1s` dan `downinter 1s` setelah check gagal (nilai di [architecture.md §3.2](../architecture.md#32-parameter-operasional)) |
| Retry | `retries 2`, `option redispatch` |
| IP klien asli | `option forwardfor` |
| Resolusi nama | `resolvers` mengarah ke DNS Docker (`127.0.0.11:53`). Server memakai `init-addr none` (tanpa `libc`, sesuai saran dokumentasi HAProxy agar resolusi saat init tidak bercampur dengan resolusi DNS saat runtime) sehingga HAProxy tetap start walau backend belum ada dan mengenali container yang dibuat ulang |
| Statistik | `bind :8404`, URI `/stats`, pengguna `admin`, autentikasi lewat `userlist` dengan hash kata sandi (lihat di bawah). Runtime API di `/var/lib/haproxy/admin.sock` di dalam container (hanya lewat `docker exec`) |
| Halaman 503 | `errorfile 503 /usr/local/etc/haproxy/errors/503-tangguh.http` (v1.1) |

**Kata sandi statistik.** HAProxy tidak dapat membaca file rahasia saat runtime. Role A menaruh kata sandi biasa di `/etc/tangguh/secrets/stats_password` (untuk login admin) dan hash crypt-nya di `/etc/tangguh/secrets/stats.env` sebagai `STATS_PASSWORD_HASH='$6$...'` (tanda kutip tunggal agar `$` tidak diinterpolasi Compose). Container memuatnya lewat `env_file`, dan konfigurasi merujuk `"${STATS_PASSWORD_HASH}"`. Karena `docker inspect` menampilkan variabel lingkungan, nilai ini hanya aman di lingkungan lab (konstrain C-7); hash, bukan kata sandi, yang tampil.

Ilustrasi struktur (bukan konfigurasi final):

```text
resolvers docker
    nameserver dns 127.0.0.11:53
    resolve_retries 3
    timeout resolve 1s
    timeout retry   1s

defaults
    mode http
    timeout connect 2s
    timeout client  30s
    timeout server  30s
    timeout check   1s
    option forwardfor
    option redispatch
    retries 2

frontend fe_web
    bind *:80
    default_backend be_web

backend be_web
    balance roundrobin
    option httpchk GET /health
    http-check expect status 200
    default-server inter 2s fall 3 rise 2 resolvers docker init-addr none
    server backend1 backend1:80 check
    server backend2 backend2:80 check
```

## A.7 Firewall dan Port yang Dipublikasikan (Role B)

Docker memasang aturan iptables sendiri untuk port yang dipublikasikan, sehingga aturan UFW biasa **tidak** berlaku untuk port tersebut. Kontrak keamanannya karena itu berlapis:

1. **Minimalkan yang dipublikasikan.** Hanya `SRV_IP:53` (UDP/TCP), `SRV_IP:80`, `SRV_IP:8404`, `SRV_IP:443` (hanya setelah F-2.7), serta `127.0.0.1:8081`/`8082` untuk debug. `db` tidak dipublikasikan dan `tangguh_data` bersifat `internal`.
2. **Batasi sumber lewat chain `DOCKER-USER`.** Role B menulis aturan yang hanya mengizinkan `SUBNET` ke port 53, 80, 8404 (dan 443). `SUBNET` berisi beberapa rentang, jadi aturan `ACCEPT` dibuat satu per rentang (atau memakai ipset) sebelum `DROP`. Paket di chain ini sudah melewati DNAT, sehingga aturan harus mencocokkan tujuan asli dengan `-m conntrack --ctorigdstport <port>` (dan `--ctorigdst SRV_IP`), bukan port container. Aturan diakhiri `DROP` untuk sumber di luar `SUBNET`, dan tetap mengizinkan `ESTABLISHED,RELATED`.
3. **Persisten.** Aturan `DOCKER-USER` harus aktif kembali setelah reboot dan setelah `systemctl restart docker` (mis. lewat `/etc/ufw/after.rules` atau unit systemd yang berjalan setelah `docker.service`). Diuji di AC-6.2.4.
4. **UFW untuk layanan native di host.** `default deny incoming`, `default allow outgoing`; izinkan 22/tcp dari `SUBNET`. Port 2049 tidak dibuka ke jaringan lab (export hanya untuk `SRV_IP`, lalu lintas lokal lewat loopback).

## A.8 Konvensi

- `project_name` = `tangguh`. Domain internal = `<project_name>.internal`. Project Compose: `tangguh-network`, `tangguh-stubs`, `tangguh-data-web`.
- Rahasia hanya di luar repository, dibuat oleh Role B (direktori dan izin) bersama pemilik file. Direktori `/etc/tangguh/secrets/` berizin 0750 `root:docker`; direktori `/etc/tangguh/tls/` berizin 0750 `root:docker`.
- Compose memasang secret berbasis file sebagai bind mount, sehingga pemilik dan mode di dalam container mengikuti file di host. Karena itu pemilik dan mode per file ditetapkan sebagai berikut (diuji di AC-4.2.4):

| File | Pemilik file | Mode | Dibaca oleh |
|---|---|---|---|
| `db_password` | `root:docker` | 0444 | proses `www-data` (UID 33) di backend dan user `postgres` (UID 999) saat init skrip. Perlindungan ada pada direktori 0750 di host |
| `db_admin_password` | `root:root` | 0400 | entrypoint PostgreSQL (berjalan sebagai root sebelum menurunkan hak) |
| `stats_password` | `root:docker` | 0640 | admin (grup `docker`), untuk login halaman statistik |
| `stats.env` | `root:docker` | 0640 | Docker CLI milik admin saat `docker compose up` (`env_file`) |
| `/etc/tangguh/tls/tangguh.crt` | `root:root` | 0644 | HAProxy (F-2.7), di-mount per file |
| `/etc/tangguh/tls/tangguh.key` | `root:99` | 0440 | HAProxy (UID/GID 99 di image resmi), di-mount sebagai `tangguh.crt.key` |

- Sertifikat TLS self-signed (F-2.7) dibuat oleh `configs/network/tls/make-selfsigned-cert.sh` (Role A) ke `/etc/tangguh/tls/` (`tangguh.crt`, `tangguh.key`). Kunci privat tidak pernah masuk repository; `.gitignore` memblokir `*.key` dan `*.pem`.
- Versi image dikunci di `compose/versions.env` (Role B) dengan variabel berisi referensi image lengkap beserta tag, yaitu `BIND9_IMAGE`, `HAPROXY_IMAGE`, `POSTGRES_IMAGE`, dan `PHP_APACHE_IMAGE`; tag `latest` dilarang. Berkas yang sama memuat `WEB_IMAGE_TAG` (tag image `tangguh-web` yang dibangun dari `docker/web/Dockerfile`, mis. `0.1.0`). Nilainya dinaikkan Role C lewat PR setiap kali image web berubah. CI membaca berkas ini untuk memvalidasi konfigurasi.
- Setiap layanan punya runbook `docs/runbooks/<layanan>.md` dan konfigurasi final di `configs/<role>/`.
- Semua container memakai `restart: unless-stopped` dan `logging` driver `json-file` dengan `max-size: "10m"` dan `max-file: "3"`.

```text
tangguh/
├── README.md  CONTRIBUTING.md  AGENTS.md
├── .github/                   # workflows/, ISSUE_TEMPLATE/, pull_request_template.md, CODEOWNERS
├── docs/                      # PRD, architecture, work-breakdown, PROGRESS
│   ├── adr/                   # keputusan arsitektur
│   ├── contracts/             # service-contract.md (dokumen ini)
│   ├── runbooks/              # <layanan>.md
│   └── archive/               # read-only
├── compose/
│   ├── versions.env           # Role B: pin versi image
│   ├── network/
│   │   ├── compose.yaml       # Role A: dns, haproxy
│   │   ├── compose.tls.yaml   # Role A: override HTTPS (F-2.7)
│   │   └── site.env           # Role A: salinan nilai A.1 untuk Compose dan skrip uji
│   ├── data-web/
│   │   ├── compose.yaml       # Role C: db, backend1, backend2 (kontrak final)
│   │   ├── compose.dev.yaml   # Role C: override M1..IG-2 (nama -dev, tanpa tangguh_front)
│   │   └── compose.bind.yaml  # Role C: override M1 (konten dari ./app)
│   └── stubs/compose.stub.yaml  # Role A: dummy backend1/backend2
├── docker/web/Dockerfile      # Role C: image tangguh-web
├── configs/
│   ├── network/               # Role A: bind/, haproxy/, tls/ (skrip sertifikat)
│   ├── platform/              # Role B: exports, ufw, DOCKER-USER, systemd drop-in, sshd
│   └── data-web/              # Role C: postgres/ (pg_hba, init), apache/
├── app/                       # Role C: aplikasi PHP (isinya menjadi akar /srv/web)
├── scripts/bootstrap-host.sh  # Role B
├── tests/                     # Role A: smoke, failover, recreate, distribusi, beban, DNS, TLS, config; lib/, docs/
├── tools/
│   ├── inventory.sh           # Role B
│   └── stubs/                 # Role A: dummy-backend.cfg (stub di image HAProxy)
└── evidence/                  # keluaran inventaris, tangkapan layar (tanpa rahasia)
```

## A.9 Namespace dan Mode Pengembangan

Tiga role memakai **satu Docker daemon**. Nama container, volume, jaringan, dan port host bersifat global, sehingga dua stack yang memakai nama sama akan bertabrakan. Aturannya: satu nama kontrak hanya dipakai satu pemakai pada satu waktu.

| Sumber daya | Terintegrasi (mulai IG-3) | Stub (M1, Role A) | Dev (M1 sampai IG-2, Role C) | Uji (Role B) |
|---|---|---|---|---|
| Container backend | `backend1`, `backend2` | `backend1`, `backend2` (project `tangguh-stubs`) | `backend1-dev`, `backend2-dev` | `nfs-test`, `fw-test-*` |
| Volume konten | `web_content` (NFS) | tidak ada | `web_content_dev` (bind `./app`, lalu NFS saat IG-2) | `web_content_test` (NFS) |
| Jaringan | `tangguh_front`, `tangguh_data` | `tangguh_front` | default project `tangguh-data-web` dan `tangguh_data` (tanpa `tangguh_front`) | default project |
| Port host | `127.0.0.1:8081`, `127.0.0.1:8082` | tidak ada | `127.0.0.1:8081`, `127.0.0.1:8082` | `9000-9099` |
| `db`, `dns`, `haproxy` | satu instance, milik pemiliknya | — | — | — |

Aturan:

1. Selama stub berjalan, Role C tidak boleh memakai nama `backend1`/`backend2` dan tidak boleh bergabung ke `tangguh_front`. Role C menjalankan `docker compose -f compose.yaml -f compose.dev.yaml -f compose.bind.yaml`.
2. Pada IG-2, Role C melepas `compose.bind.yaml` sehingga backend `-dev` memakai volume NFS. Pada IG-3, stub dihentikan, lalu Role C melepas `compose.dev.yaml` dan membuat ulang backend dengan nama kontrak.
3. Port debug `8081`/`8082` hanya dipakai backend Role C (versi `-dev` atau terintegrasi, tidak keduanya). Stub tidak mempublikasikan port ke host.
4. Role B memakai rentang port host `9000-9099` dan sufiks `_test` untuk semua uji firewall dan NFS.
5. Setiap perintah Docker memakai `-p <project>` atau `--project-name` yang sesuai. Perintah global yang destruktif dilarang ([CONTRIBUTING §6](../../CONTRIBUTING.md#6-aturan-vm-bersama)).

## Riwayat Perubahan Kontrak

| Tag | Tanggal | Perubahan |
|---|---|---|
| `contracts-v1.0` | belum | Dibekukan pada M0 setelah variabel A.1 dikonfirmasi. |
| 1.4 | 9 Des 2026 | Freeze `contracts-v1.0` tanpa perubahan isi dari 1.4-rc, kecuali `WEB_IMAGE_TAG` di A.8 (PR #10). Rentang klien `10.33.64.0/19` dibahas sebagai change request (#23). |
| 1.4-rc | 4 Des 2026 | A.1: `SUBNET` menjadi daftar `10.33.192.0/20,10.33.109.0/24` karena laptop anggota berada di `10.33.192.0/20` (di luar `10.33.109.0/24`); `/16` tidak dipakai karena belum dikonfirmasi kampus dan terlalu luas (review Role B). A.7: aturan firewall dibuat satu per rentang. `CLIENT_IP` = `10.33.203.28`; DNS upstream kampus dicatat. Menunggu persetujuan Role B dan C. |
| 1.3-rc | 1 Des 2026 | A.1: `SRV_IP` = `10.33.109.83` (VPS kampus), `SUBNET` sementara `10.33.109.0/24`, `CLIENT_IP` TBD. A.6: `fastinter`/`downinter`, pengguna statistik `admin`, runtime API. A.5: nama field form buku tamu dan format log. A.8: pemilik dan mode berkas TLS, berkas baru Role A di pohon repository. Menunggu persetujuan Role B dan C. |
| 1.2-rc | 20 Nov 2026 | Dipindah dari Lampiran A PRD. Perubahan: port 443 (F-2.7); `name:` eksplisit untuk jaringan dan volume; pembuat `pgdata`; peran `postgres` dan `db_admin_password`, `pg_hba` dengan `local peer`, klien uji; pemilik dan mode file rahasia; `stats.env` berisi hash; `init-addr none`; `conntrack` dan persistensi `DOCKER-USER`; varian Debian dan OPcache; redirect `303`; kunci TLS di luar repository; rotasi log; A.9 namespace dan mode pengembangan; `nfs-common`; nama drop-in systemd mengikuti `project_name`. |
