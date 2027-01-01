import { Router } from "express";
import { getPrisma } from "../lib/prisma.js";
import { requireAuth, requireShopMember } from "../middleware/auth.js";

export const reportsRouter = Router();

reportsRouter.use(requireAuth);

reportsRouter.get("/v1/shops/:shopId/reports/summary", requireShopMember, async (req, res, next) => {
  try {
    const shopId = req.shopId!;
    const fromRaw = typeof req.query.from === "string" ? req.query.from : undefined;
    const toRaw = typeof req.query.to === "string" ? req.query.to : undefined;

    const now = new Date();
    const startOfToday = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
    const from =
      fromRaw && !Number.isNaN(Date.parse(fromRaw)) ? new Date(fromRaw) : startOfToday;
    const to = toRaw && !Number.isNaN(Date.parse(toRaw)) ? new Date(toRaw) : now;

    const prisma = getPrisma();

    const [salesAgg, payAgg, ledgerGroups, items, stocks] = await Promise.all([
      prisma.sale.aggregate({
        where: { shopId, status: "completed", saleTime: { gte: from, lte: to } },
        _count: { _all: true },
        _sum: {
          subtotalPaise: true,
          discountPaise: true,
          finalTotalPaise: true,
          collectedPaise: true,
        },
      }),
      prisma.payment.aggregate({
        where: { shopId, status: "posted", paymentTime: { gte: from, lte: to } },
        _sum: { amountPaise: true },
      }),
      prisma.customerLedger.groupBy({
        by: ["customerId"],
        where: { shopId },
        _sum: { amountPaise: true },
      }),
      prisma.item.findMany({
        where: { shopId },
        select: { id: true, latestPurchaseCostPaise: true },
      }),
      prisma.skuStock.findMany({
        where: { shopId },
        select: { itemId: true, qtyBase: true },
      }),
    ]);

    let totalOutstandingPaise = 0;
    let totalAdvancePaise = 0;
    for (const g of ledgerGroups) {
      const bal = Number(g._sum.amountPaise ?? 0n);
      if (bal > 0) totalOutstandingPaise += bal;
      else if (bal < 0) totalAdvancePaise += -bal;
    }

    const stockByItem = new Map<string, number>();
    for (const s of stocks) {
      stockByItem.set(s.itemId, Number(s.qtyBase));
    }

    let negativeStockCount = 0;
    let estimatedStockValuationPaise = 0;
    for (const item of items) {
      const qty = stockByItem.get(item.id) ?? 0;
      if (qty < 0) negativeStockCount++;
      const cost = Number(item.latestPurchaseCostPaise ?? 0n);
      if (qty > 0 && cost > 0) {
        estimatedStockValuationPaise += qty * cost;
      }
    }

    const saleCollectedPaise = Number(salesAgg._sum.collectedPaise ?? 0n);
    const standaloneCollectedPaise = Number(payAgg._sum.amountPaise ?? 0n);

    res.json({
      from: from.toISOString(),
      to: to.toISOString(),
      salesCount: salesAgg._count._all,
      grossSalesPaise: Number(salesAgg._sum.subtotalPaise ?? 0n),
      discountPaise: Number(salesAgg._sum.discountPaise ?? 0n),
      netSalesPaise: Number(salesAgg._sum.finalTotalPaise ?? 0n),
      saleCollectedPaise,
      standaloneCollectedPaise,
      totalCollectedPaise: saleCollectedPaise + standaloneCollectedPaise,
      totalOutstandingPaise,
      totalAdvancePaise,
      negativeStockCount,
      estimatedStockValuationPaise,
    });
  } catch (err) {
    next(err);
  }
});
