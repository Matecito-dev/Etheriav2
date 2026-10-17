ALTER TABLE "chat_messages"
    ADD COLUMN "conversationId" TEXT,
    ADD COLUMN "clientMessageId" TEXT,
    ADD COLUMN "messageKind" TEXT NOT NULL DEFAULT 'TEXT',
    ADD COLUMN "sharedReference" JSONB;

ALTER TABLE "chat_read_cursors"
    ADD COLUMN "lastReadMessageId" TEXT;

CREATE TABLE "chat_conversations" (
    "id" TEXT NOT NULL,
    "worldId" TEXT NOT NULL,
    "participantAUserId" TEXT NOT NULL,
    "participantBUserId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "chat_conversations_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "chat_conversations_participant_order_check" CHECK ("participantAUserId" < "participantBUserId")
);

CREATE TABLE "chat_conversation_read_cursors" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "worldId" TEXT NOT NULL,
    "conversationId" TEXT NOT NULL,
    "lastReadAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "lastReadMessageId" TEXT,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "chat_conversation_read_cursors_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "chat_reactions" (
    "id" TEXT NOT NULL,
    "messageId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "reaction" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "chat_reactions_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "chat_reactions_value_check" CHECK ("reaction" IN ('👍', '❤️', '⚔️', '🛡️'))
);

