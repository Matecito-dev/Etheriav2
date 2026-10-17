ALTER TYPE "BarbarianCampStatusType" ADD VALUE IF NOT EXISTS 'ARCHIVED';

ALTER TABLE "barbarian_camps"
  ADD COLUMN IF NOT EXISTS "archivedAt" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "archiveReason" TEXT;

CREATE TABLE IF NOT EXISTS "world_visual_terrain" (
  "worldId" TEXT NOT NULL,
  "revision" INTEGER NOT NULL,
  "version" TEXT NOT NULL,
  "baseTerrainVersion" TEXT NOT NULL,
  "contentHash" TEXT NOT NULL,
  "storageKey" TEXT NOT NULL,
  "cols" INTEGER NOT NULL,
  "rows" INTEGER NOT NULL,
  "width" INTEGER NOT NULL,
  "height" INTEGER NOT NULL,
  "seed" TEXT NOT NULL,
  "generatorVersion" TEXT NOT NULL,
  "parameters" JSONB NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "world_visual_terrain_pkey" PRIMARY KEY ("worldId"),
  CONSTRAINT "world_visual_terrain_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS "world_visual_terrain_version_key" ON "world_visual_terrain"("version");
CREATE INDEX IF NOT EXISTS "world_visual_terrain_worldId_revision_idx" ON "world_visual_terrain"("worldId", "revision");

CREATE TABLE IF NOT EXISTS "world_visual_terrain_backups" (
  "id" TEXT NOT NULL,
  "worldId" TEXT NOT NULL,
  "revision" INTEGER NOT NULL,
  "version" TEXT NOT NULL,
  "baseTerrainVersion" TEXT NOT NULL,
  "contentHash" TEXT NOT NULL,
  "storageKey" TEXT NOT NULL,
  "cols" INTEGER NOT NULL,
  "rows" INTEGER NOT NULL,
  "width" INTEGER NOT NULL,
  "height" INTEGER NOT NULL,
  "seed" TEXT NOT NULL,
  "generatorVersion" TEXT NOT NULL,
  "parameters" JSONB NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "world_visual_terrain_backups_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "world_visual_terrain_backups_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS "world_visual_terrain_backups_worldId_revision_key" ON "world_visual_terrain_backups"("worldId", "revision");
CREATE INDEX IF NOT EXISTS "world_visual_terrain_backups_worldId_createdAt_idx" ON "world_visual_terrain_backups"("worldId", "createdAt");
