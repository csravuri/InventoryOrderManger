import type { Prisma } from "@prisma/client";
import { Router } from "express";
import { z } from "zod";
import { FIELD_LIMITS } from "../domain/constants.js";
import { getPrisma, toSnakeRows } from "../lib/prisma.js";
import { requireAuth, requireShopMember } from "../middleware/auth.js";

export const syncRouter = Router();

syncRouter.use(requireAuth);

const uuid = z.string().uuid();

const syncEventSchema = z.object({
  eventId: uuid,
  eventType: z.enum([
    "UOM_UPSERT",
    "ITEM_UPSERT",
    "ITEM_CONVERSION_UPSERT",
    "PRICE_PACK_UPSERT",
    "CUSTOMER_UPSERT",
    "PURCHASE_POST",
    "SALE_POST",
    "PAYMENT_POST",
    "STOCK_AUDIT_POST",
    "TX_REVERSE",
  ]),
  payload: z.record(z.unknown()),
});

const pushBodySchema = z.object({
  deviceId: z.string().trim().min(1).max(FIELD_LIMITS.deviceIdMax),
  events: z.array(syncEventSchema).max(FIELD_LIMITS.syncPushBatchMax),
});

syncRouter.post("/v1/shops/:shopId/sync/push", requireShopMember, async (req, res) => {
  const parsed = pushBodySchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: "Invalid sync push payload", details: parsed.error.flatten() });
    return;
  }

  const shopId = req.shopId!;
  const actorUserId = req.user!.id;
  const { deviceId, events } = parsed.data;
  const prisma = getPrisma();

  const results: Array<{
    eventId: string;
    status: "applied" | "duplicate" | "error";
    error?: string;
    data?: unknown;
  }> = [];

  // Track localUomId -> canonicalServerUomId mappings discovered within this batch
  // so subsequent ITEM_UPSERT / PRICE_PACK_UPSERT / SALE_POST events self-heal.
  const uomRemap = new Map<string, string>();

  // Preload already-processed eventIds in one query instead of per-event findUnique calls.
  const eventIds = Array.from(new Set(events.map((e) => e.eventId)));
  const existingRows =
    eventIds.length > 0
      ? await prisma.syncEvent.findMany({
          where: { eventId: { in: eventIds } },
          select: { eventId: true, shopId: true, result: true },
        })
      : [];
  const existingByEventId = new Map(existingRows.map((r) => [r.eventId, r]));

  for (const event of events) {
    try {
      const existing = existingByEventId.get(event.eventId);
      if (existing) {
        if (existing.shopId !== shopId) {
          throw new Error("Event ID already used in a different shop");
        }
        const prevResult = existing.result as { id?: string; replacedLocalId?: string } | null;
        if (prevResult?.id && prevResult.replacedLocalId && prevResult.id !== prevResult.replacedLocalId) {
          uomRemap.set(prevResult.replacedLocalId, prevResult.id);
        }
        results.push({ eventId: event.eventId, status: "duplicate", data: existing.result });
        continue;
      }

      const outcome = await prisma.$transaction(async (tx) => {
        const data = await applyEvent(tx, {
          shopId,
          deviceId,
          actorUserId,
          eventType: event.eventType,
          payload: event.payload,
          uomRemap,
        });

        await tx.syncEvent.create({
          data: {
            eventId: event.eventId,
            shopId,
            deviceId,
            eventType: event.eventType,
            actorUserId,
            payload: event.payload as Prisma.InputJsonValue,
            result: (data ?? {}) as Prisma.InputJsonValue,
          },
        });

        return { status: "applied" as const, data };
      });

      existingByEventId.set(event.eventId, {
        eventId: event.eventId,
        shopId,
        result: (outcome.data ?? {}) as Prisma.JsonValue,
      });
      results.push({ eventId: event.eventId, ...outcome });
    } catch (err) {
      results.push({
        eventId: event.eventId,
        status: "error",
        error: err instanceof Error ? err.message : String(err),
      });
    }
  }

  res.json({ results, serverTime: new Date().toISOString() });
});

