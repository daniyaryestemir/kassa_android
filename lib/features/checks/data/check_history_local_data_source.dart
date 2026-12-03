import 'dart:convert';

import '../../../core/database/app_database.dart';
import 'check_history_models.dart';

/// Builds the same sales history as the Windows `istoria_prodazh.py`:
/// checks of the period from the MySQL mirror, unpaid amounts from `dolgi`,
/// and checks that have not reached MySQL yet from the offline queue.
class CheckHistoryLocalDataSource {
  CheckHistoryLocalDataSource({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<CheckHistoryEntry?> loadCheckByUuid({
    required String uuid,
    required DateTime date,
  }) async {
    final id = uuid.trim();
    if (id.isEmpty) return null;
    final entries = await loadChecks(dateFrom: date, dateTo: date);
    for (final entry in entries) {
      if (entry.uuid == id) return entry;
    }
    return null;
  }

  Future<List<CheckHistoryEntry>> loadChecks({
    required DateTime dateFrom,
    required DateTime dateTo,
  }) async {
    final db = await _database.database;
    final from = _dateOnly(dateFrom);
    final to = _dateOnly(dateTo);

    final mirrorRows = await db.rawQuery(
      '''
      SELECT uuid, data, tovary, summa, oplata, nalichnye, karta, dolg,
             klient_dolg, spent_bonuses, sdacha, total_gross_profit, is_deleted
      FROM mysql_cheki
      WHERE substr(data, 1, 10) BETWEEN ? AND ?
      ''',
      [from, to],
    );

    final localRows = await db.rawQuery(
      '''
      SELECT uuid, data, payload_json, items_json, sale_mode, summa, oplata,
             sync_status
      FROM local_checks
      WHERE is_deleted = 0 AND substr(data, 1, 10) BETWEEN ? AND ?
      ''',
      [from, to],
    );

    final debtRows = await db.rawQuery(
      '''
      SELECT cheki_uuid, MAX(klient_fio) AS klient_fio, SUM(summa) AS summa
      FROM mysql_dolgi
      WHERE COALESCE(is_deleted, 0) = 0 AND substr(data, 1, 10) BETWEEN ? AND ?
      GROUP BY cheki_uuid
      ''',
      [from, to],
    );

    final debts = <String, Map<String, Object?>>{};
    for (final row in debtRows) {
      final uuid = row['cheki_uuid']?.toString() ?? '';
      if (uuid.isNotEmpty) {
        debts[uuid] = row;
      }
    }

    final localById = <String, Map<String, Object?>>{};
    for (final row in localRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isNotEmpty) {
        localById[uuid] = row;
      }
    }

    final entries = <CheckHistoryEntry>[];
    final mirrorUuids = <String>{};

    for (final row in mirrorRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isNotEmpty) {
        mirrorUuids.add(uuid);
      }
      if (_asInt(row['is_deleted']) == 1) {
        continue;
      }

      final local = localById[uuid];
      final payload = _decodePayload(local?['payload_json']);
      final saleMode = _saleMode(local, payload);
      final items = _decodeItems(row['tovary'], saleMode);
      final total = _asDouble(row['summa']);
      final debtInfo = debts[uuid];
      final payments = _paymentValues(
        cash: _asDouble(row['nalichnye']),
        card: _asDouble(row['karta']),
        change: _asDouble(row['sdacha']),
        bonuses: _asDouble(row['spent_bonuses']),
        debt: _asDouble(row['dolg']),
        payload: payload,
        method: row['oplata']?.toString() ?? local?['oplata']?.toString() ?? '',
        total: total,
      );

      entries.add(
        CheckHistoryEntry(
          uuid: uuid,
          date: row['data']?.toString() ?? local?['data']?.toString() ?? '',
          total: total,
          cash: payments.cash,
          card: payments.card,
          change: payments.change,
          bonuses: payments.bonuses,
          debt: debtInfo == null
              ? payments.debt
              : _asDouble(debtInfo['summa']),
          debtorName: debtInfo == null
              ? (row['klient_dolg']?.toString().trim().isNotEmpty ?? false
                  ? row['klient_dolg'].toString()
                  : payload['client_debt']?.toString() ?? '')
              : debtInfo['klient_fio']?.toString() ?? '',
          paymentMethod:
              row['oplata']?.toString() ?? local?['oplata']?.toString() ?? '',
          profit: items.isEmpty
              ? _asDouble(row['total_gross_profit'])
              : _itemsProfit(items),
          items: items,
          pendingSync:
              local != null && local['sync_status']?.toString() != 'synced',
        ),
      );
    }

    for (final row in localRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isEmpty || mirrorUuids.contains(uuid)) {
        continue;
      }

      final payload = _decodePayload(row['payload_json']);
      final saleMode = _saleMode(row, payload);
      final rawItems = _asList(payload['items']);
      final items = rawItems.isEmpty
          ? _decodeItems(row['items_json'], saleMode)
          : _decodeItems(rawItems, saleMode);
      final total = _asDouble(row['summa']);
      final payments = _paymentValues(
        cash: _asDouble(payload['cash_amount']),
        card: _asDouble(payload['card_amount']),
        change: _asDouble(payload['change_amount']),
        bonuses: _asDouble(payload['bonus_amount']),
        debt: _asDouble(payload['debt_amount']),
        payload: payload,
        method: row['oplata']?.toString() ?? '',
        total: total,
      );

      entries.add(
        CheckHistoryEntry(
          uuid: uuid,
          date: row['data']?.toString() ?? '',
          total: total,
          cash: payments.cash,
          card: payments.card,
          change: payments.change,
          bonuses: payments.bonuses,
          debt: payments.debt,
          debtorName: payload['client_debt']?.toString() ?? '',
          paymentMethod: row['oplata']?.toString() ?? '',
          profit: _itemsProfit(items),
          items: items,
          pendingSync: row['sync_status']?.toString() != 'synced',
        ),
      );
    }

