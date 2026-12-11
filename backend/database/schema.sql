-- LeafItToMe Official MySQL 8.0 Schema (UTF-8mb4)
-- Tahap 3A: Autentikasi, Sesi Token, Profil Pengguna, dan Tabel Inti

CREATE DATABASE IF NOT EXISTS leafittome
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE leafittome;

CREATE TABLE IF NOT EXISTS pengguna (
  id_pengguna VARCHAR(64) NOT NULL,
  nama VARCHAR(120) NOT NULL,
  email VARCHAR(191) NOT NULL,
  active_email VARCHAR(191)
    GENERATED ALWAYS AS (IF(deleted_at IS NULL, email, NULL)) STORED,
  no_telepon VARCHAR(32) NULL,
  foto_profil TEXT NULL,
  foto_profil_public_id VARCHAR(255) NULL DEFAULT NULL,
  tutorial_completed_at DATETIME NULL DEFAULT NULL,
  password_hash VARCHAR(255) NOT NULL,
  role VARCHAR(32) NOT NULL DEFAULT 'user',
  created_at DATETIME NOT NULL,
  updated_at DATETIME NOT NULL,
  deleted_at DATETIME NULL DEFAULT NULL,
  PRIMARY KEY (id_pengguna),
  UNIQUE KEY uq_pengguna_active_email (active_email),
  KEY idx_pengguna_email (email),
  KEY idx_pengguna_deleted (deleted_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS user_sessions (
  id_session VARCHAR(64) NOT NULL,
  id_pengguna VARCHAR(64) NOT NULL,
  token_hash CHAR(64) NOT NULL,
  expires_at DATETIME NOT NULL,
  revoked_at DATETIME NULL DEFAULT NULL,
  created_at DATETIME NOT NULL,
  last_used_at DATETIME NULL DEFAULT NULL,
  PRIMARY KEY (id_session),
  UNIQUE KEY uq_user_sessions_token_hash (token_hash),
  KEY idx_user_sessions_pengguna (id_pengguna),
  KEY idx_user_sessions_expires (expires_at),
  CONSTRAINT fk_user_sessions_pengguna
    FOREIGN KEY (id_pengguna) REFERENCES pengguna (id_pengguna)
    ON DELETE CASCADE
    ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS login_attempts (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  identifier VARCHAR(191) NOT NULL,
  ip_address VARCHAR(64) NOT NULL,
  attempted_at DATETIME NOT NULL,
  PRIMARY KEY (id),
  KEY idx_login_attempts_lookup (identifier, ip_address, attempted_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS tanaman (
  id_tanaman VARCHAR(64) NOT NULL,
  id_pengguna VARCHAR(64) NOT NULL,
  nama_tanaman VARCHAR(120) NOT NULL,
  lokasi VARCHAR(120) NULL,
  tanggal_tanam DATE NULL,
  status VARCHAR(64) NOT NULL DEFAULT 'Sehat',
  last_inspection_at DATETIME NULL DEFAULT NULL,
  catatan TEXT NULL,
  image_path TEXT NULL,
  status_sinkronisasi VARCHAR(20) NOT NULL DEFAULT 'synced',
  created_at DATETIME NOT NULL,
  updated_at DATETIME NULL DEFAULT NULL,
  deleted_at DATETIME NULL DEFAULT NULL,
  PRIMARY KEY (id_tanaman),
  KEY idx_tanaman_pengguna (id_pengguna),
  KEY idx_tanaman_sync_cursor (id_pengguna, updated_at, id_tanaman),
  CONSTRAINT fk_tanaman_pengguna
    FOREIGN KEY (id_pengguna) REFERENCES pengguna (id_pengguna)
    ON DELETE CASCADE
    ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS penyakit (
  id_penyakit VARCHAR(64) NOT NULL,
  label_code VARCHAR(64) NOT NULL,
  nama_penyakit VARCHAR(120) NOT NULL,
  nama_latin VARCHAR(120) NULL,
  deskripsi TEXT NULL,
  kategori VARCHAR(64) NULL,
  tingkat_risiko VARCHAR(32) NOT NULL DEFAULT 'sedang',
  PRIMARY KEY (id_penyakit),
  UNIQUE KEY uq_penyakit_label_code (label_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS riwayat_pemindaian (
  id_riwayat VARCHAR(64) NOT NULL,
  id_pengguna VARCHAR(64) NULL,
  id_tanaman VARCHAR(64) NULL,
  id_penyakit VARCHAR(64) NOT NULL,
  disease_label VARCHAR(120) NULL,
  foto_daun TEXT NULL,
  cloud_image_url TEXT NULL,
  cloudinary_public_id VARCHAR(255) NULL DEFAULT NULL,
  pending_cloudinary_public_id VARCHAR(255) NULL DEFAULT NULL,
  cloudinary_signature_expires_at DATETIME NULL DEFAULT NULL,
  confidence_score DECIMAL(5,4) NOT NULL,
  tanggal_pemeriksaan DATETIME NOT NULL,
  catatan TEXT NULL,
  status_sinkronisasi VARCHAR(20) NOT NULL DEFAULT 'synced',
  synced_at DATETIME NULL DEFAULT NULL,
  created_at DATETIME NOT NULL,
  updated_at DATETIME NULL DEFAULT NULL,
  deleted_at DATETIME NULL DEFAULT NULL,
  PRIMARY KEY (id_riwayat),
  KEY idx_riwayat_pengguna (id_pengguna),
  KEY idx_riwayat_sync_cursor (id_pengguna, updated_at, id_riwayat),
  KEY idx_riwayat_tanaman (id_tanaman),
  KEY idx_riwayat_penyakit (id_penyakit),
  CONSTRAINT fk_riwayat_pengguna
    FOREIGN KEY (id_pengguna) REFERENCES pengguna (id_pengguna)
    ON DELETE CASCADE
    ON UPDATE CASCADE,
  CONSTRAINT fk_riwayat_tanaman
    FOREIGN KEY (id_tanaman) REFERENCES tanaman (id_tanaman)
    ON DELETE SET NULL
    ON UPDATE CASCADE,
  CONSTRAINT fk_riwayat_penyakit
    FOREIGN KEY (id_penyakit) REFERENCES penyakit (id_penyakit)
    ON DELETE RESTRICT
    ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO penyakit (id_penyakit, label_code, nama_penyakit, nama_latin, deskripsi, kategori, tingkat_risiko)
VALUES
  ('P001', 'Bacterial_Spot', 'Bacterial Spot', 'Xanthomonas spp.', 'Infeksi bakteri penyebab bercak gelap pada daun tomat.', 'Bakteri', 'tinggi'),
  ('P002', 'Late_Blight', 'Late Blight', 'Phytophthora infestans', 'Penyakit busuk daun akibat oomycete yang menyebar cepat.', 'Jamur/Oomycete', 'tinggi'),
  ('P003', 'Leaf_Mold', 'Leaf Mold', 'Passalora fulva', 'Kapang daun penyebab bercak kuning di permukaan atas dan beludru di bawah daun.', 'Jamur', 'sedang'),
  ('P004', 'TYLCV', 'Tomato Yellow Leaf Curl Virus (TYLCV)', 'Begomovirus', 'Virus penyebab daun menguning, menggulung ke atas, dan pertumbuhan kerdil.', 'Virus', 'tinggi'),
  ('P005', 'Healthy', 'Healthy', 'Solanum lycopersicum', 'Daun tomat dalam kondisi sehat tanpa gejala penyakit.', 'Sehat', 'rendah')
ON DUPLICATE KEY UPDATE
  nama_penyakit = VALUES(nama_penyakit),
  nama_latin = VALUES(nama_latin),
  kategori = VALUES(kategori),
  tingkat_risiko = VALUES(tingkat_risiko);
