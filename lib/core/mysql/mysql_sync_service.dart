import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/sync_state_store.dart';
import '../utils/formatters.dart';
import 'mysql_client.dart';
import 'mysql_tables.dart';
import '../sync/sync_progress.dart';

/// Chunk sizes of the Windows sync (SYNC_PUSH_BATCH_SIZE, SQLITE_STATUS_BATCH_SIZE).
const _pushBatchSize = 200;
const _statusBatchSize = 500;

/// Same DDL as database.py in the Windows app. The desktop creates it through
/// create_server_tables(); Android may sync before that, so it is created here.
const _komplektyTableDdl = '''
CREATE TABLE IF NOT EXISTS `tovar_komplekty` (
  id INT PRIMARY KEY AUTO_INCREMENT,
  uuid VARCHAR(36) UNIQUE,
  last_modified DATETIME,
  sync_status VARCHAR(100) DEFAULT 'pending',
  is_deleted BOOLEAN DEFAULT 0,
  tovar_uuid VARCHAR(36) NOT NULL,
  linked_uuid VARCHAR(36) NOT NULL,
  kolichestvo INT DEFAULT 1,
  INDEX idx_tovar_komplekty_tovar_uuid (tovar_uuid),
  FOREIGN KEY (tovar_uuid) REFERENCES tovary(uuid) ON DELETE CASCADE,
  FOREIGN KEY (linked_uuid) REFERENCES tovary(uuid) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci
''';

class MySqlSyncResult {
  const MySqlSyncResult({
    required this.tablesSynced,
    required this.productsSynced,
    required this.receiptsSynced,
    required this.checksSynced,
  });

  final int tablesSynced;
  final int productsSynced;
  final int receiptsSynced;
  final int checksSynced;
}

/// Mirrors the same MySQL tables and conflict rule used by the Windows app:
/// local pending rows win; otherwise the newest server row is stored locally.
class MySqlSyncService {
  MySqlSyncService({MySqlClient? client, AppDatabase? database})
      : _client = client ?? MySqlClient(),
        _database = database ?? AppDatabase.instance;

  final MySqlClient _client;
  final AppDatabase _database;
  final _uuid = const Uuid();

  Future<MySqlSyncResult> syncAll({
    void Function(int step, int totalSteps, String message)? onProgress,
    bool Function()? isCancellationRequested,
  }) async {
    void checkCancelled() {
      if (isCancellationRequested?.call() ?? false) {
        throw const SyncCancelledException();
      }
    }

    final totalSteps = mysqlTableFields.length + 4;
    void report(int step, String message) => onProgress?.call(
          step,
          totalSteps,
          message,
        );

    final db = await _database.database;
    return _client.withConnection((connection) async {
      report(0, 'Проверка таблиц на сервере');
      checkCancelled();
      final serverTables = await _serverTables(connection);
      if (!serverTables.contains('tovar_komplekty')) {
        try {
          await connection.query(_komplektyTableDdl);
          serverTables.add('tovar_komplekty');
        } catch (_) {
          // Fall through: the missing-table check below reports the problem.
        }
      }
      final missing = mysqlTableFields.keys
          .where((table) => !serverTables.contains(table))
          .toList();
      if (missing.isNotEmpty) {
        throw StateError('В MySQL отсутствуют таблицы: ${missing.join(', ')}');
      }

      report(1, 'Подготовка локальных изменений');
      await _stageAppChanges(db);
      var changed = 0;
      // `dolgi.cheki_uuid` has a foreign key to `cheki`, and checks are pushed
      // after the mirror tables, so debts can only be pushed once they exist.
      const deferredTables = {'dolgi'};
      for (final entry in mysqlTableFields.entries.indexed) {
        checkCancelled();
        final index = entry.$1;
        final table = entry.$2;
        if (deferredTables.contains(table.key)) continue;
        report(index + 2, 'Синхронизация: ${table.key}');
        changed +=
            await _syncMirrorTable(db, connection, table.key, table.value);
      }
      await db.transaction((transaction) async {
        await transaction.update('products', {'sync_status': 'synced'},
            where: "sync_status <> 'synced'");
        await transaction.update('receipts', {'sync_status': 'synced'},
            where: "sync_status <> 'synced'");
        await transaction.update('receipt_items', {'sync_status': 'synced'},
            where: "sync_status <> 'synced'");
      });
      checkCancelled();
      report(totalSteps - 3, 'Обновление товаров');
      final products = await _applyProducts(db);
      checkCancelled();
      report(totalSteps - 2, 'Обновление поступлений');
      final receipts = await _applyReceipts(db);
      checkCancelled();
      report(totalSteps - 1, 'Отправка чеков кассы');
      final checks = await _pushChecks(db, connection);
      for (final name in deferredTables) {
        checkCancelled();
        report(totalSteps, 'Синхронизация: $name');
        changed += await _syncMirrorTable(
          db,
          connection,
          name,
          mysqlTableFields[name]!,
        );
      }
      final now = DateTime.now().toIso8601String();
      final store = SyncStateStore(database: _database);
      await Future.wait([
        store.setSyncedAt('products', now),
        store.setSyncedAt('receipts', now),
        store.setSyncedAt('kassa_checks', now),
        store.setSyncedAt('dashboard', now),
      ]);
      return MySqlSyncResult(
        tablesSynced: changed,
        productsSynced: products,
        receiptsSynced: receipts,
        checksSynced: checks,
      );
    });
  }

