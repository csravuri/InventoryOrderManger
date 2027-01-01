import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/core/country_codes.dart';

void main() {
  test('normalizePhoneToE164 normalizes Indian mobile numbers', () {
    expect(normalizePhoneToE164('9876543210'), '+919876543210');
    expect(normalizePhoneToE164('09876543210'), '+919876543210');
    expect(normalizePhoneToE164('+91 98765 43210'), '+919876543210');
    expect(normalizePhoneToE164('919876543210'), '+919876543210');
    expect(normalizePhoneToE164('12345'), isNull);
    expect(normalizePhoneToE164('12345678901234'), isNull);
  });

  test('formatPhoneDisplay formats Indian numbers cleanly', () {
    expect(formatPhoneDisplay('+919876543210'), '+91 98765 43210');
    expect(formatPhoneDisplay('919876543210'), '+91 98765 43210');
    expect(formatPhoneDisplay('9876543210'), '+91 98765 43210');
  });
}
