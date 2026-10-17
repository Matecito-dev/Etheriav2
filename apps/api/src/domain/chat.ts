import type { ChatChannel } from '@etheria/shared';
import { getAllianceMembershipForUser, getUserProfile, resolveUserWorldId } from './alliances.js';
import { getBlockedUserIds, isBlockedBy } from './moderationService.js';
import { prisma } from '@etheria/database';
import { enqueueRealtimeEventTx } from '../infrastructure/realtimeOutbox.js';

const db = prisma as any;
export const CHAT_SYSTEM_USER_ID = '00000000-0000-4000-8000-000000000000';
const CHAT_REACTIONS = new Set(['👍', '❤️', '⚔️', '🛡️']);
type Cursor = { createdAt: Date; id: string };

function decodeCursor(value?: string): Cursor | null {
  if (!value) return null;
  try {
    const parsed = JSON.parse(Buffer.from(value, 'base64url').toString('utf8')) as { t?: unknown; id?: unknown };
    const createdAt = new Date(String(parsed.t ?? ''));
    return Number.isFinite(createdAt.getTime()) && typeof parsed.id === 'string' && parsed.id.length > 0 && parsed.id.length <= 180 ? { createdAt, id: parsed.id } : null;
  } catch { return null; }
}

function encodeCursor(message: { createdAt: Date | string; id: string }): string {
  return Buffer.from(JSON.stringify({ t: new Date(message.createdAt).toISOString(), id: message.id })).toString('base64url');
}

function pairIds(a: string, b: string): [string, string] { return a < b ? [a, b] : [b, a]; }

export async function getChatAccess(userId: string, channel: ChatChannel, requestedWorldId?: string) {
  const worldId = await resolveUserWorldId(userId, requestedWorldId);
  if (!worldId) return { error: 'City required to use chat' as const, membership: null, worldId: null };
  const membership = await getAllianceMembershipForUser(userId, worldId);
  if (channel === 'ALLIANCE' && !membership?.allianceId) return { error: 'Alliance membership required' as const, membership: null, worldId: null };
  return { error: null, membership, worldId };
}

export async function getChatConversationForUser(userId: string, worldId: string, conversationId: string) {
  const conversation = await db.chatConversation.findFirst({ where: { id: conversationId, worldId, OR: [{ participantAUserId: userId }, { participantBUserId: userId }] } });
  if (!conversation) return null;
  const otherUserId = conversation.participantAUserId === userId ? conversation.participantBUserId : conversation.participantAUserId;
  if (await resolveUserWorldId(otherUserId, worldId) !== worldId) return null;
  const blocked = await getBlockedUserIds(userId);
  if (blocked.has(otherUserId) || await isBlockedBy(otherUserId, userId)) return null;
  return { conversation, otherUserId };
}

export async function getOrCreateChatConversation(input: { userId: string; recipientUserId: string; worldId?: string }) {
  const access = await getChatAccess(input.userId, 'PRIVATE', input.worldId);
  if (access.error) return { error: access.error };
  if (!input.recipientUserId || input.recipientUserId === input.userId) return { error: 'Choose another player' };
  if (await resolveUserWorldId(input.recipientUserId, access.worldId) !== access.worldId || await isBlockedBy(input.recipientUserId, input.userId)) return { error: 'Recipient unavailable' };
  if ((await getBlockedUserIds(input.userId)).has(input.recipientUserId)) return { error: 'Unblock this player before starting a conversation' };
  const [participantAUserId, participantBUserId] = pairIds(input.userId, input.recipientUserId);
  const conversation = await db.chatConversation.upsert({
    where: { worldId_participantAUserId_participantBUserId: { worldId: access.worldId, participantAUserId, participantBUserId } },
    create: { id: crypto.randomUUID(), worldId: access.worldId, participantAUserId, participantBUserId }, update: {},
  });
  return { error: null, conversation, worldId: access.worldId };
}