CREATE TABLE "chat_pinned_messages" (
    "id" TEXT NOT NULL,
    "messageId" TEXT NOT NULL,
    "allianceId" TEXT NOT NULL,
    "createdByUserId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "chat_pinned_messages_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "chat_reports" (
    "id" TEXT NOT NULL,
    "messageId" TEXT NOT NULL,
    "reporterUserId" TEXT NOT NULL,
    "targetUserId" TEXT,
    "worldId" TEXT NOT NULL,
    "reason" TEXT NOT NULL,
    "details" TEXT,
    "status" TEXT NOT NULL DEFAULT 'PENDING',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "reviewedAt" TIMESTAMP(3),
    "reviewedBy" TEXT,
    "resolution" TEXT,
    CONSTRAINT "chat_reports_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "chat_reports_reason_check" CHECK ("reason" IN ('SPAM', 'HARASSMENT', 'HATE', 'EXPLOIT', 'OTHER')),
    CONSTRAINT "chat_reports_status_check" CHECK ("status" IN ('PENDING', 'REVIEWED', 'DISMISSED'))
);

CREATE TABLE "chat_shared_report_grants" (
    "id" TEXT NOT NULL,
    "reportId" TEXT NOT NULL,
    "ownerUserId" TEXT NOT NULL,
    "recipientUserId" TEXT NOT NULL,
    "worldId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "revokedAt" TIMESTAMP(3),
    CONSTRAINT "chat_shared_report_grants_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "chat_messages_senderUserId_clientMessageId_key"
    ON "chat_messages"("senderUserId", "clientMessageId");
CREATE INDEX "chat_messages_conversationId_createdAt_id_idx"
    ON "chat_messages"("conversationId", "createdAt", "id");
CREATE UNIQUE INDEX "chat_conversations_worldId_participantAUserId_participantBUserId_key"
    ON "chat_conversations"("worldId", "participantAUserId", "participantBUserId");
CREATE INDEX "chat_conversations_participantAUserId_worldId_updatedAt_idx"
    ON "chat_conversations"("participantAUserId", "worldId", "updatedAt");
CREATE INDEX "chat_conversations_participantBUserId_worldId_updatedAt_idx"
    ON "chat_conversations"("participantBUserId", "worldId", "updatedAt");
CREATE UNIQUE INDEX "chat_conversation_read_cursors_userId_conversationId_key"
    ON "chat_conversation_read_cursors"("userId", "conversationId");
CREATE INDEX "chat_conversation_read_cursors_userId_worldId_lastReadAt_idx"
    ON "chat_conversation_read_cursors"("userId", "worldId", "lastReadAt");
CREATE UNIQUE INDEX "chat_reactions_messageId_userId_key"
    ON "chat_reactions"("messageId", "userId");
CREATE INDEX "chat_reactions_messageId_reaction_idx"
    ON "chat_reactions"("messageId", "reaction");
CREATE UNIQUE INDEX "chat_pinned_messages_messageId_key"
    ON "chat_pinned_messages"("messageId");
CREATE INDEX "chat_pinned_messages_allianceId_createdAt_idx"
    ON "chat_pinned_messages"("allianceId", "createdAt");
CREATE INDEX "chat_reports_status_createdAt_idx"
    ON "chat_reports"("status", "createdAt");
CREATE INDEX "chat_reports_reporterUserId_createdAt_idx"
    ON "chat_reports"("reporterUserId", "createdAt");
CREATE UNIQUE INDEX "chat_reports_messageId_reporterUserId_key"
    ON "chat_reports"("messageId", "reporterUserId");
CREATE UNIQUE INDEX "chat_shared_report_grants_reportId_ownerUserId_recipientUserId_key"
    ON "chat_shared_report_grants"("reportId", "ownerUserId", "recipientUserId");
CREATE INDEX "chat_shared_report_grants_recipientUserId_worldId_createdAt_idx"
    ON "chat_shared_report_grants"("recipientUserId", "worldId", "createdAt");

ALTER TABLE "chat_conversations"
    ADD CONSTRAINT "chat_conversations_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_conversations_participantAUserId_fkey" FOREIGN KEY ("participantAUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_conversations_participantBUserId_fkey" FOREIGN KEY ("participantBUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "chat_messages"
    ADD CONSTRAINT "chat_messages_conversationId_fkey" FOREIGN KEY ("conversationId") REFERENCES "chat_conversations"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "chat_conversation_read_cursors"
    ADD CONSTRAINT "chat_conversation_read_cursors_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_conversation_read_cursors_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_conversation_read_cursors_conversationId_fkey" FOREIGN KEY ("conversationId") REFERENCES "chat_conversations"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "chat_reactions"
    ADD CONSTRAINT "chat_reactions_messageId_fkey" FOREIGN KEY ("messageId") REFERENCES "chat_messages"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_reactions_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "chat_pinned_messages"
    ADD CONSTRAINT "chat_pinned_messages_messageId_fkey" FOREIGN KEY ("messageId") REFERENCES "chat_messages"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_pinned_messages_allianceId_fkey" FOREIGN KEY ("allianceId") REFERENCES "alliances"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_pinned_messages_createdByUserId_fkey" FOREIGN KEY ("createdByUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "chat_reports"
    ADD CONSTRAINT "chat_reports_messageId_fkey" FOREIGN KEY ("messageId") REFERENCES "chat_messages"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_reports_reporterUserId_fkey" FOREIGN KEY ("reporterUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_reports_targetUserId_fkey" FOREIGN KEY ("targetUserId") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_reports_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "chat_shared_report_grants"
    ADD CONSTRAINT "chat_shared_report_grants_ownerUserId_fkey" FOREIGN KEY ("ownerUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_shared_report_grants_recipientUserId_fkey" FOREIGN KEY ("recipientUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    ADD CONSTRAINT "chat_shared_report_grants_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;

WITH private_pairs AS (
    SELECT DISTINCT "worldId",
        LEAST("senderUserId", "recipientUserId") AS "participantAUserId",
        GREATEST("senderUserId", "recipientUserId") AS "participantBUserId"
    FROM "chat_messages"
    WHERE "channel" = 'PRIVATE' AND "worldId" IS NOT NULL AND "recipientUserId" IS NOT NULL
)
INSERT INTO "chat_conversations" ("id", "worldId", "participantAUserId", "participantBUserId", "createdAt", "updatedAt")
SELECT 'dm_' || md5("worldId" || '|' || "participantAUserId" || '|' || "participantBUserId"),
    "worldId", "participantAUserId", "participantBUserId", CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM private_pairs
ON CONFLICT ("worldId", "participantAUserId", "participantBUserId") DO NOTHING;

UPDATE "chat_messages" AS message
SET "conversationId" = conversation."id"
FROM "chat_conversations" AS conversation
WHERE message."channel" = 'PRIVATE'
  AND message."worldId" = conversation."worldId"
  AND LEAST(message."senderUserId", message."recipientUserId") = conversation."participantAUserId"
  AND GREATEST(message."senderUserId", message."recipientUserId") = conversation."participantBUserId";

INSERT INTO "chat_conversation_read_cursors" ("id", "userId", "worldId", "conversationId", "lastReadAt", "lastReadMessageId", "updatedAt")
SELECT 'dmrc_' || md5(cursor."userId" || '|' || conversation."id"), cursor."userId", cursor."worldId", conversation."id", cursor."lastReadAt",
    (SELECT message."id" FROM "chat_messages" AS message
     WHERE message."conversationId" = conversation."id" AND message."createdAt" <= cursor."lastReadAt"
       AND (message."senderUserId" = cursor."userId" OR message."recipientUserId" = cursor."userId")
     ORDER BY message."createdAt" DESC, message."id" DESC LIMIT 1), CURRENT_TIMESTAMP
FROM "chat_read_cursors" AS cursor
JOIN "chat_conversations" AS conversation
  ON conversation."worldId" = cursor."worldId"
 AND cursor."channel" = 'PRIVATE'
 AND cursor."userId" IN (conversation."participantAUserId", conversation."participantBUserId")
ON CONFLICT ("userId", "conversationId") DO NOTHING;
