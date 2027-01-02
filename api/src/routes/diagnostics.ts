import { Router } from "express";
import { z } from "zod";
import { FIELD_LIMITS } from "../domain/constants.js";
import { getPrisma } from "../lib/prisma.js";
import { requireAuth } from "../middleware/auth.js";

export const diagnosticsRouter = Router();

diagnosticsRouter.use(requireAuth);

const errorReportSchema = z.object({
  shopId: z.string().uuid().nullable().optional(),
  deviceId: z.string().trim().min(1).max(FIELD_LIMITS.deviceIdMax),
  appVersion: z.string().trim().min(1).max(40),
  platform: z.string().trim().min(1).max(40),
  note: z.string().trim().max(FIELD_LIMITS.notesMax).nullable().optional(),
  reportText: z.string().trim().min(1).max(32_000),
});

diagnosticsRouter.post("/v1/diagnostics/report", async (req, res, next) => {
  const parsed = errorReportSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: "Invalid error report", details: parsed.error.flatten() });
    return;
  }

  try {
    const prisma = getPrisma();
    const d = parsed.data;
    const saved = await prisma.errorReport.create({
      data: {
        shopId: d.shopId ?? null,
        userId: req.user!.id,
        deviceId: d.deviceId,
        appVersion: d.appVersion,
        platform: d.platform,
        note: d.note ?? null,
        reportText: d.reportText,
      },
      select: { id: true, createdAt: true },
    });
    res.status(201).json({ id: saved.id, createdAt: saved.createdAt.toISOString() });
  } catch (err) {
    next(err);
  }
});
