export interface PricePackInput {
  id: string;
  label: string;
  baseQty: number;
  pricePaise: number;
}

export interface PriceBreakdownLine {
  packId: string;
  label: string;
  baseQtyPerPack: number;
  unitPackPricePaise: number;
  count: number;
  lineTotalPaise: number;
}

export interface PriceCalculationResult {
  matched: boolean;
  totalPaise: number | null;
  lines: PriceBreakdownLine[];
  reason?: "INVALID_QTY" | "QTY_TOO_LARGE" | "NO_EXACT_COMBINATION";
}

const MAX_DP_QTY = 50_000;

/**
 * Unbounded knapsack solver finding the exact cheapest pack combination
 * for `requestedBaseQty` using integer paise arithmetic.
 *
 * Tie-break order:
 * 1. Lowest total price (paise)
 * 2. Fewest total packs
 * 3. Larger pack sizes preferred first
 */
export function findBestPackCombination(
  requestedBaseQty: number,
  rawPacks: PricePackInput[],
): PriceCalculationResult {
  if (!Number.isInteger(requestedBaseQty) || requestedBaseQty <= 0) {
    return { matched: false, totalPaise: null, lines: [], reason: "INVALID_QTY" };
  }
  if (requestedBaseQty > MAX_DP_QTY) {
    return { matched: false, totalPaise: null, lines: [], reason: "QTY_TOO_LARGE" };
  }

  // Filter valid packs and sort largest baseQty first for deterministic tie-breaking.
  const packs = rawPacks
    .filter(
      (p) =>
        Number.isInteger(p.baseQty) &&
        p.baseQty > 0 &&
        Number.isInteger(p.pricePaise) &&
        p.pricePaise >= 0,
    )
    .sort((a, b) => b.baseQty - a.baseQty || a.pricePaise - b.pricePaise || a.id.localeCompare(b.id));

  if (packs.length === 0) {
    return { matched: false, totalPaise: null, lines: [], reason: "NO_EXACT_COMBINATION" };
  }

  const INF = Number.MAX_SAFE_INTEGER;
  const minCost = new Float64Array(requestedBaseQty + 1).fill(INF);
  const minPacks = new Int32Array(requestedBaseQty + 1).fill(0x3fffffff);
  const choice = new Int32Array(requestedBaseQty + 1).fill(-1);

  minCost[0] = 0;
  minPacks[0] = 0;

  for (let qty = 1; qty <= requestedBaseQty; qty++) {
    for (let i = 0; i < packs.length; i++) {
      const pack = packs[i];
      if (pack.baseQty > qty) continue;
      const prev = qty - pack.baseQty;
      if (minCost[prev] === INF) continue;

      const candidateCost = minCost[prev] + pack.pricePaise;
      const candidatePacks = minPacks[prev] + 1;

      if (
        candidateCost < minCost[qty] ||
        (candidateCost === minCost[qty] && candidatePacks < minPacks[qty])
      ) {
        minCost[qty] = candidateCost;
        minPacks[qty] = candidatePacks;
        choice[qty] = i;
      }
    }
  }

  if (choice[requestedBaseQty] === -1) {
    return { matched: false, totalPaise: null, lines: [], reason: "NO_EXACT_COMBINATION" };
  }

  const counts = new Map<number, number>();
  let remaining = requestedBaseQty;
  while (remaining > 0) {
    const idx = choice[remaining];
    counts.set(idx, (counts.get(idx) ?? 0) + 1);
    remaining -= packs[idx].baseQty;
  }

  // Emit lines largest pack first.
  const lines: PriceBreakdownLine[] = [...counts.entries()]
    .sort(([aIdx], [bIdx]) => aIdx - bIdx)
    .map(([idx, count]) => {
      const pack = packs[idx];
      return {
        packId: pack.id,
        label: pack.label,
        baseQtyPerPack: pack.baseQty,
        unitPackPricePaise: pack.pricePaise,
        count,
        lineTotalPaise: pack.pricePaise * count,
      };
    });

  return {
    matched: true,
    totalPaise: minCost[requestedBaseQty],
    lines,
  };
}
