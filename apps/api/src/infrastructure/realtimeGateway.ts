import { createHash } from "node:crypto";
import type { IncomingMessage, Server } from "node:http";
import { WebSocket, WebSocketServer, type RawData } from "ws";
import { prisma } from "@etheria/database";
import { recordRealtimeConnection, recordRealtimeDispatch, recordRealtimeMessage } from "./perfMetrics.js";
import { acquireWorkerLease, releaseWorkerLease } from "./workerLease.js";
import { canSubscribeRealtimeChannel } from "./realtimeAuthorization.js";
import { getWorldConfig } from "../domain/worldConfig.js";
import { validateWorldMapViewport, viewportSectorRange } from "../domain/worldMapSpatial.js";

const MAX_MESSAGE_BYTES = 64 * 1024;
const MAX_CLIENT_BUFFER_BYTES = 512 * 1024;
const MAX_CONNECTIONS_PER_IP_PER_MINUTE = 40;
const MAX_CONNECTIONS_PER_USER = 5;
const MAX_SUBSCRIPTIONS_PER_CLIENT = 24;
const EVENT_RETENTION_MS = 7 * 24 * 60 * 60 * 1000;
const RETENTION_CLEANUP_INTERVAL_MS = 60 * 60 * 1000;
const REPLAY_LIMIT = 500;
const DISPATCH_INTERVAL_MS = 300;
const CHAT_SYSTEM_USER_ID = "00000000-0000-4000-8000-000000000000";

type RealtimeClient = {
  socket: WebSocket;
  userId: string;
  sessionId: string;
  cityIds: Set<string>;
  worldIds: Set<string>;
  allianceIds: Set<string>;
  channels: Set<string>;
  mapAreas: Map<string, Set<string>>;
  lastMessageWindowAt: number;
  messagesInWindow: number;
};

type OutboxRow = {
  id: bigint;
  type: string;
  worldId: string | null;
  cityId: string | null;
  targetUserIds: string[];
  allianceId: string | null;
  channel: string | null;
  regionKey: string | null;
  isPublic: boolean;
  payload: unknown;
  occurredAt: Date;
};

const clients = new Set<RealtimeClient>();
const connectionsByIp = new Map<string, { startedAt: number; count: number }>();
let gatewayStarted = false;
let leaseWarningLogged = false;

function sha256(value: string) {
  return createHash("sha256").update(value).digest("hex");
}

function parseJson(raw: RawData): any {
  const text = Buffer.isBuffer(raw) ? raw.toString("utf8") : Array.isArray(raw) ? Buffer.concat(raw).toString("utf8") : Buffer.from(raw as ArrayBuffer).toString("utf8");
  return JSON.parse(text);
}

function originAllowed(origin: string | undefined): boolean {
  // Native Godot clients do not send Origin. Browser clients always do and
  // must match an explicit allowlist before their single-use ticket is read.
  if (!origin) return true;
  const configured = (process.env.WEB_ORIGIN ?? "").split(",").map((item) => item.trim()).filter(Boolean);
  const allowed = new Set([
    "http://localhost:3000",
    "http://127.0.0.1:3000",
    "http://localhost:3001",
    "http://127.0.0.1:3001",
    "https://conquestofetheria.com",
    "https://www.conquestofetheria.com",
    ...configured,
  ]);
  return allowed.has(origin);
}

function send(socket: WebSocket, message: Record<string, unknown>): boolean {
  if (socket.readyState !== WebSocket.OPEN || socket.bufferedAmount > MAX_CLIENT_BUFFER_BYTES) return false;
  try {
    socket.send(JSON.stringify(message));
    return true;
  } catch {
    return false;
  }
}

function envelope(row: OutboxRow) {
  return {
    type: "EVENT",
    eventId: row.id.toString(),
    eventType: row.type,
    worldId: row.worldId,
    cityId: row.cityId,
    regionKey: row.regionKey,
    occurredAt: row.occurredAt.toISOString(),
    data: row.payload,
  };
}

