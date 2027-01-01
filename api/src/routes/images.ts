import { Router } from "express";
import { z } from "zod";
import { createItemImageUploadUrl, isR2Configured } from "../lib/r2.js";
import { requireAuth, requireShopMember } from "../middleware/auth.js";

export const imagesRouter = Router();

imagesRouter.use(requireAuth);

const uploadUrlSchema = z.object({
  itemId: z.string().uuid(),
  contentType: z.enum(["image/jpeg", "image/png", "image/webp"]).default("image/jpeg"),
});

imagesRouter.post("/v1/shops/:shopId/images/upload-url", requireShopMember, async (req, res, next) => {
  if (!isR2Configured()) {
    res.status(503).json({
      error: "Cloudflare R2 storage is not configured on the server yet.",
    });
    return;
  }

  const parsed = uploadUrlSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: "Invalid image upload request", details: parsed.error.flatten() });
    return;
  }

  try {
    const result = await createItemImageUploadUrl({
      shopId: req.shopId!,
      itemId: parsed.data.itemId,
      contentType: parsed.data.contentType,
    });
    res.json(result);
  } catch (err) {
    next(err);
  }
});
