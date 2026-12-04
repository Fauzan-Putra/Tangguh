# configs/

Konfigurasi final layanan, dipisah per role pemilik. Perubahan isi file di sini bukan change request selama tidak mengubah fitur, AC, NFR, atau Service Contract.

| Path | Pemilik | Isi |
|---|---|---|
| `network/bind/` | Role A | `named.conf` dan zona; di-mount ke `/etc/bind` ([A.2](../docs/contracts/service-contract.md#a2-dns-role-a)) |
| `network/haproxy/` | Role A | `haproxy.cfg`, halaman error 503 ([A.6](../docs/contracts/service-contract.md#a6-haproxy-role-a)) |
| `network/tls/` | Role A | `make-selfsigned-cert.sh`: membuat sertifikat dan kunci di `/etc/tangguh/tls` (kunci tidak pernah di repository) |
| `platform/` | Role B | `exports`, aturan UFW dan `DOCKER-USER`, drop-in systemd, `sshd` ([A.3](../docs/contracts/service-contract.md#a3-nfs-role-b-spesifikasi-role-c-pemakaian), [A.7](../docs/contracts/service-contract.md#a7-firewall-dan-port-yang-dipublikasikan-role-b)) |
| `data-web/postgres/` | Role C | `pg_hba.conf`, skrip init ([A.4](../docs/contracts/service-contract.md#a4-postgresql-role-c)) |
| `data-web/apache/` | Role C | Konfigurasi Apache untuk image `tangguh-web` ([A.5](../docs/contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c)) |

Jangan menaruh rahasia, kata sandi, atau kunci privat di sini. Rahasia hanya di `/etc/tangguh/` di VM ([A.8](../docs/contracts/service-contract.md#a8-konvensi)).
