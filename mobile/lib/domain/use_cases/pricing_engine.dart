class PricePackInput {
  const PricePackInput({
    required this.id,
    required this.label,
    required this.baseQty,
    required this.pricePaise,
  });

  final String id;
  final String label;
  final int baseQty;
  final int pricePaise;
}

class PriceBreakdownLine {
  const PriceBreakdownLine({
    required this.packId,
    required this.label,
    required this.baseQtyPerPack,
    required this.unitPackPricePaise,
    required this.count,
    required this.lineTotalPaise,
  });

  final String packId;
  final String label;
  final int baseQtyPerPack;
  final int unitPackPricePaise;
  final int count;
  final int lineTotalPaise;

  Map<String, dynamic> toJson() => {
        'packId': packId,
        'label': label,
        'baseQtyPerPack': baseQtyPerPack,
        'unitPackPricePaise': unitPackPricePaise,
        'count': count,
        'lineTotalPaise': lineTotalPaise,
      };

  factory PriceBreakdownLine.fromJson(Map<String, dynamic> json) =>
      PriceBreakdownLine(
        packId: json['packId'] as String,
        label: json['label'] as String,
        baseQtyPerPack: json['baseQtyPerPack'] as int,
        unitPackPricePaise: json['unitPackPricePaise'] as int,
        count: json['count'] as int,
        lineTotalPaise: json['lineTotalPaise'] as int,
      );
}

class PriceCalculationResult {
  const PriceCalculationResult({
    required this.matched,
    required this.totalPaise,
    required this.lines,
    this.reason,
  });

  final bool matched;
  final int? totalPaise;
  final List<PriceBreakdownLine> lines;
  final String? reason;
}

const int _maxDpQty = 50000;
const int _infCost = 1 << 60;
const int _infPacks = 1 << 30;

/// Exact port of `api/src/domain/pricing.ts`.
///
/// Unbounded knapsack DP using integer paise arithmetic.
/// Tie-break order:
/// 1. Lowest total price (paise)
/// 2. Fewest total packs
/// 3. Larger pack sizes preferred first
PriceCalculationResult findBestPackCombination(
  int requestedBaseQty,
  List<PricePackInput> rawPacks,
) {
  if (requestedBaseQty <= 0) {
    return const PriceCalculationResult(
      matched: false,
      totalPaise: null,
      lines: [],
      reason: 'INVALID_QTY',
    );
  }
  if (requestedBaseQty > _maxDpQty) {
    return const PriceCalculationResult(
      matched: false,
      totalPaise: null,
      lines: [],
      reason: 'QTY_TOO_LARGE',
    );
  }

  final packs = rawPacks
      .where((p) => p.baseQty > 0 && p.pricePaise >= 0)
      .toList()
    ..sort((a, b) {
      final byQty = b.baseQty.compareTo(a.baseQty);
      if (byQty != 0) return byQty;
      final byPrice = a.pricePaise.compareTo(b.pricePaise);
      if (byPrice != 0) return byPrice;
      return a.id.compareTo(b.id);
    });

  if (packs.isEmpty) {
    return const PriceCalculationResult(
      matched: false,
      totalPaise: null,
      lines: [],
      reason: 'NO_EXACT_COMBINATION',
    );
  }

  final minCost = List<int>.filled(requestedBaseQty + 1, _infCost);
  final minPacks = List<int>.filled(requestedBaseQty + 1, _infPacks);
  final choice = List<int>.filled(requestedBaseQty + 1, -1);

  minCost[0] = 0;
  minPacks[0] = 0;

  for (var qty = 1; qty <= requestedBaseQty; qty++) {
    for (var i = 0; i < packs.length; i++) {
      final pack = packs[i];
      if (pack.baseQty > qty) continue;
      final prev = qty - pack.baseQty;
      if (minCost[prev] == _infCost) continue;

      final candidateCost = minCost[prev] + pack.pricePaise;
      final candidatePacks = minPacks[prev] + 1;

      if (candidateCost < minCost[qty] ||
          (candidateCost == minCost[qty] && candidatePacks < minPacks[qty])) {
        minCost[qty] = candidateCost;
        minPacks[qty] = candidatePacks;
        choice[qty] = i;
      }
    }
  }

  if (choice[requestedBaseQty] == -1) {
    return const PriceCalculationResult(
      matched: false,
      totalPaise: null,
      lines: [],
      reason: 'NO_EXACT_COMBINATION',
    );
  }

  final counts = <int, int>{};
  var remaining = requestedBaseQty;
  while (remaining > 0) {
    final idx = choice[remaining];
    counts[idx] = (counts[idx] ?? 0) + 1;
    remaining -= packs[idx].baseQty;
  }

  final sortedKeys = counts.keys.toList()..sort();
  final lines = sortedKeys.map((idx) {
    final pack = packs[idx];
    final count = counts[idx]!;
    return PriceBreakdownLine(
      packId: pack.id,
      label: pack.label,
      baseQtyPerPack: pack.baseQty,
      unitPackPricePaise: pack.pricePaise,
      count: count,
      lineTotalPaise: pack.pricePaise * count,
    );
  }).toList();

  return PriceCalculationResult(
    matched: true,
    totalPaise: minCost[requestedBaseQty],
    lines: lines,
  );
}
