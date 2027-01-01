import type { NextFunction, Request, Response } from "express";
import { query } from "../lib/db.js";
import { getSupabaseAdmin } from "../lib/supabase.js";

export interface AuthenticatedUser {
  id: string;
  email?: string;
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

  const supabase = getSupabaseAdmin();
  const { data, error } = await supabase.auth.getUser(token);
  if (error || !data.user) {
    res.status(401).json({ error: "Invalid or expired session token" });
    return;
  }

  req.user = {
    id: data.user.id,
    email: data.user.email,
  };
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
    const result = await query<{ role: "owner" | "worker" }>(
      `select role
       from public.shop_members
       where shop_id = $1
         and user_id = $2
         and is_active = true
       limit 1`,
      [shopId, user.id],
    );
    const row = result.rows[0];
    if (!row) {
      res.status(403).json({ error: "You do not have access to this shop" });
      return;
    }
    req.shopId = shopId;
    req.shopRole = row.role;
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
