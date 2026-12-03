import 'package:flutter/foundation.dart';

import '../data/payment_models.dart';

class CartItem {
  CartItem({
    required this.uuid,
    required this.name,
    required this.stock,
    required this.costPrice,
    required this.retailPrice,
    required this.wholesalePrice,
    this.quantity = 1,
    this.isBundle = false,
  });

  final String uuid;
  final String name;
  final double stock;
  final double costPrice;
  final double retailPrice;
  final double wholesalePrice;
  final int quantity;
  final bool isBundle;

  double priceForMode(String saleMode) {
    return saleMode == 'wholesale' ? wholesalePrice : retailPrice;
  }

  CartItem copyWith({
    int? quantity,
    double? retailPrice,
    double? wholesalePrice,
    bool? isBundle,
  }) {
    return CartItem(
      uuid: uuid,
      name: name,
      stock: stock,
      costPrice: costPrice,
      retailPrice: retailPrice ?? this.retailPrice,
      wholesalePrice: wholesalePrice ?? this.wholesalePrice,
      quantity: quantity ?? this.quantity,
      isBundle: isBundle ?? this.isBundle,
    );
  }
}

class CartController extends ChangeNotifier {
  final Map<String, CartItem> _items = {};

  List<CartItem> get items => _items.values.toList(growable: false);

  bool get isEmpty => _items.isEmpty;

  int get totalItems =>
      _items.values.fold(0, (sum, item) => sum + item.quantity);

  double totalAmount(String saleMode) {
    return _items.values.fold(
      0,
      (sum, item) => sum + (item.priceForMode(saleMode) * item.quantity),
    );
  }

  void addProduct(
    Map<String, dynamic> product, {
    bool isBundle = false,
    int quantity = 1,
  }) {
    final uuid = product['uuid'].toString();
    final addQuantity = quantity < 1 ? 1 : quantity;
    final current = _items[uuid];
    if (current != null) {
      // Переставляем в конец: только что добавленный товар всегда виден снизу.
      _items.remove(uuid);
      _items[uuid] = current.copyWith(
        quantity: current.quantity + addQuantity,
        isBundle: current.isBundle || isBundle,
      );
      notifyListeners();
      return;
    }
    final stock = (product['kolichestvo'] ?? 0).toDouble();
    _items[uuid] = CartItem(
      uuid: uuid,
      name: product['nazvanie']?.toString() ?? '',
      stock: stock,
      costPrice: (product['tsena_zakupki'] ?? 0).toDouble(),
      retailPrice: (product['tsena_prodazhi'] ?? 0).toDouble(),
      wholesalePrice: (product['tsena_optom'] ?? 0).toDouble(),
      quantity: addQuantity,
      isBundle: isBundle,
    );
    notifyListeners();
  }

  void increase(String uuid) {
    final current = _items[uuid];
    if (current == null) {
      return;
    }
    _items[uuid] = current.copyWith(quantity: current.quantity + 1);
    notifyListeners();
  }

  void decrease(String uuid) {
    final current = _items[uuid];
    if (current == null) {
      return;
    }
    if (current.quantity <= 1) {
      _items.remove(uuid);
    } else {
      _items[uuid] = current.copyWith(quantity: current.quantity - 1);
    }
    notifyListeners();
  }

  void updateItem({
    required String uuid,
    required int quantity,
    required double price,
    required String saleMode,
  }) {
    final current = _items[uuid];
    if (current == null) return;
    if (quantity <= 0) {
      _items.remove(uuid);
    } else {
      _items[uuid] = saleMode == 'wholesale'
          ? current.copyWith(quantity: quantity, wholesalePrice: price)
          : current.copyWith(quantity: quantity, retailPrice: price);
    }
    notifyListeners();
  }

  CartItem? remove(String uuid) {
    final removed = _items.remove(uuid);
    if (removed != null) notifyListeners();
    return removed;
  }

  void restore(CartItem? item) {
    if (item == null || _items.containsKey(item.uuid)) return;
    _items[item.uuid] = item;
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }

  Map<String, dynamic> toCheckoutPayload({
    required String saleMode,
    required PaymentDetails payment,
  }) {
    return {
      'sale_mode': saleMode,
      'payment_method': payment.method,
      'cash_amount': payment.cashAmount,
      'card_amount': payment.cardAmount,
      'debt_amount': payment.debtAmount,
      'bonus_amount': payment.bonusAmount,
      'paid_amount': payment.paidAmount,
      'change_amount': payment.changeAmount,
      'client_debt': payment.debtClient?.name ?? '',
      'client_uuid': payment.client?.uuid ?? '',
      'client_id': payment.client?.remoteId,
      'points_earned': payment.pointsEarned,
      'points_spent': payment.pointsSpent,
      'items': items
          .map(
            (item) => {
              'product_uuid': item.uuid,
              'product_name': item.name,
              'quantity': item.quantity,
              'stock': item.stock,
              'cost_price': item.costPrice,
              'retail_price': item.retailPrice,
              'wholesale_price': item.wholesalePrice,
            },
          )
          .toList(),
    };
  }
}
