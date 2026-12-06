-- Migration 002: Stage 3B Plant, Scan, Disease Seed, and Private Photo Metadata
-- Compatible with MySQL 8.0+ (idempotent via information_schema checks).

-- 1. Extend tanaman with status, last_inspection_at, catatan, image_path
SET @c1 := (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tanaman' AND COLUMN_NAME = 'status');
SET @s1 := IF(@c1 = 0, "ALTER TABLE tanaman ADD COLUMN status VARCHAR(64) NOT NULL DEFAULT 'Sehat' AFTER tanggal_tanam", 'SELECT 1');
PREPARE p1 FROM @s1; EXECUTE p1; DEALLOCATE PREPARE p1;

SET @c2 := (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tanaman' AND COLUMN_NAME = 'last_inspection_at');
SET @s2 := IF(@c2 = 0, 'ALTER TABLE tanaman ADD COLUMN last_inspection_at DATETIME NULL DEFAULT NULL AFTER status', 'SELECT 1');
PREPARE p2 FROM @s2; EXECUTE p2; DEALLOCATE PREPARE p2;

SET @c3 := (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tanaman' AND COLUMN_NAME = 'catatan');
SET @s3 := IF(@c3 = 0, 'ALTER TABLE tanaman ADD COLUMN catatan TEXT NULL AFTER last_inspection_at', 'SELECT 1');
PREPARE p3 FROM @s3; EXECUTE p3; DEALLOCATE PREPARE p3;

SET @c4 := (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tanaman' AND COLUMN_NAME = 'image_path');
SET @s4 := IF(@c4 = 0, 'ALTER TABLE tanaman ADD COLUMN image_path TEXT NULL AFTER catatan', 'SELECT 1');
PREPARE p4 FROM @s4; EXECUTE p4; DEALLOCATE PREPARE p4;

-- 2. Extend riwayat_pemindaian with id_pengguna, disease_label, and nullable id_tanaman
SET @c5 := (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND COLUMN_NAME = 'id_pengguna');
SET @s5 := IF(@c5 = 0, 'ALTER TABLE riwayat_pemindaian ADD COLUMN id_pengguna VARCHAR(64) NULL AFTER id_riwayat', 'SELECT 1');
PREPARE p5 FROM @s5; EXECUTE p5; DEALLOCATE PREPARE p5;

SET @c6 := (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND COLUMN_NAME = 'disease_label');
SET @s6 := IF(@c6 = 0, 'ALTER TABLE riwayat_pemindaian ADD COLUMN disease_label VARCHAR(120) NULL AFTER id_penyakit', 'SELECT 1');
PREPARE p6 FROM @s6; EXECUTE p6; DEALLOCATE PREPARE p6;

ALTER TABLE riwayat_pemindaian
  MODIFY COLUMN id_tanaman VARCHAR(64) NULL;

-- Recreate FK on id_tanaman with ON DELETE SET NULL
SET @fk_tan := (
  SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
  WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND CONSTRAINT_NAME = 'fk_riwayat_tanaman'
);
SET @drop_fk_tan := IF(@fk_tan > 0, 'ALTER TABLE riwayat_pemindaian DROP FOREIGN KEY fk_riwayat_tanaman', 'SELECT 1');
PREPARE p_drop_fk_tan FROM @drop_fk_tan; EXECUTE p_drop_fk_tan; DEALLOCATE PREPARE p_drop_fk_tan;

ALTER TABLE riwayat_pemindaian
  ADD CONSTRAINT fk_riwayat_tanaman
    FOREIGN KEY (id_tanaman) REFERENCES tanaman (id_tanaman)
    ON DELETE SET NULL
    ON UPDATE CASCADE;

-- Index & FK for id_pengguna on riwayat_pemindaian
SET @idx_exists := (
  SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND INDEX_NAME = 'idx_riwayat_pengguna'
);
SET @sql_idx := IF(@idx_exists = 0, 'ALTER TABLE riwayat_pemindaian ADD KEY idx_riwayat_pengguna (id_pengguna)', 'SELECT 1');
PREPARE stmt_idx FROM @sql_idx; EXECUTE stmt_idx; DEALLOCATE PREPARE stmt_idx;

SET @fk_exists := (
  SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
  WHERE CONSTRAINT_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND CONSTRAINT_NAME = 'fk_riwayat_pengguna'
);
SET @sql_fk := IF(
  @fk_exists = 0,
  'ALTER TABLE riwayat_pemindaian ADD CONSTRAINT fk_riwayat_pengguna FOREIGN KEY (id_pengguna) REFERENCES pengguna (id_pengguna) ON DELETE CASCADE ON UPDATE CASCADE',
  'SELECT 1'
);
PREPARE stmt_fk FROM @sql_fk; EXECUTE stmt_fk; DEALLOCATE PREPARE stmt_fk;

-- 3. Seed 5 official tomato leaf classes matching DiseaseLabelMapper (P001-P005)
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
