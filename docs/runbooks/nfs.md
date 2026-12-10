# Runbook: NFS Server (`/srv/web`)

| Atribut | Nilai |
|---|---|
| Pemilik | Role B |
| Kapan dipakai | WB-B2/WB-B3 (UG-B), IG-2, IG-5 (reboot), saat insiden |
| Prasyarat | WB-B1 selesai (paket `nfs-kernel-server`, `nfs-common`; `nfs-server` aktif) |
| Terkait | F-3.1, F-3.2, F-6.4; AC-3.1.x, AC-3.2.x, AC-6.4.3; [Service Contract A.3](../contracts/service-contract.md#a3-nfs-role-b-spesifikasi-role-c-pemakaian); [ADR-0002](../adr/0002-nfs-native-docker-volume.md) |

## Berkas

| Berkas di repo | Tujuan di host |
|---|---|
| `configs/platform/exports` | `/etc/exports` |
| `configs/platform/docker.service.d/10-tangguh-nfs.conf` | `/etc/systemd/system/docker.service.d/10-tangguh-nfs.conf` |

## 1. Pasang (dari root clone, satu perintah per baris)

```bash
sudo install -d -m 0755 -o 33 -g 33 /srv/web
sudo install -m 0644 -o root -g root configs/platform/exports /etc/exports
sudo exportfs -ra
sudo install -D -m 0644 configs/platform/docker.service.d/10-tangguh-nfs.conf /etc/systemd/system/docker.service.d/10-tangguh-nfs.conf
sudo systemctl daemon-reload
```

`daemon-reload` hanya membaca ulang unit systemd; Docker **tidak** di-restart dan container tetap berjalan. Urutan baru berlaku pada boot berikutnya (uji di IG-5/T-5).

Isi awal konten (WB-B2; pada IG-2 Role C menyalin ulang `app/` dengan cara yang sama):

```bash
sudo rsync -a --delete --exclude README.md --chown=33:33 --chmod=D0755,F0644 app/ /srv/web/
```

## 2. Verifikasi

| AC | Perintah | Harapan |
|---|---|---|
| AC-3.1.1 | `sudo exportfs -v` | `/srv/web 10.33.109.83(...ro...root_squash...)`, tidak ada klien lain |
| Izin (A.3) | `stat -c '%a %u:%g %n' /srv/web /srv/web/*` | direktori 755, file 644, `33:33` |
| AC-6.4.3 | `systemctl show docker -p After \| grep -o nfs-server.service` | `nfs-server.service` |
| AC-3.1.2 | dari laptop: `sudo mount -t nfs4 10.33.109.83:/srv/web /mnt` | `access denied` atau timeout (setelah WB-B4 juga diblokir firewall) |

## 3. Uji volume (WB-B3, tanpa menyentuh `web_content`)

Memakai volume `web_content_test` dan container `nfs-test` (nama uji, Service Contract A.9):

```bash
docker volume create --driver local --opt type=nfs --opt o=addr=10.33.109.83,nfsvers=4,ro,hard,actimeo=1 --opt device=:/srv/web web_content_test
docker run -d --name nfs-test -v web_content_test:/data:ro haproxy:3.2.28-trixie sleep infinity
docker exec nfs-test cat /data/health
docker exec nfs-test touch /data/x
```

Harapan: `cat` mencetak `OK`; `touch` gagal dengan `Read-only file system` (AC-3.1.3 pada volume uji).

Propagasi (≤ 5 detik, AC-3.2.1 pada volume uji):

```bash
tok="t$(date +%s)"; echo "$tok" | sudo tee /srv/web/.nfs-probe >/dev/null; s=$(date +%s.%N); until docker exec nfs-test grep -qx "$tok" /data/.nfs-probe 2>/dev/null; do sleep 0.2; done; awk -v a="$s" -v b="$(date +%s.%N)" 'BEGIN{printf "terlihat setelah %.1f s\n", b-a}'
sudo rm -f /srv/web/.nfs-probe
```

Bersihkan:

```bash
docker rm -f nfs-test
docker volume rm web_content_test
```

## 4. Masalah umum

| Gejala | Penyebab | Tindakan |
|---|---|---|
| `mount.nfs: access denied` saat volume dipakai | `/etc/exports` belum dipasang atau `exportfs -ra` belum dijalankan | `sudo exportfs -v`; pasang ulang langkah 1 |
| Container backend gagal start setelah reboot: `no such file or directory` / timeout mount | Docker start sebelum NFS | Periksa drop-in (AC-6.4.3); `sudo systemctl status nfs-server` |
| Backend `403`/`404` untuk semua berkas | Pemilik/izin `/srv/web` salah | Jalankan ulang `rsync` dengan `--chown=33:33 --chmod=D0755,F0644` |
| Opsi volume tidak berubah setelah edit Compose | Docker tidak memperbarui volume yang sudah ada | Hentikan pemakai volume, `docker volume rm web_content`, buat ulang (A.3) |

## 5. Rollback

```bash
sudo rm /etc/systemd/system/docker.service.d/10-tangguh-nfs.conf && sudo systemctl daemon-reload
sudo exportfs -ua
```

`exportfs -ua` mematikan semua export dan memengaruhi backend Role C: umumkan dulu (CONTRIBUTING §6).
