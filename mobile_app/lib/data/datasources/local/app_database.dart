import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_schema.dart';
import '../../../core/utils/disease_label_mapper.dart';
import '../../models/guide_content_model.dart';
import '../../models/scan_record_model.dart';
import 'sync_queue_dao.dart';

class AppDatabase {
  static final AppDatabase instance = AppDatabase._init();

  AppDatabase._init() : _databaseFactory = null, _databasePath = null;

  AppDatabase.forTesting({
    required this._databaseFactory,
    required this._databasePath,
  });

  final DatabaseFactory? _databaseFactory;
  final String? _databasePath;
  Database? _database;

  late final SyncQueueDao syncQueueDao = SyncQueueDao(() => database);

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('leafittome.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final path = _databasePath ?? join(await getDatabasesPath(), filePath);
    final options = OpenDatabaseOptions(
      version: _kSchemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        if (!await _columnExists(db, 'plants', 'image_path')) {
          await db.execute('ALTER TABLE plants ADD COLUMN image_path TEXT');
        }
        await db.execute('''
          CREATE TABLE IF NOT EXISTS sync_queue (
            id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL DEFAULT 'user-local',
            entity_type TEXT NOT NULL,
            entity_id TEXT NOT NULL,
            operation TEXT NOT NULL,
            payload TEXT NOT NULL,
            created_at TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            last_error TEXT,
            UNIQUE (entity_type, entity_id, operation)
          )
        ''');
        await _ensureV9ColumnsAndIndexes(db);
        await _ensureRemindersTable(db);
      },
    );

    if (_databaseFactory != null) {
      return _databaseFactory.openDatabase(path, options: options);
    }

    return openDatabase(
      path,
      version: _kSchemaVersion,
      onConfigure: options.onConfigure,
      onCreate: options.onCreate,
      onUpgrade: options.onUpgrade,
      onOpen: options.onOpen,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    await _createSchema(db);
    await _seedGuides(db);
  }

  Future<void> _createSchema(DatabaseExecutor db) async {
    for (final sql in kLeafItToMeSchema) {
      await db.execute(sql);
    }
    await db.execute(
      'INSERT OR REPLACE INTO app_meta (key, value, updated_at) '
      'VALUES (?, ?, ?)',
      ['schema_version', '$_kSchemaVersion', _utcNow()],
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE scan_history RENAME TO scan_history_legacy',
      );
      await _createSchema(db);
      final legacyRows = await db.query('scan_history_legacy');
      for (final row in legacyRows) {
        final scannedAt = DateTime.parse(row['scanned_at'] as String)
            .toUtc()
            .toIso8601String();
        final isSynced = row['is_synced'] == 1;
        final scan = <String, Object?>{
          'id': row['id'],
          'user_id': row['user_id'],
          'plant_id': null,
          'disease_label': row['disease_name'],
          'confidence': row['confidence'],
          'local_image_path': row['local_image_path'],
          'cloud_image_url': row['cloud_image_url'],
          'notes': row['notes'],
          'scanned_at': scannedAt,
          'sync_status': isSynced ? 'synced' : 'pending',
        };
        await db.insert('scans', scan);
        if (!isSynced) {
          await db.insert('sync_queue', {
            'id': 'scan:${row['id']}:upsert',
            'entity_type': 'scan',
            'entity_id': row['id'],
            'operation': 'upsert',
            'payload': jsonEncode(scan),
            'created_at': _utcNow(),
          });
        }
      }
      await db.execute('DROP TABLE scan_history_legacy');
      await _seedGuides(db);
      return;
    }

    // Database versi 3 lama memakai schema Indonesia (pengguna, tanaman, ...).
    // Schema itu tidak kompatibel dengan v2, jadi tabel lamanya dibuang.
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final existing = tables.map((row) => row['name'] as String).toSet();
    if (existing.contains('pengguna')) {
      const legacyTables = <String>[
        'riwayat_pemindaian',
        'penanganan',
        'panduan_menanam',
        'rekomendasi_produk',
        'penyakit',
        'tanaman',
        'pengguna',
      ];
      for (final table in legacyTables) {
        await db.execute('DROP TABLE IF EXISTS $table');
      }
    }

