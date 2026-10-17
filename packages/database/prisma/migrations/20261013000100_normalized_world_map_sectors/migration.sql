-- Spatial sectors must use the same normalized terrain grid as
-- worldConfigData.normalizeTerrainGrid (1200 x 1200 maximum).
-- Position remains authoritative; this only repairs derived index values.
WITH raw_world_grid AS (
  SELECT
    w.id,
    COALESCE(NULLIF(w.config #>> '{map,width}', '')::DOUBLE PRECISION, 80000) AS width,
    COALESCE(NULLIF(w.config #>> '{map,height}', '')::DOUBLE PRECISION, 80000) AS height,
    GREATEST(64, LEAST(100000, COALESCE(NULLIF(w.config #>> '{map,terrainCols}', '')::INTEGER, 1200))) AS input_cols,
    GREATEST(64, LEAST(100000, COALESCE(NULLIF(w.config #>> '{map,terrainRows}', '')::INTEGER, 1200))) AS input_rows
  FROM "worlds" AS w
), world_grid AS (
  SELECT
    id,
    width,
    height,
    GREATEST(64, FLOOR(input_cols * scale)::INTEGER) AS cols,
    GREATEST(64, FLOOR(input_rows * scale)::INTEGER) AS rows
  FROM raw_world_grid
  CROSS JOIN LATERAL (
    SELECT LEAST(
      1.0::DOUBLE PRECISION,
      1200.0::DOUBLE PRECISION / GREATEST(input_cols, input_rows),
      SQRT(1440000.0::DOUBLE PRECISION / (input_cols::DOUBLE PRECISION * input_rows::DOUBLE PRECISION))
    ) AS scale
  ) AS normalized
)
UPDATE "cities" AS c
SET "sectorX" = FLOOR(LEAST(w.cols - 1, GREATEST(0, FLOOR(((c."posX" + w.width / 2) / w.width) * (w.cols - 1)))) / 64)::INTEGER,
    "sectorY" = FLOOR(LEAST(w.rows - 1, GREATEST(0, FLOOR(((c."posY" + w.height / 2) / w.height) * (w.rows - 1)))) / 64)::INTEGER
FROM world_grid AS w
WHERE c."worldId" = w.id;

WITH raw_world_grid AS (
  SELECT
    w.id,
    COALESCE(NULLIF(w.config #>> '{map,width}', '')::DOUBLE PRECISION, 80000) AS width,
    COALESCE(NULLIF(w.config #>> '{map,height}', '')::DOUBLE PRECISION, 80000) AS height,
    GREATEST(64, LEAST(100000, COALESCE(NULLIF(w.config #>> '{map,terrainCols}', '')::INTEGER, 1200))) AS input_cols,
    GREATEST(64, LEAST(100000, COALESCE(NULLIF(w.config #>> '{map,terrainRows}', '')::INTEGER, 1200))) AS input_rows
  FROM "worlds" AS w
), world_grid AS (
  SELECT
    id,
    width,
    height,
    GREATEST(64, FLOOR(input_cols * scale)::INTEGER) AS cols,
    GREATEST(64, FLOOR(input_rows * scale)::INTEGER) AS rows
  FROM raw_world_grid
  CROSS JOIN LATERAL (
    SELECT LEAST(
      1.0::DOUBLE PRECISION,
      1200.0::DOUBLE PRECISION / GREATEST(input_cols, input_rows),
      SQRT(1440000.0::DOUBLE PRECISION / (input_cols::DOUBLE PRECISION * input_rows::DOUBLE PRECISION))
    ) AS scale
  ) AS normalized
)
UPDATE "barbarian_camps" AS b
SET "sectorX" = FLOOR(LEAST(w.cols - 1, GREATEST(0, FLOOR(((b."posX" + w.width / 2) / w.width) * (w.cols - 1)))) / 64)::INTEGER,
    "sectorY" = FLOOR(LEAST(w.rows - 1, GREATEST(0, FLOOR(((b."posY" + w.height / 2) / w.height) * (w.rows - 1)))) / 64)::INTEGER
FROM world_grid AS w
WHERE b."worldId" = w.id;

-- Keep future inserts and coordinate updates on the exact runtime grid too.
CREATE OR REPLACE FUNCTION set_world_map_entity_sector() RETURNS TRIGGER AS $$
DECLARE
  world_config JSONB;
  world_width DOUBLE PRECISION := 80000;
  world_height DOUBLE PRECISION := 80000;
  input_cols INTEGER := 1200;
  input_rows INTEGER := 1200;
  terrain_cols INTEGER;
  terrain_rows INTEGER;
  terrain_scale DOUBLE PRECISION;
  col INTEGER;
  row INTEGER;
BEGIN
  SELECT "config" INTO world_config FROM "worlds" WHERE "id" = NEW."worldId";
  IF world_config IS NOT NULL THEN
    world_width := COALESCE(NULLIF(world_config #>> '{map,width}', '')::DOUBLE PRECISION, world_width);
    world_height := COALESCE(NULLIF(world_config #>> '{map,height}', '')::DOUBLE PRECISION, world_height);
    input_cols := COALESCE(NULLIF(world_config #>> '{map,terrainCols}', '')::INTEGER, input_cols);
    input_rows := COALESCE(NULLIF(world_config #>> '{map,terrainRows}', '')::INTEGER, input_rows);
  END IF;

  input_cols := GREATEST(64, LEAST(100000, input_cols));
  input_rows := GREATEST(64, LEAST(100000, input_rows));
  terrain_scale := LEAST(
    1.0::DOUBLE PRECISION,
    1200.0::DOUBLE PRECISION / GREATEST(input_cols, input_rows),
    SQRT(1440000.0::DOUBLE PRECISION / (input_cols::DOUBLE PRECISION * input_rows::DOUBLE PRECISION))
  );
  terrain_cols := GREATEST(64, FLOOR(input_cols * terrain_scale)::INTEGER);
  terrain_rows := GREATEST(64, FLOOR(input_rows * terrain_scale)::INTEGER);

  IF world_width <= 0 OR world_height <= 0 THEN
    world_width := 80000;
    world_height := 80000;
  END IF;
  col := GREATEST(0, LEAST(terrain_cols - 1, FLOOR(((NEW."posX" + world_width / 2) / world_width) * (terrain_cols - 1))::INTEGER));
  row := GREATEST(0, LEAST(terrain_rows - 1, FLOOR(((NEW."posY" + world_height / 2) / world_height) * (terrain_rows - 1))::INTEGER));
  NEW."sectorX" := FLOOR(col / 64.0)::INTEGER;
  NEW."sectorY" := FLOOR(row / 64.0)::INTEGER;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
