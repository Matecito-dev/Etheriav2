import { Hono, type Context } from 'hono';
import { zValidator } from '@hono/zod-validator';
import { z } from 'zod';
import { db, COLLECTIONS } from '../infrastructure/matecito.js';
import { getSeasonState, initializeSeasonState, advanceSeason } from '../domain/seasons.js';
import { LOCAL_WORLD_ZONE_CONFIGS, resolveWorldZone } from '../domain/worldZoneConfigData.js';
import { getWorldConfig } from '../domain/worldConfig.js';
import { getSeasonDurationHours, LOCAL_SEASON_CONFIG } from '../domain/seasonConfigData.js';
import type { Season, WorldZoneSnapshot, UnitType } from '@etheria/shared';
import { getAllActiveCamps, getBarbarianCampDetail, fetchCurrentSeasonState } from '../domain/barbarians.js';
import { requireAdmin } from '../infrastructure/adminMiddleware.js';
import { calculateEstimatedReward } from '../domain/barbarianRewardConfigData.js';
import {
  getWinterPressureSummary,
  DEFAULT_WINTER_PRESSURE_CONFIG,
  ZONE_WINTER_INTENSITY,
} from '../domain/winterPressure.js';
import { AttackBarbarianRequestSchema } from '@etheria/shared';
import { ScoutTargetRequestSchema } from '@etheria/shared';
import { requireMatecitoAuth } from '../infrastructure/authMiddleware.js';
import { calculateWorldMovementTerrainProfile } from '../domain/worldMovementTerrain.js';
import { ensureWorldTerrain, invalidateWorldTerrain, serializeTerrain3dBinary as encodeTerrain3dBinary, serializeTerrainForApi } from '../domain/worldTerrainRuntime.js';
import { renderTileRaw, renderOverviewRaw, type TerrainSource } from '../domain/terrainRender.js';
import { initTileStore, tileStoreVersion, readTile, writeTile, readOverview, writeOverview, pruneOldVersions, deleteTileCacheVersion } from '../domain/terrainTileStore.js';
import * as pool from '../domain/tileRenderPool.js';
import { repairWorldEntityPlacements } from '../domain/worldTerrainRepair.js';
import { getUnitStats } from '../domain/units.js';
import { calculateTechBonuses } from '../domain/techs.js';
import { calculateEffectiveProduction } from '../domain/production.js';
import { scoutTarget } from '../domain/scouting.js';
import { listActiveWorlds, getWorldById, ensureDefaultWorld } from '../domain/worldService.js';
import { prisma } from '@etheria/database';
import { generateWorldRoads, type WorldRoad } from '../domain/worldRoads.js';
import { renderRegionBorderPixels } from '../domain/regionBorderRender.js';
import {
  applyWorldMapDesign,
  applyWorldMapStrategicRoads,
  applyWorldMapTerrainPatches,
  getWorldMapAuthoringSnapshot,
  loadActiveWorldMapDesign,
  restoreLastWorldMapDesignBackup,
  validateWorldMapDocument,
  validateWorldMapStrategicRoads,
  WorldMapAuthoringError,
} from '../domain/worldMapAuthoring.js';
import { generateWorldTerrainInWorker, TerrainGenerationAbortedError } from '../domain/worldTerrainGenerationPool.js';
import { normalizeWorldTerrainPreset, WORLD_TERRAIN_PRESET_IDS } from '../domain/worldTerrainPresets.js';
import {
  applyWorldVisualTerrain,
  listWorldVisualTerrainBackups,
  loadWorldVisualTerrainChunk,
  loadWorldVisualTerrainManifest,
  restoreWorldVisualTerrainBackup,
  WorldVisualTerrainError,
} from '../domain/worldVisualTerrain.js';
import { createWorldTerrainManifest, parseWorldTerrainLod, serializeWorldTerrainChunk, validateTerrainChunkCoordinates } from '../domain/worldTerrainChunks.js';
import { pathIntersectsViewport, pointInViewport, validateWorldMapViewport } from '../domain/worldMapSpatial.js';
import { recordTerrainMetric } from '../infrastructure/perfMetrics.js';
import { WORLD_ROAD_TRAFFIC_CELL_SIZE, loadWorldRoadTrafficViewport } from '../domain/worldRoadTraffic.js';
import {
  archiveCamps,
  getPopulationRegionTargets,
  getWorldPopulationAudit,
  previewCampArchive,
  restoreCamps,
  worldPositionToStrategicRegion,
} from '../domain/worldPopulationRegions.js';

const genId = () => crypto.randomUUID();

const CampArchiveRequestSchema = z.object({
  worldId: z.string().min(1).max(128),
  campIds: z.array(z.string().min(1).max(128)).min(1).max(500),
});

export const worldRouter = new Hono();

const worldPreviewCache = new Map<string, { buffer: Buffer; expiresAt: number; version: string }>();
const WORLD_PREVIEW_CACHE_MAX = 4;
const WORLD_PREVIEW_CACHE_TTL_MS = 2 * 60_000;

function authoringErrorResponse(c: Context, error: unknown) {
  if (error instanceof TerrainGenerationAbortedError || c.req.raw.signal.aborted) return new Response(null, { status: 499 });
  if (error instanceof WorldMapAuthoringError) {
    return c.json({ error: error.message, code: error.code, diagnostics: error.diagnostics }, error.status as any);
  }
  console.error('[world-authoring] operation failed', error);
  return c.json({ error: 'No se pudo completar la operación de World Designer.', code: 'WORLD_AUTHORING_FAILED' }, 500);
}

function populationErrorResponse(c: Context, error: unknown) {
  if (error instanceof WorldVisualTerrainError) {
    let details: unknown;
    if (error.code === 'CAMP_ARCHIVE_BLOCKED' || error.code === 'CAMP_RESTORE_CONFLICT') {
      try { details = JSON.parse(error.message); } catch { details = undefined; }
    }
    const message = details ? 'La operación fue bloqueada por referencias activas o conflictos de espacio.' : error.message;
    return c.json({ error: message, code: error.code, ...(details ? { details } : {}) }, error.statusCode as any);
  }
  console.error('[world-population] operation failed', error);
  return c.json({ error: 'No se pudo completar el diagnóstico o la operación de campamentos.', code: 'WORLD_POPULATION_FAILED' }, 500);
}

function rememberWorldPreview(key: string, value: { buffer: Buffer; version: string }) {
  for (const [existingKey, entry] of worldPreviewCache) if (entry.expiresAt <= Date.now()) worldPreviewCache.delete(existingKey);
  worldPreviewCache.delete(key);
  worldPreviewCache.set(key, { ...value, expiresAt: Date.now() + WORLD_PREVIEW_CACHE_TTL_MS });
  while (worldPreviewCache.size > WORLD_PREVIEW_CACHE_MAX) worldPreviewCache.delete(worldPreviewCache.keys().next().value!);
}

async function resolvePlayerMapWorld(userId: string, requestedWorldId?: string | null) {
  const city = await prisma.city.findFirst({
    where: { userId, ...(requestedWorldId ? { worldId: requestedWorldId } : {}) },
    orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    select: { worldId: true },
  });
  return city?.worldId ?? null;
}

const MapFavoriteInputSchema = z.object({
  worldId: z.string().min(1).max(80),
  kind: z.enum(['CITY', 'POI', 'COORDINATE']),
  targetId: z.string().min(1).max(120).optional(),
  x: z.number().finite().optional(),
  y: z.number().finite().optional(),
  label: z.string().trim().max(48).optional(),
}).strict();

class MapFavoriteLimitError extends Error {}

// Search and bookmarks are world-scoped to worlds where the authenticated
// account owns a city. Responses contain only public map identity/coordinates.
worldRouter.get('/map/search', requireMatecitoAuth(), async (c) => {
  const userId = c.get('userId');
  const requestedWorldId = c.req.query('worldId');
  const worldId = await resolvePlayerMapWorld(userId, requestedWorldId);
  if (!worldId) return c.json({ error: 'No tenés una ciudad en el mundo solicitado.', code: 'WORLD_ACCESS_DENIED' }, 403);
  const query = (c.req.query('q') ?? '').trim().slice(0, 64);
  if (query.length < 2) return c.json({ results: [] });
  const kind = (c.req.query('kind') ?? 'all').toUpperCase();
  if (!['ALL', 'CITY', 'ALLIANCE', 'POI', 'COORDINATE'].includes(kind)) {
    return c.json({ error: 'Tipo de búsqueda inválido.', code: 'INVALID_SEARCH_KIND' }, 400);
  }
  const config = await getWorldConfig(worldId);
  const results: Array<Record<string, unknown>> = [];
  const coordinate = query.match(/^\s*(-?\d+(?:\.\d+)?)\s*[,; ]\s*(-?\d+(?:\.\d+)?)\s*$/);
  if ((kind === 'ALL' || kind === 'COORDINATE') && coordinate) {
    const x = Number(coordinate[1]), y = Number(coordinate[2]);
    if (Math.abs(x) <= config.map.width / 2 && Math.abs(y) <= config.map.height / 2) {
      results.push({ kind: 'coordinate', id: `coordinate:${x},${y}`, name: `Coordenada ${x}, ${y}`, x, y });
    }
  }
  if ((kind === 'ALL' || kind === 'CITY') && !coordinate) {
    const cities = await prisma.city.findMany({
      where: { worldId, name: { contains: query, mode: 'insensitive' } },
      orderBy: [{ power: 'desc' }, { name: 'asc' }], take: 25,
      select: { id: true, name: true, posX: true, posY: true, race: true, power: true, userId: true },
    });
    const memberships = cities.length ? await prisma.allianceMember.findMany({
      where: { worldId, userId: { in: [...new Set(cities.map((city) => city.userId))] } },
      select: { userId: true, alliance: { select: { id: true, name: true, tag: true } } },
    }) : [];
    const allianceByUser = new Map(memberships.map((member) => [member.userId, member.alliance]));
    results.push(...cities.map((city) => ({
      kind: 'city', id: city.id, name: city.name, x: city.posX, y: city.posY,
      race: city.race, power: city.power, alliance: allianceByUser.get(city.userId) ?? null,
    })));
  }
  if ((kind === 'ALL' || kind === 'ALLIANCE') && !coordinate && results.length < 40) {
    const alliances = await prisma.alliance.findMany({
      where: { worldId, OR: [
        { name: { contains: query, mode: 'insensitive' } },
        { tag: { contains: query, mode: 'insensitive' } },
      ] },
      orderBy: [{ name: 'asc' }], take: 15,
      select: { id: true, name: true, tag: true, ownerUserId: true, members: { take: 12, select: { userId: true } } },
    });
    const allianceUsers = new Map<string, (typeof alliances)[number]>();
    for (const alliance of alliances) {
      for (const userId of new Set([alliance.ownerUserId, ...alliance.members.map((member) => member.userId)])) {
        allianceUsers.set(userId, alliance);
      }
    }
    const representativeCities = allianceUsers.size ? await prisma.city.findMany({
      where: { worldId, userId: { in: [...allianceUsers.keys()] } },
      orderBy: [{ power: 'desc' }, { id: 'asc' }],
      select: { userId: true, posX: true, posY: true },
    }) : [];
    const representedAlliances = new Set<string>();
    for (const city of representativeCities) {
      const alliance = allianceUsers.get(city.userId);
      if (!alliance || representedAlliances.has(alliance.id)) continue;
      representedAlliances.add(alliance.id);
      results.push({ kind: 'alliance', id: alliance.id, name: alliance.name, tag: alliance.tag, x: city.posX, y: city.posY });
    }
  }
  if ((kind === 'ALL' || kind === 'POI') && !coordinate && results.length < 45) {
    const terrain = await ensureWorldTerrain(worldId);
    const needle = query.toLocaleLowerCase();
    results.push(...terrain.pois.filter((poi) => poi.name.toLocaleLowerCase().includes(needle)).slice(0, 20).map((poi) => ({
      kind: 'poi', id: poi.id, name: poi.name, type: poi.type, x: poi.x, y: poi.y,
    })));
  }
  recordTerrainMetric('map_search', undefined, { mapSearches: 1 });
  return c.json({ worldId, results: results.slice(0, 50) }, 200, { 'Cache-Control': 'private, no-store' });
});

