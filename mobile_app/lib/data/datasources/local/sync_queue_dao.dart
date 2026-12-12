import 'dart:convert';

import 'package:sqflite/sqflite.dart';

typedef DatabaseProvider = Future<Database> Function();

class SyncQueueDao {
  SyncQueueDao(this._databaseProvider);

  static const String quarantinedUserId = '__quarantine__';

  final DatabaseProvider _databaseProvider;

  Future<void> enqueue({
    required String entityType,
    required String entityId,
    required String operation,
    required String payload,
    String? userId,
    DatabaseExecutor? executor,
  }) async {
    final resolvedUserId = _resolveUserId(userId, payload);
    final db = executor ?? await _databaseProvider();
    await db.insert('sync_queue', {
      'id': '$entityType:$entityId:$operation',
      'user_id': resolvedUserId,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload': payload,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'attempts': 0,
      'last_error': null,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, Object?>>> getPending({int limit = 100}) async {
    final db = await _databaseProvider();
    return db.query('sync_queue', orderBy: 'created_at', limit: limit);
  }

  Future<List<Map<String, Object?>>> getPendingForUser(
    String userId, {
    int limit = 100,
  }) async {
    final db = await _databaseProvider();
    return db.query(
      'sync_queue',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'created_at ASC',
      limit: limit,
    );
  }

  Future<List<Map<String, Object?>>> getQuarantined({int limit = 100}) async {
    final db = await _databaseProvider();
    return db.query(
      'sync_queue',
      where: 'user_id = ?',
      whereArgs: [quarantinedUserId],
      orderBy: 'created_at ASC',
      limit: limit,
    );
  }

  Future<int> quarantineRow({
    required String id,
    required String reason,
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _databaseProvider();
    return db.update(
      'sync_queue',
      {'user_id': quarantinedUserId, 'last_error': reason},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> claimQuarantinedItemForUser({
    required String id,
    required String userId,
    DatabaseExecutor? executor,
  }) async {
    if (userId.trim().isEmpty || userId == 'user-local' || userId == quarantinedUserId) {
      return 0;
    }
    final db = executor ?? await _databaseProvider();
    final rows = await db.query(
      'sync_queue',
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, quarantinedUserId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;

    final rawPayload = rows.first['payload'] as String? ?? '{}';
    String updatedPayload = rawPayload;
    try {
      final decoded = jsonDecode(rawPayload);
      if (decoded is Map<String, dynamic>) {
        decoded['user_id'] = userId;
        updatedPayload = jsonEncode(decoded);
      } else {
        return 0;
      }
    } catch (_) {
      return 0;
    }

    return db.update(
      'sync_queue',
      {'user_id': userId, 'payload': updatedPayload, 'last_error': null},
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, quarantinedUserId],
    );
  }

  Future<int> remove({
    required String entityType,
    required String entityId,
    required String operation,
    String? userId,
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _databaseProvider();
    if (userId != null) {
      return db.delete(
        'sync_queue',
        where:
            'user_id = ? AND entity_type = ? AND entity_id = ? AND operation = ?',
        whereArgs: [userId, entityType, entityId, operation],
      );
    }
    return db.delete(
      'sync_queue',
      where: 'entity_type = ? AND entity_id = ? AND operation = ?',
      whereArgs: [entityType, entityId, operation],
    );
  }

  Future<int> recordFailure({
    required String entityType,
    required String entityId,
    required String operation,
    required String error,
    String? userId,
  }) async {
    final db = await _databaseProvider();
    if (userId != null) {
      return db.rawUpdate(
        '''
        UPDATE sync_queue
        SET attempts = attempts + 1, last_error = ?
        WHERE user_id = ? AND entity_type = ? AND entity_id = ? AND operation = ?
        ''',
        [error, userId, entityType, entityId, operation],
      );
    }
    return db.rawUpdate(
      '''
      UPDATE sync_queue
      SET attempts = attempts + 1, last_error = ?
      WHERE entity_type = ? AND entity_id = ? AND operation = ?
      ''',
      [error, entityType, entityId, operation],
    );
  }

  static String _resolveUserId(String? explicitUserId, String payload) {
    if (explicitUserId != null && explicitUserId.trim().isNotEmpty) {
      return explicitUserId.trim();
    }
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        final fromPayload = decoded['user_id'];
        if (fromPayload is String && fromPayload.trim().isNotEmpty) {
          return fromPayload.trim();
        }
      }
    } catch (_) {}
    return 'user-local';
  }
}
