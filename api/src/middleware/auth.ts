import crypto from "node:crypto";
import type { NextFunction, Request, Response } from "express";
import { getPrisma } from "../lib/prisma.js";
import { getSupabaseAdmin } from "../lib/supabase.js";

const AUTH_CACHE_TTL_MS = 60_000;
const AUTH_CACHE_MAX_SIZE = 500;
const AUTH_EXP_SKEW_MS = 5_000;
const authCache = new Map<string, { user: AuthenticatedUser; expiresAt: number }>();

function hashToken(token: string): string {
  return crypto.createHash("sha256").update(token).digest("hex");
}

function readJwtExpMs(token: string): number | null {
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  try {
    const payload = JSON.parse(Buffer.from(parts[1], "base64url").toString("utf8")) as {
      exp?: unknown;
    };
    return typeof payload.exp === "number" ? payload.exp * 1000 : null;
  } catch {
    return null;
  }
}

export interface AuthenticatedUser {
  id: string;
  email?: string;
  phone?: string;
}

declare global {
  namespace Express {
    interface Request {
      user?: AuthenticatedUser;
      shopId?: string;
      shopRole?: "owner" | "worker";
    }
  }
}

export async function requireAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const header = req.header("Authorization");
  if (!header?.startsWith("Bearer ")) {
    res.status(401).json({ error: "Missing Bearer token" });
    return;
  }

  const token = header.slice("Bearer ".length).trim();
  if (!token) {
    res.status(401).json({ error: "Empty Bearer token" });
    return;
  }

  const now = Date.now();
  const key = hashToken(token);
  const cached = authCache.get(key);
  if (cached && cached.expiresAt > now) {
    req.user = cached.user;
    next();
    return;
  }
  if (cached) {
    authCache.delete(key);
  }

  const supabase = getSupabaseAdmin();
  const { data, error } = await supabase.auth.getUser(token);
  if (error || !data.user) {
    res.status(401).json({ error: "Invalid or expired session token" });
    return;
  }

  const user: AuthenticatedUser = {
    id: data.user.id,
    email: data.user.email,
    phone: data.user.phone,
  };
  const expMs = readJwtExpMs(token);
  const expiresAt =
    expMs === null ? now + AUTH_CACHE_TTL_MS : Math.min(now + AUTH_CACHE_TTL_MS, expMs - AUTH_EXP_SKEW_MS);
  if (expiresAt > now) {
    if (authCache.size >= AUTH_CACHE_MAX_SIZE) {
      const oldestKey = authCache.keys().next().value;
      if (oldestKey) authCache.delete(oldestKey);
    }
    authCache.set(key, { user, expiresAt });
  }

  req.user = user;
  next();
}

export async function requireShopMember(
  req: Request,
  res: Response,
  next: NextFunction,
): Promise<void> {
  const user = req.user;
  const shopId = req.params.shopId;
  if (!user) {
    res.status(401).json({ error: "Authentication required" });
    return;
  }
  if (!shopId || !/^[0-9a-fA-F-]{36}$/.test(shopId)) {
    res.status(400).json({ error: "Invalid shopId" });
    return;
  }

  try {
    const member = await getPrisma().shopMember.findFirst({
      where: { shopId, userId: user.id, isActive: true },
      select: { role: true },
    });
    if (!member) {
      res.status(403).json({ error: "You do not have access to this shop" });
      return;
    }
    req.shopId = shopId;
    req.shopRole = member.role as "owner" | "worker";
    next();
  } catch (err) {
    next(err);
  }
}

export function requireShopOwner(req: Request, res: Response, next: NextFunction): void {
  if (req.shopRole !== "owner") {
    res.status(403).json({ error: "Owner role required" });
    return;
  }
  next();
}
