import cors from "cors";
import express from "express";
import helmet from "helmet";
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

  app.get("/health", (_req, res) => {
    res.json({ status: "ok", service: "io-manager-api", version: "2.0.0" });
  });

  app.use(meRouter);
  app.use(pricingRouter);
  app.use(syncRouter);
  app.use(reportsRouter);

  app.use((err: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
    console.error(err);
    res.status(500).json({ error: "Internal server error" });
  });

  return app;
}
