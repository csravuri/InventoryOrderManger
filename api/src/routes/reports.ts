import { Router } from "express";
import { getSupabaseAdmin } from "../lib/supabase.js";
import { requireAuth, requireShopMember } from "../middleware/auth.js";

export const reportsRouter = Router();

reportsRouter.use(requireAuth);

reportsRouter.get("/v1/shops/:shopId/reports/summary", requireShopMember, async (req, res) => {
  const shopId = req.shopId!;
  const fromRaw = typeof req.query.from === "string" ? req.query.from : undefined;
  const toRaw = typeof req.query.to === "string" ? req.query.to : undefined;

  const now = new Date();
  const startOfToday = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  const from = fromRaw && !Number.isNaN(Date.parse(fromRaw)) ? new Date(fromRaw).toISOString() : startOfToday.toISOString();
  const to = toRaw && !Number.isNaN(Date.parse(toRaw)) ? new Date(toRaw).toISOString() : now.toISOString();

  const supabase = getSupabaseAdmin();

  const [salesRes, paymentsRes, ledgerRes, itemsRes, stockRes] = await Promise.all([
    supabase
      .from("sales")
      .select("subtotal_paise, discount_paise, final_total_paise, collected_paise, status")
      .eq("shop_id", shopId)
      .eq("status", "completed")
      .gte("sale_time", from)
      .lte("sale_time", to),
    supabase
      .from("payments")
      .select("amount_paise, status")
      .eq("shop_id", shopId)
      .eq("status", "posted")
      .gte("payment_time", from)
      .lte("payment_time", to),
    supabase.from("customer_ledger").select("customer_id, amount_paise").eq("shop_id", shopId),
    supabase
      .from("items")
      .select("id, name, sku_code, latest_purchase_cost_paise, is_active")
      .eq("shop_id", shopId),
    supabase.from("sku_stock").select("item_id, qty_base").eq("shop_id", shopId),
  ]);

  const err = salesRes.error || paymentsRes.error || ledgerRes.error || itemsRes.error || stockRes.error;
  if (err) {
    res.status(500).json({ error: err.message });
    return;
  }

  let grossSalesPaise = 0;
  let discountPaise = 0;
  let netSalesPaise = 0;
  let saleCollectedPaise = 0;
  for (const s of salesRes.data ?? []) {
    grossSalesPaise += s.subtotal_paise as number;
    discountPaise += s.discount_paise as number;
    netSalesPaise += s.final_total_paise as number;
    saleCollectedPaise += s.collected_paise as number;
  }

  const standaloneCollectedPaise = (paymentsRes.data ?? []).reduce(
    (sum, p) => sum + (p.amount_paise as number),
    0,
  );

  const balances = new Map<string, number>();
  for (const l of ledgerRes.data ?? []) {
    const cid = l.customer_id as string;
    balances.set(cid, (balances.get(cid) ?? 0) + (l.amount_paise as number));
  }
  let totalOutstandingPaise = 0;
  let totalAdvancePaise = 0;
  for (const bal of balances.values()) {
    if (bal > 0) totalOutstandingPaise += bal;
    else if (bal < 0) totalAdvancePaise += -bal;
  }

  const stockMap = new Map<string, number>();
  for (const st of stockRes.data ?? []) {
    stockMap.set(st.item_id as string, st.qty_base as number);
  }

  let negativeStockCount = 0;
  let estimatedStockValuationPaise = 0;
  for (const item of itemsRes.data ?? []) {
    const qty = stockMap.get(item.id as string) ?? 0;
    if (qty < 0) negativeStockCount++;
    const unitCost = (item.latest_purchase_cost_paise as number | null) ?? 0;
    if (qty > 0 && unitCost > 0) {
      estimatedStockValuationPaise += qty * unitCost;
    }
  }

  res.json({
    from,
    to,
    salesCount: salesRes.data?.length ?? 0,
    grossSalesPaise,
    discountPaise,
    netSalesPaise,
    saleCollectedPaise,
    standaloneCollectedPaise,
    totalCollectedPaise: saleCollectedPaise + standaloneCollectedPaise,
    totalOutstandingPaise,
    totalAdvancePaise,
    negativeStockCount,
    estimatedStockValuationPaise,
  });
});
