# Prosedur Backup, Recovery, dan Retensi LeafItToMe

## 1. Prinsip Konsistensi Snapshot
- Backup **database MySQL** dan **direktori foto PHP (`backend/storage/uploads/scans/`)** harus diambil pada jendela waktu yang konsisten (snapshot berpasangan), sebelum operasi migrasi atau cleanup dijalankan.
- Seluruh file backup dan manifest wajib disimpan **di luar webroot** (`backend/storage/backups/`, diabaikan oleh Git).
- File `.env` mentah **tidak pernah** disimpan di dalam direktori backup; konfigurasi & secret dipulihkan melalui secret manager / vault terenkripsi secara terpisah.

## 2. Verifikasi Checksum Sebelum Restore
1. Periksa manifest JSON (`manifest_<backup_id>.json`).
2. Verifikasi SHA-256 file SQL backup:
   - Linux/macOS: `sha256sum <file.sql>`
   - Windows PowerShell: `Get-FileHash <file.sql> -Algorithm SHA256`
3. Cocokkan hasil hash dengan field `sha256` pada manifest. Jika tidak cocok, **hentikan restore**.
4. Cocokkan setiap file foto di `photos_<timestamp>/` terhadap daftar `photo_files[].sha256` di manifest.

## 3. Urutan Recovery (Database & Foto PHP)
1. **Siapkan Konfigurasi & Secret**: Pulihkan `backend/.env` dari password manager / secret vault resmi (jangan dari repo Git).
2. **Pulihkan Direktori Foto PHP Terlebih Dahulu**:
   - Salin isi `photos_<timestamp>/` ke `backend/storage/uploads/scans/` dengan mempertahankan struktur subdirektori `<user_id>/<filename>`.
   - Pastikan permission direktori aman (`0750`) dan tidak ada symlink keluar storage.
3. **Pulihkan Database MySQL ke Target Terisolasi / Staging Terlebih Dahulu**:
   - Uji impor SQL ke database restore baru terlebih dahulu, lalu verifikasi jumlah baris `pengguna`, `tanaman`, `riwayat_pemindaian`.
   - Setelah terverifikasi, impor ke database target menggunakan `mysql --defaults-extra-file=<temp_cnf> <db_name> < <file.sql>`.
4. **Verifikasi Konsistensi Metadata ↔ File Foto**:
   - Jalankan dry-run `php backend/scripts/migrate_legacy_photos_to_private.php --dry-run` untuk memastikan seluruh record `php_local` terbaca `READY` (bukan `BLOCKED` akibat file hilang) dan record `private` terbaca `ALREADY_PRIVATE`.

## 4. Penanganan Kegagalan Restore
- Jika impor SQL gagal di tengah jalan: `DROP` atau reset database restore sementara tersebut, periksa error log MySQL, verifikasi ulang checksum SQL, dan ulangi dari snapshot yang tervalidasi.
- Jangan menimpa database produksi langsung sebelum restore teruji pada database sementara.

## 5. Kebijakan Retensi Backup
- **Daily backup**: simpan **7** snapshot harian terakhir (sebelum/sesudah aktivitas harian atau batch migrasi).
- **Weekly backup**: simpan **4** snapshot mingguan terakhir.
- **Monthly backup**: simpan **3** snapshot bulanan terakhir.
- **Aturan keamanan**: Penghapusan otomatis **dinonaktifkan** secara default; evaluasi pemangkasan hanya dijalankan melalui `evaluateRetentionDryRun()`.
- **Kapasitas & Risiko**: Ukuran backup bertumbuh linear terhadap jumlah scan `php_local` (~100 KB–5 MB per foto). Jika ruang disk menipis, arsipkan backup bulanan ke object storage terenkripsi sebelum memangkas salinan lokal.
