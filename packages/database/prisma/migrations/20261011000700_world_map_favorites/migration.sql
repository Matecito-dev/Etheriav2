CREATE TABLE "world_map_favorites" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "worldId" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "targetId" TEXT,
    "x" DOUBLE PRECISION NOT NULL,
    "y" DOUBLE PRECISION NOT NULL,
    "label" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "world_map_favorites_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "world_map_favorites_userId_worldId_key_key"
    ON "world_map_favorites"("userId", "worldId", "key");
CREATE INDEX "world_map_favorites_userId_worldId_createdAt_idx"
    ON "world_map_favorites"("userId", "worldId", "createdAt");

ALTER TABLE "world_map_favorites"
    ADD CONSTRAINT "world_map_favorites_userId_fkey"
    FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "world_map_favorites"
    ADD CONSTRAINT "world_map_favorites_worldId_fkey"
    FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE;