worldRouter.get('/map/favorites', requireMatecitoAuth(), async (c) => {
  const userId = c.get('userId');
  const worldId = await resolvePlayerMapWorld(userId, c.req.query('worldId'));
  if (!worldId) return c.json({ error: 'No tenés una ciudad en el mundo solicitado.', code: 'WORLD_ACCESS_DENIED' }, 403);
  const favorites = await prisma.worldMapFavorite.findMany({
    where: { userId, worldId }, orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    select: { id: true, kind: true, key: true, targetId: true, x: true, y: true, label: true, createdAt: true },
  });
  return c.json({ worldId, favorites }, 200, { 'Cache-Control': 'private, no-store' });
});

worldRouter.post('/map/favorites', requireMatecitoAuth(), zValidator('json', MapFavoriteInputSchema), async (c) => {
  const userId = c.get('userId');
  const input = c.req.valid('json');
  const worldId = await resolvePlayerMapWorld(userId, input.worldId);
  if (!worldId) return c.json({ error: 'No tenés una ciudad en el mundo solicitado.', code: 'WORLD_ACCESS_DENIED' }, 403);
  const config = await getWorldConfig(worldId);
  let x = input.x, y = input.y, targetId = input.targetId ?? null;
  let defaultLabel = input.label ?? '';
  if (input.kind === 'CITY') {
    if (!targetId) return c.json({ error: 'Falta la ciudad a guardar.', code: 'FAVORITE_TARGET_REQUIRED' }, 400);
    const city = await prisma.city.findFirst({ where: { id: targetId, worldId }, select: { name: true, posX: true, posY: true } });
    if (!city) return c.json({ error: 'La ciudad no existe en este mundo.', code: 'FAVORITE_TARGET_NOT_FOUND' }, 404);
    x = city.posX; y = city.posY; defaultLabel ||= city.name;
  } else if (input.kind === 'POI') {
    if (!targetId) return c.json({ error: 'Falta el punto de interés a guardar.', code: 'FAVORITE_TARGET_REQUIRED' }, 400);
    const terrain = await ensureWorldTerrain(worldId);
    const poi = terrain.pois.find((item) => item.id === targetId);
    if (!poi) return c.json({ error: 'El punto de interés no existe en este mundo.', code: 'FAVORITE_TARGET_NOT_FOUND' }, 404);
    x = poi.x; y = poi.y; defaultLabel ||= poi.name;
  } else {
    targetId = null;
    if (x === undefined || y === undefined || Math.abs(x) > config.map.width / 2 || Math.abs(y) > config.map.height / 2) {
      return c.json({ error: 'La coordenada queda fuera de los límites del mundo.', code: 'FAVORITE_COORDINATE_OUT_OF_BOUNDS' }, 400);
    }
    x = Math.round(x * 10) / 10; y = Math.round(y * 10) / 10;
    defaultLabel ||= `Coordenada ${x}, ${y}`;
  }
  const key = input.kind === 'COORDINATE' ? `COORDINATE:${x},${y}` : `${input.kind}:${targetId}`;
  try {
    const favorite = await prisma.$transaction(async (tx) => {
      const where = { userId_worldId_key: { userId, worldId, key } };
      const existing = await tx.worldMapFavorite.findUnique({ where, select: { id: true } });
      if (!existing && await tx.worldMapFavorite.count({ where: { userId, worldId } }) >= 100) throw new MapFavoriteLimitError();
      return tx.worldMapFavorite.upsert({
        where,
        create: { userId, worldId, kind: input.kind, key, targetId, x: x!, y: y!, label: defaultLabel.slice(0, 48) },
        update: { x: x!, y: y!, label: defaultLabel.slice(0, 48) },
        select: { id: true, kind: true, key: true, targetId: true, x: true, y: true, label: true, createdAt: true },
      });
    }, { isolationLevel: 'Serializable' });
    recordTerrainMetric('map_favorite_write', undefined, { mapFavoriteWrites: 1 });
    return c.json({ favorite }, 200, { 'Cache-Control': 'private, no-store' });
  } catch (error) {
    if (error instanceof MapFavoriteLimitError) return c.json({ error: 'Cada mundo permite guardar hasta 100 favoritos.', code: 'FAVORITE_LIMIT_REACHED' }, 409);
    if ((error as any)?.code === 'P2034') return c.json({ error: 'El favorito cambió en paralelo; volvé a intentar.', code: 'FAVORITE_CONFLICT' }, 409);
    throw error;
  }
});

worldRouter.delete('/map/favorites/:id', requireMatecitoAuth(), async (c) => {
  const userId = c.get('userId');
  const worldId = await resolvePlayerMapWorld(userId, c.req.query('worldId'));
  if (!worldId) return c.json({ error: 'No tenés una ciudad en el mundo solicitado.', code: 'WORLD_ACCESS_DENIED' }, 403);
  const deleted = await prisma.worldMapFavorite.deleteMany({ where: { id: c.req.param('id'), userId, worldId } });
  if (!deleted.count) return c.json({ error: 'No existe ese favorito en este mundo.', code: 'FAVORITE_NOT_FOUND' }, 404);
  recordTerrainMetric('map_favorite_delete', undefined, { mapFavoriteDeletes: 1 });
  return c.json({ ok: true });
});

export const worldsRouter = new Hono();

worldRouter.get('/admin/authoring/worlds', requireAdmin(), async (c) => {
  try {
    const worlds = await prisma.world.findMany({
      orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }],
      select: { id: true, slug: true, name: true, status: true, playerCount: true },
    });
    return c.json({ worlds });
  } catch (error) {
    return authoringErrorResponse(c, error);
  }
});

worldRouter.get('/admin/authoring/:worldId', requireAdmin(), async (c) => {
  try {
    return c.json(await getWorldMapAuthoringSnapshot(c.req.param('worldId')));
  } catch (error) {
    return authoringErrorResponse(c, error);
  }
});

worldRouter.post('/admin/authoring/preview', requireAdmin(), async (c) => {
  try {
    const body = await c.req.json().catch(() => ({})) as Record<string, unknown>;
    const draftCandidate = body.draft && typeof body.draft === 'object' ? body.draft as Record<string, unknown> : undefined;
    const worldId = typeof draftCandidate?.worldId === 'string' ? draftCandidate.worldId : typeof body.worldId === 'string' ? body.worldId : '';
    const seed = Number(draftCandidate?.generator && typeof draftCandidate.generator === 'object' ? (draftCandidate.generator as Record<string, unknown>).seed : body.seed);
    const presetValue = typeof (draftCandidate?.generator && typeof draftCandidate.generator === 'object' ? (draftCandidate.generator as Record<string, unknown>).preset : body.preset) === 'string'
      ? String(draftCandidate?.generator && typeof draftCandidate.generator === 'object' ? (draftCandidate.generator as Record<string, unknown>).preset : body.preset) : '';
    if (!worldId || !Number.isInteger(seed) || seed < 0 || seed > 0xffff_ffff || !WORLD_TERRAIN_PRESET_IDS.includes(presetValue as never)) {
      return c.json({ error: 'Elegí un mundo, una semilla uint32 y un preset V3 válido.', code: 'INVALID_PREVIEW_CONFIG' }, 400);
    }
    const world = await prisma.world.findUnique({ where: { id: worldId }, select: { id: true } });
    if (!world) return c.json({ error: 'No existe el mundo seleccionado.', code: 'WORLD_NOT_FOUND' }, 404);
    const config = await getWorldConfig(worldId);
    const preset = normalizeWorldTerrainPreset(presetValue);
    const checkedDraft = draftCandidate ? validateWorldMapDocument(draftCandidate, worldId, config.map.terrainCols, config.map.terrainRows, config.map.width, config.map.height).document : null;
    const key = `${worldId}:${seed}:${preset}:${config.map.terrainCols}x${config.map.terrainRows}:${config.map.width}x${config.map.height}:${checkedDraft ? JSON.stringify([checkedDraft.terrainPatches, checkedDraft.roads.strategic]) : ''}`;
    let preview = worldPreviewCache.get(key);
    if (preview && preview.expiresAt <= Date.now()) {
      worldPreviewCache.delete(key);
      preview = undefined;
    }
    if (preview) recordTerrainMetric('authoring_preview_cache_hit', undefined, { authoringPreviewCacheHits: 1 });
    if (!preview) {
      recordTerrainMetric('authoring_preview_cache_miss', undefined, { authoringPreviewCacheMisses: 1 });
      const generationStarted = performance.now();
      const previewConfig = { ...config, map: { ...config.map, terrainSeed: seed, terrainPreset: preset } };
      const base = await generateWorldTerrainInWorker(previewConfig, preset, c.req.raw.signal);
      const patched = checkedDraft ? applyWorldMapTerrainPatches(base, checkedDraft) : base;
      const generated = checkedDraft && checkedDraft.roads.strategic.length ? applyWorldMapStrategicRoads(patched, checkedDraft) : patched;
      if (c.req.raw.signal.aborted) return new Response(null, { status: 499 });
      preview = { buffer: encodeTerrain3dBinary(generated), expiresAt: 0, version: generated.version };
      recordTerrainMetric('authoring_preview_generate_serialize_ms', performance.now() - generationStarted, {
        authoringPreviewBytes: preview.buffer.byteLength,
      });
      rememberWorldPreview(key, preview);
      preview = worldPreviewCache.get(key)!;
    }
    const bodyBuffer = preview.buffer;
    const bodyBytes = bodyBuffer.buffer.slice(bodyBuffer.byteOffset, bodyBuffer.byteOffset + bodyBuffer.byteLength) as ArrayBuffer;
    return new Response(bodyBytes, {
      headers: {
        'Content-Type': 'application/vnd.etheria.world-terrain',
        'Content-Encoding': 'gzip',
        'Cache-Control': 'no-store',
        'X-Etheria-Terrain-Format': 'EWM3',
        'X-Etheria-Preview-Version': preview.version,
        'Content-Length': String(bodyBuffer.byteLength),
      },
    });
  } catch (error) {
    return authoringErrorResponse(c, error);
  }
});

