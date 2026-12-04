# compose/

Definisi stack Docker Compose. Satu stack (project) per role.

| Path | Pemilik | Project | Isi |
|---|---|---|---|
| `versions.env` | Role B | — | Pin versi image: `BIND9_IMAGE`, `HAPROXY_IMAGE`, `POSTGRES_IMAGE`, `PHP_APACHE_IMAGE` (referensi lengkap dengan tag; tanpa `latest`). Dibuat di M0 |
| `network/compose.yaml` | Role A | `tangguh-network` | `dns`, `haproxy` |
| `network/compose.tls.yaml` | Role A | `tangguh-network` | Override HTTPS (F-2.7): port 443, sertifikat |
| `network/site.env` | Role A | — | `SRV_IP`, `SUBNET`, `CLIENT_IP` (salinan A.1), dipakai dengan `--env-file` |
| `stubs/compose.stub.yaml` | Role A | `tangguh-stubs` | `backend1`, `backend2` dummy, tanpa port host |
| `data-web/compose.yaml` | Role C | `tangguh-data-web` | `db`, `backend1`, `backend2` (kontrak final) |
| `data-web/compose.dev.yaml` | Role C | `tangguh-data-web` | Override M1 sampai IG-2: nama `-dev`, tanpa `tangguh_front` |
| `data-web/compose.bind.yaml` | Role C | `tangguh-data-web` | Override M1: konten dari `./app` |

Aturan:
- Selalu sebut project: `docker compose -p <project> -f ... up -d`.
- Tulis `name:` eksplisit pada jaringan dan volume bernama; `tangguh_front`, `tangguh_data`, dan `pgdata` bersifat `external: true`.
- Nama kontrak hanya dipakai satu pemakai pada satu waktu ([Service Contract A.9](../docs/contracts/service-contract.md#a9-namespace-dan-mode-pengembangan)).
- Semua container: `restart: unless-stopped`, log `json-file` (`max-size 10m`, `max-file 3`), tanpa `privileged`, tanpa `docker.sock`, tanpa tag `latest`.
- Validasi sebelum PR: `docker compose --env-file compose/versions.env -f <file> config -q`.