  Future<Set<String>> _serverTables(TiDbConnection connection) async {
    final result = await connection.query('SHOW TABLES');
    return result.map((row) => row[0].toString()).toSet();
  }

  Future<void> _stageAppChanges(Database db) async {
    final now = DateTime.now().toIso8601String();
    final batch = db.batch();
    final products =
        await db.query('products', where: "sync_status <> 'synced'");
    final barcodeMirror = mysqlMirrorTable('dop_shtrih_kody');
    final mirrorBarcodes = <String, List<Map<String, Object?>>>{};
    final mirrorBarcodeRows = await db.query(barcodeMirror);
    for (final row in mirrorBarcodeRows) {
      final owner = row['tovar_uuid']?.toString() ?? '';
      if (owner.isEmpty) continue;
      (mirrorBarcodes[owner] ??= <Map<String, Object?>>[]).add(row);
    }
    // Old builds staged barcodes with a new uuid on every restage, so one
    // product+code pair may have several live rows. Hide the extras so the
    // deletion reaches MySQL and the duplicates stop coming back.
    for (final rows in mirrorBarcodes.values) {
      final seen = <String>{};
      for (final row in rows) {
        if (_asInt(row['is_deleted']) == 1) continue;
        final barcode = row['shtrih_kod']?.toString().trim() ?? '';
        if (barcode.isNotEmpty && seen.add(barcode)) continue;
        batch.update(
          barcodeMirror,
          {'is_deleted': 1, 'last_modified': now, 'sync_status': 'pending'},
          where: 'uuid = ?',
          whereArgs: [row['uuid']],
        );
      }
    }
    for (final product in products) {
      batch.insert(
          mysqlMirrorTable('tovary'),
          {
            'uuid': product['uuid'],
            'last_modified': product['last_modified'] ?? now,
            'is_deleted': product['is_deleted'] ?? 0,
            'nazvanie': product['nazvanie'],
            'kolichestvo': product['kolichestvo'],
            'tsena_zakupki': product['tsena_zakupki'],
            'tsena_prodazhi': product['tsena_prodazhi'],
            'tsena_optom': product['tsena_optom'],
            'category': product['category'] ?? '',
            'sync_status': 'pending',
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
      final productUuid = '${product['uuid']}';
      final rawBarcodes = product['barcodes_json']?.toString() ?? '[]';
      final decoded = jsonDecode(rawBarcodes);
      final barcodes = <String>{
        if (decoded is List)
          for (final value in decoded) '$value'.trim(),
      }..removeWhere((value) => value.isEmpty);
      // Reusing existing mirror rows keeps staging idempotent. Inserting a
      // fresh uuid for the same code on every restage pushed duplicates to
      // MySQL, and they came back as duplicated barcodes on the product.
      final kept = <String>{};
      for (final row in mirrorBarcodes[productUuid] ?? const []) {
        final barcode = row['shtrih_kod']?.toString().trim() ?? '';
        final isDeleted = _asInt(row['is_deleted']) == 1;
        if (barcodes.contains(barcode) && kept.add(barcode)) {
          if (isDeleted) {
            batch.update(
              barcodeMirror,
              {
                'is_deleted': 0,
                'last_modified': product['last_modified'] ?? now,
                'sync_status': 'pending',
              },
              where: 'uuid = ?',
              whereArgs: [row['uuid']],
            );
          }
        } else if (!isDeleted) {
          batch.update(
            barcodeMirror,
            {'is_deleted': 1, 'last_modified': now, 'sync_status': 'pending'},
            where: 'uuid = ?',
            whereArgs: [row['uuid']],
          );
        }
      }
      for (final barcode in barcodes.difference(kept)) {
        batch.insert(barcodeMirror, {
          'uuid': _uuid.v4(),
          'tovar_uuid': productUuid,
          'shtrih_kod': barcode,
          'last_modified': product['last_modified'] ?? now,
          'is_deleted': 0,
          'sync_status': 'pending',
        });
      }
    }
    final receipts =
        await db.query('receipts', where: "sync_status <> 'synced'");
    for (final receipt in receipts) {
      batch.insert(
          mysqlMirrorTable('postupleniya'),
          {
            'uuid': receipt['uuid'],
            'kontragent': receipt['kontragent'],
            'data': formatInvoiceDate(receipt['data']?.toString() ?? ''),
            'summa_postupleni': receipt['summa_postupleni'],
            'summa_prodazhi': receipt['summa_prodazhi'],
            'summa_optom': receipt['summa_optom'],
            'last_modified': receipt['last_modified'] ?? now,
            'is_deleted': receipt['is_deleted'] ?? 0,
            'sync_status': 'pending',
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    final items =
        await db.query('receipt_items', where: "sync_status <> 'synced'");
    for (final item in items) {
      batch.insert(
          mysqlMirrorTable('spisok_postupleniy'),
          {
            'uuid': item['uuid'],
            'postuplenie_uuid': item['receipt_uuid'],
            'nazvanie': item['nazvanie'],
            'kolichestvo': item['kolichestvo'],
            'tsena_zakupki': item['tsena_zakupki'],
            'tsena_prodazhi': item['tsena_prodazhi'],
            'tsena_optom': item['tsena_optom'],
            'last_modified': item['last_modified'] ?? now,
            'is_deleted': item['is_deleted'] ?? 0,
            'sync_status': 'pending',
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<int> _syncMirrorTable(Database db, TiDbConnection connection,
      String table, List<String> fields) async {
    final mirror = mysqlMirrorTable(table);
    await _pushMirrorRows(db, connection, table, fields, mirror);

    final result = await connection.query(
      'SELECT ${fields.map(_quote).join(', ')} FROM ${_quote(table)}',
    );

    // Windows reads the local table once and diffs in memory; asking SQLite
    // about every server row separately is what made Android crawl.
    final localColumns = ['uuid', 'last_modified', 'sync_status'];
    if (fields.contains('id')) localColumns.add('id');
    final localRows = await db.query(mirror, columns: localColumns);
    final localByUuid = <String, Map<String, Object?>>{};
    for (final row in localRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isNotEmpty) localByUuid[uuid] = row;
    }

    final remoteUuids = <String>{};
    final batch = db.batch();
    var changed = 0;
    for (final sourceRow in result) {
      final row = <String, Object?>{};
      for (var index = 0; index < fields.length; index++) {
        row[fields[index]] = _sqliteValue(sourceRow[index]);
      }
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isEmpty) continue;
      remoteUuids.add(uuid);
      final local = localByUuid[uuid];
      // Local pending edits win until the server confirms them; the pushed
      // rows were already stamped as synced above.
      if (local != null && _isPending(local['sync_status'])) continue;
      // A row inserted from this device carries no auto-increment id yet;
      // once the server has one, take it even though timestamps are equal.
      final idBackfill = fields.contains('id') &&
          _isBlank(local?['id']) &&
          !_isBlank(row['id']);
      if (local != null &&
          !idBackfill &&
          !_remoteIsNewer(
            _modifiedKey(row['last_modified']),
            _modifiedKey(local['last_modified']),
          )) {
        continue;
      }
      row['sync_status'] = 'synced';
      batch.insert(mirror, row, conflictAlgorithm: ConflictAlgorithm.replace);
      changed++;
    }

    // Rows removed on the server (for example, a quick button cleared in
    // Windows) must disappear locally as well. Pending local edits stay.
    final stale = <String>[];
    for (final entry in localByUuid.entries) {
      if (!_isPending(entry.value['sync_status']) &&
          !remoteUuids.contains(entry.key)) {
        stale.add(entry.key);
      }
    }
    for (var start = 0; start < stale.length; start += _statusBatchSize) {
      final chunk = _chunk(stale, start, _statusBatchSize);
      batch.delete(mirror,
          where: 'uuid IN (${_placeholders(chunk.length)})', whereArgs: chunk);
    }
    await batch.commit(noResult: true);
    return changed;
  }

  Future<void> _pushMirrorRows(Database db, TiDbConnection connection,
      String table, List<String> fields, String mirror) async {
    final pending = await db.query(mirror, where: "sync_status <> 'synced'");
    if (pending.isEmpty) return;

    // Points updated before the first pull have no remote id yet. Inserting
    // without it would create a duplicate client, so the ids are read from the
    // server in one query; an unknown client waits for the next sync.
    Map<String, Object?>? clientIds;
    if (table == 'clients' && pending.any((row) => _isBlank(row['id']))) {
      final remote =
          await connection.query('SELECT `uuid`, `id` FROM `clients`');
      clientIds = {for (final row in remote) '${row[0]}': row[1]};
    }

    final rows = <Map<String, Object?>>[];
    final resolvedIds = <String, Object?>{};
    for (final row in pending) {
      if (table == 'clients' && _isBlank(row['id'])) {
        final remoteId = clientIds?[row['uuid']?.toString() ?? ''];
        if (_isBlank(remoteId)) continue;
        row['id'] = remoteId;
        resolvedIds['${row['uuid']}'] = remoteId;
      }
      rows.add(row);
    }
    if (rows.isEmpty) return;

    if (resolvedIds.isNotEmpty) {
      final batch = db.batch();
      resolvedIds.forEach((uuid, id) {
        batch.update(mirror, {'id': id}, where: 'uuid = ?', whereArgs: [uuid]);
      });
      await batch.commit(noResult: true);
    }

    await _upsertRows(connection, table, fields, rows);
    // The rows are on the server. Without this the pull below would keep
    // skipping them, and every later sync would re-push stale values.
    await _markSynced(db, mirror, rows.map((row) => '${row['uuid']}'));
  }

  /// One statement per chunk instead of one per row, like upsert_sync_rows().
  Future<void> _upsertRows(TiDbConnection connection, String table,
      List<String> fields, List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    final columns = [...fields, 'sync_status'];
    final quotedColumns = columns.map(_quote).join(', ');
    final record = '(${_placeholders(columns.length)})';
    final assignments = [
      for (final field in fields.where((field) => field != 'uuid'))
        '${_quote(field)} = VALUES(${_quote(field)})',
      '`sync_status` = VALUES(`sync_status`)',
    ].join(', ');

    for (var start = 0; start < rows.length; start += _pushBatchSize) {
      final chunk = _chunk(rows, start, _pushBatchSize);
      final values = <Object?>[];
      for (final row in chunk) {
        for (final field in fields) {
          values.add(row[field]);
        }
        values.add('synced');
      }
      await connection.query(
        'INSERT INTO ${_quote(table)} ($quotedColumns) VALUES '
        '${List.filled(chunk.length, record).join(', ')} '
        'ON DUPLICATE KEY UPDATE $assignments',
        values,
      );
    }
  }

  Future<void> _markSynced(Database db, String table, Iterable<String> uuids,
      {Map<String, Object?> extra = const {}}) async {
    final list = uuids.where((uuid) => uuid.isNotEmpty).toList(growable: false);
    if (list.isEmpty) return;
    final batch = db.batch();
    for (var start = 0; start < list.length; start += _statusBatchSize) {
      final chunk = _chunk(list, start, _statusBatchSize);
      batch.update(table, {'sync_status': 'synced', ...extra},
          where: 'uuid IN (${_placeholders(chunk.length)})', whereArgs: chunk);
    }
    await batch.commit(noResult: true);
  }

  static List<T> _chunk<T>(List<T> items, int start, int size) => items.sublist(
      start, start + size > items.length ? items.length : start + size);

  static String _placeholders(int count) => List.filled(count, '?').join(', ');

  /// Same rule as has_local_changes() in the Windows sync_helpers: anything the
  /// server has not confirmed still counts as a local edit.
  static bool _isPending(Object? status) =>
      '${status ?? 'pending'}'.trim().toLowerCase() != 'synced';

  static bool _remoteIsNewer(String remote, String local) =>
      remote.isNotEmpty && (local.isEmpty || remote.compareTo(local) > 0);

  /// parse_datetime() equivalent: ISO and 'yyyy-MM-dd HH:mm:ss' spellings of
  /// the same instant must compare equal, so both reduce to digit strings.
  static String _modifiedKey(Object? value) {
    final raw = value is DateTime
        ? value.toIso8601String()
        : value?.toString().trim() ?? '';
    final digits = raw
        .split(RegExp('[^0-9]'))
        .where((part) => part.isNotEmpty)
        .take(6)
        .join();
    if (digits.length < 8) return '';
    return digits.padRight(14, '0').substring(0, 14);
  }

  static bool _isBlank(Object? value) =>
      value == null || '$value'.trim().isEmpty;

  Future<int> _applyProducts(Database db) async {
    final products = await db.query(mysqlMirrorTable('tovary'));
    final barcodeRows = await db.query(
      mysqlMirrorTable('dop_shtrih_kody'),
      where: 'is_deleted = 0',
    );
    final barcodes = <String, List<String>>{};
    for (final row in barcodeRows) {
      final productUuid = row['tovar_uuid']?.toString() ?? '';
      final barcode = row['shtrih_kod']?.toString().trim() ?? '';
      if (productUuid.isNotEmpty && barcode.isNotEmpty) {
        (barcodes[productUuid] ??= []).add(barcode);
      }
    }
    final batch = db.batch();
    batch.delete('products', where: "sync_status = 'synced'");
    for (final row in products) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isEmpty) continue;
      // Duplicates already stored on the server collapse into one here.
      final productBarcodes =
          <String>{...?barcodes[uuid]}.toList(growable: false);
      batch.insert(
          'products',
          {
            'uuid': uuid,
            'last_modified': row['last_modified']?.toString() ?? '',
            'sync_status': 'synced',
            'is_deleted': _asInt(row['is_deleted']),
            'nazvanie': row['nazvanie']?.toString() ?? '',
            'kolichestvo': _asDouble(row['kolichestvo']),
            'tsena_zakupki': _asDouble(row['tsena_zakupki']),
            'tsena_prodazhi': _asDouble(row['tsena_prodazhi']),
            'tsena_optom': _asDouble(row['tsena_optom']),
            'category': row['category']?.toString() ?? '',
            'primary_barcode':
                productBarcodes.isEmpty ? '' : productBarcodes.first,
            'barcodes_json': jsonEncode(productBarcodes),
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    return products.length;
  }

  Future<int> _applyReceipts(Database db) async {
    final receipts = await db.query(mysqlMirrorTable('postupleniya'));
    final items = await db.query(mysqlMirrorTable('spisok_postupleniy'));
    final batch = db.batch();
    batch.delete('receipt_items', where: "sync_status = 'synced'");
    batch.delete('receipts', where: "sync_status = 'synced'");
    for (final receipt in receipts) {
      final uuid = receipt['uuid']?.toString() ?? '';
      if (uuid.isEmpty) continue;
      batch.insert('receipts', {
        'uuid': uuid,
        'last_modified': receipt['last_modified']?.toString() ?? '',
        'sync_status': 'synced',
        'is_deleted': _asInt(receipt['is_deleted']),
        'kontragent': receipt['kontragent']?.toString() ?? '',
        'data': formatInvoiceDate(receipt['data']?.toString() ?? ''),
        'summa_postupleni': _asDouble(receipt['summa_postupleni']),
        'summa_prodazhi': _asDouble(receipt['summa_prodazhi']),
        'summa_optom': _asDouble(receipt['summa_optom']),
      });
    }
    for (final item in items) {
      final uuid = item['uuid']?.toString() ?? '';
      if (uuid.isEmpty) continue;
      final quantity = _asDouble(item['kolichestvo']);
      final cost = _asDouble(item['tsena_zakupki']);
      final retail = _asDouble(item['tsena_prodazhi']);
      batch.insert('receipt_items', {
        'uuid': uuid,
        'receipt_uuid': item['postuplenie_uuid']?.toString() ?? '',
        'last_modified': item['last_modified']?.toString() ?? '',
        'sync_status': 'synced',
        'is_deleted': _asInt(item['is_deleted']),
        'nazvanie': item['nazvanie']?.toString() ?? '',
        'kolichestvo': quantity,
        'tsena_zakupki': cost,
        'tsena_prodazhi': retail,
        'tsena_optom': _asDouble(item['tsena_optom']),
        'summa_zakupki': quantity * cost,
        'summa_prodazhi_itogo': quantity * retail,
      });
    }
    await batch.commit(noResult: true);
    return receipts.length;
  }

  Future<int> _pushChecks(Database db, TiDbConnection connection) async {
    final checks =
        await db.query('local_checks', where: "sync_status <> 'synced'");
    if (checks.isEmpty) return 0;
    // `cheki.klient_id` and `transactions.client_id` reference the numeric
    // auto-increment id of `clients`, not its uuid. One read beats a query
    // per check.
    final clientRows =
        await db.query(mysqlMirrorTable('clients'), columns: ['uuid', 'id']);
    final clientIds = <String, Object?>{};
    for (final row in clientRows) {
      final uuid = row['uuid']?.toString().trim() ?? '';
      if (uuid.isNotEmpty && !_isBlank(row['id'])) clientIds[uuid] = row['id'];
    }

    final now = DateTime.now();
    final rows = <Map<String, Object?>>[];
    for (final check in checks) {
      final payload = jsonDecode(check['payload_json']?.toString() ?? '{}');
      if (payload is! Map<String, dynamic>) continue;
      final saleMode = payload['sale_mode']?.toString() ?? 'retail';
      final items = (payload['items'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map>()
          .map((raw) {
        final item = Map<String, dynamic>.from(raw);
        // The Windows report and sales history read `sale_price` from every
        // check item; Android checks used to omit it and were skipped there.
        item.putIfAbsent(
          'sale_price',
          () => saleMode == 'wholesale'
              ? item['wholesale_price'] ?? item['retail_price'] ?? 0
              : item['retail_price'] ?? item['wholesale_price'] ?? 0,
        );
        return item;
      }).toList(growable: false);
      final clientUuid = payload['client_uuid']?.toString().trim() ?? '';
      rows.add({
        'uuid': check['uuid'],
        'data': _mysqlDateTime(check['data']),
        'tovary': jsonEncode(items),
        'summa': check['summa'],
        'oplata': _remotePaymentMethod(check['oplata']),
        'skidka': 0,
        'total_cost': 0,
        'total_gross_profit': 0,
        'nalichnye': payload['cash_amount'] ?? 0,
        'karta': payload['card_amount'] ?? 0,
        'dolg': payload['debt_amount'] ?? 0,
        'klient_dolg': payload['client_debt'] ?? '',
        'spent_bonuses': payload['bonus_amount'] ?? 0,
        'vnesennaya_summa': payload['paid_amount'] ?? 0,
        'sdacha': payload['change_amount'] ?? 0,
        'klient_id': clientIds[clientUuid] ?? payload['client_id'],
        'last_modified': _mysqlDateTime(now),
        'is_deleted': 0,
      });
    }
    await _upsertRows(connection, 'cheki', mysqlTableFields['cheki']!, rows);
    await _markSynced(
      db,
      'local_checks',
      rows.map((row) => '${row['uuid']}'),
      extra: {
        'last_attempt_at': now.toIso8601String(),
        'last_error': '',
      },
    );
    return rows.length;
  }

  static String _quote(String value) => '`${value.replaceAll('`', '``')}`';

  /// Windows stores the payment method as the dialog label, and reports group
  /// checks by it, so local `cash`/`card`/`mixed` values are translated.
  static String _remotePaymentMethod(Object? value) {
    final raw = value?.toString().trim() ?? '';
    switch (raw.toLowerCase()) {
      case 'cash':
      case 'наличные':
        return 'Наличные';
      case 'card':
      case 'карта':
        return 'Карта';
      case 'mixed':
      case 'смешанный':
        return 'Смешанный';
      case 'debt':
      case 'в долг':
        return 'В долг';
      case 'bonus':
      case 'бонус':
        return 'Бонус';
      default:
        return raw;
    }
  }

  /// MySQL stores check dates as 'yyyy-MM-dd HH:mm:ss' (Windows format).
  static String _mysqlDateTime(Object? value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '';
    final normalized = raw.replaceFirst('T', ' ');
    final dot = normalized.indexOf('.');
    return dot == -1 ? normalized : normalized.substring(0, dot);
  }

  static Object? _sqliteValue(Object? value) {
    if (value is DateTime) return value.toIso8601String();
    return value;
  }

  static int _asInt(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  static double _asDouble(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
}