function authoringEntitySectorScope(document: ReturnType<typeof validateWorldMapDocument>['document'], config: Awaited<ReturnType<typeof getWorldConfig>>) {
  const { width, height, terrainCols: cols, terrainRows: rows, terrainSeed, terrainPreset } = config.map;
  if (document.generator.seed !== terrainSeed || document.generator.preset !== normalizeWorldTerrainPreset(terrainPreset)) return 'all' as const;
  const hasTerrainEdits = Object.keys(document.terrainPatches).length > 0;
  const routePoints = document.roads.strategic.flatMap((road) => Array.isArray(road.points) ? road.points : []);
  if (!hasTerrainEdits && routePoints.length === 0) return 'none' as const;
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  const include = (x: number, y: number) => {
    if (!Number.isFinite(x) || !Number.isFinite(y)) return;
    minX = Math.min(minX, x); minY = Math.min(minY, y);
    maxX = Math.max(maxX, x); maxY = Math.max(maxY, y);
  };
  for (const key of Object.keys(document.terrainPatches)) {
    const [cx, cy] = key.split(',').map(Number);
    const leftCol = Math.min(cols - 1, cx * 64);
    const rightCol = Math.min(cols - 1, (cx + 1) * 64);
    const topRow = Math.min(rows - 1, cy * 64);
    const bottomRow = Math.min(rows - 1, (cy + 1) * 64);
    include(leftCol / (cols - 1) * width - width / 2, topRow / (rows - 1) * height - height / 2);
    include(rightCol / (cols - 1) * width - width / 2, bottomRow / (rows - 1) * height - height / 2);
  }
  for (const point of routePoints) {
    const value = point && typeof point === 'object' && !Array.isArray(point) ? point as Record<string, unknown> : null;
    const x = Number(value ? value.x : Array.isArray(point) ? point[0] : NaN);
    const y = Number(value ? value.y : Array.isArray(point) ? point[1] : NaN);
    include(x, y);
  }
  if (!Number.isFinite(minX) || !Number.isFinite(minY)) return 'none' as const;
  const padX = width * 64 / (cols - 1), padY = height * 64 / (rows - 1);
  const sectorX = (coordinate: number) => Math.max(0, Math.min(Math.ceil(cols / 64) - 1, Math.floor(Math.floor(((coordinate + width / 2) / width) * (cols - 1)) / 64)));
  const sectorY = (coordinate: number) => Math.max(0, Math.min(Math.ceil(rows / 64) - 1, Math.floor(Math.floor(((coordinate + height / 2) / height) * (rows - 1)) / 64)));
  return {
    sectorX: { gte: sectorX(minX - padX), lte: sectorX(maxX + padX) },
    sectorY: { gte: sectorY(minY - padY), lte: sectorY(maxY + padY) },
  };
}

function appendRoadProximityDiagnostics(
  roads: Array<Record<string, unknown>>,
  cities: Array<{ id: string; name: string; posX: number; posY: number }>,
  camps: Array<{ id: string; name: string; posX: number; posY: number }>,
  config: Awaited<ReturnType<typeof getWorldConfig>>,
  diagnostics: Array<{ severity: 'warning' | 'error'; code: string; message: string }>,
) {
  const { width, height, terrainCols: cols, terrainRows: rows } = config.map;
  const sectorWorldWidth = width * 64 / (cols - 1), sectorWorldHeight = height * 64 / (rows - 1);
  const sectorKey = (x: number, y: number) => {
    const cellX = Math.max(0, Math.min(cols - 1, Math.floor(((x + width / 2) / width) * (cols - 1))));
    const cellY = Math.max(0, Math.min(rows - 1, Math.floor(((y + height / 2) / height) * (rows - 1))));
    return `${Math.floor(cellX / 64)}:${Math.floor(cellY / 64)}`;
  };
  const buckets = new Map<string, Array<{ id: string; name: string; x: number; y: number; isCity: boolean }>>();
  for (const [entities, isCity] of [[cities, true], [camps, false]] as const) {
    for (const entity of entities) {
      const key = sectorKey(entity.posX, entity.posY);
      const bucket = buckets.get(key) ?? [];
      bucket.push({ id: entity.id, name: entity.name, x: entity.posX, y: entity.posY, isCity });
      buckets.set(key, bucket);
    }
  }
  let warnings = 0;
  for (const road of roads) {
    if (warnings >= 100) break;
    const route = (Array.isArray(road.points) ? road.points : []).map((point) => {
      const value = point && typeof point === 'object' && !Array.isArray(point) ? point as Record<string, unknown> : null;
      return { x: Number(value ? value.x : Array.isArray(point) ? point[0] : NaN), y: Number(value ? value.y : Array.isArray(point) ? point[1] : NaN) };
    }).filter((point) => Number.isFinite(point.x) && Number.isFinite(point.y));
    if (route.length < 2) continue;
    const xs = route.map((point) => point.x), ys = route.map((point) => point.y);
    const pad = 220;
    const minSectorX = Math.max(0, Math.floor(Math.floor(((Math.min(...xs) - pad + width / 2) / width) * (cols - 1)) / 64));
    const maxSectorX = Math.min(Math.ceil(cols / 64) - 1, Math.floor(Math.floor(((Math.max(...xs) + pad + width / 2) / width) * (cols - 1)) / 64));
    const minSectorY = Math.max(0, Math.floor(Math.floor(((Math.min(...ys) - pad + height / 2) / height) * (rows - 1)) / 64));
    const maxSectorY = Math.min(Math.ceil(rows / 64) - 1, Math.floor(Math.floor(((Math.max(...ys) + pad + height / 2) / height) * (rows - 1)) / 64));
    const nearby = new Map<string, { id: string; name: string; x: number; y: number; isCity: boolean }>();
    for (let sy = minSectorY; sy <= maxSectorY; sy++) for (let sx = minSectorX; sx <= maxSectorX; sx++) {
      for (const entity of buckets.get(`${sx}:${sy}`) ?? []) nearby.set(entity.id, entity);
    }
    if (nearby.size > 2000) continue;
    let conflict: { id: string; name: string; x: number; y: number; isCity: boolean } | null = null;
    for (const entity of nearby.values()) {
      if (entity.isCity && Math.min(Math.hypot(entity.x - route[0].x, entity.y - route[0].y), Math.hypot(entity.x - route.at(-1)!.x, entity.y - route.at(-1)!.y)) <= pad) continue;
      for (let i = 1; i < route.length; i++) {
        const a = route[i - 1], b = route[i];
        const dx = b.x - a.x, dy = b.y - a.y;
        const t = Math.max(0, Math.min(1, ((entity.x - a.x) * dx + (entity.y - a.y) * dy) / Math.max(dx * dx + dy * dy, 1)));
        if (Math.hypot(entity.x - (a.x + dx * t), entity.y - (a.y + dy * t)) <= pad) {
          conflict = entity;
          break;
        }
      }
      if (conflict) break;
    }
    if (conflict) {
      diagnostics.push({
        severity: 'warning',
        code: 'STRATEGIC_ROAD_NEAR_ENTITY',
        message: `El camino estratégico ${String(road.id ?? '')} pasa cerca de ${conflict.name || conflict.id}; revisá el trazado.`,
      });
      warnings++;
    }
  }
}

async function validateAuthoringDraft(worldId: string, draft: unknown, signal?: AbortSignal) {
  const validationStarted = performance.now();
  const config = await getWorldConfig(worldId);
  const checked = validateWorldMapDocument(draft, worldId, config.map.terrainCols, config.map.terrainRows, config.map.width, config.map.height);
  const preset = normalizeWorldTerrainPreset(checked.document.generator.preset);
  const previewConfig = { ...config, map: { ...config.map, terrainSeed: checked.document.generator.seed, terrainPreset: preset } };
  const generationStarted = performance.now();
  const base = await generateWorldTerrainInWorker(previewConfig, preset, signal);
  recordTerrainMetric('authoring_validation_generate_ms', performance.now() - generationStarted);
  const patched = applyWorldMapTerrainPatches(base, checked.document);
  const candidate = checked.document.roads.strategic.length ? applyWorldMapStrategicRoads(patched, checked.document) : patched;
  const entityScope = authoringEntitySectorScope(checked.document, config);
  const entityWhere = entityScope === 'all'
    ? { worldId }
    : entityScope === 'none'
      ? null
      : { worldId, sectorX: entityScope.sectorX, sectorY: entityScope.sectorY };
  const [cities, camps, baseline] = await Promise.all([
    entityWhere ? prisma.city.findMany({ where: entityWhere, select: { id: true, name: true, posX: true, posY: true } }) : Promise.resolve([]),
    entityWhere ? prisma.barbarianCamp.findMany({ where: { ...entityWhere, status: 'ACTIVE' }, select: { id: true, name: true, posX: true, posY: true } }) : Promise.resolve([]),
    ensureWorldTerrain(worldId),
  ]);
  const diagnostics = [...checked.diagnostics];
  diagnostics.push(...validateWorldMapStrategicRoads(patched, checked.document));
  appendRoadProximityDiagnostics(checked.document.roads.strategic, cities, camps, config, diagnostics);
  for (const entity of [...cities, ...camps]) {
    const col = Math.max(0, Math.min(candidate.cols - 1, Math.floor(((entity.posX + candidate.width / 2) / candidate.width) * candidate.cols)));
    const row = Math.max(0, Math.min(candidate.rows - 1, Math.floor(((entity.posY + candidate.height / 2) / candidate.height) * candidate.rows)));
    const index = row * candidate.cols + col;
    const baselineCol = Math.max(0, Math.min(baseline.cols - 1, Math.floor(((entity.posX + baseline.width / 2) / baseline.width) * baseline.cols)));
    const baselineRow = Math.max(0, Math.min(baseline.rows - 1, Math.floor(((entity.posY + baseline.height / 2) / baseline.height) * baseline.rows)));
    const baselineIndex = baselineRow * baseline.cols + baselineCol;
    const candidateWater = candidate.cellsCode[index] === 3 || candidate.lakeMask[index] > 0;
    const baselineWater = baseline.cellsCode[baselineIndex] === 3 || baseline.lakeMask[baselineIndex] > 0;
    const candidateMountain = candidate.cellsCode[index] === 2;
    const baselineMountain = baseline.cellsCode[baselineIndex] === 2;
    if ((candidateWater && !baselineWater) || (candidateMountain && !baselineMountain)) {
      diagnostics.push({
        severity: 'error',
        code: candidateWater ? 'ENTITY_IN_WATER' : 'ENTITY_ON_NEW_MOUNTAIN',
        message: `${entity.name || entity.id} quedaría sobre terreno bloqueado; su coordenada estratégica no se puede mover.`,
      });
    }
  }
  recordTerrainMetric('authoring_validation_total_ms', performance.now() - validationStarted, {
    authoringValidations: 1,
    authoringValidationEntities: cities.length + camps.length,
  });
  const errors = diagnostics.filter((item) => item.severity === 'error');
  return { document: checked.document, diagnostics, errors };
}