export async function listChatPlayers(userId: string, worldId?: string) {
  const access = await getChatAccess(userId, 'PRIVATE', worldId);
  if (access.error) return access;
  const [blocked, blockedBy] = await Promise.all([
    getBlockedUserIds(userId),
    db.userBlock.findMany({ where: { blockedUserId: userId }, select: { blockerUserId: true } }),
  ]);
  const hidden = new Set([...blocked, ...blockedBy.map((row: any) => row.blockerUserId)]);
  const rows = await db.city.findMany({ where: { worldId: access.worldId, userId: { not: userId } }, distinct: ['userId'], select: { userId: true }, take: 500 });
  const ids = rows.map((row: any) => row.userId).filter((id: string) => !hidden.has(id));
  const users = ids.length ? await db.user.findMany({ where: { id: { in: ids } }, select: { id: true, name: true, heraldry: true } }) : [];
  return { error: null, worldId: access.worldId, players: users.map((user: any) => ({ id: user.id, name: user.name ?? 'Comandante', heraldry: user.heraldry })) };
}

export async function listChatConversations(input: { userId: string; worldId?: string; limit?: number }) {
  const access = await getChatAccess(input.userId, 'PRIVATE', input.worldId);
  if (access.error) return access;
  const [blocked, reverseBlocks, conversations] = await Promise.all([
    getBlockedUserIds(input.userId),
    db.userBlock.findMany({ where: { blockedUserId: input.userId }, select: { blockerUserId: true } }),
    db.chatConversation.findMany({ where: { worldId: access.worldId, OR: [{ participantAUserId: input.userId }, { participantBUserId: input.userId }] }, orderBy: { updatedAt: 'desc' }, take: Math.min(100, Math.max(1, input.limit ?? 50)) }),
  ]);
  const hidden = new Set([...blocked, ...reverseBlocks.map((row: any) => row.blockerUserId)]);
  const availableUserIds = conversations
    .map((row: any) => row.participantAUserId === input.userId ? row.participantBUserId : row.participantAUserId)
    .filter((id: string) => !hidden.has(id));
  const activeCities = availableUserIds.length ? await db.city.findMany({
    where: { worldId: access.worldId, userId: { in: availableUserIds } }, distinct: ['userId'], select: { userId: true },
  }) : [];
  const activeUsers = new Set(activeCities.map((row: any) => row.userId));
  const visible = conversations.filter((row: any) => {
    const otherId = row.participantAUserId === input.userId ? row.participantBUserId : row.participantAUserId;
    return !hidden.has(otherId) && activeUsers.has(otherId);
  });
  const ids = visible.map((row: any) => row.id);
  const otherIds = [...new Set(visible.map((row: any) => row.participantAUserId === input.userId ? row.participantBUserId : row.participantAUserId))];
  const [users, lastMessages, unreadRows] = await Promise.all([
    otherIds.length ? db.user.findMany({ where: { id: { in: otherIds } }, select: { id: true, name: true, heraldry: true } }) : [],
    ids.length ? prisma.$queryRaw<Array<any>>`
      SELECT DISTINCT ON ("conversationId") "id", "conversationId", "senderUserId", "senderName", "message", "messageKind", "createdAt", "sharedReference"
      FROM "chat_messages"
      WHERE "conversationId" = ANY(${ids}::text[])
      ORDER BY "conversationId", "createdAt" DESC, "id" DESC
    ` : [],
    ids.length ? prisma.$queryRaw<Array<{ conversationId: string; unreadCount: bigint }>>`
      SELECT conversation."id" AS "conversationId", COUNT(message."id")::bigint AS "unreadCount"
      FROM "chat_conversations" AS conversation
      LEFT JOIN "chat_conversation_read_cursors" AS cursor
        ON cursor."conversationId" = conversation."id" AND cursor."userId" = ${input.userId}
      LEFT JOIN "chat_messages" AS message
        ON message."conversationId" = conversation."id"
        AND message."senderUserId" <> ${input.userId}
        AND (cursor."id" IS NULL OR message."createdAt" > cursor."lastReadAt"
          OR (cursor."lastReadMessageId" IS NOT NULL AND message."createdAt" = cursor."lastReadAt" AND message."id" > cursor."lastReadMessageId"))
      WHERE conversation."id" = ANY(${ids}::text[])
      GROUP BY conversation."id"
    ` : [],
  ]);
  const usersById = new Map(users.map((row: any) => [row.id, row]));
  const lastById = new Map<string, any>();
  for (const message of lastMessages) lastById.set(message.conversationId, message);
  const unreadById = new Map(unreadRows.map((row) => [row.conversationId, Number(row.unreadCount)]));
  const result = await Promise.all(visible.map(async (conversation: any) => {
    const otherId = conversation.participantAUserId === input.userId ? conversation.participantBUserId : conversation.participantAUserId;
    const user: any = usersById.get(otherId);
    return { id: conversation.id, worldId: conversation.worldId, participantUserId: otherId, participantName: user?.name ?? 'Comandante', participantHeraldry: user?.heraldry ?? null, lastMessage: lastById.get(conversation.id) ?? null, unreadCount: unreadById.get(conversation.id) ?? 0 };
  }));
  return { error: null, worldId: access.worldId, conversations: result };
}

