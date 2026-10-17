-- Notify only viewers subscribed to the route's sectors when an active
-- movement row is removed. The existing AFTER DELETE trigger then drops the
-- projection in the same transaction.
CREATE OR REPLACE FUNCTION notify_world_map_movement_deleted() RETURNS TRIGGER AS $$
DECLARE
  source_type TEXT;
  projection RECORD;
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
  SELECT * INTO projection
    FROM "world_map_movement_projections"
    WHERE "sourceType" = source_type AND "sourceId" = OLD."id";
  IF FOUND THEN
    PERFORM emit_world_map_path_events(
      projection."worldId", projection."sourceType", projection."sourceId",
      projection."movementType", 'CANCELLED', projection."path"
    );
  END IF;
  RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER "battles_world_map_delete_event" BEFORE DELETE ON "battles" FOR EACH ROW EXECUTE FUNCTION notify_world_map_movement_deleted();
CREATE TRIGGER "barbarian_battles_world_map_delete_event" BEFORE DELETE ON "barbarian_battles" FOR EACH ROW EXECUTE FUNCTION notify_world_map_movement_deleted();
CREATE TRIGGER "barbarian_attacks_world_map_delete_event" BEFORE DELETE ON "barbarian_attacks" FOR EACH ROW EXECUTE FUNCTION notify_world_map_movement_deleted();
CREATE TRIGGER "trade_caravans_world_map_delete_event" BEFORE DELETE ON "trade_caravans" FOR EACH ROW EXECUTE FUNCTION notify_world_map_movement_deleted();
CREATE TRIGGER "barbarian_moves_world_map_delete_event" BEFORE DELETE ON "barbarian_moves" FOR EACH ROW EXECUTE FUNCTION notify_world_map_movement_deleted();
CREATE TRIGGER "barbarian_duels_world_map_delete_event" BEFORE DELETE ON "barbarian_duels" FOR EACH ROW EXECUTE FUNCTION notify_world_map_movement_deleted();
CREATE TRIGGER "barbarian_camp_trades_world_map_delete_event" BEFORE DELETE ON "barbarian_camp_trades" FOR EACH ROW EXECUTE FUNCTION notify_world_map_movement_deleted();

CREATE OR REPLACE FUNCTION notify_world_map_entity_deleted() RETURNS TRIGGER AS $$
DECLARE
  entity_type TEXT := CASE TG_TABLE_NAME WHEN 'cities' THEN 'CITY' ELSE 'BARBARIAN_CAMP' END;
BEGIN
  PERFORM emit_world_map_entity_event(OLD."worldId", OLD."sectorX", OLD."sectorY", entity_type, OLD."id", OLD."posX", OLD."posY");
  RETURN OLD;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER "cities_world_map_delete_event" BEFORE DELETE ON "cities" FOR EACH ROW EXECUTE FUNCTION notify_world_map_entity_deleted();
CREATE TRIGGER "barbarian_camps_world_map_delete_event" BEFORE DELETE ON "barbarian_camps" FOR EACH ROW EXECUTE FUNCTION notify_world_map_entity_deleted();
