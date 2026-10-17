-- Native PostgreSQL box/GiST index keeps movement-area lookups selective as
-- the number of active routes grows. This uses built-in geometry operators,
-- requires no PostGIS extension, and retains exact strategic coordinates.
CREATE INDEX "world_map_movement_projections_aoi_gist_idx"
  ON "world_map_movement_projections"
  USING GIST (box(point("minX", "minY"), point("maxX", "maxY")));
