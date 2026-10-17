import { Hono } from "hono";
import { z } from "zod";
import { zValidator } from "@hono/zod-validator";
import { deleteCookie, getCookie, setCookie } from "hono/cookie";
import {
  SESSION_COOKIE,
  deleteSessionByToken,
  getMe,
  getSessionUserId,
  loginUser,
  registerUser,
  touchSession,
} from "../domain/authService.js";
import { generateCityName, generatePlayerName } from "../domain/nameGenerator.js";
import { rateLimit } from "../infrastructure/rateLimiter.js";
import { requireMatecitoAuth } from "../infrastructure/authMiddleware.js";
import { prisma } from "@etheria/database";
import { HeraldryConfigSchema } from "@etheria/shared";
import { createHash, randomBytes } from "node:crypto";
import { RACES } from "../domain/raceConfigData.js";
import { listActiveWorlds } from "../domain/worldService.js";

export const authRouter = new Hono();

// Godot chooses a world after every login/session restore. Return only the
// caller's own cities, grouped by world, so the client never guesses a city.
authRouter.get("/worlds", requireMatecitoAuth(), async (c) => {
  const userId = c.get("userId");
  const worlds = await listActiveWorlds();
  const cities = worlds.length === 0 ? [] : await prisma.city.findMany({
    where: { userId, worldId: { in: worlds.map((world) => world.id) } },
    orderBy: [{ createdAt: "asc" }, { id: "asc" }],
    select: { id: true, worldId: true, name: true, race: true, createdAt: true },
  });
  const citiesByWorld = new Map<string, typeof cities>();
  for (const city of cities) {
    const entries = citiesByWorld.get(city.worldId) ?? [];
    entries.push(city);
    citiesByWorld.set(city.worldId, entries);
  }
  return c.json({
    worlds: worlds.map((world) => ({ ...world, cities: citiesByWorld.get(world.id) ?? [] })),
    races: Object.values(RACES),
  });
});

authRouter.get("/races", (c) => c.json({ races: Object.values(RACES) }));

