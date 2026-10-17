-- Assign every legacy alliance to its leader's oldest city world. If that
-- cannot be resolved, use the oldest active world; never discard memberships.
ALTER TABLE "alliances" ADD COLUMN "worldId" TEXT;
ALTER TABLE "alliance_members" ADD COLUMN "worldId" TEXT;
ALTER TABLE "trade_caravans"
  ADD COLUMN IF NOT EXISTS "deliveredAt" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "resolvedAt" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "returnsAt" TIMESTAMP(3);
CREATE INDEX IF NOT EXISTS "trade_caravans_status_returnsAt_idx"
  ON "trade_caravans"("status", "returnsAt");
ALTER TABLE "barbarian_camps" ADD COLUMN IF NOT EXISTS "worldId" TEXT;

DO $$
DECLARE
  fallback_world_id TEXT;
BEGIN
  SELECT "id" INTO fallback_world_id FROM "worlds"
  WHERE "status" = 'ACTIVE' ORDER BY "createdAt" ASC LIMIT 1;
  IF EXISTS (SELECT 1 FROM "barbarian_camps" WHERE "worldId" IS NULL) AND fallback_world_id IS NULL THEN
    RAISE EXCEPTION 'Cannot migrate barbarian camps: no active world exists';
  END IF;
  UPDATE "barbarian_camps" SET "worldId" = fallback_world_id WHERE "worldId" IS NULL;
END $$;
ALTER TABLE "barbarian_camps" ALTER COLUMN "worldId" SET NOT NULL;
CREATE INDEX IF NOT EXISTS "barbarian_camps_worldId_status_idx" ON "barbarian_camps"("worldId", "status");
ALTER TABLE "barbarian_camps"
  ADD CONSTRAINT "barbarian_camps_worldId_fkey"
  FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;

DO $$
DECLARE
  fallback_world_id TEXT;
  unresolved_count INTEGER;
BEGIN
  SELECT "id" INTO fallback_world_id
  FROM "worlds"
  WHERE "status" = 'ACTIVE'
  ORDER BY "createdAt" ASC
  LIMIT 1;

  UPDATE "alliances" AS alliance
  SET "worldId" = COALESCE(
    (SELECT city."worldId" FROM "cities" AS city
     WHERE city."userId" = alliance."ownerUserId"
     ORDER BY city."createdAt" ASC LIMIT 1),
    fallback_world_id
  );

  SELECT COUNT(*) INTO unresolved_count FROM "alliances" WHERE "worldId" IS NULL;
  IF unresolved_count > 0 THEN
    RAISE EXCEPTION 'Cannot migrate alliances: no active world exists for % alliance(s) without a city-owning leader', unresolved_count;
  END IF;
END $$;

UPDATE "alliance_members" AS member
SET "worldId" = alliance."worldId"
FROM "alliances" AS alliance
WHERE alliance."id" = member."allianceId";

ALTER TABLE "alliances" ALTER COLUMN "worldId" SET NOT NULL;
ALTER TABLE "alliance_members" ALTER COLUMN "worldId" SET NOT NULL;

DROP INDEX IF EXISTS "alliances_tag_key";
CREATE UNIQUE INDEX "alliances_worldId_tag_key" ON "alliances"("worldId", "tag");
DROP INDEX IF EXISTS "alliance_members_userId_key";
CREATE UNIQUE INDEX "alliance_members_userId_worldId_key"
  ON "alliance_members"("userId", "worldId");
CREATE INDEX "alliance_members_worldId_allianceId_idx"
  ON "alliance_members"("worldId", "allianceId");
ALTER TABLE "alliances"
  ADD CONSTRAINT "alliances_worldId_fkey"
  FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "alliance_members"
  ADD CONSTRAINT "alliance_members_worldId_fkey"
  FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

