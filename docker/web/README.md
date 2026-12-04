# docker/web/

Pemilik: **Role C**. Dockerfile image `tangguh-web` (Apache + PHP varian Debian, ekstensi PDO PostgreSQL). Image tidak berisi konten situs; konten datang dari volume `web_content`.

Spesifikasi: [Service Contract A.5](../../docs/contracts/service-contract.md#a5-backend-web-dan-aplikasi-role-c). Tugas: WB-C1. Gate: UG-C (AC-5.1.6).

Pemeriksaan: `hadolint docker/web/Dockerfile`. Tag image bukan `latest`; basis image dari `PHP_APACHE_IMAGE` di `compose/versions.env`.

## Cara Build

Jalankan dari akar repository agar konfigurasi di `configs/data-web/apache/` ikut terbaca sebagai build context (`docker/web/Dockerfile.dockerignore` membatasi context sehingga `app/` tidak ikut masuk image):

```bash
docker build \
  --build-arg PHP_APACHE_IMAGE="$PHP_APACHE_IMAGE" \
  -f docker/web/Dockerfile \
  -t tangguh-web:0.1.0 \
  .
```

Konfigurasi yang disalin ke image:

- [tangguh.conf](../../configs/data-web/apache/tangguh.conf) — docroot `/var/www/lab`, header `X-Backend` dari `BACKEND_NAME`, log akses dengan `X-Forwarded-For` ke stdout/stderr, serta `/health` statis.
- [opcache.ini](../../configs/data-web/apache/opcache.ini) — `opcache.validate_timestamps=1` dan `opcache.revalidate_freq=2` sesuai [architecture.md §3.2](../../docs/architecture.md#32-parameter-operasional).
