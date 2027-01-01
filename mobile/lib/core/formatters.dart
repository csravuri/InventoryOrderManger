import 'package:intl/intl.dart';

final _dateTimeFormat = DateFormat('dd MMM yyyy, hh:mm a');
final _dateOnlyFormat = DateFormat('dd MMM yyyy');
final _compactDateFormat = DateFormat('yyyyMMdd');

/// Formats integer paise into Indian Rupee display string.
/// Examples: 8400 -> "₹84", 8450 -> "₹84.50", -5000 -> "-₹50"
String formatInr(int paise) {
  final negative = paise < 0;
  final absPaise = paise.abs();
  final rupees = absPaise ~/ 100;
  final rem = absPaise % 100;
  final rupeeStr = NumberFormat.decimalPattern('en_IN').format(rupees);
  final sign = negative ? '-' : '';
  if (rem == 0) {
    return '$sign₹$rupeeStr';
  }
  return '$sign₹$rupeeStr.${rem.toString().padLeft(2, '0')}';
}

/// Parses a rupee input string like "84" or "84.5" or "84.50" into exact paise.
/// Returns null if invalid or negative.
int? parseRupeesToPaise(String input) {
  final cleaned = input.trim().replaceAll(',', '').replaceAll('₹', '');
  if (cleaned.isEmpty) return null;
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
  if (match == null) return null;
  final rupees = int.parse(match.group(1)!);
  final frac = match.group(2) ?? '';
  final paise = frac.isEmpty
      ? 0
      : int.parse(frac.padRight(2, '0'));
  return rupees * 100 + paise;
}

String paiseToInputString(int paise) {
  final rupees = paise ~/ 100;
  final rem = paise % 100;
  if (rem == 0) return rupees.toString();
  final frac = rem.toString().padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '');
  return '$rupees.$frac';
}

String formatDateTime(DateTime dt) => _dateTimeFormat.format(dt.toLocal());

String formatDateOnly(DateTime dt) => _dateOnlyFormat.format(dt.toLocal());

String generateDocNumber({
  required String prefix,
  required String shopCode,
  required String deviceShort,
  required int seq,
  DateTime? when,
}) {
  final date = _compactDateFormat.format((when ?? DateTime.now()).toLocal());
  final numStr = seq.toString().padLeft(3, '0');
  return '$prefix-${shopCode.toUpperCase()}-$deviceShort-$date-$numStr';
}
