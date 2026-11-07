import 'package:uuid/uuid.dart';

import '../../../core/database/sync_state_store.dart';
import '../../../core/utils/formatters.dart';
import '../../nomenklatura/data/product_model.dart';
import '../../nomenklatura/data/products_local_data_source.dart';
import 'postupleniya_api.dart';
import 'receipt_models.dart';
import 'receipts_local_data_source.dart';

class ReceiptsRepository {
  ReceiptsRepository({
    PostupleniyaApi? api,
    ReceiptsLocalDataSource? localDataSource,
    ProductsLocalDataSource? productsLocalDataSource,
    SyncStateStore? syncStateStore,
  })  : _api = api ?? PostupleniyaApi(),
        _localDataSource = localDataSource ?? ReceiptsLocalDataSource(),
        _productsLocalDataSource =
            productsLocalDataSource ?? ProductsLocalDataSource(),
        _syncStateStore = syncStateStore ?? SyncStateStore();

  final PostupleniyaApi _api;
  final ReceiptsLocalDataSource _localDataSource;
  final ProductsLocalDataSource _productsLocalDataSource;
  final SyncStateStore _syncStateStore;
  final _uuid = const Uuid();

  Future<List<ReceiptSummaryModel>> getLocalReceipts({String query = ''}) {
    return _localDataSource.getReceipts(query: query);
  }

  Future<ReceiptDetailModel?> getLocalReceiptDetail(String uuid) {
    return _localDataSource.getReceiptDetail(uuid);
  }

  Future<List<String>> getLocalSuppliers() {
    return _localDataSource.getSuppliers();
  }

