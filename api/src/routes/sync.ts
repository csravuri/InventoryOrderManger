import { Router } from "express";
import { z } from "zod";
import { getSupabaseAdmin } from "../lib/supabase.js";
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
  deviceId: z.string().trim().min(1).max(120),
  events: z.array(syncEventSchema).max(200),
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
  const supabase = getSupabaseAdmin();

  const results: Array<{
    eventId: string;
    status: "applied" | "duplicate" | "error";
    error?: string;
    data?: unknown;
  }> = [];

  for (const event of events) {
    try {
      const { data: existing } = await supabase
        .from("sync_events")
        .select("event_id, shop_id, result")
        .eq("event_id", event.eventId)
        .maybeSingle();

      if (existing) {
        if (existing.shop_id !== shopId) {
          results.push({
            eventId: event.eventId,
            status: "error",
            error: "Event ID already used in a different shop",
          });
          continue;
        }
        results.push({ eventId: event.eventId, status: "duplicate", data: existing.result });
        continue;
      }

      const data = await applyEvent({
        shopId,
        deviceId,
        actorUserId,
        eventType: event.eventType,
        payload: event.payload,
      });

      await supabase.from("sync_events").insert({
        event_id: event.eventId,
        shop_id: shopId,
        device_id: deviceId,
        event_type: event.eventType,
        actor_user_id: actorUserId,
        payload: event.payload,
        result: (data ?? {}) as Record<string, unknown>,
      });

      results.push({ eventId: event.eventId, status: "applied", data });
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

syncRouter.get("/v1/shops/:shopId/sync/pull", requireShopMember, async (req, res) => {
  const shopId = req.shopId!;
  const sinceRaw = typeof req.query.since === "string" ? req.query.since : undefined;
  const since =
    sinceRaw && !Number.isNaN(Date.parse(sinceRaw)) ? new Date(sinceRaw).toISOString() : "1970-01-01T00:00:00.000Z";

  const supabase = getSupabaseAdmin();
  const serverTime = new Date().toISOString();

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
    supabase.from("uoms").select("*").eq("shop_id", shopId).gte("updated_at", since),
    supabase.from("items").select("*").eq("shop_id", shopId).gte("updated_at", since),
    supabase.from("item_uom_conversions").select("*").eq("shop_id", shopId).gte("updated_at", since),
    supabase.from("item_price_packs").select("*").eq("shop_id", shopId).gte("updated_at", since),
    supabase.from("customers").select("*").eq("shop_id", shopId).gte("updated_at", since),
    supabase.from("sku_stock").select("*").eq("shop_id", shopId).gte("updated_at", since),
    supabase.from("stock_movements").select("*").eq("shop_id", shopId).gte("server_received_at", since),
    supabase.from("purchases").select("*").eq("shop_id", shopId).gte("server_received_at", since),
    supabase.from("purchase_lines").select("*").eq("shop_id", shopId).gte("created_at", since),
    supabase.from("sales").select("*").eq("shop_id", shopId).gte("server_received_at", since),
    supabase.from("sale_lines").select("*").eq("shop_id", shopId).gte("created_at", since),
    supabase.from("payments").select("*").eq("shop_id", shopId).gte("server_received_at", since),
    supabase.from("customer_ledger").select("*").eq("shop_id", shopId).gte("server_received_at", since),
    supabase.from("stock_audits").select("*").eq("shop_id", shopId).gte("server_received_at", since),
  ]);

  const firstError = [
    uoms.error,
    items.error,
    conversions.error,
    pricePacks.error,
    customers.error,
    skuStock.error,
    stockMovements.error,
    purchases.error,
    purchaseLines.error,
    sales.error,
    saleLines.error,
    payments.error,
    customerLedger.error,
    stockAudits.error,
  ].find(Boolean);

  if (firstError) {
    res.status(500).json({ error: firstError.message });
    return;
  }

  res.json({
    serverTime,
    since,
    data: {
      uoms: uoms.data ?? [],
      items: items.data ?? [],
      item_uom_conversions: conversions.data ?? [],
      item_price_packs: pricePacks.data ?? [],
      customers: customers.data ?? [],
      sku_stock: skuStock.data ?? [],
      stock_movements: stockMovements.data ?? [],
      purchases: purchases.data ?? [],
      purchase_lines: purchaseLines.data ?? [],
      sales: sales.data ?? [],
      sale_lines: saleLines.data ?? [],
      payments: payments.data ?? [],
      customer_ledger: customerLedger.data ?? [],
      stock_audits: stockAudits.data ?? [],
    },
  });
});

