# Runbook: DNS (Bind9, container `dns`)

| Atribut | Nilai |
|---|---|
| Pemilik | Role A |
| Kapan dipakai | M1 (UG-A), IG-1, saat mengubah record, saat insiden DNS |
| Prasyarat | Bootstrap host selesai ([bootstrap-host.md](bootstrap-host.md)); `compose/versions.env` berisi `BIND9_IMAGE` |
| Terkait | F-1.1 sampai F-1.4; AC-1.1.x, AC-1.2.1, AC-1.3.x; [Service Contract A.2](../contracts/service-contract.md#a2-dns-role-a); [ADR-0003](../adr/0003-internal-domain.md) |

## Berkas

| Berkas | Isi |
|---|---|
| `configs/network/bind/named.conf` | Opsi server, ACL rekursi, zona forward dan reverse |
| `configs/network/bind/acl.conf` | ACL `lab` = rentang di `SUBNET` (A.1), satu baris per rentang |
| `configs/network/bind/forwarders.conf` | DNS upstream kampus (F-1.3); kosong = rekursi dari root |
| `configs/network/bind/zones/db.tangguh.internal` | Record A `ns1`, `www`, `stats`, `nfs` = `SRV_IP` |
| `configs/network/bind/zones/db.10.33.109` | Zona reverse `109.33.10.in-addr.arpa` (PTR `SRV_IP` → `ns1`) |
| `compose/network/compose.yaml` | Service `dns`, port `SRV_IP:53/udp+tcp` |
| `compose/network/site.env` | `SRV_IP`, `SUBNET`, `CLIENT_IP` (salinan A.1) |

Direktori `configs/network/bind/` di-mount read-only ke `/etc/bind`. `named` berjalan di foreground (`-g`), jadi semua log ada di `docker logs dns`.

## 1. Prasyarat

- [ ] Jaringan `tangguh_front` ada (`docker network inspect tangguh_front`).
- [ ] `SRV_IP` di `compose/network/site.env` sama dengan A.1 dan dengan IP VPS (`ip -4 addr`).
- [ ] Tidak ada proses lain yang mendengarkan `SRV_IP:53` (`sudo ss -lunpt | grep ':53 '`). `systemd-resolved` di `127.0.0.53` tidak bentrok karena port dipublikasikan khusus ke `SRV_IP` (R-3).
- [ ] Untuk F-1.3: isi `forwarders.conf` dengan DNS kampus (`resolvectl status` di VPS menunjukkan DNS upstream yang sedang dipakai).

## 2. Menjalankan

```bash
cd ~/tangguh
docker compose -p tangguh-network \
  --env-file compose/versions.env --env-file compose/network/site.env \
  -f compose/network/compose.yaml up -d dns
docker logs dns 2>&1 | grep -E 'loaded serial|running|error'
```

## 3. Mengubah record

1. Ubah berkas zona di `configs/network/bind/zones/`.
2. **Naikkan serial SOA** (`YYYYMMDDNN`, mis. `2026120102`).
3. Periksa: `tests/config-test.sh` (atau `docker exec dns named-checkzone tangguh.internal /etc/bind/zones/db.tangguh.internal`).
4. Muat ulang tanpa memutus layanan: `docker kill -s HUP dns` (`named` membaca ulang konfigurasi dan zona; `rndc` tidak dikonfigurasi). Periksa `docker logs dns --since 1m`.
5. Jika `SRV_IP` atau `SUBNET` berubah: ubah A.1 lewat change request, lalu `site.env`, berkas zona, nama zona reverse, dan `acl.conf` dalam satu PR.

## 4. Verifikasi

```bash
tests/dns-test.sh                 # AC-1.1.1 sampai AC-1.1.4, AC-1.2.1, AC-1.3.2
dig @10.33.109.83 www.tangguh.internal +short
dig @10.33.109.83 -x 10.33.109.83 +short
```

| AC | Hasil yang diharapkan |
|---|---|
| AC-1.1.1, AC-1.1.2 | `ns1`, `www`, `stats`, `nfs` → `SRV_IP` |
| AC-1.1.3 | `xyz.tangguh.internal` → `NXDOMAIN` |
| AC-1.1.4 | `named-checkconf -z` dan `named-checkzone` bersih |
| AC-1.2.1 | `dig -x SRV_IP` → `ns1.tangguh.internal.` |
| AC-1.3.1 | Dari klien di `SUBNET`: domain eksternal dijawab `NOERROR` (jalankan `tests/dns-test.sh` dari klien) |
| AC-1.3.2 | Dari sumber di luar `SUBNET`: `REFUSED` (atau timeout jika `DOCKER-USER` sudah membuang paketnya) |

## 5. IG-1: klien memakai Bind9

Skrip uji selalu bertanya langsung ke `SRV_IP` (`dig @SRV_IP`), jadi host VPS tidak perlu diubah resolver-nya. Yang diubah adalah klien yang membuka situs lewat nama.

1. **Disarankan:** isi `forwarders.conf` dengan DNS kampus (F-1.3) dan muat ulang. Setelah itu klien di `SUBNET` cukup memakai `10.33.109.83` sebagai DNS, karena domain eksternal tetap terjawab lewat forwarder (AC-1.3.1).
   - Linux (`systemd-resolved`): `sudo resolvectl dns <iface> 10.33.109.83`
   - Windows: atur DNS adapter ke `10.33.109.83`, atau hanya untuk domain ini: `Add-DnsClientNrptRule -Namespace ".tangguh.internal" -NameServers "10.33.109.83"` (PowerShell admin).
2. **Tanpa mengganti DNS utama klien** (bila forwarder belum aktif): pakai aturan NRPT di Windows seperti di atas, atau entri sementara di `/etc/hosts`.
3. Jangan menjadikan Bind9 satu-satunya resolver host VPS sebelum forwarder aktif, karena `docker pull` dan `apt` akan gagal (R-17).
4. Hapus entri stub di `/etc/hosts` klien setelah IG-1 lulus (`tests/dns-test.sh` dari klien).

## 6. Troubleshooting

| Gejala | Penyebab umum | Tindakan |
|---|---|---|
| `dns` restart terus | Sintaks `named.conf` atau zona salah | `docker logs dns`; jalankan `tests/config-test.sh` |
| `bind: address already in use` untuk port 53 | Proses lain memakai `SRV_IP:53` | `sudo ss -lunpt 'sport = :53'`; jangan mematikan `systemd-resolved`, cukup pastikan ia tidak bind ke `SRV_IP` |
| Klien lab timeout | `DOCKER-USER` (Role B) belum mengizinkan 53 dari `SUBNET`, atau klien di luar `SUBNET` | `sudo iptables -S DOCKER-USER`; cek IP klien |
| Domain eksternal `REFUSED` dari klien lab | IP klien di luar ACL `lab` | Cek `acl.conf`; subnet klien lain perlu masuk `SUBNET` lewat change request |
| Record lama masih muncul | Serial tidak dinaikkan atau cache klien | Naikkan serial; tunggu TTL 300 s atau `resolvectl flush-caches` |
| Sumber query di log selalu `172.x.0.1` | Query dari host sendiri lewat docker-proxy | Normal untuk uji dari host; uji ACL dari klien lab |

## 7. Rollback

```bash
git checkout <commit-sebelumnya> -- configs/network/bind
docker restart dns
```

Hanya menyentuh container `dns` milik Role A.