worldRouter.post('/admin/authoring/validate', requireAdmin(), async (c) => {
  try {
    const body = await c.req.json().catch(() => ({})) as Record<string, unknown>;
    const draft = body.draft ?? body;
    const worldId = typeof (draft as Record<string, unknown>)?.worldId === 'string' ? String((draft as Record<string, unknown>).worldId) : '';
    if (!worldId) return c.json({ error: 'El borrador debe incluir worldId.', code: 'INVALID_DRAFT' }, 400);
    const result = await validateAuthoringDraft(worldId, draft, c.req.raw.signal);
    return c.json({ valid: result.errors.length === 0, diagnostics: result.diagnostics, baseHash: await getWorldMapAuthoringSnapshot(worldId).then((snapshot) => snapshot.baseHash) });
  } catch (error) {
    return authoringErrorResponse(c, error);
  }
});

worldRouter.post('/admin/authoring/apply', requireAdmin(), async (c) => {
  try {
    const body = await c.req.json().catch(() => ({})) as Record<string, unknown>;
    const draft = body.draft ?? body;
    const worldId = typeof (draft as Record<string, unknown>)?.worldId === 'string' ? String((draft as Record<string, unknown>).worldId) : '';
    if (!worldId) return c.json({ error: 'El borrador debe incluir worldId.', code: 'INVALID_DRAFT' }, 400);
    const validation = await validateAuthoringDraft(worldId, draft, c.req.raw.signal);
    if (validation.errors.length) return c.json({ error: 'El diseño tiene errores que impiden aplicarlo.', code: 'WORLD_DESIGN_INVALID', diagnostics: validation.diagnostics }, 422);
    const result = await applyWorldMapDesign(worldId, validation.document);
    invalidateWorldTerrain(worldId);
    invalidateTerrainImageCache(worldId);
    for (const key of [...worldPreviewCache.keys()]) if (key.startsWith(`${worldId}:`)) worldPreviewCache.delete(key);
    return c.json({ ok: true, ...result });
  } catch (error) {
    return authoringErrorResponse(c, error);
  }
});

worldRouter.post('/admin/authoring/restore/:worldId', requireAdmin(), async (c) => {
  try {
    const worldId = c.req.param('worldId');
    const snapshot = await restoreLastWorldMapDesignBackup(worldId);
    invalidateWorldTerrain(worldId);
    invalidateTerrainImageCache(worldId);
    for (const key of [...worldPreviewCache.keys()]) if (key.startsWith(`${worldId}:`)) worldPreviewCache.delete(key);
    return c.json({ ok: true, restored: true, snapshot });
  } catch (error) {
    return authoringErrorResponse(c, error);
  }
});

// ─── GET /worlds — list available worlds ───

worldsRouter.get('/', async (c) => {
  const worlds = await listActiveWorlds();
  return c.json({ worlds });
});

// ─── GET /worlds/:id/config — get world config ───

worldsRouter.get('/:id/config', async (c) => {
  const id = c.req.param('id');
  const world = await getWorldById(id);
  if (!world) return c.json({ error: 'World not found' }, 404);
  return c.json({ config: world.config });
});

worldRouter.post('/scout', requireMatecitoAuth(), zValidator('json', ScoutTargetRequestSchema), async (c) => {
  const result = await scoutTarget(c.get('userId'), c.req.valid('json'));
  if ('error' in result) return c.json({ error: result.error }, result.status as any);
  return c.json(result);
});

// ─── GET /world/season ───

worldRouter.get('/season', async (c) => {
  const worldId = c.req.query('worldId');
  let state = worldId ? await getSeasonState(worldId) : await getSeasonState();
  if (!state) {
    state = await initializeSeasonState(worldId);
  }

  return c.json({ season: state });
});

// ─── GET /world/state ───

worldRouter.get('/state', async (c) => {
  const worldId = c.req.query('worldId');
  let state = worldId ? await getSeasonState(worldId) : await getSeasonState();
  if (!state) {
    state = await initializeSeasonState(worldId);
  }

  const worldConfig = await getWorldConfig(worldId);
  const zones: WorldZoneSnapshot[] = LOCAL_WORLD_ZONE_CONFIGS.map((zone) => ({
    id: zone.id,
    name: zone.name,
    currentIntensity: zone.seasonIntensity[state.currentSeason as Season] ?? 1.0,
    terrainTags: zone.terrainTags,
  }));

  const camps = await getAllActiveCamps(worldId);
  const barbarianCamps = camps.map((camp) => ({
    id: camp.id,
    name: camp.name,
    level: camp.level,
    archetype: camp.archetype,
    posX: camp.posX,
    posY: camp.posY,
    status: camp.status,
    estimatedPower: Math.floor(100 + 50 * (camp.level - 1)),
  }));

  return c.json({
    season: state,
    zones,
    barbarianCamps,
  });
});

// ─── POST /admin/world — create world (admin) ───

worldRouter.post('/admin/world', requireAdmin(), async (c) => {
  const body = await c.req.json().catch(() => ({}));
  const slug = typeof body.slug === 'string' ? body.slug.trim().toLowerCase().replace(/[^a-z0-9-]/g, '') : null;
  if (!slug || slug.length < 2) return c.json({ error: 'Invalid slug' }, 400);
  const name = typeof body.name === 'string' ? body.name.trim() : slug;
  const description = typeof body.description === 'string' ? body.description.trim() : null;

  await ensureDefaultWorld();

  const world = await prisma.world.create({
    data: {
      id: crypto.randomUUID(),
      slug,
      name,
      description,
      status: body.status ?? 'ACTIVE',
      config: body.config ?? {},
      sortOrder: typeof body.sortOrder === 'number' ? body.sortOrder : 99,
      playerCount: 0,
    },
  });

  return c.json({ world: { id: world.id, slug: world.slug, name: world.name } }, 201);
});

// ─── PUT /admin/world/:id/config — update world config (admin) ───

worldRouter.put('/admin/world/:id/config', requireAdmin(), async (c) => {
  const id = c.req.param('id');
  const body = await c.req.json().catch(() => ({}));
  if (!body.config) return c.json({ error: 'Missing config' }, 400);

  const existing = await prisma.world.findUnique({ where: { id } });
  if (!existing) return c.json({ error: 'World not found' }, 404);

  await prisma.world.update({
    where: { id },
    data: {
      config: body.config,
      name: typeof body.name === 'string' ? body.name : existing.name,
      description: typeof body.description === 'string' ? body.description : existing.description,
      status: typeof body.status === 'string' ? body.status : existing.status,
    },
  });

  invalidateWorldTerrain(id);
  invalidateTerrainImageCache(id);

  return c.json({ success: true });
});

// ─── POST /admin/world/season/advance ───

worldRouter.post('/admin/season/advance', requireAdmin(), async (c) => {
  const state = await advanceSeason();
  return c.json({ season: state });
});

// ─── GET /world/config ───

worldRouter.get('/config', async (c) => {
  const worldId = c.req.query('worldId');
  const worldConfig = await getWorldConfig(worldId);
  const activeDesign = await loadActiveWorldMapDesign(worldId);

  return c.json({
    worldId: worldId ?? null,
    map: worldConfig.map,
    worldDesign: { activeHash: activeDesign.activeHash, visual: activeDesign.design.visual ?? {} },
    spawn: worldConfig.spawn,
    seasonConfig: {
      serverSpeed: LOCAL_SEASON_CONFIG.serverSpeed,
      seasonDurationHours: getSeasonDurationHours(),
      transitionDurationHours: LOCAL_SEASON_CONFIG.transitionDurationHours,
      phaseCurve: LOCAL_SEASON_CONFIG.phaseCurve,
      enabled: LOCAL_SEASON_CONFIG.enabled,
    },
    zones: LOCAL_WORLD_ZONE_CONFIGS,
  });
});

// ─── GET /world/regions ───

worldRouter.get('/regions', async (c) => {
  const worldId = c.req.query('worldId');
  const terrain = await ensureWorldTerrain(worldId, c.req.query('preset'));
  const design = await loadActiveWorldMapDesign(worldId);
  return c.json({ regions: design.activeHash ? design.design.regions.items : terrain.regions });
});

// ─── GET /world/region-map ───

worldRouter.get('/region-map', async (c) => {
  const worldId = c.req.query('worldId');
  const terrain = await ensureWorldTerrain(worldId, c.req.query('preset'));
  const design = await loadActiveWorldMapDesign(worldId);
  const regionMap = design.activeHash
    ? { cols: design.design.regions.cols, rows: design.design.regions.rows, ids: design.design.regions.cellIds }
    : terrain.regionMap;
  return c.json(regionMap);
});

// The browser used to decode the 512² region map and stroke every border
// segment on its main thread. Serve a transparent raster to keep map startup responsive.
worldRouter.get('/region-borders', async (c) => {
  const requestedWorldId = c.req.query('worldId') ?? 'local';
  const preset = c.req.query('preset');
  const terrain = await ensureWorldTerrain(requestedWorldId === 'local' ? undefined : requestedWorldId, preset);
  const cacheKey = `${requestedWorldId}:v3:${terrain.preset}:${terrain.seed}:${terrain.cols}x${terrain.rows}`;
  let buf = getBufferLru(regionBorderImageCache, cacheKey);

  if (!buf) {
    const { default: sharp } = await import('sharp');
    const regionIds = Buffer.from(terrain.regionMap.ids, 'base64');
    const raster = renderRegionBorderPixels(regionIds, terrain.regionMap.cols, terrain.regionMap.rows);
    buf = await sharp(raster.pixels, {
      raw: { width: raster.width, height: raster.height, channels: 4 },
    }).png({ compressionLevel: 9 }).toBuffer();
    setBufferLru(regionBorderImageCache, cacheKey, buf, 64, BORDER_CACHE_MAX_BYTES);
  }

  const body = buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength) as ArrayBuffer;
  return new Response(body, {
    headers: {
      'Content-Type': 'image/png',
      'Cache-Control': 'public, max-age=86400, stale-while-revalidate=604800',
      'Content-Length': String(buf.length),
    },
  });
});

// ─── GET /world/points-of-interest ───

worldRouter.get('/points-of-interest', async (c) => {
  const worldId = c.req.query('worldId');
  const terrain = await ensureWorldTerrain(worldId, c.req.query('preset'));
  const design = await loadActiveWorldMapDesign(worldId);
  return c.json({
    pois: design.activeHash ? design.design.pois : terrain.pois,
    decorations: design.activeHash ? design.design.decorations : terrain.decorations,
  });
});

const worldRoadCache = new Map<string, { createdAt: number; roads: WorldRoad[] }>();
const WORLD_ROAD_CACHE_MS = 15_000;

