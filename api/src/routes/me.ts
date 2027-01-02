import { Router } from "express";
import { z } from "zod";
import {
  DEFAULT_COUNTRY_DIAL_DIGITS,
  DEFAULT_NATIONAL_PHONE_LENGTH,
  DEFAULT_UOMS,
  FIELD_LIMITS,
} from "../domain/constants.js";
import { getPrisma, toSnakeRow, toSnakeRows } from "../lib/prisma.js";
import { getSupabaseAdmin } from "../lib/supabase.js";
import { requireAuth, requireShopMember, requireShopOwner } from "../middleware/auth.js";

export const meRouter = Router();

meRouter.use(requireAuth);

meRouter.get("/v1/me", async (req, res, next) => {
  try {
    const user = req.user!;
    const memberships = await getPrisma().shopMember.findMany({
      where: {
        userId: user.id,
        isActive: true,
        shop: { isActive: true },
      },
      include: { shop: true },
      orderBy: { shop: { name: "asc" } },
    });

    const shops = memberships.map((m) => ({
      ...toSnakeRow(m.shop as unknown as Record<string, unknown>),
      role: m.role,
      displayName: m.displayName,
    }));

    res.json({ user, shops });
  } catch (err) {
    next(err);
  }
});

const createShopSchema = z.object({
  orgName: z.string().trim().min(1).max(FIELD_LIMITS.shopNameMax).optional(),
  name: z.string().trim().min(1).max(FIELD_LIMITS.shopNameMax),
  code: z.string().trim().min(1).max(FIELD_LIMITS.codeMax).toUpperCase(),
  phone: z.string().trim().max(FIELD_LIMITS.phoneMax).optional().nullable(),
  address: z.string().trim().max(FIELD_LIMITS.addressMax).optional().nullable(),
  displayName: z.string().trim().max(FIELD_LIMITS.displayNameMax).optional().nullable(),
});

meRouter.post("/v1/shops", async (req, res) => {
  const parsed = createShopSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: "Invalid shop data", details: parsed.error.flatten() });
    return;
  }

  const user = req.user!;
  try {
    const prisma = getPrisma();
    const result = await prisma.$transaction(async (tx) => {
      const existingOrg = await tx.organization.findFirst({
        where: { ownerUserId: user.id },
        select: { id: true },
      });

      const orgId =
        existingOrg?.id ??
        (
          await tx.organization.create({
            data: {
              name: parsed.data.orgName ?? `${parsed.data.name} Org`,
              ownerUserId: user.id,
            },
            select: { id: true },
          })
        ).id;

      const createdShop = await tx.shop.create({
        data: {
          orgId,
          name: parsed.data.name,
          code: parsed.data.code,
          phone: parsed.data.phone ?? null,
          address: parsed.data.address ?? null,
        },
      });

      await tx.shopMember.create({
        data: {
          shopId: createdShop.id,
          userId: user.id,
          role: "owner",
          displayName: parsed.data.displayName ?? formatUserLabel(user.phone) ?? user.email ?? "Owner",
          email: user.email ?? null,
        },
      });

      await tx.uom.createMany({
        data: DEFAULT_UOMS.map((u) => ({
          id: crypto.randomUUID(),
          shopId: createdShop.id,
          code: u.code,
          name: u.name,
          isActive: true,
        })),
        skipDuplicates: true,
      });

      const createdUoms = await tx.uom.findMany({
        where: { shopId: createdShop.id },
        orderBy: { code: "asc" },
      });

      return {
        shop: {
          ...toSnakeRow(createdShop as unknown as Record<string, unknown>),
          role: "owner",
        },
        uoms: toSnakeRows(createdUoms as unknown as Array<Record<string, unknown>>),
      };
    });

    res.status(201).json(result);
  } catch (err) {
    const prismaErr = err as { code?: string; message?: string };
    const status = prismaErr.code === "P2002" ? 409 : 500;
    res.status(status).json({ error: prismaErr.message ?? "Failed to create shop" });
  }
});

meRouter.get("/v1/shops/:shopId/members", requireShopMember, async (req, res, next) => {
  try {
    const members = await getPrisma().shopMember.findMany({
      where: { shopId: req.shopId! },
      select: {
        id: true,
        userId: true,
        role: true,
        displayName: true,
        email: true,
        isActive: true,
        createdAt: true,
      },
      orderBy: { createdAt: "asc" },
    });
    res.json({ members: toSnakeRows(members as unknown as Array<Record<string, unknown>>) });
  } catch (err) {
    next(err);
  }
});

function normalizePhoneDigits(raw: string): string {
  const digits = raw.replace(/\D/g, "");
  if (digits.length === DEFAULT_NATIONAL_PHONE_LENGTH) {
    return `${DEFAULT_COUNTRY_DIAL_DIGITS}${digits}`;
  }
  return digits;
}

function formatUserLabel(phone?: string): string | undefined {
  if (!phone) return undefined;
  const digits = normalizePhoneDigits(phone);
  return digits ? `+${digits}` : undefined;
}

const addMemberSchema = z.object({
  phone: z.string().trim().min(FIELD_LIMITS.phoneMin).max(FIELD_LIMITS.memberPhoneMax),
  role: z.enum(["owner", "worker"]).default("worker"),
  displayName: z.string().trim().max(FIELD_LIMITS.displayNameMax).optional(),
});

meRouter.post(
  "/v1/shops/:shopId/members",
  requireShopMember,
  requireShopOwner,
  async (req, res, next) => {
    const parsed = addMemberSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: "Invalid mobile number", details: parsed.error.flatten() });
      return;
    }

    try {
      const supabase = getSupabaseAdmin();
      const targetDigits = normalizePhoneDigits(parsed.data.phone);
      const formattedPhone = `+${targetDigits}`;

      const { data: usersPage, error: listErr } = await supabase.auth.admin.listUsers({
        page: 1,
        perPage: 1000,
      });
      if (listErr) {
        res.status(500).json({ error: listErr.message });
        return;
      }

      // Supabase strips leading '+' on user.phone internally (e.g. "919876543210").
      const targetUser = usersPage.users.find(
        (u) => u.phone && normalizePhoneDigits(u.phone) === targetDigits,
      );
      if (!targetUser) {
        res.status(404).json({
          error:
            "User account not found. Ask the worker to sign in once with mobile OTP first, then add their mobile number.",
        });
        return;
      }

      const member = await getPrisma().shopMember.upsert({
        where: { shopId_userId: { shopId: req.shopId!, userId: targetUser.id } },
        update: {
          role: parsed.data.role,
          displayName: parsed.data.displayName ?? formattedPhone,
          isActive: true,
        },
        create: {
          shopId: req.shopId!,
          userId: targetUser.id,
          role: parsed.data.role,
          displayName: parsed.data.displayName ?? formattedPhone,
          email: targetUser.email ?? null,
          isActive: true,
        },
        select: {
          id: true,
          userId: true,
          role: true,
          displayName: true,
          email: true,
          isActive: true,
          createdAt: true,
        },
      });

      res.status(201).json({ member: toSnakeRow(member as unknown as Record<string, unknown>) });
    } catch (err) {
      next(err);
    }
  },
);
