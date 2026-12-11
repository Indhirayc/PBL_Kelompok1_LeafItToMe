# Backend API LeafItToMe (PHP + MySQL)

Backend tunggal untuk aplikasi Flutter **LeafItToMe**. Folder ini adalah hasil
penggabungan dua backend sebelumnya:

- `backend/` — REST API clean (PDO, `public/index.php`, endpoint `/api/scans`).
- `Leafittome-backend/` — endpoint legacy (`register.php`, `login.php`,
  `save_scan.php`, `get_history.php`) + setup Docker.

Semua request sekarang masuk lewat **satu entry point**: `public/index.php`.
Endpoint lama tetap bisa dipakai (kompatibilitas), tetapi semuanya diarahkan ke
handler yang sama.

---

## 1. Struktur folder

```text
backend/
├── config/
│   ├── database.php        # koneksi PDO (env-based)
│   └── cloudinary.php      # helper upload/hapus gambar Cloudinary
├── database/
│   └── schema.sql          # skema MySQL + seed penyakit
├── public/
│   ├── index.php           # SATU-SATUNYA router + seluruh handler
│   ├── router.php          # router PHP built-in server
│   ├── .htaccess           # rewrite untuk Apache
│   └── uploads/scans/      # fallback gambar lokal (jika Cloudinary kosong)
├── Dockerfile
├── docker-compose.yml
├── .env.example
└── README.md
```

---

## 2. Menjalankan

### Opsi A — Docker Compose (disarankan)

```powershell
cd backend
Copy-Item .env.example .env   # lalu isi kredensial Cloudinary bila ada
docker compose up --build
```

Yang berjalan:

| Service | Port | Keterangan |
|---|---|---|
| `web` | `8081` | API PHP + Apache |
| `db` | `3306` | MySQL 8.0 (schema otomatis di-import) |
| `phpmyadmin` | `8083` | GUI database |

Cek: `http://localhost:8081/api/health`

### Opsi B — PHP built-in server (XAMPP)

```powershell
cd backend
C:\xampp\php\php.exe -S 0.0.0.0:8000 -t public public/router.php
```

Import database lebih dulu:

```powershell
mysql -u root -p < database/schema.sql
```

Cek: `http://localhost:8000/api/health`

