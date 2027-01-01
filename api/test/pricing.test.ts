import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { findBestPackCombination, type PricePackInput } from "../src/domain/pricing.js";

interface TestVector {
  name: string;
  requestedBaseQty: number;
  packs: PricePackInput[];
  expected: {
    matched: boolean;
    totalPaise: number | null;
    lines: Array<{ packId: string; count: number; lineTotalPaise: number }>;
  };
}

const here = dirname(fileURLToPath(import.meta.url));
const vectorsPath = resolve(here, "../../shared/pricing_test_vectors.json");
const vectors = JSON.parse(readFileSync(vectorsPath, "utf8")) as TestVector[];

for (const vector of vectors) {
  test(vector.name, () => {
    const result = findBestPackCombination(vector.requestedBaseQty, vector.packs);
    assert.equal(result.matched, vector.expected.matched);
    assert.equal(result.totalPaise, vector.expected.totalPaise);
    assert.deepEqual(
      result.lines.map((l) => ({
        packId: l.packId,
        count: l.count,
        lineTotalPaise: l.lineTotalPaise,
      })),
      vector.expected.lines,
    );
  });
}

test("rejects invalid quantity", () => {
  assert.equal(findBestPackCombination(0, []).matched, false);
  assert.equal(findBestPackCombination(-3, []).matched, false);
  assert.equal(findBestPackCombination(1.5, []).matched, false);
});
