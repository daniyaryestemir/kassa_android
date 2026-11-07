class CheckHistoryItem {
  const CheckHistoryItem({
    required this.name,
    required this.quantity,
    required this.salePrice,
    required this.costPrice,
  });

  final String name;
  final double quantity;
  final double salePrice;
  final double costPrice;

  double get total => salePrice * quantity;

  double get profit => (salePrice - costPrice) * quantity;
}

class CheckHistoryEntry {
  const CheckHistoryEntry({
    required this.uuid,
    required this.date,
    required this.total,
    required this.cash,
    required this.card,
    required this.change,
    required this.bonuses,
    required this.debt,
    required this.debtorName,
    required this.paymentMethod,
    required this.profit,
    required this.items,
    required this.pendingSync,
  });

  final String uuid;
  final String date;
  final double total;
  final double cash;
  final double card;
  final double change;
  final double bonuses;
  final double debt;
  final String debtorName;
  final String paymentMethod;
  final double profit;
  final List<CheckHistoryItem> items;
  final bool pendingSync;

  DateTime? get dateTime {
    final text = date.trim();
    if (text.isEmpty) return null;
    return DateTime.tryParse(text.replaceFirst(' ', 'T'));
  }

  double get quantity =>
      items.fold<double>(0, (sum, item) => sum + item.quantity);

  double get saleTotal =>
      items.fold<double>(0, (sum, item) => sum + item.total);

  double get costTotal =>
      items.fold<double>(0, (sum, item) => sum + item.costPrice * item.quantity);

  double get margin => saleTotal == 0 ? 0 : profit / saleTotal * 100;
}
