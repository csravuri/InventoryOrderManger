import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/core/error_log_service.dart';

void main() {
  test('sanitize redacts bearer tokens, JWTs, secrets, and phone numbers', () {
    const raw =
        'Authorization: Bearer abc.def_123 token=mysecret password=pass1 '
        'jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdef123456 '
        'phone=+919876543210';
    final cleaned = ErrorLogService.sanitize(raw);

    expect(cleaned.contains('abc.def_123'), isFalse);
    expect(cleaned.contains('mysecret'), isFalse);
    expect(cleaned.contains('pass1'), isFalse);
    expect(cleaned.contains('eyJhbGciOiJIUzI1NiJ9'), isFalse);
    expect(cleaned.contains('9876543210'), isFalse);
    expect(cleaned.contains('[REDACTED]'), isTrue);
    expect(cleaned.contains('[PHONE]'), isTrue);
  });
}
