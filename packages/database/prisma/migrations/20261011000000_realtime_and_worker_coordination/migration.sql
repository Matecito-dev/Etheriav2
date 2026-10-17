CREATE TABLE "realtime_tickets" (
  "id" TEXT NOT NULL,
  "tokenHash" TEXT NOT NULL,
  "sessionId" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "worldId" TEXT,
  "cityId" TEXT,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "consumedAt" TIMESTAMP(3),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "realtime_tickets_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "realtime_tickets_tokenHash_key" ON "realtime_tickets"("tokenHash");
CREATE INDEX "realtime_tickets_expiresAt_consumedAt_idx" ON "realtime_tickets"("expiresAt", "consumedAt");
CREATE INDEX "realtime_tickets_userId_createdAt_idx" ON "realtime_tickets"("userId", "createdAt");
ALTER TABLE "realtime_tickets" ADD CONSTRAINT "realtime_tickets_sessionId_fkey"
  FOREIGN KEY ("sessionId") REFERENCES "sessions"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "realtime_tickets" ADD CONSTRAINT "realtime_tickets_userId_fkey"
  FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE "realtime_outbox_events" (
  "id" BIGSERIAL NOT NULL,
  "sourceKey" TEXT NOT NULL,
  "type" TEXT NOT NULL,
  "worldId" TEXT,
  "cityId" TEXT,
  "targetUserIds" TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
  "allianceId" TEXT,
  "channel" TEXT,
  "regionKey" TEXT,
  "payload" JSONB NOT NULL,
  "isPublic" BOOLEAN NOT NULL DEFAULT false,
  "occurredAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "publishedAt" TIMESTAMP(3),
  "attempts" INTEGER NOT NULL DEFAULT 0,
  "nextAttemptAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "lastError" TEXT,
  CONSTRAINT "realtime_outbox_events_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "realtime_outbox_events_sourceKey_key" ON "realtime_outbox_events"("sourceKey");
CREATE INDEX "realtime_outbox_events_publishedAt_nextAttemptAt_id_idx" ON "realtime_outbox_events"("publishedAt", "nextAttemptAt", "id");
CREATE INDEX "realtime_outbox_events_targetUserIds_idx" ON "realtime_outbox_events" USING GIN ("targetUserIds");
CREATE INDEX "realtime_outbox_events_worldId_id_idx" ON "realtime_outbox_events"("worldId", "id");
CREATE INDEX "realtime_outbox_events_cityId_id_idx" ON "realtime_outbox_events"("cityId", "id");
CREATE INDEX "realtime_outbox_events_allianceId_id_idx" ON "realtime_outbox_events"("allianceId", "id");
CREATE INDEX "realtime_outbox_events_channel_id_idx" ON "realtime_outbox_events"("channel", "id");
CREATE INDEX "realtime_outbox_events_regionKey_id_idx" ON "realtime_outbox_events"("regionKey", "id");

CREATE TABLE "game_worker_leases" (
  "name" TEXT NOT NULL,
  "ownerId" TEXT NOT NULL,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "game_worker_leases_pkey" PRIMARY KEY ("name")
);
CREATE INDEX "game_worker_leases_expiresAt_idx" ON "game_worker_leases"("expiresAt");

CREATE TABLE "chat_read_cursors" (
  "id" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "worldId" TEXT NOT NULL,
  "channel" "ChatChannel" NOT NULL,
  "lastReadAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "chat_read_cursors_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "chat_read_cursors_userId_worldId_channel_key" ON "chat_read_cursors"("userId", "worldId", "channel");
CREATE INDEX "chat_read_cursors_worldId_channel_lastReadAt_idx" ON "chat_read_cursors"("worldId", "channel", "lastReadAt");
ALTER TABLE "chat_read_cursors" ADD CONSTRAINT "chat_read_cursors_userId_fkey"
  FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "chat_read_cursors" ADD CONSTRAINT "chat_read_cursors_worldId_fkey"
  FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;
