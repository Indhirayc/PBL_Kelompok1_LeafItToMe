-- Migration 006: Interactive Tutorial Completion Timestamp on pengguna
-- Additive, non-destructive column. Existing users default to NULL (not completed).

SET @c_tut := (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pengguna' AND COLUMN_NAME = 'tutorial_completed_at'
);
SET @s_tut := IF(
  @c_tut = 0,
  'ALTER TABLE pengguna ADD COLUMN tutorial_completed_at DATETIME NULL DEFAULT NULL AFTER foto_profil_public_id',
  'SELECT 1'
);
PREPARE p_tut FROM @s_tut; EXECUTE p_tut; DEALLOCATE PREPARE p_tut;
