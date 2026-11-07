class OtchetyRow {
  const OtchetyRow({
    required this.name,
    required this.quantity,
    required this.totalCost,
    required this.totalSale,
  });

  final String name;
  final double quantity;
  final double totalCost;
  final double totalSale;

  double get avgCost => quantity == 0 ? 0 : totalCost / quantity;

  double get avgSale => quantity == 0 ? 0 : totalSale / quantity;

  double get avgProfit => avgSale - avgCost;

  double get totalProfit => totalSale - totalCost;
}

class OtchetyReport {
  const OtchetyReport({
    required this.dateFrom,
    required this.dateTo,
    required this.rows,
    required this.totalCost,
    required this.totalSale,
    required this.totalProfit,
    required this.cashTotal,
    required this.cardTotal,
    required this.debtTotal,
    required this.checksCount,
  });

  final DateTime dateFrom;
  final DateTime dateTo;
  final List<OtchetyRow> rows;
  final double totalCost;
  final double totalSale;
  final double totalProfit;
  final double cashTotal;
  final double cardTotal;
  final double debtTotal;
  final int checksCount;
}
