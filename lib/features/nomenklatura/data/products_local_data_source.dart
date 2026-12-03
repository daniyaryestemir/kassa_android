import '../../../core/database/app_database.dart';
import '../../../core/mysql/mysql_tables.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'product_link.dart';
import 'product_model.dart';

class ProductsLocalDataSource {
  ProductsLocalDataSource({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;
  final _uuid = const Uuid();

  Future<List<ProductModel>> getProducts({String query = ''}) async {
    final db = await _database.database;
    final normalizedQuery = query.trim();

    final rows = await db.query(
      'products',
      where: normalizedQuery.isEmpty
          ? 'is_deleted = 0'
          : '''
              is_deleted = 0 AND (
                lower(nazvanie) LIKE ? OR
                lower(coalesce(category, '')) LIKE ? OR
                lower(coalesce(primary_barcode, '')) LIKE ? OR
                lower(coalesce(barcodes_json, '')) LIKE ?
              )
            ''',
      whereArgs: normalizedQuery.isEmpty
          ? null
          : List.filled(4, '%${normalizedQuery.toLowerCase()}%'),
      orderBy: 'nazvanie COLLATE NOCASE ASC',
    );

    return rows.map(ProductModel.fromDb).toList(growable: false);
  }

  Future<ProductModel?> findByName(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'products',
      where: 'is_deleted = 0 AND nazvanie = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    return rows.isEmpty ? null : ProductModel.fromDb(rows.first);
  }

  Future<void> replaceProducts(List<ProductModel> products) async {
    final db = await _database.database;

    await db.transaction((txn) async {
      await txn.delete('products', where: "sync_status = 'synced'");
      for (final product in products) {
        await txn.insert('products', product.toDb());
      }
    });
  }

  Future<List<String>> getUsedBarcodes() async {
    final db = await _database.database;
    final rows = await db.query(
      'products',
      columns: ['primary_barcode', 'barcodes_json'],
      where: 'is_deleted = 0',
    );

    final barcodes = <String>{};
    for (final row in rows) {
      final product = ProductModel.fromDb({
        'uuid': '',
        'nazvanie': '',
        'primary_barcode': row['primary_barcode'],
        'barcodes_json': row['barcodes_json'],
      });
      if (product.primaryBarcode.isNotEmpty) {
        barcodes.add(product.primaryBarcode);
      }
      barcodes.addAll(product.barcodes);
    }
    return barcodes.toList(growable: false);
  }

  Future<void> saveLocalProduct(ProductModel product) async {
    final db = await _database.database;
    await db.insert(
      'products',
      product.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, List<ProductLink>>> getProductLinks() async {
    final db = await _database.database;
    final rows = await db.query(
      mysqlMirrorTable('tovar_komplekty'),
      where: 'is_deleted = 0',
    );
    final links = <String, List<ProductLink>>{};
    for (final row in rows) {
      final sourceUuid = row['tovar_uuid']?.toString() ?? '';
      final linkedUuid = row['linked_uuid']?.toString() ?? '';
      if (sourceUuid.isEmpty ||
          linkedUuid.isEmpty ||
          sourceUuid == linkedUuid) {
        continue;
      }
      final quantity = _asInt(row['kolichestvo']);
      (links[sourceUuid] ??= <ProductLink>[]).add(
        ProductLink(
          linkedUuid: linkedUuid,
          quantity: quantity < 1 ? 1 : quantity,
        ),
      );
    }
    return links;
  }

  Future<void> saveProductLinks(
    String productUuid,
    Set<String> linkedUuids,
  ) async {
    final db = await _database.database;
    final mirror = mysqlMirrorTable('tovar_komplekty');
    final now = DateTime.now().toIso8601String();
    final targets = linkedUuids
        .where((uuid) => uuid.isNotEmpty && uuid != productUuid)
        .toSet();

    await db.transaction((txn) async {
      final existing = await txn.query(
        mirror,
        where: 'tovar_uuid = ?',
        whereArgs: [productUuid],
      );
      final known = <String>{};
      for (final row in existing) {
        final linkedUuid = row['linked_uuid']?.toString() ?? '';
        if (linkedUuid.isEmpty) continue;
        known.add(linkedUuid);
        final isDeleted = _asInt(row['is_deleted']) == 1;
        if (targets.contains(linkedUuid)) {
          if (isDeleted) {
            await txn.update(
              mirror,
              {'is_deleted': 0, 'last_modified': now, 'sync_status': 'pending'},
              where: 'uuid = ?',
              whereArgs: [row['uuid']],
            );
          }
        } else if (!isDeleted) {
          await txn.update(
            mirror,
            {'is_deleted': 1, 'last_modified': now, 'sync_status': 'pending'},
            where: 'uuid = ?',
            whereArgs: [row['uuid']],
          );
        }
      }

      for (final linkedUuid in targets.difference(known)) {
        await txn.insert(
          mirror,
          {
            'uuid': _uuid.v4(),
            'tovar_uuid': productUuid,
            'linked_uuid': linkedUuid,
            'kolichestvo': '1',
            'last_modified': now,
            'is_deleted': 0,
            'sync_status': 'pending',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> applyReceiptItems(List<Map<String, Object?>> items) async {
    final db = await _database.database;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      for (final item in items) {
        await txn.update(
          'products',
          {
            'kolichestvo': item['stock'],
            'tsena_zakupki': item['costPrice'],
            'tsena_prodazhi': item['retailPrice'],
            'tsena_optom': item['wholesalePrice'],
            'last_modified': now,
            'sync_status': 'pending',
          },
          where: 'uuid = ?',
          whereArgs: [item['uuid']],
        );
      }
    });
  }
}

int _asInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