authRouter.get("/hud-summary", requireMatecitoAuth(), async (c) => {
  const userId = c.get("userId");
  const requestedCityId = c.req.query("cityId")?.trim();
  const requestedWorldId = c.req.query("worldId")?.trim();
  const city = requestedCityId
    ? await prisma.city.findFirst({ where: { id: requestedCityId, userId }, select: { id: true, worldId: true } })
    : requestedWorldId
      ? await prisma.city.findFirst({ where: { userId, worldId: requestedWorldId }, orderBy: { createdAt: "asc" }, select: { id: true, worldId: true } })
      : await prisma.city.findFirst({ where: { userId, world: { status: "ACTIVE" } }, orderBy: [{ createdAt: "asc" }, { id: "asc" }], select: { id: true, worldId: true } });
  if (!city) return c.json({ error: "City not available" }, 403);
  if (requestedWorldId && requestedWorldId !== city.worldId) return c.json({ error: "World not available" }, 403);

  const [worldCities, membership, cursors, blockedUsers] = await Promise.all([
    prisma.city.findMany({ where: { userId, worldId: city.worldId }, select: { id: true } }),
    prisma.allianceMember.findFirst({ where: { userId, worldId: city.worldId }, select: { allianceId: true } }),
    (prisma as any).chatReadCursor.findMany({ where: { userId, worldId: city.worldId }, select: { channel: true, lastReadAt: true, lastReadMessageId: true } }),
    prisma.userBlock.findMany({ where: { blockerUserId: userId }, select: { blockedUserId: true } }),
  ]);
  const cursorByChannel = new Map<string, any>(cursors.map((cursor: any) => [String(cursor.channel), cursor]));
  const blockedIds = blockedUsers.map((row) => row.blockedUserId);
  const chatAfter = (channel: "GLOBAL" | "ALLIANCE") => ({
    channel,
    worldId: city.worldId,
    senderUserId: blockedIds.length ? { notIn: [userId, ...blockedIds] } : { not: userId },
    ...(() => {
      const cursor = cursorByChannel.get(channel);
      if (!cursor) return { createdAt: { gt: new Date(0) } };
      return { OR: [
        { createdAt: { gt: cursor.lastReadAt } },
        ...(cursor.lastReadMessageId ? [{ createdAt: cursor.lastReadAt, id: { gt: cursor.lastReadMessageId } }] : []),
      ] };
    })(),
  });
  const reportCityIds = worldCities.map((entry) => entry.id);
  const [mail, reports, notifications, globalChat, allianceChat, privateChat] = await Promise.all([
    prisma.mailMessage.count({ where: { recipientUserId: userId, readAt: null } }),
    prisma.gameReport.count({ where: {
      userId,
      readAt: null,
      OR: reportCityIds.length ? [{ cityId: { in: reportCityIds } }, { cityId: null }] : [{ cityId: null }],
    } }),
    prisma.notification.count({ where: { userId, read: false } }),
    prisma.chatMessage.count({ where: chatAfter("GLOBAL") }),
    membership?.allianceId
      ? prisma.chatMessage.count({ where: { ...chatAfter("ALLIANCE"), allianceId: membership.allianceId } })
      : Promise.resolve(0),
    prisma.$queryRaw<Array<{ count: bigint }>>`
      SELECT COUNT(*)::bigint AS count
      FROM "chat_messages" AS message
      LEFT JOIN "chat_conversation_read_cursors" AS cursor
        ON cursor."conversationId" = message."conversationId" AND cursor."userId" = ${userId}
      WHERE message."channel" = 'PRIVATE'
        AND message."worldId" = ${city.worldId}
        AND message."recipientUserId" = ${userId}
        AND message."senderUserId" <> ${userId}
        AND NOT EXISTS (
          SELECT 1 FROM "user_blocks" AS blocked
          WHERE blocked."blockerUserId" = ${userId} AND blocked."blockedUserId" = message."senderUserId"
        )
        AND NOT EXISTS (
          SELECT 1 FROM "user_blocks" AS blocking_sender
          WHERE blocking_sender."blockerUserId" = message."senderUserId" AND blocking_sender."blockedUserId" = ${userId}
        )
        AND (
          (message."conversationId" IS NOT NULL AND (cursor."id" IS NULL OR message."createdAt" > cursor."lastReadAt"
            OR (message."createdAt" = cursor."lastReadAt" AND cursor."lastReadMessageId" IS NOT NULL AND message."id" > cursor."lastReadMessageId")))
          OR (message."conversationId" IS NULL AND message."createdAt" > ${cursorByChannel.get("PRIVATE")?.lastReadAt ?? new Date(0)})
        )
    `.then((rows) => Number(rows[0]?.count ?? 0n)),
  ]);
  return c.json({
    worldId: city.worldId,
    cityId: city.id,
    serverTime: new Date().toISOString(),
    unread: { mail, reports, notifications, chat: globalChat + allianceChat + privateChat, globalChat, allianceChat, privateChat },
  });
});

authRouter.post("/realtime/ticket", rateLimit({ name: "realtime-ticket", windowMs: 60_000, max: 20 }), requireMatecitoAuth(), async (c) => {
  const userId = c.get("userId");
  const rawToken = getCookie(c, SESSION_COOKIE);
  if (!rawToken) return c.json({ error: "Session expired" }, 401);
  const tokenHash = createHash("sha256").update(rawToken).digest("hex");
  const now = new Date();
  const session = await prisma.session.findFirst({
    where: { tokenHash, userId, expiresAt: { gt: now } },
    select: { id: true, expiresAt: true },
  });
  if (!session) return c.json({ error: "Session expired" }, 401);

  const body = await c.req.json().catch(() => ({}));
  const cityId = typeof body.cityId === "string" ? body.cityId : null;
  const requestedWorldId = typeof body.worldId === "string" ? body.worldId : null;
  let worldId = requestedWorldId;
  if (cityId) {
    const city = await prisma.city.findFirst({
      where: { id: cityId, userId, ...(requestedWorldId ? { worldId: requestedWorldId } : {}) },
      select: { worldId: true },
    });
    if (!city) return c.json({ error: "City not available" }, 403);
    worldId = city.worldId;
  } else if (worldId) {
    const membership = await prisma.city.findFirst({ where: { userId, worldId }, select: { id: true } });
    if (!membership) return c.json({ error: "World not available" }, 403);
  }

  const ticket = randomBytes(32).toString("base64url");
  const expiresAt = new Date(now.getTime() + 30_000);
  await prisma.realtimeTicket.deleteMany({ where: { expiresAt: { lt: now } } });
  await prisma.realtimeTicket.create({
    data: {
      id: crypto.randomUUID(),
      tokenHash: createHash("sha256").update(ticket).digest("hex"),
      sessionId: session.id,
      userId,
      worldId,
      cityId,
      expiresAt,
    },
  });
  return c.json({ ticket, expiresAt: expiresAt.toISOString(), expiresInMs: 30_000 });
});

