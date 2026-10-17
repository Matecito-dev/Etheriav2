import { createHash, randomUUID } from "node:crypto";
import { prisma } from "@etheria/database";
import { getWorldConfig } from "./worldConfig.js";
import { normalizeWorldTerrainPreset, WORLD_TERRAIN_PRESET_IDS } from "./worldTerrainPresets.js";

export const WORLD_MAP_DRAFT_SCHEMA_VERSION = 1;
export const WORLD_MAP_CHUNK_CELLS = 64;
export const WORLD_TERRAIN_GENERATOR_VERSION = "world-terrain-v3";
export const WORLD_TERRAIN_GENERATOR_HASH = createHash("sha256").update("etheria:world-terrain-v3:terrain-presets-2026-10-11").digest("hex");
const PATCH_RECORD_BYTES = 8;
const MAX_DRAFT_BYTES = 16 * 1024 * 1024;
const MAX_DECORATIONS = 30_000;
const MAX_ROADS = 10_000;
const MAX_REGIONS = 2_000;
const MAX_POIS = 10_000;
const BACKUP_LIMIT = 10;

export type WorldMapDesignDocument = {
  schemaVersion: number;
  worldId: string;
  baseHash: string;
  generator: { seed: number; preset: string; version: string; hash: string };
  /** Per-chunk base64 records: uint16 cell index, field mask, five byte values. */
  terrainPatches: Record<string, string>;
  visual: Record<string, unknown>;
  decorations: Array<Record<string, unknown>>;
  roads: { visual: Array<Record<string, unknown>>; strategic: Array<Record<string, unknown>> };
  regions: { items: Array<Record<string, unknown>>; cols: number; rows: number; cellIds: string };
  pois: Array<Record<string, unknown>>;
};

export type WorldMapDiagnostic = { severity: "error" | "warning"; code: string; message: string };

export class WorldMapAuthoringError extends Error {
  constructor(message: string, readonly status: number, readonly code: string, readonly diagnostics: WorldMapDiagnostic[] = []) {
    super(message);
    this.name = "WorldMapAuthoringError";
  }
}

const EMPTY_DESIGN = (worldId: string, config: Awaited<ReturnType<typeof getWorldConfig>>, baseHash: string): WorldMapDesignDocument => ({
  schemaVersion: WORLD_MAP_DRAFT_SCHEMA_VERSION,
  worldId,
  baseHash,
  generator: { seed: config.map.terrainSeed, preset: config.map.terrainPreset, version: WORLD_TERRAIN_GENERATOR_VERSION, hash: WORLD_TERRAIN_GENERATOR_HASH },
  terrainPatches: {},
  visual: {},
  decorations: [],
  roads: { visual: [], strategic: [] },
  regions: { items: [], cols: 0, rows: 0, cellIds: "" },
  pois: [],
});

