CREATE TABLE "world_map_movement_projections" (
  "id" TEXT NOT NULL,
  "worldId" TEXT NOT NULL,
  "sourceType" TEXT NOT NULL,
  "sourceId" TEXT NOT NULL,
  "movementType" TEXT NOT NULL,
  "status" TEXT NOT NULL,
  "fromX" DOUBLE PRECISION NOT NULL,
  "fromY" DOUBLE PRECISION NOT NULL,
  "toX" DOUBLE PRECISION NOT NULL,
  "toY" DOUBLE PRECISION NOT NULL,
  "minX" DOUBLE PRECISION NOT NULL,
  "minY" DOUBLE PRECISION NOT NULL,
  "maxX" DOUBLE PRECISION NOT NULL,
  "maxY" DOUBLE PRECISION NOT NULL,
  "path" JSONB NOT NULL,
  "startedAt" TIMESTAMP(3) NOT NULL,
  "arrivesAt" TIMESTAMP(3) NOT NULL,
  "resolvedAt" TIMESTAMP(3),
  "returnsAt" TIMESTAMP(3),
  CONSTRAINT "world_map_movement_projections_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "world_map_movement_projections_worldId_fkey" FOREIGN KEY ("worldId") REFERENCES "worlds"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE UNIQUE INDEX "world_map_movement_projections_sourceType_sourceId_key" ON "world_map_movement_projections"("sourceType", "sourceId");
CREATE INDEX "world_map_movement_projections_worldId_minX_maxX_idx" ON "world_map_movement_projections"("worldId", "minX", "maxX");
CREATE INDEX "world_map_movement_projections_worldId_minY_maxY_idx" ON "world_map_movement_projections"("worldId", "minY", "maxY");
CREATE INDEX "world_map_movement_projections_worldId_status_arrivesAt_idx" ON "world_map_movement_projections"("worldId", "status", "arrivesAt");

CREATE OR REPLACE FUNCTION emit_world_map_entity_event(
  p_world_id TEXT, p_sector_x INTEGER, p_sector_y INTEGER,
  p_entity_type TEXT, p_entity_id TEXT, p_x DOUBLE PRECISION, p_y DOUBLE PRECISION
) RETURNS VOID AS $$
BEGIN
  IF p_world_id IS NULL OR p_sector_x IS NULL OR p_sector_y IS NULL THEN RETURN; END IF;
  INSERT INTO "realtime_outbox_events" (
    "sourceKey", "type", "worldId", "targetUserIds", "regionKey", "isPublic", "payload", "occurredAt"
  ) VALUES (
    format('map-entity:%s:%s:%s', p_entity_type, p_entity_id, txid_current()),
    'WORLD_ENTITY_CHANGED', p_world_id, ARRAY[]::TEXT[], format('%s,%s', p_sector_x, p_sector_y), TRUE,
    jsonb_build_object('entityType', p_entity_type, 'entityId', p_entity_id, 'x', p_x, 'y', p_y), clock_timestamp()
  ) ON CONFLICT ("sourceKey") DO NOTHING;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION notify_world_map_city_change() RETURNS TRIGGER AS $$
BEGIN
  PERFORM emit_world_map_entity_event(NEW."worldId", NEW."sectorX", NEW."sectorY", 'CITY', NEW."id", NEW."posX", NEW."posY");
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "cities_world_map_region_event"
AFTER INSERT OR UPDATE OF "posX", "posY", "worldId" ON "cities"
FOR EACH ROW EXECUTE FUNCTION notify_world_map_city_change();

CREATE OR REPLACE FUNCTION notify_world_map_camp_change() RETURNS TRIGGER AS $$
BEGIN
  PERFORM emit_world_map_entity_event(NEW."worldId", NEW."sectorX", NEW."sectorY", 'BARBARIAN_CAMP', NEW."id", NEW."posX", NEW."posY");
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "barbarian_camps_world_map_region_event"
AFTER INSERT OR UPDATE OF "posX", "posY", "worldId", "status" ON "barbarian_camps"
FOR EACH ROW EXECUTE FUNCTION notify_world_map_camp_change();

CREATE OR REPLACE FUNCTION emit_world_map_path_events(
  p_world_id TEXT, p_source_type TEXT, p_source_id TEXT, p_movement_type TEXT,
  p_status TEXT, p_path JSONB
) RETURNS VOID AS $$
DECLARE
  world_config JSONB;
  world_width DOUBLE PRECISION := 80000;
  world_height DOUBLE PRECISION := 80000;
  terrain_cols INTEGER := 1200;
  terrain_rows INTEGER := 1200;
  cell_size DOUBLE PRECISION;
  route_value JSONB;
  previous_x DOUBLE PRECISION;
  previous_y DOUBLE PRECISION;
  current_x DOUBLE PRECISION;
  current_y DOUBLE PRECISION;
  sample_x DOUBLE PRECISION;
  sample_y DOUBLE PRECISION;
  col INTEGER;
  row INTEGER;
  sector_x INTEGER;
  sector_y INTEGER;
  steps INTEGER;
  sample_index INTEGER;
  source_key TEXT;
BEGIN
  IF p_world_id IS NULL OR p_path IS NULL OR jsonb_typeof(p_path) <> 'array' THEN RETURN; END IF;
  IF jsonb_array_length(p_path) < 2 THEN RETURN; END IF;
  SELECT "config" INTO world_config FROM "worlds" WHERE "id" = p_world_id;
  IF world_config IS NOT NULL THEN
    world_width := COALESCE(NULLIF(world_config #>> '{map,width}', '')::DOUBLE PRECISION, world_width);
    world_height := COALESCE(NULLIF(world_config #>> '{map,height}', '')::DOUBLE PRECISION, world_height);
    terrain_cols := COALESCE(NULLIF(world_config #>> '{map,terrainCols}', '')::INTEGER, terrain_cols);
    terrain_rows := COALESCE(NULLIF(world_config #>> '{map,terrainRows}', '')::INTEGER, terrain_rows);
  END IF;
  IF world_width <= 0 OR world_height <= 0 OR terrain_cols < 2 OR terrain_rows < 2 THEN RETURN; END IF;
  cell_size := LEAST(world_width / (terrain_cols - 1), world_height / (terrain_rows - 1)) * 32.0;
  previous_x := NULL; previous_y := NULL;
  FOR route_value IN SELECT element FROM jsonb_array_elements(p_path) AS route_elements(element) LOOP
    IF jsonb_typeof(route_value) <> 'object' OR jsonb_typeof(route_value->'x') <> 'number' OR jsonb_typeof(route_value->'y') <> 'number' THEN CONTINUE; END IF;
    BEGIN
      current_x := (route_value->>'x')::DOUBLE PRECISION;
      current_y := (route_value->>'y')::DOUBLE PRECISION;
    EXCEPTION WHEN OTHERS THEN
      CONTINUE;
    END;
    IF current_x < -10000000 OR current_x > 10000000 OR current_y < -10000000 OR current_y > 10000000 THEN CONTINUE; END IF;
    IF previous_x IS NULL THEN
      steps := 1;
    ELSE
      steps := GREATEST(1, CEIL(SQRT(POWER(current_x - previous_x, 2) + POWER(current_y - previous_y, 2)) / GREATEST(1, cell_size))::INTEGER);
    END IF;
    FOR sample_index IN 0..steps LOOP
      IF previous_x IS NULL THEN
        sample_x := current_x; sample_y := current_y;
      ELSE
        sample_x := previous_x + (current_x - previous_x) * sample_index / steps;
        sample_y := previous_y + (current_y - previous_y) * sample_index / steps;
      END IF;
      col := GREATEST(0, LEAST(terrain_cols - 1, FLOOR(((sample_x + world_width / 2) / world_width) * (terrain_cols - 1))::INTEGER));
      row := GREATEST(0, LEAST(terrain_rows - 1, FLOOR(((sample_y + world_height / 2) / world_height) * (terrain_rows - 1))::INTEGER));
      sector_x := FLOOR(col / 64.0)::INTEGER; sector_y := FLOOR(row / 64.0)::INTEGER;
      source_key := format('map-movement:%s:%s:%s:%s:%s:%s', p_source_type, p_source_id, p_status, sector_x, sector_y, txid_current());
      INSERT INTO "realtime_outbox_events" (
        "sourceKey", "type", "worldId", "targetUserIds", "regionKey", "isPublic", "payload", "occurredAt"
      ) VALUES (
        source_key, 'WORLD_MOVEMENT_CHANGED', p_world_id, ARRAY[]::TEXT[], format('%s,%s', sector_x, sector_y), TRUE,
        jsonb_build_object('movementId', p_source_id, 'movementType', p_movement_type, 'status', p_status), clock_timestamp()
      ) ON CONFLICT ("sourceKey") DO NOTHING;
    END LOOP;
    previous_x := current_x; previous_y := current_y;
  END LOOP;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION refresh_world_map_movement_projection(
  p_source_type TEXT,
  p_source_id TEXT,
  p_world_id TEXT,
  p_movement_type TEXT,
  p_status TEXT,
  p_from_x DOUBLE PRECISION,
  p_from_y DOUBLE PRECISION,
  p_to_x DOUBLE PRECISION,
  p_to_y DOUBLE PRECISION,
  p_path JSONB,
  p_started_at TIMESTAMP,
  p_arrives_at TIMESTAMP,
  p_resolved_at TIMESTAMP,
  p_returns_at TIMESTAMP
) RETURNS VOID AS $$
DECLARE
  route JSONB := p_path;
  route_point JSONB;
  normalized_route JSONB := '[]'::JSONB;
  point_x DOUBLE PRECISION;
  point_y DOUBLE PRECISION;
  valid_points INTEGER := 0;
  low_x DOUBLE PRECISION;
  low_y DOUBLE PRECISION;
  high_x DOUBLE PRECISION;
  high_y DOUBLE PRECISION;
BEGIN
  IF p_world_id IS NULL OR p_from_x IS NULL OR p_from_y IS NULL OR p_to_x IS NULL OR p_to_y IS NULL THEN
    DELETE FROM "world_map_movement_projections" WHERE "sourceType" = p_source_type AND "sourceId" = p_source_id;
    RETURN;
  END IF;
  IF route IS NOT NULL AND jsonb_typeof(route) = 'array' THEN
    FOR route_point IN SELECT element FROM jsonb_array_elements(route) AS route_points(element) LOOP
      IF jsonb_typeof(route_point) <> 'object'
        OR jsonb_typeof(route_point->'x') <> 'number'
        OR jsonb_typeof(route_point->'y') <> 'number' THEN
        CONTINUE;
      END IF;
      BEGIN
        point_x := (route_point->>'x')::DOUBLE PRECISION;
        point_y := (route_point->>'y')::DOUBLE PRECISION;
      EXCEPTION WHEN OTHERS THEN
        CONTINUE;
      END;
      IF point_x < -10000000 OR point_x > 10000000 OR point_y < -10000000 OR point_y > 10000000 THEN
        CONTINUE;
      END IF;
      normalized_route := normalized_route || jsonb_build_array(jsonb_build_object('x', point_x, 'y', point_y));
      valid_points := valid_points + 1;
      low_x := LEAST(COALESCE(low_x, point_x), point_x);
      low_y := LEAST(COALESCE(low_y, point_y), point_y);
      high_x := GREATEST(COALESCE(high_x, point_x), point_x);
      high_y := GREATEST(COALESCE(high_y, point_y), point_y);
    END LOOP;
  END IF;
  IF valid_points < 2 THEN
    route := jsonb_build_array(jsonb_build_object('x', p_from_x, 'y', p_from_y), jsonb_build_object('x', p_to_x, 'y', p_to_y));
    low_x := LEAST(p_from_x, p_to_x); low_y := LEAST(p_from_y, p_to_y);
    high_x := GREATEST(p_from_x, p_to_x); high_y := GREATEST(p_from_y, p_to_y);
  ELSE
    route := normalized_route;
  END IF;
  IF p_status IN ('MARCHING', 'RETURNING') THEN
  INSERT INTO "world_map_movement_projections" (
    "id", "worldId", "sourceType", "sourceId", "movementType", "status",
    "fromX", "fromY", "toX", "toY", "minX", "minY", "maxX", "maxY", "path",
    "startedAt", "arrivesAt", "resolvedAt", "returnsAt"
  ) VALUES (
    p_source_type || ':' || p_source_id, p_world_id, p_source_type, p_source_id, p_movement_type, p_status,
    p_from_x, p_from_y, p_to_x, p_to_y, low_x, low_y, high_x, high_y, route,
    CASE WHEN p_status = 'RETURNING' THEN COALESCE(p_resolved_at, p_started_at) ELSE p_started_at END,
    CASE WHEN p_status = 'RETURNING' THEN COALESCE(p_returns_at, p_arrives_at) ELSE p_arrives_at END,
    p_resolved_at, p_returns_at
  )
  ON CONFLICT ("id") DO UPDATE SET
    "worldId" = EXCLUDED."worldId", "movementType" = EXCLUDED."movementType", "status" = EXCLUDED."status",
    "fromX" = EXCLUDED."fromX", "fromY" = EXCLUDED."fromY", "toX" = EXCLUDED."toX", "toY" = EXCLUDED."toY",
    "minX" = EXCLUDED."minX", "minY" = EXCLUDED."minY", "maxX" = EXCLUDED."maxX", "maxY" = EXCLUDED."maxY",
    "path" = EXCLUDED."path", "startedAt" = EXCLUDED."startedAt", "arrivesAt" = EXCLUDED."arrivesAt",
    "resolvedAt" = EXCLUDED."resolvedAt", "returnsAt" = EXCLUDED."returnsAt";
  ELSE
    DELETE FROM "world_map_movement_projections" WHERE "sourceType" = p_source_type AND "sourceId" = p_source_id;
  END IF;
  PERFORM emit_world_map_path_events(p_world_id, p_source_type, p_source_id, p_movement_type, p_status, route);
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION sync_world_map_movement_projection() RETURNS TRIGGER AS $$
DECLARE
  source_type TEXT;
  movement_type TEXT;
  movement_id TEXT;
  movement_status TEXT;
  movement_world TEXT;
  fx DOUBLE PRECISION; fy DOUBLE PRECISION; tx DOUBLE PRECISION; ty DOUBLE PRECISION;
  swap_x DOUBLE PRECISION; swap_y DOUBLE PRECISION;
  route JSONB;
  started TIMESTAMP; arrives TIMESTAMP; resolved TIMESTAMP; returns TIMESTAMP;
BEGIN
  source_type := CASE TG_TABLE_NAME
    WHEN 'battles' THEN 'battle'
    WHEN 'barbarian_battles' THEN 'barbarian_battle'
    WHEN 'barbarian_attacks' THEN 'barbarian_attack'
    WHEN 'trade_caravans' THEN 'trade_caravan'
    WHEN 'barbarian_moves' THEN 'barbarian_move'
    WHEN 'barbarian_duels' THEN 'barbarian_duel'
    WHEN 'barbarian_camp_trades' THEN 'barbarian_camp_trade'
    ELSE TG_TABLE_NAME END;
  IF TG_OP = 'DELETE' THEN
    DELETE FROM "world_map_movement_projections" WHERE "sourceType" = source_type AND "sourceId" = OLD."id";
    RETURN OLD;
  END IF;
  movement_id := NEW."id";
  movement_status := NEW."status"::TEXT;
  started := NEW."startedAt";
  arrives := NEW."arrivesAt";
  resolved := NULL;
  returns := NULL;
  route := NEW."terrainSnapshot"->'path';

  IF TG_TABLE_NAME = 'battles' THEN
    movement_type := 'ATTACK'; resolved := NEW."resolvedAt"; returns := NEW."returnsAt";
    SELECT a."worldId", a."posX", a."posY", d."posX", d."posY" INTO movement_world, fx, fy, tx, ty
      FROM "cities" a JOIN "cities" d ON d."id" = NEW."defenderCityId" WHERE a."id" = NEW."attackerCityId" AND a."worldId" = d."worldId";
  ELSIF TG_TABLE_NAME = 'barbarian_battles' THEN
    movement_type := 'BARBARIAN_ATTACK'; resolved := NEW."resolvedAt"; returns := NEW."returnsAt";
    SELECT c."worldId", c."posX", c."posY", b."posX", b."posY" INTO movement_world, fx, fy, tx, ty
      FROM "cities" c JOIN "barbarian_camps" b ON b."id" = NEW."targetCampId" WHERE c."id" = NEW."attackerCityId" AND c."worldId" = b."worldId";
  ELSIF TG_TABLE_NAME = 'barbarian_attacks' THEN
    movement_type := 'BARBARIAN_RAID'; resolved := NEW."resolvedAt"; returns := NEW."returnsAt";
    SELECT b."worldId", b."posX", b."posY", c."posX", c."posY" INTO movement_world, fx, fy, tx, ty
      FROM "barbarian_camps" b JOIN "cities" c ON c."id" = NEW."targetCityId" WHERE b."id" = NEW."campId" AND b."worldId" = c."worldId";
  ELSIF TG_TABLE_NAME = 'trade_caravans' THEN
    movement_type := 'TRADE'; resolved := COALESCE(NEW."completedAt", NEW."deliveredAt", NEW."resolvedAt"); returns := NEW."returnsAt";
    SELECT a."worldId", a."posX", a."posY", d."posX", d."posY" INTO movement_world, fx, fy, tx, ty
      FROM "cities" a JOIN "cities" d ON d."id" = NEW."recipientCityId" WHERE a."id" = NEW."senderCityId" AND a."worldId" = d."worldId";
  ELSIF TG_TABLE_NAME = 'barbarian_moves' THEN
    movement_type := 'BARBARIAN_MOVE'; fx := NEW."fromX"; fy := NEW."fromY"; tx := NEW."toX"; ty := NEW."toY";
    SELECT "worldId" INTO movement_world FROM "barbarian_camps" WHERE "id" = NEW."campId";
  ELSIF TG_TABLE_NAME = 'barbarian_duels' THEN
    movement_type := 'BARBARIAN_VS_BARBARIAN';
    SELECT a."worldId", a."posX", a."posY", d."posX", d."posY" INTO movement_world, fx, fy, tx, ty
      FROM "barbarian_camps" a JOIN "barbarian_camps" d ON d."id" = NEW."defenderCampId" WHERE a."id" = NEW."attackerCampId" AND a."worldId" = d."worldId";
  ELSIF TG_TABLE_NAME = 'barbarian_camp_trades' THEN
    movement_type := 'BARBARIAN_TRADE'; returns := NEW."returnsAt";
    SELECT a."worldId", a."posX", a."posY", d."posX", d."posY" INTO movement_world, fx, fy, tx, ty
      FROM "barbarian_camps" a JOIN "barbarian_camps" d ON d."id" = NEW."toCampId" WHERE a."id" = NEW."fromCampId" AND a."worldId" = d."worldId";
  END IF;
  IF movement_status = 'RETURNING' THEN
    swap_x := fx; swap_y := fy; fx := tx; fy := ty; tx := swap_x; ty := swap_y;
    IF route IS NOT NULL AND jsonb_typeof(route) = 'array' THEN
      SELECT COALESCE(jsonb_agg(element ORDER BY ordinal DESC), '[]'::JSONB) INTO route
        FROM jsonb_array_elements(route) WITH ORDINALITY AS route_points(element, ordinal);
    END IF;
  END IF;
  PERFORM refresh_world_map_movement_projection(source_type, movement_id, movement_world, movement_type, movement_status, fx, fy, tx, ty, route, started, arrives, resolved, returns);
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER "battles_world_map_projection" AFTER INSERT OR UPDATE OF "status", "attackerCityId", "defenderCityId", "startedAt", "arrivesAt", "resolvedAt", "returnsAt", "terrainSnapshot" OR DELETE ON "battles" FOR EACH ROW EXECUTE FUNCTION sync_world_map_movement_projection();
CREATE TRIGGER "barbarian_battles_world_map_projection" AFTER INSERT OR UPDATE OF "status", "attackerCityId", "targetCampId", "startedAt", "arrivesAt", "resolvedAt", "returnsAt", "terrainSnapshot" OR DELETE ON "barbarian_battles" FOR EACH ROW EXECUTE FUNCTION sync_world_map_movement_projection();
CREATE TRIGGER "barbarian_attacks_world_map_projection" AFTER INSERT OR UPDATE OF "status", "campId", "targetCityId", "startedAt", "arrivesAt", "resolvedAt", "returnsAt", "terrainSnapshot" OR DELETE ON "barbarian_attacks" FOR EACH ROW EXECUTE FUNCTION sync_world_map_movement_projection();
CREATE TRIGGER "trade_caravans_world_map_projection" AFTER INSERT OR UPDATE OF "status", "senderCityId", "recipientCityId", "startedAt", "arrivesAt", "completedAt", "deliveredAt", "resolvedAt", "returnsAt", "terrainSnapshot" OR DELETE ON "trade_caravans" FOR EACH ROW EXECUTE FUNCTION sync_world_map_movement_projection();
CREATE TRIGGER "barbarian_moves_world_map_projection" AFTER INSERT OR UPDATE OF "status", "campId", "fromX", "fromY", "toX", "toY", "startedAt", "arrivesAt", "terrainSnapshot" OR DELETE ON "barbarian_moves" FOR EACH ROW EXECUTE FUNCTION sync_world_map_movement_projection();
CREATE TRIGGER "barbarian_duels_world_map_projection" AFTER INSERT OR UPDATE OF "status", "attackerCampId", "defenderCampId", "startedAt", "arrivesAt", "terrainSnapshot" OR DELETE ON "barbarian_duels" FOR EACH ROW EXECUTE FUNCTION sync_world_map_movement_projection();
CREATE TRIGGER "barbarian_camp_trades_world_map_projection" AFTER INSERT OR UPDATE OF "status", "fromCampId", "toCampId", "startedAt", "arrivesAt", "returnsAt", "terrainSnapshot" OR DELETE ON "barbarian_camp_trades" FOR EACH ROW EXECUTE FUNCTION sync_world_map_movement_projection();

-- If an administrative repair moves an entity, refresh only its active source
-- rows so the movement index remains consistent with authoritative coordinates.
CREATE OR REPLACE FUNCTION refresh_movement_projections_for_city() RETURNS TRIGGER AS $$
BEGIN
  IF (OLD."posX", OLD."posY", OLD."worldId") IS DISTINCT FROM (NEW."posX", NEW."posY", NEW."worldId") THEN
    UPDATE "battles" SET "status" = "status" WHERE "attackerCityId" = NEW."id" OR "defenderCityId" = NEW."id";
    UPDATE "barbarian_battles" SET "status" = "status" WHERE "attackerCityId" = NEW."id";
    UPDATE "barbarian_attacks" SET "status" = "status" WHERE "targetCityId" = NEW."id";
    UPDATE "trade_caravans" SET "status" = "status" WHERE "senderCityId" = NEW."id" OR "recipientCityId" = NEW."id";
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "cities_refresh_world_map_projection" AFTER UPDATE OF "posX", "posY", "worldId" ON "cities" FOR EACH ROW EXECUTE FUNCTION refresh_movement_projections_for_city();

CREATE OR REPLACE FUNCTION refresh_movement_projections_for_camp() RETURNS TRIGGER AS $$
BEGIN
  IF (OLD."posX", OLD."posY", OLD."worldId") IS DISTINCT FROM (NEW."posX", NEW."posY", NEW."worldId") THEN
    UPDATE "barbarian_battles" SET "status" = "status" WHERE "targetCampId" = NEW."id";
    UPDATE "barbarian_attacks" SET "status" = "status" WHERE "campId" = NEW."id";
    UPDATE "barbarian_moves" SET "status" = "status" WHERE "campId" = NEW."id";
    UPDATE "barbarian_duels" SET "status" = "status" WHERE "attackerCampId" = NEW."id" OR "defenderCampId" = NEW."id";
    UPDATE "barbarian_camp_trades" SET "status" = "status" WHERE "fromCampId" = NEW."id" OR "toCampId" = NEW."id";
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "barbarian_camps_refresh_world_map_projection" AFTER UPDATE OF "posX", "posY", "worldId" ON "barbarian_camps" FOR EACH ROW EXECUTE FUNCTION refresh_movement_projections_for_camp();

-- Backfill current in-flight work through the same trigger path used for new rows.
UPDATE "battles" SET "status" = "status" WHERE "status" IN ('MARCHING', 'RETURNING');
UPDATE "barbarian_battles" SET "status" = "status" WHERE "status" IN ('MARCHING', 'RETURNING');
UPDATE "barbarian_attacks" SET "status" = "status" WHERE "status" IN ('MARCHING', 'RETURNING');
UPDATE "trade_caravans" SET "status" = "status" WHERE "status" IN ('MARCHING', 'RETURNING');
UPDATE "barbarian_moves" SET "status" = "status" WHERE "status" = 'MARCHING';
UPDATE "barbarian_duels" SET "status" = "status" WHERE "status" = 'MARCHING';
UPDATE "barbarian_camp_trades" SET "status" = "status" WHERE "status" IN ('MARCHING', 'RETURNING');
