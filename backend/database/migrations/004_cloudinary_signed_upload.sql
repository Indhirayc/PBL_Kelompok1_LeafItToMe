-- Migration 004: Stage F2C.1 Cloudinary Signed Direct Upload Metadata
-- Additive, non-destructive columns on riwayat_pemindaian. Preserves foto_daun and cloud_image_url.

SET @c_pub := (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND COLUMN_NAME = 'cloudinary_public_id'
);
SET @s_pub := IF(
  @c_pub = 0,
  'ALTER TABLE riwayat_pemindaian ADD COLUMN cloudinary_public_id VARCHAR(255) NULL DEFAULT NULL AFTER cloud_image_url',
  'SELECT 1'
);
PREPARE p_pub FROM @s_pub; EXECUTE p_pub; DEALLOCATE PREPARE p_pub;

SET @c_pend := (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND COLUMN_NAME = 'pending_cloudinary_public_id'
);
SET @s_pend := IF(
  @c_pend = 0,
  'ALTER TABLE riwayat_pemindaian ADD COLUMN pending_cloudinary_public_id VARCHAR(255) NULL DEFAULT NULL AFTER cloudinary_public_id',
  'SELECT 1'
);
PREPARE p_pend FROM @s_pend; EXECUTE p_pend; DEALLOCATE PREPARE p_pend;

SET @c_exp := (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND COLUMN_NAME = 'cloudinary_signature_expires_at'
);
SET @s_exp := IF(
  @c_exp = 0,
  'ALTER TABLE riwayat_pemindaian ADD COLUMN cloudinary_signature_expires_at DATETIME NULL DEFAULT NULL AFTER pending_cloudinary_public_id',
  'SELECT 1'
);
PREPARE p_exp FROM @s_exp; EXECUTE p_exp; DEALLOCATE PREPARE p_exp;
