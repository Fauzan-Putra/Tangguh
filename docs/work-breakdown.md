# Work Breakdown — Tangguh

Dokumen ini memecah pekerjaan menjadi tugas kecil yang dapat dikerjakan paralel oleh anggota tim atau AI agent atas nama anggota. Setiap tugas menyebut role pemilik, fitur dan AC yang dicakup, file yang boleh diubah, input dari kontrak atau stub, dan gate yang harus lulus.

Aturan pakai:
- Satu tugas = satu PR kecil. Judul PR: Conventional Commits (bahasa Inggris), isi PR menyebut ID tugas (`WB-x`).
- Hanya ubah file milik role-mu ([PRD §11.4](PRD-tangguh.md#114-batas-kepemilikan)). Tugas yang butuh perubahan lintas role dibuka sebagai issue untuk role pemilik.
- Prioritas: semua **Must (v1.0)** lebih dulu; **Should (v1.1)** hanya setelah semua Must lulus Integration Gate ([PRD §12](PRD-tangguh.md#12-milestones)).
- Tugas M1 tidak menunggu role lain karena memakai stub. Tugas bertanda **M0** harus selesai sebelum kerja paralel dimulai.

## 1. Peta Waktu

| Milestone | Waktu | Fokus | Tugas |
|---|---|---|---|
| M0 | 4–9 Des | Freeze, kontrak, bootstrap | WB-A1, WB-B1 |
| M1 | 9 Des pagi–siang | Build paralel, Unit Gate | WB-A2 sampai WB-A7, WB-B2 sampai WB-B6, WB-C1 sampai WB-C4 |
| M2 | 9 Des sore–malam | Integration Gate IG-1 sampai IG-4 | WB-X1 |
| M3 | 10 Des pagi | IG-5, hardening, Should | WB-X1 (IG-5), tugas v1.1 |
| M4 | 10 Des siang–sore | Laporan, slide, gladi | WB-X2, WB-X3 |
| M5 | 10 Des ≤ 23.59 WIB | Presentasi, tag `v1.0.0` | — |

## 2. Role A — Network & Traffic Engineer

| ID | Tugas | Fitur / AC | File yang diubah | Input | Gate |
|---|---|---|---|---|---|
| **WB-A1** (M0) | Isi variabel [A.1](contracts/service-contract.md#a1-registry-alamat-jaringan-dan-container) dengan nilai VM nyata, jawab OQ, atur repository dan CODEOWNERS bersama pemilik repo ([CONTRIBUTING §11](../CONTRIBUTING.md#11-pengaturan-repository-sekali-oleh-pemilik-repository)), tag `prd-v1.0` dan `contracts-v1.0`, ubah status ADR menjadi `Accepted` | Exit M0 | `docs/`, `.github/` | OQ-1 sampai OQ-8 | Exit M0 |
| **WB-A2** | Stub backend dummy: `tools/stubs/dummy-backend.cfg` (di image HAProxy) dan `compose/stubs/compose.stub.yaml` (project `tangguh-stubs`). `GET /health` 200 berisi `OK`, header `X-Backend` sesuai A.5, tanpa port host | prasyarat AC-2.1.x | `tools/stubs/`, `compose/stubs/` | A.5, A.9 | UG-A |
| **WB-A3** | Bind9: zona `tangguh.internal` dengan record A.2, `named.conf`, service `dns` di `compose/network/compose.yaml` (publish `SRV_IP:53` UDP+TCP) | F-1.1; AC-1.1.1 sampai AC-1.1.4 | `compose/network/`, `configs/network/bind/` | A.1, A.2 | UG-A |
| **WB-A4** | HAProxy: round-robin, health check, `redispatch`, `forwardfor`, resolver Docker, `init-addr none`, halaman statistik berautentikasi, service `haproxy` di `compose/network/compose.yaml` | F-2.1 sampai F-2.4; AC-2.1.x, AC-2.2.x (termasuk AC-2.2.4), AC-2.3.x | `compose/network/`, `configs/network/haproxy/` | A.1, A.5, A.6, [architecture §3.2](architecture.md#32-parameter-operasional), stub WB-A2 | UG-A |
| **WB-A5** | `tests/smoke-test.sh` versi awal: DNS, distribusi, health, propagasi, buku tamu; PASS/FAIL per pemeriksaan, exit code 0 jika semua lulus | F-6.6; AC-6.6.1 | `tests/` | A.2, A.5 | UG-A (terhadap stub) |
| **WB-A6** | Skrip uji failover (60 detik, stop pada detik ke-20), distribusi 100 request, beban `ab -l -n 1000 -c 20` | NFR-1.1, NFR-1.2, NFR-1.4, NFR-2.1; T-1, T-2, T-7 | `tests/` | A.6, architecture §3.2 | UG-A, IG-5 |
| **WB-A7** | Diagram topologi dan alur trafik untuk laporan; runbook `docs/runbooks/dns.md` dan `haproxy.md` | F-7.4; NFR-5.1 | `docs/` | architecture §2 | M1 |
| WB-A8 (v1.1) | Zona reverse, forwarder, rekursi hanya `SUBNET` | F-1.2 sampai F-1.4; AC-1.2.1, AC-1.3.x | `configs/network/bind/` | A.2 | UG-A |
| WB-A9 (v1.1) | Halaman 503 kustom, weighted balancing, HTTPS + redirect (skrip pembuat sertifikat ke `/etc/tangguh/tls/`) | F-2.5 sampai F-2.7; AC-2.4.1, AC-2.5.1, AC-2.6.x | `configs/network/haproxy/`, `tests/`, `compose/network/` | A.6, A.7, A.8 | UG-A |

## 3. Role B — Platform & Storage Engineer

| ID | Tugas | Fitur / AC | File yang diubah | Input | Gate |
|---|---|---|---|---|---|
| **WB-B1** (M0) | Bootstrap host: IP statis `SRV_IP`, Docker Engine + Compose v2, `nfs-kernel-server` dan `nfs-common`, user dan grup `docker`, jaringan `tangguh_front` dan `tangguh_data` (subnet A.1), volume `pgdata`, direktori `/etc/tangguh/secrets/` dan `/etc/tangguh/tls/` beserta file rahasia sesuai [A.8](contracts/service-contract.md#a8-konvensi), `compose/versions.env` (pin dan pull image, cadangan `docker save`). Ikuti [runbook bootstrap](runbooks/bootstrap-host.md) | F-6.1; AC-6.1.1 sampai AC-6.1.3 | `scripts/bootstrap-host.sh`, `compose/versions.env`, `docs/runbooks/` | A.1, A.8; OQ-2, OQ-3, OQ-7 | Exit M0 |
| **WB-B2** | NFS Server: `/etc/exports`, `/srv/web` (pemilik `33:33`, mode 0755/0644), isi contoh `index.php`/`health`/`VERSION` | F-3.1; AC-3.1.1, AC-3.1.2 | `configs/platform/`, `/etc/exports` | A.3 | UG-B |
| **WB-B3** | Spesifikasi volume NFS dan bukti: container uji `nfs-test` dengan volume `web_content_test`; tulis ditolak; propagasi ≤ 5 detik | F-3.2; AC-3.1.3, AC-3.2.1, AC-3.2.2 | `configs/platform/`, `docs/runbooks/` | A.3, A.9 | UG-B |
| **WB-B4** | UFW default deny + aturan `DOCKER-USER` (`conntrack`, persisten), diuji dengan container uji pada port `9000-9099` | F-6.2; AC-6.2.1 sampai AC-6.2.4 | `configs/platform/` | A.7, A.9 | UG-B |
| **WB-B5** | Boot order: drop-in `docker.service.d/10-tangguh-nfs.conf`; uji restart policy | F-6.4; AC-6.4.1 sampai AC-6.4.3 | `configs/platform/` | A.3 | UG-B, IG-5 |
| **WB-B6** | `tools/inventory.sh` menulis `evidence/inventory-<tanggal>.txt` (status, image dan tag atau paket dan versi, restart policy, port) | F-6.5; AC-6.5.1 | `tools/inventory.sh`, `evidence/` | A.1 | UG-B, IG-4 |
| WB-B7 (v1.1) | Backup konten rsync + cron; hardening SSH | F-3.3, F-6.3; AC-3.3.1, AC-6.3.1 | `configs/platform/` | architecture §3.2 | UG-B |
| WB-B8 | Runbook `nfs.md` dan `firewall.md`; bab laporan Role B | NFR-5.1 | `docs/runbooks/` | — | M1 |

## 4. Role C — Data & Web Engineer

| ID | Tugas | Fitur / AC | File yang diubah | Input | Gate |
|---|---|---|---|---|---|
| **WB-C1** | Dockerfile `tangguh-web` (Apache + PHP varian Debian, PDO PostgreSQL), konfigurasi Apache: header `X-Backend` dari `BACKEND_NAME`, log akses ber-`X-Forwarded-For`, OPcache | F-5.1; AC-5.1.6 | `docker/web/`, `configs/data-web/apache/` | A.5 | UG-C |
| **WB-C2** | Aplikasi PHP: halaman utama (nama backend, hostname, waktu, `VERSION`), `health`, buku tamu (validasi, escape, prepared statement, `303`), pesan "Buku tamu sedang tidak tersedia" bila DB mati | F-5.2 sampai F-5.4; AC-5.1.2, AC-5.1.4, AC-5.1.5, AC-5.2.x | `app/` | A.4, A.5 | UG-C |
| **WB-C3** | PostgreSQL: service `db` di `compose.yaml`, `pg_hba.conf`, skrip init (role, tabel, hak akses), secret `db_password` dan `db_admin_password`, volume `pgdata` | F-4.1 sampai F-4.3; AC-4.1.x, AC-4.2.x | `compose/data-web/`, `configs/data-web/postgres/` | A.4, A.8 | UG-C |
| **WB-C4** | `compose.yaml` backend (nama kontrak, `tangguh_front` + `tangguh_data`, volume NFS `web_content`), `compose.dev.yaml`, `compose.bind.yaml` ([A.9](contracts/service-contract.md#a9-namespace-dan-mode-pengembangan)) | F-5.1; AC-5.1.1, AC-5.1.3 | `compose/data-web/` | A.1, A.3, A.5, A.9 | UG-C |
| WB-C5 (v1.1) | Backup `pg_dump` (cron, simpan 7) dan prosedur restore teruji | F-4.4, F-4.5; AC-4.3.1, AC-4.3.2 | `configs/data-web/`, `docs/runbooks/` | A.4, architecture §3.2 | UG-C |
| WB-C6 (v1.1) | Batas memori/CPU untuk `db`, `backend1`, `backend2` | F-6.8; AC-6.8.1 | `compose/data-web/` | architecture §3.3 | UG-C |
| WB-C7 | Runbook `postgres.md` dan `web-app.md`; bab laporan Role C | NFR-5.1 | `docs/runbooks/` | — | M1 |

## 5. Tugas Bersama

| ID | Tugas | Pemimpin | Isi | Lulus bila |
|---|---|---|---|---|
| **WB-X1** | Integration Gate IG-1 sampai IG-5 | A (IG-2 dan IG-4 dipimpin B) | [PRD §11.5](PRD-tangguh.md#115-unit-gate-dan-integration-gate) | IG-1 sampai IG-5 lulus; T-1 sampai T-8 tercatat |
| WB-X2 | Laporan, slide, skrip demo, bab per role | A kompilasi; B dan C bab sendiri | F-7.1 sampai F-7.4; [Lampiran B](PRD-tangguh.md#lampiran-b--skenario-demo) | AC-7.1.x |
| WB-X3 | Gladi demo utuh ≤ 10 menit minimal satu kali | A | AC-7.2.1 | Tanpa error fatal |

## 6. Ketergantungan Antar Tugas

```mermaid
flowchart LR
    A1["WB-A1<br/>kontrak + repo"] --> B1["WB-B1<br/>bootstrap host"]
    B1 --> A3["WB-A3 Bind9"]
    B1 --> A4["WB-A4 HAProxy"]
    B1 --> C3["WB-C3 PostgreSQL"]
    B1 --> B2["WB-B2 NFS"]
    A2["WB-A2 stub"] --> A4
    A4 --> A5["WB-A5 smoke test"]
    C1["WB-C1 image"] --> C4["WB-C4 compose backend"]
    C2["WB-C2 aplikasi"] --> C4
    C3 --> C4
    B2 --> B3["WB-B3 volume NFS"]
    B3 --> IG2["IG-2"]
    C4 --> IG2
    A3 --> IG1["IG-1"]
    A4 --> IG3["IG-3"]
    IG1 --> IG2 --> IG3 --> IG4["IG-4"] --> IG5["IG-5"]
    B4["WB-B4 firewall"] --> IG4
    B6["WB-B6 inventaris"] --> IG4
```

Satu-satunya pekerjaan yang harus selesai sebelum kerja paralel adalah WB-A1 dan WB-B1 (M0). Setelah itu WB-A2 sampai WB-A7, WB-B2 sampai WB-B6, dan WB-C1 sampai WB-C4 tidak saling menunggu karena memakai stub dan override [A.9](contracts/service-contract.md#a9-namespace-dan-mode-pengembangan).

## 7. Template Perintah untuk AI Agent

Salin, isi bagian dalam kurung siku, lalu berikan ke agent bersama akses ke repository:

```text
Saya Role [A|B|C]. Kerjakan tugas [WB-x] di docs/work-breakdown.md.
Baca dulu AGENTS.md, docs/contracts/service-contract.md, dan dokumen yang disebut di baris tugas itu.
Batasan: hanya ubah file yang tertulis di kolom "File yang diubah". Jangan commit atau push.
Jangan menjalankan perintah di VM bersama kecuali yang hanya membaca.
Target: AC [daftar AC] lulus, gate [UG-x/IG-n].
Setelah selesai, jalankan pemeriksaan di AGENTS.md §9 yang relevan, sebut AC mana yang terverifikasi
dan mana yang belum bisa diverifikasi di mesin ini, lalu tulis ringkasan untuk deskripsi PR
dan entri docs/PROGRESS.md (bahasa Indonesia).
```
