CREATE TYPE "WorldRoadTrafficKind" AS ENUM ('TRADE', 'MILITARY');

CREATE TABLE "world_road_traffic_events" (
    "id" TEXT NOT NULL,
    "worldId" TEXT NOT NULL,
    "sourceKey" TEXT NOT NULL,
    "kind" "WorldRoadTrafficKind" NOT NULL,
    "path" JSONB,
    "weight" DOUBLE PRECISION NOT NULL DEFAULT 1,
    "releaseAt" TIMESTAMP(3) NOT NULL,
    "processedAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "world_road_traffic_events_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "world_road_traffic_segments" (
    "worldId" TEXT NOT NULL,
    "cellX" INTEGER NOT NULL,
    "cellY" INTEGER NOT NULL,
    "kind" "WorldRoadTrafficKind" NOT NULL,
    "intensity" DOUBLE PRECISION NOT NULL DEFAULT 0,
    "recoveryFactor" DOUBLE PRECISION NOT NULL DEFAULT 1,
    "halfLifeDays" DOUBLE PRECISION NOT NULL DEFAULT 30,
    "lastActivityAt" TIMESTAMP(3) NOT NULL,
    "updatedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "world_road_traffic_segments_pkey" PRIMARY KEY ("worldId", "cellX", "cellY", "kind")
);

CREATE UNIQUE INDEX "world_road_traffic_events_worldId_sourceKey_key"
    ON "world_road_traffic_events"("worldId", "sourceKey");
CREATE INDEX "world_road_traffic_events_releaseAt_processedAt_idx"
    ON "world_road_traffic_events"("releaseAt", "processedAt");
CREATE INDEX "world_road_traffic_events_worldId_releaseAt_processedAt_idx"
    ON "world_road_traffic_events"("worldId", "releaseAt", "processedAt");
CREATE INDEX "world_road_traffic_segments_worldId_cellX_cellY_idx"
    ON "world_road_traffic_segments"("worldId", "cellX", "cellY");

ALTER TABLE "world_road_traffic_events"
    ADD CONSTRAINT "world_road_traffic_events_worldId_fkey"
    FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "world_road_traffic_segments"
    ADD CONSTRAINT "world_road_traffic_segments_worldId_fkey"
    FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;