syncRouter.get("/v1/shops/:shopId/sync/pull", requireShopMember, async (req, res, next) => {
  try {
    const shopId = req.shopId!;
    const sinceRaw = typeof req.query.since === "string" ? req.query.since : undefined;
    const since =
      sinceRaw && !Number.isNaN(Date.parse(sinceRaw))
        ? new Date(sinceRaw)
        : new Date("1970-01-01T00:00:00.000Z");
    const serverTime = new Date().toISOString();
    const prisma = getPrisma();
    const wrap = (rows: unknown[]) => toSnakeRows(rows as Array<Record<string, unknown>>);

    if (req.query.uomsOnly === "true") {
      const uoms = await prisma.uom.findMany({ where: { shopId } });
      res.json({
        serverTime,
        since: since.toISOString(),
        data: { uoms: wrap(uoms) },
      });
      return;
    }

    const [
      uoms,
      items,
      conversions,
      pricePacks,
      customers,
      skuStock,
      stockMovements,
      purchases,
      purchaseLines,
      sales,
      saleLines,
      payments,
      customerLedger,
      stockAudits,
    ] = await Promise.all([
      prisma.uom.findMany({ where: { shopId, updatedAt: { gte: since } } }),
      prisma.item.findMany({ where: { shopId, updatedAt: { gte: since } } }),
      prisma.itemUomConversion.findMany({ where: { shopId, updatedAt: { gte: since } } }),
      prisma.itemPricePack.findMany({ where: { shopId, updatedAt: { gte: since } } }),
      prisma.customer.findMany({ where: { shopId, updatedAt: { gte: since } } }),
      prisma.skuStock.findMany({ where: { shopId, updatedAt: { gte: since } } }),
      prisma.stockMovement.findMany({ where: { shopId, serverReceivedAt: { gte: since } } }),
      prisma.purchase.findMany({ where: { shopId, serverReceivedAt: { gte: since } } }),
      prisma.purchaseLine.findMany({ where: { shopId, createdAt: { gte: since } } }),
      prisma.sale.findMany({ where: { shopId, serverReceivedAt: { gte: since } } }),
      prisma.saleLine.findMany({ where: { shopId, createdAt: { gte: since } } }),
      prisma.payment.findMany({ where: { shopId, serverReceivedAt: { gte: since } } }),
      prisma.customerLedger.findMany({ where: { shopId, serverReceivedAt: { gte: since } } }),
      prisma.stockAudit.findMany({ where: { shopId, serverReceivedAt: { gte: since } } }),
    ]);

    res.json({
      serverTime,
      since: since.toISOString(),
      data: {
        uoms: wrap(uoms),
        items: wrap(items),
        item_uom_conversions: wrap(conversions),
        item_price_packs: wrap(pricePacks),
        customers: wrap(customers),
        sku_stock: wrap(skuStock),
        stock_movements: wrap(stockMovements),
        purchases: wrap(purchases),
        purchase_lines: wrap(purchaseLines),
        sales: wrap(sales),
        sale_lines: wrap(saleLines),
        payments: wrap(payments),
        customer_ledger: wrap(customerLedger),
        stock_audits: wrap(stockAudits),
      },
    });
  } catch (err) {
    next(err);
  }
});

interface ApplyEventContext {
  shopId: string;
  deviceId: string;
  actorUserId: string;
  eventType: z.infer<typeof syncEventSchema>["eventType"];
  payload: Record<string, unknown>;
  uomRemap: Map<string, string>;
}

const uomSchema = z.object({
  id: uuid,
  code: z.string().trim().min(1).max(FIELD_LIMITS.codeMax).toUpperCase(),
  name: z.string().trim().min(1).max(FIELD_LIMITS.shortNameMax),
  isActive: z.boolean().default(true),
});

const itemSchema = z.object({
  id: uuid,
  skuCode: z.string().trim().min(1).max(FIELD_LIMITS.skuCodeMax),
  name: z.string().trim().min(1).max(FIELD_LIMITS.itemNameMax),
  description: z.string().max(FIELD_LIMITS.notesMax).nullable().optional(),
  baseUomId: uuid,
  baseUomCode: z.string().trim().min(1).max(FIELD_LIMITS.codeMax).toUpperCase().optional(),
  imagePath: z.string().max(FIELD_LIMITS.notesMax).nullable().optional(),
  isActive: z.boolean().default(true),
});

const conversionSchema = z.object({
  id: uuid,
  itemId: uuid,
  uomId: uuid,
  uomCode: z.string().trim().min(1).max(FIELD_LIMITS.codeMax).toUpperCase().optional(),
  factorToBase: z.number().int().positive(),
  isActive: z.boolean().default(true),
});