function privateChatParticipants(row: OutboxRow): [string, string] | null {
  if (row.type !== 'CHAT_MESSAGE_CREATED' && row.type !== 'CHAT_REACTION_UPDATED') return null;
  const payload = row.payload as any;
  if (payload?.chatChannel !== 'PRIVATE') return null;
  const message = payload?.message;
  const senderUserId = String(message?.senderUserId ?? payload?.senderUserId ?? '');
  const recipientUserId = String(message?.recipientUserId ?? payload?.recipientUserId ?? '');
  return senderUserId && recipientUserId ? [senderUserId, recipientUserId] : null;
}

function privatePairKey(a: string, b: string): string {
  return a < b ? `${a}:${b}` : `${b}:${a}`;
}

function canReceive(client: RealtimeClient, row: OutboxRow): boolean {
  if (row.targetUserIds.includes(client.userId)) return true;
  if (row.cityId && client.cityIds.has(row.cityId)) return true;
  if (row.allianceId && client.allianceIds.has(row.allianceId)) return true;
  if (row.channel && client.channels.has(row.channel)) return true;
  if (row.regionKey) {
    if (!row.isPublic || !row.worldId || !client.worldIds.has(row.worldId)) return false;
    return client.mapAreas.get(row.worldId)?.has(row.regionKey) ?? false;
  }
  return Boolean(row.isPublic && row.worldId && client.worldIds.has(row.worldId));
}

function ipAllowed(ip: string) {
  const now = Date.now();
  const current = connectionsByIp.get(ip);
  if (!current || now - current.startedAt >= 60_000) {
    connectionsByIp.set(ip, { startedAt: now, count: 1 });
    return true;
  }
  if (current.count >= MAX_CONNECTIONS_PER_IP_PER_MINUTE) return false;
  current.count++;
  return true;
}

async function consumeTicket(ticket: string) {
  const now = new Date();
  const tokenHash = sha256(ticket);
  return prisma.$transaction(async (tx) => {
    const saved = await tx.realtimeTicket.findUnique({
      where: { tokenHash },
      include: { session: { select: { id: true, userId: true, expiresAt: true } } },
    });
    if (!saved || saved.consumedAt || saved.expiresAt <= now || saved.session.expiresAt <= now || saved.session.userId !== saved.userId) return null;
    const consumed = await tx.realtimeTicket.updateMany({
      where: { id: saved.id, consumedAt: null, expiresAt: { gt: now } },
      data: { consumedAt: now },
    });
    if (!consumed.count) return null;
    return { userId: saved.userId, sessionId: saved.sessionId, worldId: saved.worldId };
  });
}

async function authorizeClient(socket: WebSocket, ticket: string): Promise<RealtimeClient | null> {
  const ticketData = await consumeTicket(ticket);
  if (!ticketData) return null;
  const [cities, memberships] = await Promise.all([
    prisma.city.findMany({
      where: { userId: ticketData.userId, ...(ticketData.worldId ? { worldId: ticketData.worldId } : {}) },
      select: { id: true, worldId: true },
    }),
    prisma.allianceMember.findMany({
      where: { userId: ticketData.userId, ...(ticketData.worldId ? { worldId: ticketData.worldId } : {}) },
      select: { allianceId: true, worldId: true },
    }),
  ]);
  const worldIds = new Set(cities.map((city) => city.worldId));
  const client: RealtimeClient = {
    socket,
    userId: ticketData.userId,
    sessionId: ticketData.sessionId,
    cityIds: new Set(cities.map((city) => city.id)),
    worldIds,
    allianceIds: new Set(memberships.map((membership) => membership.allianceId)),
    channels: new Set<string>(),
    mapAreas: new Map(),
    lastMessageWindowAt: Date.now(),
    messagesInWindow: 0,
  };
  for (const worldId of worldIds) client.channels.add(`chat:GLOBAL:${worldId}`);
  for (const allianceId of client.allianceIds) client.channels.add(`chat:ALLIANCE:${allianceId}`);
  return client;
}

