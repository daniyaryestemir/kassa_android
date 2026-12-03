class DashboardStatsModel {
  const DashboardStatsModel({
    required this.todaySalesTotal,
    required this.todayProfitTotal,
    required this.todayChecksCount,
    required this.todayAverageCheck,
    required this.todayItemsQuantity,
    required this.yesterdaySalesTotal,
    required this.yesterdayProfitTotal,
    required this.monthSalesTotal,
    required this.monthProfitTotal,
    required this.monthChecksCount,
    required this.prevMonthSalesTotal,
    required this.prevMonthProfitTotal,
    required this.todayCashTotal,
    required this.todayCardTotal,
    required this.todayDebtTotal,
    required this.todayBonusTotal,
    required this.yesterdayCashTotal,
    required this.yesterdayCardTotal,
    required this.prevMonthCashTotal,
    required this.prevMonthCardTotal,
    required this.stockCostTotal,
    required this.productsCount,
    required this.lowStockCount,
  });

  final double todaySalesTotal;
  final double todayProfitTotal;
  final int todayChecksCount;
  final double todayAverageCheck;
  final double todayItemsQuantity;
  final double yesterdaySalesTotal;
  final double yesterdayProfitTotal;
  final double monthSalesTotal;
  final double monthProfitTotal;
  final int monthChecksCount;
  final double prevMonthSalesTotal;
  final double prevMonthProfitTotal;
  final double todayCashTotal;
  final double todayCardTotal;
  final double todayDebtTotal;
  final double todayBonusTotal;
  final double yesterdayCashTotal;
  final double yesterdayCardTotal;
  final double prevMonthCashTotal;
  final double prevMonthCardTotal;
  final double stockCostTotal;
  final int productsCount;
  final int lowStockCount;

  double get todayMarginPercent =>
      todaySalesTotal <= 0 ? 0 : (todayProfitTotal / todaySalesTotal) * 100;

  double get yesterdayMarginPercent => yesterdaySalesTotal <= 0
      ? 0
      : (yesterdayProfitTotal / yesterdaySalesTotal) * 100;

  double get monthMarginPercent =>
      monthSalesTotal <= 0 ? 0 : (monthProfitTotal / monthSalesTotal) * 100;
}

class DashboardDailyPoint {
  const DashboardDailyPoint({
    required this.date,
    required this.sales,
    required this.profit,
  });

  final DateTime date;
  final double sales;
  final double profit;
}

class DashboardTopProductModel {
  const DashboardTopProductModel({
    required this.name,
    required this.quantity,
    required this.revenue,
    required this.profit,
  });

  final String name;
  final double quantity;
  final double revenue;
  final double profit;
}

class DashboardLowStockProductModel {
  const DashboardLowStockProductModel({
    required this.name,
    required this.stock,
    required this.retailPrice,
  });

  final String name;
  final double stock;
  final double retailPrice;
}

class DashboardRecentCheckModel {
  const DashboardRecentCheckModel({
    required this.uuid,
    required this.createdAt,
    required this.total,
    required this.paymentMethod,
    required this.itemsCount,
  });

  final String uuid;
  final DateTime createdAt;
  final double total;
  final String paymentMethod;
  final int itemsCount;
}

class DashboardDataModel {
  const DashboardDataModel({
    required this.stats,
    required this.daily,
    required this.topProducts,
    required this.lowStockProducts,
    required this.recentChecks,
    required this.updatedAt,
  });

  final DashboardStatsModel stats;
  final List<DashboardDailyPoint> daily;
  final List<DashboardTopProductModel> topProducts;
  final List<DashboardLowStockProductModel> lowStockProducts;
  final List<DashboardRecentCheckModel> recentChecks;
  final DateTime updatedAt;
}