const pricePackSchema = z.object({
  id: uuid,
  itemId: uuid,
  uomId: uuid,
  uomCode: z.string().trim().min(1).max(FIELD_LIMITS.codeMax).toUpperCase().optional(),
  packQty: z.number().int().positive(),
  baseQty: z.number().int().positive(),
  pricePaise: z.number().int().nonnegative(),
  status: z.enum(["active", "pending", "superseded", "rejected"]).default("active"),
});

const customerSchema = z.object({
  id: uuid,
  name: z.string().trim().min(1).max(FIELD_LIMITS.nameMax),
  phone: z.string().trim().max(FIELD_LIMITS.phoneMax).nullable().optional(),
  address: z.string().max(FIELD_LIMITS.addressMax).nullable().optional(),
  notes: z.string().max(FIELD_LIMITS.notesMax).nullable().optional(),
  isActive: z.boolean().default(true),
});

const purchasePostSchema = z.object({
  id: uuid,
  purchaseNo: z.string().trim().min(1).max(FIELD_LIMITS.shortNameMax),
  supplierName: z.string().max(FIELD_LIMITS.nameMax).nullable().optional(),
  supplierRef: z.string().max(FIELD_LIMITS.nameMax).nullable().optional(),
  notes: z.string().max(FIELD_LIMITS.notesMax).nullable().optional(),
  purchaseTime: z.string().datetime(),
  lines: z
    .array(
      z.object({
        id: uuid,
        movementId: uuid,
        itemId: uuid,
        itemNameSnapshot: z.string().min(1),
        uomId: uuid,
        uomCodeSnapshot: z.string().min(1),
        enteredQty: z.number().int().positive(),
        conversionFactorSnapshot: z.number().int().positive(),
        baseQty: z.number().int().positive(),
        unitCostPaise: z.number().int().nonnegative(),
        lineCostPaise: z.number().int().nonnegative(),
      }),
    )
    .min(1),
});

const salePostSchema = z.object({
  id: uuid,
  orderNo: z.string().trim().min(1).max(FIELD_LIMITS.shortNameMax),
  customerId: uuid.nullable().optional(),
  customerNameSnapshot: z.string().max(FIELD_LIMITS.nameMax).nullable().optional(),
  subtotalPaise: z.number().int().nonnegative(),
  discountPaise: z.number().int().nonnegative().default(0),
  finalTotalPaise: z.number().int().nonnegative(),
  collectedPaise: z.number().int().nonnegative().default(0),
  notes: z.string().max(FIELD_LIMITS.notesMax).nullable().optional(),
  saleTime: z.string().datetime(),
  dueLedgerId: uuid.nullable().optional(),
  paymentLedgerId: uuid.nullable().optional(),
  lines: z
    .array(
      z.object({
        id: uuid,
        movementId: uuid,
        itemId: uuid,
        itemNameSnapshot: z.string().min(1),
        skuCodeSnapshot: z.string().min(1),
        uomId: uuid,
        uomCodeSnapshot: z.string().min(1),
        enteredQty: z.number().int().positive(),
        conversionFactorSnapshot: z.number().int().positive(),
        baseQty: z.number().int().positive(),
        calculatedPaise: z.number().int().nonnegative(),
        lineDiscountPaise: z.number().int().nonnegative().default(0),
        finalLinePaise: z.number().int().nonnegative(),
        isManualPrice: z.boolean().default(false),
        pricingBreakdown: z.array(z.record(z.unknown())).default([]),
      }),
    )
    .min(1),
});

const paymentPostSchema = z.object({
  id: uuid,
  ledgerId: uuid,
  customerId: uuid,
  amountPaise: z.number().int().positive(),
  method: z.string().max(FIELD_LIMITS.paymentMethodMax).nullable().optional(),
  notes: z.string().max(FIELD_LIMITS.notesMax).nullable().optional(),
  paymentTime: z.string().datetime(),
});

const stockAuditPostSchema = z.object({
  id: uuid,
  movementId: uuid,
  itemId: uuid,
  systemQtyBase: z.number().int(),
  countedQtyBase: z.number().int(),
  diffQtyBase: z.number().int(),
  reason: z.string().max(FIELD_LIMITS.reasonMax).nullable().optional(),
  auditTime: z.string().datetime(),
});