async function replay(client: RealtimeClient, cursorText: unknown): Promise<void> {
  // Alliance membership is mutable during a socket session. Refresh before replay so
  // a former member cannot recover alliance chat from an old cursor.
  const memberships = await prisma.allianceMember.findMany({
    where: { userId: client.userId, worldId: { in: [...client.worldIds] } },
    select: { allianceId: true },
  });
  client.allianceIds = new Set(memberships.map((membership) => membership.allianceId));
  for (const channel of [...client.channels]) if (channel.startsWith('chat:ALLIANCE:')) client.channels.delete(channel);
  for (const allianceId of client.allianceIds) client.channels.add(`chat:ALLIANCE:${allianceId}`);

  const filterBlockedChatRows = async (sourceRows: OutboxRow[]) => {
    const participantPairs = sourceRows.map((row) => privateChatParticipants(row)).filter((pair): pair is [string, string] => pair !== null);
    const counterpartIds = [...new Set(participantPairs
      .filter(([a, b]) => a === client.userId || b === client.userId)
      .map(([a, b]) => a === client.userId ? b : a))];
    const publicSenderIds = [...new Set(sourceRows.flatMap((row) => {
      if (row.type !== 'CHAT_MESSAGE_CREATED' && row.type !== 'CHAT_REACTION_UPDATED') return [];
      const payload = row.payload as any;
      if (payload?.chatChannel === 'PRIVATE') return [];
      const senderId = row.type === 'CHAT_MESSAGE_CREATED' ? payload?.message?.senderUserId : payload?.messageSenderUserId;
      return typeof senderId === 'string' && senderId !== CHAT_SYSTEM_USER_ID ? [senderId] : [];
    }))];
    const [blockedPairs, blockedPublicSenders] = await Promise.all([
      counterpartIds.length ? prisma.userBlock.findMany({
        where: { OR: [
          { blockerUserId: client.userId, blockedUserId: { in: counterpartIds } },
          { blockedUserId: client.userId, blockerUserId: { in: counterpartIds } },
        ] },
        select: { blockerUserId: true, blockedUserId: true },
      }) : [],
      publicSenderIds.length ? prisma.userBlock.findMany({ where: { blockerUserId: client.userId, blockedUserId: { in: publicSenderIds } }, select: { blockedUserId: true } }) : [],
    ]);
    const hiddenPairs = new Set(blockedPairs.map((row) => privatePairKey(row.blockerUserId, row.blockedUserId)));
    const hiddenPublicSenders = new Set(blockedPublicSenders.map((row) => row.blockedUserId));
    return sourceRows.filter((row) => {
      const pair = privateChatParticipants(row);
      if (pair) return !hiddenPairs.has(privatePairKey(pair[0], pair[1]));
      if (row.type !== 'CHAT_MESSAGE_CREATED' && row.type !== 'CHAT_REACTION_UPDATED') return true;
      const payload = row.payload as any;
      if (payload?.chatChannel === 'PRIVATE') return true;
      const senderId = row.type === 'CHAT_MESSAGE_CREATED' ? payload?.message?.senderUserId : payload?.messageSenderUserId;
      return typeof senderId !== 'string' || !hiddenPublicSenders.has(senderId);
    });
  };

  if (cursorText === undefined || cursorText === null || cursorText === "") {
    const cutoff = new Date(Date.now() - 2 * 60_000);
    const latest = await prisma.realtimeOutboxEvent.findFirst({ orderBy: { id: "desc" }, select: { id: true } });
    const rows = await prisma.realtimeOutboxEvent.findMany({
      where: {
        occurredAt: { gte: cutoff },
        OR: [
          { targetUserIds: { has: client.userId } },
          ...(client.cityIds.size ? [{ cityId: { in: [...client.cityIds] } }] : []),
          ...(client.worldIds.size ? [{ worldId: { in: [...client.worldIds] }, isPublic: true, regionKey: null }] : []),
          ...(client.allianceIds.size ? [{ allianceId: { in: [...client.allianceIds] } }] : []),
          ...(client.channels.size ? [{ channel: { in: [...client.channels] } }] : []),
        ],
      },
      orderBy: { id: "asc" },
      take: REPLAY_LIMIT + 1,
    });
    if (rows.length > REPLAY_LIMIT) {
      send(client.socket, { type: "SNAPSHOT_REQUIRED", reason: "initial_replay_too_large", latestEventId: latest?.id.toString() ?? "0" });
      return;
    }
    send(client.socket, { type: "AUTH_OK", latestEventId: latest?.id.toString() ?? "0", resumed: false, replay: rows.length > 0 });
    for (const row of await filterBlockedChatRows(rows) as OutboxRow[]) send(client.socket, envelope(row));
    send(client.socket, { type: "REPLAY_COMPLETE", latestEventId: latest?.id.toString() ?? "0" });
    return;
  }
  let cursor: bigint;
  try { cursor = BigInt(String(cursorText)); } catch {
    const latest = await prisma.realtimeOutboxEvent.findFirst({ orderBy: { id: "desc" }, select: { id: true } });
    send(client.socket, { type: "SNAPSHOT_REQUIRED", reason: "invalid_cursor", latestEventId: latest?.id.toString() ?? "0" });
    return;
  }
  if (cursor < 0n) {
    const latest = await prisma.realtimeOutboxEvent.findFirst({ orderBy: { id: "desc" }, select: { id: true } });
    send(client.socket, { type: "SNAPSHOT_REQUIRED", reason: "invalid_cursor", latestEventId: latest?.id.toString() ?? "0" });
    return;
  }
  const cutoff = new Date(Date.now() - EVENT_RETENTION_MS);
  const [earliest, latest] = await Promise.all([
    prisma.realtimeOutboxEvent.findFirst({ where: { occurredAt: { gte: cutoff } }, orderBy: { id: "asc" }, select: { id: true } }),
    prisma.realtimeOutboxEvent.findFirst({ orderBy: { id: "desc" }, select: { id: true } }),
  ]);
  if (latest && cursor > latest.id) {
    send(client.socket, { type: "SNAPSHOT_REQUIRED", reason: "cursor_ahead", latestEventId: latest.id.toString() });
    return;
  }
  if (cursor > 0n && earliest && cursor < earliest.id - 1n) {
    send(client.socket, { type: "SNAPSHOT_REQUIRED", reason: "cursor_expired", latestEventId: latest?.id.toString() ?? cursor.toString() });
    return;
  }
  const cityIds = [...client.cityIds];
  const worldIds = [...client.worldIds];
  const allianceIds = [...client.allianceIds];
  const channels = [...client.channels];
  const rows = await prisma.realtimeOutboxEvent.findMany({
    where: {
      id: { gt: cursor },
      occurredAt: { gte: cutoff },
      OR: [
        { targetUserIds: { has: client.userId } },
        ...(cityIds.length ? [{ cityId: { in: cityIds } }] : []),
        ...(worldIds.length ? [{ worldId: { in: worldIds }, isPublic: true, regionKey: null }] : []),
        ...(allianceIds.length ? [{ allianceId: { in: allianceIds } }] : []),
        ...(channels.length ? [{ channel: { in: channels } }] : []),
      ],
    },
    orderBy: { id: "asc" },
    take: REPLAY_LIMIT + 1,
  });
  if (rows.length > REPLAY_LIMIT) {
    send(client.socket, { type: "SNAPSHOT_REQUIRED", reason: "replay_too_large", latestEventId: latest?.id.toString() ?? cursor.toString() });
    return;
  }
  send(client.socket, { type: "AUTH_OK", latestEventId: latest?.id.toString() ?? cursor.toString(), resumed: true });
  for (const row of await filterBlockedChatRows(rows) as OutboxRow[]) send(client.socket, envelope(row));
  send(client.socket, { type: "REPLAY_COMPLETE", latestEventId: latest?.id.toString() ?? cursor.toString() });
}

