export const WORLD_TERRAIN_PRESETS = [
  { id: "CLASSIC", label: "Etheria clásica" },
  { id: "HIGHLANDS", label: "Tierras altas" },
  { id: "GREAT_PLAINS", label: "Grandes llanuras" },
  { id: "FROZEN_NORTH", label: "Norte helado" },
  { id: "DRYLANDS", label: "Tierras áridas" },
  { id: "BROKEN_KINGDOMS", label: "Reinos quebrados" },
  { id: "ANCIENT_WORLD", label: "Mundo antiguo" },
] as const;

export type WorldTerrainPreset = typeof WORLD_TERRAIN_PRESETS[number]["id"];

export function normalizeWorldTerrainPreset(value: unknown): WorldTerrainPreset {
  return WORLD_TERRAIN_PRESETS.some((preset) => preset.id === value)
    ? value as WorldTerrainPreset
    : "CLASSIC";
}