worldRouter.get('/roads', async (c) => {
  const requestedWorldId = c.req.query('worldId') ?? 'local';
  const preset = c.req.query('preset');
  const worldId = requestedWorldId === 'local' ? undefined : requestedWorldId;
  const terrain = await ensureWorldTerrain(worldId, preset);
  const design = await loadActiveWorldMapDesign(worldId);
  const cacheKey = `${requestedWorldId}:v3:${terrain.preset}:${terrain.seed}:${design.activeHash}`;
  const cached = worldRoadCache.get(cacheKey);
  if (cached && Date.now() - cached.createdAt < WORLD_ROAD_CACHE_MS) return c.json({ roads: cached.roads });

  if (design.activeHash) {
    const roads = [...design.design.roads.strategic, ...design.design.roads.visual] as WorldRoad[];
    worldRoadCache.set(cacheKey, { createdAt: Date.now(), roads });
    return c.json({ roads });
  }

  const [worldConfig, defaultWorld] = await Promise.all([
    getWorldConfig(worldId),
    requestedWorldId === 'local'
      ? prisma.world.findFirst({ where: { status: 'ACTIVE' }, orderBy: { sortOrder: 'asc' }, select: { id: true } })
      : Promise.resolve(null),
  ]);
  const databaseWorldId = worldId ?? defaultWorld?.id;
  const cities = await prisma.city.findMany({
    where: { worldId: databaseWorldId ?? 'default' },
    select: { id: true, posX: true, posY: true, power: true },
  });
  const roads = generateWorldRoads(
    terrain,
    cities.map((city) => ({ id: city.id, x: city.posX, y: city.posY, power: city.power ?? 0 })),
    worldConfig.map.width,
    worldConfig.map.height,
  );
  worldRoadCache.set(cacheKey, { createdAt: Date.now(), roads });
  for (const [key, entry] of worldRoadCache) {
    if (Date.now() - entry.createdAt > WORLD_ROAD_CACHE_MS * 4) worldRoadCache.delete(key);
  }
  while (worldRoadCache.size > 80) worldRoadCache.delete(worldRoadCache.keys().next().value!);
  return c.json({ roads });
});

// Bounded static layers for the native 3D map. Full legacy layer routes remain
// available to the web map and the Godot World Designer.
worldRouter.get('/layers/viewport', async (c) => {
  const requestedWorldId = c.req.query('worldId') ?? 'local';
  const worldId = requestedWorldId === 'local' ? undefined : requestedWorldId;
  const config = await getWorldConfig(worldId);
  const viewport = validateWorldMapViewport({
    minX: c.req.query('minX'), minY: c.req.query('minY'),
    maxX: c.req.query('maxX'), maxY: c.req.query('maxY'),
    zoom: c.req.query('zoom') ?? 0.16,
  }, config);
  if (!viewport) return c.json({ error: 'El rectángulo visible no es válido para este mundo.', code: 'INVALID_VIEWPORT' }, 400);

  const [terrain, design] = await Promise.all([ensureWorldTerrain(worldId), loadActiveWorldMapDesign(worldId)]);
  const roads = (design.activeHash
    ? [...design.design.roads.strategic, ...design.design.roads.visual]
    : (await getCachedOrGenerateWorldRoads(worldId, requestedWorldId, terrain, config.map.width, config.map.height))) as any[];
  const regions = (design.activeHash ? design.design.regions.items : terrain.regions) as any[];
  const pois = (design.activeHash ? design.design.pois : terrain.pois) as any[];
  const decorations = (design.activeHash ? design.design.decorations : terrain.decorations) as any[];
  const nearby = (value: any) => {
    const x = Number(value?.x ?? value?.posX ?? value?.centerX ?? value?.centroidX);
    const y = Number(value?.y ?? value?.posY ?? value?.centerY ?? value?.centroidY);
    return Number.isFinite(x) && Number.isFinite(y) && pointInViewport(x, y, viewport, 400);
  };
  const nearbyRoads = roads.filter((road) => pathIntersectsViewport(road?.points ?? road?.path, viewport)).slice(0, 4000);
  const nearbyRegions = regions.filter(nearby).slice(0, 300);
  const nearbyPois = pois.filter(nearby).slice(0, 1500);
  const nearbyDecorations = decorations.filter(nearby).slice(0, 5000);
  const regionMap = design.activeHash ? design.design.regions : terrain.regionMap;
  const mapWindow = cropRegionMap(regionMap, viewport, config.map.width, config.map.height);
  const trafficWorldId = worldId ?? (await prisma.world.findFirst({
    where: { status: 'ACTIVE' }, orderBy: { sortOrder: 'asc' }, select: { id: true },
  }))?.id;
  const traffic = trafficWorldId
    ? await loadWorldRoadTrafficViewport(trafficWorldId, viewport, config.map.width, config.map.height)
    : { revision: '0', segments: [] };
  const payload = {
    worldId: requestedWorldId,
    terrainVersion: terrain.version,
    regionMap: mapWindow,
    roads: nearbyRoads,
    regions: nearbyRegions,
    pois: nearbyPois,
    decorations: nearbyDecorations,
    trafficRevision: traffic.revision,
    trafficCellSize: WORLD_ROAD_TRAFFIC_CELL_SIZE,
    trafficSegments: traffic.segments,
    truncated: { roads: roads.length > nearbyRoads.length, pois: pois.length > nearbyPois.length, decorations: decorations.length > nearbyDecorations.length },
  };
  const body = JSON.stringify(payload);
  recordTerrainMetric('layers_viewport_bytes', undefined, {
    mapLayerViewportRequests: 1,
    mapLayerViewportBytes: Buffer.byteLength(body),
    mapLayerViewportRoads: nearbyRoads.length,
    mapLayerViewportPois: nearbyPois.length,
    mapLayerViewportDecorations: nearbyDecorations.length,
    mapLayerViewportTrafficSegments: traffic.segments.length,
  });
  // Layers carry the active terrain revision too; keep their snapshot aligned
  // with the live manifest when a world design is applied.
  return c.body(body, 200, { 'Content-Type': 'application/json; charset=UTF-8', 'Cache-Control': 'private, no-store, no-cache, must-revalidate, max-age=0' });
});

function cropRegionMap(regionMap: any, viewport: { minX: number; minY: number; maxX: number; maxY: number }, worldWidth: number, worldHeight: number) {
  const cols = Number(regionMap?.cols ?? 0), rows = Number(regionMap?.rows ?? 0);
  const encoded = regionMap?.ids ?? regionMap?.cellIds;
  if (cols < 1 || rows < 1 || typeof encoded !== 'string') return { cols: 0, rows: 0, globalCols: 0, globalRows: 0, originCol: 0, originRow: 0, ids: '' };
  const ids = Buffer.from(encoded, 'base64');
  if (ids.length < cols * rows) return { cols: 0, rows: 0, globalCols: 0, globalRows: 0, originCol: 0, originRow: 0, ids: '' };
  const col = (x: number) => Math.max(0, Math.min(cols - 1, Math.floor((x + worldWidth / 2) / worldWidth * cols)));
  const row = (y: number) => Math.max(0, Math.min(rows - 1, Math.floor((y + worldHeight / 2) / worldHeight * rows)));
  const left = Math.max(0, col(viewport.minX) - 1), right = Math.min(cols - 1, col(viewport.maxX) + 1);
  const top = Math.max(0, row(viewport.minY) - 1), bottom = Math.min(rows - 1, row(viewport.maxY) + 1);
  const outCols = right - left + 1, outRows = bottom - top + 1;
  const cropped = Buffer.allocUnsafe(outCols * outRows);
  for (let y = 0; y < outRows; y++) ids.copy(cropped, y * outCols, (top + y) * cols + left, (top + y) * cols + left + outCols);
  return { cols: outCols, rows: outRows, globalCols: cols, globalRows: rows, originCol: left, originRow: top, ids: cropped.toString('base64') };
}

async function getCachedOrGenerateWorldRoads(worldId: string | undefined, requestedWorldId: string, terrain: Awaited<ReturnType<typeof ensureWorldTerrain>>, width: number, height: number) {
  const cacheKey = `${requestedWorldId}:v3:${terrain.preset}:${terrain.seed}:${terrain.version}`;
  const cached = worldRoadCache.get(cacheKey);
  if (cached && Date.now() - cached.createdAt < WORLD_ROAD_CACHE_MS) return cached.roads;
  const activeWorldId = worldId ?? (await prisma.world.findFirst({ where: { status: 'ACTIVE' }, orderBy: { sortOrder: 'asc' }, select: { id: true } }))?.id ?? 'default';
  const cities = await prisma.city.findMany({ where: { worldId: activeWorldId }, select: { id: true, posX: true, posY: true, power: true } });
  const roads = generateWorldRoads(terrain, cities.map((city) => ({ id: city.id, x: city.posX, y: city.posY, power: city.power ?? 0 })), width, height);
  worldRoadCache.set(cacheKey, { createdAt: Date.now(), roads });
  while (worldRoadCache.size > 80) worldRoadCache.delete(worldRoadCache.keys().next().value!);
  return roads;
}

// ─── GET /world/barbarians ───

worldRouter.get('/barbarians', async (c) => {
  const camps = await getAllActiveCamps();
  const barbarianCamps = camps.map((camp) => ({
    id: camp.id,
    name: camp.name,
    level: camp.level,
    archetype: camp.archetype,
    posX: camp.posX,
    posY: camp.posY,
    zoneId: camp.zoneId,
    status: camp.status,
    estimatedPower: Math.floor(100 + 50 * (camp.level - 1)),
    spawnedAt: camp.spawnedAt,
  }));

  return c.json({ camps: barbarianCamps });
});

// ─── GET /world/barbarians/:id ───

worldRouter.get('/barbarians/:id', async (c) => {
  const id = c.req.param('id');
  const detail = await getBarbarianCampDetail(id);

  if (!detail) {
    return c.json({ error: 'Barbarian camp not found' }, 404);
  }

  return c.json({
    camp: detail.camp,
    army: detail.army,
    estimatedReward: detail.estimatedReward,
  });
});

// ─── POST /world/barbarians/:id/attack ───

