import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/core/formatters.dart';

void main() {
  test('formatInr formats paise cleanly', () {
    expect(formatInr(0), '₹0');
    expect(formatInr(8400), '₹84');
    expect(formatInr(8450), '₹84.50');
    expect(formatInr(-500), '-₹5');
    expect(formatInr(12345600), '₹1,23,456');
  });

  test('parseRupeesToPaise parses integer and decimal rupee inputs', () {
    expect(parseRupeesToPaise('84'), 8400);
    expect(parseRupeesToPaise('84.5'), 8450);
    expect(parseRupeesToPaise('84.50'), 8450);
    expect(parseRupeesToPaise('₹1,200.25'), 120025);
    expect(parseRupeesToPaise('-10'), isNull);
    expect(parseRupeesToPaise('abc'), isNull);
  });
}
