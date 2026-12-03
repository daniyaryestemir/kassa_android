import 'dart:convert';

import '../../../core/database/app_database.dart';
import 'dashboard_models.dart';

/// Builds the main menu summary from the local MySQL mirror plus checks that
/// have not reached MySQL yet. The calculation follows the Windows dashboard:
/// sales are check totals, profit is item margin minus spent bonuses, and
/// payments are taken from the payment columns of each check.
class DashboardLocalDataSource {
  DashboardLocalDataSource({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  static const _chartDays = 30;

  Future<DashboardDataModel> buildDashboard() async {
    final db = await _database.database;
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final monthStart = DateTime.utc(now.year, now.month, 1);
    final yesterday = today.subtract(const Duration(days: 1));
    final prevMonthStart = DateTime.utc(now.year, now.month - 1, 1);
    final prevMonthEnd = monthStart.subtract(const Duration(days: 1));
    final chartStart = today.subtract(const Duration(days: _chartDays - 1));
    var queryStart = chartStart.isBefore(monthStart) ? chartStart : monthStart;
    if (prevMonthStart.isBefore(queryStart)) {
      queryStart = prevMonthStart;
    }
    final from = _dateOnly(queryStart);
    final to = _dateOnly(today);

    final mirrorRows = await db.rawQuery(
      '''
      SELECT uuid, data, tovary, summa, oplata, nalichnye, karta, dolg,
             spent_bonuses, sdacha, is_deleted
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

    final stockRows = await db.rawQuery(
      '''
      SELECT
        COUNT(*) AS products_count,
        COALESCE(SUM(kolichestvo * tsena_zakupki), 0) AS stock_cost,
        COALESCE(SUM(CASE WHEN kolichestvo <= 5 THEN 1 ELSE 0 END), 0)
          AS low_stock_count
      FROM products
      WHERE COALESCE(is_deleted, 0) = 0
      ''',
    );

    final lowStockRows = await db.rawQuery(
      '''
      SELECT nazvanie, kolichestvo, tsena_prodazhi
      FROM products
      WHERE COALESCE(is_deleted, 0) = 0 AND COALESCE(kolichestvo, 0) <= 5
      ORDER BY kolichestvo ASC, nazvanie COLLATE NOCASE ASC
      LIMIT 5
      ''',
    );

    final localById = <String, Map<String, Object?>>{};
    for (final row in localRows) {
      final uuid = row['uuid']?.toString() ?? '';
      if (uuid.isNotEmpty) {
        localById[uuid] = row;
      }
    }

    final checks = <_DashboardCheck>[];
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
      final localSaleMode = local?['sale_mode']?.toString() ?? '';
      final cash = _asDouble(row['nalichnye']) - _asDouble(row['sdacha']);
      final card = _asDouble(row['karta']);
      final debt = _asDouble(row['dolg']);
      final bonus = _asDouble(row['spent_bonuses']);
      final day = _dayFrom(row['data'], today);
      checks.add(
        _DashboardCheck(
          uuid: uuid,
          createdAt: _dateTimeFrom(row['data'], day),
          day: day,
          total: _asDouble(row['summa']),
          items: _decodeItems(row['tovary']),
          saleMode: localSaleMode.isEmpty ? 'retail' : localSaleMode,
          paymentMethod: _paymentMethod(
            row['oplata']?.toString() ?? '',
            cash: cash,
            card: card,
            debt: debt,
            bonus: bonus,
          ),
          cash: cash,
          card: card,
          debt: debt,
          bonus: bonus,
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

      final rowSaleMode = row['sale_mode']?.toString() ?? '';
      final payloadSaleMode = payload['sale_mode']?.toString() ?? '';
      final saleMode = rowSaleMode.isNotEmpty
          ? rowSaleMode
          : payloadSaleMode.isNotEmpty
              ? payloadSaleMode
              : 'retail';

      final cash =
          _asDouble(payload['cash_amount']) - _asDouble(payload['change_amount']);
      final card = _asDouble(payload['card_amount']);
      final debt = _asDouble(payload['debt_amount']);
      final bonus = _asDouble(payload['bonus_amount']);
      final day = _dayFrom(row['data'], today);
      checks.add(
        _DashboardCheck(
          uuid: uuid,
          createdAt: _dateTimeFrom(row['data'], day),
          day: day,
          total: _asDouble(row['summa']),
          items: items,
          saleMode: saleMode,
          paymentMethod: _paymentMethod(
            row['oplata']?.toString() ??
                payload['payment_method']?.toString() ??
                '',
            cash: cash,
            card: card,
            debt: debt,
            bonus: bonus,
          ),
          cash: cash,
          card: card,
          debt: debt,
          bonus: bonus,
        ),
      );
    }

    final daySales = List<double>.filled(_chartDays, 0);
    final dayProfit = List<double>.filled(_chartDays, 0);
    final productMap = <String, _TopProductAccumulator>{};

    var todaySales = 0.0;
    var todayProfit = 0.0;
    var todayChecks = 0;
    var todayItems = 0.0;
    var todayCash = 0.0;
    var todayCard = 0.0;
    var todayDebt = 0.0;
    var todayBonus = 0.0;
    var yesterdaySales = 0.0;
    var yesterdayProfit = 0.0;
    var yesterdayCash = 0.0;
    var yesterdayCard = 0.0;
    var monthSales = 0.0;
    var monthProfit = 0.0;
    var monthChecks = 0;
    var prevMonthSales = 0.0;
    var prevMonthProfit = 0.0;
    var prevMonthCash = 0.0;
    var prevMonthCard = 0.0;

    for (final check in checks) {
      var itemsQuantity = 0.0;
      var itemsProfit = 0.0;
      final includeInTop = !check.day.isBefore(chartStart);

      for (final item in check.items) {
        final quantity = _asDouble(item['quantity']);
        final cost = _asDouble(item['cost_price']);
        final sale = _salePrice(item, check.saleMode);
        final itemProfit = (sale - cost) * quantity;

        itemsQuantity += quantity;
        itemsProfit += itemProfit;

        if (!includeInTop) {
          continue;
        }
        var name = item['product_name']?.toString().trim() ?? '';
        if (name.isEmpty) {
          name = item['name']?.toString().trim() ?? '';
        }
        if (name.isEmpty) {
          continue;
        }
        final product =
            productMap.putIfAbsent(name, () => _TopProductAccumulator(name));
        product.quantity += quantity;
        product.revenue += sale * quantity;
        product.profit += itemProfit;
      }

      final profit = itemsProfit - check.bonus;
      check.itemsQuantity = itemsQuantity;

      if (check.day == today) {
        todaySales += check.total;
        todayProfit += profit;
        todayChecks++;
        todayItems += itemsQuantity;
        todayCash += check.cash;
        todayCard += check.card;
        todayDebt += check.debt;
        todayBonus += check.bonus;
      }

      if (check.day == yesterday) {
        yesterdaySales += check.total;
        yesterdayProfit += profit;
        yesterdayCash += check.cash;
        yesterdayCard += check.card;
      }

      if (!check.day.isBefore(monthStart)) {
        monthSales += check.total;
        monthProfit += profit;
        monthChecks++;
      }

      if (!check.day.isBefore(prevMonthStart) &&
          !check.day.isAfter(prevMonthEnd)) {
        prevMonthSales += check.total;
        prevMonthProfit += profit;
        prevMonthCash += check.cash;
        prevMonthCard += check.card;
      }

      final dayIndex = check.day.difference(chartStart).inDays;
      if (dayIndex >= 0 && dayIndex < _chartDays) {
        daySales[dayIndex] += check.total;
        dayProfit[dayIndex] += profit;
      }
    }

    final daily = List<DashboardDailyPoint>.generate(_chartDays, (index) {
      final date = chartStart.add(Duration(days: index));
      return DashboardDailyPoint(
        date: date,
        sales: daySales[index],
        profit: dayProfit[index],
      );
    });

    final topProducts = productMap.values
        .map(
          (product) => DashboardTopProductModel(
            name: product.name,
            quantity: product.quantity,
            revenue: product.revenue,
            profit: product.profit,
          ),
        )
        .toList()
      ..sort((a, b) {
        final byQuantity = b.quantity.compareTo(a.quantity);
        return byQuantity != 0
            ? byQuantity
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final lowStockProducts = lowStockRows
        .map(
          (row) => DashboardLowStockProductModel(
            name: row['nazvanie']?.toString().trim() ?? '',
            stock: _asDouble(row['kolichestvo']),
            retailPrice: _asDouble(row['tsena_prodazhi']),
          ),
        )
        .where((product) => product.name.isNotEmpty)
        .toList(growable: false);

    final sortedChecks = List<_DashboardCheck>.from(checks)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final recentChecks = sortedChecks
        .take(5)
        .map(
          (check) => DashboardRecentCheckModel(
            uuid: check.uuid,
            createdAt: check.createdAt,
            total: check.total,
            paymentMethod: check.paymentMethod,
            itemsCount: check.itemsQuantity.round(),
          ),
        )
        .toList(growable: false);

    final stockRow =
        stockRows.isNotEmpty ? stockRows.first : const <String, Object?>{};

    return DashboardDataModel(
      stats: DashboardStatsModel(
        todaySalesTotal: todaySales,
        todayProfitTotal: todayProfit,
        todayChecksCount: todayChecks,
        todayAverageCheck: todayChecks == 0 ? 0 : todaySales / todayChecks,
        todayItemsQuantity: todayItems,
        yesterdaySalesTotal: yesterdaySales,
        yesterdayProfitTotal: yesterdayProfit,
        monthSalesTotal: monthSales,
        monthProfitTotal: monthProfit,
        monthChecksCount: monthChecks,
        prevMonthSalesTotal: prevMonthSales,
        prevMonthProfitTotal: prevMonthProfit,
        todayCashTotal: todayCash,
        todayCardTotal: todayCard,
        todayDebtTotal: todayDebt,
        todayBonusTotal: todayBonus,
        yesterdayCashTotal: yesterdayCash,
        yesterdayCardTotal: yesterdayCard,
        prevMonthCashTotal: prevMonthCash,
        prevMonthCardTotal: prevMonthCard,
        stockCostTotal: _asDouble(stockRow['stock_cost']),
        productsCount: _asInt(stockRow['products_count']),
        lowStockCount: _asInt(stockRow['low_stock_count']),
      ),
      daily: List.unmodifiable(daily),
      topProducts: List.unmodifiable(topProducts),
      lowStockProducts: lowStockProducts,
      recentChecks: recentChecks,
      updatedAt: DateTime.now(),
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

  static String _paymentMethod(
    String raw, {
    required double cash,
    required double card,
    required double debt,
    required double bonus,
  }) {
    final normalized = raw.trim().toLowerCase();
    if (normalized.isNotEmpty) {
      return _paymentAliases[normalized] ?? normalized;
    }
    if (bonus > 0 && cash <= 0 && card <= 0 && debt <= 0) {
      return 'bonus';
    }
    if (cash > 0 && card > 0) {
      return 'mixed';
    }
    if (card > 0 && cash <= 0 && debt <= 0) {
      return 'card';
    }
    if (debt > 0 && cash <= 0 && card <= 0) {
      return 'debt';
    }
    if (cash > 0) {
      return 'cash';
    }
    return '';
  }

  /// Windows writes the dialog labels into `cheki.oplata`; local pending
  /// checks use the short keys.
  static const _paymentAliases = <String, String>{
    'наличные': 'cash',
    'карта': 'card',
    'смешанный': 'mixed',
    'в долг': 'debt',
    'бонус': 'bonus',
  };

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

  static DateTime _dayFrom(Object? value, DateTime fallback) {
    final text = value?.toString().trim() ?? '';
    final parsed =
        text.length >= 10 ? DateTime.tryParse(text.substring(0, 10)) : null;
    if (parsed == null) {
      return fallback;
    }
    return DateTime.utc(parsed.year, parsed.month, parsed.day);
  }

  static DateTime _dateTimeFrom(Object? value, DateTime fallbackDay) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) {
      return DateTime(
        fallbackDay.year,
        fallbackDay.month,
        fallbackDay.day,
      );
    }
    final parsed = DateTime.tryParse(text.replaceFirst(' ', 'T'));
    return parsed ??
        DateTime(
          fallbackDay.year,
          fallbackDay.month,
          fallbackDay.day,
        );
  }

  static double _asDouble(Object? value) {
    if (value is num) {
      return value.toDouble();
    }
    final text = value?.toString().replaceAll(',', '.') ?? '';
    return double.tryParse(text) ?? 0;
  }

  static int _asInt(Object? value) {
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  Future<void> saveRemoteDashboard(Map<String, dynamic> dashboard) async {
    final db = await _database.database;
    final now = DateTime.now().toIso8601String();
    await db.rawInsert(
      '''
      INSERT OR REPLACE INTO dashboard_cache (scope, payload_json, updated_at)
      VALUES (?, ?, ?)
      ''',
      [
        'main',
        jsonEncode({
          'stats': dashboard['stats'],
          'recent_receipts': dashboard['recent_receipts'],
          'top_products': dashboard['top_products'],
          'updated_at': now,
        }),
        now,
      ],
    );
  }
}

class _DashboardCheck {
  _DashboardCheck({
    required this.uuid,
    required this.createdAt,
    required this.day,
    required this.total,
    required this.items,
    required this.saleMode,
    required this.paymentMethod,
    required this.cash,
    required this.card,
    required this.debt,
    required this.bonus,
  });

  final String uuid;
  final DateTime createdAt;
  final DateTime day;
  final double total;
  final List<Map<String, dynamic>> items;
  final String saleMode;
  final String paymentMethod;
  final double cash;
  final double card;
  final double debt;
  final double bonus;
  double itemsQuantity = 0;
}

class _TopProductAccumulator {
  _TopProductAccumulator(this.name);

  final String name;
  double quantity = 0;
  double revenue = 0;
  double profit = 0;
}
