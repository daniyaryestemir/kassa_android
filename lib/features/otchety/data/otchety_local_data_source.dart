import 'dart:convert';

import '../../../core/database/app_database.dart';
import 'otchety_models.dart';

/// Builds the same sales report as the Windows app (otchet.py):
/// checks for the period are grouped by product name, and payments are
/// summed from the check row.
///
/// Checks are taken from the local MySQL mirror so that sales from every
/// device are included. Checks that have not reached MySQL yet are added
/// from the local offline queue and deduplicated by uuid.
class OtchetyLocalDataSource {
  OtchetyLocalDataSource({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<OtchetyReport> buildReport({
    required DateTime dateFrom,
    required DateTime dateTo,
  }) async {
    final db = await _database.database;
    final from = _dateOnly(dateFrom);
    final to = _dateOnly(dateTo);

    final mirrorRows = await db.rawQuery(
      '''
      SELECT uuid, data, tovary, nalichnye, karta, dolg
      FROM mysql_cheki
      WHERE substr(data, 1, 10) BETWEEN ? AND ?
      ''',
      [from, to],
    );

    final localRows = await db.rawQuery(
      '''
      SELECT uuid, data, payload_json, items_json, sale_mode, summa, oplata
      FROM local_checks
      WHERE is_deleted = 0 AND substr(data, 1, 10) BETWEEN ? AND ?
      ''',
      [from, to],
    );

    final localById = <String, Map<String, Object?>>{};
    for (final row in localRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isNotEmpty) {
        localById[uuid] = row;
      }
    }

    final checks = <_CheckData>[];
    final mirrorUuids = <String>{};

    for (final row in mirrorRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isNotEmpty) {
        mirrorUuids.add(uuid);
      }
      final local = localById[uuid];
      checks.add(
        _CheckData(
          items: _decodeItems(row['tovary']),
          saleMode: local?['sale_mode']?.toString() ?? 'retail',
          cash: _asDouble(row['nalichnye']),
          card: _asDouble(row['karta']),
          debt: _asDouble(row['dolg']),
        ),
      );
    }

    for (final row in localRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (mirrorUuids.contains(uuid)) {
        continue;
      }
      final payload = _decodePayload(row['payload_json']);
      var items = _decodeItems(payload['items']);
      if (items.isEmpty) {
        items = _decodeItems(row['items_json']);
      }
      final payloadSaleMode = payload['sale_mode']?.toString() ?? '';
      final rowSaleMode = row['sale_mode']?.toString() ?? '';
      final saleMode = rowSaleMode.isNotEmpty
          ? rowSaleMode
          : payloadSaleMode.isNotEmpty
              ? payloadSaleMode
              : 'retail';

      var cash = _asDouble(payload['cash_amount']);
      var card = _asDouble(payload['card_amount']);
      var debt = _asDouble(payload['debt_amount']);
      if (cash == 0 && card == 0 && debt == 0) {
        final total = _asDouble(row['summa']);
        switch (row['oplata']?.toString()) {
          case 'cash':
            cash = total;
          case 'card':
            card = total;
          case 'debt':
            debt = total;
        }
      }

      checks.add(
        _CheckData(
          items: items,
          saleMode: saleMode,
          cash: cash,
          card: card,
          debt: debt,
        ),
      );
    }

    final byName = <String, _ProductAggregate>{};
    var cashTotal = 0.0;
    var cardTotal = 0.0;
    var debtTotal = 0.0;

    for (final check in checks) {
      cashTotal += check.cash;
      cardTotal += check.card;
      debtTotal += check.debt;

      for (final item in check.items) {
        final name = item['product_name']?.toString().trim() ?? '';
        if (name.isEmpty) {
          continue;
        }
        final quantity = _asDouble(item['quantity']);
        final cost = _asDouble(item['cost_price']);
        final sale = _salePrice(item, check.saleMode);
        final aggregate =
            byName.putIfAbsent(name, () => _ProductAggregate(name));
        aggregate.quantity += quantity;
        aggregate.totalCost += quantity * cost;
        aggregate.totalSale += quantity * sale;
      }
    }

    final rows = byName.values
        .map(
          (aggregate) => OtchetyRow(
            name: aggregate.name,
            quantity: aggregate.quantity,
            totalCost: aggregate.totalCost,
            totalSale: aggregate.totalSale,
          ),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    var totalCost = 0.0;
    var totalSale = 0.0;
    for (final row in rows) {
      totalCost += row.totalCost;
      totalSale += row.totalSale;
    }

    return OtchetyReport(
      dateFrom: DateTime(dateFrom.year, dateFrom.month, dateFrom.day),
      dateTo: DateTime(dateTo.year, dateTo.month, dateTo.day),
      rows: List.unmodifiable(rows),
      totalCost: totalCost,
      totalSale: totalSale,
      totalProfit: totalSale - totalCost,
      cashTotal: cashTotal,
      cardTotal: cardTotal,
      debtTotal: debtTotal,
      checksCount: checks.length,
    );
  }

  static double _salePrice(Map<String, dynamic> item, String saleMode) {
    final explicit = item['sale_price'];
    if (explicit != null) {
      return _asDouble(explicit);
    }
    final price = saleMode == 'wholesale'
        ? item['wholesale_price'] ?? item['retail_price']
        : item['retail_price'] ?? item['wholesale_price'];
    return _asDouble(price);
  }

  static List<Map<String, dynamic>> _decodeItems(Object? value) {
    dynamic decoded = value;
    if (decoded is String) {
      if (decoded.trim().isEmpty) {
        return const [];
      }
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

    if (decoded is! List) {
      return const [];
    }
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  static Map<String, dynamic> _decodePayload(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      return const {};
    }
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
    if (value is num) {
      return value.toDouble();
    }
    final text = value?.toString().replaceAll(',', '.') ?? '';
    return double.tryParse(text) ?? 0;
  }

  static String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}

class _CheckData {
  const _CheckData({
    required this.items,
    required this.saleMode,
    required this.cash,
    required this.card,
    required this.debt,
  });

  final List<Map<String, dynamic>> items;
  final String saleMode;
  final double cash;
  final double card;
  final double debt;
}

class _ProductAggregate {
  _ProductAggregate(this.name);

  final String name;
  double quantity = 0;
  double totalCost = 0;
  double totalSale = 0;
}
