import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/data/repositories/shop_repository.dart';

void main() {
  test('isTimestampInRange handles ms, microseconds, and timezone offsets', () {
    final fromUtc = DateTime.utc(2027, 1, 1, 18, 30); // 2027-01-02 00:00 IST
    final toUtc = DateTime.utc(2027, 1, 2, 18, 30); // 2027-01-03 00:00 IST

    expect(
      ShopRepository.isTimestampInRange(
        '2027-01-02T02:49:10.123Z',
        fromUtc: fromUtc,
        toUtc: toUtc,
      ),
      isTrue,
    );
    expect(
      ShopRepository.isTimestampInRange(
        '2027-01-02T02:49:10.123456Z',
        fromUtc: fromUtc,
        toUtc: toUtc,
      ),
      isTrue,
    );
    // Exact millisecond vs microsecond instant comparison (previously broken by ASCII 'Z' > '0').
    final exactTo = DateTime.parse('2027-01-02T02:49:10.123456Z');
    expect(
      ShopRepository.isTimestampInRange(
        '2027-01-02T02:49:10.123Z',
        fromUtc: fromUtc,
        toUtc: exactTo,
      ),
      isTrue,
    );
    // Local IST offset string representing 2027-01-02 00:00 IST (= fromUtc).
    expect(
      ShopRepository.isTimestampInRange(
        '2027-01-02T00:00:00+05:30',
        fromUtc: fromUtc,
        toUtc: toUtc,
      ),
      isTrue,
    );
    // Just before start of day and at exclusive end of day should be excluded.
    expect(
      ShopRepository.isTimestampInRange(
        '2027-01-01T18:29:59.999Z',
        fromUtc: fromUtc,
        toUtc: toUtc,
      ),
      isFalse,
    );
    expect(
      ShopRepository.isTimestampInRange(
        '2027-01-02T18:30:00.000Z',
        fromUtc: fromUtc,
        toUtc: toUtc,
      ),
      isFalse,
    );
  });
}
