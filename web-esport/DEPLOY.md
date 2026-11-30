# Panduan Deploy Web E-Sport (Arena Core)

Aplikasi ini dibungkus dalam satu container Docker (`Dockerfile` multi-stage) yang mem-build frontend Vue + Vite dan menyajikannya langsung dari backend Rust (Axum) beserta migrasi database otomatis saat startup.

---

## 1. Rapikan Git Sebelum Push ke GitHub

Saat ini folder `.git` berada di direktori induk (`/home/fitur/Documents`), posisi Git masih *detached HEAD*, dan folder `node_modules/` serta `dist/` masih tercatat di index Git.

Jalankan perintah berikut dari dalam `/home/fitur/Documents/web-esport`:

```bash
# 1. Arahkan kembali branch main ke commit terbaru
git checkout -B main

# 2. Hapus file build/dependencies dari tracking Git (tanpa menghapus file lokal)
git rm -r --cached node_modules dist esport_api/src/main.exe esport_api/src/main.pdb 2>/dev/null || true

# 3. Commit perubahan deploy readiness
git add .
git commit -m "chore: prepare production deployment and security hardening"
git push -u origin main
```

> **Catatan Struktur Repo GitHub:**  
> Karena root repo Git ada di folder induk (`Documents`), di GitHub proyek ini berada di subfolder `web-esport/`.  
> - Jika deploy ke **Render / Railway**, atur **Root Directory** pada pengaturan service menjadi `web-esport`.  
> - Atau jika ingin menggunakan **Render Blueprint (`render.yaml`)** otomatis, buat repository Git baru khusus di dalam folder `web-esport/`.

---

## 2. Opsi A — Deploy ke Render (PaaS)

1. Push kode ke GitHub.
2. Di dashboard Render:
   - **Menggunakan Blueprint (`render.yaml`)** *(jika `web-esport` adalah root repo)*: pilih **New + → Blueprint** dan pilih repo GitHub. Render otomatis membuat PostgreSQL (`web-esport-db`) dan web service Docker (`web-esport`).
   - **Menggunakan Web Service Manual** *(jika proyek berada di subfolder `web-esport/`)*:
     1. Buat database **Render PostgreSQL** (atau Neon / Supabase) dan salin *Internal/External Connection String*-nya.
     2. Buat **New + → Web Service**, hubungkan repo GitHub, isi **Root Directory** = `web-esport`, **Runtime** = `Docker`.
     3. Isi Environment Variables:
        - `DATABASE_URL` = `<connection string postgres>`
        - `DATABASE_MIGRATOR_URL` = `<connection string postgres>`
        - `JWT_SECRET` = `<64 karakter hex acak, minimal 32 byte>`
        - `DIST_DIR` = `/app/dist`
        - `RUST_LOG` = `info`
        - `BOOTSTRAP_ADMIN_USERNAME` = `admin_arena` *(opsional, untuk membuat admin pertama)*
        - `BOOTSTRAP_ADMIN_PASSWORD` = `<password kuat 12+ karakter>` *(hapus setelah deploy pertama berhasil)*
     4. Set **Health Check Path** = `/api/health`.

---

## 3. Opsi B — Deploy ke VPS (Docker Compose + Caddy HTTPS Otomatis)

1. Siapkan VPS (Ubuntu/Debian) dengan Docker & Docker Compose terpasang, arahkan DNS `A record` domain kamu ke IP publik VPS, dan buka port `80` serta `443` di firewall (`ufw allow 80,443/tcp && ufw allow 443/udp`).
2. Clone repository ke VPS dan masuk ke folder `web-esport`.
3. Buat file `.env` dari `.env.example`:
   ```bash
   cp .env.example .env
   ```
4. Buat secret acak untuk `POSTGRES_PASSWORD` dan `JWT_SECRET`:
   ```bash
   openssl rand -hex 32
   openssl rand -hex 32
   ```
   Isi `.env`:
   ```dotenv
   POSTGRES_USER=postgres
   POSTGRES_PASSWORD=<hasil_openssl_1>
   POSTGRES_DB=TOURNAMEN_ESPORT
   JWT_SECRET=<hasil_openssl_2>
   DOMAIN=domainkamu.com
   RUST_LOG=info
   ALLOWED_ORIGIN=https://domainkamu.com
   BOOTSTRAP_ADMIN_USERNAME=admin_arena
   BOOTSTRAP_ADMIN_PASSWORD=<password_admin_awal>
   ```
5. Jalankan stack produksi:
   ```bash
   docker compose -f docker-compose.prod.yml up -d --build
   ```
   Caddy akan otomatis mengurus sertifikat TLS/HTTPS Let's Encrypt untuk `DOMAIN`.
6. Verifikasi healthcheck:
   ```bash
   curl -i https://domainkamu.com/api/health
   ```
7. Setelah login sebagai admin berhasil, kosongkan `BOOTSTRAP_ADMIN_PASSWORD` di `.env`.

---

## 4. Backup Database di VPS

Untuk mem-backup database PostgreSQL dari container produksi:

```bash
docker exec esport_postgres pg_dump -U postgres -d TOURNAMEN_ESPORT -F c > backup_$(date +%F).dump
```