const txReverseSchema = z.object({
  txType: z.enum(["sale", "purchase", "payment"]),
  txId: uuid,
  reason: z.string().max(FIELD_LIMITS.reasonMax).optional(),
  reversalTime: z.string().datetime(),
});

async function reconcileSkuStock(
  tx: Prisma.TransactionClient,
  shopId: string,
  itemId: string,
): Promise<void> {
  const agg = await tx.stockMovement.aggregate({
    where: { shopId, itemId },
    _sum: { qtyDeltaBase: true },
  });
  const total = agg._sum.qtyDeltaBase ?? 0n;
  const now = new Date();
  await tx.skuStock.upsert({
    where: { shopId_itemId: { shopId, itemId } },
    create: { shopId, itemId, qtyBase: total, version: 1n, updatedAt: now },
    update: { qtyBase: total, version: { increment: 1n }, updatedAt: now },
  });
}

function assertShopMatch(existingShopId: string | undefined, shopId: string, entity: string): void {
  if (existingShopId && existingShopId !== shopId) {
    throw new Error(`${entity} ID belongs to a different shop`);
  }
}

async function resolveUomId(
  tx: Prisma.TransactionClient,
  shopId: string,
  uomId: string,
  uomRemap: Map<string, string>,
  uomCode?: string,
): Promise<string | null> {
  const candidateId = uomRemap.get(uomId) ?? uomId;
  const byId = await tx.uom.findFirst({
    where: { id: candidateId, shopId },
    select: { id: true },
  });
  if (byId) {
    return byId.id;
  }
  if (uomCode) {
    const byCode = await tx.uom.findUnique({
      where: { shopId_code: { shopId, code: uomCode.toUpperCase() } },
      select: { id: true },
    });
    if (byCode) {
      uomRemap.set(uomId, byCode.id);
      return byCode.id;
    }
  }
  return null;
}

