import 'package:intl/intl.dart';

final _moneyFormat = NumberFormat.currency(
  locale: 'ru_RU',
  symbol: '',
  decimalDigits: 2,
);

final _compactFormat = NumberFormat.decimalPattern('ru_RU');

String formatMoney(num value) => _moneyFormat.format(value).trim();

/// Компактная сумма без копеек — для плотных таблиц и списков.
String formatMoneyShort(num value) => _compactFormat.format(value.round());

/// Кассовые суммы: без копеек, со знаком тенге — «1 250₸».
String formatTenge(num value) => '${formatMoneyShort(value)}₸';

/// Количество товара — «3 шт».
String formatPieces(num value) => '${_compactFormat.format(value)} шт';

/// Desktop invoices store dates as `yyyy-MM-dd HH:mm`. MySQL may hand back
/// `2026-11-01T22:45:00.000`, so normalize before saving or showing.
String formatInvoiceDate(String raw) {
  final value = raw.trim();
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  return '${date.year}-${_two(date.month)}-${_two(date.day)} '
      '${_two(date.hour)}:${_two(date.minute)}';
}

/// Same look as the desktop sales history: `dd.MM.yyyy HH:mm`.
String formatDateTimeRu(String raw) {
  final value = raw.trim();
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  return '${_two(date.day)}.${_two(date.month)}.${date.year} '
      '${_two(date.hour)}:${_two(date.minute)}';
}

String _two(int value) => value.toString().padLeft(2, '0');
