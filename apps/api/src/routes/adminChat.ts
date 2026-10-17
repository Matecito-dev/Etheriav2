import { Hono } from "hono";
import { z } from "zod";
import { zValidator } from "@hono/zod-validator";
import { prisma } from "@etheria/database";
import { requireAdmin } from "../infrastructure/adminMiddleware.js";
import { deleteChatMessageWithAudit } from "../domain/moderationService.js";

export const adminChatRouter = new Hono();
adminChatRouter.use("*", requireAdmin());

adminChatRouter.get("/reports", async (c) => {
  const status = c.req.query("status") || "PENDING";
  if (!['PENDING', 'REVIEWED', 'DISMISSED'].includes(status)) return c.json({ error: 'Invalid report status' }, 400);
  const limit = Math.min(100, Math.max(1, parseInt(c.req.query('limit') ?? '50', 10)));
  const reports = await (prisma as any).chatReport.findMany({
    where: { status }, orderBy: { createdAt: 'desc' }, take: limit,
    include: {
      message: true,
      reporter: { select: { id: true, name: true, email: true } },
      target: { select: { id: true, name: true, email: true } },
    },
  });
  return c.json({ reports }, 200, { 'Cache-Control': 'no-store' });
});

adminChatRouter.patch('/reports/:id', zValidator('json', z.object({
  status: z.enum(['REVIEWED', 'DISMISSED']),
  resolution: z.string().max(500).optional(),
})), async (c) => {
  const id = c.req.param('id');
  const body = c.req.valid('json');
  const report = await (prisma as any).chatReport.updateMany({
    where: { id, status: 'PENDING' },
    data: { status: body.status, reviewedAt: new Date(), reviewedBy: 'admin', resolution: body.resolution?.slice(0, 500) ?? null },
  });
  if (!report.count) return c.json({ error: 'Pending report not found' }, 404);
  return c.json({ ok: true }, 200, { 'Cache-Control': 'no-store' });
});

adminChatRouter.get("/messages", async (c) => {
  const channel = c.req.query("channel") || undefined;
  const worldId = c.req.query("worldId") || undefined;
  const senderUserId = c.req.query("senderUserId") || undefined;
  const q = c.req.query("q") || undefined;
  const limit = Math.min(100, parseInt(c.req.query("limit") ?? "50", 10));
  const before = c.req.query("before") ? new Date(c.req.query("before")!) : undefined;

  const where: any = {};
  if (channel) where.channel = channel;
  if (worldId) where.worldId = worldId;
  if (senderUserId) where.senderUserId = senderUserId;
  if (q) where.message = { contains: q, mode: "insensitive" };
  if (before) where.createdAt = { lt: before };

  const messages = await prisma.chatMessage.findMany({
    where,
    orderBy: { createdAt: "desc" },
    take: limit + 1,
  });

  const hasMore = messages.length > limit;
  return c.json({ messages: messages.slice(0, limit), hasMore }, 200, { "Cache-Control": "no-store" });
});

adminChatRouter.delete("/messages/:id", async (c) => {
  const id = c.req.param("id");
  const message = await prisma.chatMessage.findUnique({ where: { id } });
  if (!message) return c.json({ error: "Message not found" }, 404);
  await deleteChatMessageWithAudit(id, message.senderUserId, message as any);
  return c.json({ ok: true }, 200, { "Cache-Control": "no-store" });
});