export async function listChatMessages(input: { userId: string; channel: ChatChannel; limit: number; worldId?: string; conversationId?: string; before?: string }) {
  const access = await getChatAccess(input.userId, input.channel, input.worldId);
  if (access.error) return access;
  let where: Record<string, any> = { channel: input.channel, worldId: access.worldId };
  let conversation: any = null;
  if (input.channel === 'ALLIANCE') where.allianceId = access.membership!.allianceId;
  if (input.channel === 'PRIVATE') {
    if (input.conversationId) {
      const found = await getChatConversationForUser(input.userId, access.worldId!, input.conversationId);
      if (!found) return { error: 'Conversation unavailable' as const, membership: access.membership, worldId: access.worldId };
      conversation = found.conversation;
      where.conversationId = input.conversationId;
    } else where.OR = [{ senderUserId: input.userId }, { recipientUserId: input.userId }]; // Old web client inbox stream.
  }
  const blocked = await getBlockedUserIds(input.userId);
  const blockedBy = input.channel === 'PRIVATE'
    ? await db.userBlock.findMany({ where: { blockedUserId: input.userId }, select: { blockerUserId: true } })
    : [];
  const hiddenSenders = new Set([...blocked, ...blockedBy.map((row: any) => row.blockerUserId)]);
  if (hiddenSenders.size) where.senderUserId = { notIn: [...hiddenSenders] };
  const cursor = decodeCursor(input.before);
  if (input.before && !cursor) return { error: 'Invalid message cursor' as const, membership: access.membership, worldId: access.worldId };
  if (cursor) where.AND = [{ OR: [{ createdAt: { lt: cursor.createdAt } }, { createdAt: cursor.createdAt, id: { lt: cursor.id } }] }];
  const limit = Math.min(50, Math.max(1, input.limit));
  const rows = await db.chatMessage.findMany({ where, orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], take: limit + 1 });
  const hasMore = rows.length > limit;
  const messages = rows.slice(0, limit).reverse();
  const messageIds = messages.map((row: any) => row.id);
  const senderIds = [...new Set(messages.map((row: any) => row.senderUserId).filter((id: string) => id !== CHAT_SYSTEM_USER_ID))];
  const [reactions, pins, players] = await Promise.all([
    messageIds.length ? db.chatReaction.findMany({ where: { messageId: { in: messageIds } } }) : [],
    messageIds.length ? db.chatPinnedMessage.findMany({ where: { messageId: { in: messageIds } }, select: { messageId: true } }) : [],
    senderIds.length ? db.user.findMany({ where: { id: { in: senderIds } }, select: { id: true, heraldry: true } }) : [],
  ]);
  const heraldry = new Map(players.map((row: any) => [row.id, row.heraldry]));
  const summary = new Map<string, Map<string, { count: number; mine: boolean }>>();
  for (const row of reactions) {
    if (!summary.has(row.messageId)) summary.set(row.messageId, new Map());
    const byType = summary.get(row.messageId)!;
    const current = byType.get(row.reaction) ?? { count: 0, mine: false };
    current.count += 1; current.mine ||= row.userId === input.userId; byType.set(row.reaction, current);
  }
  const pinned = new Set(pins.map((row: any) => row.messageId));
  const enriched = messages.map((message: any) => ({ ...message, senderHeraldry: heraldry.get(message.senderUserId) ?? null, reactions: [...(summary.get(message.id)?.entries() ?? [])].map(([reaction, value]) => ({ reaction, ...value })), pinned: pinned.has(message.id) }));
  return { error: null, membership: access.membership, worldId: access.worldId, conversation, messages: enriched, hasMore, nextCursor: hasMore && messages.length ? encodeCursor(messages[0]) : null };
}