### Menghubungkan aplikasi Flutter

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000/api
# Emulator Android:
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api
# Docker (port 8081):
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8081/api
```

---

## 3. Konfigurasi environment

| Variable | Default | Keterangan |
|---|---|---|
| `DB_HOST` | `127.0.0.1` | Di Docker Compose diisi `db` |
| `DB_PORT` | `3306` | |
| `DB_NAME` | `leafittome` | |
| `DB_USER` | `root` | |
| `DB_PASS` | *(kosong)* | Di Docker `rootpassword` |
| `CLOUDINARY_CLOUD_NAME` | *(kosong)* | Jika kosong → simpan lokal |
| `CLOUDINARY_UPLOAD_PRESET` | *(kosong)* | Mode unsigned |
| `CLOUDINARY_API_KEY` | *(kosong)* | Mode signed |
| `CLOUDINARY_API_SECRET` | *(kosong)* | Mode signed |
| `CLOUDINARY_FOLDER` | `leafittome/scans` | Folder di Cloudinary |

> Prioritas Cloudinary: **signed** (API key + secret) → **unsigned** (upload
> preset) → **lokal** (`public/uploads/scans`).

---

## 4. Endpoint

### Format baru (dipakai aplikasi Flutter)

| Method | Path | Fungsi |
|---|---|---|
| GET | `/`, `/api` | Cek API online |
| GET | `/api/health` | Cek server + database + mode storage gambar |
| POST | `/api/auth/register` | Registrasi pengguna |
| POST | `/api/auth/login` | Login pengguna |
| POST | `/api/scans` | Simpan/upsert hasil scan |
| GET | `/api/scans?id_pengguna=...` | Riwayat scan milik pengguna |
| POST | `/api/scans/{id}/image` | Upload foto daun (multipart, field `image`) |
| DELETE | `/api/scans/{id}` | Hapus scan + aset gambar |

### Alias legacy (tetap kompatibel)

| Method | Path | Setara dengan |
|---|---|---|
| POST | `/register.php` | `/api/auth/register` |
| POST | `/login.php` | `/api/auth/login` |
| POST | `/save_scan.php` | `/api/scans` (payload dikonversi otomatis) |
| GET | `/get_history.php?user_id=...` | `/api/scans?id_pengguna=...` |
| POST | `/scans`, `/scans/{id}/image` | Versi tanpa prefix `/api` |

### Contoh `POST /api/scans`

```json
{
  "id_riwayat": "scan-123",
  "id_pengguna": "user-001",
  "id_tanaman": "TMT-001",
  "nama_tanaman": "Tomat Pot Depan",
  "lokasi": "Teras depan",
  "nama_penyakit": "Late Blight",
  "confidence_score": 0.95,
  "tanggal_pemeriksaan": "2026-10-23T12:00:00",
  "catatan": "Bercak pada daun bagian bawah",
  "foto_daun": "scans/scan-123.jpg"
}
```

`upsert_scan` otomatis membuat baris `pengguna`, `tanaman`, dan `penyakit`
bila belum ada, dalam satu transaksi DB.

---

## 5. Alur penyimpanan gambar ke Cloudinary

### Gambaran singkat

```text
Flutter (DetectionResultPage)
   └─ simpan scan ke SQLite (status pending)
        └─ SyncManager (saat online)
             ├─ 1. POST /api/scans           -> data teks ke MySQL
             └─ 2. POST /api/scans/{id}/image (multipart foto)
                     └─ backend public/index.php
                          ├─ validasi file (JPG/PNG/WEBP, maks 5 MB)
                          ├─ cloudinary_upload_file()
                          │     └─ HTTPS POST api.cloudinary.com/.../image/upload
                          │           (signed / unsigned)
                          ├─ simpan secure_url + public_id ke MySQL
                          └─ balas JSON { cloud_image_url, storage }
```

### Langkah detail

1. **Aplikasi mobile menyimpan scan dulu secara lokal.** `ScanRepository`
   menulis ke SQLite (`scans`) dengan `sync_status = 'pending'`. Ini membuat
   hasil deteksi tetap aman walau offline.

2. **SyncManager mengirim data teks.** Saat koneksi tersedia,
   `POST /api/scans` mengirim payload `ScanRecordModel.toApiJson()`. Backend
   melakukan *upsert* pengguna → tanaman → penyakit → riwayat dalam satu
   transaksi, sehingga foreign key selalu valid.

3. **Aplikasi mengunggah foto.** `ScanApiSource.uploadScanImage()` mengirim
   file multipart ke `POST /api/scans/{id}/image` dengan field `image`.
   Backend memvalidasi:
   - status upload PHP (`UPLOAD_ERR_OK`),
   - ukuran ≤ 5 MB,
   - MIME asli lewat `finfo` (`image/jpeg`, `image/png`, `image/webp`).

4. **Backend meneruskan file ke Cloudinary.** `config/cloudinary.php`:
   - **Mode signed** (jika `CLOUDINARY_API_KEY` + `CLOUDINARY_API_SECRET` diisi):
     parameter `folder`, `public_id`, `timestamp` ditandatangani dengan
     `sha1(params_terurut + api_secret)`, lalu dikirim bersama `api_key`.
   - **Mode unsigned** (hanya `CLOUDINARY_UPLOAD_PRESET`): mengirim
     `upload_preset` + `folder`.
   - Endpoint Cloudinary:
     `https://api.cloudinary.com/v1_1/{cloud_name}/image/upload`.
   - `public_id` dibuat dari `id_riwayat` yang sudah disanitasi (`safe_id`).

