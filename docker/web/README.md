# docker/web/

Pemilik: **Role C**. Dockerfile image `tangguh-web` (Apache + PHP varian Debian, ekstensi PDO PostgreSQL). Image tidak berisi konten situs; konten datang dari volume `web_content`.

Spesifikasi: [Service Contract A.5](../../docs/contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c). Tugas: WB-C1. Gate: UG-C (AC-5.1.6).

Pemeriksaan: `hadolint docker/web/Dockerfile`. Tag image bukan `latest`; basis image dari `PHP_APACHE_IMAGE` di `compose/versions.env`.
