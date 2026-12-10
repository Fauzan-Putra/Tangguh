# ADR-0005: Pengelolaan Rahasia

| Atribut | Nilai |
|---|---|
| Status | Accepted (9 Des 2026, freeze `prd-v1.0`) |
| Tanggal | 2026-11-20 |
| Pemilik | Role B |
| Terkait | BR-9, NFR-3.3, R-10, R-18, R-19, C-7 |

## Konteks

- Rahasia yang ada: password aplikasi dan admin PostgreSQL, kata sandi halaman statistik HAProxy, kunci privat sertifikat TLS self-signed.
- Repository akan berada di GitHub. Rahasia tidak boleh masuk repository, image, laporan, atau tangkapan layar.
- Compose memasang secret berbasis file sebagai bind mount, sehingga pemilik dan mode di dalam container mengikuti file di host.
- HAProxy tidak dapat membaca file rahasia saat runtime.
- Anggota grup `docker` setara root di host (C-7).

## Keputusan

1. Rahasia hanya berada di `/etc/tangguh/secrets/` dan `/etc/tangguh/tls/` (direktori 0750 `root:docker`), dibuat oleh Role B saat bootstrap.
2. Password database disalurkan sebagai Docker secret berbasis file ke `/run/secrets/`. Pemilik dan mode per file ditetapkan di [Service Contract A.8](../contracts/service-contract.md#a8-konvensi).
3. HAProxy menerima **hash** kata sandi statistik lewat `env_file`, bukan kata sandi.
4. Kunci privat TLS dibuat skrip di host, tidak pernah di repository; `.gitignore` memblokir `*.key` dan `*.pem`; gitleaks berjalan di CI pada setiap PR.
5. Jika rahasia sempat ter-push, rotasi segera; menghapus commit saja tidak cukup.

## Alternatif yang Dipertimbangkan

| Alternatif | Kelebihan | Kekurangan | Alasan ditolak |
|---|---|---|---|
| Variabel lingkungan biasa untuk semua | Sederhana | Tampil di `docker inspect` dan proses; mudah bocor | Hanya dipakai untuk hash HAProxy |
| `.env` di repository | Mudah dibagikan | Rahasia ikut ter-commit | Melanggar BR-9 |
| Vault atau SOPS | Terpusat dan terenkripsi | Komponen tambahan di luar scope | Berlebihan untuk satu VM praktikum |
| Docker Swarm secrets | Pemilik dan mode dapat diatur | Butuh Swarm | Di luar scope |

## Konsekuensi

- **Positif:** repository bersih dari rahasia; skema izin per file eksplisit dan dapat diuji (AC-4.2.4).
- **Negatif / trade-off:** `db_password` berizin 0444 di dalam direktori 0750 karena dua UID berbeda (33 dan 999) perlu membacanya; hash HAProxy tetap tampil di `docker inspect`.
- **Tindak lanjut:** Role B menyiapkan skrip pembuat file; Role C memverifikasi keterbacaan di UG-C.

## Verifikasi

| Klaim | Status | Sumber |
|---|---|---|
| Secret berbasis file di Compose non-Swarm muncul di container dengan kepemilikan dari host sehingga user non-root dapat gagal membaca | verified (sumber pihak ketiga) | https://stackoverflow.com/questions/78766147/how-to-use-docker-compose-secrets-with-a-non-root-user-when-a-file-is-required ; perlu dicek di UG-C pada versi Compose yang dipasang |
| Image PostgreSQL resmi mendukung `POSTGRES_PASSWORD_FILE` dan menjalankan skrip di `/docker-entrypoint-initdb.d/` hanya saat data kosong | prior knowledge, unverified | https://hub.docker.com/_/postgres |
| HAProxy memperluas `"${VAR}"` dari lingkungan pada konfigurasi | perlu dicek di UG-A | https://docs.haproxy.org/ |