function stableJson(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(stableJson).join(",")}]`;
  if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return `{${Object.keys(record).sort().map((key) => `${JSON.stringify(key)}:${stableJson(record[key])}`).join(",")}}`;
  }
  return JSON.stringify(value) ?? "null";
}

function sha256(value: unknown): string {
  return createHash("sha256").update(stableJson(value)).digest("hex");
}

export async function resolveWorldMapId(worldId?: string): Promise<string> {
  if (worldId) return worldId;
  const world = await prisma.world.findFirst({ where: { status: "ACTIVE" }, orderBy: { sortOrder: "asc" }, select: { id: true } });
  return world?.id ?? "default";
}

export async function getWorldMapBaseHash(worldId: string): Promise<string> {
  const [world, config, design] = await Promise.all([
    prisma.world.findUnique({ where: { id: worldId }, select: { config: true } }),
    getWorldConfig(worldId),
    prisma.worldMapDesign.findUnique({ where: { worldId }, select: { activeHash: true } }),
  ]);
  if (!world) throw new WorldMapAuthoringError("No existe el mundo seleccionado.", 404, "WORLD_NOT_FOUND");
  return sha256({
    worldId,
    map: {
      seed: config.map.terrainSeed,
      preset: config.map.terrainPreset,
      generatorVersion: WORLD_TERRAIN_GENERATOR_VERSION,
      generatorHash: WORLD_TERRAIN_GENERATOR_HASH,
      cols: config.map.terrainCols,
      rows: config.map.terrainRows,
      width: config.map.width,
      height: config.map.height,
    },
    activeDesignHash: design?.activeHash ?? "",
  });
}

export async function getWorldMapAuthoringSnapshot(worldId: string) {
  const [world, config, design, baseHash, cities, camps] = await Promise.all([
    prisma.world.findUnique({ where: { id: worldId }, select: { id: true, slug: true, name: true, status: true } }),
    getWorldConfig(worldId),
    prisma.worldMapDesign.findUnique({ where: { worldId } }),
    getWorldMapBaseHash(worldId),
    prisma.city.findMany({ where: { worldId }, select: { id: true, name: true, race: true, power: true, posX: true, posY: true }, orderBy: { createdAt: "asc" } }),
    prisma.barbarianCamp.findMany({ where: { worldId, status: "ACTIVE" }, select: { id: true, name: true, level: true, archetype: true, posX: true, posY: true, status: true } }),
  ]);
  if (!world) throw new WorldMapAuthoringError("No existe el mundo seleccionado.", 404, "WORLD_NOT_FOUND");
  const activeData = design?.data as unknown as Partial<WorldMapDesignDocument> | undefined;
  const draft = activeData ? { ...EMPTY_DESIGN(worldId, config, baseHash), ...activeData, worldId, baseHash } : EMPTY_DESIGN(worldId, config, baseHash);
  const cityIds = cities.map((city) => city.id);
  const campIds = camps.map((camp) => camp.id);
  const [battles, barbarianBattles, barbarianMoves, barbarianAttacks, barbarianDuels, barbarianTrades, caravans] = await Promise.all([
    cityIds.length ? prisma.battle.findMany({ where: { status: { in: ["MARCHING", "RETURNING"] }, OR: [{ attackerCityId: { in: cityIds } }, { defenderCityId: { in: cityIds } }] }, orderBy: { startedAt: "desc" }, take: 500, select: { id: true, attackerCityId: true, defenderCityId: true, status: true, terrainSnapshot: true } }) : [],
    cityIds.length ? prisma.barbarianBattle.findMany({ where: { status: { in: ["MARCHING", "RETURNING"] }, attackerCityId: { in: cityIds } }, orderBy: { startedAt: "desc" }, take: 500, select: { id: true, attackerCityId: true, targetCampId: true, status: true, terrainSnapshot: true } }) : [],
    campIds.length ? prisma.barbarianMove.findMany({ where: { status: { in: ["MARCHING", "RETURNING"] }, campId: { in: campIds } }, orderBy: { startedAt: "desc" }, take: 500, select: { id: true, fromX: true, fromY: true, toX: true, toY: true, status: true } }) : [],
    campIds.length ? prisma.barbarianAttack.findMany({ where: { status: { in: ["MARCHING", "RETURNING"] }, campId: { in: campIds } }, orderBy: { startedAt: "desc" }, take: 500, select: { id: true, campId: true, targetCityId: true, status: true, terrainSnapshot: true } }) : [],
    campIds.length ? prisma.barbarianDuel.findMany({ where: { status: "MARCHING", OR: [{ attackerCampId: { in: campIds } }, { defenderCampId: { in: campIds } }] }, orderBy: { startedAt: "desc" }, take: 300, select: { id: true, attackerCampId: true, defenderCampId: true, status: true, terrainSnapshot: true } }) : [],
    campIds.length ? prisma.barbarianCampTrade.findMany({ where: { status: { in: ["MARCHING", "RETURNING"] }, OR: [{ fromCampId: { in: campIds } }, { toCampId: { in: campIds } }] }, orderBy: { startedAt: "desc" }, take: 300, select: { id: true, fromCampId: true, toCampId: true, status: true, terrainSnapshot: true } }) : [],
    cityIds.length ? prisma.tradeCaravan.findMany({ where: { status: { in: ["MARCHING", "RETURNING"] }, OR: [{ senderCityId: { in: cityIds } }, { recipientCityId: { in: cityIds } }] }, orderBy: { startedAt: "desc" }, take: 500, select: { id: true, senderCityId: true, recipientCityId: true, status: true, terrainSnapshot: true } }) : [],
  ]);
  const cityById = new Map(cities.map((city) => [city.id, city]));
  const campById = new Map(camps.map((camp) => [camp.id, camp]));
  const safePath = (snapshot: unknown, from: { posX: number; posY: number }, to: { posX: number; posY: number }) => {
    const path = snapshot && typeof snapshot === "object" ? (snapshot as Record<string, unknown>).path : null;
    if (Array.isArray(path) && path.length >= 2 && path.length <= 2_000 && path.every((point) => point && typeof point === "object" && numeric((point as Record<string, unknown>).x, -config.map.width / 2, config.map.width / 2) && numeric((point as Record<string, unknown>).y, -config.map.height / 2, config.map.height / 2))) return path;
    return [{ x: from.posX, y: from.posY }, { x: to.posX, y: to.posY }];
  };
  const movements: Array<Record<string, unknown>> = [];
  for (const row of battles) { const from = cityById.get(row.attackerCityId), to = cityById.get(row.defenderCityId); if (from && to) movements.push({ id: row.id, kind: "PVP", status: row.status, points: safePath(row.terrainSnapshot, from, to) }); }
  for (const row of barbarianBattles) { const from = cityById.get(row.attackerCityId), to = campById.get(row.targetCampId); if (from && to) movements.push({ id: row.id, kind: "PVE", status: row.status, points: safePath(row.terrainSnapshot, from, to) }); }
  for (const row of barbarianMoves) movements.push({ id: row.id, kind: "BARBARIAN", status: row.status, points: [{ x: row.fromX, y: row.fromY }, { x: row.toX, y: row.toY }] });
  for (const row of barbarianAttacks) { const from = campById.get(row.campId), to = cityById.get(row.targetCityId); if (from && to) movements.push({ id: row.id, kind: "BARBARIAN_ATTACK", status: row.status, points: safePath(row.terrainSnapshot, from, to) }); }
  for (const row of barbarianDuels) { const from = campById.get(row.attackerCampId), to = campById.get(row.defenderCampId); if (from && to) movements.push({ id: row.id, kind: "BARBARIAN", status: row.status, points: safePath(row.terrainSnapshot, from, to) }); }
  for (const row of barbarianTrades) { const from = campById.get(row.fromCampId), to = campById.get(row.toCampId); if (from && to) movements.push({ id: row.id, kind: "TRADE", status: row.status, points: safePath(row.terrainSnapshot, from, to) }); }
  for (const row of caravans) { const from = cityById.get(row.senderCityId), to = cityById.get(row.recipientCityId); if (from && to) movements.push({ id: row.id, kind: "TRADE", status: row.status, points: safePath(row.terrainSnapshot, from, to) }); }
  return {
    world,
    config,
    baseHash,
    activeHash: design?.activeHash ?? "",
    design: draft,
    references: { cities, camps, movements },
  };
}

function requireRecord(value: unknown, field: string): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new WorldMapAuthoringError(`${field} debe ser un objeto.`, 400, "INVALID_DRAFT");
  return value as Record<string, unknown>;
}

function numeric(value: unknown, min: number, max: number): value is number {
  return typeof value === "number" && Number.isFinite(value) && value >= min && value <= max;
}

function normalizedDraft(input: unknown, expectedWorldId?: string): WorldMapDesignDocument {
  let inputBytes = 0;
  try { inputBytes = Buffer.byteLength(JSON.stringify(input) ?? ""); } catch { inputBytes = MAX_DRAFT_BYTES + 1; }
  if (inputBytes > MAX_DRAFT_BYTES) throw new WorldMapAuthoringError("El borrador supera el máximo de 16 MiB.", 413, "DRAFT_TOO_LARGE");
  const raw = requireRecord(input, "draft");
  if (raw.schemaVersion !== WORLD_MAP_DRAFT_SCHEMA_VERSION) throw new WorldMapAuthoringError("La versión del borrador no es compatible.", 400, "DRAFT_VERSION_UNSUPPORTED");
  if (typeof raw.worldId !== "string" || raw.worldId.length < 1 || raw.worldId.length > 128) throw new WorldMapAuthoringError("El borrador no tiene un worldId válido.", 400, "INVALID_DRAFT");
  if (expectedWorldId && raw.worldId !== expectedWorldId) throw new WorldMapAuthoringError("El borrador pertenece a otro mundo.", 400, "WORLD_ID_MISMATCH");
  if (typeof raw.baseHash !== "string" || raw.baseHash.length !== 64) throw new WorldMapAuthoringError("El borrador no contiene la huella base del mundo.", 400, "INVALID_DRAFT");

  const generator = requireRecord(raw.generator, "generator");
  if (!numeric(generator.seed, 0, 0xffff_ffff) || !Number.isInteger(generator.seed)) throw new WorldMapAuthoringError("La semilla debe ser un entero de 32 bits sin signo.", 400, "INVALID_SEED");
  if (typeof generator.preset !== "string" || !WORLD_TERRAIN_PRESET_IDS.includes(generator.preset as never)) throw new WorldMapAuthoringError("El preset no existe en WorldTerrain V3.", 400, "INVALID_PRESET");
  if ((generator.version !== undefined && generator.version !== WORLD_TERRAIN_GENERATOR_VERSION) || (generator.hash !== undefined && generator.hash !== WORLD_TERRAIN_GENERATOR_HASH)) throw new WorldMapAuthoringError("El borrador se creó con otra versión del generador. Regenerá la preview desde el World Designer.", 409, "GENERATOR_VERSION_CONFLICT");

  const terrainPatches = requireRecord(raw.terrainPatches ?? {}, "terrainPatches");
  const visual = requireRecord(raw.visual ?? {}, "visual");
  const roads = requireRecord(raw.roads ?? {}, "roads");
  const regions = requireRecord(raw.regions ?? {}, "regions");
  const decorations = Array.isArray(raw.decorations) ? raw.decorations : [];
  const pois = Array.isArray(raw.pois) ? raw.pois : [];
  if (decorations.length > MAX_DECORATIONS) throw new WorldMapAuthoringError("El borrador supera el límite de decoración.", 413, "DRAFT_TOO_LARGE");
  if (pois.length > MAX_POIS) throw new WorldMapAuthoringError("El borrador supera el límite de puntos de interés.", 413, "DRAFT_TOO_LARGE");

  const result: WorldMapDesignDocument = {
    schemaVersion: WORLD_MAP_DRAFT_SCHEMA_VERSION,
    worldId: raw.worldId,
    baseHash: raw.baseHash,
    generator: { seed: generator.seed, preset: normalizeWorldTerrainPreset(generator.preset), version: WORLD_TERRAIN_GENERATOR_VERSION, hash: WORLD_TERRAIN_GENERATOR_HASH },
    terrainPatches: {},
    visual: { ...visual },
    decorations: decorations as Array<Record<string, unknown>>,
    roads: {
      visual: Array.isArray(roads.visual) ? roads.visual as Array<Record<string, unknown>> : [],
      strategic: Array.isArray(roads.strategic) ? roads.strategic as Array<Record<string, unknown>> : [],
    },
    regions: {
      items: Array.isArray(regions.items) ? regions.items as Array<Record<string, unknown>> : [],
      cols: numeric(regions.cols, 1, 2048) ? regions.cols : 0,
      rows: numeric(regions.rows, 1, 2048) ? regions.rows : 0,
      cellIds: typeof regions.cellIds === "string" ? regions.cellIds : "",
    },
    pois: pois as Array<Record<string, unknown>>,
  };
  if (Object.keys(terrainPatches).length > 1_000) throw new WorldMapAuthoringError("El borrador contiene demasiados chunks editados.", 413, "DRAFT_TOO_LARGE");
  for (const [key, encoded] of Object.entries(terrainPatches)) {
    if (!/^(0|[1-9]\d*),(0|[1-9]\d*)$/.test(key) || typeof encoded !== "string" || encoded.length === 0 || encoded.length > 50_000 || !isCanonicalBase64(encoded)) throw new WorldMapAuthoringError("Hay un parche de terreno inválido.", 400, "INVALID_TERRAIN_PATCH");
    result.terrainPatches[key] = encoded;
  }
  if (result.roads.visual.length + result.roads.strategic.length > MAX_ROADS) throw new WorldMapAuthoringError("El borrador supera el límite de rutas.", 413, "DRAFT_TOO_LARGE");
  if (result.regions.items.length > MAX_REGIONS) throw new WorldMapAuthoringError("El borrador supera el límite de regiones.", 413, "DRAFT_TOO_LARGE");
  const visualLayers = requireRecord(result.visual.layers ?? {}, "visual.layers");
  const allowedLayers = new Set(["terrain", "water", "roads", "movements", "regions", "pois", "decorations", "cities", "camps"]);
  for (const [layer, enabled] of Object.entries(visualLayers)) if (!allowedLayers.has(layer) || typeof enabled !== "boolean") throw new WorldMapAuthoringError(`La capa visual ${layer} no es válida.`, 400, "INVALID_VISUAL_LAYER");
  if (result.visual.dayHour !== undefined && !numeric(result.visual.dayHour, 0, 24)) throw new WorldMapAuthoringError("La hora de presentación debe estar entre 0 y 24.", 400, "INVALID_PRESENTATION");
  if (result.visual.ambientEnergy !== undefined && !numeric(result.visual.ambientEnergy, 0.1, 3)) throw new WorldMapAuthoringError("La luz ambiente debe estar entre 0.1 y 3.", 400, "INVALID_PRESENTATION");
  return result;
}

function isCanonicalBase64(value: string): boolean {
  if (value.length % 4 !== 0 || !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(value)) return false;
  return Buffer.from(value, "base64").toString("base64") === value;
}

function pointCoordinates(point: unknown): { x: number; y: number } | null {
  if (Array.isArray(point) && point.length >= 2 && typeof point[0] === "number" && Number.isFinite(point[0]) && typeof point[1] === "number" && Number.isFinite(point[1])) return { x: point[0], y: point[1] };
  if (!point || typeof point !== "object" || Array.isArray(point)) return null;
  const record = point as Record<string, unknown>;
  return typeof record.x === "number" && Number.isFinite(record.x) && typeof record.y === "number" && Number.isFinite(record.y) ? { x: record.x, y: record.y } : null;
}

export function applyWorldMapStrategicRoads<T extends { cellsCode: Uint8Array; cols: number; rows: number; width: number; height: number }>(terrain: T, design: WorldMapDesignDocument): T {
  if (!design.roads.strategic.length) return terrain;
  const cellsCode = terrain.cellsCode.slice();
  const paint = (x: number, y: number) => {
    const col = Math.max(0, Math.min(terrain.cols - 1, Math.floor(((x + terrain.width / 2) / terrain.width) * terrain.cols)));
    const row = Math.max(0, Math.min(terrain.rows - 1, Math.floor(((y + terrain.height / 2) / terrain.height) * terrain.rows)));
    const index = row * terrain.cols + col;
    if (cellsCode[index] !== 3 && cellsCode[index] !== 2) cellsCode[index] = 4;
  };
  for (const road of design.roads.strategic) {
    const points = Array.isArray(road.points) ? road.points : [];
    for (let i = 1; i < points.length; i++) {
      const a = pointCoordinates(points[i - 1]), b = pointCoordinates(points[i]);
      if (!a || !b) continue;
      const cellWidth = terrain.width / terrain.cols, cellHeight = terrain.height / terrain.rows;
      const steps = Math.max(1, Math.ceil(Math.max(Math.abs(b.x - a.x) / cellWidth, Math.abs(b.y - a.y) / cellHeight) * 2));
      for (let step = 0; step <= steps; step++) { const t = step / steps; paint(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t); }
    }
  }
  return { ...terrain, cellsCode };
}

export function validateWorldMapStrategicRoads(terrain: { cellsCode: Uint8Array; cols: number; rows: number; width: number; height: number }, design: WorldMapDesignDocument): WorldMapDiagnostic[] {
  const diagnostics: WorldMapDiagnostic[] = [];
  for (const road of design.roads.strategic) {
    const points = Array.isArray(road.points) ? road.points : [];
    for (let i = 1; i < points.length; i++) {
      const a = pointCoordinates(points[i - 1]), b = pointCoordinates(points[i]);
      if (!a || !b) continue;
      const steps = Math.max(1, Math.ceil(Math.max(Math.abs(b.x - a.x) / (terrain.width / terrain.cols), Math.abs(b.y - a.y) / (terrain.height / terrain.rows)) * 2));
      let blocked = false;
      for (let step = 0; step <= steps; step++) {
        const t = step / steps, x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t;
        const col = Math.max(0, Math.min(terrain.cols - 1, Math.floor(((x + terrain.width / 2) / terrain.width) * terrain.cols)));
        const row = Math.max(0, Math.min(terrain.rows - 1, Math.floor(((y + terrain.height / 2) / terrain.height) * terrain.rows)));
        const code = terrain.cellsCode[row * terrain.cols + col];
        if (code === 2 || code === 3) { blocked = true; break; }
      }
      if (blocked) diagnostics.push({ severity: "error", code: "STRATEGIC_ROAD_BLOCKED", message: `La ruta estratégica ${road.id} cruza montaña o agua; usa una ruta visual o redibújala sobre terreno transitable.` });
    }
  }
  return diagnostics;
}

export function validateWorldMapDocument(input: unknown, worldId: string, cols: number, rows: number, width: number, height: number): { document: WorldMapDesignDocument; diagnostics: WorldMapDiagnostic[] } {
  const document = normalizedDraft(input, worldId);
  const diagnostics: WorldMapDiagnostic[] = [];
  const chunkCols = Math.ceil(cols / WORLD_MAP_CHUNK_CELLS);
  const chunkRows = Math.ceil(rows / WORLD_MAP_CHUNK_CELLS);
  let changedCells = 0;
  for (const [key, encoded] of Object.entries(document.terrainPatches)) {
    const [cx, cy] = key.split(",").map(Number);
    if (cx >= chunkCols || cy >= chunkRows) throw new WorldMapAuthoringError(`El parche ${key} está fuera del terreno.`, 400, "PATCH_OUT_OF_BOUNDS");
    const data = Buffer.from(encoded, "base64");
    if (data.length % PATCH_RECORD_BYTES !== 0 || data.length > WORLD_MAP_CHUNK_CELLS * WORLD_MAP_CHUNK_CELLS * PATCH_RECORD_BYTES) throw new WorldMapAuthoringError(`El parche ${key} tiene un formato inválido.`, 400, "INVALID_TERRAIN_PATCH");
    const seen = new Set<number>();
    for (let offset = 0; offset < data.length; offset += PATCH_RECORD_BYTES) {
      const localIndex = data.readUInt16LE(offset);
      const mask = data[offset + 2];
      if (localIndex >= WORLD_MAP_CHUNK_CELLS * WORLD_MAP_CHUNK_CELLS || mask === 0 || (mask & 0xe0) !== 0 || seen.has(localIndex)) throw new WorldMapAuthoringError(`El parche ${key} contiene celdas repetidas o inválidas.`, 400, "INVALID_TERRAIN_PATCH");
      const col = cx * WORLD_MAP_CHUNK_CELLS + localIndex % WORLD_MAP_CHUNK_CELLS;
      const row = cy * WORLD_MAP_CHUNK_CELLS + Math.floor(localIndex / WORLD_MAP_CHUNK_CELLS);
      if (col >= cols || row >= rows) throw new WorldMapAuthoringError(`El parche ${key} toca una celda fuera del mapa.`, 400, "PATCH_OUT_OF_BOUNDS");
      if ((mask & 1) !== 0 && data[offset + 3] > 12) throw new WorldMapAuthoringError("El parche contiene un bioma que WorldTerrain V3 no reconoce.", 400, "INVALID_TERRAIN_KIND");
      seen.add(localIndex);
      changedCells++;
    }
  }

  for (const collection of [document.roads.visual, document.roads.strategic]) {
    for (const road of collection) {
      if (typeof road.id !== "string" || road.id.length < 1 || road.id.length > 160 || !Array.isArray(road.points) || road.points.length < 2 || road.points.length > 20_000) throw new WorldMapAuthoringError("Cada camino necesita un ID y al menos dos puntos.", 400, "INVALID_ROAD");
      if (road.kind !== undefined && road.kind !== "TRAIL" && road.kind !== "KING'S_ROAD") throw new WorldMapAuthoringError(`El camino ${road.id} usa un tipo no reconocido.`, 400, "INVALID_ROAD_KIND");
      for (const point of road.points) {
        const pointRecord = point && typeof point === "object" && !Array.isArray(point) ? point as Record<string, unknown> : null;
        const x = pointRecord ? pointRecord.x : Array.isArray(point) ? point[0] : undefined;
        const y = pointRecord ? pointRecord.y : Array.isArray(point) ? point[1] : undefined;
        if (!numeric(x, -width / 2, width / 2) || !numeric(y, -height / 2, height / 2)) throw new WorldMapAuthoringError(`El camino ${road.id} tiene un punto fuera del mundo.`, 400, "ROAD_OUT_OF_BOUNDS");
      }
    }
  }
  const ids = new Set<string>();
  for (const item of [...document.decorations, ...document.pois, ...document.roads.visual, ...document.roads.strategic, ...document.regions.items]) {
    if (typeof item.id !== "string" || !item.id.trim() || item.id.length > 160 || ids.has(item.id)) throw new WorldMapAuthoringError("Los objetos del diseño necesitan IDs únicos y estables.", 400, "DUPLICATE_ENTITY_ID");
    ids.add(item.id);
  }
  const decorationKinds = new Set(["broadleaf", "pine", "rock", "bush", "grass"]);
  for (const item of document.decorations) {
    if (typeof item.kind !== "string" || !decorationKinds.has(item.kind)) throw new WorldMapAuthoringError("El diseño incluye un tipo de decoración que no existe en el catálogo.", 400, "INVALID_DECORATION_KIND");
    if (item.scale !== undefined && !numeric(item.scale, 0.1, 10)) throw new WorldMapAuthoringError("La escala de la decoración debe estar entre 0.1 y 10.", 400, "INVALID_TRANSFORM");
    if (item.rotation !== undefined && !numeric(item.rotation, -36000, 36000)) throw new WorldMapAuthoringError("La rotación de la decoración está fuera de rango.", 400, "INVALID_TRANSFORM");
  }
  const poiTypes = new Set(["RUINS", "PEAK", "RESOURCE", "HARBOR", "LAKE", "RANGE", "CAPE", "BAY", "MOUNTAIN_PASS", "RIVER_CROSSING", "FERTILE_VALLEY", "NATURAL_HARBOR", "RESOURCE_DEPOSIT"]);
  for (const item of [...document.decorations, ...document.pois]) {
    if (typeof item.id !== "string" || !numeric(item.x, -width / 2, width / 2) || !numeric(item.y, -height / 2, height / 2)) throw new WorldMapAuthoringError("Hay decoración o un POI con coordenadas fuera del mundo.", 400, "ENTITY_OUT_OF_BOUNDS");
  }
  for (const item of document.pois) {
    if (typeof item.type !== "string" || !poiTypes.has(item.type)) throw new WorldMapAuthoringError("El borrador contiene un tipo de POI no reconocido.", 400, "INVALID_POI_TYPE");
    if (typeof item.name !== "string" || item.name.length < 1 || item.name.length > 120) throw new WorldMapAuthoringError("Cada POI debe tener un nombre de hasta 120 caracteres.", 400, "INVALID_POI_NAME");
    if (item.scale !== undefined && !numeric(item.scale, 0.1, 10)) throw new WorldMapAuthoringError("La escala del POI debe estar entre 0.1 y 10.", 400, "INVALID_TRANSFORM");
    if (item.rotation !== undefined && !numeric(item.rotation, -36000, 36000)) throw new WorldMapAuthoringError("La rotación del POI está fuera de rango.", 400, "INVALID_TRANSFORM");
  }
  for (const region of document.regions.items) {
    if (typeof region.name !== "string" || region.name.length < 1 || region.name.length > 120 || !numeric(region.centroidX, -width / 2, width / 2) || !numeric(region.centroidY, -height / 2, height / 2)) throw new WorldMapAuthoringError("Una región tiene nombre o centroide inválido.", 400, "INVALID_REGION");
  }
  if (document.regions.cellIds) {
    if (!isCanonicalBase64(document.regions.cellIds)) throw new WorldMapAuthoringError("La capa de regiones no es base64 válida.", 400, "INVALID_REGION_GRID");
    const ids = Buffer.from(document.regions.cellIds, "base64");
    if (!document.regions.cols || !document.regions.rows || ids.length !== document.regions.cols * document.regions.rows) throw new WorldMapAuthoringError("La capa de regiones no coincide con las dimensiones declaradas.", 400, "REGION_GRID_SIZE_MISMATCH");
    for (const regionId of ids) if (regionId !== 255 && !document.regions.items.length) throw new WorldMapAuthoringError("La capa de regiones tiene celdas asignadas pero no define regiones.", 400, "REGION_WITHOUT_METADATA");
  }
  if (changedCells > cols * rows) throw new WorldMapAuthoringError("El borrador tiene más celdas editadas que celdas en el mundo.", 400, "INVALID_TERRAIN_PATCH");
  diagnostics.push({ severity: "warning", code: "CITY_POSITIONS_READ_ONLY", message: "Las posiciones estratégicas de ciudades y campamentos se conservarán; su altura visual se ajustará al terreno." });
  return { document, diagnostics };
}

export function applyWorldMapTerrainPatches<T extends {
  cellsCode: Uint8Array; heights: Uint8Array; riverFlow: Uint8Array; lakeMask: Uint8Array; moisture: Uint8Array;
  cols: number; rows: number;
}>(terrain: T, design: WorldMapDesignDocument): T {
  if (Object.keys(design.terrainPatches).length === 0) return terrain;
  const result = {
    ...terrain,
    cellsCode: terrain.cellsCode.slice(),
    heights: terrain.heights.slice(),
    riverFlow: terrain.riverFlow.slice(),
    lakeMask: terrain.lakeMask.slice(),
    moisture: terrain.moisture.slice(),
  };
  const arrays = [result.cellsCode, result.heights, result.riverFlow, result.lakeMask, result.moisture];
  for (const [key, encoded] of Object.entries(design.terrainPatches)) {
    const [cx, cy] = key.split(",").map(Number);
    const data = Buffer.from(encoded, "base64");
    for (let offset = 0; offset < data.length; offset += PATCH_RECORD_BYTES) {
      const localIndex = data.readUInt16LE(offset);
      const col = cx * WORLD_MAP_CHUNK_CELLS + localIndex % WORLD_MAP_CHUNK_CELLS;
      const row = cy * WORLD_MAP_CHUNK_CELLS + Math.floor(localIndex / WORLD_MAP_CHUNK_CELLS);
      const index = row * terrain.cols + col;
      const mask = data[offset + 2];
      for (let layer = 0; layer < 5; layer++) if ((mask & (1 << layer)) !== 0) arrays[layer][index] = data[offset + 3 + layer];
    }
  }
  return result;
}

export async function loadActiveWorldMapDesign(worldId?: string) {
  const resolvedId = await resolveWorldMapId(worldId);
  const [row, config] = await Promise.all([
    prisma.worldMapDesign.findUnique({ where: { worldId: resolvedId } }),
    getWorldConfig(resolvedId),
  ]);
  if (!row) return { worldId: resolvedId, activeHash: "", design: EMPTY_DESIGN(resolvedId, config, "") };
  const data = row.data as unknown as WorldMapDesignDocument;
  return { worldId: resolvedId, activeHash: row.activeHash, design: data };
}

export async function applyWorldMapDesign(worldId: string, input: unknown) {
  const [world, config, currentDesign] = await Promise.all([
    prisma.world.findUnique({ where: { id: worldId } }),
    getWorldConfig(worldId),
    prisma.worldMapDesign.findUnique({ where: { worldId } }),
  ]);
  if (!world) throw new WorldMapAuthoringError("No existe el mundo seleccionado.", 404, "WORLD_NOT_FOUND");
  const actualBaseHash = await getWorldMapBaseHash(worldId);
  const checked = validateWorldMapDocument(input, worldId, config.map.terrainCols, config.map.terrainRows, config.map.width, config.map.height);
  if (checked.document.baseHash !== actualBaseHash) throw new WorldMapAuthoringError("El mundo activo cambió desde que abriste este borrador. Recargá los datos antes de aplicarlo.", 409, "WORLD_BASE_CONFLICT");

  const nextConfig = JSON.parse(JSON.stringify(world.config ?? {})) as Record<string, any>;
  nextConfig.map = { ...(nextConfig.map ?? {}), terrainSeed: checked.document.generator.seed, terrainPreset: checked.document.generator.preset };
  const nextDocument = { ...checked.document, baseHash: "" };
  const activeHash = sha256(nextDocument);
  const previousData = currentDesign ? { exists: true, activeHash: currentDesign.activeHash, data: currentDesign.data } : { exists: false };

  try {
  await prisma.$transaction(async (tx) => {
    const [latestWorld, latestDesign] = await Promise.all([
      tx.world.findUnique({ where: { id: worldId }, select: { config: true } }),
      tx.worldMapDesign.findUnique({ where: { worldId }, select: { activeHash: true } }),
    ]);
    if (!latestWorld || (latestDesign?.activeHash ?? "") !== (currentDesign?.activeHash ?? "") || stableJson(latestWorld.config) !== stableJson(world.config)) {
      throw new WorldMapAuthoringError("El mundo activo cambió mientras se validaba el borrador. Recargá los datos antes de aplicarlo.", 409, "WORLD_BASE_CONFLICT");
    }
    await tx.worldMapDesignBackup.create({
      data: { id: randomUUID(), worldId, activeHash: currentDesign?.activeHash ?? "", previousConfig: world.config as object, previousData },
    });
    await tx.world.update({ where: { id: worldId }, data: { config: nextConfig } });
    await tx.worldMapDesign.upsert({
      where: { worldId },
      create: { worldId, schemaVersion: WORLD_MAP_DRAFT_SCHEMA_VERSION, activeHash, data: nextDocument as object },
      update: { schemaVersion: WORLD_MAP_DRAFT_SCHEMA_VERSION, activeHash, data: nextDocument as object },
    });
    const stale = await tx.worldMapDesignBackup.findMany({ where: { worldId }, orderBy: { createdAt: "desc" }, skip: BACKUP_LIMIT, select: { id: true } });
    if (stale.length) await tx.worldMapDesignBackup.deleteMany({ where: { id: { in: stale.map((item) => item.id) } } });
  }, { isolationLevel: "Serializable" });
  } catch (error) {
    if (error instanceof WorldMapAuthoringError) throw error;
    if (error && typeof error === "object" && "code" in error && (error as { code?: string }).code === "P2034") {
      throw new WorldMapAuthoringError("Otra aplicación actualizó el mundo al mismo tiempo. El borrador local se conservó; recargá el mundo y volvé a aplicar.", 409, "WORLD_BASE_CONFLICT");
    }
    throw error;
  }
  return { activeHash, baseHash: await getWorldMapBaseHash(worldId), diagnostics: checked.diagnostics };
}

export async function restoreLastWorldMapDesignBackup(worldId: string) {
  const backup = await prisma.worldMapDesignBackup.findFirst({ where: { worldId }, orderBy: { createdAt: "desc" } });
  if (!backup) throw new WorldMapAuthoringError("No hay una copia de recuperación para este mundo.", 404, "BACKUP_NOT_FOUND");
  const previous = backup.previousData as { exists?: boolean; activeHash?: string; data?: unknown };
  await prisma.$transaction(async (tx) => {
    await tx.world.update({ where: { id: worldId }, data: { config: backup.previousConfig as object } });
    if (previous.exists && previous.data) {
      await tx.worldMapDesign.upsert({
        where: { worldId },
        create: { worldId, schemaVersion: WORLD_MAP_DRAFT_SCHEMA_VERSION, activeHash: previous.activeHash ?? backup.activeHash, data: previous.data as object },
        update: { schemaVersion: WORLD_MAP_DRAFT_SCHEMA_VERSION, activeHash: previous.activeHash ?? backup.activeHash, data: previous.data as object },
      });
    } else {
      await tx.worldMapDesign.deleteMany({ where: { worldId } });
    }
    await tx.worldMapDesignBackup.delete({ where: { id: backup.id } });
  });
  return getWorldMapAuthoringSnapshot(worldId);
}