async function applyEvent(
  tx: Prisma.TransactionClient,
  ctx: ApplyEventContext,
): Promise<unknown> {
  const { shopId, deviceId, actorUserId, eventType, payload, uomRemap } = ctx;
  const now = new Date();

  switch (eventType) {
    case "UOM_UPSERT": {
      const d = uomSchema.parse(payload);
      const existingById = await tx.uom.findUnique({
        where: { id: d.id },
        select: { shopId: true },
      });
      assertShopMatch(existingById?.shopId, shopId, "UOM");
      if (existingById) {
        await tx.uom.update({
          where: { id: d.id },
          data: { code: d.code, name: d.name, isActive: d.isActive, updatedAt: now },
        });
        return { id: d.id };
      }
      const existingByCode = await tx.uom.findUnique({
        where: { shopId_code: { shopId, code: d.code } },
        select: { id: true },
      });
      if (existingByCode) {
        await tx.uom.update({
          where: { id: existingByCode.id },
          data: { name: d.name, isActive: d.isActive, updatedAt: now },
        });
        uomRemap.set(d.id, existingByCode.id);
        return { id: existingByCode.id, replacedLocalId: d.id };
      }
      await tx.uom.create({
        data: { id: d.id, shopId, code: d.code, name: d.name, isActive: d.isActive, updatedAt: now },
      });
      return { id: d.id };
    }

    case "ITEM_UPSERT": {
      const d = itemSchema.parse(payload);
      const existing = await tx.item.findUnique({ where: { id: d.id }, select: { shopId: true } });
      assertShopMatch(existing?.shopId, shopId, "Item");
      const baseUomId = await resolveUomId(tx, shopId, d.baseUomId, uomRemap, d.baseUomCode);
      if (!baseUomId) {
        throw new Error(`Base UOM not found for item ${d.name}. Please sync UOMs and retry.`);
      }
      await tx.item.upsert({
        where: { id: d.id },
        create: {
          id: d.id,
          shopId,
          skuCode: d.skuCode,
          name: d.name,
          description: d.description ?? null,
          baseUomId,
          imagePath: d.imagePath ?? null,
          isActive: d.isActive,
          createdBy: actorUserId,
          updatedBy: actorUserId,
          updatedAt: now,
        },
        update: {
          skuCode: d.skuCode,
          name: d.name,
          description: d.description ?? null,
          baseUomId,
          imagePath: d.imagePath ?? null,
          isActive: d.isActive,
          updatedBy: actorUserId,
          updatedAt: now,
        },
      });
      return { id: d.id };
    }

    case "ITEM_CONVERSION_UPSERT": {
      const d = conversionSchema.parse(payload);
      const existing = await tx.itemUomConversion.findUnique({
        where: { id: d.id },
        select: { shopId: true },
      });
      assertShopMatch(existing?.shopId, shopId, "Item conversion");
      const uomId = await resolveUomId(tx, shopId, d.uomId, uomRemap, d.uomCode);
      if (!uomId) {
        throw new Error(`UOM not found for item conversion (${d.uomCode ?? d.uomId}). Please sync UOMs and retry.`);
      }
      await tx.itemUomConversion.upsert({
        where: { id: d.id },
        create: {
          id: d.id,
          shopId,
          itemId: d.itemId,
          uomId,
          factorToBase: BigInt(d.factorToBase),
          isActive: d.isActive,
          updatedAt: now,
        },
        update: {
          uomId,
          factorToBase: BigInt(d.factorToBase),
          isActive: d.isActive,
          updatedAt: now,
        },
      });
      return { id: d.id };
    }

    case "PRICE_PACK_UPSERT": {
      const d = pricePackSchema.parse(payload);
      const existing = await tx.itemPricePack.findUnique({
        where: { id: d.id },
        select: { shopId: true },
      });
      assertShopMatch(existing?.shopId, shopId, "Price pack");
      let uomId = await resolveUomId(tx, shopId, d.uomId, uomRemap, d.uomCode);
      // Safe recovery for older clients (e.g. 2.0.0+6) whose stale local UOM UUID
      // was dropped before sync: packQty === baseQty guarantees it is the item's base UOM.
      if (!uomId && d.packQty === d.baseQty) {
        const parentItem = await tx.item.findFirst({
          where: { id: d.itemId, shopId },
          select: { baseUomId: true },
        });
        if (parentItem) {
          uomId = parentItem.baseUomId;
          uomRemap.set(d.uomId, uomId);
        }
      }
      if (!uomId) {
        throw new Error(`UOM not found for price pack (${d.uomCode ?? d.uomId}). Please update the app and sync.`);
      }
      const approved = d.status === "active";
      await tx.itemPricePack.upsert({
        where: { id: d.id },
        create: {
          id: d.id,
          shopId,
          itemId: d.itemId,
          uomId,
          packQty: BigInt(d.packQty),
          baseQty: BigInt(d.baseQty),
          pricePaise: BigInt(d.pricePaise),
          status: d.status,
          createdBy: actorUserId,
          approvedBy: approved ? actorUserId : null,
          approvedAt: approved ? now : null,
          updatedAt: now,
        },
        update: {
          uomId,
          packQty: BigInt(d.packQty),
          baseQty: BigInt(d.baseQty),
          pricePaise: BigInt(d.pricePaise),
          status: d.status,
          approvedBy: approved ? actorUserId : null,
          approvedAt: approved ? now : null,
          updatedAt: now,
        },
      });
      return { id: d.id };
    }

    case "CUSTOMER_UPSERT": {
      const d = customerSchema.parse(payload);
      const existing = await tx.customer.findUnique({
        where: { id: d.id },
        select: { shopId: true },
      });
      assertShopMatch(existing?.shopId, shopId, "Customer");
      await tx.customer.upsert({
        where: { id: d.id },
        create: {
          id: d.id,
          shopId,
          name: d.name,
          phone: d.phone ?? null,
          address: d.address ?? null,
          notes: d.notes ?? null,
          isActive: d.isActive,
          createdBy: actorUserId,
          updatedBy: actorUserId,
          updatedAt: now,
        },
        update: {
          name: d.name,
          phone: d.phone ?? null,
          address: d.address ?? null,
          notes: d.notes ?? null,
          isActive: d.isActive,
          updatedBy: actorUserId,
          updatedAt: now,
        },
      });
      return { id: d.id };
    }

    case "PURCHASE_POST": {
      const d = purchasePostSchema.parse(payload);
      const purchaseTime = new Date(d.purchaseTime);
      const totalCostPaise = d.lines.reduce((sum, l) => sum + l.lineCostPaise, 0);

      await tx.purchase.createMany({
        data: [
          {
            id: d.id,
            shopId,
            purchaseNo: d.purchaseNo,
            supplierName: d.supplierName ?? null,
            supplierRef: d.supplierRef ?? null,
            notes: d.notes ?? null,
            totalCostPaise: BigInt(totalCostPaise),
            status: "posted",
            deviceId,
            createdBy: actorUserId,
            purchaseTime,
          },
        ],
        skipDuplicates: true,
      });

      const affectedItems = new Set<string>();
      for (const line of d.lines) {
        if (line.baseQty !== line.enteredQty * line.conversionFactorSnapshot) {
          throw new Error(`Invalid baseQty for purchase line ${line.itemNameSnapshot}`);
        }
        const resolvedUomId = await resolveUomId(tx, shopId, line.uomId, uomRemap, line.uomCodeSnapshot);
        if (!resolvedUomId) {
          throw new Error(`UOM not found for purchase line ${line.itemNameSnapshot} (${line.uomCodeSnapshot})`);
        }
        await tx.purchaseLine.createMany({
          data: [
            {
              id: line.id,
              shopId,
              purchaseId: d.id,
              itemId: line.itemId,
              itemNameSnapshot: line.itemNameSnapshot,
              uomId: resolvedUomId,
              uomCodeSnapshot: line.uomCodeSnapshot,
              enteredQty: BigInt(line.enteredQty),
              conversionFactorSnapshot: BigInt(line.conversionFactorSnapshot),
              baseQty: BigInt(line.baseQty),
              unitCostPaise: BigInt(line.unitCostPaise),
              lineCostPaise: BigInt(line.lineCostPaise),
            },
          ],
          skipDuplicates: true,
        });

        await tx.stockMovement.createMany({
          data: [
            {
              id: line.movementId,
              shopId,
              itemId: line.itemId,
              qtyDeltaBase: BigInt(line.baseQty),
              movementType: "PURCHASE_IN",
              refType: "purchase",
              refId: d.id,
              note: d.purchaseNo,
              deviceId,
              createdBy: actorUserId,
              eventTime: purchaseTime,
            },
          ],
          skipDuplicates: true,
        });

        const unitCostPerBase = Math.round(line.lineCostPaise / line.baseQty);
        await tx.item.updateMany({
          where: {
            id: line.itemId,
            shopId,
            OR: [
              { latestPurchaseAt: null },
              { latestPurchaseAt: { lte: purchaseTime } },
            ],
          },
          data: {
            latestPurchaseCostPaise: BigInt(unitCostPerBase),
            latestPurchaseAt: purchaseTime,
            updatedAt: now,
          },
        });

        affectedItems.add(line.itemId);
      }

      for (const itemId of affectedItems) {
        await reconcileSkuStock(tx, shopId, itemId);
      }
      return { id: d.id, totalCostPaise };
    }

    case "SALE_POST": {
      const d = salePostSchema.parse(payload);
      if (d.subtotalPaise - d.discountPaise !== d.finalTotalPaise) {
        throw new Error("Sale finalTotalPaise must equal subtotalPaise - discountPaise");
      }
      if (!d.customerId && d.collectedPaise !== d.finalTotalPaise) {
        throw new Error("Walk-in sales require collectedPaise to equal finalTotalPaise");
      }
      const saleTime = new Date(d.saleTime);

      await tx.sale.createMany({
        data: [
          {
            id: d.id,
            shopId,
            orderNo: d.orderNo,
            customerId: d.customerId ?? null,
            customerNameSnapshot: d.customerNameSnapshot ?? null,
            subtotalPaise: BigInt(d.subtotalPaise),
            discountPaise: BigInt(d.discountPaise),
            finalTotalPaise: BigInt(d.finalTotalPaise),
            collectedPaise: BigInt(d.collectedPaise),
            notes: d.notes ?? null,
            status: "completed",
            deviceId,
            createdBy: actorUserId,
            saleTime,
          },
        ],
        skipDuplicates: true,
      });

      const affectedItems = new Set<string>();
      for (const line of d.lines) {
        if (line.baseQty !== line.enteredQty * line.conversionFactorSnapshot) {
          throw new Error(`Invalid baseQty for sale line ${line.itemNameSnapshot}`);
        }
        const resolvedUomId = await resolveUomId(tx, shopId, line.uomId, uomRemap, line.uomCodeSnapshot);
        if (!resolvedUomId) {
          throw new Error(`UOM not found for sale line ${line.itemNameSnapshot} (${line.uomCodeSnapshot})`);
        }
        await tx.saleLine.createMany({
          data: [
            {
              id: line.id,
              shopId,
              saleId: d.id,
              itemId: line.itemId,
              itemNameSnapshot: line.itemNameSnapshot,
              skuCodeSnapshot: line.skuCodeSnapshot,
              uomId: resolvedUomId,
              uomCodeSnapshot: line.uomCodeSnapshot,
              enteredQty: BigInt(line.enteredQty),
              conversionFactorSnapshot: BigInt(line.conversionFactorSnapshot),
              baseQty: BigInt(line.baseQty),
              calculatedPaise: BigInt(line.calculatedPaise),
              lineDiscountPaise: BigInt(line.lineDiscountPaise),
              finalLinePaise: BigInt(line.finalLinePaise),
              isManualPrice: line.isManualPrice,
              pricingBreakdownJson: line.pricingBreakdown as Prisma.InputJsonValue,
            },
          ],
          skipDuplicates: true,
        });

        await tx.stockMovement.createMany({
          data: [
            {
              id: line.movementId,
              shopId,
              itemId: line.itemId,
              qtyDeltaBase: BigInt(-line.baseQty),
              movementType: "SALE_OUT",
              refType: "sale",
              refId: d.id,
              note: d.orderNo,
              deviceId,
              createdBy: actorUserId,
              eventTime: saleTime,
            },
          ],
          skipDuplicates: true,
        });

        affectedItems.add(line.itemId);
      }

      if (d.customerId) {
        const ledgerEntries: Prisma.CustomerLedgerCreateManyInput[] = [];
        if (d.dueLedgerId) {
          ledgerEntries.push({
            id: d.dueLedgerId,
            shopId,
            customerId: d.customerId,
            entryType: "SALE_DUE",
            amountPaise: BigInt(d.finalTotalPaise),
            refType: "sale",
            refId: d.id,
            notes: d.orderNo,
            deviceId,
            createdBy: actorUserId,
            eventTime: saleTime,
          });
        }
        if (d.collectedPaise > 0 && d.paymentLedgerId) {
          ledgerEntries.push({
            id: d.paymentLedgerId,
            shopId,
            customerId: d.customerId,
            entryType: "PAYMENT",
            amountPaise: BigInt(-d.collectedPaise),
            refType: "sale",
            refId: d.id,
            notes: `Collected for ${d.orderNo}`,
            deviceId,
            createdBy: actorUserId,
            eventTime: saleTime,
          });
        }
        if (ledgerEntries.length > 0) {
          await tx.customerLedger.createMany({ data: ledgerEntries, skipDuplicates: true });
        }
      }

      for (const itemId of affectedItems) {
        await reconcileSkuStock(tx, shopId, itemId);
      }
      return { id: d.id };
    }

    case "PAYMENT_POST": {
      const d = paymentPostSchema.parse(payload);
      const paymentTime = new Date(d.paymentTime);
      await tx.payment.createMany({
        data: [
          {
            id: d.id,
            shopId,
            customerId: d.customerId,
            amountPaise: BigInt(d.amountPaise),
            method: d.method ?? null,
            notes: d.notes ?? null,
            status: "posted",
            deviceId,
            createdBy: actorUserId,
            paymentTime,
          },
        ],
        skipDuplicates: true,
      });
      await tx.customerLedger.createMany({
        data: [
          {
            id: d.ledgerId,
            shopId,
            customerId: d.customerId,
            entryType: "PAYMENT",
            amountPaise: BigInt(-d.amountPaise),
            refType: "payment",
            refId: d.id,
            notes: d.notes ?? "Customer payment",
            deviceId,
            createdBy: actorUserId,
            eventTime: paymentTime,
          },
        ],
        skipDuplicates: true,
      });
      return { id: d.id };
    }

    case "STOCK_AUDIT_POST": {
      const d = stockAuditPostSchema.parse(payload);
      if (d.countedQtyBase - d.systemQtyBase !== d.diffQtyBase) {
        throw new Error("Stock audit diffQtyBase mismatch");
      }
      const auditTime = new Date(d.auditTime);

      await tx.stockAudit.createMany({
        data: [
          {
            id: d.id,
            shopId,
            itemId: d.itemId,
            systemQtyBase: BigInt(d.systemQtyBase),
            countedQtyBase: BigInt(d.countedQtyBase),
            diffQtyBase: BigInt(d.diffQtyBase),
            reason: d.reason ?? null,
            deviceId,
            createdBy: actorUserId,
            auditTime,
          },
        ],
        skipDuplicates: true,
      });

      if (d.diffQtyBase !== 0) {
        await tx.stockMovement.createMany({
          data: [
            {
              id: d.movementId,
              shopId,
              itemId: d.itemId,
              qtyDeltaBase: BigInt(d.diffQtyBase),
              movementType: d.diffQtyBase > 0 ? "STOCK_ADJUSTMENT_IN" : "STOCK_ADJUSTMENT_OUT",
              refType: "stock_audit",
              refId: d.id,
              note: d.reason ?? "Stock audit adjustment",
              deviceId,
              createdBy: actorUserId,
              eventTime: auditTime,
            },
          ],
          skipDuplicates: true,
        });
        await reconcileSkuStock(tx, shopId, d.itemId);
      }

      return { id: d.id };
    }

    case "TX_REVERSE": {
      const d = txReverseSchema.parse(payload);
      const reversalTime = new Date(d.reversalTime);

      if (d.txType === "sale") {
        const txRow = await tx.sale.findFirst({
          where: { id: d.txId, shopId },
          select: { id: true, status: true },
        });
        if (!txRow) throw new Error("sale not found");
        if (txRow.status === "reversed") return { id: d.txId, alreadyReversed: true };
        await tx.sale.update({ where: { id: d.txId }, data: { status: "reversed" } });
      } else if (d.txType === "purchase") {
        const txRow = await tx.purchase.findFirst({
          where: { id: d.txId, shopId },
          select: { id: true, status: true },
        });
        if (!txRow) throw new Error("purchase not found");
        if (txRow.status === "reversed") return { id: d.txId, alreadyReversed: true };
        await tx.purchase.update({ where: { id: d.txId }, data: { status: "reversed" } });
      } else {
        const txRow = await tx.payment.findFirst({
          where: { id: d.txId, shopId },
          select: { id: true, status: true },
        });
        if (!txRow) throw new Error("payment not found");
        if (txRow.status === "reversed") return { id: d.txId, alreadyReversed: true };
        await tx.payment.update({ where: { id: d.txId }, data: { status: "reversed" } });
      }

      const affectedItems = new Set<string>();
      const origMovements = await tx.stockMovement.findMany({
        where: { shopId, refType: d.txType, refId: d.txId },
        select: { itemId: true, qtyDeltaBase: true },
      });

      if (origMovements.length > 0) {
        await tx.stockMovement.createMany({
          data: origMovements.map((m) => {
            affectedItems.add(m.itemId);
            const reverseDelta = -m.qtyDeltaBase;
            return {
              id: crypto.randomUUID(),
              shopId,
              itemId: m.itemId,
              qtyDeltaBase: reverseDelta,
              movementType: reverseDelta >= 0n ? "REVERSAL_IN" : "REVERSAL_OUT",
              refType: `${d.txType}_reversal`,
              refId: d.txId,
              note: d.reason ?? `Reversal of ${d.txType}`,
              deviceId,
              createdBy: actorUserId,
              eventTime: reversalTime,
            };
          }),
        });
      }

      const origLedger = await tx.customerLedger.findMany({
        where: { shopId, refType: d.txType, refId: d.txId },
        select: { customerId: true, amountPaise: true },
      });

      if (origLedger.length > 0) {
        await tx.customerLedger.createMany({
          data: origLedger.map((l) => ({
            id: crypto.randomUUID(),
            shopId,
            customerId: l.customerId,
            entryType: "REVERSAL",
            amountPaise: -l.amountPaise,
            refType: `${d.txType}_reversal`,
            refId: d.txId,
            notes: d.reason ?? `Reversal of ${d.txType}`,
            deviceId,
            createdBy: actorUserId,
            eventTime: reversalTime,
          })),
        });
      }

      for (const itemId of affectedItems) {
        await reconcileSkuStock(tx, shopId, itemId);
      }
      return { id: d.txId, reversed: true };
    }
  }
}
