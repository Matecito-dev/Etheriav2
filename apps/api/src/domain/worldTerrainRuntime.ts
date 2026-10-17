import { gzipSync } from "node:zlib";
import { getWorldConfig } from "./worldConfig.js";
import { setActiveProceduralTerrain, type TerrainKind } from "./worldTerrainConfigData.js";
import { normalizeWorldTerrainPreset, type WorldTerrainPreset } from "./worldTerrainPresets.js";
import { generateWorldTerrainInWorker } from "./worldTerrainGenerationPool.js";
import type { TerrainCache } from "./worldTerrainBuilder.js";
import { applyWorldMapStrategicRoads, applyWorldMapTerrainPatches, loadActiveWorldMapDesign } from "./worldMapAuthoring.js";
import { recordTerrainMetric, setTerrainRuntimeState } from "../infrastructure/perfMetrics.js";
export type { TerrainCache, WorldMapDecoration } from "./worldTerrainBuilder.js";

const TERRAIN_KINDS: TerrainKind[] = ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"];
const cache = new Map<string, TerrainCache>();
const TERRAIN_CACHE_MAX = 8;
const pendingTerrain = new Map<string, Promise<TerrainCache>>();
const worldConfigCache = new Map<string, Awaited<ReturnType<typeof getWorldConfig>>>();
const WORLD_CONFIG_CACHE_MAX = 32;
const pendingConfig = new Map<string, ReturnType<typeof getWorldConfig>>();
let activeLegacyTerrainKey = "";

function getLru<K, V>(entries: Map<K, V>, key: K): V | undefined {
  const value = entries.get(key);
  if (value !== undefined) {
    entries.delete(key);
    entries.set(key, value);
  }
  return value;
}

function setLru<K, V>(entries: Map<K, V>, key: K, value: V, maxEntries: number) {
  entries.delete(key);
  entries.set(key, value);
  while (entries.size > maxEntries) entries.delete(entries.keys().next().value!);
}

function syncTerrainRuntimeState() {
  setTerrainRuntimeState({
    composedCacheEntries: cache.size,
    baseTerrainEntries: [...cache.keys()].filter((key) => key.endsWith(":base")).length,
    pendingGenerations: pendingTerrain.size,
    worldConfigEntries: worldConfigCache.size,
  });
}

async function getWorldConfigOnce(worldId?: string) {
  const key = worldId ?? "local";
  const cached = getLru(worldConfigCache, key);
  if (cached) return cached;
  let request = pendingConfig.get(key);
  if (!request) {
    request = getWorldConfig(worldId).then((config) => {
      setLru(worldConfigCache, key, config, WORLD_CONFIG_CACHE_MAX);
      return config;
    });
    pendingConfig.set(key, request);
    request.finally(() => {
      if (pendingConfig.get(key) === request) pendingConfig.delete(key);
    }).catch(() => {});
  }
  return request;
}

/** Return the active V3 terrain, sharing both config reads and generation work. */
export async function ensureWorldTerrain(worldId?: string, requestedPreset?: unknown): Promise<TerrainCache> {
  const callStarted = performance.now();
  recordTerrainMetric("ensure_call", undefined, { ensureCalls: 1 });
  const worldKey = worldId ?? "local";
  const worldConfig = await getWorldConfigOnce(worldId);
  const preset = requestedPreset === undefined
    ? normalizeWorldTerrainPreset(worldConfig.map.terrainPreset)
    : normalizeWorldTerrainPreset(requestedPreset);
  const activeDesign = await loadActiveWorldMapDesign(worldId);
  const designHash = activeDesign.activeHash || "none";
  const baseKey = `${worldKey}:v3:${preset}:base`;
  const key = `${worldKey}:v3:${preset}:design:${designHash}`;
  const activateLegacyTerrain = (terrain: TerrainCache) => {
    if (preset !== normalizeWorldTerrainPreset(worldConfig.map.terrainPreset) || activeLegacyTerrainKey === key) return;
    activeLegacyTerrainKey = key;
    setActiveProceduralTerrain({ cols: terrain.cols, rows: terrain.rows, cells: terrain.cellsCode });
  };
  const cached = getLru(cache, key);
  if (cached) {
    recordTerrainMetric("ensure_cache_hit", performance.now() - callStarted, { cacheHits: 1 });
    activateLegacyTerrain(cached);
    return cached;
  }
  const baseCached = getLru(cache, baseKey);
  if (baseCached) {
    recordTerrainMetric("ensure_base_cache_hit", undefined, { baseCacheHits: 1 });
    const terrain = await composeActiveDesign(baseCached, activeDesign, key);
    recordTerrainMetric("ensure_base_cache_compose_ms", performance.now() - callStarted);
    activateLegacyTerrain(terrain);
    return terrain;
  }

  const inFlight = pendingTerrain.get(baseKey);
  if (inFlight) {
    recordTerrainMetric("ensure_generation_join", undefined, { generationJoins: 1 });
    const base = await inFlight;
    const terrain = await composeActiveDesign(base, activeDesign, key);
    recordTerrainMetric("ensure_generation_join_ms", performance.now() - callStarted);
    activateLegacyTerrain(terrain);
    return terrain;
  }

  // Build on a bounded worker pool so the 1.44M-cell terrain never stalls the API loop.
  recordTerrainMetric("generation_start", undefined, { generationRuns: 1 });
  const generationStarted = performance.now();
  const generation = generateWorldTerrainInWorker(worldConfig, preset);
  pendingTerrain.set(baseKey, generation);
  syncTerrainRuntimeState();
  try {
    const base = await generation;
    setLru(cache, baseKey, base, TERRAIN_CACHE_MAX);
    recordTerrainMetric("generation_ms", performance.now() - generationStarted);
    const terrain = await composeActiveDesign(base, activeDesign, key);
    recordTerrainMetric("ensure_cold_ms", performance.now() - callStarted);
    activateLegacyTerrain(terrain);
    return terrain;
  } catch (error) {
    recordTerrainMetric("generation_error", undefined, { generationErrors: 1 });
    throw error;
  } finally {
    if (pendingTerrain.get(baseKey) === generation) pendingTerrain.delete(baseKey);
    syncTerrainRuntimeState();
  }
}