async function subscribe(client: RealtimeClient, channel: string): Promise<boolean> {
  if (!channel || channel.length > 180 || client.channels.size >= MAX_SUBSCRIPTIONS_PER_CLIENT) return false;
  if (!canSubscribeRealtimeChannel(client, channel)) return false;
  client.channels.add(channel);
  return true;
}

async function subscribeMapArea(client: RealtimeClient, message: any): Promise<void> {
  const worldId = typeof message.worldId === "string" ? message.worldId : "";
  if (!worldId || !client.worldIds.has(worldId)) {
    send(client.socket, { type: "MAP_SUBSCRIPTION_DENIED", reason: "world_not_authorized", worldId });
    return;
  }
  const config = await getWorldConfig(worldId);
  const viewport = validateWorldMapViewport(message, config);
  if (!viewport) {
    send(client.socket, { type: "MAP_SUBSCRIPTION_DENIED", reason: "invalid_viewport", worldId });
    return;
  }
  const range = viewportSectorRange(viewport, config);
  const regionKeys: string[] = [];
  for (let y = range.minY; y <= range.maxY; y++) {
    for (let x = range.minX; x <= range.maxX; x++) regionKeys.push(`${x},${y}`);
  }
  if (regionKeys.length > 144) {
    send(client.socket, { type: "MAP_SUBSCRIPTION_DENIED", reason: "area_too_large", maxSectors: 144, worldId });
    return;
  }
  let cursor: bigint;
  try { cursor = BigInt(String(message.cursor ?? message.lastEventId ?? "0")); }
  catch {
    send(client.socket, { type: "MAP_SNAPSHOT_REQUIRED", reason: "invalid_cursor", worldId });
    return;
  }
  if (cursor < 0n) {
    send(client.socket, { type: "MAP_SNAPSHOT_REQUIRED", reason: "invalid_cursor", worldId });
    return;
  }
  client.mapAreas.set(worldId, new Set(regionKeys));
  const cutoff = new Date(Date.now() - EVENT_RETENTION_MS);
  const rows = await prisma.realtimeOutboxEvent.findMany({
    where: { worldId, isPublic: true, regionKey: { in: regionKeys }, id: { gt: cursor }, occurredAt: { gte: cutoff } },
    orderBy: { id: "asc" },
    take: REPLAY_LIMIT + 1,
  });
  if (rows.length > REPLAY_LIMIT) {
    client.mapAreas.delete(worldId);
    send(client.socket, { type: "MAP_SNAPSHOT_REQUIRED", reason: "map_replay_too_large", worldId });
    return;
  }
  for (const row of rows as OutboxRow[]) send(client.socket, envelope(row));
  const latest = await prisma.realtimeOutboxEvent.findFirst({ where: { worldId }, orderBy: { id: "desc" }, select: { id: true } });
  send(client.socket, {
    type: "MAP_SUBSCRIBED",
    worldId,
    sectorCount: regionKeys.length,
    cursor: latest?.id.toString() ?? String(cursor),
    serverTime: new Date().toISOString(),
  });
}

