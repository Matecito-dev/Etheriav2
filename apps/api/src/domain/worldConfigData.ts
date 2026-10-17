import type { WorldTerrainPreset } from "./worldTerrainPresets.js";

export type WorldMapConfig = {
  width: number;
  height: number;
  cameraMinZoom: number;
  cameraMaxZoom: number;
  cameraInitialZoom: number;
  backgroundAssetPath: string;
  terrainSeed: number;
  decorDensity: number;
  decorSafeRadius: number;
  terrainOverlayEnabled?: boolean;
  terrainPreset: WorldTerrainPreset;
  // Procedural terrain grid dimensions
  terrainCols: number;
  terrainRows: number;
  tileSize: number; // px per tile in world space
};

export type WorldSpawnConfig = {
  strategy: "soft-clusters";
  minCityDistance: number;
  clusterRadius: number;
  clusterTargetPlayers: number;
  clusterSearchStep: number;
  edgePadding: number;
  maxPlacementAttempts: number;
};

export type WorldConfigDoc = {
  id: string;
  version: number;
  map: WorldMapConfig;
  spawn: WorldSpawnConfig;
  createdAt: string;
  updatedAt: string;
};

const WORLD_TERRAIN_MAX_DIMENSION = 1200;
const WORLD_TERRAIN_MAX_CELLS = WORLD_TERRAIN_MAX_DIMENSION * WORLD_TERRAIN_MAX_DIMENSION;

/** Keep imported/stored worlds within a resolution that can be generated on demand. */
export function normalizeTerrainGrid(colsInput: unknown, rowsInput: unknown) {
  const dimension = (input: unknown) => {
    const value = Number(input);
    return Number.isFinite(value) && value > 0
      ? Math.max(64, Math.min(100_000, Math.floor(value)))
      : 200;
  };
  const inputCols = dimension(colsInput);
  const inputRows = dimension(rowsInput);
  const scale = Math.min(
    1,
    WORLD_TERRAIN_MAX_DIMENSION / Math.max(inputCols, inputRows),
    Math.sqrt(WORLD_TERRAIN_MAX_CELLS / (inputCols * inputRows)),
  );
  return {
    terrainCols: Math.max(64, Math.floor(inputCols * scale)),
    terrainRows: Math.max(64, Math.floor(inputRows * scale)),
  };
}

const now = new Date().toISOString();

export const LOCAL_WORLD_CONFIG: WorldConfigDoc = {
  id: 'local-world-config',
  version: 1,
  map: {
    width: 80000,
    height: 80000,
    cameraMinZoom: 0.04,
    cameraMaxZoom: 2.2,
    cameraInitialZoom: 0.16,
    backgroundAssetPath: "/assets/backgrounds/world-map-terrain-v2.webp",
    terrainSeed: 1337,
    decorDensity: 0.7,
    decorSafeRadius: 280,
    terrainOverlayEnabled: false,
    terrainPreset: "CLASSIC",
    terrainCols: 1200,
    terrainRows: 1200,
    tileSize: 36,
  },
  spawn: {
    strategy: "soft-clusters",
    minCityDistance: 960,
    clusterRadius: 4000,
    clusterTargetPlayers: 8,
    clusterSearchStep: 2000,
    edgePadding: 840,
    maxPlacementAttempts: 320,
  },
  createdAt: now,
  updatedAt: now,
};
