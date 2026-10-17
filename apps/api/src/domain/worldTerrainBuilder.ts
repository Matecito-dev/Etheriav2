import type { WorldPOI, WorldRegion } from "@etheria/shared";
import { normalizeTerrainGrid } from "./worldConfigData.js";
import { generateRegions, type RegionMapData } from "./worldRegions.js";
import { generateWorldPOIsV3 } from "./worldStrategicPOIsV3.js";
import { generateTerrainDataV3 } from "./worldTerrainGeneratorV3.js";
import type { TerrainKind } from "./worldTerrainConfigData.js";
import type { WorldTerrainPreset } from "./worldTerrainPresets.js";
import { normalizeWorldTerrainPreset } from "./worldTerrainPresets.js";
import type { getWorldConfig } from "./worldConfig.js";

export type WorldMapDecoration = {
  id: string;
  kind: "broadleaf" | "pine" | "rock" | "bush" | "grass";
  variant: number;
  x: number;
  y: number;
};

export type TerrainCache = {
  cellsCode: Uint8Array;
  heights: Uint8Array;
  riverFlow: Uint8Array;
  lakeMask: Uint8Array;
  moisture: Uint8Array;
  mountainStrength: Uint8Array;
  preset: WorldTerrainPreset;
  seed: number;
  version: string;
  cols: number;
  rows: number;
  width: number;
  height: number;
  mountainRanges: number;
  lakes: number;
  regions: WorldRegion[];
  pois: WorldPOI[];
  decorations: WorldMapDecoration[];
  regionMap: RegionMapData;
};

const TERRAIN_KINDS: TerrainKind[] = ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"];
const KIND_TO_CODE = new Map(TERRAIN_KINDS.map((kind, index) => [kind, index]));

function presetSeed(seed: number, preset: WorldTerrainPreset) {
  if (preset === "CLASSIC") return seed;
  let hash = 2166136261;
  for (let i = 0; i < preset.length; i++) hash = Math.imul(hash ^ preset.charCodeAt(i), 16777619);
  return (seed ^ hash) >>> 0;
}

function hashInt(value: number): number {
  let x = value ^ 0x9e3779b9;
  x = Math.imul(x ^ (x >>> 16), 0x85ebca6b);
  x = Math.imul(x ^ (x >>> 13), 0xc2b2ae35);
  return (x ^ (x >>> 16)) >>> 0;
}

function generateDecorations(
  cells: TerrainKind[], cols: number, rows: number, width: number, height: number, seed: number,
): WorldMapDecoration[] {
  const step = Math.max(5, Math.round(Math.min(cols, rows) / 220));
  const decorations: WorldMapDecoration[] = [];
  let id = 0;

  for (let row = Math.floor(step / 2); row < rows; row += step) {
    for (let col = Math.floor(step / 2); col < cols; col += step) {
      const index = row * cols + col;
      const kind = cells[index];
      const hash = hashInt((seed ^ Math.imul(index + 1, 0x45d9f3b)) >>> 0);
      const roll = hash / 0x1_0000_0000;
      let decorationKind: WorldMapDecoration["kind"] | null = null;
      let decorationVariant = hash & 1;

      if (kind === "FOREST" || kind === "JUNGLE") {
        if (roll < 0.17) decorationKind = "broadleaf";
        else if (roll < 0.37) decorationKind = "bush";
        else if (roll < 0.54) decorationKind = "grass";
      } else if (kind === "TAIGA") {
        if (roll < 0.21) decorationKind = "pine";
        else if (roll < 0.32) { decorationKind = "bush"; decorationVariant = 0; }
        else if (roll < 0.48) decorationKind = "grass";
      } else if (kind === "SAVANNA") {
        if (roll < 0.045) decorationKind = "broadleaf";
        else if (roll < 0.13) decorationKind = "bush";
        else if (roll < 0.33) decorationKind = "grass";
      } else if (kind === "HILLS" || kind === "MOUNTAIN") {
        if (roll < 0.12) decorationKind = "rock";
        else if (roll < 0.21) decorationKind = "grass";
      } else if (kind === "TUNDRA") {
        if (roll < 0.105) decorationKind = "rock";
      } else if (kind === "PLAINS" || kind === "COAST" || kind === "SWAMP") {
        if (roll < 0.07) decorationKind = "grass";
        else if (roll < 0.085) { decorationKind = "bush"; decorationVariant = 1; }
      }
      if (!decorationKind) continue;

      const jitterX = ((hashInt(hash ^ 0x2c1b3c6d) / 0x1_0000_0000) - 0.5) * step * 0.72;
      const jitterY = ((hashInt(hash ^ 0x297a2d39) / 0x1_0000_0000) - 0.5) * step * 0.72;
      const xCell = Math.max(0, Math.min(cols - 1, col + jitterX));
      const yCell = Math.max(0, Math.min(rows - 1, row + jitterY));
      decorations.push({
        id: `decor-${id++}`,
        kind: decorationKind,
        variant: decorationVariant,
        x: Math.round((xCell / cols) * width - width / 2),
        y: Math.round((yCell / rows) * height - height / 2),
      });
    }
  }
  return decorations;
}

export function buildWorldTerrain(
  worldConfig: Awaited<ReturnType<typeof getWorldConfig>>,
  preset: WorldTerrainPreset,
): TerrainCache {
  const mapCfg = worldConfig.map;
  const { terrainCols: cols, terrainRows: rows } = normalizeTerrainGrid(mapCfg.terrainCols, mapCfg.terrainRows);
  const seed = mapCfg.terrainSeed ?? 1337;
  const width = mapCfg.width ?? 20000;
  const height = mapCfg.height ?? 20000;
  const effectiveSeed = presetSeed(seed, preset);
  const generated = generateTerrainDataV3(effectiveSeed, cols, rows, preset);
  const cellsCode = new Uint8Array(generated.cells.length);
  for (let i = 0; i < generated.cells.length; i++) cellsCode[i] = KIND_TO_CODE.get(generated.cells[i]) ?? 0;

  const { regions, regionMap } = generateRegions(generated.cells, cols, rows, width, height, effectiveSeed);
  const pois = generateWorldPOIsV3(generated, cols, rows, width, height, effectiveSeed);
  const decorations = generateDecorations(generated.cells, cols, rows, width, height, effectiveSeed);

  return {
    cellsCode,
    heights: generated.heights,
    riverFlow: generated.riverFlow,
    lakeMask: generated.lakeMask,
    moisture: generated.moisture,
    mountainStrength: generated.mountainStrength,
    preset,
    seed: effectiveSeed,
    version: `world-terrain-v3:${worldConfig.version}:${preset}:${effectiveSeed}:${cols}x${rows}:${width}x${height}`,
    cols,
    rows,
    width,
    height,
    mountainRanges: generated.mountainRanges,
    lakes: generated.lakes,
    regions,
    pois,
    decorations,
    regionMap,
  };
}