interface ApplyEventContext {
  shopId: string;
  deviceId: string;
  actorUserId: string;
  eventType: z.infer<typeof syncEventSchema>["eventType"];
  payload: Record<string, unknown>;
}

const uomSchema = z.object({
  id: uuid,
  code: z.string().trim().min(1).max(16).toUpperCase(),
  name: z.string().trim().min(1).max(60),
  isActive: z.boolean().default(true),
});

const itemSchema = z.object({
  id: uuid,
  skuCode: z.string().trim().min(1).max(40),
  name: z.string().trim().min(1).max(150),
  description: z.string().max(500).nullable().optional(),
  baseUomId: uuid,
  imagePath: z.string().max(500).nullable().optional(),
  isActive: z.boolean().default(true),
});

const conversionSchema = z.object({
  id: uuid,
  itemId: uuid,
  uomId: uuid,
  factorToBase: z.number().int().positive(),
  isActive: z.boolean().default(true),
});

const pricePackSchema = z.object({
  id: uuid,
  itemId: uuid,
  uomId: uuid,
  packQty: z.number().int().positive(),
  baseQty: z.number().int().positive(),
  pricePaise: z.number().int().nonnegative(),
  status: z.enum(["active", "pending", "superseded", "rejected"]).default("active"),
});

const customerSchema = z.object({
  id: uuid,
  name: z.string().trim().min(1).max(120),
  phone: z.string().trim().max(30).nullable().optional(),
  address: z.string().max(300).nullable().optional(),
  notes: z.string().max(500).nullable().optional(),
  isActive: z.boolean().default(true),
});

const purchasePostSchema = z.object({
  id: uuid,
  purchaseNo: z.string().trim().min(1).max(60),
  supplierName: z.string().max(120).nullable().optional(),
  supplierRef: z.string().max(120).nullable().optional(),
  notes: z.string().max(500).nullable().optional(),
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
  orderNo: z.string().trim().min(1).max(60),
  customerId: uuid.nullable().optional(),
  customerNameSnapshot: z.string().max(120).nullable().optional(),
  subtotalPaise: z.number().int().nonnegative(),
  discountPaise: z.number().int().nonnegative().default(0),
  finalTotalPaise: z.number().int().nonnegative(),
  collectedPaise: z.number().int().nonnegative().default(0),
  notes: z.string().max(500).nullable().optional(),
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
  method: z.string().max(40).nullable().optional(),
  notes: z.string().max(500).nullable().optional(),
  paymentTime: z.string().datetime(),
});

const stockAuditPostSchema = z.object({
  id: uuid,
  movementId: uuid,
  itemId: uuid,
  systemQtyBase: z.number().int(),
  countedQtyBase: z.number().int(),
  diffQtyBase: z.number().int(),
  reason: z.string().max(300).nullable().optional(),
  auditTime: z.string().datetime(),
});

const txReverseSchema = z.object({
  txType: z.enum(["sale", "purchase", "payment"]),
  txId: uuid,
  reason: z.string().max(300).optional(),
  reversalTime: z.string().datetime(),
});

function must<T>(result: { data: T; error: { message: string } | null }): T {
  if (result.error) {
    throw new Error(result.error.message);
  }
  return result.data;
}

