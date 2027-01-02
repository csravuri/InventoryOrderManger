import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/domain/models/shop_models.dart';

void main() {
  test('Uom.fromJson handles bool is_active from API responses', () {
    final uom = Uom.fromJson({
      'id': 'u-1',
      'shop_id': 's-1',
      'code': 'PCS',
      'name': 'Piece',
      'is_active': true,
    });
    expect(uom.id, 'u-1');
    expect(uom.code, 'PCS');
    expect(uom.isActive, isTrue);

    final inactive = Uom.fromJson({
      'id': 'u-2',
      'shop_id': 's-1',
      'code': 'BOX',
      'name': 'Box',
      'is_active': false,
    });
    expect(inactive.isActive, isFalse);
  });

  test('Uom.fromMap handles int is_active from SQLite rows', () {
    final uom = Uom.fromMap({
      'id': 'u-1',
      'shop_id': 's-1',
      'code': 'PCS',
      'name': 'Piece',
      'is_active': 1,
    });
    expect(uom.isActive, isTrue);
  });
}