worldRouter.post('/barbarians/:id/attack', requireMatecitoAuth(), zValidator('json', AttackBarbarianRequestSchema), async (c) => {
  const campId = c.req.param('id');
  const data = c.req.valid('json');

  // Fetch attacker city
  const cityRes = await db.from(COLLECTIONS.CITIES).eq('id', data.cityId).getFirst() as any;
  const city = cityRes.data;
  if (!city) return c.json({ error: 'City not found' }, 404);
  if (city.userId !== c.get('userId')) return c.json({ error: 'Not your city' }, 403);

  // Fetch barbarian camp
  const campRes = await db.from(COLLECTIONS.BARBARIAN_CAMPS).eq('id', campId).getFirst() as any;
  const camp = campRes.data;
  if (!camp) return c.json({ error: 'Barbarian camp not found' }, 404);
  if (camp.status !== 'ACTIVE') return c.json({ error: 'Camp is not active' }, 400);
  if (camp.worldId !== city.worldId) return c.json({ error: 'City and barbarian camp must belong to the same world' }, 400);

  // Fetch barbarian army
  const armyRes = await db.from(COLLECTIONS.BARBARIAN_ARMIES).eq('campId', campId).getFirst() as any;
  const army = armyRes.data;
  if (!army) return c.json({ error: 'Barbarian army not found' }, 404);

  // Fetch attacker units
  const unitsRes = await db.from(COLLECTIONS.UNITS).eq('cityId', data.cityId).get() as any;
  const cityUnits = unitsRes.data ?? [];

  // Validate attacker has enough units
  for (const unit of data.units) {
    const available = cityUnits.find((u: any) => u.type === unit.type);
    if (!available || available.count < unit.count) {
      return c.json({ error: `Not enough ${unit.type}` }, 400);
    }
  }

  // Fetch city tech bonuses for speed calculation
  const cityTechsRes = await db.from(COLLECTIONS.CITY_TECHS).eq('cityId', data.cityId).get() as any;
  const cityTechs = cityTechsRes.data ?? [];
  const techBonuses = calculateTechBonuses(cityTechs.map((tech: any) => ({ techId: tech.techId, level: tech.level })));

  // Calculate travel time (distance from city to camp)
  const speeds = data.units.map((u) => getUnitStats(u.type as UnitType, 1, techBonuses).speed);
  const minSpeed = Math.min(...speeds);
  const distance = Math.sqrt(
    Math.pow(camp.posX - city.posX, 2) + Math.pow(camp.posY - city.posY, 2)
  );
  const world = await getWorldConfig(city.worldId);
  const terrainProfile = await calculateWorldMovementTerrainProfile(city.worldId, { x: city.posX, y: city.posY }, { x: camp.posX, y: camp.posY });
  const travelTime = Math.max(10, Math.floor(distance / Math.max(1, minSpeed * terrainProfile.speedMultiplier) * 60)); // seconds, min 10s

  const now = new Date();
  const arrivesAt = new Date(now.getTime() + travelTime * 1000).toISOString();
  const battleId = genId();

  // Create barbarian battle
  await db.from(COLLECTIONS.BARBARIAN_BATTLES).insert({
    id: battleId,
    attackerCityId: data.cityId,
    targetCampId: campId,
    status: 'MARCHING',
    startedAt: now.toISOString(),
    arrivesAt,
    terrainSnapshot: terrainProfile,
    units: data.units.map((u) => ({ type: u.type, count: u.count })),
  });

  // Subtract units from attacker city
  for (const unit of data.units) {
    const existing = cityUnits.find((u: any) => u.type === unit.type);
    if (existing) {
      await db.from(COLLECTIONS.UNITS)
        .eq('id', existing.id)
        .merge({ count: existing.count - unit.count })
        .execute();
    }
  }

  return c.json({ battleId, travelTime, arrivesAt });
});

// ─── GET /world/barbarian-alerts/:cityId ───

worldRouter.get('/barbarian-alerts/:cityId', requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param('cityId');

  const ownerRes = await db.from(COLLECTIONS.CITIES).eq('id', cityId).getFirst() as any;
  if (!ownerRes.data) return c.json({ error: 'City not found' }, 404);
  if (ownerRes.data.userId !== c.get('userId')) return c.json({ error: 'Not your city' }, 403);

  const alertsRes = await db.from(COLLECTIONS.BARBARIAN_ATTACK_ALERTS)
    .eq('cityId', cityId)
    .get() as any;

  const alerts = (alertsRes.data ?? []).map((a: any) => ({
    id: a.id,
    cityId: a.cityId,
    campId: a.campId,
    campName: a.campName,
    archetype: a.archetype,
    estimatedPower: a.estimatedPower,
    arrivesAt: a.arrivesAt,
    warnedAt: a.warnedAt,
    read: a.read,
  }));

  return c.json({ alerts });
});

// ─── POST /world/barbarian-alerts/:id/read ───

worldRouter.post('/barbarian-alerts/:id/read', requireMatecitoAuth(), async (c) => {
  const id = c.req.param('id');

  const alertRes = await db.from(COLLECTIONS.BARBARIAN_ATTACK_ALERTS).eq('id', id).getFirst() as any;
  if (!alertRes.data) return c.json({ error: 'Alert not found' }, 404);
  const alertCityRes = await db.from(COLLECTIONS.CITIES).eq('id', alertRes.data.cityId).getFirst() as any;
  if (alertCityRes.data?.userId !== c.get('userId')) return c.json({ error: 'Not your alert' }, 403);

  await db.from(COLLECTIONS.BARBARIAN_ATTACK_ALERTS)
    .eq('id', id)
    .merge({ read: true })
    .execute() as any;

  return c.json({ success: true });
});

// ─── GET /world/winter-pressure/:cityId ───

worldRouter.get('/winter-pressure/:cityId', requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param('cityId');

  const cityRes = await db.from(COLLECTIONS.CITIES).eq('id', cityId).getFirst() as any;
  const city = cityRes.data;
  if (!city) return c.json({ error: 'City not found' }, 404);
  if (city.userId !== c.get('userId')) return c.json({ error: 'Not your city' }, 403);

  const worldConfig = await getWorldConfig();
  const zone = resolveWorldZone(city.posX ?? 0, city.posY ?? 0, worldConfig.map.width, worldConfig.map.height);

  const unitsRes = await db.from(COLLECTIONS.UNITS).eq('cityId', cityId).get() as any;
  const units: Record<string, number> = {};
  for (const u of unitsRes.data ?? []) {
    units[u.type] = (units[u.type] ?? 0) + u.count;
  }

  const seasonState = await fetchCurrentSeasonState();
  const isWinter = seasonState?.currentSeason === 'WINTER';

  const effective = await calculateEffectiveProduction({
    goldPerHour: city.goldPerHour ?? 0,
    woodPerHour: city.woodPerHour ?? 0,
    stonePerHour: city.stonePerHour ?? 0,
    foodPerHour: city.foodPerHour ?? 0,
  }, {
    techBonuses: city.techBonuses,
    allianceEffects: [], // Simplified for summary endpoint
    seasonState,
    cityPosX: city.posX ?? 0,
    cityPosY: city.posY ?? 0,
    worldId: city.worldId ?? undefined,
  });

  const summary = getWinterPressureSummary(
    city,
    effective.production.foodPerHour,
    units as any,
    DEFAULT_WINTER_PRESSURE_CONFIG
  );

  return c.json({
    cityId,
    zone: {
      id: zone.id,
      name: zone.name,
      intensity: ZONE_WINTER_INTENSITY[zone.id] ?? 1.0,
    },
    isWinter,
    currentSeason: seasonState?.currentSeason,
    hourlyConsumption: summary.hourlyConsumption,
    effectiveProduction: summary.effectiveProduction,
    netFoodPerHour: summary.netFoodPerHour,
    hoursUntilStarvation: summary.hoursUntilStarvation,
    currentFood: city.food,
    minimumReserve: DEFAULT_WINTER_PRESSURE_CONFIG.minimumFoodReserve,
    winterState: city.winterState ?? null,
    lastWinterEvaluatedAt: city.lastWinterEvaluatedAt ?? null,
  });
});

worldRouter.post('/admin/repair-terrain', requireAdmin(), async (c) => {
  const result = await repairWorldEntityPlacements();
  return c.json({ ok: true, ...result });
});

// ─── GET /world/terrain — Procedural terrain grid (RLE-compressed + elevation) ───

// Keep export for backward-compat with adminOps (will migrate to invalidateWorldTerrain)
export const terrainCache = { clear: () => {} };

worldRouter.get('/terrain', async (c) => {
  const worldId = c.req.query('worldId') ?? 'local';
  const result = await ensureWorldTerrain(worldId === 'local' ? undefined : worldId, c.req.query('preset'));
  return c.json(serializeTerrainForApi(result));
});

// Cache EWM3 per composed world design, not only per generator seed.
const terrain3dBinaryCache = new Map<string, Buffer>();
const terrainChunkBinaryCache = new Map<string, Buffer>();
const TERRAIN_CHUNK_CACHE_MAX = 768;
function getTerrain3dBinary(terrain: Awaited<ReturnType<typeof ensureWorldTerrain>>) {
  const key = terrain.version;
  const cached = terrain3dBinaryCache.get(key);
  if (cached) {
    terrain3dBinaryCache.delete(key);
    terrain3dBinaryCache.set(key, cached);
    recordTerrainMetric('ewm3_cache_hit', undefined, { ewm3CacheHits: 1 });
    return cached;
  }
  recordTerrainMetric('ewm3_cache_miss', undefined, { ewm3CacheMisses: 1 });
  const compressed = encodeTerrain3dBinary(terrain);
  terrain3dBinaryCache.set(key, compressed);
  while (terrain3dBinaryCache.size > 24) terrain3dBinaryCache.delete(terrain3dBinaryCache.keys().next().value!);
  return compressed;
}

worldRouter.get('/terrain/manifest', async (c) => {
  const requestedWorldId = c.req.query('worldId') ?? 'local';
  const worldId = requestedWorldId === 'local' ? undefined : requestedWorldId;
  const terrain = await ensureWorldTerrain(worldId, c.req.query('preset'));
  const payload = createWorldTerrainManifest(terrain, requestedWorldId);
  const body = JSON.stringify(payload);
  recordTerrainMetric('manifest_response_bytes', undefined, { manifestBytes: Buffer.byteLength(body), manifestRequests: 1 });
  return c.body(body, 200, {
    'Content-Type': 'application/json; charset=UTF-8',
    // The active design can change while the game is open. A cached manifest
    // paired with a fresh entity viewport produces an impossible revision
    // mismatch, so the small manifest is always revalidated at the source.
    'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
    'ETag': `W/"${terrain.version}"`,
  });
});

worldRouter.get('/visual-terrain/manifest', async (c) => {
  const worldId = c.req.query('worldId') ?? '';
  if (!worldId || worldId === 'local') return c.json({ error: 'El heightmap visual requiere un mundo persistente.', code: 'VISUAL_TERRAIN_NOT_FOUND' }, 404);
  const manifest = await loadWorldVisualTerrainManifest(worldId);
  if (!manifest) return c.json({ error: 'No hay un heightmap visual publicado compatible; se debe usar EWC1 suavizado.', code: 'VISUAL_TERRAIN_NOT_FOUND' }, 404);
  const body = JSON.stringify(manifest);
  return c.body(body, 200, {
    'Content-Type': 'application/json; charset=UTF-8',
    'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
    'ETag': `W/"${manifest.version}"`,
  });
});