    entries.sort((a, b) {
      final left = a.dateTime;
      final right = b.dateTime;
      if (left == null && right == null) return 0;
      if (left == null) return 1;
      if (right == null) return -1;
      return right.compareTo(left);
    });

    return entries;
  }

  /// Checks created before the payment screen stored only the payment method
  /// and the total, so the amounts are rebuilt from the method when all
  /// payment columns are empty.
  static ({double cash, double card, double change, double bonuses, double debt})
      _paymentValues({
    required double cash,
    required double card,
    required double change,
    required double bonuses,
    required double debt,
    required Map<String, dynamic> payload,
    required String method,
    required double total,
  }) {
    if (cash == 0 && card == 0 && debt == 0 && bonuses == 0 && change == 0) {
      cash = _asDouble(payload['cash_amount']);
      card = _asDouble(payload['card_amount']);
      debt = _asDouble(payload['debt_amount']);
      bonuses = _asDouble(payload['bonus_amount']);
      change = _asDouble(payload['change_amount']);
    }
    if (cash == 0 && card == 0 && debt == 0 && bonuses == 0 && total > 0) {
      switch (_normalizeMethod(method)) {
        case 'cash':
          cash = total;
        case 'card':
          card = total;
        case 'debt':
          debt = total;
        case 'bonus':
          bonuses = total;
      }
    }
    return (cash: cash, card: card, change: change, bonuses: bonuses, debt: debt);
  }

  static String _normalizeMethod(String raw) {
    final text = raw.trim().toLowerCase();
    return _methodAliases[text] ?? text;
  }

  static const _methodAliases = <String, String>{
    'наличные': 'cash',
    'карта': 'card',
    'смешанный': 'mixed',
    'в долг': 'debt',
    'бонус': 'bonus',
  };

  static String _saleMode(
    Map<String, Object?>? row,
    Map<String, dynamic> payload,
  ) {
    final rowMode = row?['sale_mode']?.toString() ?? '';
    if (rowMode.isNotEmpty) return rowMode;
    final payloadMode = payload['sale_mode']?.toString() ?? '';
    return payloadMode.isNotEmpty ? payloadMode : 'retail';
  }

  static List<CheckHistoryItem> _decodeItems(Object? value, String saleMode) {
    final raw = _asList(value);
    final items = <CheckHistoryItem>[];
    for (final item in raw) {
      final name = (item['product_name'] ?? item['name'] ?? '').toString().trim();
      final quantity = _asDouble(item['quantity']);
      if (name.isEmpty && quantity == 0) continue;
      items.add(
        CheckHistoryItem(
          name: name,
          quantity: quantity,
          salePrice: _salePrice(item, saleMode),
          costPrice: _asDouble(item['cost_price'] ?? item['purchase_price']),
        ),
      );
    }
    return items;
  }

  static double _salePrice(Map<String, dynamic> item, String saleMode) {
    final explicit = item['sale_price'];
    if (explicit != null && '$explicit'.trim().isNotEmpty) {
      return _asDouble(explicit);
    }
    final price = saleMode == 'wholesale'
        ? item['wholesale_price'] ?? item['retail_price']
        : item['retail_price'] ?? item['wholesale_price'];
    return _asDouble(price);
  }

  static double _itemsProfit(List<CheckHistoryItem> items) =>
      items.fold<double>(0, (sum, item) => sum + item.profit);

  static List<Map<String, dynamic>> _asList(Object? value) {
    dynamic decoded = value;
    if (decoded is String) {
      if (decoded.trim().isEmpty) return const [];
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {
        return const [];
      }
    } else if (decoded is List<int>) {
      try {
        decoded = jsonDecode(utf8.decode(decoded));
      } catch (_) {
        return const [];
      }
    }
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  static Map<String, dynamic> _decodePayload(Object? value) {
    if (value is! String || value.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(value);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const <String, dynamic>{};
    } catch (_) {
      return const {};
    }
  }

  static double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    final text = value?.toString().replaceAll(',', '.') ?? '';
    return double.tryParse(text) ?? 0;
  }

  static int _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}