async function applyEvent(ctx: ApplyEventContext): Promise<unknown> {
  const { shopId, deviceId, actorUserId, eventType, payload } = ctx;
  const supabase = getSupabaseAdmin();
  const now = new Date().toISOString();

  switch (eventType) {
    case "UOM_UPSERT": {
      const d = uomSchema.parse(payload);
      must(
        await supabase.from("uoms").upsert(
          {
            id: d.id,
            shop_id: shopId,
            code: d.code,
            name: d.name,
            is_active: d.isActive,
            updated_at: now,
          },
          { onConflict: "id" },
        ),
      );
      return { id: d.id };
    }

    case "ITEM_UPSERT": {
      const d = itemSchema.parse(payload);
      must(
        await supabase.from("items").upsert(
          {
            id: d.id,
            shop_id: shopId,
            sku_code: d.skuCode,
            name: d.name,
            description: d.description ?? null,
            base_uom_id: d.baseUomId,
            image_path: d.imagePath ?? null,
            is_active: d.isActive,
            updated_by: actorUserId,
            updated_at: now,
          },
          { onConflict: "id" },
        ),
      );
      return { id: d.id };
    }

    case "ITEM_CONVERSION_UPSERT": {
      const d = conversionSchema.parse(payload);
      must(
        await supabase.from("item_uom_conversions").upsert(
          {
            id: d.id,
            shop_id: shopId,
            item_id: d.itemId,
            uom_id: d.uomId,
            factor_to_base: d.factorToBase,
            is_active: d.isActive,
            updated_at: now,
          },
          { onConflict: "id" },
        ),
      );
      return { id: d.id };
    }

    case "PRICE_PACK_UPSERT": {
      const d = pricePackSchema.parse(payload);
      must(
        await supabase.from("item_price_packs").upsert(
          {
            id: d.id,
            shop_id: shopId,
            item_id: d.itemId,
            uom_id: d.uomId,
            pack_qty: d.packQty,
            base_qty: d.baseQty,
            price_paise: d.pricePaise,
            status: d.status,
            created_by: actorUserId,
            approved_by: d.status === "active" ? actorUserId : null,
            approved_at: d.status === "active" ? now : null,
            updated_at: now,
          },
          { onConflict: "id" },
        ),
      );
      return { id: d.id };
    }

    case "CUSTOMER_UPSERT": {
      const d = customerSchema.parse(payload);
      must(
        await supabase.from("customers").upsert(
          {
            id: d.id,
            shop_id: shopId,
            name: d.name,
            phone: d.phone ?? null,
            address: d.address ?? null,
            notes: d.notes ?? null,
            is_active: d.isActive,
            updated_by: actorUserId,
            updated_at: now,
          },
          { onConflict: "id" },
        ),
      );
      return { id: d.id };
    }

    case "PURCHASE_POST": {
      const d = purchasePostSchema.parse(payload);
      const totalCostPaise = d.lines.reduce((sum, l) => sum + l.lineCostPaise, 0);

      must(
        await supabase.from("purchases").upsert(
          {
            id: d.id,
            shop_id: shopId,
            purchase_no: d.purchaseNo,
            supplier_name: d.supplierName ?? null,
            supplier_ref: d.supplierRef ?? null,
            notes: d.notes ?? null,
            total_cost_paise: totalCostPaise,
            status: "posted",
            device_id: deviceId,
            created_by: actorUserId,
            purchase_time: d.purchaseTime,
          },
          { onConflict: "id", ignoreDuplicates: true },
        ),
      );

      const affectedItems = new Set<string>();
      for (const line of d.lines) {
        if (line.baseQty !== line.enteredQty * line.conversionFactorSnapshot) {
          throw new Error(`Invalid baseQty for purchase line ${line.itemNameSnapshot}`);
        }
        must(
          await supabase.from("purchase_lines").upsert(
            {
              id: line.id,
              shop_id: shopId,
              purchase_id: d.id,
              item_id: line.itemId,
              item_name_snapshot: line.itemNameSnapshot,
              uom_id: line.uomId,
              uom_code_snapshot: line.uomCodeSnapshot,
              entered_qty: line.enteredQty,
              conversion_factor_snapshot: line.conversionFactorSnapshot,
              base_qty: line.baseQty,
              unit_cost_paise: line.unitCostPaise,
              line_cost_paise: line.lineCostPaise,
            },
            { onConflict: "id", ignoreDuplicates: true },
          ),
        );

        must(
          await supabase.from("stock_movements").upsert(
            {
              id: line.movementId,
              shop_id: shopId,
              item_id: line.itemId,
              qty_delta_base: line.baseQty,
              movement_type: "PURCHASE_IN",
              ref_type: "purchase",
              ref_id: d.id,
              note: d.purchaseNo,
              device_id: deviceId,
              created_by: actorUserId,
              event_time: d.purchaseTime,
            },
            { onConflict: "id", ignoreDuplicates: true },
          ),
        );

        // Update latest purchase cost only if this purchase is at least as recent.
        const unitCostPerBase = Math.round(line.lineCostPaise / line.baseQty);
        const { data: itemRow } = await supabase
          .from("items")
          .select("latest_purchase_at")
          .eq("id", line.itemId)
          .eq("shop_id", shopId)
          .maybeSingle();

        const currentLatestAt = itemRow?.latest_purchase_at
          ? Date.parse(itemRow.latest_purchase_at as string)
          : 0;
        if (!itemRow?.latest_purchase_at || Date.parse(d.purchaseTime) >= currentLatestAt) {
          must(
            await supabase
              .from("items")
              .update({
                latest_purchase_cost_paise: unitCostPerBase,
                latest_purchase_at: d.purchaseTime,
                updated_at: now,
              })
              .eq("id", line.itemId)
              .eq("shop_id", shopId),
          );
        }

        affectedItems.add(line.itemId);
      }

      for (const itemId of affectedItems) {
        must(await supabase.rpc("reconcile_sku_stock", { p_shop_id: shopId, p_item_id: itemId }));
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

      must(
        await supabase.from("sales").upsert(
          {
            id: d.id,
            shop_id: shopId,
            order_no: d.orderNo,
            customer_id: d.customerId ?? null,
            customer_name_snapshot: d.customerNameSnapshot ?? null,
            subtotal_paise: d.subtotalPaise,
            discount_paise: d.discountPaise,
            final_total_paise: d.finalTotalPaise,
            collected_paise: d.collectedPaise,
            notes: d.notes ?? null,
            status: "completed",
            device_id: deviceId,
            created_by: actorUserId,
            sale_time: d.saleTime,
          },
          { onConflict: "id", ignoreDuplicates: true },
        ),
      );

      const affectedItems = new Set<string>();
      for (const line of d.lines) {
        if (line.baseQty !== line.enteredQty * line.conversionFactorSnapshot) {
          throw new Error(`Invalid baseQty for sale line ${line.itemNameSnapshot}`);
        }
        must(
          await supabase.from("sale_lines").upsert(
            {
              id: line.id,
              shop_id: shopId,
              sale_id: d.id,
              item_id: line.itemId,
              item_name_snapshot: line.itemNameSnapshot,
              sku_code_snapshot: line.skuCodeSnapshot,
              uom_id: line.uomId,
              uom_code_snapshot: line.uomCodeSnapshot,
              entered_qty: line.enteredQty,
              conversion_factor_snapshot: line.conversionFactorSnapshot,
              base_qty: line.baseQty,
              calculated_paise: line.calculatedPaise,
              line_discount_paise: line.lineDiscountPaise,
              final_line_paise: line.finalLinePaise,
              is_manual_price: line.isManualPrice,
              pricing_breakdown_json: line.pricingBreakdown,
            },
            { onConflict: "id", ignoreDuplicates: true },
          ),
        );

        must(
          await supabase.from("stock_movements").upsert(
            {
              id: line.movementId,
              shop_id: shopId,
              item_id: line.itemId,
              qty_delta_base: -line.baseQty,
              movement_type: "SALE_OUT",
              ref_type: "sale",
              ref_id: d.id,
              note: d.orderNo,
              device_id: deviceId,
              created_by: actorUserId,
              event_time: d.saleTime,
            },
            { onConflict: "id", ignoreDuplicates: true },
          ),
        );

        affectedItems.add(line.itemId);
      }

      if (d.customerId) {
        if (d.dueLedgerId) {
          must(
            await supabase.from("customer_ledger").upsert(
              {
                id: d.dueLedgerId,
                shop_id: shopId,
                customer_id: d.customerId,
                entry_type: "SALE_DUE",
                amount_paise: d.finalTotalPaise,
                ref_type: "sale",
                ref_id: d.id,
                notes: d.orderNo,
                device_id: deviceId,
                created_by: actorUserId,
                event_time: d.saleTime,
              },
              { onConflict: "id", ignoreDuplicates: true },
            ),
          );
        }
        if (d.collectedPaise > 0 && d.paymentLedgerId) {
          must(
            await supabase.from("customer_ledger").upsert(
              {
                id: d.paymentLedgerId,
                shop_id: shopId,
                customer_id: d.customerId,
                entry_type: "PAYMENT",
                amount_paise: -d.collectedPaise,
                ref_type: "sale",
                ref_id: d.id,
                notes: `Collected for ${d.orderNo}`,
                device_id: deviceId,
                created_by: actorUserId,
                event_time: d.saleTime,
              },
              { onConflict: "id", ignoreDuplicates: true },
            ),
          );
        }
      }

      for (const itemId of affectedItems) {
        must(await supabase.rpc("reconcile_sku_stock", { p_shop_id: shopId, p_item_id: itemId }));
      }
      return { id: d.id };
    }

    case "PAYMENT_POST": {
      const d = paymentPostSchema.parse(payload);
      must(
        await supabase.from("payments").upsert(
          {
            id: d.id,
            shop_id: shopId,
            customer_id: d.customerId,
            amount_paise: d.amountPaise,
            method: d.method ?? null,
            notes: d.notes ?? null,
            status: "posted",
            device_id: deviceId,
            created_by: actorUserId,
            payment_time: d.paymentTime,
          },
          { onConflict: "id", ignoreDuplicates: true },
        ),
      );
      must(
        await supabase.from("customer_ledger").upsert(
          {
            id: d.ledgerId,
            shop_id: shopId,
            customer_id: d.customerId,
            entry_type: "PAYMENT",
            amount_paise: -d.amountPaise,
            ref_type: "payment",
            ref_id: d.id,
            notes: d.notes ?? "Customer payment",
            device_id: deviceId,
            created_by: actorUserId,
            event_time: d.paymentTime,
          },
          { onConflict: "id", ignoreDuplicates: true },
        ),
      );
      return { id: d.id };
    }

    case "STOCK_AUDIT_POST": {
      const d = stockAuditPostSchema.parse(payload);
      if (d.countedQtyBase - d.systemQtyBase !== d.diffQtyBase) {
        throw new Error("Stock audit diffQtyBase mismatch");
      }

      must(
        await supabase.from("stock_audits").upsert(
          {
            id: d.id,
            shop_id: shopId,
            item_id: d.itemId,
            system_qty_base: d.systemQtyBase,
            counted_qty_base: d.countedQtyBase,
            diff_qty_base: d.diffQtyBase,
            reason: d.reason ?? null,
            device_id: deviceId,
            created_by: actorUserId,
            audit_time: d.auditTime,
          },
          { onConflict: "id", ignoreDuplicates: true },
        ),
      );

      if (d.diffQtyBase !== 0) {
        must(
          await supabase.from("stock_movements").upsert(
            {
              id: d.movementId,
              shop_id: shopId,
              item_id: d.itemId,
              qty_delta_base: d.diffQtyBase,
              movement_type: d.diffQtyBase > 0 ? "STOCK_ADJUSTMENT_IN" : "STOCK_ADJUSTMENT_OUT",
              ref_type: "stock_audit",
              ref_id: d.id,
              note: d.reason ?? "Stock audit adjustment",
              device_id: deviceId,
              created_by: actorUserId,
              event_time: d.auditTime,
            },
            { onConflict: "id", ignoreDuplicates: true },
          ),
        );
        must(await supabase.rpc("reconcile_sku_stock", { p_shop_id: shopId, p_item_id: d.itemId }));
      }

      return { id: d.id };
    }

    case "TX_REVERSE": {
      const d = txReverseSchema.parse(payload);
      const table = d.txType === "sale" ? "sales" : d.txType === "purchase" ? "purchases" : "payments";
      const { data: txRow } = await supabase
        .from(table)
        .select("id, status")
        .eq("id", d.txId)
        .eq("shop_id", shopId)
        .maybeSingle();

      if (!txRow) {
        throw new Error(`${d.txType} not found`);
      }
      if (txRow.status === "reversed") {
        return { id: d.txId, alreadyReversed: true };
      }

      must(await supabase.from(table).update({ status: "reversed" }).eq("id", d.txId).eq("shop_id", shopId));

      const affectedItems = new Set<string>();
      const { data: origMovements } = await supabase
        .from("stock_movements")
        .select("item_id, qty_delta_base")
        .eq("shop_id", shopId)
        .eq("ref_type", d.txType)
        .eq("ref_id", d.txId);

      for (const m of origMovements ?? []) {
        const reverseDelta = -(m.qty_delta_base as number);
        must(
          await supabase.from("stock_movements").insert({
            id: crypto.randomUUID(),
            shop_id: shopId,
            item_id: m.item_id,
            qty_delta_base: reverseDelta,
            movement_type: reverseDelta >= 0 ? "REVERSAL_IN" : "REVERSAL_OUT",
            ref_type: `${d.txType}_reversal`,
            ref_id: d.txId,
            note: d.reason ?? `Reversal of ${d.txType}`,
            device_id: deviceId,
            created_by: actorUserId,
            event_time: d.reversalTime,
          }),
        );
        affectedItems.add(m.item_id as string);
      }

      const { data: origLedger } = await supabase
        .from("customer_ledger")
        .select("customer_id, amount_paise")
        .eq("shop_id", shopId)
        .eq("ref_type", d.txType)
        .eq("ref_id", d.txId);

      for (const l of origLedger ?? []) {
        must(
          await supabase.from("customer_ledger").insert({
            id: crypto.randomUUID(),
            shop_id: shopId,
            customer_id: l.customer_id,
            entry_type: "REVERSAL",
            amount_paise: -(l.amount_paise as number),
            ref_type: `${d.txType}_reversal`,
            ref_id: d.txId,
            notes: d.reason ?? `Reversal of ${d.txType}`,
            device_id: deviceId,
            created_by: actorUserId,
            event_time: d.reversalTime,
          }),
        );
      }

      for (const itemId of affectedItems) {
        must(await supabase.rpc("reconcile_sku_stock", { p_shop_id: shopId, p_item_id: itemId }));
      }
      return { id: d.txId, reversed: true };
    }
  }
}
