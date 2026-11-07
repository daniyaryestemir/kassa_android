import '../../nomenklatura/data/product_model.dart';

const int quickProductsSlotCount = 40;

String quickProductsSlotLabel(int position) => '${position + 1}';

class QuickProductSlot {
  const QuickProductSlot({
    required this.position,
    required this.buttonName,
    required this.product,
  });

  final int position;
  final String buttonName;
  final ProductModel? product;

  String get displayName {
    final name = buttonName.trim();
    return name.isNotEmpty ? name : (product?.name ?? '');
  }
}

class QuickProductsData {
  const QuickProductsData({
    required this.slots,
    required this.products,
  });

  final Map<int, QuickProductSlot> slots;
  final List<ProductModel> products;
}
