import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/domain/use_cases/pricing_engine.dart';

void main() {
  final file = File('../shared/pricing_test_vectors.json');
  final vectors = jsonDecode(file.readAsStringSync()) as List<dynamic>;

  for (final raw in vectors) {
    final vector = raw as Map<String, dynamic>;
    final name = vector['name'] as String;
    final requestedBaseQty = vector['requestedBaseQty'] as int;
    final packs = (vector['packs'] as List<dynamic>)
        .map((p) {
          final map = p as Map<String, dynamic>;
          return PricePackInput(
            id: map['id'] as String,
            label: map['label'] as String,
            baseQty: map['baseQty'] as int,
            pricePaise: map['pricePaise'] as int,
          );
        })
        .toList();
    final expected = vector['expected'] as Map<String, dynamic>;

    test(name, () {
      final result = findBestPackCombination(requestedBaseQty, packs);
      expect(result.matched, expected['matched']);
      expect(result.totalPaise, expected['totalPaise']);
      expect(
        result.lines
            .map((l) => {
                  'packId': l.packId,
                  'count': l.count,
                  'lineTotalPaise': l.lineTotalPaise,
                })
            .toList(),
        expected['lines'],
      );
    });
  }

  test('rejects invalid quantity', () {
    expect(findBestPackCombination(0, const []).matched, false);
    expect(findBestPackCombination(-5, const []).matched, false);
  });
}
