import { Router } from "express";
import { query } from "../lib/db.js";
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
      fromRaw && !Number.isNaN(Date.parse(fromRaw))
        ? new Date(fromRaw).toISOString()
        : startOfToday.toISOString();
    const to =
      toRaw && !Number.isNaN(Date.parse(toRaw))
        ? new Date(toRaw).toISOString()
        : now.toISOString();

    const [salesAgg, payAgg, ledgerAgg, stockAgg] = await Promise.all([
      query<{
        sales_count: number;
        gross_sales: number;
        discounts: number;
        net_sales: number;
        sale_collected: number;
      }>(
        `select
           count(*)::bigint as sales_count,
           coalesce(sum(subtotal_paise), 0)::bigint as gross_sales,
           coalesce(sum(discount_paise), 0)::bigint as discounts,
           coalesce(sum(final_total_paise), 0)::bigint as net_sales,
           coalesce(sum(collected_paise), 0)::bigint as sale_collected
         from public.sales
         where shop_id = $1
           and status = 'completed'
           and sale_time >= $2
           and sale_time <= $3`,
        [shopId, from, to],
      ),
      query<{ standalone_collected: number }>(
        `select coalesce(sum(amount_paise), 0)::bigint as standalone_collected
         from public.payments
         where shop_id = $1
           and status = 'posted'
           and payment_time >= $2
           and payment_time <= $3`,
        [shopId, from, to],
      ),
      query<{ total_outstanding: number; total_advance: number }>(
        `with balances as (
           select customer_id, sum(amount_paise)::bigint as bal
           from public.customer_ledger
           where shop_id = $1
           group by customer_id
         )
         select
           coalesce(sum(case when bal > 0 then bal else 0 end), 0)::bigint as total_outstanding,
           coalesce(sum(case when bal < 0 then -bal else 0 end), 0)::bigint as total_advance
         from balances`,
        [shopId],
      ),
      query<{ negative_count: number; stock_valuation: number }>(
        `select
           count(*) filter (where coalesce(st.qty_base, 0) < 0)::bigint as negative_count,
           coalesce(sum(
             case
               when coalesce(st.qty_base, 0) > 0 and coalesce(i.latest_purchase_cost_paise, 0) > 0
               then st.qty_base * i.latest_purchase_cost_paise
               else 0
             end
           ), 0)::bigint as stock_valuation
         from public.items i
         left join public.sku_stock st on st.shop_id = i.shop_id and st.item_id = i.id
         where i.shop_id = $1`,
        [shopId],
      ),
    ]);

    const s = salesAgg.rows[0];
    const saleCollectedPaise = s.sale_collected;
    const standaloneCollectedPaise = payAgg.rows[0].standalone_collected;

    res.json({
      from,
      to,
      salesCount: s.sales_count,
      grossSalesPaise: s.gross_sales,
      discountPaise: s.discounts,
      netSalesPaise: s.net_sales,
      saleCollectedPaise,
      standaloneCollectedPaise,
      totalCollectedPaise: saleCollectedPaise + standaloneCollectedPaise,
      totalOutstandingPaise: ledgerAgg.rows[0].total_outstanding,
      totalAdvancePaise: ledgerAgg.rows[0].total_advance,
      negativeStockCount: stockAgg.rows[0].negative_count,
      estimatedStockValuationPaise: stockAgg.rows[0].stock_valuation,
    });
  } catch (err) {
    next(err);
  }
});