    if (!existing.contains('plants')) {
      await _createSchema(db);
    } else {
      await db.execute(
        'INSERT OR REPLACE INTO app_meta (key, value, updated_at) '
        'VALUES (?, ?, ?)',
        ['schema_version', '$_kSchemaVersion', _utcNow()],
      );
    }

    // v5 -> v6: add ownership to plants from existing installations.
    if (!await _columnExists(db, 'plants', 'user_id')) {
      await db.execute(
        "ALTER TABLE plants ADD COLUMN user_id TEXT NOT NULL DEFAULT 'user-local'",
      );
    }
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_plants_user ON plants (user_id)',
    );

    if (!await _columnExists(db, 'plants', 'image_path')) {
      await db.execute('ALTER TABLE plants ADD COLUMN image_path TEXT');
    }

    // v4 -> v5: tambah video_url pada guides lalu seed video panduan.
    if (!await _columnExists(db, 'guides', 'video_url')) {
      await db.execute('ALTER TABLE guides ADD COLUMN video_url TEXT');
    }
    await _seedGuides(db);

    // v7 -> v8: tambah tabel reminders lokal tanpa menghapus data lama.
    await _ensureRemindersTable(db);

    // v8 -> v9: tambah kolom sync v9 (plants.sync_status, scans.created_at/updated_at/deleted_at, sync_queue.user_id).
    await _ensureV9ColumnsAndIndexes(db);
  }

  Future<void> _ensureV9ColumnsAndIndexes(DatabaseExecutor db) async {
    if (await _tableExists(db, 'plants')) {
      if (!await _columnExists(db, 'plants', 'sync_status')) {
        await db.execute(
          "ALTER TABLE plants ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending'",
        );
      }
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_plants_sync ON plants (sync_status)',
      );
    }

    if (await _tableExists(db, 'scans')) {
      if (!await _columnExists(db, 'scans', 'created_at')) {
        await db.execute('ALTER TABLE scans ADD COLUMN created_at TEXT');
      }
      if (!await _columnExists(db, 'scans', 'updated_at')) {
        await db.execute('ALTER TABLE scans ADD COLUMN updated_at TEXT');
      }
      if (!await _columnExists(db, 'scans', 'deleted_at')) {
        await db.execute('ALTER TABLE scans ADD COLUMN deleted_at TEXT');
      }
      await db.execute(
        'UPDATE scans SET created_at = COALESCE(created_at, scanned_at), updated_at = COALESCE(updated_at, scanned_at) WHERE created_at IS NULL OR updated_at IS NULL',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_scans_deleted ON scans (deleted_at)',
      );
    }

    if (await _tableExists(db, 'sync_queue')) {
      if (!await _columnExists(db, 'sync_queue', 'user_id')) {
        await db.execute(
          "ALTER TABLE sync_queue ADD COLUMN user_id TEXT NOT NULL DEFAULT '${SyncQueueDao.quarantinedUserId}'",
        );
        final rows = await db.query('sync_queue', columns: ['id', 'payload']);
        for (final row in rows) {
          final id = row['id'] as String?;
          final rawPayload = row['payload'] as String?;
          if (id == null) continue;
          var assigned = false;
          if (rawPayload != null && rawPayload.isNotEmpty) {
            try {
              final decoded = jsonDecode(rawPayload);
              if (decoded is Map<String, dynamic>) {
                final uid = decoded['user_id'];
                if (uid is String &&
                    uid.trim().isNotEmpty &&
                    uid.trim() != 'user-local' &&
                    uid.trim() != SyncQueueDao.quarantinedUserId) {
                  await db.update(
                    'sync_queue',
                    {'user_id': uid.trim()},
                    where: 'id = ?',
                    whereArgs: [id],
                  );
                  assigned = true;
                }
              }
            } catch (_) {}
          }
          if (!assigned) {
            await db.update(
              'sync_queue',
              {
                'user_id': SyncQueueDao.quarantinedUserId,
                'last_error': 'Antrean legacy menunggu verifikasi pemilik.',
              },
              where: 'id = ?',
              whereArgs: [id],
            );
          }
        }
      }
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sync_queue_user ON sync_queue (user_id, created_at)',
      );
    }
  }

  Future<bool> _tableExists(DatabaseExecutor db, String table) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    return rows.isNotEmpty;
  }

  Future<void> _ensureRemindersTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS reminders (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        plant_id TEXT,
        title TEXT NOT NULL,
        description TEXT,
        reminder_type TEXT NOT NULL,
        scheduled_at TEXT NOT NULL,
        repeat_type TEXT NOT NULL DEFAULT 'none',
        custom_interval_days INTEGER,
        is_active INTEGER NOT NULL DEFAULT 1,
        notification_id INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (plant_id) REFERENCES plants(id) ON DELETE SET NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_reminders_user ON reminders (user_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_reminders_active ON reminders (user_id, is_active)',
    );
  }

  Future<void> _seedGuides(DatabaseExecutor db) async {
    for (final guide in kLeafItToMeSeedGuides) {
      final guideId = guide['id_panduan'] as String;
      final videoUrl = guide['video_url'] as String?;

      await db.insert(
        'guides',
        {
          'id': guideId,
          'title': guide['judul'],
          'description': guide['deskripsi'],
          'content': guide['langkah_langkah'] ?? '',
          'category': guide['kategori'],
          'video_url': videoUrl,
          'updated_at': guide['created_at'] ?? _utcNow(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

      if (videoUrl != null) {
        await db.update(
          'guides',
          {'video_url': videoUrl},
          where: 'id = ? AND video_url IS NULL',
          whereArgs: [guideId],
        );
      }
    }
  }

  Future<bool> _columnExists(
    DatabaseExecutor db,
    String table,
    String column,
  ) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return rows.any((row) => row['name'] == column);
  }

  Future<int> insertScan(
    ScanRecordModel scan, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    return db.insert(
      'scans',
      scan.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> saveScanResult(ScanRecordModel scan) async {
    final db = await database;
    await db.transaction((transaction) async {
      if (scan.plantId != null) {
        final ownedPlants = await transaction.query(
          'plants',
          columns: ['id'],
          where: 'id = ? AND user_id = ? AND deleted_at IS NULL',
          whereArgs: [scan.plantId, scan.userId],
          limit: 1,
        );
        if (ownedPlants.isEmpty) {
          throw StateError(
            'Tanaman ${scan.plantId} tidak ditemukan di akun pemilik scan.',
          );
        }
      }

      await insertScan(scan, executor: transaction);
      await transaction.update(
        'scans',
        {'created_at': scan.scannedAt.toUtc().toIso8601String(), 'updated_at': _utcNow()},
        where: 'id = ? AND created_at IS NULL',
        whereArgs: [scan.id],
      );
      if (scan.plantId != null) {
        await transaction.update(
          'plants',
          {
            'status': DiseaseLabelMapper.isHealthy(scan.diseaseName)
                ? 'Sehat'
                : scan.diseaseName,
            'last_inspection_at': scan.scannedAt.toUtc().toIso8601String(),
            'updated_at': _utcNow(),
          },
          where: 'id = ? AND user_id = ? AND deleted_at IS NULL',
          whereArgs: [scan.plantId, scan.userId],
        );
      }
      await syncQueueDao.enqueue(
        entityType: 'scan',
        entityId: scan.id,
        operation: 'upsert',
        userId: scan.userId,
        payload: jsonEncode(scan.toSqliteMap()),
        executor: transaction,
      );
    });
  }

  Future<List<ScanRecordModel>> getScansByUser(String userId) async {
    final db = await database;
    final result = await db.rawQuery(
      '''
      SELECT s.*, p.name AS plant_name, p.location AS plant_location
      FROM scans s
      LEFT JOIN plants p ON p.id = s.plant_id AND p.user_id = s.user_id
      WHERE s.user_id = ? AND s.deleted_at IS NULL
      ORDER BY s.scanned_at DESC
      ''',
      [userId],
    );
    return result.map(ScanRecordModel.fromSqliteMap).toList();
  }

  Future<List<ScanRecordModel>> getScansByPlantId(
    String plantId,
    String userId,
  ) async {
    final db = await database;
    final result = await db.rawQuery(
      '''
      SELECT s.*, p.name AS plant_name, p.location AS plant_location
      FROM scans s
      LEFT JOIN plants p ON p.id = s.plant_id AND p.user_id = s.user_id
      WHERE s.plant_id = ? AND s.user_id = ? AND s.deleted_at IS NULL
      ORDER BY s.scanned_at DESC
      ''',
      [plantId, userId],
    );
    return result.map(ScanRecordModel.fromSqliteMap).toList();
  }

  Future<List<ScanRecordModel>> getUnsyncedScans(String userId) async {
    final db = await database;
    final result = await db.query(
      'scans',
      where: 'user_id = ? AND deleted_at IS NULL AND sync_status = ?',
      whereArgs: [userId, 'pending'],
      orderBy: 'scanned_at',
    );
    return result.map(ScanRecordModel.fromSqliteMap).toList();
  }

  Future<List<GuideContentModel>> getGuideContents() async {
    final db = await database;
    final result = await db.query('guides', orderBy: 'id ASC');
    return result.map(GuideContentModel.fromMap).toList();
  }

  /// Penghapusan histori lokal saja (tanpa menghapus data yang sudah tersinkron di server).
  /// Jika scan sudah pernah tersinkronisasi, menandai agar pull login berikutnya
  /// mereset cursor scan dan memulihkan data aktif dari server.
  Future<int> deleteScanLocally(String id, {String? userId}) async {
    final db = await database;
    return db.transaction((txn) async {
      final whereClause = userId != null ? 'id = ? AND user_id = ?' : 'id = ?';
      final whereArgs = userId != null ? [id, userId] : [id];
      final existing = await txn.query(
        'scans',
        columns: ['user_id', 'sync_status'],
        where: whereClause,
        whereArgs: whereArgs,
        limit: 1,
      );
      final deleted = await txn.delete(
        'scans',
        where: whereClause,
        whereArgs: whereArgs,
      );
      if (deleted > 0 && existing.isNotEmpty) {
        final ownerId = existing.first['user_id'] as String?;
        final syncStatus = existing.first['sync_status'] as String?;
        if (syncStatus == 'pending') {
          await syncQueueDao.remove(
            entityType: 'scan',
            entityId: id,
            operation: 'upsert',
            userId: ownerId,
            executor: txn,
          );
        } else if (ownerId != null &&
            ownerId.isNotEmpty &&
            ownerId != 'user-local') {
          await txn.insert('app_meta', {
            'key': 'scan_resync_on_login:$ownerId',
            'value': '1',
            'updated_at': _utcNow(),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        debugPrint(
          '[ScanSync] deleteScanLocally id=$id owner=$ownerId '
          'syncStatus=$syncStatus resyncFlag=${syncStatus != 'pending'}',
        );
      }
      return deleted;
    });
  }

  /// Penghapusan permanen: menghapus dari SQLite dan mengantrekan soft-delete ke server.
  Future<int> deleteScanPermanently(String id, {String? userId}) async {
    final db = await database;
    return db.transaction((txn) async {
      final whereClause = userId != null ? 'id = ? AND user_id = ?' : 'id = ?';
      final whereArgs = userId != null ? [id, userId] : [id];
      final existing = await txn.query(
        'scans',
        columns: ['user_id'],
        where: whereClause,
        whereArgs: whereArgs,
        limit: 1,
      );
      final deleted = await txn.delete(
        'scans',
        where: whereClause,
        whereArgs: whereArgs,
      );
      final ownerId = existing.isNotEmpty
          ? existing.first['user_id'] as String?
          : userId;
      await syncQueueDao.remove(
        entityType: 'scan',
        entityId: id,
        operation: 'upsert',
        userId: ownerId,
        executor: txn,
      );
      if (deleted > 0 &&
          ownerId != null &&
          ownerId.isNotEmpty &&
          ownerId != 'user-local') {
        final now = _utcNow();
        await syncQueueDao.enqueue(
          entityType: 'scan',
          entityId: id,
          operation: 'delete',
          userId: ownerId,
          payload: jsonEncode({
            'id_riwayat': id,
            'user_id': ownerId,
            'operation': 'delete',
            'deleted_at': now,
            'updated_at': now,
          }),
          executor: txn,
        );
      }
      return deleted;
    });
  }

  /// Default aman: hanya menghapus histori di perangkat lokal tanpa menghapus data server.
  Future<int> deleteScan(String id) => deleteScanLocally(id);

  /// Jika sebelumnya terjadi penghapusan lokal pada data tersinkronisasi,
  /// reset `sync_scan_cursor` sebelum pull agar server mengirim ulang data aktif.
  /// Flag `scan_resync_on_login` baru dihapus setelah pull selesai penuh tanpa error.
  Future<void> resetScanCursorIfResyncNeeded(String userId) async {
    if (userId == 'user-local' || userId.isEmpty) return;
    final db = await database;
    final flagKey = 'scan_resync_on_login:$userId';
    final rows = await db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [flagKey],
      limit: 1,
    );
    final needed = rows.isNotEmpty && rows.first['value'] == '1';
    debugPrint('[ScanSync] resetScanCursorIfResyncNeeded user=$userId needed=$needed');
    if (!needed) return;
    await db.delete(
      'app_meta',
      where: 'key = ?',
      whereArgs: ['sync_scan_cursor:$userId'],
    );
  }

  Future<void> markScanResyncCompleted(String userId) async {
    if (userId == 'user-local' || userId.isEmpty) return;
    final db = await database;
    await db.delete(
      'app_meta',
      where: 'key = ?',
      whereArgs: ['scan_resync_on_login:$userId'],
    );
    debugPrint('[ScanSync] markScanResyncCompleted user=$userId');
  }

  Future<int> markAsSynced(String id, String? cloudImageUrl) async {
    final db = await database;
    return db.transaction((transaction) async {
      final values = <String, Object?>{
        'sync_status': 'synced',
        'cloud_image_url': ?cloudImageUrl,
      };
      final updatedCount = await transaction.update(
        'scans',
        values,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (updatedCount == 1) {
        await syncQueueDao.remove(
          entityType: 'scan',
          entityId: id,
          operation: 'upsert',
          executor: transaction,
        );
      }
      return updatedCount;
    });
  }

  Future<void> insertMissingScans(List<ScanRecordModel> scans) async {
    if (scans.isEmpty) return;
    final db = await database;
    await db.transaction((transaction) async {
      for (final scan in scans) {
        final map = scan.toSqliteMap();
        if (scan.plantId != null) {
          final plantRows = await transaction.query(
            'plants',
            columns: ['id'],
            where: 'id = ? AND user_id = ? AND deleted_at IS NULL',
            whereArgs: [scan.plantId, scan.userId],
            limit: 1,
          );
          if (plantRows.isEmpty) {
            map['plant_id'] = null;
          }
        }
        await transaction.insert(
          'scans',
          map,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  /// Simpan item master data (diseases/tools) sebagai JSON di tabel app_meta
  /// agar aplikasi tetap bisa menampilkan data saat offline.
  Future<void> saveMasterCache(
    String key,
    List<Map<String, dynamic>> items,
  ) async {
    final db = await database;
    await db.insert(
      'app_meta',
      {
        'key': 'master_cache_$key',
        'value': jsonEncode(items),
        'updated_at': _utcNow(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Ambil item master data dari cache app_meta; null bila belum tersimpan
  Future<List<Map<String, dynamic>>?> getMasterCache(String key) async {
    final db = await database;
    final rows = await db.query(
      'app_meta',
      where: 'key = ?',
      whereArgs: ['master_cache_$key'],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    final decoded = jsonDecode(rows.first['value'] as String);
    if (decoded is! List) return null;

    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  /// Ambil nilai konfigurasi lokal dari tabel app_meta.
  Future<String?> getMetaValue(String key) async {
    final db = await database;
    final rows = await db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  /// Simpan nilai konfigurasi lokal ke tabel app_meta.
  Future<void> setMetaValue(String key, String value) async {
    final db = await database;
    await db.insert(
      'app_meta',
      {
        'key': key,
        'value': value,
        'updated_at': _utcNow(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Hapus satu kunci konfigurasi lokal dari tabel app_meta.
  Future<void> deleteMetaValue(String key) async {
    final db = await database;
    await db.delete(
      'app_meta',
      where: 'key = ?',
      whereArgs: [key],
    );
  }

  /// Ambil daftar scan milik user yang tidak terkait dengan tanaman yang sudah dihapus.
  Future<List<ScanRecordModel>> getActiveScansForStats(String userId) async {
    final db = await database;
    final result = await db.rawQuery(
      '''
      SELECT s.*, p.name AS plant_name, p.location AS plant_location
      FROM scans s
      LEFT JOIN plants p ON p.id = s.plant_id AND p.user_id = s.user_id
      WHERE s.user_id = ? AND p.deleted_at IS NULL
      ORDER BY s.scanned_at DESC
      ''',
      [userId],
    );
    return result.map(ScanRecordModel.fromSqliteMap).toList();
  }

  Future<List<Map<String, Object?>>> getPendingQueueForUser(
    String userId, {
    int limit = 100,
  }) async {
    return syncQueueDao.getPendingForUser(userId, limit: limit);
  }

  Future<List<Map<String, Object?>>> getQuarantinedQueue({int limit = 100}) {
    return syncQueueDao.getQuarantined(limit: limit);
  }

  Future<int> claimQuarantinedQueueItem(String queueId, String userId) {
    return syncQueueDao.claimQuarantinedItemForUser(id: queueId, userId: userId);
  }

  Future<void> saveSyncSummary(
    String userId,
    Map<String, dynamic> summary,
  ) async {
    final db = await database;
    await db.insert('app_meta', {
      'key': 'sync_last_summary:$userId',
      'value': jsonEncode(summary),
      'updated_at': _utcNow(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, dynamic>?> getSyncSummary(String userId) async {
    final db = await database;
    final rows = await db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['sync_last_summary:$userId'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final decoded = jsonDecode(rows.first['value']! as String);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> savePendingCloudinaryConfirm(
    String userId,
    String scanId,
    Map<String, dynamic> confirmPayload,
  ) async {
    final db = await database;
    await db.insert('app_meta', {
      'key': 'pending_cloudinary_confirm:$userId:$scanId',
      'value': jsonEncode(confirmPayload),
      'updated_at': _utcNow(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, dynamic>?> getPendingCloudinaryConfirm(
    String userId,
    String scanId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'app_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['pending_cloudinary_confirm:$userId:$scanId'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final decoded = jsonDecode(rows.first['value']! as String);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearPendingCloudinaryConfirm(
    String userId,
    String scanId,
  ) async {
    final db = await database;
    await db.delete(
      'app_meta',
      where: 'key = ?',
      whereArgs: ['pending_cloudinary_confirm:$userId:$scanId'],
    );
  }

  Future<int> markPlantAsSynced(String plantId, String userId) async {
    final db = await database;
    return db.update(
      'plants',
      {'sync_status': 'synced'},
      where: 'id = ? AND user_id = ?',
      whereArgs: [plantId, userId],
    );
  }

  Future<List<Map<String, Object?>>> getSyncedPlantsForUser(
    String userId,
  ) async {
    final db = await database;
    return db.query(
      'plants',
      columns: ['id', 'image_path', 'sync_status'],
      where: 'user_id = ? AND deleted_at IS NULL AND sync_status = ?',
      whereArgs: [userId, 'synced'],
    );
  }

  Future<int> updatePlantImagePath(
    String plantId,
    String userId,
    String imagePath,
  ) async {
    final db = await database;
    return db.update(
      'plants',
      {'image_path': imagePath, 'updated_at': _utcNow()},
      where: 'id = ? AND user_id = ?',
      whereArgs: [plantId, userId],
    );
  }

  Future<Map<String, String?>> getSyncCursors(String userId) async {
    final db = await database;
    final rows = await db.query(
      'app_meta',
      where: 'key IN (?, ?)',
      whereArgs: ['sync_plant_cursor:$userId', 'sync_scan_cursor:$userId'],
    );
    String? plantCursor;
    String? scanCursor;
    for (final row in rows) {
      if (row['key'] == 'sync_plant_cursor:$userId') {
        plantCursor = row['value'] as String?;
      } else if (row['key'] == 'sync_scan_cursor:$userId') {
        scanCursor = row['value'] as String?;
      }
    }
    return {'plant': plantCursor, 'scan': scanCursor};
  }

  Future<void> saveSyncCursors(
    String userId, {
    String? plantCursor,
    String? scanCursor,
  }) async {
    final db = await database;
    final now = _utcNow();
    await db.transaction((txn) async {
      if (plantCursor != null && plantCursor.isNotEmpty) {
        await txn.insert('app_meta', {
          'key': 'sync_plant_cursor:$userId',
          'value': plantCursor,
          'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (scanCursor != null && scanCursor.isNotEmpty) {
        await txn.insert('app_meta', {
          'key': 'sync_scan_cursor:$userId',
          'value': scanCursor,
          'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> applyPulledPlant(
    Map<String, dynamic> serverPlant,
    String userId,
  ) async {
    final id = (serverPlant['id_tanaman'] ?? serverPlant['id'] ?? '') as String;
    if (id.isEmpty) return;

    final db = await database;
    final deletedAt = _normalizeIso(serverPlant['deleted_at'] as String?);
    final serverUpdatedAt =
        _normalizeIso(serverPlant['updated_at'] as String?) ?? _utcNow();
    final createdAt =
        _normalizeIso(serverPlant['created_at'] as String?) ?? serverUpdatedAt;

    await db.transaction((txn) async {
      final existing = await txn.query(
        'plants',
        where: 'id = ? AND user_id = ?',
        whereArgs: [id, userId],
        limit: 1,
      );

      if (deletedAt != null) {
        if (existing.isNotEmpty) {
          await txn.update(
            'plants',
            {'deleted_at': deletedAt, 'updated_at': serverUpdatedAt},
            where: 'id = ? AND user_id = ?',
            whereArgs: [id, userId],
          );
        }
        await syncQueueDao.remove(
          entityType: 'plant',
          entityId: id,
          operation: 'upsert',
          executor: txn,
        );
        return;
      }

      if (existing.isNotEmpty) {
        final localDeleted = existing.first['deleted_at'] as String?;
        final localUpdated = existing.first['updated_at'] as String?;
        // Delete-Wins atau local lebih baru -> jangan timpa secara diam-diam
        if (localDeleted != null) return;
        if (localUpdated != null && localUpdated.compareTo(serverUpdatedAt) > 0) {
          return;
        }
      }

      final values = <String, Object?>{
        'id': id,
        'user_id': userId,
        'name': (serverPlant['nama_tanaman'] ?? '') as String,
        'location': (serverPlant['lokasi'] ?? '') as String,
        'planted_at':
            _normalizeIso(serverPlant['tanggal_tanam'] as String?) ?? createdAt,
        'last_inspection_at': _normalizeIso(
          serverPlant['last_inspection_at'] as String?,
        ),
        'status': (serverPlant['status'] ?? 'Sehat') as String,
        'note': serverPlant['catatan'] as String?,
        'image_path': serverPlant['image_path'] as String?,
        'sync_status': 'synced',
        'created_at': createdAt,
        'updated_at': serverUpdatedAt,
        'deleted_at': null,
      };
      await txn.insert(
        'plants',
        values,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> applyPulledScan(
    Map<String, dynamic> serverScan,
    String userId,
  ) async {
    final id = (serverScan['id_riwayat'] ?? serverScan['id'] ?? '') as String;
    if (id.isEmpty) return;

    final db = await database;
    final deletedAt = _normalizeIso(serverScan['deleted_at'] as String?);
    await db.transaction((txn) async {
      if (deletedAt != null) {
        await txn.delete(
          'scans',
          where: 'id = ? AND user_id = ?',
          whereArgs: [id, userId],
        );
        await syncQueueDao.remove(
          entityType: 'scan',
          entityId: id,
          operation: 'upsert',
          executor: txn,
        );
        await syncQueueDao.remove(
          entityType: 'scan',
          entityId: id,
          operation: 'delete',
          executor: txn,
        );
        return;
      }

      final existing = await txn.query(
        'scans',
        where: 'id = ? AND user_id = ?',
        whereArgs: [id, userId],
        limit: 1,
      );
      final existingLocalPath = existing.isNotEmpty
          ? (existing.first['local_image_path'] as String? ?? '')
          : '';
      final existingCloudUrl = existing.isNotEmpty
          ? existing.first['cloud_image_url'] as String?
          : null;
      final existingSyncStatus = existing.isNotEmpty
          ? (existing.first['sync_status'] as String? ?? 'synced')
          : 'synced';
      final existingUpdatedAt = existing.isNotEmpty
          ? existing.first['updated_at'] as String?
          : null;

      final serverCloudUrl = serverScan['cloud_image_url'] as String?;
      final effectiveCloudUrl =
          (serverCloudUrl != null && serverCloudUrl.trim().isNotEmpty)
          ? serverCloudUrl
          : existingCloudUrl;

      String? plantId = serverScan['id_tanaman'] as String?;
      if (plantId != null) {
        final plantRows = await txn.query(
          'plants',
          columns: ['id'],
          where: 'id = ? AND user_id = ? AND deleted_at IS NULL',
          whereArgs: [plantId, userId],
          limit: 1,
        );
        if (plantRows.isEmpty) {
          plantId = null;
        }
      }

      final scannedAt =
          _normalizeIso(serverScan['tanggal_pemeriksaan'] as String?) ??
          _utcNow();
      final createdAt =
          _normalizeIso(serverScan['created_at'] as String?) ?? scannedAt;
      final updatedAt =
          _normalizeIso(serverScan['updated_at'] as String?) ?? scannedAt;

      if (existing.isNotEmpty &&
          existingSyncStatus == 'pending' &&
          (existingUpdatedAt == null ||
              existingUpdatedAt.compareTo(updatedAt) >= 0)) {
        if (effectiveCloudUrl != null && effectiveCloudUrl != existingCloudUrl) {
          await txn.update(
            'scans',
            {'cloud_image_url': effectiveCloudUrl},
            where: 'id = ? AND user_id = ?',
            whereArgs: [id, userId],
          );
        }
        return;
      }

      await txn.insert('scans', {
        'id': id,
        'user_id': userId,
        'plant_id': plantId,
        'disease_label':
            (serverScan['disease_label'] ?? serverScan['nama_penyakit'] ?? '')
                as String,
        'confidence': (serverScan['confidence_score'] as num? ?? 0).toDouble(),
        'local_image_path': existingLocalPath,
        'cloud_image_url': effectiveCloudUrl,
        'notes': serverScan['catatan'] as String?,
        'scanned_at': scannedAt,
        'sync_status': 'synced',
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': null,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  String? _normalizeIso(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    final candidate = trimmed.contains('T')
        ? trimmed
        : (trimmed.contains(' ')
              ? '${trimmed.replaceFirst(' ', 'T')}Z'
              : '${trimmed}T00:00:00Z');
    return DateTime.tryParse(candidate)?.toUtc().toIso8601String() ?? trimmed;
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}

String _utcNow() => DateTime.now().toUtc().toIso8601String();

/// Versi file database SQLite. Dinaikkan ke 5 agar perangkat yang masih
/// menyimpan database lama (v1 `scan_history`, v3/v4 schema Indonesia, atau
/// v4 schema Inggris tanpa `guides.video_url`) otomatis dimigrasikan, bukan
/// melempar error downgrade.
const int _kSchemaVersion = kLeafItToMeDatabaseVersion;
