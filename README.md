# PBL_Kelompok1_LeafItToMe

Aplikasi deteksi penyakit daun tanaman tomat berbasis **Flutter** dan **Machine Learning**.

---

## Unduh Aplikasi Android (APK Release)

- **Versi Terbaru**: `v1.0.0` (Android 7.0+ / API 24+)
- **Ukuran File**: `94.6 MB` (`99,201,173` bytes)
- **SHA-256**: `7A25D2FE1ADE78DF5D3F27EC33C8CB8EC4664D57CAE43CF0F387DFAD8CB2B3E0`

👉 **[Unduh LeafItToMe-v1.0.0.apk (Direct Download)](https://github.com/Indhirayc/PBL_Kelompok1_LeafItToMe/releases/download/v1.0.0/LeafItToMe-v1.0.0.apk)**

📦 **[Halaman GitHub Releases](https://github.com/Indhirayc/PBL_Kelompok1_LeafItToMe/releases/tag/v1.0.0)**

### Cara Instalasi di Android
1. Unduh file **`LeafItToMe-v1.0.0.apk`** melalui tautan di atas.
2. Buka file APK pada perangkat Android Anda.
3. Jika diminta, izinkan instalasi dari sumber tidak dikenal (*Install unknown apps*).
4. Selesaikan instalasi dan buka aplikasi **LeafItToMe**.

---

## Strategi Foto Hybrid (Opsi C)

Tampilan foto riwayat pemindaian memakai strategi hybrid agar offline-tetap-jalan
sekaligus aman saat ganti perangkat:

1. **Lokal dulu** — foto berkas di memori HP / aset bundel ditampilkan langsung
   (instan, tetap tampil saat offline).
2. **Cloud kemudian** — bila berkas lokal hilang, foto ditarik dari URL cloud
   (Cloudinary) dalam versi **terkompresi** (`f_auto,q_auto,w_800`).
3. **Cache permanen** — hasil unduhan disimpan di penyimpanan aplikasi
   (`leaf_photo_cache`) sehingga pembukaan berikutnya instan dan hemat memori.
4. **HP baru** — riwayat scan otomatis dipulihkan dari Firestore saat data
   lokal kosong (`ScanRepository.restoreFromCloud`), lalu foto ditarik dari
   cloud oleh cache hybrid.

Implementasi: [photo_cache_service.dart](mobile_app/lib/core/services/photo_cache_service.dart),
[scanned_leaf_image.dart](mobile_app/lib/features/history/widgets/scanned_leaf_image.dart).
