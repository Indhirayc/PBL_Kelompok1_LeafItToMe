-- ---------------------------------------------------------------------------
-- LeafItToMe — Skema MySQL v2
-- Menggabungkan skema dari backend clean (PDO) dan backend legacy.
--
-- Import sekali:
--   mysql -u root -p < database/schema.sql
-- atau lewat phpMyAdmin -> Import.
-- ---------------------------------------------------------------------------

CREATE DATABASE IF NOT EXISTS leafittome
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE leafittome;

SET NAMES utf8mb4;

-- ---------------------------------------------------------------------------
-- Pengguna
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS pengguna (
  id_pengguna  VARCHAR(64)  NOT NULL,
  nama_lengkap VARCHAR(150) NOT NULL,
  email        VARCHAR(190) NOT NULL,
  password     VARCHAR(255) NULL,
  created_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_pengguna),
  UNIQUE KEY uq_pengguna_email (email)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------------
-- Tanaman milik pengguna
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS tanaman (
  id_tanaman          VARCHAR(64)  NOT NULL,
  id_pengguna         VARCHAR(64)  NOT NULL,
  nama_tanaman        VARCHAR(150) NOT NULL,
  lokasi              VARCHAR(190) NULL,
  tanggal_tanam       DATE         NULL,
  status_sinkronisasi VARCHAR(20)  NOT NULL DEFAULT 'pending',
  created_at          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_tanaman),
  KEY idx_tanaman_pengguna (id_pengguna),
  CONSTRAINT fk_tanaman_pengguna
    FOREIGN KEY (id_pengguna) REFERENCES pengguna (id_pengguna)
    ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------------
-- Master penyakit
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS penyakit (
  id_penyakit    VARCHAR(64)  NOT NULL,
  label_code     VARCHAR(150) NULL,
  nama_penyakit  VARCHAR(150) NOT NULL,
  nama_latin     VARCHAR(190) NULL,
  deskripsi      TEXT         NULL,
  kategori       VARCHAR(100) NULL,
  tingkat_risiko VARCHAR(30)  NULL,
  PRIMARY KEY (id_penyakit),
  UNIQUE KEY uq_penyakit_label (label_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------------
-- Riwayat pemindaian
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS riwayat_pemindaian (
  id_riwayat          VARCHAR(64)   NOT NULL,
  id_tanaman          VARCHAR(64)   NOT NULL,
  id_penyakit         VARCHAR(64)   NOT NULL,
  foto_daun           VARCHAR(500)  NULL,
  cloud_image_url     VARCHAR(500)  NULL,
  cloud_public_id     VARCHAR(255)  NULL,
  confidence_score    DECIMAL(5,4)  NOT NULL DEFAULT 0,
  tanggal_pemeriksaan DATETIME      NOT NULL,
  catatan             TEXT          NULL,
  status_sinkronisasi VARCHAR(20)   NOT NULL DEFAULT 'pending',
  synced_at           DATETIME      NULL,
  created_at          DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_riwayat),
  KEY idx_riwayat_tanaman (id_tanaman),
  KEY idx_riwayat_penyakit (id_penyakit),
  KEY idx_riwayat_tanggal (tanggal_pemeriksaan),
  CONSTRAINT fk_riwayat_tanaman
    FOREIGN KEY (id_tanaman) REFERENCES tanaman (id_tanaman)
    ON DELETE CASCADE,
  CONSTRAINT fk_riwayat_penyakit
    FOREIGN KEY (id_penyakit) REFERENCES penyakit (id_penyakit)
    ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------------
-- Seed penyakit yang dipakai model ML
-- ---------------------------------------------------------------------------
INSERT INTO penyakit
  (id_penyakit, label_code, nama_penyakit, nama_latin, deskripsi, kategori, tingkat_risiko)
VALUES
  ('P001', 'Bacterial_Spot', 'Bacterial Spot (Bercak Bakteri)', 'Xanthomonas spp.',
   'Bercak kecil berair pada daun yang berkembang menjadi cokelat kehitaman.',
   'Bakteri', 'tinggi'),
  ('P002', 'Late_Blight', 'Late Blight (Busuk Daun)', 'Phytophthora infestans',
   'Bercak basah kehijauan hingga cokelat gelap yang menyebar cepat.',
   'Jamur', 'tinggi'),
  ('P003', 'Leaf_Mold', 'Leaf Mold (Kapang Daun)', 'Passalora fulva',
   'Bercak kuning pucat di sisi atas daun dengan lapisan kapang di bawahnya.',
   'Jamur', 'sedang'),
  ('P004', 'TYLCV', 'Tomato Yellow Leaf Curl Virus', 'Begomovirus',
   'Daun menguning, menggulung ke atas, dan pertumbuhan tanaman terhambat.',
   'Virus', 'tinggi'),
  ('P005', 'Healthy', 'Daun Tomat Sehat', 'Solanum lycopersicum',
   'Daun hijau segar tanpa gejala penyakit.',
   'Sehat', 'rendah')
ON DUPLICATE KEY UPDATE
  nama_penyakit = VALUES(nama_penyakit),
  nama_latin = VALUES(nama_latin),
  deskripsi = VALUES(deskripsi),
  kategori = VALUES(kategori),
  tingkat_risiko = VALUES(tingkat_risiko);