export async function canSendChatMessage(input: { userId: string; channel: ChatChannel; rateLimitWindowMs: number; worldId?: string }) {
  const access = await getChatAccess(input.userId, input.channel, input.worldId);
  if (access.error) return access;
  const latest = await db.chatMessage.findFirst({ where: { senderUserId: input.userId }, orderBy: { createdAt: 'desc' }, select: { createdAt: true } });
  if (latest?.createdAt && Date.now() - new Date(latest.createdAt).getTime() < input.rateLimitWindowMs) return { error: 'Please wait a few seconds before sending another message' as const, membership: access.membership, worldId: access.worldId };
  return { error: null, membership: access.membership, worldId: access.worldId };
}

export async function createChatMessage(input: {
  userId: string; channel: ChatChannel; message: string; rateLimitWindowMs: number; recipientUserId?: string; conversationId?: string;
  clientMessageId?: string; messageKind?: 'TEXT' | 'COORDINATE' | 'REPORT'; coordinate?: { worldId: string; x: number; y: number }; reportId?: string; worldId?: string;
}) {
  if (input.clientMessageId) {
    const prior = await db.chatMessage.findFirst({ where: { senderUserId: input.userId, clientMessageId: input.clientMessageId } });
    if (prior) return { error: null, message: prior };
  }
  const check = await canSendChatMessage(input);
  if (check.error) return check;
  const kind = input.messageKind ?? 'TEXT';
  if (kind === 'REPORT' && input.channel !== 'PRIVATE') return { error: 'Reports can only be shared in private conversations' as const, membership: check.membership };
  let recipientUserId = input.recipientUserId ?? '';
  let conversationId = input.conversationId ?? '';
  if (input.channel === 'PRIVATE') {
    if (conversationId) {
      const found = await getChatConversationForUser(input.userId, check.worldId!, conversationId);
      if (!found) return { error: 'Conversation unavailable' as const, membership: check.membership };
      if (recipientUserId && recipientUserId !== found.otherUserId) return { error: 'Conversation recipient mismatch' as const, membership: check.membership };
      recipientUserId = found.otherUserId;
    } else {
      if (!recipientUserId) return { error: 'Recipient required for private messages' as const, membership: check.membership };
      const conversation = await getOrCreateChatConversation({ userId: input.userId, recipientUserId, worldId: check.worldId! });
      if (conversation.error) return { error: conversation.error, membership: check.membership };
      conversationId = conversation.conversation.id;
    }
    if (await isBlockedBy(recipientUserId, input.userId)) return { error: 'Recipient unavailable' as const, membership: check.membership };
  }

  let message = input.message.trim();
  let sharedReference: Record<string, unknown> | null = null;
  let grant: any = null;
  if (kind === 'COORDINATE') {
    const point = input.coordinate;
    if (!point || point.worldId !== check.worldId || !Number.isFinite(point.x) || !Number.isFinite(point.y) || Math.abs(point.x) > 1_000_000 || Math.abs(point.y) > 1_000_000) return { error: 'Coordinate unavailable in this world' as const, membership: check.membership };
    sharedReference = { kind, worldId: check.worldId, x: point.x, y: point.y };
    message = `Ubicación compartida · ${Math.round(point.x)}, ${Math.round(point.y)}`;
  } else if (kind === 'REPORT') {
    if (!input.reportId || !recipientUserId) return { error: 'Report sharing requires a private conversation' as const, membership: check.membership };
    const report = await db.gameReport.findFirst({ where: { id: input.reportId, userId: input.userId }, select: { id: true, cityId: true, type: true } });
    if (!report) return { error: 'Report unavailable' as const, membership: check.membership };
    if (report.cityId && !await db.city.findFirst({ where: { id: report.cityId, userId: input.userId, worldId: check.worldId }, select: { id: true } })) return { error: 'Report belongs to another world' as const, membership: check.membership };
    grant = { id: crypto.randomUUID(), reportId: report.id, ownerUserId: input.userId, recipientUserId, worldId: check.worldId };
    sharedReference = { kind, grantId: grant.id, reportId: report.id };
    message = `Informe compartido · ${String(report.title ?? report.type ?? 'Informe').slice(0, 100)}`;
  }

  const [profile, recipientProfile] = await Promise.all([getUserProfile(input.userId), recipientUserId ? getUserProfile(recipientUserId) : null]);
  const record = {
    id: crypto.randomUUID(), channel: input.channel, senderUserId: input.userId,
    senderName: profile?.name?.trim() || profile?.email?.split('@')[0] || 'Commander', message,
    allianceId: input.channel === 'ALLIANCE' ? check.membership!.allianceId : null, worldId: check.worldId,
    recipientUserId: recipientUserId || null, recipientName: recipientProfile?.name?.trim() || recipientProfile?.email?.split('@')[0] || null,
    conversationId: conversationId || null, clientMessageId: input.clientMessageId ?? null, messageKind: kind, sharedReference, createdAt: new Date(),
  };
  const publicMessage = { ...record, senderHeraldry: profile?.heraldry ?? null };
  const channel = input.channel === 'GLOBAL' ? `chat:GLOBAL:${check.worldId}` : input.channel === 'ALLIANCE' ? `chat:ALLIANCE:${check.membership!.allianceId}` : null;
  try {
    await prisma.$transaction(async (tx) => {
      if (grant) await (tx as any).chatSharedReportGrant.upsert({
        where: { reportId_ownerUserId_recipientUserId: { reportId: grant.reportId, ownerUserId: grant.ownerUserId, recipientUserId: grant.recipientUserId } },
        create: grant, update: { revokedAt: null },
      }).then((savedGrant: any) => {
        if (record.sharedReference) record.sharedReference.grantId = savedGrant.id;
      });
      await (tx as any).chatMessage.create({ data: record });
      if (conversationId) await (tx as any).chatConversation.update({ where: { id: conversationId }, data: { updatedAt: record.createdAt } });
      await enqueueRealtimeEventTx(tx, { sourceKey: `chat-message:${record.id}`, type: 'CHAT_MESSAGE_CREATED', worldId: check.worldId,
        targetUserIds: input.channel === 'PRIVATE' ? [input.userId, recipientUserId] : [], allianceId: input.channel === 'ALLIANCE' ? check.membership!.allianceId : null,
        channel, payload: { message: publicMessage, chatChannel: input.channel } });
    });
    return { error: null, message: publicMessage };
  } catch (error) {
    if (input.clientMessageId && (error as any)?.code === 'P2002') {
      const prior = await db.chatMessage.findFirst({ where: { senderUserId: input.userId, clientMessageId: input.clientMessageId } });
      if (prior) return { error: null, message: prior };
    }
    throw error;
  }
}