CREATE TABLE "player_world_profiles" (
  "id" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "worldId" TEXT NOT NULL,
  "joinedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "initialShieldUntil" TIMESTAMP(3) NOT NULL,
  "shieldBrokenAt" TIMESTAMP(3),
  "pvpWins" INTEGER NOT NULL DEFAULT 0,
  "pvpLosses" INTEGER NOT NULL DEFAULT 0,
  "pvpUnitsKilled" INTEGER NOT NULL DEFAULT 0,
  "pvpUnitsLost" INTEGER NOT NULL DEFAULT 0,
  "defenseWins" INTEGER NOT NULL DEFAULT 0,
  "defenseLosses" INTEGER NOT NULL DEFAULT 0,
  "defenseUnitsKilled" INTEGER NOT NULL DEFAULT 0,
  "defenseUnitsLost" INTEGER NOT NULL DEFAULT 0,
  "caravansDelivered" INTEGER NOT NULL DEFAULT 0,
  "marketOffersAccepted" INTEGER NOT NULL DEFAULT 0,
  "resourcesSent" INTEGER NOT NULL DEFAULT 0,
  "resourcesReceived" INTEGER NOT NULL DEFAULT 0,
  "pveWins" INTEGER NOT NULL DEFAULT 0,
  "pveLosses" INTEGER NOT NULL DEFAULT 0,
  "pveCampWins" INTEGER NOT NULL DEFAULT 0,
  "pveBotWins" INTEGER NOT NULL DEFAULT 0,
  "pveUnitsKilled" INTEGER NOT NULL DEFAULT 0,
  "pveUnitsLost" INTEGER NOT NULL DEFAULT 0,
  "citiesFounded" INTEGER NOT NULL DEFAULT 0,
  "buildingLevelsGained" INTEGER NOT NULL DEFAULT 0,
  "technologiesCompleted" INTEGER NOT NULL DEFAULT 0,
  "botWins" INTEGER NOT NULL DEFAULT 0,
  "botLosses" INTEGER NOT NULL DEFAULT 0,
  "botUnitsKilled" INTEGER NOT NULL DEFAULT 0,
  "botUnitsLost" INTEGER NOT NULL DEFAULT 0,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "player_world_profiles_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "player_world_profiles_userId_worldId_key"
  ON "player_world_profiles"("userId", "worldId");
CREATE INDEX "player_world_profiles_worldId_pvpWins_idx" ON "player_world_profiles"("worldId", "pvpWins");
CREATE INDEX "player_world_profiles_worldId_defenseWins_idx" ON "player_world_profiles"("worldId", "defenseWins");
CREATE INDEX "player_world_profiles_worldId_caravansDelivered_idx" ON "player_world_profiles"("worldId", "caravansDelivered");
CREATE INDEX "player_world_profiles_worldId_pveCampWins_idx" ON "player_world_profiles"("worldId", "pveCampWins");
CREATE INDEX "player_world_profiles_worldId_buildingLevelsGained_idx" ON "player_world_profiles"("worldId", "buildingLevelsGained");
ALTER TABLE "player_world_profiles"
  ADD CONSTRAINT "player_world_profiles_userId_fkey"
  FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "player_world_profiles"
  ADD CONSTRAINT "player_world_profiles_worldId_fkey"
  FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE "player_world_events" (
  "id" TEXT NOT NULL,
  "sourceKey" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "worldId" TEXT NOT NULL,
  "type" TEXT NOT NULL,
  "deltas" JSONB NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "player_world_events_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "player_world_events_sourceKey_key" ON "player_world_events"("sourceKey");
CREATE INDEX "player_world_events_userId_worldId_type_createdAt_idx"
  ON "player_world_events"("userId", "worldId", "type", "createdAt");
ALTER TABLE "player_world_events"
  ADD CONSTRAINT "player_world_events_userId_worldId_fkey"
  FOREIGN KEY ("userId", "worldId") REFERENCES "player_world_profiles"("userId", "worldId") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "player_world_events"
  ADD CONSTRAINT "player_world_events_userId_fkey"
  FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "player_world_events"
  ADD CONSTRAINT "player_world_events_worldId_fkey"
  FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- Seed legacy players with zeroed competitive statistics. Their protection
-- begins from their oldest city date, so established accounts are not reset.
INSERT INTO "player_world_profiles" (
  "id", "userId", "worldId", "joinedAt", "initialShieldUntil", "createdAt", "updatedAt"
)
SELECT
  'pwp_' || md5(city."userId" || ':' || city."worldId"),
  city."userId",
  city."worldId",
  MIN(city."createdAt"),
  MIN(city."createdAt") + INTERVAL '7 days',
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM "cities" AS city
GROUP BY city."userId", city."worldId"
ON CONFLICT ("userId", "worldId") DO NOTHING;

-- A rally aimed at a barbarian camp has no target city. Older schema versions
-- accidentally required one, which made those rallies impossible to persist.
ALTER TABLE "rally_attacks" ALTER COLUMN "targetCityId" DROP NOT NULL;

-- Keeps the legacy conquest progress update in the same transaction as its
-- completed battle, so a worker crash cannot lose the 24-hour recovery shield.
ALTER TABLE "battles"
  ADD COLUMN "conquestProcessed" BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN "rallyId" TEXT;
CREATE INDEX "battles_rallyId_idx" ON "battles"("rallyId");
