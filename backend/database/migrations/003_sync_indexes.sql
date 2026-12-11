-- Migration 003: Stage 3C Incremental Sync Indexes
-- Additive, non-destructive composite indexes for cursor-based pull queries.

SET @idx_plt := (
  SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tanaman' AND INDEX_NAME = 'idx_tanaman_sync_cursor'
);
SET @sql_plt := IF(
  @idx_plt = 0,
  'ALTER TABLE tanaman ADD KEY idx_tanaman_sync_cursor (id_pengguna, updated_at, id_tanaman)',
  'SELECT 1'
);
PREPARE p_plt FROM @sql_plt; EXECUTE p_plt; DEALLOCATE PREPARE p_plt;

SET @idx_scn := (
  SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'riwayat_pemindaian' AND INDEX_NAME = 'idx_riwayat_sync_cursor'
);
SET @sql_scn := IF(
  @idx_scn = 0,
  'ALTER TABLE riwayat_pemindaian ADD KEY idx_riwayat_sync_cursor (id_pengguna, updated_at, id_riwayat)',
  'SELECT 1'
);
PREPARE p_scn FROM @sql_scn; EXECUTE p_scn; DEALLOCATE PREPARE p_scn;