export async function advanceChatRead(input: { userId: string; worldId: string; channel: ChatChannel; messageId: string; conversationId?: string }) {
  const access = await getChatAccess(input.userId, input.channel, input.worldId);
  if (access.error) return access;
  const message = await db.chatMessage.findUnique({ where: { id: input.messageId } });
  if (!message || message.worldId !== access.worldId || message.channel !== input.channel) return { error: 'Message unavailable' as const };
  if (input.channel === 'ALLIANCE' && message.allianceId !== access.membership?.allianceId) return { error: 'Message unavailable' as const };
  if (input.channel === 'PRIVATE') {
    const id = input.conversationId ?? message.conversationId;
    if (!id || message.conversationId !== id || !await getChatConversationForUser(input.userId, access.worldId!, id)) return { error: 'Conversation unavailable' as const };
    await prisma.$transaction(async (tx) => {
      const cursors = (tx as any).chatConversationReadCursor;
      await cursors.upsert({ where: { userId_conversationId: { userId: input.userId, conversationId: id } }, create: { userId: input.userId, worldId: access.worldId, conversationId: id, lastReadAt: message.createdAt, lastReadMessageId: message.id }, update: {} });
      await cursors.updateMany({ where: { userId: input.userId, conversationId: id, OR: [{ lastReadAt: { lt: message.createdAt } }, { lastReadAt: message.createdAt, OR: [{ lastReadMessageId: null }, { lastReadMessageId: { lt: message.id } }] }] }, data: { lastReadAt: message.createdAt, lastReadMessageId: message.id } });
    });
  } else {
    await prisma.$transaction(async (tx) => {
      const cursors = (tx as any).chatReadCursor;
      await cursors.upsert({ where: { userId_worldId_channel: { userId: input.userId, worldId: access.worldId, channel: input.channel } }, create: { userId: input.userId, worldId: access.worldId, channel: input.channel, lastReadAt: message.createdAt, lastReadMessageId: message.id }, update: {} });
      await cursors.updateMany({ where: { userId: input.userId, worldId: access.worldId, channel: input.channel, OR: [{ lastReadAt: { lt: message.createdAt } }, { lastReadAt: message.createdAt, OR: [{ lastReadMessageId: null }, { lastReadMessageId: { lt: message.id } }] }] }, data: { lastReadAt: message.createdAt, lastReadMessageId: message.id } });
    });
  }
  return { error: null, worldId: access.worldId };
}

