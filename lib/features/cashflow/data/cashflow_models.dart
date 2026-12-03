/// Rows of the desktop «Движение денежных средств» window.
class MoneyMovement {
  const MoneyMovement({
    required this.date,
    required this.kind,
    required this.amount,
    required this.method,
    required this.source,
    required this.comment,
  });

  final String date;
  final String kind;
  final double amount;
  final String method;
  final String source;
  final String comment;

  bool get isIncome => kind == 'Приход';

  double get signedAmount => isIncome ? amount : -amount;
}

/// Client debt with the same balance math as the Windows app: signed `dolgi`
/// rows (a negative row means the shop owes the client) minus `dolg_oplata`.
class DebtBalance {
  const DebtBalance({
    required this.uuid,
    required this.remoteId,
    required this.name,
    required this.phone,
    required this.comment,
    required this.balance,
    required this.lastDate,
  });

  final String uuid;
  final int? remoteId;
  final String name;
  final String phone;
  final String comment;
  final double balance;
  final String lastDate;
}

class CashflowSummary {
  const CashflowSummary({
    required this.cash,
    required this.card,
  });

  final double cash;
  final double card;

  double get total => cash + card;

  factory CashflowSummary.fromMovements(Iterable<MoneyMovement> movements) {
    var cash = 0.0;
    var card = 0.0;
    for (final movement in movements) {
      if (movement.method == 'Наличные') {
        cash += movement.signedAmount;
      } else if (movement.method == 'Карта') {
        card += movement.signedAmount;
      }
    }
    return CashflowSummary(cash: cash, card: card);
  }
}

const expenseCategories = ['Закупка', 'Аренда', 'Зарплата', 'Расходы'];

const expenseCategoryActions = {
  'Закупка': 'Сделать закупку',
  'Аренда': 'Оплатить аренду',
  'Зарплата': 'Выдать зарплату',
  'Расходы': 'Списать расходы',
};