worldRouter.get('/population/regions', async (c) => {
  const worldId = c.req.query('worldId') ?? '';
  try {
    const [regions, terrain, design] = await Promise.all([
      getPopulationRegionTargets(worldId),
      ensureWorldTerrain(worldId),
      loadActiveWorldMapDesign(worldId),
    ]);
    const namedRegions = design.activeHash ? design.design.regions.items : terrain.regions;
    const pois = design.activeHash ? design.design.pois : terrain.pois;
    const regionsByKey = new Map(regions.map((region) => [region.key, { namedRegions: [] as string[], pois: [] as Array<{ type: string; name: string }>, tags: [] as string[] }]));
    for (const region of namedRegions as Array<{ name?: string; centroidX?: number; centroidY?: number }>) {
      if (!Number.isFinite(region.centroidX) || !Number.isFinite(region.centroidY)) continue;
      const cell = worldPositionToStrategicRegion(region.centroidX!, region.centroidY!, terrain.width, terrain.height);
      const key = `${cell.x}:${cell.y}`;
      const summary = regionsByKey.get(key);
      if (summary && typeof region.name === 'string') summary.namedRegions.push(region.name);
    }
    for (const poi of pois as Array<{ type?: string; name?: string; x?: number; y?: number }>) {
      if (!Number.isFinite(poi.x) || !Number.isFinite(poi.y)) continue;
      const cell = worldPositionToStrategicRegion(poi.x!, poi.y!, terrain.width, terrain.height);
      const summary = regionsByKey.get(`${cell.x}:${cell.y}`);
      if (summary && typeof poi.type === 'string' && typeof poi.name === 'string') summary.pois.push({ type: poi.type, name: poi.name });
    }
    return c.json({
      worldId,
      revision: 'regions-10x10-v1',
      columns: 10,
      rows: 10,
      regions: regions.map(({ x, y, key, minX, minY, maxX, maxY, suitableLandCells, humanCities, botCities, activeCamps, targetCamps }) => {
        const natural = regionsByKey.get(key)!;
        const strategicPoiTypes = new Set(['MOUNTAIN_PASS', 'RIVER_CROSSING', 'FERTILE_VALLEY', 'NATURAL_HARBOR', 'RESOURCE_DEPOSIT']);
        const tags = [];
        if (humanCities + botCities > 0) tags.push('INHABITED');
        if (suitableLandCells > 0 && humanCities + botCities === 0) tags.push('WILDERNESS');
        if (natural.pois.some((poi) => strategicPoiTypes.has(poi.type))) tags.push('STRATEGIC');
        return {
        x, y, key, bounds: { minX, minY, maxX, maxY }, suitableLandCells,
        cities: { total: humanCities + botCities, human: humanCities, bots: botCities },
        activeCamps, targetCamps, namedRegions: natural.namedRegions, naturalPois: natural.pois, tags,
        };
      }),
    });
  } catch (error) {
    return populationErrorResponse(c, error);
  }
});

worldRouter.get('/admin/population/:worldId/audit', requireAdmin(), async (c) => {
  try { return c.json(await getWorldPopulationAudit(c.req.param('worldId'))); }
  catch (error) { return populationErrorResponse(c, error); }
});

worldRouter.post('/admin/population/archive/preview', requireAdmin(), async (c) => {
  const parsed = CampArchiveRequestSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: 'Indicá worldId y entre 1 y 500 campIds válidos.', code: 'INVALID_CAMP_ARCHIVE_REQUEST', issues: parsed.error.issues }, 400);
  try { return c.json(await previewCampArchive(parsed.data.worldId, parsed.data.campIds)); }
  catch (error) { return populationErrorResponse(c, error); }
});

worldRouter.post('/admin/population/archive', requireAdmin(), async (c) => {
  const parsed = z.object({ ...CampArchiveRequestSchema.shape, reason: z.string().max(240).optional() }).safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: 'Indicá worldId y entre 1 y 500 campIds válidos.', code: 'INVALID_CAMP_ARCHIVE_REQUEST', issues: parsed.error.issues }, 400);
  try { return c.json(await archiveCamps(parsed.data.worldId, parsed.data.campIds, parsed.data.reason ?? '')); }
  catch (error) { return populationErrorResponse(c, error); }
});

worldRouter.post('/admin/population/archive/restore', requireAdmin(), async (c) => {
  const parsed = CampArchiveRequestSchema.safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: 'Indicá worldId y entre 1 y 500 campIds válidos.', code: 'INVALID_CAMP_RESTORE_REQUEST', issues: parsed.error.issues }, 400);
  try { return c.json(await restoreCamps(parsed.data.worldId, parsed.data.campIds)); }
  catch (error) { return populationErrorResponse(c, error); }
});

worldRouter.get('/visual-terrain/chunks/:cx/:cy', async (c) => {
  const worldId = c.req.query('worldId') ?? '';
  const chunkX = Number(c.req.param('cx'));
  const chunkY = Number(c.req.param('cy'));
  const lod = Number(c.req.query('lod') ?? '1');
  if (!worldId || !Number.isInteger(chunkX) || !Number.isInteger(chunkY) || ![1, 2, 4].includes(lod))
    return c.json({ error: 'Coordenadas o nivel LOD visual inválidos.', code: 'INVALID_VISUAL_TERRAIN_CHUNK' }, 400);
  try {
    const version = c.req.query('version') ?? '';
    const compressed = await loadWorldVisualTerrainChunk(worldId, chunkX, chunkY, lod, version);
    const manifest = await loadWorldVisualTerrainManifest(worldId);
    const body = compressed.buffer.slice(compressed.byteOffset, compressed.byteOffset + compressed.byteLength) as ArrayBuffer;
    return new Response(body, { headers: {
      'Content-Type': 'application/vnd.etheria.world-visual-terrain-chunk',
      'Content-Encoding': 'gzip',
      'Cache-Control': version ? 'public, max-age=31536000, immutable' : 'public, max-age=10, stale-while-revalidate=30',
      'X-Etheria-Visual-Terrain-Format': 'EWH1',
      'X-Etheria-Visual-Terrain-Version': manifest?.version ?? '',
      'X-Etheria-Visual-Terrain-Chunk': `${chunkX},${chunkY}`,
      'X-Etheria-Visual-Terrain-LOD': String(lod),
      'Content-Length': String(compressed.byteLength),
    }});
  } catch (error) {
    if (error instanceof WorldVisualTerrainError)
      return c.json({ error: error.message, code: error.code }, error.statusCode as 400 | 404 | 409 | 500);
    throw error;
  }
});

worldRouter.post('/admin/visual-terrain/:worldId/apply', requireAdmin(), async (c) => {
  const worldId = c.req.param('worldId');
  const baseRevision = Number(c.req.header('x-etheria-base-revision'));
  const seed = Number(c.req.header('x-etheria-terrain-seed'));
  const baseTerrainVersion = c.req.header('x-etheria-base-terrain-version') ?? '';
  const contentHash = c.req.header('x-etheria-heightmap-sha256') ?? '';
  const generatorVersion = c.req.header('x-etheria-generator-version') ?? 'etheria-heightmap-v1';
  let parameters: unknown = {};
  try { parameters = JSON.parse(c.req.header('x-etheria-generator-parameters') ?? '{}'); }
  catch { return c.json({ error: 'Los parámetros del generador no son JSON válido.', code: 'INVALID_VISUAL_TERRAIN_PARAMETERS' }, 400); }
  const rawHeights = Buffer.from(await c.req.arrayBuffer());
  try {
    const result = await applyWorldVisualTerrain({ worldId, baseRevision, baseTerrainVersion, seed, generatorVersion, parameters, contentHash, rawHeights });
    return c.json({ ok: true, ...result });
  } catch (error) {
    if (error instanceof WorldVisualTerrainError)
      return c.json({ error: error.message, code: error.code }, error.statusCode as 400 | 404 | 409 | 500);
    throw error;
  }
});

worldRouter.get('/admin/visual-terrain/:worldId/backups', requireAdmin(), async (c) => {
  try { return c.json({ worldId: c.req.param('worldId'), backups: await listWorldVisualTerrainBackups(c.req.param('worldId')) }); }
  catch (error) {
    if (error instanceof WorldVisualTerrainError) return c.json({ error: error.message, code: error.code }, error.statusCode as any);
    throw error;
  }
});

worldRouter.post('/admin/visual-terrain/:worldId/restore', requireAdmin(), async (c) => {
  const parsed = z.object({ backupRevision: z.number().int().positive(), baseRevision: z.number().int().nonnegative() })
    .safeParse(await c.req.json().catch(() => null));
  if (!parsed.success) return c.json({ error: 'Indicá backupRevision y baseRevision válidos.', code: 'INVALID_VISUAL_TERRAIN_RESTORE_REQUEST', issues: parsed.error.issues }, 400);
  try {
    const result = await restoreWorldVisualTerrainBackup({ worldId: c.req.param('worldId'), ...parsed.data });
    return c.json({ ok: true, ...result });
  } catch (error) {
    if (error instanceof WorldVisualTerrainError) return c.json({ error: error.message, code: error.code }, error.statusCode as any);
    throw error;
  }
});

worldRouter.get('/terrain/chunks/:cx/:cy', async (c) => {
  const requestedWorldId = c.req.query('worldId') ?? 'local';
  const worldId = requestedWorldId === 'local' ? undefined : requestedWorldId;
  const cx = Number(c.req.param('cx'));
  const cy = Number(c.req.param('cy'));
  const lod = parseWorldTerrainLod(c.req.query('lod'));
  if (!Number.isInteger(cx) || !Number.isInteger(cy) || cx < 0 || cy < 0 || lod === null) {
    return c.json({ error: 'Coordenadas o nivel LOD de chunk inválidos.', code: 'INVALID_TERRAIN_CHUNK' }, 400);
  }
  const terrain = await ensureWorldTerrain(worldId, c.req.query('preset'));
  const requestedVersion = c.req.query('version');
  if (requestedVersion && requestedVersion !== terrain.version) {
    return c.json({ error: 'El terreno activo cambió; solicitá el manifiesto actualizado.', code: 'TERRAIN_VERSION_STALE', terrainVersion: terrain.version }, 409);
  }
  if (!validateTerrainChunkCoordinates(terrain, cx, cy)) {
    return c.json({ error: 'El chunk está fuera de los límites del mundo.', code: 'TERRAIN_CHUNK_OUT_OF_BOUNDS' }, 404);
  }
  const cacheKey = `${requestedWorldId}:${terrain.version}:${cx}:${cy}:${lod}`;
  let compressed = terrainChunkBinaryCache.get(cacheKey);
  if (compressed) {
    terrainChunkBinaryCache.delete(cacheKey);
    terrainChunkBinaryCache.set(cacheKey, compressed);
    recordTerrainMetric('ewc1_cache_hit', undefined, { chunkCacheHits: 1 });
  } else {
    const serializeStarted = performance.now();
    compressed = serializeWorldTerrainChunk(terrain, cx, cy, lod);
    terrainChunkBinaryCache.set(cacheKey, compressed);
    while (terrainChunkBinaryCache.size > TERRAIN_CHUNK_CACHE_MAX) terrainChunkBinaryCache.delete(terrainChunkBinaryCache.keys().next().value!);
    recordTerrainMetric('ewc1_cache_miss', undefined, { chunkCacheMisses: 1, ewc1SerializedBytes: compressed.byteLength });
    recordTerrainMetric('ewc1_serialize_ms', performance.now() - serializeStarted);
  }
  recordTerrainMetric('ewc1_response', undefined, { ewc1ResponseBytes: compressed.byteLength, ewc1Responses: 1 });
  const body = compressed.buffer.slice(compressed.byteOffset, compressed.byteOffset + compressed.byteLength) as ArrayBuffer;
  return new Response(body, { headers: {
    'Content-Type': 'application/vnd.etheria.world-terrain-chunk',
    'Content-Encoding': 'gzip',
    'Cache-Control': requestedVersion ? 'public, max-age=31536000, immutable' : 'public, max-age=10, stale-while-revalidate=30',
    'X-Etheria-Terrain-Format': 'EWC1',
    'X-Etheria-Terrain-Version': terrain.version,
    'X-Etheria-Terrain-Chunk': `${cx},${cy}`,
    'X-Etheria-Terrain-LOD': String(lod),
    'Content-Length': String(compressed.byteLength),
  }});
});

