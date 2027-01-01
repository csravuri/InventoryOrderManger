import { Router } from "express";
import { z } from "zod";
import { findBestPackCombination } from "../domain/pricing.js";
import { requireAuth } from "../middleware/auth.js";

export const pricingRouter = Router();

const calcSchema = z.object({
  requestedBaseQty: z.number().int().positive(),
  packs: z.array(
    z.object({
      id: z.string().min(1),
      label: z.string().min(1),
      baseQty: z.number().int().positive(),
      pricePaise: z.number().int().nonnegative(),
    }),
  ),
});

pricingRouter.post("/v1/pricing/calculate", requireAuth, (req, res) => {
  const parsed = calcSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: "Invalid pricing request", details: parsed.error.flatten() });
    return;
  }

  const result = findBestPackCombination(parsed.data.requestedBaseQty, parsed.data.packs);
  res.json(result);
});
