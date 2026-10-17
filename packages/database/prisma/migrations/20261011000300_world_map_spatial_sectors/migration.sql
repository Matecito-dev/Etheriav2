ALTER TABLE "cities"
  ADD COLUMN "sectorX" INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN "sectorY" INTEGER NOT NULL DEFAULT 0;

ALTER TABLE "barbarian_camps"
  ADD COLUMN "sectorX" INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN "sectorY" INTEGER NOT NULL DEFAULT 0;

-- Backfill the derived 64-cell sectors using each world's stored map config.
-- Position remains authoritative; missing legacy config falls back to the
-- established 80,000 x 80,000 / 1,200 x 1,200 world dimensions.
UPDATE "cities" AS c
SET "sectorX" = FLOOR(LEAST(cols - 1, GREATEST(0, FLOOR(((c."posX" + width / 2) / width) * (cols - 1)))) / 64)::INTEGER,
    "sectorY" = FLOOR(LEAST(rows - 1, GREATEST(0, FLOOR(((c."posY" + height / 2) / height) * (rows - 1)))) / 64)::INTEGER
FROM (
  SELECT id,
    COALESCE(NULLIF(config #>> '{map,width}', '')::DOUBLE PRECISION, 80000) AS width,
    COALESCE(NULLIF(config #>> '{map,height}', '')::DOUBLE PRECISION, 80000) AS height,
    COALESCE(NULLIF(config #>> '{map,terrainCols}', '')::INTEGER, 1200) AS cols,
    COALESCE(NULLIF(config #>> '{map,terrainRows}', '')::INTEGER, 1200) AS rows
  FROM "worlds"
) AS w
WHERE c."worldId" = w.id;

UPDATE "barbarian_camps" AS b
SET "sectorX" = FLOOR(LEAST(cols - 1, GREATEST(0, FLOOR(((b."posX" + width / 2) / width) * (cols - 1)))) / 64)::INTEGER,
    "sectorY" = FLOOR(LEAST(rows - 1, GREATEST(0, FLOOR(((b."posY" + height / 2) / height) * (rows - 1)))) / 64)::INTEGER
FROM (
  SELECT id,
    COALESCE(NULLIF(config #>> '{map,width}', '')::DOUBLE PRECISION, 80000) AS width,
    COALESCE(NULLIF(config #>> '{map,height}', '')::DOUBLE PRECISION, 80000) AS height,
    COALESCE(NULLIF(config #>> '{map,terrainCols}', '')::INTEGER, 1200) AS cols,
    COALESCE(NULLIF(config #>> '{map,terrainRows}', '')::INTEGER, 1200) AS rows
  FROM "worlds"
) AS w
WHERE b."worldId" = w.id;

CREATE INDEX "cities_worldId_sectorX_sectorY_idx" ON "cities"("worldId", "sectorX", "sectorY");
CREATE INDEX "barbarian_camps_worldId_status_sectorX_sectorY_idx" ON "barbarian_camps"("worldId", "status", "sectorX", "sectorY");

-- Keep sector keys derived from the authoritative world coordinates even for
-- legacy MatecitoDB writes, workers, and administrative repairs.
CREATE OR REPLACE FUNCTION set_world_map_entity_sector() RETURNS TRIGGER AS $$
DECLARE
  world_config JSONB;
  world_width DOUBLE PRECISION := 80000;
  world_height DOUBLE PRECISION := 80000;
  terrain_cols INTEGER := 1200;
  terrain_rows INTEGER := 1200;
  col INTEGER;
  row INTEGER;
BEGIN
  SELECT "config" INTO world_config FROM "worlds" WHERE "id" = NEW."worldId";
  IF world_config IS NOT NULL THEN
    world_width := COALESCE(NULLIF(world_config #>> '{map,width}', '')::DOUBLE PRECISION, world_width);
    world_height := COALESCE(NULLIF(world_config #>> '{map,height}', '')::DOUBLE PRECISION, world_height);
    terrain_cols := COALESCE(NULLIF(world_config #>> '{map,terrainCols}', '')::INTEGER, terrain_cols);
    terrain_rows := COALESCE(NULLIF(world_config #>> '{map,terrainRows}', '')::INTEGER, terrain_rows);
  END IF;
  IF world_width <= 0 OR world_height <= 0 OR terrain_cols < 2 OR terrain_rows < 2 THEN
    world_width := 80000; world_height := 80000; terrain_cols := 1200; terrain_rows := 1200;
  END IF;
  col := GREATEST(0, LEAST(terrain_cols - 1, FLOOR(((NEW."posX" + world_width / 2) / world_width) * (terrain_cols - 1))::INTEGER));
  row := GREATEST(0, LEAST(terrain_rows - 1, FLOOR(((NEW."posY" + world_height / 2) / world_height) * (terrain_rows - 1))::INTEGER));
  NEW."sectorX" := FLOOR(col / 64.0)::INTEGER;
  NEW."sectorY" := FLOOR(row / 64.0)::INTEGER;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER "cities_derive_world_map_sector"
BEFORE INSERT OR UPDATE OF "posX", "posY", "worldId" ON "cities"
FOR EACH ROW EXECUTE FUNCTION set_world_map_entity_sector();
CREATE TRIGGER "barbarian_camps_derive_world_map_sector"
BEFORE INSERT OR UPDATE OF "posX", "posY", "worldId" ON "barbarian_camps"
FOR EACH ROW EXECUTE FUNCTION set_world_map_entity_sector();