worldRouter.get('/terrain-3d', async (c) => {
  const requestedWorldId = c.req.query('worldId') ?? 'local';
  const terrain = await ensureWorldTerrain(requestedWorldId === 'local' ? undefined : requestedWorldId, c.req.query('preset'));
  const compressed = getTerrain3dBinary(terrain);
  recordTerrainMetric('ewm3_response', undefined, { ewm3ResponseBytes: compressed.byteLength, ewm3Responses: 1 });
  const body = compressed.buffer.slice(compressed.byteOffset, compressed.byteOffset + compressed.byteLength) as ArrayBuffer;
  return new Response(body, {
    headers: {
      'Content-Type': 'application/vnd.etheria.world-terrain',
      'Content-Encoding': 'gzip',
      'Cache-Control': 'no-store',
      'X-Etheria-Terrain-Format': 'EWM3',
      'X-Etheria-Terrain-Version': terrain.version,
      'Content-Length': String(compressed.byteLength),
    },
  });
});

// ─── Terrain source cache (decoded cells + heights as Uint8Arrays) ────────────

const terrainImageCache = new Map<string, Buffer>();
const regionBorderImageCache = new Map<string, Buffer>();
const terrainTileCache = new Map<string, Buffer>(); // LRU memory cache
const TILE_CACHE_MAX = 1200;
const OVERVIEW_CACHE_MAX_BYTES = 24 * 1024 * 1024;
const BORDER_CACHE_MAX_BYTES = 12 * 1024 * 1024;
const TILE_CACHE_MAX_BYTES = 64 * 1024 * 1024;
const TILE_PX = 256;
const TILE_ZMAX = 10;
const bufferCacheBytes = new WeakMap<Map<string, Buffer>, number>();

const decodedTerrainCache = new Map<string, TerrainSource>();
const DECODED_TERRAIN_CACHE_MAX = 4;

function getBufferLru(cache: Map<string, Buffer>, key: string): Buffer | undefined {
  const value = cache.get(key);
  if (value) {
    cache.delete(key);
    cache.set(key, value);
  }
  return value;
}

function setBufferLru(cache: Map<string, Buffer>, key: string, value: Buffer, maxEntries: number, maxBytes: number) {
  let totalBytes = bufferCacheBytes.get(cache) ?? 0;
  const previous = cache.get(key);
  if (previous) totalBytes -= previous.byteLength;
  cache.delete(key);
  cache.set(key, value);
  totalBytes += value.byteLength;

  while (cache.size > maxEntries || totalBytes > maxBytes) {
    const oldest = cache.keys().next().value;
    if (oldest === undefined) break;
    const evicted = cache.get(oldest);
    if (evicted) totalBytes -= evicted.byteLength;
    cache.delete(oldest);
  }
  bufferCacheBytes.set(cache, Math.max(0, totalBytes));
}

function clearBufferCache(cache: Map<string, Buffer>) {
  cache.clear();
  bufferCacheBytes.set(cache, 0);
}

async function getTerrainSource(worldId: string, requestedPreset?: string): Promise<TerrainSource> {
  const terrain = await ensureWorldTerrain(worldId === 'local' ? undefined : worldId, requestedPreset);
  const cacheKey = `${worldId}:v3:${terrain.preset}`;
  let src = decodedTerrainCache.get(cacheKey);
  if (src) {
    decodedTerrainCache.delete(cacheKey);
    decodedTerrainCache.set(cacheKey, src);
  }
  if (!src) {
    const version = tileStoreVersion(terrain.seed, terrain.cols, terrain.rows, terrain.width, terrain.height);
    src = {
      cellsCode: terrain.cellsCode,
      heights: terrain.heights,
      riverFlow: terrain.riverFlow,
      lakeMask: terrain.lakeMask,
      cols: terrain.cols,
      rows: terrain.rows,
      version,
    };
    decodedTerrainCache.set(cacheKey, src);
    while (decodedTerrainCache.size > DECODED_TERRAIN_CACHE_MAX) {
      decodedTerrainCache.delete(decodedTerrainCache.keys().next().value!);
    }
  }
  return src;
}

// ─── GET /world/terrain-image ────────────────────────────────────────────────

worldRouter.get('/terrain-image', async (c) => {
  const worldId = c.req.query('worldId') ?? 'local';
  const preset = c.req.query('preset');
  const variant = c.req.query('variant') ?? 'default';
  try {
    const src = await getTerrainSource(worldId, preset);
    const memKey = `${src.version}:${variant}`;

    const cachedImage = getBufferLru(terrainImageCache, memKey);
    if (cachedImage) {
      const buf = cachedImage;
      return new Response(buf.buffer as ArrayBuffer, {
        headers: { 'Content-Type': 'image/webp', 'Cache-Control': 'public, max-age=31536000, immutable', 'Content-Length': String(buf.length) },
      });
    }

    await initTileStore();

    // Disk cache check
    let buf = await readOverview(src.version, variant);

    if (!buf) {
      try {
        pool.ensurePool(src);
        buf = await pool.renderOverview(variant, src.version);
      } catch (err) {
        if (err instanceof pool.TerrainRenderCapacityError) throw err;
        // Fallback: render in main thread
        const { default: sharp } = await import('sharp');
        const { raw, imgW, imgH } = renderOverviewRaw(src, variant);
        const targetSize = variant === 'mobile' ? 1100 : 1600;
        // sharp validates blur sigma at >= 0.3. Keep the overview fallback
        // compatible with the worker renderer below.
        const blurAmount = 0.3;
        const quality = variant === 'mobile' ? 72 : 80;
        buf = await sharp(raw, { raw: { width: imgW, height: imgH, channels: 3 } })
          .resize(targetSize, targetSize, { kernel: 'lanczos3' })
          .blur(blurAmount)
          .webp({ quality, effort: 2 })
          .toBuffer();
      }
      writeOverview(src.version, variant, buf).catch(() => {});
    }

    setBufferLru(terrainImageCache, memKey, buf, 32, OVERVIEW_CACHE_MAX_BYTES);
    return new Response(buf.buffer as ArrayBuffer, {
      headers: { 'Content-Type': 'image/webp', 'Cache-Control': 'public, max-age=31536000, immutable', 'Content-Length': String(buf.length) },
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    const capacityLimited = error instanceof pool.TerrainRenderCapacityError;
    if (!capacityLimited) console.error(`[terrain-image] failed world=${worldId} preset=${preset ?? 'default'} variant=${variant}`, error);
    if (capacityLimited) c.header('Retry-After', '1');
    return c.json({
      error: capacityLimited ? 'Terrain renderer busy' : process.env.NODE_ENV === 'production' ? 'Internal server error' : message,
      code: capacityLimited ? 'TERRAIN_RENDER_BUSY' : 'TERRAIN_IMAGE_FAILED',
    }, capacityLimited ? 503 : 500);
  }
});

// ─── GET /world/terrain-tile/:z/:x/:y ────────────────────────────────────────

worldRouter.get('/terrain-tile/:z/:x/:y', async (c) => {
  const worldId = c.req.query('worldId') ?? 'local';
  const preset = c.req.query('preset');
  const z = Number(c.req.param('z'));
  const tx = Number(c.req.param('x'));
  const ty = Number(c.req.param('y').replace(/\.webp$/, ''));
  const span = 1 << z;
  if (!Number.isInteger(z) || z < 0 || z > TILE_ZMAX
    || !Number.isInteger(tx) || tx < 0 || tx >= span
    || !Number.isInteger(ty) || ty < 0 || ty >= span) {
    return c.json({ error: 'bad tile coords' }, 400);
  }

  const memKey = `${worldId}:v3:${preset ?? 'DEFAULT'}:${z}:${tx}:${ty}`;
  let buf = getBufferLru(terrainTileCache, memKey);
  if (buf) {
    return new Response(buf.buffer as ArrayBuffer, {
      headers: { 'Content-Type': 'image/webp', 'Cache-Control': 'public, max-age=31536000, immutable', 'Content-Length': String(buf.length) },
    });
  }

  await initTileStore();
  const src = await getTerrainSource(worldId, preset);

  buf = await readTile(src.version, z, tx, ty) ?? undefined;

  if (!buf) {
    try {
      pool.ensurePool(src);
      buf = await pool.renderTile(z, tx, ty, src.version);
    } catch (error) {
      if (error instanceof pool.TerrainRenderCapacityError) {
        c.header('Retry-After', '1');
        return c.json({ error: 'Terrain renderer busy', code: 'TERRAIN_RENDER_BUSY' }, 503);
      }
      // Fallback: render in main thread — serve at full 512px, no downscale
      const { default: sharp } = await import('sharp');
      const dim = TILE_PX * 2; // 512
      const raw = renderTileRaw(src, z, tx, ty);
      buf = await sharp(raw, { raw: { width: dim, height: dim, channels: 3 } })
        .webp({ quality: 88, effort: 2 })
        .toBuffer();
    }
    writeTile(src.version, z, tx, ty, buf).catch(() => {});
  }

  setBufferLru(terrainTileCache, memKey, buf, TILE_CACHE_MAX, TILE_CACHE_MAX_BYTES);

  return new Response(buf.buffer as ArrayBuffer, {
    headers: { 'Content-Type': 'image/webp', 'Cache-Control': 'public, max-age=31536000, immutable', 'Content-Length': String(buf.length) },
  });
});

// ─── Pre-warm the low-resolution world overview on explicit admin resets ──────
export async function prewarmTiles(worldId = 'local', opts?: { force?: boolean }): Promise<void> {
  await initTileStore();
  const src = await getTerrainSource(worldId);
  // On force-reset, delete the version directory. Map tiles are rendered on demand.
  if (opts?.force) await deleteTileCacheVersion(src.version);
  pool.ensurePool(src);

  const variant = 'default';
  const existing = await readOverview(src.version, variant);
  if (existing) {
    setBufferLru(terrainImageCache, `${src.version}:${variant}`, existing, 32, OVERVIEW_CACHE_MAX_BYTES);
  } else {
    const buf = await pool.renderOverview(variant, src.version);
    await writeOverview(src.version, variant, buf);
    setBufferLru(terrainImageCache, `${src.version}:${variant}`, buf, 32, OVERVIEW_CACHE_MAX_BYTES);
  }

  pruneOldVersions(2).catch(() => {});
}

export function invalidateTerrainImageCache(worldId?: string) {
  // Cache keys include the terrain algorithm version rather than worldId.
  // Clear decoded/rendered memory caches together after an explicit invalidation.
  void worldId;
  clearBufferCache(terrainImageCache);
  clearBufferCache(regionBorderImageCache);
  terrain3dBinaryCache.clear();
  decodedTerrainCache.clear();
  clearBufferCache(terrainTileCache);
  worldRoadCache.clear();
  pool.disposePool().catch(() => {});
  pruneOldVersions(1).catch(() => {});
}