async function composeActiveDesign(
  base: TerrainCache,
  activeDesign: Awaited<ReturnType<typeof loadActiveWorldMapDesign>>,
  key: string,
): Promise<TerrainCache> {
  const cached = getLru(cache, key);
  if (cached) return cached;
  const started = performance.now();
  const hasTerrainPatches = Object.keys(activeDesign.design.terrainPatches ?? {}).length > 0;
  const patched = hasTerrainPatches ? applyWorldMapTerrainPatches(base, activeDesign.design) : base;
  const withRoads = activeDesign.design.roads?.strategic?.length ? applyWorldMapStrategicRoads(patched, activeDesign.design) : patched;
  const terrain = withRoads === base ? { ...base } : withRoads;
  if (activeDesign.activeHash) terrain.version = `${base.version}:design:${activeDesign.activeHash}`;
  setLru(cache, key, terrain, TERRAIN_CACHE_MAX);
  recordTerrainMetric("design_compose_ms", performance.now() - started, { designCompositions: 1 });
  syncTerrainRuntimeState();
  return terrain;
}

export function serializeTerrainForApi(terrain: TerrainCache) {
  const started = performance.now();
  const rle: Array<[TerrainKind, number]> = [];
  let previous = terrain.cellsCode[0] ?? 0;
  let count = 0;
  for (const code of terrain.cellsCode) {
    if (code === previous) {
      count++;
      continue;
    }
    rle.push([TERRAIN_KINDS[previous] ?? "PLAINS", count]);
    previous = code;
    count = 1;
  }
  if (count) rle.push([TERRAIN_KINDS[previous] ?? "PLAINS", count]);

  const payload = {
    rle,
    elev: Buffer.from(terrain.heights).toString("base64"),
    riverFlow: Buffer.from(terrain.riverFlow).toString("base64"),
    lakeMask: Buffer.from(terrain.lakeMask).toString("base64"),
    moisture: Buffer.from(terrain.moisture).toString("base64"),
    mountainStrength: Buffer.from(terrain.mountainStrength).toString("base64"),
    generator: "v3" as const,
    terrainVersion: terrain.version,
    preset: terrain.preset,
    seed: terrain.seed,
    cols: terrain.cols,
    rows: terrain.rows,
    width: terrain.width,
    height: terrain.height,
    mountainRanges: terrain.mountainRanges,
    lakes: terrain.lakes,
    regions: terrain.regions,
    pois: terrain.pois,
    regionMap: terrain.regionMap,
  };
  recordTerrainMetric("manifest_serialize_ms", performance.now() - started);
  return payload;
}

/** Preserve the established EWM3 wire format: header + five byte layers, gzip. */
export function serializeTerrain3dBinary(terrain: TerrainCache): Buffer {
  const started = performance.now();
  const raw = Buffer.allocUnsafe(24 + terrain.cols * terrain.rows * 5);
  raw.write("EWM3", 0, 4, "ascii");
  raw.writeUInt32LE(terrain.cols, 4);
  raw.writeUInt32LE(terrain.rows, 8);
  raw.writeUInt32LE(terrain.width, 12);
  raw.writeUInt32LE(terrain.height, 16);
  raw.writeUInt32LE(terrain.seed >>> 0, 20);
  let offset = 24;
  for (const bytes of [terrain.cellsCode, terrain.heights, terrain.riverFlow, terrain.lakeMask, terrain.moisture]) {
    Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength).copy(raw, offset);
    offset += bytes.byteLength;
  }
  const compressed = gzipSync(raw, { level: 6 });
  recordTerrainMetric("ewm3_serialize_ms", performance.now() - started, { ewm3SerializedBytes: compressed.byteLength });
  return compressed;
}

export async function getTerrainKindAtWorldPosition(worldId: string | undefined, x: number, y: number): Promise<TerrainKind> {
  const terrain = await ensureWorldTerrain(worldId);
  const col = Math.max(0, Math.min(terrain.cols - 1, Math.floor(((x + terrain.width / 2) / terrain.width) * terrain.cols)));
  const row = Math.max(0, Math.min(terrain.rows - 1, Math.floor(((y + terrain.height / 2) / terrain.height) * terrain.rows)));
  return TERRAIN_KINDS[terrain.cellsCode[row * terrain.cols + col]] ?? "PLAINS";
}

export function invalidateWorldTerrain(worldId?: string) {
  if (worldId) {
    for (const key of cache.keys()) {
      if (key.startsWith(`${worldId}:`) || key.startsWith("local:")) cache.delete(key);
    }
    worldConfigCache.delete(worldId);
    worldConfigCache.delete("local");
  } else {
    cache.clear();
    worldConfigCache.clear();
  }
  activeLegacyTerrainKey = "";
  setActiveProceduralTerrain(null);
  syncTerrainRuntimeState();
}
