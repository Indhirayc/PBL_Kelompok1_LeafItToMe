import 'package:sqflite/sqflite.dart';

import '../../../data/datasources/local/app_database.dart';
import '../models/plant_reminder.dart';

class ReminderRepository {
  ReminderRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<List<PlantReminder>> getAll(String userId) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT r.*, p.name AS plant_name
      FROM reminders r
      LEFT JOIN plants p
        ON p.id = r.plant_id AND p.user_id = r.user_id AND p.deleted_at IS NULL
      WHERE r.user_id = ?
      ORDER BY r.is_active DESC, r.scheduled_at ASC
      ''',
      [userId],
    );
    return rows.map(PlantReminder.fromSqliteMap).toList();
  }

  Future<PlantReminder?> getById(String id, String userId) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT r.*, p.name AS plant_name
      FROM reminders r
      LEFT JOIN plants p
        ON p.id = r.plant_id AND p.user_id = r.user_id AND p.deleted_at IS NULL
      WHERE r.id = ? AND r.user_id = ?
      LIMIT 1
      ''',
      [id, userId],
    );
    return rows.isEmpty ? null : PlantReminder.fromSqliteMap(rows.single);
  }

  Future<List<PlantReminder>> getActive(String userId) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT r.*, p.name AS plant_name
      FROM reminders r
      LEFT JOIN plants p
        ON p.id = r.plant_id AND p.user_id = r.user_id AND p.deleted_at IS NULL
      WHERE r.user_id = ? AND r.is_active = 1
      ORDER BY r.scheduled_at ASC
      ''',
      [userId],
    );
    return rows.map(PlantReminder.fromSqliteMap).toList();
  }

  Future<void> create(PlantReminder reminder) async {
    final db = await _database.database;
    await db.insert(
      'reminders',
      reminder.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> update(PlantReminder reminder) async {
    final db = await _database.database;
    return db.update(
      'reminders',
      reminder.toSqliteMap(),
      where: 'id = ? AND user_id = ?',
      whereArgs: [reminder.id, reminder.userId],
    );
  }

  Future<int> toggleActive({
    required String id,
    required String userId,
    required bool isActive,
  }) async {
    final db = await _database.database;
    return db.update(
      'reminders',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, userId],
    );
  }

  Future<int> delete({
    required String id,
    required String userId,
  }) async {
    final db = await _database.database;
    return db.delete(
      'reminders',
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, userId],
    );
  }
}
