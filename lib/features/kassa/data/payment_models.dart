class BonusClient {
  const BonusClient({
    required this.uuid,
    required this.remoteId,
    required this.name,
    required this.phone,
    required this.points,
  });

  final String uuid;
  final int? remoteId;
  final String name;
  final String phone;
  final int points;
}

class DebtClient {
  const DebtClient({
    required this.uuid,
    required this.name,
    required this.phone,
    required this.comment,
  });

  final String uuid;
  final String name;
  final String phone;
  final String comment;
}

/// Result of the payment screen. Mirrors the Windows dialog: `cashAmount` and
/// `cardAmount` are what the cashier entered (tendered), while `totalAmount`
/// is what is actually due after spending bonuses.
class PaymentDetails {
  const PaymentDetails({
    required this.method,
    required this.cashAmount,
    required this.cardAmount,
    required this.bonusAmount,
    required this.debtAmount,
    required this.paidAmount,
    required this.changeAmount,
    required this.totalAmount,
    required this.pointsEarned,
    required this.pointsSpent,
    required this.client,
    required this.debtClient,
  });

  final String method;
  final double cashAmount;
  final double cardAmount;
  final double bonusAmount;
  final double debtAmount;
  final double paidAmount;
  final double changeAmount;
  final double totalAmount;
  final int pointsEarned;
  final int pointsSpent;
  final BonusClient? client;
  final DebtClient? debtClient;

  String get methodLabel => switch (method) {
        'card' => 'Карта',
        'mixed' => 'Смешанный',
        _ => 'Наличные',
      };
}