export async function listAllianceChatPins(userId: string, worldId?: string) {
  const access = await getChatAccess(userId, 'ALLIANCE', worldId);
  if (access.error) return access;
  const [pins, member] = await Promise.all([
    db.chatPinnedMessage.findMany({ where: { allianceId: access.membership!.allianceId }, include: { message: true, createdBy: { select: { name: true, heraldry: true } } }, orderBy: { createdAt: 'desc' }, take: 3 }),
    db.allianceMember.findFirst({ where: { allianceId: access.membership!.allianceId, userId, worldId: access.worldId }, select: { role: true } }),
  ]);
  return { error: null, allianceId: access.membership!.allianceId, canPin: ['LEADER', 'OFFICER'].includes(member?.role ?? ''), pins };
}

export async function resolveChatMessageAccess(userId: string, messageId: string) {
  const message = await db.chatMessage.findUnique({ where: { id: messageId } });
  if (!message?.worldId) return null;
  if (await resolveUserWorldId(userId, message.worldId) !== message.worldId) return null;
  if (message.channel === 'PRIVATE') {
    const conversation = message.conversationId ? await getChatConversationForUser(userId, message.worldId, message.conversationId) : null;
    if (!conversation || ![conversation.conversation.participantAUserId, conversation.conversation.participantBUserId].includes(userId)) return null;
    return { message, membership: null };
  }
  const access = await getChatAccess(userId, message.channel, message.worldId);
  if (access.error || (message.channel === 'ALLIANCE' && access.membership?.allianceId !== message.allianceId)) return null;
  return { message, membership: access.membership };
}

export async function addChatReaction(userId: string, messageId: string, reaction: string) {
  if (!CHAT_REACTIONS.has(reaction)) return { error: 'Invalid reaction' };
  const access = await resolveChatMessageAccess(userId, messageId);
  if (!access) return { error: 'Message unavailable' };
  let nextReaction: string | null = null;
  let previousReaction: string | null = null;
  for (let attempt = 0; attempt < 3; attempt += 1) {
    try {
      await prisma.$transaction(async (tx) => {
        const reactions = (tx as any).chatReaction;
        const existing = await reactions.findUnique({ where: { messageId_userId: { messageId, userId } } });
        previousReaction = existing?.reaction ?? null;
        nextReaction = previousReaction === reaction ? null : reaction;
        if (nextReaction) await reactions.upsert({ where: { messageId_userId: { messageId, userId } }, create: { messageId, userId, reaction: nextReaction }, update: { reaction: nextReaction } });
        else await reactions.deleteMany({ where: { messageId, userId } });
      const message = access.message;
      await enqueueRealtimeEventTx(tx, {
        sourceKey: `chat-reaction:${messageId}:${userId}:${crypto.randomUUID()}`, type: 'CHAT_REACTION_UPDATED', worldId: message.worldId,
      targetUserIds: message.channel === 'PRIVATE' ? [message.senderUserId, message.recipientUserId].filter(Boolean) : [],
      allianceId: message.allianceId,
      channel: message.channel === 'GLOBAL' ? `chat:GLOBAL:${message.worldId}` : message.channel === 'ALLIANCE' ? `chat:ALLIANCE:${message.allianceId}` : null,
        payload: { messageId, userId, reaction: nextReaction, previousReaction, chatChannel: message.channel, messageSenderUserId: message.senderUserId,
          ...(message.channel === 'PRIVATE' ? { senderUserId: message.senderUserId, recipientUserId: message.recipientUserId, conversationId: message.conversationId } : {}) },
      });
      }, { isolationLevel: 'Serializable' });
      break;
    } catch (error) {
      if ((error as any)?.code === 'P2034' && attempt < 2) continue;
      throw error;
    }
  }
  return { error: null, reaction: nextReaction, previousReaction };
}

