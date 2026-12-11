# Panduan Konfigurasi & Deployment Produksi LeafItToMe

> Dokumen ini merupakan panduan konfigurasi sebelum deployment produksi. Jangan menyertakan credential asli ke repositori Git.

## 1. Environment Variables Wajib (`backend/.env`)
Salin `backend/.env.example` menjadi `backend/.env` di server produksi dan isi seluruh nilai dari secret vault:
- `APP_ENV=production`, `APP_DEBUG=false`, `APP_URL=https://<domain-api-produksi>`
- `CORS_ALLOWED_ORIGIN=https://<domain-client-produksi>` (jangan gunakan `*` di produksi)
- `APP_TOKEN_TTL_SECONDS=604800`, `APP_TOKEN_PEPPER=<random-secret-min-32-chars>`
- `DB_HOST`, `DB_PORT`, `DB_NAME=leafittome`, `DB_USER=leafittome_app`, `DB_PASS=<strong-password>`
- `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, `CLOUDINARY_API_SECRET`, `CLOUDINARY_UPLOAD_FOLDER=leafittome/scans`

## 2. Persiapan PHP Runtime & Extensions
- PHP **8.3+** dengan ekstensi wajib: `pdo_mysql`, `curl`, `openssl`, `fileinfo`, `json`, `mbstring` (opsional `gd` untuk validasi/pemrosesan gambar).
- Pastikan `display_errors=Off` dan `expose_php=Off` pada `php.ini` produksi (`backend/public/index.php` juga memaksa `display_errors=0` saat `APP_ENV=production`).

## 3. Persiapan MySQL
- Gunakan database terpisah untuk produksi (`leafittome`), **jangan** menggunakan `leafittome_test`.
- Terapkan schema & migrasi secara berurutan (`backend/database/schema.sql` atau `migrations/001`–`004`).
- Gunakan prinsip **least privilege**:
  - Akun aplikasi (`leafittome_app`): hanya `SELECT, INSERT, UPDATE, DELETE` pada tabel aplikasi (tanpa `DROP`/`ALTER`/`GRANT`).
  - Akun backup terpisah (`leafittome_backup`): hanya `SELECT, LOCK TABLES, SHOW VIEW, TRIGGER` untuk `mysqldump`.

## 4. Konfigurasi HTTPS & Web Server
- Arahkan DocumentRoot web server **hanya** ke `backend/public/` (agar `backend/.env`, `backend/storage/`, dan `backend/scripts/` berada di luar webroot).
- Aktifkan TLS/HTTPS (reverse proxy Nginx/Apache + sertifikat TLS valid). `index.php` menolak request non-HTTPS ketika `APP_ENV=production`.
- `backend/public/.htaccess` memblokir akses dotfile (`^\.`) dan menonaktifkan directory listing (`Options -Indexes`).

## 5. Konfigurasi CORS
- Set `CORS_ALLOWED_ORIGIN` ke origin aplikasi produksi yang sah. Wildcard `*` diabaikan pada mode `production`.

## 6. Konfigurasi Cloudinary
- Gunakan akun Cloudinary produksi dengan **Private Delivery (`type=private`)** sebagai default.
- `CLOUDINARY_API_SECRET` hanya disimpan di `backend/.env`, tidak pernah dikirim ke Flutter atau log.
- Signed download URL ber-TTL 300 detik dihasilkan on-demand oleh `GET /api/scans/{id}/image-url` dan tidak disimpan ke database.

## 7. Storage Permissions
- Direktori `backend/storage/uploads/scans/`, `backend/storage/logs/`, dan `backend/storage/backups/` harus berada di luar webroot dengan permission `0750` dimiliki oleh user runtime PHP.

## 8. Konfigurasi Backup
- Jalankan backup konsisten MySQL + `storage/uploads/scans/` sesuai [BACKUP_AND_RECOVERY.md](file:///d:/POLINEMA/Semester5/PBL3/PBL_Kelompok1_LeafItToMe/backend/docs/BACKUP_AND_RECOVERY.md) di luar webroot.
- Simpan salinan terenkripsi off-site sebelum migrasi data.

## 9. Deployment Checklist
1. Verifikasi `.env` produksi terpasang di luar Git (`git check-ignore`).
2. Jalankan migrasi SQL & verifikasi `php -l` seluruh file PHP.
3. Verifikasi `https://<domain-api>/api` merespons JSON dan HTTP biasa ditolak.
4. Build Flutter release dengan `--dart-define=API_BASE_URL=https://<domain-api>/api` (build release menolak `http://`).
5. Uji login, scan baru (`type=private`), `GET /api/scans/{id}/image-url`, dan `GET /api/sync/pull` pada akun uji non-produksi.

## 10. Rollback Checklist
1. Kembalikan rilis backend/APK ke tag stabil sebelumnya jika terjadi regresi.
2. Jika terjadi kerusakan data saat migrasi, pulihkan direktori foto dan impor SQL backup sesuai urutan pada `BACKUP_AND_RECOVERY.md` menggunakan database staging verifikasi terlebih dahulu.
3. Pertahankan audit log migrasi & asset sumber hingga periode observasi selesai.
