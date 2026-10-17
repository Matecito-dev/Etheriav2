CREATE TABLE "world_map_designs" (
  "worldId" TEXT NOT NULL,
  "schemaVersion" INTEGER NOT NULL DEFAULT 1,
  "activeHash" TEXT NOT NULL,
  "data" JSONB NOT NULL,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "world_map_designs_pkey" PRIMARY KEY ("worldId"),
  CONSTRAINT "world_map_designs_worldId_fkey"
    FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE "world_map_design_backups" (
  "id" TEXT NOT NULL,
  "worldId" TEXT NOT NULL,
  "activeHash" TEXT NOT NULL,
  "previousConfig" JSONB NOT NULL,
  "previousData" JSONB NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "world_map_design_backups_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "world_map_design_backups_worldId_fkey"
    FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE INDEX "world_map_design_backups_worldId_createdAt_idx"
  ON "world_map_design_backups"("worldId", "createdAt");
