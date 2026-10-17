import { Hono } from 'hono';
import { z } from 'zod';
import { zValidator } from '@hono/zod-validator';
import { ChatChannelSchema, SendChatMessageRequestSchema } from '@etheria/shared';
import { requireMatecitoAuth } from '../infrastructure/authMiddleware.js';
import { userRateLimit } from '../infrastructure/rateLimiter.js';
import { addChatReaction, advanceChatRead, createChatMessage, getOrCreateChatConversation, listAllianceChatPins, listChatConversations, listChatMessages, listChatPlayers, pinAllianceChatMessage, readSharedChatReport, reportChatMessage } from '../domain/chat.js';
import { getSocialConfig } from '../domain/socialConfig.js';
import { getModerationState } from '../domain/moderationService.js';

const chatRouter = new Hono();
const noStore = { 'Cache-Control': 'no-store' };

chatRouter.get('/conversations', requireMatecitoAuth(), async (c) => {
  const result = await listChatConversations({ userId: c.get('userId'), worldId: c.req.query('worldId'), limit: Number(c.req.query('limit') ?? 50) });
  if (result.error) return c.json({ error: result.error }, 403, noStore);
  return c.json({ worldId: result.worldId, conversations: result.conversations }, 200, noStore);
});

chatRouter.post('/conversations', requireMatecitoAuth(), zValidator('json', z.object({ recipientUserId: z.string().uuid() })), async (c) => {
  const result = await getOrCreateChatConversation({ userId: c.get('userId'), recipientUserId: c.req.valid('json').recipientUserId, worldId: c.req.query('worldId') });
  if (result.error) return c.json({ error: result.error }, 403, noStore);
  return c.json({ worldId: result.worldId, conversation: result.conversation }, 200, noStore);
});

chatRouter.get('/players', requireMatecitoAuth(), async (c) => {
  const result = await listChatPlayers(c.get('userId'), c.req.query('worldId'));
  if (result.error) return c.json({ error: result.error }, 403, noStore);
  return c.json({ players: result.players }, 200, noStore);
});

chatRouter.get('/messages', requireMatecitoAuth(), async (c) => {
  const channel = ChatChannelSchema.safeParse(c.req.query('channel'));
  if (!channel.success) return c.json({ error: 'Invalid channel' }, 400, noStore);
  const config = getSocialConfig();
  const limitQuery = Number(c.req.query('limit') ?? config.chatBootstrapMessageLimit);
  if (!Number.isFinite(limitQuery) || limitQuery < 1 || limitQuery > 50) return c.json({ error: 'Invalid page size' }, 400, noStore);
  const result = await listChatMessages({
    userId: c.get('userId'), channel: channel.data, worldId: c.req.query('worldId'), limit: limitQuery,
    conversationId: c.req.query('conversationId'), before: c.req.query('before'),
  });
  if (result.error) return c.json({ error: result.error }, result.error === 'Invalid message cursor' ? 400 : 403, noStore);

  // Legacy clients acknowledge the current tail when they fetch it. Godot opts out
  // and acknowledges an explicit message after it has actually displayed it.
  const shouldAck = c.req.query('ack') !== 'false' && !c.req.query('before');
  if (shouldAck && result.messages.length > 0 && result.worldId) {
    if (channel.data === 'PRIVATE' && !c.req.query('conversationId')) {
      const latestByConversation = new Map<string, any>();
      for (const message of result.messages as any[]) if (message.conversationId) latestByConversation.set(message.conversationId, message);
      await Promise.all([...latestByConversation.values()].map((message: any) => advanceChatRead({ userId: c.get('userId'), worldId: result.worldId!, channel: 'PRIVATE', conversationId: message.conversationId, messageId: message.id })));
    } else {
      const newest = [...result.messages].sort((a: any, b: any) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime() || String(b.id).localeCompare(String(a.id)))[0] as any;
      await advanceChatRead({ userId: c.get('userId'), worldId: result.worldId, channel: channel.data, conversationId: c.req.query('conversationId'), messageId: newest.id });
    }
  }
  return c.json({ messages: result.messages, allianceId: result.membership?.allianceId ?? null, conversation: result.conversation ?? null, hasMore: result.hasMore, nextCursor: result.nextCursor }, 200, noStore);
});

