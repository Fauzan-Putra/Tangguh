# ADR-0004: Segmentasi Jaringan dan Firewall Berlapis

| Atribut | Nilai |
|---|---|
| Status | Accepted (9 Des 2026, freeze `prd-v1.0`) |
| Tanggal | 2026-11-20 |
| Pemilik | Role B |
| Terkait | G5, F-6.2, BR-7, NFR-3.1, NFR-3.2, R-2, R-3 |

## Konteks

- Docker memasang aturan iptables sendiri untuk port yang dipublikasikan, sehingga aturan UFW biasa tidak membatasi port tersebut.
- Paket yang tiba di chain `DOCKER-USER` sudah melewati DNAT; aturan yang mencocokkan port akan melihat port container, bukan port yang diminta klien.
- Port 53 host dipakai `systemd-resolved` di `127.0.0.53`.
- Database tidak boleh terjangkau dari jaringan lab.

## Keputusan

1. Dua jaringan: `tangguh_front` (HAProxy, backend) dan `tangguh_data` (backend, `db`) dengan `internal: true`.
2. Publikasikan seminimal mungkin: `SRV_IP:53/udp+tcp`, `SRV_IP:80`, `SRV_IP:8404` (dan `SRV_IP:443` pada v1.1). Port debug backend hanya di `127.0.0.1`.
3. Batasi sumber di chain `DOCKER-USER`: hanya `SUBNET` ke port yang dipublikasikan, dicocokkan lewat `conntrack` pada tujuan asli, dan dipasang persisten.
4. UFW untuk layanan native: `default deny incoming`, SSH dari `SUBNET`.
5. Port 53 dipublikasikan spesifik ke `SRV_IP`, bukan `0.0.0.0`.

## Alternatif yang Dipertimbangkan

| Alternatif | Kelebihan | Kekurangan | Alasan ditolak |
|---|---|---|---|
| UFW saja | Sederhana | Tidak efektif untuk port yang dipublikasikan Docker | Tidak memenuhi G5 |
| Menonaktifkan manajemen iptables Docker (`"iptables": false`) | Kontrol penuh | Port publishing dan NAT harus dibuat manual; rawan salah | Beban operasi terlalu besar |
| Satu jaringan untuk semua | Sederhana | `db` berada satu segmen dengan HAProxy dan terekspos | Melanggar prinsip least privilege |
| Menyandarkan pembatasan pada `ufw-docker` | Pola umum | Dependensi pihak ketiga | Aturan `DOCKER-USER` sendiri cukup dan transparan |

## Konsekuensi

- **Positif:** permukaan serangan kecil dan dapat diuji dari `CLIENT_IP` (AC-6.2.x).
- **Negatif / trade-off:** `conntrack` dapat menurunkan performa (diterima untuk skala lab); aturan harus dipasang ulang setelah restart Docker.
- **Tindak lanjut:** AC-6.2.4 menguji persistensi; UG-B memakai container uji pada port `9000-9099`.

## Verifikasi

| Klaim | Status | Sumber |
|---|---|---|
| Paket di `DOCKER-USER` sudah di-DNAT; untuk mencocokkan IP dan port asli harus memakai `conntrack` (`--ctorigdst`, `--ctorigdstport`); `conntrack` dapat menurunkan performa | verified (sumber resmi) | https://docs.docker.com/engine/network/firewall-iptables/ |
| Docker membuat aturan firewall untuk jaringan bridge dan aturan tersebut tidak boleh diubah langsung | verified (sumber resmi) | https://docs.docker.com/engine/network/packet-filtering-firewalls/ |
| Jaringan Docker `internal` tidak punya rute keluar | prior knowledge, unverified | https://docs.docker.com/engine/network/drivers/bridge/ |
| Port yang dipublikasikan ke `127.0.0.1` tidak terjangkau dari mesin lain | perlu dicek di UG-B (AC-6.2.3) | — |
