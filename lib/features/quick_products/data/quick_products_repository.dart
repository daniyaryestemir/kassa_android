import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/mysql/mysql_tables.dart';
import '../../nomenklatura/data/product_model.dart';
import '../../nomenklatura/data/products_local_data_source.dart';
import 'quick_product_slot.dart';

class QuickProductsRepository {
  QuickProductsRepository({
    AppDatabase? database,
    ProductsLocalDataSource? productsLocalDataSource,
  })  : _database = database ?? AppDatabase.instance,
        _productsLocalDataSource =
            productsLocalDataSource ?? ProductsLocalDataSource();

  final AppDatabase _database;
  final ProductsLocalDataSource _productsLocalDataSource;
  final _uuid = const Uuid();

  static final String _mirrorTable = mysqlMirrorTable('bistrie_tovary');

  Future<QuickProductsData> load() async {
    final db = await _database.database;
    final products = await _productsLocalDataSource.getProducts();
    final productsByUuid = {
      for (final product in products) product.uuid: product,
    };

    final rows = await db.query(_mirrorTable, where: 'position IS NOT NULL');
    final canonicalRows = <int, Map<String, Object?>>{};
    for (final row in rows) {
      final position =
          int.tryParse(row['position']?.toString().trim() ?? '');
      if (position == null ||
          position < 0 ||
          position >= quickProductsSlotCount) {
        continue;
      }
      final current = canonicalRows[position];
      if (current == null || _isPreferred(row, current)) {
        canonicalRows[position] = row;
      }
    }

    final slots = <int, QuickProductSlot>{};
    for (final entry in canonicalRows.entries) {
      final row = entry.value;
      if (_toInt(row['is_deleted']) != 0) continue;
      final productUuid = row['bistri_uuid']?.toString().trim() ?? '';
      final buttonName = row['nazvanie_knopki']?.toString().trim() ?? '';
      final product = productsByUuid[productUuid];
      if (product == null && buttonName.isEmpty) continue;
      slots[entry.key] = QuickProductSlot(
        position: entry.key,
        buttonName: buttonName,
        product: product,
      );
    }

    return QuickProductsData(
      slots: Map<int, QuickProductSlot>.unmodifiable(slots),
      products: products,
    );
  }

  Future<void> saveSlot({
    required int position,
    required ProductModel product,
    required String buttonName,
  }) async {
    if (!_isValidPosition(position)) return;
    final db = await _database.database;
    final now = _mysqlDateTimeNow();
    final label = buttonName.trim().isEmpty
        ? product.name
        : buttonName.trim();

    await db.transaction((transaction) async {
      final existing = await _preferredRow(transaction, position);
      final values = <String, Object?>{
        'bistri_uuid': product.uuid,
        'nazvanie_knopki': label,
        'position': '$position',
        'is_deleted': 0,
        'last_modified': now,
        'sync_status': 'pending',
      };
      if (existing == null) {
        await transaction.insert(_mirrorTable, {
          'uuid': _uuid.v4(),
          'kartinka': '',
          ...values,
        });
        return;
      }
      await transaction.update(
        _mirrorTable,
        values,
        where: 'uuid = ?',
        whereArgs: [existing['uuid']],
      );
    });
  }

  Future<void> clearSlot(int position) async {
    if (!_isValidPosition(position)) return;
    final db = await _database.database;
    final now = _mysqlDateTimeNow();
    await db.transaction((transaction) async {
      final rows = await transaction.query(
        _mirrorTable,
        columns: ['uuid'],
        where: 'position = ?',
        whereArgs: ['$position'],
      );
      for (final row in rows) {
        await transaction.update(
          _mirrorTable,
          {
            'position': null,
            'is_deleted': 1,
            'last_modified': now,
            'sync_status': 'pending',
          },
          where: 'uuid = ?',
          whereArgs: [row['uuid']],
        );
      }
    });
  }

  Future<void> swapSlots(int first, int second) async {
    if (first == second ||
        !_isValidPosition(first) ||
        !_isValidPosition(second)) {
      return;
    }
    final db = await _database.database;
    final now = _mysqlDateTimeNow();
    await db.transaction((transaction) async {
      final firstRow = await _preferredRow(transaction, first);
      final secondRow = await _preferredRow(transaction, second);
      if (firstRow == null && secondRow == null) return;

      Future<void> moveTo(
        Map<String, Object?> row,
        int target,
      ) async {
        await transaction.update(
          _mirrorTable,
          {
            'position': '$target',
            'last_modified': now,
            'sync_status': 'pending',
          },
          where: 'uuid = ?',
          whereArgs: [row['uuid']],
        );
      }

      if (firstRow != null) await moveTo(firstRow, second);
      if (secondRow != null) await moveTo(secondRow, first);
    });
  }

  Future<Map<String, Object?>?> _preferredRow(
    DatabaseExecutor executor,
    int position,
  ) async {
    final rows = await executor.query(
      _mirrorTable,
      where: 'position = ?',
      whereArgs: ['$position'],
    );
    Map<String, Object?>? preferred;
    for (final row in rows) {
      if (preferred == null || _isPreferred(row, preferred)) {
        preferred = row;
      }
    }
    return preferred;
  }

  static bool _isPreferred(
    Map<String, Object?> candidate,
    Map<String, Object?> current,
  ) {
    final candidateDeleted = _toInt(candidate['is_deleted']) != 0;
    final currentDeleted = _toInt(current['is_deleted']) != 0;
    if (candidateDeleted != currentDeleted) return !candidateDeleted;

    final candidateProduct =
        candidate['bistri_uuid']?.toString().trim() ?? '';
    final currentProduct = current['bistri_uuid']?.toString().trim() ?? '';
    if (candidateProduct.isEmpty != currentProduct.isEmpty) {
      return candidateProduct.isNotEmpty;
    }

    final candidateModified =
        _normalizeDateTime(candidate['last_modified']);
    final currentModified = _normalizeDateTime(current['last_modified']);
    if (candidateModified != currentModified) {
      return candidateModified.compareTo(currentModified) > 0;
    }

    final candidateLabel =
        candidate['nazvanie_knopki']?.toString().trim() ?? '';
    final currentLabel =
        current['nazvanie_knopki']?.toString().trim() ?? '';
    return candidateLabel.isNotEmpty && currentLabel.isEmpty;
  }

  static bool _isValidPosition(int position) =>
      position >= 0 && position < quickProductsSlotCount;

  static int _toInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString().trim() ?? '') ?? 0;
  }

  static String _normalizeDateTime(Object? value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '';
    final normalized = raw.replaceFirst('T', ' ');
    final dot = normalized.indexOf('.');
    return dot == -1 ? normalized : normalized.substring(0, dot);
  }

  static String _mysqlDateTimeNow() {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year.toString().padLeft(4, '0')}-'
        '${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }
}
