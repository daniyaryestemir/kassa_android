import 'package:mysql_dart/mysql_client.dart';

import '../config/mysql_config.dart';

class MySqlClient {
  Future<T> withConnection<T>(Future<T> Function(TiDbConnection) action) async {
    final settings = MySqlConfig.settings;
    if (!settings.isComplete) {
      throw StateError('Заполните параметры подключения к MySQL в настройках.');
    }

    final raw = await MySQLConnection.createConnection(
      host: settings.host,
      port: settings.port,
      userName: settings.user,
      password: settings.password,
      databaseName: settings.database,
      secure: settings.useSSL,
    );
    await raw.connect(timeoutMs: 60000);
    final connection = TiDbConnection._(raw);
    try {
      return await action(connection);
    } finally {
      await connection.close();
    }
  }

  Future<void> testConnection() {
    return withConnection((connection) async {
      await connection.query('SELECT 1');
    });
  }
}

/// Compatibility layer for the existing synchronisation code.
class TiDbConnection {
  TiDbConnection._(this._connection);

  final MySQLConnection _connection;

  Future<List<TiDbRow>> query(String sql, [List<Object?>? values]) async {
    final result = await _connection.execute(sql, values);
    return result.rows.map((row) => TiDbRow._(row)).toList(growable: false);
  }

  Future<void> close() => _connection.close();
}

class TiDbRow {
  TiDbRow._(this._row);

  final ResultSetRow _row;

  Object? operator [](int index) => _row.colAt(index);
}