const RegisterSchema = z.object({
  email: z.string().email().max(120),
  password: z.string().min(6).max(200),
  name: z.string().min(2).max(40).optional(),
  cityName: z.string().min(2).max(30).optional(),
  remember: z.boolean().optional().default(false),
});
const UpdateHeraldrySchema = z.object({ heraldry: HeraldryConfigSchema });

authRouter.post("/register", rateLimit({ name: "auth-register", windowMs: 60_000 * 15, max: 5 }), zValidator("json", RegisterSchema), async (c) => {
  try {
    const data = c.req.valid("json");
    const result = await registerUser({
      email: data.email,
      password: data.password,
      name: (data.name ?? generatePlayerName(data.email)).trim(),
      cityName: (data.cityName ?? generateCityName(data.email)).trim(),
      remember: data.remember,
    });
    if ("error" in result) return c.json({ error: result.error }, (result as any).status ?? 500);

    const session = result.session;
    setCookie(c, SESSION_COOKIE, session.token, {
      httpOnly: true,
      secure: process.env.NODE_ENV === "production",
      sameSite: "Lax",
      path: "/",
      maxAge: Math.floor(session.ttlMs / 1000),
    });

  return c.json({ user: result.user, cityId: result.cityId });
  } catch (error) {
    console.error("[register] unexpected error:", error);
    return c.json({ error: "Internal server error" }, 500);
  }
});

const LoginSchema = z.object({
  email: z.string().email().max(120),
  password: z.string().min(1).max(200),
  remember: z.boolean().optional().default(false),
});

authRouter.post("/login", rateLimit({ name: "auth-login", windowMs: 60_000 * 5, max: 10 }), zValidator("json", LoginSchema), async (c) => {
  const data = c.req.valid("json");
  const result = await loginUser({ email: data.email, password: data.password, remember: data.remember });
  if ("error" in result) {
    if (result.error === "banned") return c.json({ error: "banned", reason: result.banReason, bannedUntil: result.bannedUntil }, 403);
    return c.json({ error: result.error }, 401);
  }

  const session = result.session;
  setCookie(c, SESSION_COOKIE, session.token, {
    httpOnly: true,
    secure: process.env.NODE_ENV === "production",
    sameSite: "Lax",
    path: "/",
    maxAge: Math.floor(session.ttlMs / 1000),
  });

  return c.json({ user: result.user, cityId: result.cityId, worldId: result.worldId });
});

authRouter.post("/logout", async (c) => {
  const token = getCookie(c, SESSION_COOKIE) ?? null;
  if (token) {
    await deleteSessionByToken(token);
  }
  deleteCookie(c, SESSION_COOKIE, { path: "/", httpOnly: true, secure: process.env.NODE_ENV === "production", sameSite: "Lax" });
  return c.json({ success: true });
});

authRouter.get("/me", async (c) => {
  c.header("Cache-Control", "no-cache, no-store, must-revalidate");
  const token = getCookie(c, SESSION_COOKIE) ?? null;
  const userId = await getSessionUserId(token);
  if (!userId) return c.json({ user: null }, 401);

  if (token) {
    try {
      await touchSession(token);
    } catch {}
  }

  const me = await getMe(userId);
  if (!me) return c.json({ user: null }, 401);
  return c.json(me);
});

authRouter.patch("/heraldry", requireMatecitoAuth(), zValidator("json", UpdateHeraldrySchema), async (c) => {
  const userId = c.get("userId");
  const { heraldry } = c.req.valid("json");
  const user = await prisma.user.update({
    where: { id: userId },
    data: { heraldry: heraldry as any },
    select: { id: true, name: true, email: true, avatar: true, heraldry: true },
  });
  return c.json({ user });
});
