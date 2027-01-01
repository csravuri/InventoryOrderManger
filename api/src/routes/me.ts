import { Router } from "express";
import { z } from "zod";
import { query, withTransaction } from "../lib/db.js";
import { getSupabaseAdmin } from "../lib/supabase.js";
import { requireAuth, requireShopMember, requireShopOwner } from "../middleware/auth.js";

export const meRouter = Router();

meRouter.use(requireAuth);

meRouter.get("/v1/me", async (req, res, next) => {
  try {
    const user = req.user!;
    const result = await query(
      `select s.id, s.org_id, s.name, s.code, s.currency_code, s.phone, s.address, s.is_active,
              sm.role, sm.display_name as "displayName"
       from public.shop_members sm
       join public.shops s on s.id = sm.shop_id
       where sm.user_id = $1
         and sm.is_active = true
         and s.is_active = true
       order by s.name asc`,
      [user.id],
    );

    res.json({
      user,
      shops: result.rows,
    });
  } catch (err) {
    next(err);
  }
});

const createShopSchema = z.object({
  orgName: z.string().trim().min(1).max(100).optional(),
  name: z.string().trim().min(1).max(100),
  code: z.string().trim().min(1).max(16).toUpperCase(),
  phone: z.string().trim().max(30).optional().nullable(),
  address: z.string().trim().max(300).optional().nullable(),
  displayName: z.string().trim().max(80).optional().nullable(),
});

meRouter.post("/v1/shops", async (req, res) => {
  const parsed = createShopSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: "Invalid shop data", details: parsed.error.flatten() });
    return;
  }

  const user = req.user!;
  try {
    const shop = await withTransaction(async (client) => {
      const existingOrg = await client.query<{ id: string }>(
        `select id from public.organizations where owner_user_id = $1 limit 1`,
        [user.id],
      );

      let orgId = existingOrg.rows[0]?.id;
      if (!orgId) {
        const createdOrg = await client.query<{ id: string }>(
          `insert into public.organizations (name, owner_user_id)
           values ($1, $2)
           returning id`,
          [parsed.data.orgName ?? `${parsed.data.name} Org`, user.id],
        );
        orgId = createdOrg.rows[0].id;
      }

      const createdShop = await client.query(
        `insert into public.shops (org_id, name, code, phone, address)
         values ($1, $2, $3, $4, $5)
         returning *`,
        [
          orgId,
          parsed.data.name,
          parsed.data.code,
          parsed.data.phone ?? null,
          parsed.data.address ?? null,
        ],
      );
      const shopRow = createdShop.rows[0];

      await client.query(
        `insert into public.shop_members (shop_id, user_id, role, display_name, email)
         values ($1, $2, 'owner', $3, $4)`,
        [
          shopRow.id,
          user.id,
          parsed.data.displayName ?? user.email ?? "Owner",
          user.email ?? null,
        ],
      );

      await client.query(`select public.seed_default_uoms($1)`, [shopRow.id]);

      return { ...shopRow, role: "owner" };
    });

    res.status(201).json({ shop });
  } catch (err) {
    const pgErr = err as { code?: string; message?: string };
    const status = pgErr.code === "23505" ? 409 : 500;
    res.status(status).json({ error: pgErr.message ?? "Failed to create shop" });
  }
});

meRouter.get("/v1/shops/:shopId/members", requireShopMember, async (req, res, next) => {
  try {
    const result = await query(
      `select id, user_id, role, display_name, email, is_active, created_at
       from public.shop_members
       where shop_id = $1
       order by created_at asc`,
      [req.shopId!],
    );
    res.json({ members: result.rows });
  } catch (err) {
    next(err);
  }
});

const addMemberSchema = z.object({
  email: z.string().trim().email(),
  role: z.enum(["owner", "worker"]).default("worker"),
  displayName: z.string().trim().max(80).optional(),
});

meRouter.post(
  "/v1/shops/:shopId/members",
  requireShopMember,
  requireShopOwner,
  async (req, res, next) => {
    const parsed = addMemberSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Invalid member data", details: parsed.error.flatten() });
      return;
    }

    try {
      const supabase = getSupabaseAdmin();
      const targetEmail = parsed.data.email.toLowerCase();

      const { data: usersPage, error: listErr } = await supabase.auth.admin.listUsers({
        page: 1,
        perPage: 1000,
      });
      if (listErr) {
        res.status(500).json({ error: listErr.message });
        return;
      }

      const targetUser = usersPage.users.find((u) => u.email?.toLowerCase() === targetEmail);
      if (!targetUser) {
        res.status(404).json({
          error: "User account not found. Ask the worker to sign up in the app first, then add their email.",
        });
        return;
      }

      const result = await query(
        `insert into public.shop_members (shop_id, user_id, role, display_name, email, is_active)
         values ($1, $2, $3, $4, $5, true)
         on conflict (shop_id, user_id) do update
           set role = excluded.role,
               display_name = excluded.display_name,
               email = excluded.email,
               is_active = true
         returning id, user_id, role, display_name, email, is_active, created_at`,
        [
          req.shopId!,
          targetUser.id,
          parsed.data.role,
          parsed.data.displayName ?? targetEmail,
          targetEmail,
        ],
      );

      res.status(201).json({ member: result.rows[0] });
    } catch (err) {
      next(err);
    }
  },
);
