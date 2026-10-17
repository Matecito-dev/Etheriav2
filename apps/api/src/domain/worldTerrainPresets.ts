export const WORLD_TERRAIN_PRESET_IDS = [
  "CLASSIC",
  "HIGHLANDS",
  "GREAT_PLAINS",
  "FROZEN_NORTH",
  "DRYLANDS",
  "BROKEN_KINGDOMS",
  "ANCIENT_WORLD",
] as const;

export type WorldTerrainPreset = typeof WORLD_TERRAIN_PRESET_IDS[number];

export function normalizeWorldTerrainPreset(value: unknown): WorldTerrainPreset {
  return WORLD_TERRAIN_PRESET_IDS.includes(value as WorldTerrainPreset)
    ? value as WorldTerrainPreset
    : "CLASSIC";
}
