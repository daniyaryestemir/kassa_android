import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/mysql/mysql_tables.dart';
import 'cashflow_models.dart';

/// Reads and writes the MySQL mirror tables used by the desktop cashflow
/// window. Local rows are marked `pending` and pushed by the regular sync,
/// exactly like product or receipt edits.
class CashflowLocalDataSource {
  CashflowLocalDataSource({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;
  final _uuid = const Uuid();

  Future<List<MoneyMovement>> loadMovements({
    String type = 'Все',
    String method = 'Все',
  }) async {
    final db = await _database.database;
    final where = <String>['COALESCE(is_deleted, 0) = 0'];
    final args = <Object?>[];
    if (type != 'Все') {
      where.add('tip_operaci = ?');
      args.add(type);
    }
    if (method != 'Все') {
      where.add('sposob = ?');
      args.add(method);
    }

    final rows = await db.query(
      mysqlMirrorTable('dengi_dvizhenie'),
      columns: [
        'data',
        'tip_operaci',
        'summa',
        'sposob',
        'istochnik',
        'opisanie',
      ],
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'data DESC',
    );

    return rows
        .map(
          (row) => MoneyMovement(
            date: row['data']?.toString() ?? '',
            kind: row['tip_operaci']?.toString() ?? '',
            amount: _asDouble(row['summa']),
            method: row['sposob']?.toString() ?? '',
            source: row['istochnik']?.toString() ?? '',
            comment: row['opisanie']?.toString() ?? '',
          ),
        )
        .toList(growable: false);
  }

  Future<List<DebtBalance>> loadDebts() async {
    final db = await _database.database;
    final clients = await db.query(
      mysqlMirrorTable('debt_clients'),
      columns: ['uuid', 'id', 'name', 'phone', 'comment'],
      where: 'COALESCE(is_deleted, 0) = 0',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    final debts = await db.query(
      mysqlMirrorTable('dolgi'),
      columns: ['klient_id', 'klient_fio', 'phone', 'comment', 'summa', 'data'],
      where: 'COALESCE(is_deleted, 0) = 0',
    );
    final payments = await db.query(
      mysqlMirrorTable('dolg_oplata'),
      columns: ['klient_id', 'summa', 'data'],
      where: 'COALESCE(is_deleted, 0) = 0',
    );

    final result = <DebtBalance>[];
    for (final client in clients) {
      final uuid = client['uuid']?.toString() ?? '';
      if (uuid.isEmpty) continue;
      final name = client['name']?.toString() ?? '';
      final remoteId = _asIntOrNull(client['id']);
      var balance = 0.0;
      var latest = '';
      var latestComment = '';
      var latestCommentDate = '';

      for (final row in debts) {
        final fio = row['klient_fio']?.toString() ?? '';
        final rowClientId = _asIntOrNull(row['klient_id']);
        final matches =
            fio == name || (remoteId != null && rowClientId == remoteId);
        if (!matches) continue;
        balance += _asDouble(row['summa']);
        final date = row['data']?.toString() ?? '';
        if (_isLater(date, latest)) latest = date;
        final comment = row['comment']?.toString().trim() ?? '';
        if (comment.isNotEmpty && _isLater(date, latestCommentDate)) {
          latestCommentDate = date;
          latestComment = comment;
        }
      }

      if (remoteId != null) {
        for (final row in payments) {
          if (_asIntOrNull(row['klient_id']) != remoteId) continue;
          balance -= _asDouble(row['summa']);
          final date = row['data']?.toString() ?? '';
          if (_isLater(date, latest)) latest = date;
        }
      }

      final ownComment = client['comment']?.toString().trim() ?? '';
      result.add(
        DebtBalance(
          uuid: uuid,
          remoteId: remoteId,
          name: name,
          phone: client['phone']?.toString() ?? '',
          comment: ownComment.isNotEmpty ? ownComment : latestComment,
          balance: balance,
          lastDate: latest,
        ),
      );
    }
    return result;
  }

  Future<void> saveExpense({
    required String category,
    required double cash,
    required double card,
    required String comment,
  }) async {
    final db = await _database.database;
    final now = _mysqlDate(DateTime.now());
    await db.transaction((txn) async {
      if (cash > 0) {
        await _insertMovement(
          txn,
          moment: now,
          kind: 'Расход',
          amount: cash,
          method: 'Наличные',
          description: comment,
          source: category,
        );
      }
      if (card > 0) {
        await _insertMovement(
          txn,
          moment: now,
          kind: 'Расход',
          amount: card,
          method: 'Карта',
          description: comment,
          source: category,
        );
      }
    });
  }

  Future<void> transfer({
    required String from,
    required String to,
    required double amount,
    required String comment,
  }) async {
    final db = await _database.database;
    final now = _mysqlDate(DateTime.now());
    await db.transaction((txn) async {
      await _insertMovement(
        txn,
        moment: now,
        kind: 'Расход',
        amount: amount,
        method: from,
        description: '[Перевод в $to] $comment',
      );
      await _insertMovement(
        txn,
        moment: now,
        kind: 'Приход',
        amount: amount,
        method: to,
        description: '[Перевод из $from] $comment',
      );
    });
  }

  Future<void> withdraw({
    required String method,
    required bool deposit,
    required double amount,
    required String comment,
  }) async {
    final db = await _database.database;
    await _insertMovement(
      db,
      moment: _mysqlDate(DateTime.now()),
      kind: deposit ? 'Приход' : 'Расход',
      amount: amount,
      method: method,
      description: '[${deposit ? 'Пополнение' : 'Изъятие'}] $comment',
    );
  }

  Future<DebtBalance> createDebtClient({
    required String name,
    required String phone,
    required String comment,
  }) async {
    final db = await _database.database;
    final now = _mysqlDate(DateTime.now());
    final uuid = _uuid.v4();
    await db.insert(
      mysqlMirrorTable('debt_clients'),
      {
        'uuid': uuid,
        'name': name.trim(),
        'phone': phone.trim(),
        'comment': comment.trim(),
        'created_at': now,
        'last_modified': now,
        'is_deleted': 0,
        'sync_status': 'pending',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return DebtBalance(
      uuid: uuid,
      remoteId: null,
      name: name.trim(),
      phone: phone.trim(),
      comment: comment.trim(),
      balance: 0,
      lastDate: '',
    );
  }

  /// Returns stay in `dolg_oplata` when the client already has a server id,
  /// like on Windows. A client created offline has no id yet, so the payment
  /// is stored as a negative signed `dolgi` row and still counts by name.
  Future<void> saveDebtOperation({
    required DebtBalance client,
    required bool give,
    required double amount,
    required String comment,
    required String timestamp,
  }) async {
    final db = await _database.database;
    final now = _mysqlDate(DateTime.now());
    if (give || client.remoteId == null) {
      final sum = give ? amount : -amount;
      await db.insert(
        mysqlMirrorTable('dolgi'),
        {
          'uuid': _uuid.v4(),
          'klient_id': client.remoteId,
          'klient_fio': client.name,
          'phone': client.phone,
          'comment': comment,
          'cheki_uuid': null,
          'summa': sum,
          'data': timestamp,
          'last_modified': now,
          'is_deleted': 0,
          'sync_status': 'pending',
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return;
    }

    await db.insert(
      mysqlMirrorTable('dolg_oplata'),
      {
        'uuid': _uuid.v4(),
        'klient_id': client.remoteId,
        'summa': amount,
        'data': timestamp,
        'comment': comment,
        'last_modified': now,
        'is_deleted': 0,
        'sync_status': 'pending',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> _insertMovement(
    DatabaseExecutor txn, {
    required String moment,
    required String kind,
    required double amount,
    required String method,
    required String description,
    String? source,
  }) {
    return txn.insert(
      mysqlMirrorTable('dengi_dvizhenie'),
      {
        'uuid': _uuid.v4(),
        'data': moment,
        'tip_operaci': kind,
        'summa': amount,
        'sposob': method,
        'opisanie': description,
        'istochnik': source,
        'last_modified': moment,
        'is_deleted': 0,
        'sync_status': 'pending',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static bool _isLater(String candidate, String current) {
    if (candidate.isEmpty) return false;
    if (current.isEmpty) return true;
    final left = DateTime.tryParse(candidate);
    final right = DateTime.tryParse(current);
    if (left != null && right != null) return left.isAfter(right);
    return candidate.compareTo(current) > 0;
  }

  static double _asDouble(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  static int? _asIntOrNull(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse('$value'.trim());
  }

  static String _mysqlDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  }
}