5. **Backend menyimpan URL ke MySQL.** Setelah Cloudinary membalas,
   `secure_url` dan `public_id` disimpan ke
   `riwayat_pemindaian.cloud_image_url` dan `cloud_public_id`, status diubah
   menjadi `synced` + `synced_at`.

6. **Aplikasi menandai scan tersinkron.** Respons `cloud_image_url` dipakai
   untuk memperbarui SQLite (`markAsSynced`). Bila gagal, data tetap `pending`
   dan akan dicoba lagi pada batch sinkronisasi berikutnya.

7. **Saat scan dihapus.** `DELETE /api/scans/{id}` menghapus baris MySQL lalu
   (best effort, jika mode signed) memanggil endpoint Cloudinary
   `/image/destroy` dengan `public_id`, serta menghapus file lokal bila ada.

### Fallback tanpa Cloudinary

Bila `CLOUDINARY_CLOUD_NAME` kosong, backend menyimpan gambar di
`public/uploads/scans/{id}.{ext}` dan mengembalikan URL
`{scheme}://{host}/uploads/scans/{file}`. Aplikasi tidak perlu diubah karena
respons tetap berisi `cloud_image_url`.

### Catatan migrasi database lama

Schema terbaru menambahkan kolom `cloud_public_id`. Untuk database yang sudah
ada, jalankan:

```sql
ALTER TABLE riwayat_pemindaian
  ADD COLUMN cloud_public_id VARCHAR(255) NULL AFTER cloud_image_url;
```

Backend tetap berjalan walau kolom ini belum ada (penyimpanan URL tetap
berhasil), tetapi `public_id` tidak tersimpan sehingga gambar tidak otomatis
terhapus dari Cloudinary saat riwayat dihapus.

---

## 6. Catatan keamanan

- Ini API demo PBL. `id_pengguna` masih dipercaya dari aplikasi (belum ada token).
- Gunakan **signed upload** Cloudinary di produksi; jangan taruh API secret di
  aplikasi mobile.
- Jangan commit `.env`, kredensial database, atau kredensial Cloudinary.
- Untuk produksi: tambahkan autentikasi token, rate limit, HTTPS, dan jangan
  tampilkan detail error database ke klien.

---

## 7. Troubleshooting

### Kenapa `docker compose up` pertama kali membuat banyak container?

Satu file `docker-compose.yml` mendefinisikan **tiga service** (`db`, `web`,
`phpmyadmin`) yang memang sengaja dijalankan bersamaan. Pada run pertama
Compose juga:

1. Mengunduh image `mysql:8.0` dan `phpmyadmin`.
2. Membangun image `web` dari `Dockerfile` (install ekstensi PHP).
3. Membuat network dan volume `mysql_data`.
4. Menjalankan `database/schema.sql` **sekali** lewat
   `/docker-entrypoint-initdb.d` saat data MySQL masih kosong.
5. Menunggu healthcheck `db` sebelum menyalakan `web` (`depends_on`).

Run berikutnya hanya menyalakan container yang sudah ada, tidak mengulang
inisialisasi database.

### HP tidak bisa login/register ("Gagal terhubung ke server")

1. Cek API dari laptop: buka `http://<IP_LAPTOP>:8081/api/health` →
   harus `{"status":"ok","database":"connected"}`.
2. Pastikan aplikasi memakai **port 8081** dan akhiran `/api`:
   `flutter build apk --dart-define=API_BASE_URL=http://<IP_LAPTOP>:8081/api`.
3. Port **8080** jangan dipakai — di mesin ini port tersebut sudah ditempati
   phpMyAdmin dari proyek Docker lain (`docker-setup-phpmyadmin-1`).
4. HP dan laptop harus di Wi-Fi yang sama; izinkan port 8081 di Windows
   Firewall bila diminta.
5. Alternatif USB: `adb reverse tcp:8081 tcp:8081` lalu pakai
   `http://127.0.0.1:8081/api`.
