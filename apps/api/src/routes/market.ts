import { Hono } from "hono";
import { zValidator } from "@hono/zod-validator";
import { AcceptMarketOfferRequestSchema, CreateMarketOfferRequestSchema } from "@etheria/shared";
import { requireMatecitoAuth } from "../infrastructure/authMiddleware.js";
import { userRateLimit } from "../infrastructure/rateLimiter.js";
import { acceptMarketOffer, createMarketOffer, listMarketOffers } from "../domain/marketOffers.js";
import { advanceDailyQuest } from "./dailyQuests.js";
import { prisma } from "@etheria/database";

const marketRouter = new Hono();

marketRouter.get("/offers", requireMatecitoAuth(), async (c) => {
  const userId = c.get("userId");
  const requestedWorldId = c.req.query("worldId");
  const cityId = c.req.query("cityId");
  let worldId: string | undefined;
  if (cityId) {
    const city = await prisma.city.findUnique({ where: { id: cityId }, select: { userId: true, worldId: true } });
    if (!city || city.userId !== userId) return c.json({ error: "City not found" }, 404);
    if (requestedWorldId && requestedWorldId !== city.worldId) return c.json({ error: "City is outside the requested world" }, 400);
    worldId = city.worldId;
  } else if (requestedWorldId) {
    const city = await prisma.city.findFirst({ where: { userId, worldId: requestedWorldId }, select: { worldId: true } });
    if (!city) return c.json({ error: "You do not have a city in this world" }, 403);
    worldId = city.worldId;
  } else {
    worldId = (await prisma.city.findFirst({ where: { userId }, orderBy: [{ createdAt: "asc" }, { id: "asc" }], select: { worldId: true } }))?.worldId;
  }
  return c.json({ offers: await listMarketOffers(worldId) });
});

marketRouter.post("/offers", requireMatecitoAuth(), userRateLimit({ name: "market", windowMs: 60_000, max: 15 }), zValidator("json", CreateMarketOfferRequestSchema), async (c) => {
  const result = await createMarketOffer(c.get("userId"), c.req.valid("json"));
  if ("error" in result) return c.json({ error: result.error }, result.status as any);
  advanceDailyQuest((result as any).offer?.cityId ?? '', 'SEND_TRADE').catch(() => {});
  return c.json(result);
});

marketRouter.post("/offers/:id/accept", requireMatecitoAuth(), userRateLimit({ name: "market", windowMs: 60_000, max: 15 }), zValidator("json", AcceptMarketOfferRequestSchema), async (c) => {
  const result = await acceptMarketOffer(c.get("userId"), c.req.param("id"), c.req.valid("json").cityId);
  if ("error" in result) return c.json({ error: result.error }, result.status as any);
  return c.json(result);
});

export { marketRouter };
