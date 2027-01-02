import cors from "cors";
import express from "express";
import helmet from "helmet";
import { getPrisma } from "./lib/prisma.js";
import { diagnosticsRouter } from "./routes/diagnostics.js";
import { meRouter } from "./routes/me.js";
import { pricingRouter } from "./routes/pricing.js";
import { reportsRouter } from "./routes/reports.js";
import { syncRouter } from "./routes/sync.js";

export function createApp() {
  const app = express();

  app.use(helmet());
  app.use(
    cors({
      origin: process.env.ALLOWED_ORIGINS?.split(",").map((s) => s.trim()) ?? "*",
    }),
  );
  app.use(express.json({ limit: "5mb" }));

  app.get("/health", async (_req, res) => {
    try {
      await getPrisma().$queryRaw`select 1`;
      res.json({ status: "ok", db: "connected", orm: "prisma", service: "io-manager-api", version: "2.0.0" });
    } catch (err) {
      res.status(503).json({
        status: "error",
        db: "disconnected",
        error: err instanceof Error ? err.message : String(err),
      });
    }
  });

  app.use(meRouter);
  app.use(diagnosticsRouter);
  app.use(pricingRouter);
  app.use(syncRouter);
  app.use(reportsRouter);

  app.use((err: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
    console.error(err);
    res.status(500).json({ error: "Internal server error" });
  });

  return app;
}
