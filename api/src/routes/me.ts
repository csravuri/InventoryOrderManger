import { Router } from "express";
import { z } from "zod";
import { getSupabaseAdmin } from "../lib/supabase.js";
import { requireAuth, requireShopMember, requireShopOwner } from "../middleware/auth.js";

export const meRouter = Router();

meRouter.use(requireAuth);

meRouter.get("/v1/me", async (req, res) => {
  const user = req.user!;
  const supabase = getSupabaseAdmin();

  const { data: memberships, error } = await supabase
    .from("shop_members")
    .select("role, display_name, shop:shops(id, org_id, name, code, currency_code, phone, address, is_active)")
    .eq("user_id", user.id)
    .eq("is_active", true);

  if (error) {
    res.status(500).json({ error: error.message });
    return;
  }

  const shops = (memberships ?? [])
    .map((m) => {
      const shopRaw = Array.isArray(m.shop) ? m.shop[0] : m.shop;
      if (!shopRaw || shopRaw.is_active === false) return null;
      return {
        ...shopRaw,
        role: m.role,
        displayName: m.display_name,
      };
    })
    .filter((s): s is NonNullable<typeof s> => s !== null);

  res.json({
    user,
    shops,
  });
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
  const supabase = getSupabaseAdmin();

  // Reuse existing organization owned by user, or create one.
  const { data: existingOrg } = await supabase
    .from("organizations")
    .select("id")
    .eq("owner_user_id", user.id)
    .limit(1)
    .maybeSingle();

  let orgId = existingOrg?.id as string | undefined;
  if (!orgId) {
    const { data: newOrg, error: orgErr } = await supabase
      .from("organizations")
      .insert({
        name: parsed.data.orgName ?? `${parsed.data.name} Org`,
        owner_user_id: user.id,
      })
      .select("id")
      .single();
    if (orgErr || !newOrg) {
      res.status(500).json({ error: orgErr?.message ?? "Failed to create organization" });
      return;
    }
    orgId = newOrg.id as string;
  }

  const { data: shop, error: shopErr } = await supabase
    .from("shops")
    .insert({
      org_id: orgId,
      name: parsed.data.name,
      code: parsed.data.code,
      phone: parsed.data.phone ?? null,
      address: parsed.data.address ?? null,
    })
    .select("*")
    .single();

  if (shopErr || !shop) {
    const status = shopErr?.code === "23505" ? 409 : 500;
    res.status(status).json({ error: shopErr?.message ?? "Failed to create shop" });
    return;
  }

  const { error: memberErr } = await supabase.from("shop_members").insert({
    shop_id: shop.id,
    user_id: user.id,
    role: "owner",
    display_name: parsed.data.displayName ?? user.email ?? "Owner",
    email: user.email ?? null,
  });

  if (memberErr) {
    res.status(500).json({ error: memberErr.message });
    return;
  }

  await supabase.rpc("seed_default_uoms", { p_shop_id: shop.id });

  res.status(201).json({
    shop: {
      ...shop,
      role: "owner",
    },
  });
});

meRouter.get("/v1/shops/:shopId/members", requireShopMember, async (req, res) => {
  const supabase = getSupabaseAdmin();
  const { data, error } = await supabase
    .from("shop_members")
    .select("id, user_id, role, display_name, email, is_active, created_at")
    .eq("shop_id", req.shopId!)
    .order("created_at", { ascending: true });

  if (error) {
    res.status(500).json({ error: error.message });
    return;
  }
  res.json({ members: data ?? [] });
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
  async (req, res) => {
    const parsed = addMemberSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Invalid member data", details: parsed.error.flatten() });
      return;
    }

    const supabase = getSupabaseAdmin();
    const targetEmail = parsed.data.email.toLowerCase();

    // Find existing Supabase Auth user by email (invite flow can be added later).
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

    const { data: member, error: upsertErr } = await supabase
      .from("shop_members")
      .upsert(
        {
          shop_id: req.shopId!,
          user_id: targetUser.id,
          role: parsed.data.role,
          display_name: parsed.data.displayName ?? targetEmail,
          email: targetEmail,
          is_active: true,
        },
        { onConflict: "shop_id,user_id" },
      )
      .select("id, user_id, role, display_name, email, is_active, created_at")
      .single();

    if (upsertErr) {
      res.status(500).json({ error: upsertErr.message });
      return;
    }

    res.status(201).json({ member });
  },
);
