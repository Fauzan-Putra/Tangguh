# scripts/

Pemilik: **Role B**. `bootstrap-host.sh` mengotomatiskan [runbook bootstrap](../docs/runbooks/bootstrap-host.md): IP statis, Docker, paket NFS, jaringan Docker, volume `pgdata`, direktori dan file rahasia, pin image. Harus idempotent, tidak menulis rahasia ke layar atau repository, dan lulus `shellcheck`.

Tugas: WB-B1. AC: AC-6.1.1 sampai AC-6.1.3.