async function revalidateConnectedSessions(): Promise<void> {
  const connected = [...clients];
  if (!connected.length) return;
  try {
    const now = new Date();
    const sessions = await prisma.session.findMany({
      where: { id: { in: [...new Set(connected.map((client) => client.sessionId))] }, expiresAt: { gt: now } },
      select: { id: true, userId: true },
    });
    const valid = new Set(sessions.map((session) => `${session.id}:${session.userId}`));
    for (const client of connected) {
      if (!valid.has(`${client.sessionId}:${client.userId}`)) client.socket.close(4401, "session expired or revoked");
    }
  } catch (error) {
    // A temporary database outage must not kick every socket; REST remains
    // authoritative and the next scheduled check will close revoked sessions.
    console.warn("[realtime] session revalidation failed:", error instanceof Error ? error.message : String(error));
  }
}

function attachSocket(socket: WebSocket, request: IncomingMessage) {
  let client: RealtimeClient | null = null;
  let authenticated = false;
  const removeTrackedClient = () => {
    if (client && clients.delete(client)) recordRealtimeConnection(-1);
  };
  let authTimer: NodeJS.Timeout | null = setTimeout(() => socket.close(4401, "auth timeout"), 5_000);
  socket.on("message", async (raw, isBinary) => {
    const rawBytes = Buffer.isBuffer(raw)
      ? raw.length
      : Array.isArray(raw)
        ? raw.reduce((total, part) => total + part.length, 0)
        : (raw as ArrayBuffer).byteLength;
    if (isBinary || rawBytes > MAX_MESSAGE_BYTES) {
      socket.close(1009, "message too large");
      return;
    }
    if (!authenticated) {
      try {
        const message = parseJson(raw);
        if (message?.type !== "AUTH" || typeof message.ticket !== "string" || message.ticket.length > 256) {
          socket.close(4401, "invalid auth message");
          return;
        }
        client = await authorizeClient(socket, message.ticket);
        if (!client) {
          socket.close(4401, "invalid or expired ticket");
          return;
        }
        const count = [...clients].filter((item) => item.userId === client!.userId).length;
        if (count >= MAX_CONNECTIONS_PER_USER) {
          socket.close(4429, "connection limit");
          return;
        }
        authenticated = true;
        if (authTimer) clearTimeout(authTimer);
        authTimer = null;
        clients.add(client);
        recordRealtimeConnection(1);
        await replay(client, message.lastEventId);
      } catch (error) {
        console.warn("[realtime] authentication failed:", error instanceof Error ? error.message : String(error));
        socket.close(4401, "authentication failed");
      }
      return;
    }
    if (!client) return;
    const messageStartedAt = performance.now();
    const now = Date.now();
    if (now - client.lastMessageWindowAt >= 10_000) {
      client.lastMessageWindowAt = now;
      client.messagesInWindow = 0;
    }
    if (++client.messagesInWindow > 40) {
      socket.close(4429, "message rate limit");
      return;
    }
    let message: any;
    try { message = parseJson(raw); } catch {
      send(socket, { type: "PROTOCOL_ERROR", reason: "invalid_json" });
      recordRealtimeMessage(performance.now() - messageStartedAt, true);
      return;
    }
    if (message?.type === "PING") {
      send(socket, { type: "PONG", at: new Date().toISOString() });
    } else if (message?.type === "SUBSCRIBE_MAP") {
      try { await subscribeMapArea(client, message); }
      catch (error) {
        console.warn("[realtime] map subscription failed:", error instanceof Error ? error.message : String(error));
        send(socket, { type: "MAP_SUBSCRIPTION_DENIED", reason: "subscription_failed", worldId: message.worldId ?? null });
      }
    } else if (message?.type === "UNSUBSCRIBE_MAP" && typeof message.worldId === "string") {
      if (client.worldIds.has(message.worldId)) client.mapAreas.delete(message.worldId);
      send(socket, { type: "MAP_UNSUBSCRIBED", worldId: message.worldId });
    } else if (message?.type === "SUBSCRIBE" && typeof message.channel === "string") {
      const accepted = await subscribe(client, message.channel);
      send(socket, { type: accepted ? "SUBSCRIBED" : "SUBSCRIPTION_DENIED", channel: message.channel });
    } else if (message?.type === "UNSUBSCRIBE" && typeof message.channel === "string") {
      // Base user/city/world scopes stay active for authoritative notifications.
      if (!message.channel.startsWith("user:") && !message.channel.startsWith("city:") && !message.channel.startsWith("world:")) client.channels.delete(message.channel);
      send(socket, { type: "UNSUBSCRIBED", channel: message.channel });
    } else {
      send(socket, { type: "PROTOCOL_ERROR", reason: "unsupported_message" });
      recordRealtimeMessage(performance.now() - messageStartedAt, true);
      return;
    }
    recordRealtimeMessage(performance.now() - messageStartedAt);
  });
  socket.on("close", () => {
    if (authTimer) clearTimeout(authTimer);
    removeTrackedClient();
  });
  socket.on("error", () => {
    removeTrackedClient();
  });
  socket.on("pong", () => { (socket as any).isAlive = true; });
  void request;
}