chatRouter.post('/messages', requireMatecitoAuth(), userRateLimit({ name: 'chat', windowMs: 10_000, max: 8 }), zValidator('json', SendChatMessageRequestSchema), async (c) => {
  const userId = c.get('userId');
  const modState = await getModerationState(userId);
  if (modState.muted) return c.json({ error: 'muted', reason: modState.muteReason, mutedUntil: modState.mutedUntil }, 403, noStore);
  const data = c.req.valid('json');
  const config = getSocialConfig();
  if (data.message.trim().length > config.chatMessageMaxLength) return c.json({ error: `Message exceeds ${config.chatMessageMaxLength} characters` }, 400, noStore);
  const result = await createChatMessage({
    userId, channel: data.channel, message: data.message, worldId: c.req.query('worldId'), rateLimitWindowMs: config.chatRateLimitWindowMs,
    recipientUserId: data.recipientUserId, conversationId: data.conversationId, clientMessageId: data.clientMessageId,
    messageKind: data.messageKind, coordinate: data.coordinate, reportId: data.reportId,
  });
  if (result.error) return c.json({ error: result.error }, result.error.includes('wait') ? 429 : 403, noStore);
  if (!('message' in result)) return c.json({ error: 'Message could not be created' }, 500, noStore);
  return c.json({ message: result.message }, 200, noStore);
});

chatRouter.post('/read', requireMatecitoAuth(), zValidator('json', z.object({
  channel: ChatChannelSchema, messageId: z.string().min(1).max(180), conversationId: z.string().min(1).max(180).optional(),
})), async (c) => {
  const result = await advanceChatRead({ userId: c.get('userId'), worldId: c.req.query('worldId') ?? '', ...c.req.valid('json') });
  if (result.error) return c.json({ error: result.error }, 403, noStore);
  return c.json({ ok: true }, 200, noStore);
});

chatRouter.get('/pins', requireMatecitoAuth(), async (c) => {
  const result = await listAllianceChatPins(c.get('userId'), c.req.query('worldId'));
  if (result.error) return c.json({ error: result.error }, 403, noStore);
  return c.json({ allianceId: result.allianceId, pins: result.pins }, 200, noStore);
});

chatRouter.post('/pins/:messageId', requireMatecitoAuth(), userRateLimit({ name: 'chat-pin', windowMs: 10_000, max: 6 }), async (c) => {
  try {
    const result = await pinAllianceChatMessage(c.get('userId'), c.req.param('messageId'), true, c.req.query('worldId'));
    if (result.error) return c.json({ error: result.error }, 403, noStore);
    return c.json({ ok: true, pinned: true }, 200, noStore);
  } catch (error) {
    if ((error as Error).message === 'PIN_LIMIT_REACHED') return c.json({ error: 'An alliance can pin at most three messages' }, 409, noStore);
    throw error;
  }
});

chatRouter.delete('/pins/:messageId', requireMatecitoAuth(), userRateLimit({ name: 'chat-pin', windowMs: 10_000, max: 6 }), async (c) => {
  const result = await pinAllianceChatMessage(c.get('userId'), c.req.param('messageId'), false, c.req.query('worldId'));
  if (result.error) return c.json({ error: result.error }, 403, noStore);
  return c.json({ ok: true, pinned: false }, 200, noStore);
});

chatRouter.put('/messages/:messageId/reaction', requireMatecitoAuth(), userRateLimit({ name: 'chat-reaction', windowMs: 10_000, max: 30 }), zValidator('json', z.object({ reaction: z.enum(['👍', '❤️', '⚔️', '🛡️']) })), async (c) => {
  const result = await addChatReaction(c.get('userId'), c.req.param('messageId'), c.req.valid('json').reaction);
  if (result.error) return c.json({ error: result.error }, 403, noStore);
  return c.json({ reaction: result.reaction }, 200, noStore);
});

chatRouter.post('/messages/:messageId/report', requireMatecitoAuth(), userRateLimit({ name: 'chat-report', windowMs: 60_000, max: 5 }), zValidator('json', z.object({ reason: z.enum(['SPAM', 'HARASSMENT', 'HATE', 'EXPLOIT', 'OTHER']), details: z.string().max(500).optional() })), async (c) => {
  const result = await reportChatMessage(c.get('userId'), c.req.param('messageId'), c.req.valid('json').reason, c.req.valid('json').details);
  if (result.error) return c.json({ error: result.error }, result.error === 'Message already reported' ? 409 : 403, noStore);
  return c.json({ ok: true, reportId: result.reportId }, 201, noStore);
});

chatRouter.get('/shared-reports/:grantId', requireMatecitoAuth(), async (c) => {
  const report = await readSharedChatReport({ userId: c.get('userId'), grantId: c.req.param('grantId'), worldId: c.req.query('worldId') });
  if (!report) return c.json({ error: 'Shared report unavailable' }, 404, noStore);
  return c.json({ report }, 200, noStore);
});

export { chatRouter };
