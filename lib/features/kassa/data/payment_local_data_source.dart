import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/mysql/mysql_tables.dart';
import 'payment_models.dart';

/// Clients, bonus points and money movements are kept in the MySQL mirror
/// tables: a pending local row is pushed by the next sync exactly like a
/// product or receipt edit.
class PaymentLocalDataSource {
  PaymentLocalDataSource({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;
  final _uuid = const Uuid();

  Future<List<BonusClient>> loadBonusClients() async {
    final db = await _database.database;
    final rows = await db.query(
      mysqlMirrorTable('clients'),
      where: 'COALESCE(is_deleted, 0) = 0',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows
        .map(
          (row) => BonusClient(
            uuid: row['uuid']?.toString() ?? '',
            remoteId: int.tryParse('${row['id'] ?? ''}'.trim()),
            name: row['name']?.toString() ?? '',
            phone: row['phone']?.toString() ?? '',
            points: _asInt(row['points']),
          ),
        )
        .where((client) => client.uuid.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<DebtClient>> loadDebtClients() async {
    final db = await _database.database;
    final rows = await db.query(
      mysqlMirrorTable('debt_clients'),
      where: 'COALESCE(is_deleted, 0) = 0',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows
        .map(
          (row) => DebtClient(
            uuid: row['uuid']?.toString() ?? '',
            name: row['name']?.toString() ?? '',
            phone: row['phone']?.toString() ?? '',
            comment: row['comment']?.toString() ?? '',
          ),
        )
        .where((client) => client.uuid.isNotEmpty)
        .toList(growable: false);
  }

  Future<DebtClient> addDebtClient({
    required String name,
    required String phone,
    required String comment,
  }) async {
    final db = await _database.database;
    final now = _mysqlDate(DateTime.now());
    final client = DebtClient(
      uuid: _uuid.v4(),
      name: name.trim(),
      phone: phone.trim(),
      comment: comment.trim(),
    );
    await db.insert(
      mysqlMirrorTable('debt_clients'),
      {
        'uuid': client.uuid,
        'name': client.name,
        'phone': client.phone,
        'comment': client.comment,
        'created_at': now,
        'last_modified': now,
        'is_deleted': 0,
        'sync_status': 'pending',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return client;
  }

  /// Applies the same side effects the Windows `accept_payment` writes:
  /// client points, a transactions row, cash/card money movements and a debt
  /// record for the unpaid rest.
  Future<void> applyPayment({
    required String checkUuid,
    required PaymentDetails payment,
    required DateTime moment,
  }) async {
    final db = await _database.database;
    final now = _mysqlDate(moment);

    await db.transaction((txn) async {
      final client = payment.client;
      if (client != null) {
        final rows = await txn.query(
          mysqlMirrorTable('clients'),
          columns: ['points'],
          where: 'uuid = ?',
          whereArgs: [client.uuid],
          limit: 1,
        );
        final current = rows.isEmpty ? client.points : _asInt(rows.first['points']);
        final updated = math.max(
          0,
          current + payment.pointsEarned - payment.pointsSpent,
        );
        await txn.update(
          mysqlMirrorTable('clients'),
          {
            'points': updated,
            'last_modified': now,
            'sync_status': 'pending',
          },
          where: 'uuid = ?',
          whereArgs: [client.uuid],
        );
      }

      await txn.insert(
        mysqlMirrorTable('transactions'),
        {
          'uuid': _uuid.v4(),
          'client_id': client?.remoteId,
          'date': now,
          'amount': payment.totalAmount,
          'points_earned': payment.pointsEarned,
          'points_spent': payment.pointsSpent,
          'payment_method': payment.methodLabel,
          'last_modified': now,
          'is_deleted': 0,
          'sync_status': 'pending',
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      if (payment.cashAmount > 0) {
        await _addMoneyMovement(
          txn,
          amount: payment.cashAmount,
          method: 'Наличные',
          description: 'Продажа (наличные)',
          moment: now,
        );
      }
      if (payment.cardAmount > 0) {
        await _addMoneyMovement(
          txn,
          amount: payment.cardAmount,
          method: 'Карта',
          description: 'Продажа (карта)',
          moment: now,
        );
      }

      final debtor = payment.debtClient;
      if (payment.debtAmount > 0 && debtor != null) {
        await txn.insert(
          mysqlMirrorTable('dolgi'),
          {
            'uuid': _uuid.v4(),
            'klient_id': null,
            'klient_fio': debtor.name,
            'phone': debtor.phone,
            'comment': debtor.comment,
            'cheki_uuid': checkUuid,
            'summa': payment.debtAmount,
            'data': now,
            'last_modified': now,
            'is_deleted': 0,
            'sync_status': 'pending',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> _addMoneyMovement(
    DatabaseExecutor txn, {
    required double amount,
    required String method,
    required String description,
    required String moment,
  }) {
    return txn.insert(
      mysqlMirrorTable('dengi_dvizhenie'),
      {
        'uuid': _uuid.v4(),
        'data': moment,
        'tip_operaci': 'Приход',
        'summa': amount,
        'sposob': method,
        'opisanie': description,
        'istochnik': 'Продажа',
        'last_modified': moment,
        'is_deleted': 0,
        'sync_status': 'pending',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static int _asInt(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  static String _mysqlDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  }
}