async function dispatchPending() {
  const dispatchStartedAt = performance.now();
  const acquired = await acquireWorkerLease("realtime-outbox-dispatch", 15_000);
  if (!acquired) return;
  let processedEvents = 0;
  let deliveredEvents = 0;
  try {
    const now = new Date();
    const events = await prisma.realtimeOutboxEvent.findMany({
      where: { publishedAt: null, nextAttemptAt: { lte: now } },
      orderBy: { id: "asc" },
      take: 50,
    });
    for (const row of events as OutboxRow[]) {
      processedEvents += 1;
      try {
        const allianceChatEvent = Boolean(row.allianceId && row.worldId && row.channel?.startsWith('chat:ALLIANCE:') && row.type.startsWith('CHAT_'));
        const currentAllianceMembers = allianceChatEvent && row.allianceId && row.worldId
          ? new Set((await prisma.allianceMember.findMany({ where: { allianceId: row.allianceId, worldId: row.worldId }, select: { userId: true } })).map((membership) => membership.userId))
          : null;
        const privatePair = privateChatParticipants(row);
        const chatPayload = row.payload as any;
        const chatMessage = row.type === 'CHAT_MESSAGE_CREATED' ? chatPayload?.message as { senderUserId?: string } | undefined : undefined;
        const chatSenderId = chatMessage?.senderUserId ?? (row.type === 'CHAT_REACTION_UPDATED' ? String(chatPayload?.messageSenderUserId ?? '') : undefined);
        const connectedUserIds = [...clients].map((connected) => connected.userId);
        const blockedPrivateUsers = privatePair
          ? await prisma.userBlock.findMany({
            where: { OR: [
              { blockerUserId: privatePair[0], blockedUserId: privatePair[1] },
              { blockerUserId: privatePair[1], blockedUserId: privatePair[0] },
            ] },
            select: { blockerUserId: true, blockedUserId: true },
          })
          : [];
        const blockedChatRecipients = new Set<string>();
        if (blockedPrivateUsers.length && privatePair) {
          blockedChatRecipients.add(privatePair[0]);
          blockedChatRecipients.add(privatePair[1]);
        }
        const blockRows = !privatePair && chatSenderId && chatSenderId !== '00000000-0000-4000-8000-000000000000'
          ? await prisma.userBlock.findMany({
            where: {
              blockerUserId: { in: connectedUserIds }, blockedUserId: chatSenderId,
            },
            select: { blockerUserId: true },
          })
          : [];
        for (const block of blockRows) blockedChatRecipients.add(block.blockerUserId);
        for (const client of clients) {
          if (allianceChatEvent) {
            if (!currentAllianceMembers!.has(client.userId)) continue;
          } else if (!canReceive(client, row)) continue;
          if (blockedChatRecipients.has(client.userId)) continue;
          if (!send(client.socket, envelope(row))) {
            client.socket.close(1013, "client backpressure");
          } else {
            deliveredEvents += 1;
          }
        }
        await prisma.realtimeOutboxEvent.updateMany({
          where: { id: row.id, publishedAt: null },
          data: { publishedAt: new Date(), attempts: { increment: 1 }, lastError: null },
        });
      } catch (error) {
        const attempts = (row as any).attempts ?? 0;
        const delay = Math.min(60_000, 500 * 2 ** Math.min(attempts, 7));
        await prisma.realtimeOutboxEvent.updateMany({
          where: { id: row.id, publishedAt: null },
          data: { attempts: { increment: 1 }, nextAttemptAt: new Date(Date.now() + delay), lastError: String((error as any)?.message ?? error).slice(0, 500) },
        }).catch(() => undefined);
      }
    }
  } finally {
    recordRealtimeDispatch(performance.now() - dispatchStartedAt, processedEvents, deliveredEvents);
    await releaseWorkerLease("realtime-outbox-dispatch").catch(() => undefined);
  }
}