export async function pinAllianceChatMessage(userId: string, messageId: string, pin: boolean, worldId?: string) {
  const access = await getChatAccess(userId, 'ALLIANCE', worldId);
  if (access.error) return access;
  const allianceId = access.membership!.allianceId;
  const message = await db.chatMessage.findFirst({ where: { id: messageId, channel: 'ALLIANCE', allianceId } });
  if (!message) return { error: 'Message unavailable' };
  const member = await db.allianceMember.findFirst({ where: { userId, worldId: access.worldId, allianceId }, select: { role: true } });
  if (!member || !['LEADER', 'OFFICER'].includes(member.role)) return { error: 'Insufficient alliance role' };
  if (pin) {
    await prisma.$transaction(async (tx) => {
      const pins = (tx as any).chatPinnedMessage;
      if (!await pins.findUnique({ where: { messageId } })) {
        if (await pins.count({ where: { allianceId } }) >= 3) throw new Error('PIN_LIMIT_REACHED');
        await pins.create({ data: { messageId, allianceId, createdByUserId: userId } });
      }
      await enqueueRealtimeEventTx(tx, { sourceKey: `chat-pin:${messageId}:${crypto.randomUUID()}`, type: 'CHAT_PIN_UPDATED', worldId: access.worldId, allianceId, channel: `chat:ALLIANCE:${allianceId}`, payload: { messageId, pinned: true } });
    }, { isolationLevel: 'Serializable' });
  } else {
    await prisma.$transaction(async (tx) => {
      await (tx as any).chatPinnedMessage.deleteMany({ where: { messageId, allianceId } });
      await enqueueRealtimeEventTx(tx, { sourceKey: `chat-pin:${messageId}:${crypto.randomUUID()}`, type: 'CHAT_PIN_UPDATED', worldId: access.worldId, allianceId, channel: `chat:ALLIANCE:${allianceId}`, payload: { messageId, pinned: false } });
    });
  }
  return { error: null, pinned: pin };
}

export async function reportChatMessage(userId: string, messageId: string, reason: string, details?: string) {
  const access = await resolveChatMessageAccess(userId, messageId);
  if (!access || access.message.senderUserId === userId || access.message.senderUserId === CHAT_SYSTEM_USER_ID) return { error: 'Message unavailable' };
  if (await db.chatReport.findFirst({ where: { messageId, reporterUserId: userId } })) return { error: 'Message already reported' };
  try {
    const report = await db.chatReport.create({ data: { messageId, reporterUserId: userId, targetUserId: access.message.senderUserId, worldId: access.message.worldId, reason, details: details?.trim().slice(0, 500) || null } });
    return { error: null, reportId: report.id };
  } catch (error) {
    if ((error as any)?.code === 'P2002') return { error: 'Message already reported' };
    throw error;
  }
}

export async function createAllianceChatActivity(input: { allianceId: string; type: string; message: string; sourceId: string }) {
  const alliance = await db.alliance.findUnique({ where: { id: input.allianceId }, select: { id: true, worldId: true } });
  if (!alliance) return null;
  const message = {
    id: crypto.randomUUID(), channel: 'ALLIANCE', senderUserId: CHAT_SYSTEM_USER_ID, senderName: 'Etheria', message: input.message.slice(0, 280),
    allianceId: alliance.id, worldId: alliance.worldId, recipientUserId: null, recipientName: null, conversationId: null, clientMessageId: null,
    messageKind: 'SYSTEM', sharedReference: { kind: 'ALLIANCE_ACTIVITY', activityType: input.type }, createdAt: new Date(),
  };
  await prisma.$transaction(async (tx) => {
    await (tx as any).chatMessage.create({ data: message });
    await enqueueRealtimeEventTx(tx, { sourceKey: `chat-activity:${input.sourceId}`, type: 'CHAT_MESSAGE_CREATED', worldId: alliance.worldId, allianceId: alliance.id, channel: `chat:ALLIANCE:${alliance.id}`, payload: { message, chatChannel: 'ALLIANCE' } });
  });
  return message;
}

export async function readSharedChatReport(input: { userId: string; grantId: string; worldId?: string }) {
  const worldId = await resolveUserWorldId(input.userId, input.worldId);
  if (!worldId) return null;
  const grant = await db.chatSharedReportGrant.findFirst({ where: { id: input.grantId, recipientUserId: input.userId, worldId, revokedAt: null } });
  if (!grant) return null;
  if (await isBlockedBy(input.userId, grant.ownerUserId) || await isBlockedBy(grant.ownerUserId, input.userId)) return null;
  const report = await db.gameReport.findFirst({ where: { id: grant.reportId, userId: grant.ownerUserId } });
  if (!report) return null;
  return { id: report.id, type: report.type, title: report.title ?? report.type, summary: report.summary, payload: report.payload, createdAt: report.createdAt };
}
