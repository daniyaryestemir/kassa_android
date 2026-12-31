import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../mysql/mysql_client.dart';

class AppAccessStatus {
  const AppAccessStatus({
    required this.enabled,
    required this.accessUntil,
    required this.message,
    required this.source,
  });

  final bool enabled;
  final DateTime? accessUntil;
  final String message;
  final String source;

  bool get isAllowed {
    if (!enabled) return false;
    if (accessUntil == null) return true;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final until = DateTime(accessUntil!.year, accessUntil!.month, accessUntil!.day);
    return !today.isAfter(until);
  }

  String get blockMessage {
    if (message.trim().isNotEmpty) return message.trim();
    if (!enabled) return 'Доступ к программе временно отключён.';
    if (accessUntil != null) {
      final d = accessUntil!;
      final dd = d.day.toString().padLeft(2, '0');
      final mm = d.month.toString().padLeft(2, '0');
      return 'Срок доступа истёк ($dd.$mm.${d.year}).';
    }
    return 'Доступ к программе временно отключён.';
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'access_until': accessUntil?.toIso8601String().substring(0, 10),
        'message': message,
        'checked_at': DateTime.now().toIso8601String(),
      };

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    try {
      return DateTime.parse(text);
    } catch (_) {
      return null;
    }
  }

  factory AppAccessStatus.fromJson(Map<String, dynamic> json, {String source = 'cache'}) {
    final enabledRaw = json['enabled'];
    final enabled = enabledRaw == true || enabledRaw == 1 || enabledRaw == '1';
    return AppAccessStatus(
      enabled: enabled,
      accessUntil: _parseDate(json['access_until']),
      message: (json['message'] ?? '').toString(),
      source: source,
    );
  }
}

class AppAccessControl {
  AppAccessControl._();
  static final AppAccessControl instance = AppAccessControl._();

  static const _cacheKey = 'app_access_cache_v1';
  static const _appName = 'kassa_android';

  AppAccessStatus? _lastStatus;
  AppAccessStatus? get lastStatus => _lastStatus;

  Future<AppAccessStatus?> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppAccessStatus.fromJson(decoded, source: 'cache');
      }
      if (decoded is Map) {
        return AppAccessStatus.fromJson(Map<String, dynamic>.from(decoded), source: 'cache');
      }
    } catch (_) {}
    return null;
  }

  Future<void> _saveCache(AppAccessStatus status) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(status.toJson()));
  }

  String _escape(String value) => value.replaceAll("'", "''");

  Future<AppAccessStatus> _fetchFromMysql() async {
    final client = MySqlClient();
    return client.withConnection((connection) async {
      await connection.query('''
        CREATE TABLE IF NOT EXISTS app_access (
            app_name VARCHAR(64) PRIMARY KEY,
            enabled TINYINT(1) NOT NULL DEFAULT 1,
            access_until DATE NULL,
            message TEXT NULL,
            updated_at DATETIME NULL
        )
      ''');

      final rows = await connection.query(
        "SELECT app_name, enabled, access_until, message, updated_at FROM app_access WHERE app_name='${_escape(_appName)}' LIMIT 1",
      );

      if (rows.isEmpty) {
        final now = DateTime.now().toIso8601String().substring(0, 19).replaceFirst('T', ' ');
        await connection.query(
          "INSERT INTO app_access (app_name, enabled, access_until, message, updated_at) VALUES ('${_escape(_appName)}', 1, NULL, '', '$now')",
        );
        return const AppAccessStatus(enabled: true, accessUntil: null, message: '', source: 'mysql');
      }

      final row = rows.first;
      final enabledRaw = row[1];
      final untilRaw = row[2];
      final messageRaw = row[3];
      final enabled = enabledRaw == true || enabledRaw == 1 || enabledRaw.toString() == '1';
      DateTime? until;
      if (untilRaw != null) {
        final text = untilRaw.toString().trim();
        if (text.isNotEmpty && text != 'null') {
          try {
            until = DateTime.parse(text);
          } catch (_) {}
        }
      }
      return AppAccessStatus(
        enabled: enabled,
        accessUntil: until,
        message: (messageRaw ?? '').toString(),
        source: 'mysql',
      );
    });
  }

  /// Быстрая локальная проверка (без сети).
  Future<AppAccessStatus> checkAccessCacheOnly() async {
    final cache = await _loadCache();
    if (cache != null) {
      _lastStatus = cache;
      return cache;
    }
    const fallback = AppAccessStatus(
      enabled: true,
      accessUntil: null,
      message: '',
      source: 'fallback',
    );
    _lastStatus = fallback;
    return fallback;
  }

  /// Фоновое обновление кеша из MySQL.
  Future<AppAccessStatus?> refreshAccessFromMysql() async {
    try {
      final status = await _fetchFromMysql();
      _lastStatus = status;
      await _saveCache(status);
      return status;
    } catch (e) {
      // ignore: avoid_print
      print('[access] Не удалось обновить доступ из MySQL: $e');
      return null;
    }
  }

  /// Мягкий режим: MySQL -> кеш -> если кеша нет, разрешить.
  Future<AppAccessStatus> checkAccess() async {
    try {
      final status = await _fetchFromMysql();
      _lastStatus = status;
      await _saveCache(status);
      return status;
    } catch (e) {
      // ignore: avoid_print
      print('[access] Не удалось проверить доступ в MySQL: $e');
      final cache = await _loadCache();
      if (cache != null) {
        _lastStatus = cache;
        return cache;
      }
      const fallback = AppAccessStatus(enabled: true, accessUntil: null, message: '', source: 'fallback');
      _lastStatus = fallback;
      return fallback;
    }
  }
}
