import { Router } from "express";
import type { PoolClient } from "pg";
import { z } from "zod";
import { query, withTransaction } from "../lib/db.js";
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

  const results: Array<{
    eventId: string;
    status: "applied" | "duplicate" | "error";
    error?: string;
    data?: unknown;
  }> = [];

  for (const event of events) {
    try {
      const outcome = await withTransaction(async (client) => {
        const existing = await client.query<{ shop_id: string; result: unknown }>(
          `select shop_id, result from public.sync_events where event_id = $1`,
          [event.eventId],
        );

        if (existing.rows.length > 0) {
          if (existing.rows[0].shop_id !== shopId) {
            throw new Error("Event ID already used in a different shop");
          }
          return { status: "duplicate" as const, data: existing.rows[0].result };
        }

        const data = await applyEvent(client, {
          shopId,
          deviceId,
          actorUserId,
          eventType: event.eventType,
          payload: event.payload,
        });

        await client.query(
          `insert into public.sync_events (event_id, shop_id, device_id, event_type, actor_user_id, payload, result)
           values ($1, $2, $3, $4, $5, $6::jsonb, $7::jsonb)`,
          [
            event.eventId,
            shopId,
            deviceId,
            event.eventType,
            actorUserId,
            JSON.stringify(event.payload),
            JSON.stringify(data ?? {}),
          ],
        );

        return { status: "applied" as const, data };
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
        ? new Date(sinceRaw).toISOString()
        : "1970-01-01T00:00:00.000Z";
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
      query(`select * from public.uoms where shop_id = $1 and updated_at >= $2`, [shopId, since]),
      query(`select * from public.items where shop_id = $1 and updated_at >= $2`, [shopId, since]),
      query(
        `select * from public.item_uom_conversions where shop_id = $1 and updated_at >= $2`,
        [shopId, since],
      ),
      query(
        `select * from public.item_price_packs where shop_id = $1 and updated_at >= $2`,
        [shopId, since],
      ),
      query(`select * from public.customers where shop_id = $1 and updated_at >= $2`, [
        shopId,
        since,
      ]),
      query(`select * from public.sku_stock where shop_id = $1 and updated_at >= $2`, [
        shopId,
        since,
      ]),
      query(
        `select * from public.stock_movements where shop_id = $1 and server_received_at >= $2`,
        [shopId, since],
      ),
      query(`select * from public.purchases where shop_id = $1 and server_received_at >= $2`, [
        shopId,
        since,
      ]),
      query(`select * from public.purchase_lines where shop_id = $1 and created_at >= $2`, [
        shopId,
        since,
      ]),
      query(`select * from public.sales where shop_id = $1 and server_received_at >= $2`, [
        shopId,
        since,
      ]),
      query(`select * from public.sale_lines where shop_id = $1 and created_at >= $2`, [
        shopId,
        since,
      ]),
      query(`select * from public.payments where shop_id = $1 and server_received_at >= $2`, [
        shopId,
        since,
      ]),
      query(
        `select * from public.customer_ledger where shop_id = $1 and server_received_at >= $2`,
        [shopId, since],
      ),
      query(`select * from public.stock_audits where shop_id = $1 and server_received_at >= $2`, [
        shopId,
        since,
      ]),
    ]);

    res.json({
      serverTime,
      since,
      data: {
        uoms: uoms.rows,
        items: items.rows,
        item_uom_conversions: conversions.rows,
        item_price_packs: pricePacks.rows,
        customers: customers.rows,
        sku_stock: skuStock.rows,
        stock_movements: stockMovements.rows,
        purchases: purchases.rows,
        purchase_lines: purchaseLines.rows,
        sales: sales.rows,
        sale_lines: saleLines.rows,
        payments: payments.rows,
        customer_ledger: customerLedger.rows,
        stock_audits: stockAudits.rows,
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

async function applyEvent(client: PoolClient, ctx: ApplyEventContext): Promise<unknown> {
  const { shopId, deviceId, actorUserId, eventType, payload } = ctx;
  const now = new Date().toISOString();

  switch (eventType) {
    case "UOM_UPSERT": {
      const d = uomSchema.parse(payload);
      await client.query(
        `insert into public.uoms (id, shop_id, code, name, is_active, updated_at)
         values ($1, $2, $3, $4, $5, $6)
         on conflict (id) do update
           set code = excluded.code,
               name = excluded.name,
               is_active = excluded.is_active,
               updated_at = excluded.updated_at
         where public.uoms.shop_id = excluded.shop_id`,
        [d.id, shopId, d.code, d.name, d.isActive, now],
      );
      return { id: d.id };
    }

    case "ITEM_UPSERT": {
      const d = itemSchema.parse(payload);
      await client.query(
        `insert into public.items (id, shop_id, sku_code, name, description, base_uom_id, image_path, is_active, created_by, updated_by, updated_at)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $9, $10)
         on conflict (id) do update
           set sku_code = excluded.sku_code,
               name = excluded.name,
               description = excluded.description,
               base_uom_id = excluded.base_uom_id,
               image_path = excluded.image_path,
               is_active = excluded.is_active,
               updated_by = excluded.updated_by,
               updated_at = excluded.updated_at
         where public.items.shop_id = excluded.shop_id`,
        [
          d.id,
          shopId,
          d.skuCode,
          d.name,
          d.description ?? null,
          d.baseUomId,
          d.imagePath ?? null,
          d.isActive,
          actorUserId,
          now,
        ],
      );
      return { id: d.id };
    }

    case "ITEM_CONVERSION_UPSERT": {
      const d = conversionSchema.parse(payload);
      await client.query(
        `insert into public.item_uom_conversions (id, shop_id, item_id, uom_id, factor_to_base, is_active, updated_at)
         values ($1, $2, $3, $4, $5, $6, $7)
         on conflict (id) do update
           set uom_id = excluded.uom_id,
               factor_to_base = excluded.factor_to_base,
               is_active = excluded.is_active,
               updated_at = excluded.updated_at
         where public.item_uom_conversions.shop_id = excluded.shop_id`,
        [d.id, shopId, d.itemId, d.uomId, d.factorToBase, d.isActive, now],
      );
      return { id: d.id };
    }

    case "PRICE_PACK_UPSERT": {
      const d = pricePackSchema.parse(payload);
      await client.query(
        `insert into public.item_price_packs (id, shop_id, item_id, uom_id, pack_qty, base_qty, price_paise, status, created_by, approved_by, approved_at, updated_at)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
         on conflict (id) do update
           set uom_id = excluded.uom_id,
               pack_qty = excluded.pack_qty,
               base_qty = excluded.base_qty,
               price_paise = excluded.price_paise,
               status = excluded.status,
               approved_by = excluded.approved_by,
               approved_at = excluded.approved_at,
               updated_at = excluded.updated_at
         where public.item_price_packs.shop_id = excluded.shop_id`,
        [
          d.id,
          shopId,
          d.itemId,
          d.uomId,
          d.packQty,
          d.baseQty,
          d.pricePaise,
          d.status,
          actorUserId,
          d.status === "active" ? actorUserId : null,
          d.status === "active" ? now : null,
          now,
        ],
      );
      return { id: d.id };
    }

    case "CUSTOMER_UPSERT": {
      const d = customerSchema.parse(payload);
      await client.query(
        `insert into public.customers (id, shop_id, name, phone, address, notes, is_active, created_by, updated_by, updated_at)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $8, $9)
         on conflict (id) do update
           set name = excluded.name,
               phone = excluded.phone,
               address = excluded.address,
               notes = excluded.notes,
               is_active = excluded.is_active,
               updated_by = excluded.updated_by,
               updated_at = excluded.updated_at
         where public.customers.shop_id = excluded.shop_id`,
        [
          d.id,
          shopId,
          d.name,
          d.phone ?? null,
          d.address ?? null,
          d.notes ?? null,
          d.isActive,
          actorUserId,
          now,
        ],
      );
      return { id: d.id };
    }

    case "PURCHASE_POST": {
      const d = purchasePostSchema.parse(payload);
      const totalCostPaise = d.lines.reduce((sum, l) => sum + l.lineCostPaise, 0);

      await client.query(
        `insert into public.purchases (id, shop_id, purchase_no, supplier_name, supplier_ref, notes, total_cost_paise, status, device_id, created_by, purchase_time)
         values ($1, $2, $3, $4, $5, $6, $7, 'posted', $8, $9, $10)
         on conflict (id) do nothing`,
        [
          d.id,
          shopId,
          d.purchaseNo,
          d.supplierName ?? null,
          d.supplierRef ?? null,
          d.notes ?? null,
          totalCostPaise,
          deviceId,
          actorUserId,
          d.purchaseTime,
        ],
      );

      const affectedItems = new Set<string>();
      for (const line of d.lines) {
        if (line.baseQty !== line.enteredQty * line.conversionFactorSnapshot) {
          throw new Error(`Invalid baseQty for purchase line ${line.itemNameSnapshot}`);
        }
        await client.query(
          `insert into public.purchase_lines (id, shop_id, purchase_id, item_id, item_name_snapshot, uom_id, uom_code_snapshot, entered_qty, conversion_factor_snapshot, base_qty, unit_cost_paise, line_cost_paise)
           values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
           on conflict (id) do nothing`,
          [
            line.id,
            shopId,
            d.id,
            line.itemId,
            line.itemNameSnapshot,
            line.uomId,
            line.uomCodeSnapshot,
            line.enteredQty,
            line.conversionFactorSnapshot,
            line.baseQty,
            line.unitCostPaise,
            line.lineCostPaise,
          ],
        );

        await client.query(
          `insert into public.stock_movements (id, shop_id, item_id, qty_delta_base, movement_type, ref_type, ref_id, note, device_id, created_by, event_time)
           values ($1, $2, $3, $4, 'PURCHASE_IN', 'purchase', $5, $6, $7, $8, $9)
           on conflict (id) do nothing`,
          [
            line.movementId,
            shopId,
            line.itemId,
            line.baseQty,
            d.id,
            d.purchaseNo,
            deviceId,
            actorUserId,
            d.purchaseTime,
          ],
        );

        const unitCostPerBase = Math.round(line.lineCostPaise / line.baseQty);
        await client.query(
          `update public.items
           set latest_purchase_cost_paise = $1,
               latest_purchase_at = $2,
               updated_at = $3
           where id = $4
             and shop_id = $5
             and (latest_purchase_at is null or latest_purchase_at <= $2::timestamptz)`,
          [unitCostPerBase, d.purchaseTime, now, line.itemId, shopId],
        );

        affectedItems.add(line.itemId);
      }

      for (const itemId of affectedItems) {
        await client.query(`select public.reconcile_sku_stock($1, $2)`, [shopId, itemId]);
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

      await client.query(
        `insert into public.sales (id, shop_id, order_no, customer_id, customer_name_snapshot, subtotal_paise, discount_paise, final_total_paise, collected_paise, notes, status, device_id, created_by, sale_time)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'completed', $11, $12, $13)
         on conflict (id) do nothing`,
        [
          d.id,
          shopId,
          d.orderNo,
          d.customerId ?? null,
          d.customerNameSnapshot ?? null,
          d.subtotalPaise,
          d.discountPaise,
          d.finalTotalPaise,
          d.collectedPaise,
          d.notes ?? null,
          deviceId,
          actorUserId,
          d.saleTime,
        ],
      );

      const affectedItems = new Set<string>();
      for (const line of d.lines) {
        if (line.baseQty !== line.enteredQty * line.conversionFactorSnapshot) {
          throw new Error(`Invalid baseQty for sale line ${line.itemNameSnapshot}`);
        }
        await client.query(
          `insert into public.sale_lines (id, shop_id, sale_id, item_id, item_name_snapshot, sku_code_snapshot, uom_id, uom_code_snapshot, entered_qty, conversion_factor_snapshot, base_qty, calculated_paise, line_discount_paise, final_line_paise, is_manual_price, pricing_breakdown_json)
           values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16::jsonb)
           on conflict (id) do nothing`,
          [
            line.id,
            shopId,
            d.id,
            line.itemId,
            line.itemNameSnapshot,
            line.skuCodeSnapshot,
            line.uomId,
            line.uomCodeSnapshot,
            line.enteredQty,
            line.conversionFactorSnapshot,
            line.baseQty,
            line.calculatedPaise,
            line.lineDiscountPaise,
            line.finalLinePaise,
            line.isManualPrice,
            JSON.stringify(line.pricingBreakdown),
          ],
        );

        await client.query(
          `insert into public.stock_movements (id, shop_id, item_id, qty_delta_base, movement_type, ref_type, ref_id, note, device_id, created_by, event_time)
           values ($1, $2, $3, $4, 'SALE_OUT', 'sale', $5, $6, $7, $8, $9)
           on conflict (id) do nothing`,
          [
            line.movementId,
            shopId,
            line.itemId,
            -line.baseQty,
            d.id,
            d.orderNo,
            deviceId,
            actorUserId,
            d.saleTime,
          ],
        );

        affectedItems.add(line.itemId);
      }

      if (d.customerId) {
        if (d.dueLedgerId) {
          await client.query(
            `insert into public.customer_ledger (id, shop_id, customer_id, entry_type, amount_paise, ref_type, ref_id, notes, device_id, created_by, event_time)
             values ($1, $2, $3, 'SALE_DUE', $4, 'sale', $5, $6, $7, $8, $9)
             on conflict (id) do nothing`,
            [
              d.dueLedgerId,
              shopId,
              d.customerId,
              d.finalTotalPaise,
              d.id,
              d.orderNo,
              deviceId,
              actorUserId,
              d.saleTime,
            ],
          );
        }
        if (d.collectedPaise > 0 && d.paymentLedgerId) {
          await client.query(
            `insert into public.customer_ledger (id, shop_id, customer_id, entry_type, amount_paise, ref_type, ref_id, notes, device_id, created_by, event_time)
             values ($1, $2, $3, 'PAYMENT', $4, 'sale', $5, $6, $7, $8, $9)
             on conflict (id) do nothing`,
            [
              d.paymentLedgerId,
              shopId,
              d.customerId,
              -d.collectedPaise,
              d.id,
              `Collected for ${d.orderNo}`,
              deviceId,
              actorUserId,
              d.saleTime,
            ],
          );
        }
      }

      for (const itemId of affectedItems) {
        await client.query(`select public.reconcile_sku_stock($1, $2)`, [shopId, itemId]);
      }
      return { id: d.id };
    }

    case "PAYMENT_POST": {
      const d = paymentPostSchema.parse(payload);
      await client.query(
        `insert into public.payments (id, shop_id, customer_id, amount_paise, method, notes, status, device_id, created_by, payment_time)
         values ($1, $2, $3, $4, $5, $6, 'posted', $7, $8, $9)
         on conflict (id) do nothing`,
        [
          d.id,
          shopId,
          d.customerId,
          d.amountPaise,
          d.method ?? null,
          d.notes ?? null,
          deviceId,
          actorUserId,
          d.paymentTime,
        ],
      );
      await client.query(
        `insert into public.customer_ledger (id, shop_id, customer_id, entry_type, amount_paise, ref_type, ref_id, notes, device_id, created_by, event_time)
         values ($1, $2, $3, 'PAYMENT', $4, 'payment', $5, $6, $7, $8, $9)
         on conflict (id) do nothing`,
        [
          d.ledgerId,
          shopId,
          d.customerId,
          -d.amountPaise,
          d.id,
          d.notes ?? "Customer payment",
          deviceId,
          actorUserId,
          d.paymentTime,
        ],
      );
      return { id: d.id };
    }

    case "STOCK_AUDIT_POST": {
      const d = stockAuditPostSchema.parse(payload);
      if (d.countedQtyBase - d.systemQtyBase !== d.diffQtyBase) {
        throw new Error("Stock audit diffQtyBase mismatch");
      }

      await client.query(
        `insert into public.stock_audits (id, shop_id, item_id, system_qty_base, counted_qty_base, diff_qty_base, reason, device_id, created_by, audit_time)
         values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
         on conflict (id) do nothing`,
        [
          d.id,
          shopId,
          d.itemId,
          d.systemQtyBase,
          d.countedQtyBase,
          d.diffQtyBase,
          d.reason ?? null,
          deviceId,
          actorUserId,
          d.auditTime,
        ],
      );

      if (d.diffQtyBase !== 0) {
        await client.query(
          `insert into public.stock_movements (id, shop_id, item_id, qty_delta_base, movement_type, ref_type, ref_id, note, device_id, created_by, event_time)
           values ($1, $2, $3, $4, $5, 'stock_audit', $6, $7, $8, $9, $10)
           on conflict (id) do nothing`,
          [
            d.movementId,
            shopId,
            d.itemId,
            d.diffQtyBase,
            d.diffQtyBase > 0 ? "STOCK_ADJUSTMENT_IN" : "STOCK_ADJUSTMENT_OUT",
            d.id,
            d.reason ?? "Stock audit adjustment",
            deviceId,
            actorUserId,
            d.auditTime,
          ],
        );
        await client.query(`select public.reconcile_sku_stock($1, $2)`, [shopId, d.itemId]);
      }

      return { id: d.id };
    }

    case "TX_REVERSE": {
      const d = txReverseSchema.parse(payload);
      const table =
        d.txType === "sale"
          ? "sales"
          : d.txType === "purchase"
            ? "purchases"
            : "payments";

      const txRes = await client.query<{ id: string; status: string }>(
        `select id, status from public.${table} where id = $1 and shop_id = $2 for update`,
        [d.txId, shopId],
      );
      if (txRes.rows.length === 0) {
        throw new Error(`${d.txType} not found`);
      }
      if (txRes.rows[0].status === "reversed") {
        return { id: d.txId, alreadyReversed: true };
      }

      await client.query(
        `update public.${table} set status = 'reversed' where id = $1 and shop_id = $2`,
        [d.txId, shopId],
      );

      const affectedItems = new Set<string>();
      const origMovements = await client.query<{ item_id: string; qty_delta_base: number }>(
        `select item_id, qty_delta_base
         from public.stock_movements
         where shop_id = $1 and ref_type = $2 and ref_id = $3`,
        [shopId, d.txType, d.txId],
      );

      for (const m of origMovements.rows) {
        const reverseDelta = -m.qty_delta_base;
        await client.query(
          `insert into public.stock_movements (id, shop_id, item_id, qty_delta_base, movement_type, ref_type, ref_id, note, device_id, created_by, event_time)
           values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
          [
            crypto.randomUUID(),
            shopId,
            m.item_id,
            reverseDelta,
            reverseDelta >= 0 ? "REVERSAL_IN" : "REVERSAL_OUT",
            `${d.txType}_reversal`,
            d.txId,
            d.reason ?? `Reversal of ${d.txType}`,
            deviceId,
            actorUserId,
            d.reversalTime,
          ],
        );
        affectedItems.add(m.item_id);
      }

      const origLedger = await client.query<{ customer_id: string; amount_paise: number }>(
        `select customer_id, amount_paise
         from public.customer_ledger
         where shop_id = $1 and ref_type = $2 and ref_id = $3`,
        [shopId, d.txType, d.txId],
      );

      for (const l of origLedger.rows) {
        await client.query(
          `insert into public.customer_ledger (id, shop_id, customer_id, entry_type, amount_paise, ref_type, ref_id, notes, device_id, created_by, event_time)
           values ($1, $2, $3, 'REVERSAL', $4, $5, $6, $7, $8, $9, $10)`,
          [
            crypto.randomUUID(),
            shopId,
            l.customer_id,
            -l.amount_paise,
            `${d.txType}_reversal`,
            d.txId,
            d.reason ?? `Reversal of ${d.txType}`,
            deviceId,
            actorUserId,
            d.reversalTime,
          ],
        );
      }

      for (const itemId of affectedItems) {
        await client.query(`select public.reconcile_sku_stock($1, $2)`, [shopId, itemId]);
      }
      return { id: d.txId, reversed: true };
    }
  }
}