  Future<int> syncReceipts() async {
    final response = await _api.loadReceipts();
    final receipts = (response['receipts'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(ReceiptSummaryModel.fromApi)
        .toList(growable: false);

    await _localDataSource.replaceReceipts(receipts);
    await _syncStateStore.setSyncedAt(
      'receipts',
      DateTime.now().toIso8601String(),
    );
    return receipts.length;
  }

  Future<ReceiptDetailModel> syncReceiptDetail(String uuid) async {
    final response = await _api.loadReceiptDetail(uuid);
    final receiptJson =
        response['receipt'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final summary = ReceiptSummaryModel.fromApi(receiptJson);
    final items = (receiptJson['items'] as List<dynamic>? ?? <dynamic>[])
        .asMap()
        .entries
        .where((entry) => entry.value is Map<String, dynamic>)
        .map(
          (entry) => ReceiptItemModel.fromApi(
            entry.value as Map<String, dynamic>,
            receiptUuid: summary.uuid,
            index: entry.key,
          ),
        )
        .toList(growable: false);

    final detail = ReceiptDetailModel(receipt: summary, items: items);
    await _localDataSource.saveReceiptDetail(detail);
    return detail;
  }

  Future<void> saveNewReceipt({
    required String uuid,
    required String supplier,
    required List<ReceiptItemModel> items,
    required List<ProductModel> products,
  }) async {
    final now = DateTime.now().toIso8601String();
    final purchaseSum =
        items.fold<double>(0, (sum, item) => sum + item.purchaseSum);
    final retailSum = items.fold<double>(
      0,
      (sum, item) => sum + item.retailTotalSum,
    );
    final wholesaleSum = items.fold<double>(
      0,
      (sum, item) => sum + item.quantity * item.wholesalePrice,
    );

    await _localDataSource.saveLocalReceipt(
      ReceiptDetailModel(
        receipt: ReceiptSummaryModel(
          uuid: uuid,
          kontragent: supplier,
          date: formatInvoiceDate(now),
          purchaseSum: purchaseSum,
          retailSum: retailSum,
          wholesaleSum: wholesaleSum,
          lastModified: now,
          syncStatus: 'pending',
          isDeleted: false,
        ),
        items: items,
      ),
    );

    await _productsLocalDataSource.applyReceiptItems([
      for (var index = 0; index < items.length; index++)
        {
          'uuid': products[index].uuid,
          'stock': products[index].stock + items[index].quantity,
          'costPrice': items[index].costPrice,
          'retailPrice': items[index].retailPrice,
          'wholesalePrice': items[index].wholesalePrice,
        },
    ]);
  }

  Future<void> updateReceipt({
    required String uuid,
    required String supplier,
    required List<ReceiptItemModel> items,
  }) async {
    final oldDetail = await _localDataSource.getReceiptDetail(uuid);
    if (oldDetail == null) {
      throw StateError('Накладная не найдена');
    }

    final now = DateTime.now().toIso8601String();
    final updatedItems = [
      for (final item in items)
        ReceiptItemModel(
          uuid: _uuid.v4(),
          receiptUuid: uuid,
          name: item.name,
          quantity: item.quantity,
          costPrice: item.costPrice,
          retailPrice: item.retailPrice,
          wholesalePrice: item.wholesalePrice,
          purchaseSum: item.quantity * item.costPrice,
          retailTotalSum: item.quantity * item.retailPrice,
          lastModified: now,
          syncStatus: 'pending',
          isDeleted: false,
        ),
    ];
    final purchaseSum =
        updatedItems.fold<double>(0, (sum, item) => sum + item.purchaseSum);
    final retailSum = updatedItems.fold<double>(
      0,
      (sum, item) => sum + item.retailTotalSum,
    );
    final wholesaleSum = updatedItems.fold<double>(
      0,
      (sum, item) => sum + item.quantity * item.wholesalePrice,
    );

    final productUpdates = await _receiptProductUpdates(
      oldDetail.items,
      updatedItems,
      now,
    );
    final originalDate = formatInvoiceDate(oldDetail.receipt.date);

    await _localDataSource.updateLocalReceipt(
      ReceiptDetailModel(
        receipt: ReceiptSummaryModel(
          uuid: uuid,
          kontragent: supplier,
          date: originalDate.isEmpty ? formatInvoiceDate(now) : originalDate,
          purchaseSum: purchaseSum,
          retailSum: retailSum,
          wholesaleSum: wholesaleSum,
          lastModified: now,
          syncStatus: 'pending',
          isDeleted: false,
        ),
        items: updatedItems,
      ),
      productUpdates,
    );
  }

  Future<List<Map<String, Object?>>> _receiptProductUpdates(
    List<ReceiptItemModel> oldItems,
    List<ReceiptItemModel> newItems,
    String now,
  ) async {
    final products = await _productsLocalDataSource.getProducts();
    final productsByName = <String, ProductModel>{};
    for (final product in products) {
      final key = _normalizeName(product.name);
      if (key.isEmpty) continue;
      productsByName.putIfAbsent(key, () => product);
    }

    final oldQuantities = <String, double>{};
    for (final item in oldItems) {
      final key = _normalizeName(item.name);
      if (key.isEmpty) continue;
      oldQuantities[key] = (oldQuantities[key] ?? 0) + item.quantity;
    }

    final newQuantities = <String, double>{};
    final newPrices = <String, List<double>>{};
    for (final item in newItems) {
      final key = _normalizeName(item.name);
      if (key.isEmpty) continue;
      newQuantities[key] = (newQuantities[key] ?? 0) + item.quantity;
      newPrices[key] = [item.costPrice, item.retailPrice, item.wholesalePrice];
    }

    final updates = <Map<String, Object?>>[];
    final names = {...oldQuantities.keys, ...newQuantities.keys};
    for (final name in names) {
      final product = productsByName[name];
      if (product == null) continue;
      final delta = (newQuantities[name] ?? 0) - (oldQuantities[name] ?? 0);
      final prices = newPrices[name];
      if (delta == 0 && prices == null) continue;

      final update = <String, Object?>{
        'uuid': product.uuid,
        'kolichestvo': product.stock + delta,
        'last_modified': now,
        'sync_status': 'pending',
      };
      if (prices != null) {
        update['tsena_zakupki'] = prices[0];
        update['tsena_prodazhi'] = prices[1];
        update['tsena_optom'] = prices[2];
      }
      updates.add(update);
    }
    return updates;
  }

  static String _normalizeName(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
