-- Movement ETAs and drawn routes remain bound to the terrain present at dispatch.
ALTER TABLE "battles" ADD COLUMN "terrainSnapshot" JSONB;
ALTER TABLE "barbarian_moves" ADD COLUMN "terrainSnapshot" JSONB;
ALTER TABLE "barbarian_duels" ADD COLUMN "terrainSnapshot" JSONB;
ALTER TABLE "barbarian_camp_trades" ADD COLUMN "terrainSnapshot" JSONB;
ALTER TABLE "barbarian_battles" ADD COLUMN "terrainSnapshot" JSONB;
ALTER TABLE "barbarian_attacks" ADD COLUMN "terrainSnapshot" JSONB;
ALTER TABLE "trade_caravans" ADD COLUMN "terrainSnapshot" JSONB;
ALTER TABLE "espionage_missions" ADD COLUMN "terrainSnapshot" JSONB;