async function cleanupRealtimeRetention(): Promise<void> {
  const cutoff = new Date(Date.now() - EVENT_RETENTION_MS);
  const cleanup = await acquireWorkerLease("realtime-retention-cleanup", 60_000);
  if (!cleanup) return;
  try {
    const [events, tickets] = await Promise.all([
      prisma.realtimeOutboxEvent.deleteMany({ where: { occurredAt: { lt: cutoff }, publishedAt: { not: null } } }),
      prisma.realtimeTicket.deleteMany({ where: { expiresAt: { lt: cutoff } } }),
    ]);
    if (events.count || tickets.count) console.info(`[realtime] retention cleaned ${events.count} published events and ${tickets.count} expired tickets`);
  } finally {
    await releaseWorkerLease("realtime-retention-cleanup").catch(() => undefined);
  }
}

export function attachRealtimeGateway(server: Server): void {
  if (gatewayStarted) return;
  gatewayStarted = true;
  const sockets = new WebSocketServer({ noServer: true, maxPayload: MAX_MESSAGE_BYTES, perMessageDeflate: false, clientTracking: true });
  server.on("upgrade", (request, socket, head) => {
    const pathname = new URL(request.url ?? "/", "http://localhost").pathname;
    const ip = request.socket.remoteAddress ?? "unknown";
    if (pathname !== "/realtime" || !originAllowed(request.headers.origin) || !ipAllowed(ip)) {
      socket.write("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
      socket.destroy();
      return;
    }
    sockets.handleUpgrade(request, socket, head, (webSocket) => {
      sockets.emit("connection", webSocket, request);
    });
  });
  sockets.on("connection", attachSocket);
  const heartbeat = setInterval(() => {
    for (const socket of sockets.clients) {
      if ((socket as any).isAlive === false) {
        socket.terminate();
        continue;
      }
      (socket as any).isAlive = false;
      socket.ping();
    }
  }, 30_000);
  heartbeat.unref();
  const sessionValidation = setInterval(() => {
    void revalidateConnectedSessions();
  }, 60_000);
  sessionValidation.unref();
  const dispatch = setInterval(() => {
    void dispatchPending().catch((error) => {
      if (!leaseWarningLogged) {
        leaseWarningLogged = true;
        console.warn("[realtime] outbox dispatcher is unavailable until its database migration is applied:", String((error as any)?.message ?? error));
      }
    });
  }, DISPATCH_INTERVAL_MS);
  dispatch.unref();
  const retention = setInterval(() => {
    void cleanupRealtimeRetention().catch((error) => console.warn("[realtime] retention cleanup failed:", error instanceof Error ? error.message : String(error)));
  }, RETENTION_CLEANUP_INTERVAL_MS);
  retention.unref();
  server.on("close", () => {
    clearInterval(heartbeat);
    clearInterval(sessionValidation);
    clearInterval(dispatch);
    clearInterval(retention);
    for (const client of clients) client.socket.close(1001, "server shutdown");
    sockets.close();
  });
}
