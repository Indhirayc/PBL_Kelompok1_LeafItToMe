-- Migration 005: Profile Photo Cloudinary Asset Reference
-- Additive, non-destructive column on pengguna. Preserves existing foto_profil values.

SET @c_prof_pub := (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pengguna' AND COLUMN_NAME = 'foto_profil_public_id'
);
SET @s_prof_pub := IF(
  @c_prof_pub = 0,
  'ALTER TABLE pengguna ADD COLUMN foto_profil_public_id VARCHAR(255) NULL DEFAULT NULL AFTER foto_profil',
  'SELECT 1'
);
PREPARE p_prof_pub FROM @s_prof_pub; EXECUTE p_prof_pub; DEALLOCATE PREPARE p_prof_pub;
