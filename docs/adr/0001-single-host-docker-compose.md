# ADR-0001: Satu Host dengan Docker Compose

| Atribut | Nilai |
|---|---|
| Status | Accepted (9 Des 2026, freeze `prd-v1.0`) |
| Tanggal | 2026-11-20 |
| Pemilik | Role A |
| Terkait | C-1, C-2, G6, G7; PRD §4.2 |

## Konteks

- Tim punya **satu VM** Ubuntu Server (constraint C-1) dan tiga anggota yang harus bekerja paralel.
- Layanan yang dibutuhkan: DNS, load balancer, dua web backend, database, dan NFS. Tanpa isolasi, konfigurasi mudah saling mengganggu dan sulit direproduksi.
- Draf awal memakai instalasi native di VM. Instalasi native sulit dibangun ulang, sulit dipisah per role, dan tidak dapat dibuktikan konsisten.

## Keputusan

Kita menjalankan DNS, HAProxy, dua backend, dan PostgreSQL sebagai container Docker yang dikelola Docker Compose v2, satu stack (project) per role, dengan dua jaringan Docker terpisah. NFS Server tetap native ([ADR-0002](0002-nfs-native-docker-volume.md)). Kegagalan host berada di luar scope.

## Alternatif yang Dipertimbangkan

| Alternatif | Kelebihan | Kekurangan | Alasan ditolak |
|---|---|---|---|
| Semua native di VM | Paling dekat dengan praktikum klasik | Tidak ada isolasi; konfigurasi saling bertabrakan; sulit direproduksi | Tidak memenuhi G6 dan G7 |
| Beberapa VM | Mendekati produksi | Tidak tersedia; hanya satu VM | Melanggar C-1 |
| Docker Swarm atau Kubernetes | Orkestrasi, HA | Berlebihan untuk satu host; menambah beban belajar | Di luar scope ([PRD §4.2](../PRD-tangguh.md#42-non-goals--wont)) |
| LXC/systemd-nspawn | Isolasi ringan | Tooling kurang dikenal tim; tanpa ekosistem image | Docker lebih umum dan terdokumentasi |

## Konsekuensi

- **Positif:** setiap layanan dapat dibangun ulang tanpa memengaruhi layanan lain; satu stack per role mendukung kerja paralel; seluruh sistem dapat direproduksi dari repository.
- **Negatif / trade-off:** satu daemon bersama berarti namespace nama dan port global ([ADR-0007](0007-parallel-work-stubs-dev-mode.md)); grup `docker` setara root (C-7); tetap ada SPOF host.
- **Tindak lanjut:** pin versi image; analisis keterbatasan satu host di laporan.

## Verifikasi

| Klaim | Status | Sumber |
|---|---|---|
| Compose v2 mendukung beberapa berkas (`-f`) dan project name (`-p`) | prior knowledge, unverified | https://docs.docker.com/compose/ |
| Docker membutuhkan IP forwarding pada host dan memasang aturan firewall sendiri untuk jaringan bridge | verified (sumber resmi) | https://docs.docker.com/engine/network/packet-filtering-firewalls/ |
