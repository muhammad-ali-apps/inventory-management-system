import 'package:sqflite/sqflite.dart';
import 'database_helper.dart';

class SettingsRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  static const String keyShopName = 'shop_name';
  static const String keyShopTagline = 'shop_tagline';
  static const String keyShopAddress = 'shop_address';
  static const String keyShopPhone = 'shop_phone';
  static const String keyShopLogo = 'shop_logo'; // Base64 encoded string
  static const String keyCurrency = 'currency';

  // Get single setting
  Future<String?> getSetting(String key) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (maps.isNotEmpty) {
      return maps.first['value'] as String?;
    }
    return null;
  }

  // Set single setting
  Future<void> setSetting(
    String key,
    String value, {
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor db = executor ?? await _dbHelper.database;
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // Get all settings as key-value map
  Future<Map<String, String>> getAllSettings() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query('app_settings');
    final Map<String, String> result = {};
    for (var row in maps) {
      final key = row['key'] as String;
      final val = row['value'] as String? ?? '';
      result[key] = val;
    }
    return result;
  }

  // Save multiple settings in a batch transaction
  Future<void> setMultipleSettings(Map<String, String> settings) async {
    final db = await _dbHelper.database;
    final batch = db.batch();
    settings.forEach((key, value) {
      batch.insert(
        'app_settings',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    await batch.commit(noResult: true);
  }

  // Delete a setting
  Future<void> deleteSetting(String key) async {
    final db = await _dbHelper.database;
    await db.delete(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
    );
  }
}
