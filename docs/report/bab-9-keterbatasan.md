# Bab 9. Keterbatasan dan Pengembangan Lanjutan

## 9.1 Satu Host

Seluruh Tangguh berjalan di satu VPS. Ketersediaan yang dibuktikan adalah ketersediaan **tingkat layanan**: situs tetap jalan saat satu container backend mati. Jika VPS mati, disk rusak, atau jaringan kampus ke VPS putus, seluruh sistem berhenti. Ini batasan sadar dari sumber daya praktikum ([PRD §4.2](../PRD-tangguh.md#42-non-goals--wont)), bukan kelalaian desain.

## 9.2 Single Point of Failure

| Komponen | Instance | Jika gagal | Mitigasi sekarang | Pengembangan |
|---|---|---|---|---|
| HAProxy | 1 | Situs tidak dapat diakses | `restart: unless-stopped` menyalakannya kembali dalam hitungan detik | Dua HAProxy dengan Keepalived (VRRP) dan IP virtual |
| Bind9 | 1 | Akses lewat nama gagal; akses lewat IP tetap jalan | Restart policy; TTL 300 s membuat klien masih menyimpan cache | DNS sekunder di host lain (`allow-transfer` ke secondary) |
| NFS Server | 1 (native) | Backend tertahan (`hard` mount); `/health` gagal sehingga HAProxy mengeluarkan backend dan situs memberi 503 | Pulih otomatis setelah NFS kembali; Docker menunggu `nfs-server` saat boot | NFS berbasis DRBD/Pacemaker, GlusterFS/CephFS, atau object storage |
| PostgreSQL | 1 | Hanya buku tamu yang terdampak; halaman lain tetap 200 (graceful degradation) | Volume persisten `pgdata` | Replikasi streaming primary–standby, Patroni |
| VPS | 1 | Semua mati | — | Minimal dua host; backend dan HAProxy tersebar |

## 9.3 Kinerja

Uji beban di VPS (Bab 6) menunjukkan throughput yang sama dengan satu atau dua backend (~137 request/detik). Kedua backend berbagi 2 core CPU dan satu database, jadi menambah container backend di host yang sama tidak menambah kapasitas. Penambahan kapasitas yang nyata butuh host tambahan, dan bila database jadi hambatan, connection pooling (PgBouncer) atau cache halaman.

## 9.4 Keamanan

- **Firewall host belum dipasang.** Skrip UFW dan chain `TANGGUH-DOCKER-USER` sudah ditulis dan diuji di container (PR #27), tetapi review keamanan Role B menemukan sisa risiko untuk VPS bersama: swap chain belum sepenuhnya atomik, pemeriksaan sesi SSH belum *fail-closed*, dan belum ada rollback UFW serta test otomatis. Tim memutuskan tidak memasangnya sebelum pengumpulan. Akibatnya:
  - port 53, 80, 8404 dapat dijangkau dari mana saja di jaringan kampus, bukan hanya dari `SUBNET` (rekursi DNS tetap dibatasi ACL Bind9);
  - `rpcbind` (111) dan `nfsd` (2049) mendengar di `0.0.0.0`. Mount `/srv/web` tetap ditolak untuk klien selain `10.33.109.83` karena aturan export, tetapi port itu terlihat dari jaringan.
  Yang **sudah** berjalan: hanya 53/80/8404 yang dipublikasikan dan hanya di `SRV_IP`; `db` tidak mempublikasikan port; port debug backend hanya di `127.0.0.1`; `tangguh_data` bersifat `internal`; rahasia di luar repository dengan izin berkas ketat.
- Pembatasan sumber hanya berdasarkan alamat IP (`SUBNET`). Rentang klien kampus yang dipakai belum dikonfirmasi resmi; laptop anggota terlihat di `10.33.192.0/20` dan `10.33.64.0/19` ([#23](https://github.com/Fauzan-Putra/Tangguh/issues/23)).
- HTTP tanpa enkripsi di jalur utama. HTTPS dengan sertifikat self-signed sudah dibuat dan lulus uji lokal, tetapi tidak diaktifkan di VPS karena tenggat.
- Satu akun VPS bersama (`a2-6`) untuk tiga anggota: tidak ada jejak audit per orang di host. Jejak per orang ada di riwayat Git dan pull request.
- Halaman statistik HAProxy hanya dilindungi Basic Auth (tanpa TLS).

## 9.5 Operasional

- Tidak ada monitoring dan alert terpusat; status dilihat lewat halaman statistik HAProxy, `docker ps`, log container, dan `tools/inventory.sh`.
- Backup terjadwal (`pg_dump` dan rsync konten) adalah fitur Should dan belum dipasang di VPS.
- Koneksi dari VPS ke GitHub dan Docker Hub sesekali di-reset jaringan kampus. Image dicadangkan di `/srv/backup/images/` dengan `docker save`, dan skrip bootstrap tidak menarik ulang image yang sudah ada.
- Uji dijalankan dari host VPS, bukan dari banyak klien di jaringan kampus, sehingga latensi jaringan dan beban dari banyak klien belum terukur.

## 9.6 Ringkasan Pengembangan Lanjutan

1. **Selesaikan firewall host** (PR #27): swap chain A/B tanpa rename, pemeriksaan SSH *fail-closed*, rollback UFW, test otomatis, lalu IG-4 ulang dengan AC-6.2.x.
2. **Host kedua** untuk backend dan HAProxy cadangan (Keepalived + IP virtual). Ini langkah dengan dampak terbesar.
3. **Replikasi PostgreSQL** dan **penyimpanan terdistribusi** untuk konten.
4. **HTTPS** di jalur utama, dengan sertifikat dari CA internal kampus bila tersedia.
5. **Monitoring** (Prometheus exporter untuk HAProxy dan PostgreSQL, Grafana, alert).
6. **Backup terjadwal** yang diuji pemulihannya secara rutin.
7. Bila skala bertambah: orkestrator (Docker Swarm atau Kubernetes) untuk penjadwalan container lintas host.
