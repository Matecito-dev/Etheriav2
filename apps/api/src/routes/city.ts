import { Hono } from "hono";
import { zValidator } from "@hono/zod-validator";
import { prisma } from "@etheria/database";
import { db, COLLECTIONS } from "../infrastructure/matecito.js";
import {
  deleteRecordByLogicalId,
  deleteRecordBySelector,
  getRecordByLogicalId,
  mergeRecordByLogicalId,
  mergeRecordBySelector,
} from "../infrastructure/matecitoRecord.js";
import {
  settleCityResourceLedger,
  canAfford,
  subtractResources,
} from "../domain/resources.js";
import {
  getBuildingCost,
  getBuildingTime,
  getBuildingMaxLevelForTownHall,
  calculateCityStats,
} from "../domain/buildings.js";
import { applyTrainingCostReduction, buildUnitCatalog, getUnitCost, getTrainingTime } from "../domain/units.js";
import { calculateTravelTime } from "../domain/battles.js";
import { ensureWorldTerrain } from "../domain/worldTerrainRuntime.js";
import {
  attackCityAction,
  CityActionError,
  createBuildingAction,
  startResearchAction,
  trainUnitsAction,
  upgradeBuildingAction,
} from "../domain/cityActions.js";
import { sendResourcesAction } from "../domain/tradeActions.js";
import {
  loadTechConfigs,
  getAllTechConfigs,
  getResearchCost,
  getResearchTime,
  canResearch,
  calculateTechBonuses,
} from "../domain/techs.js";
import {
  CreateBuildingRequestSchema,
  TrainUnitsRequestSchema,
  AttackRequestSchema,
  StartResearchRequestSchema,
  SendResourcesRequestSchema,
  BuildingType,
  UnitType,
} from "@etheria/shared";
import { STARTER_BUILDINGS } from "../domain/cityCreation.js";
import { createStarterCityForUser } from "../domain/cityCreation.js";
import { requireMatecitoAuth } from "../infrastructure/authMiddleware.js";
import { getServerClockSnapshot } from "../infrastructure/serverClock.js";
import { rateLimit, userRateLimit } from "../infrastructure/rateLimiter.js";
import { getWorldConfig } from "../domain/worldConfig.js";
import { getAllianceMembershipForUser } from "../domain/alliances.js";
import { normalizeBuildingsByType } from "../domain/buildingNormalization.js";
import { getCityBuildingAvailability } from "../domain/cityBuildingAvailability.js";
import { BUILDING_SIZES } from "../domain/cityBuildingFootprints.js";
import { calculateEffectiveProduction } from "../domain/production.js";
import { getSeasonState } from "../domain/seasons.js";
import { getCityPowerMap } from "../domain/cityPower.js";
import { getActiveMovements } from "../domain/worldActions.js";
import { recordTerrainMetric } from "../infrastructure/perfMetrics.js";
import { getPlayerWorldActivities } from "../domain/playerActivity.js";
import { generateCityName, generatePlayerName } from "../domain/nameGenerator.js";
import { getCityQueueConfig } from "../domain/queueConfigData.js";
import { advanceDailyQuest } from "./dailyQuests.js";
import { unlockAchievement } from "./achievements.js";
import { RACES } from "../domain/raceConfigData.js";
import { pathIntersectsViewport, pointInViewport, validateWorldMapViewport, viewportSectorRange } from "../domain/worldMapSpatial.js";

const genId = () => crypto.randomUUID();

const WORLD_DISPLAY_REGIONS = 10;

function displayRegionForPosition(posX: number, posY: number, map: { width: number; height: number }) {
  const regionX = Math.max(0, Math.min(WORLD_DISPLAY_REGIONS - 1,
    Math.floor((posX + map.width * 0.5) / (map.width / WORLD_DISPLAY_REGIONS))));
  const regionY = Math.max(0, Math.min(WORLD_DISPLAY_REGIONS - 1,
    Math.floor((posY + map.height * 0.5) / (map.height / WORLD_DISPLAY_REGIONS))));
  return { regionX, regionY };
}

/** Expand a viewport to its intersecting, fixed world regions so representatives and counts
 * do not change merely because the camera moved a few pixels across a viewport edge. */
function expandToDisplayRegions(viewport: { minX: number; minY: number; maxX: number; maxY: number; zoom: number },
  map: { width: number; height: number }) {
  const minWorldX = -map.width * 0.5;
  const minWorldY = -map.height * 0.5;
  const sizeX = map.width / WORLD_DISPLAY_REGIONS;
  const sizeY = map.height / WORLD_DISPLAY_REGIONS;
  const minRegion = displayRegionForPosition(viewport.minX, viewport.minY, map);
  const maxRegion = displayRegionForPosition(viewport.maxX, viewport.maxY, map);
  return {
    minX: minWorldX + minRegion.regionX * sizeX,
    minY: minWorldY + minRegion.regionY * sizeY,
    maxX: Math.min(map.width * 0.5, minWorldX + (maxRegion.regionX + 1) * sizeX),
    maxY: Math.min(map.height * 0.5, minWorldY + (maxRegion.regionY + 1) * sizeY),
    zoom: viewport.zoom,
  };
}

function stableCampRank(id: string) {
  let hash = 2166136261;
  for (let i = 0; i < id.length; i++) hash = Math.imul(hash ^ id.charCodeAt(i), 16777619);
  return hash >>> 0;
}

/** Keep strategic camps at their persisted coordinates. Only a few deterministic
 * representatives remain individual; aggregate markers stay at fixed world-region centers. */
function clusterDenseBarbarianCamps(camps: any[], viewport: { zoom: number }, map: { width: number; height: number }, worldId: string) {
  const detailPerRegion = viewport.zoom < 0.7 ? 0 : viewport.zoom < 1.6 ? 1 : viewport.zoom < 2.6 ? 2 : viewport.zoom < 3.4 ? 4 : 8;
  const sizeX = map.width / WORLD_DISPLAY_REGIONS;
  const sizeY = map.height / WORLD_DISPLAY_REGIONS;
  const groups = new Map<string, { regionX: number; regionY: number; camps: any[] }>();
  for (const camp of camps) {
    const { regionX, regionY } = displayRegionForPosition(camp.posX, camp.posY, map);
    const key = `${regionX}:${regionY}`;
    let group = groups.get(key);
    if (!group) {
      group = { regionX, regionY, camps: [] };
      groups.set(key, group);
    }
    group.camps.push(camp);
  }

  const detailCamps: any[] = [];
  const clusters = [...groups.entries()].flatMap(([key, group]) => {
    const ordered = [...group.camps].sort((a, b) => stableCampRank(a.id) - stableCampRank(b.id) || a.id.localeCompare(b.id));
    const detailed = ordered.slice(0, detailPerRegion);
    detailCamps.push(...detailed);
    const count = ordered.length - detailed.length;
    if (count <= 0) return [];
    const centerX = -map.width * 0.5 + (group.regionX + 0.5) * sizeX;
    const centerY = -map.height * 0.5 + (group.regionY + 0.5) * sizeY;
    return [{
      id: `camp-cluster:${worldId}:${key}`,
      posX: centerX,
      posY: centerY,
      cityCount: 0,
      campCount: count,
      totalPower: 0,
    }];
  });
  return { detailCamps, clusters };
}

async function assertCityOwner(cityId: string, userId: string) {
  const cityRes = await db.from(COLLECTIONS.CITIES).eq("id", cityId).getFirst() as any;
  if (!cityRes.data) return null;
  if (cityRes.data.userId !== userId) return "FORBIDDEN" as const;
  return cityRes.data;
}

type TimedCacheEntry<T> = { data: T; cachedAt: number };
const citySnapshotCache = new Map<string, TimedCacheEntry<any>>();
const CITY_SNAPSHOT_TTL_MS = 15_000;
const CITY_SNAPSHOT_CACHE_MAX_ENTRIES = 200;
const WORLD_MAP_CITY_LIMIT = Number(process.env.WORLD_MAP_CITY_LIMIT ?? 200);
const WORLD_MAP_CAMP_LIMIT = Number(process.env.WORLD_MAP_CAMP_LIMIT ?? 200);
const TARGET_CITY_LIMIT = Number(process.env.TARGET_CITY_LIMIT ?? 300);
const RANKING_CITY_LIMIT = Number(process.env.RANKING_CITY_LIMIT ?? 100);
const SEASON_STATE_CACHE_TTL_MS = 15_000;
const SEASON_STATE_CACHE_MAX_ENTRIES = 128;
const seasonStateCache = new Map<string, TimedCacheEntry<any>>();

function getFreshCacheEntry<T>(cache: Map<string, TimedCacheEntry<T>>, key: string, ttlMs: number): TimedCacheEntry<T> | null {
  const entry = cache.get(key);
  if (!entry) return null;
  if (Date.now() - entry.cachedAt > ttlMs) {
    cache.delete(key);
    return null;
  }
  cache.delete(key);
  cache.set(key, entry);
  return entry;
}

function setBoundedCacheEntry<T>(
  cache: Map<string, TimedCacheEntry<T>>,
  key: string,
  entry: TimedCacheEntry<T>,
  ttlMs: number,
  maxEntries: number,
) {
  const now = Date.now();
  for (const [cachedKey, cachedEntry] of cache) {
    if (now - cachedEntry.cachedAt > ttlMs) cache.delete(cachedKey);
  }
  cache.delete(key);
  cache.set(key, entry);
  while (cache.size > maxEntries) {
    const oldestKey = cache.keys().next().value;
    if (oldestKey === undefined) break;
    cache.delete(oldestKey);
  }
}

function sortPendingQueues<T extends { startedAt?: string; completesAt?: string }>(queues: T[]): T[] {
  return [...queues].sort((a, b) => {
    const completesDiff = new Date(a.completesAt ?? 0).getTime() - new Date(b.completesAt ?? 0).getTime();
    if (completesDiff !== 0) return completesDiff;
    return new Date(a.startedAt ?? 0).getTime() - new Date(b.startedAt ?? 0).getTime();
  });
}

function serializeRecord<T>(record: T): T {
  if (!record || typeof record !== "object") return record;
  if (record instanceof Date) return record.toISOString() as T;
  if (Array.isArray(record)) return record.map((item) => serializeRecord(item)) as T;
  return Object.fromEntries(
    Object.entries(record as Record<string, unknown>).map(([key, value]) => [key, serializeRecord(value)])
  ) as T;
}

async function resolveRequestWorldId(userId: string, requestedWorldId?: string | null, cityId?: string | null) {
  if (cityId) {
    const city = await prisma.city.findUnique({ where: { id: cityId }, select: { userId: true, worldId: true } });
    if (!city || city.userId !== userId) return null;
    if (requestedWorldId && requestedWorldId !== city.worldId) return null;
    return city.worldId;
  }
  if (requestedWorldId) {
    const city = await prisma.city.findFirst({ where: { userId, worldId: requestedWorldId }, select: { worldId: true } });
    return city?.worldId ?? null;
  }
  const oldestCity = await prisma.city.findFirst({ where: { userId }, orderBy: [{ createdAt: "asc" }, { id: "asc" }], select: { worldId: true } });
  return oldestCity?.worldId ?? null;
}

async function getCachedSeasonStateDirect(worldId: string) {
  const cached = getFreshCacheEntry(seasonStateCache, worldId, SEASON_STATE_CACHE_TTL_MS);
  if (cached) return cached.data;
  const state = await prisma.worldSeasonState.findFirst({ where: { worldId } });
  const data = serializeRecord(state);
  setBoundedCacheEntry(seasonStateCache, worldId, { data, cachedAt: Date.now() }, SEASON_STATE_CACHE_TTL_MS, SEASON_STATE_CACHE_MAX_ENTRIES);
  return data;
}

async function getAllianceMembershipForUserDirect(userId: string, worldId: string) {
  const membership = await prisma.allianceMember.findFirst({ where: { userId, worldId } });
  if (!membership) return null;
  const alliance = await prisma.alliance.findUnique({ where: { id: membership.allianceId } });
  return serializeRecord({ ...membership, alliance });
}

function buildTechResponse(cityTechRows: Array<{ techId: string; level: number }>, researchQueueRows: any[]) {
  const cityTechs = cityTechRows.map((tech) => ({ techId: tech.techId, level: tech.level }));
  const researchQueue = sortPendingQueues(serializeRecord(researchQueueRows));
  const activeResearch = researchQueue[0] ?? null;
  const queueConfig = getCityQueueConfig();
  const researchSlotsFull = researchQueue.length >= queueConfig.maxSlots.research;

  const techs = getAllTechConfigs().map((cfg) => {
    const unlocked = cityTechs.find((tech) => tech.techId === cfg.techId);
    const currentLevel = unlocked?.level ?? 0;
    const pendingSameTech = researchQueue.filter((queue: any) => queue.techId === cfg.techId).length;
    const targetLevel = currentLevel + pendingSameTech + 1;
    const check = researchSlotsFull
      ? { allowed: false, reason: "Research queue full" }
      : canResearch(cfg.techId, currentLevel + 1, cityTechs as any, null);
    const nextCost = currentLevel < cfg.maxLevel ? getResearchCost(cfg.techId, currentLevel + 1) : null;
    const nextTime = currentLevel < cfg.maxLevel ? getResearchTime(cfg.techId, currentLevel + 1) : null;

    return {
      ...cfg,
      currentLevel,
      canResearch: check.allowed && targetLevel <= cfg.maxLevel,
      researchBlockedReason: check.reason,
      nextLevelCost: nextCost,
      nextLevelTime: nextTime,
    };
  });

  return { techs, activeResearch, researchQueue };
}

async function getPlayInitialSnapshot(cityId: string) {
  const startedAt = performance.now();
  const city = await prisma.city.findUnique({
    where: { id: cityId },
    include: {
      buildings: true,
      units: true,
      buildQueues: { where: { isComplete: false }, orderBy: [{ completesAt: "asc" }, { startedAt: "asc" }] },
      trainingQueues: { where: { isComplete: false }, orderBy: [{ completesAt: "asc" }, { startedAt: "asc" }] },
      researchQueues: { where: { isComplete: false }, orderBy: [{ completesAt: "asc" }, { startedAt: "asc" }] },
      cityTechs: true,
    },
  });
  if (!city) return null;

  const buildings = normalizeLegacyDefenseBuildings(serializeRecord(city.buildings));
  const stats = calculateCityStats(buildings);
  const cityTechs = serializeRecord(city.cityTechs);
  const techBonuses = calculateTechBonuses(cityTechs.map((tech: any) => ({ techId: tech.techId, level: tech.level })));
  const unitCatalog = buildUnitCatalog(cityTechs, techBonuses);
  const [allianceMembership, seasonState, activeBattles, battleReports, gameReportsCount, unreadMailCount, barbarianAlerts] = await Promise.all([
    getAllianceMembershipForUserDirect(city.userId, city.worldId),
    getCachedSeasonStateDirect(city.worldId),
    prisma.battle.findMany({
      where: {
        OR: [{ attackerCityId: cityId }, { defenderCityId: cityId }],
        status: { in: ["MARCHING", "RETURNING"] as any },
      },
      orderBy: { arrivesAt: "asc" },
      take: 20,
    }),
    prisma.battleReport.findMany({
      where: { cityId },
      orderBy: { createdAt: "desc" },
      take: 20,
    }),
    prisma.gameReport.count({ where: { userId: city.userId, readAt: null } as any }).catch(() => 0),
    prisma.mailMessage.count({ where: { recipientUserId: city.userId, readAt: null } }).catch(() => 0),
    prisma.barbarianAttackAlert.findMany({
      where: { cityId, read: false },
      orderBy: { arrivesAt: "asc" },
      take: 10,
    }).catch(() => []),
  ]);

  const activeAllianceEffects = allianceMembership?.allianceId
    ? await prisma.allianceEffect.findMany({
        where: {
          allianceId: allianceMembership.allianceId,
          expiresAt: { gt: new Date() },
        },
      })
    : [];
  const effective = await calculateEffectiveProduction(stats.production, {
    techBonuses,
    allianceEffects: serializeRecord(activeAllianceEffects),
    seasonState,
    cityPosX: city.posX ?? 0,
    cityPosY: city.posY ?? 0,
    worldId: city.worldId ?? undefined,
  });
  const resourceSnapshotAt = new Date();
  const resourceSettlement = settleCityResourceLedger(
    { gold: city.gold, wood: city.wood, stone: city.stone, food: city.food, gems: city.gems },
    effective.production,
    stats.storage,
    new Date(city.lastResourceUpdate ?? city.createdAt),
    resourceSnapshotAt
  );
  const resources = resourceSettlement.resources;
  const buildingAvailability = getCityBuildingAvailability(
    buildings,
    resources,
    serializeRecord(city.buildQueues),
  );
  const researchQueue = serializeRecord(city.researchQueues);

  const snapshot = {
    ...serializeRecord(city),
    lastResourceUpdate: resourceSettlement.lastResourceUpdate.toISOString(),
    buildings,
    buildingAvailability,
    units: serializeRecord(city.units),
    unitCatalog,
    buildQueues: serializeRecord(city.buildQueues),
    trainingQueues: serializeRecord(city.trainingQueues),
    cityTechs,
    researchQueue,
    activeResearch: researchQueue[0] ?? null,
    allianceMembership,
    resources,
    ...stats,
    production: effective.production,
    seasonModifiers: effective.totalMultiplier,
    worldTerrainKind: effective.terrainKind,
    terrainProductionModifier: effective.terrainModifier,
    techBonuses,
    allianceEffects: serializeRecord(activeAllianceEffects),
  };

  setBoundedCacheEntry(citySnapshotCache, cityId, { data: snapshot, cachedAt: Date.now() }, CITY_SNAPSHOT_TTL_MS, CITY_SNAPSHOT_CACHE_MAX_ENTRIES);
  const durationMs = Math.round(performance.now() - startedAt);
  if (durationMs >= 500) console.warn(`[perf] play-initial snapshot ${cityId} ${durationMs}ms`);

  return {
    city: snapshot,
    techs: buildTechResponse(cityTechs, city.researchQueues),
    activeBattles: serializeRecord(activeBattles),
    battleReports: serializeRecord(battleReports),
    unreadCounts: {
      mail: unreadMailCount,
      gameReports: gameReportsCount,
      battleReports: battleReports.filter((report) => !report.read).length,
    },
    barbarianAlerts: serializeRecord(barbarianAlerts),
    seasonState,
    ...getServerClockSnapshot(),
    cacheHints: {
      seasonPollMs: 60_000,
      battlePollMs: 15_000,
      reportsPollMs: 60_000,
      worldMovementsPollMs: 10_000,
    },
  };
}

async function sleep(ms: number) {
  await new Promise((resolve) => setTimeout(resolve, ms));
}

async function withDbRetry<T>(fn: () => Promise<T>, attempts: number = 3): Promise<T> {
  let lastError: unknown = null;
  for (let index = 0; index < attempts; index++) {
    try {
      const result: any = await fn();
      const error = result?.error ?? result?.err;
      if (error) {
        throw new Error(typeof error === "string" ? error : (error.message ?? JSON.stringify(error)));
      }
      return result as T;
    } catch (error) {
      lastError = error;
      await sleep(250 * (index + 1));
    }
  }
  throw lastError instanceof Error ? lastError : new Error(String(lastError));
}

function normalizeLegacyDefenseBuildings(buildings: any[]) {
  const defenseBuildings = buildings.filter((b) => b.type === "WALL" || b.type === "TOWER");
  if (defenseBuildings.length === 0) return buildings;

  const primaryTower = defenseBuildings.find((b) => b.type === "TOWER") ?? defenseBuildings[0];
  const mergedLevel = Math.max(...defenseBuildings.map((b) => b.level ?? 1));

  return [
    ...buildings.filter((b) => b.type !== "WALL" && b.type !== "TOWER"),
    { ...primaryTower, type: "TOWER", level: mergedLevel },
  ];
}

function calculateCancellationRefund(cost: { gold: number; wood: number; stone: number; food: number; gems: number }) {
  return {
    gold: Math.floor(cost.gold * 0.5),
    wood: Math.floor(cost.wood * 0.5),
    stone: Math.floor(cost.stone * 0.5),
    food: Math.floor(cost.food * 0.5),
    gems: Math.floor(cost.gems * 0.5),
  };
}

function scheduleSequentialQueueAfterCancellation(
  pendingQueues: any[],
  durationForQueue: (queue: any) => number,
  now: Date
) {
  const sorted = sortPendingQueues(pendingQueues);
  let cursorMs = now.getTime();
  return sorted.map((queue, index) => {
    const currentStartedAt = new Date(queue.startedAt ?? 0).getTime();
    const currentCompletesAt = new Date(queue.completesAt ?? 0).getTime();
    if (index === 0 && currentStartedAt <= now.getTime() && currentCompletesAt > now.getTime()) {
      cursorMs = currentCompletesAt;
      return {
        queue,
        startedAt: new Date(currentStartedAt).toISOString(),
        completesAt: new Date(currentCompletesAt).toISOString(),
      };
    }

    const startedAt = new Date(cursorMs);
    const completesAt = new Date(cursorMs + durationForQueue(queue) * 1000);
    cursorMs = completesAt.getTime();
    return {
      queue,
      startedAt: startedAt.toISOString(),
      completesAt: completesAt.toISOString(),
    };
  });
}

async function rescheduleBuildQueues(cityId: string, now: Date) {
  const queuesRes = await db.from(COLLECTIONS.BUILD_QUEUES)
    .eq("cityId", cityId)
    .eq("isComplete", false)
    .get() as any;
  const schedules = scheduleSequentialQueueAfterCancellation(
    queuesRes.data ?? [],
    (queue) => getBuildingTime(queue.buildingType as BuildingType, Number(queue.targetLevel ?? 1)),
    now
  );
  await Promise.all(schedules.map(({ queue, startedAt, completesAt }) =>
    mergeRecordBySelector(COLLECTIONS.BUILD_QUEUES, queue, { startedAt, completesAt })
  ));
}

async function rescheduleTrainingQueues(cityId: string, now: Date) {
  const queuesRes = await db.from(COLLECTIONS.TRAINING_QUEUES)
    .eq("cityId", cityId)
    .eq("isComplete", false)
    .get() as any;
  const schedules = scheduleSequentialQueueAfterCancellation(
    queuesRes.data ?? [],
    (queue) => getTrainingTime(queue.unitType as UnitType, Number(queue.count ?? 1)),
    now
  );
  await Promise.all(schedules.map(({ queue, startedAt, completesAt }) =>
    mergeRecordBySelector(COLLECTIONS.TRAINING_QUEUES, queue, { startedAt, completesAt })
  ));
}

async function rescheduleResearchQueues(cityId: string, now: Date) {
  const queuesRes = await db.from(COLLECTIONS.RESEARCH_QUEUES)
    .eq("cityId", cityId)
    .eq("isComplete", false)
    .get() as any;
  const schedules = scheduleSequentialQueueAfterCancellation(
    queuesRes.data ?? [],
    (queue) => getResearchTime(queue.techId, Number(queue.targetLevel ?? 1)),
    now
  );
  await Promise.all(schedules.map(({ queue, startedAt, completesAt }) =>
    mergeRecordBySelector(COLLECTIONS.RESEARCH_QUEUES, queue, { startedAt, completesAt })
  ));
}

function actionErrorResponse(c: any, error: unknown) {
  if (error instanceof CityActionError) {
    return c.json({ error: error.message, ...error.details }, error.status as any);
  }
  throw error;
}

// ─── Helper: Get city with live resources ───

async function getCityWithResources(cityId: string) {
  try {
    const cityRes = await withDbRetry(() => db.from(COLLECTIONS.CITIES).eq('id', cityId).getFirst() as any, 5) as any;
    const city = cityRes.data;
    if (!city) return null;

    await reconcileExpiredBuildQueues(cityId);
    await cleanupDuplicateBuildings(cityId);

    const [buildingsRes, unitsRes, buildQueuesRes, trainingQueuesRes, cityTechsRes, researchQueueRes, freshCityRes] = await Promise.all([
      withDbRetry(() => db.from(COLLECTIONS.BUILDINGS).eq("cityId", cityId).get(), 5),
      withDbRetry(() => db.from(COLLECTIONS.UNITS).eq("cityId", cityId).get(), 5),
      withDbRetry(() => db.from(COLLECTIONS.BUILD_QUEUES).eq("cityId", cityId).eq("isComplete", false).get(), 5),
      withDbRetry(() => db.from(COLLECTIONS.TRAINING_QUEUES).eq("cityId", cityId).eq("isComplete", false).get(), 5),
      withDbRetry(() => db.from(COLLECTIONS.CITY_TECHS).eq("cityId", cityId).get(), 5),
      withDbRetry(() => db.from(COLLECTIONS.RESEARCH_QUEUES).eq("cityId", cityId).eq("isComplete", false).get(), 5),
      withDbRetry(() => db.from(COLLECTIONS.CITIES).eq("id", cityId).getFirst(), 5),
    ]);
    const freshCity = (freshCityRes as any).data ?? city;

    let buildings = normalizeLegacyDefenseBuildings((buildingsRes as any).data ?? []);
    const units = (unitsRes as any).data ?? [];
    const buildQueues = await normalizeActiveBuildQueues(cityId, (buildQueuesRes as any).data ?? []);
    const trainingQueues = sortPendingQueues((trainingQueuesRes as any).data ?? []);
    const cityTechs = (cityTechsRes as any).data ?? [];
    const researchQueue = sortPendingQueues((researchQueueRes as any).data ?? []);
    const activeResearch = researchQueue[0] ?? null;
    const allianceMembership = await getAllianceMembershipForUser(city.userId, city.worldId);

    if (buildings.length === 0) {
      console.warn(`[City ${cityId}] Buildings lookup returned empty set; skipping auto-repair on live read`);
    }

    const stats = calculateCityStats(buildings);
    const techBonuses = calculateTechBonuses(cityTechs.map((tech: any) => ({ techId: tech.techId, level: tech.level })));
    const unitCatalog = buildUnitCatalog(cityTechs, techBonuses);
    const activeAllianceEffects = allianceMembership?.allianceId
      ? ((await db.from(COLLECTIONS.ALLIANCE_EFFECTS).eq("allianceId", allianceMembership.allianceId).get() as any).data ?? [])
          .filter((effect: any) => new Date(effect.expiresAt).getTime() > Date.now())
      : [];

    const seasonState = await getSeasonState(freshCity.worldId ?? undefined);
    const effective = await calculateEffectiveProduction(stats.production, {
      techBonuses,
      allianceEffects: activeAllianceEffects,
      seasonState,
      cityPosX: freshCity.posX ?? 0,
      cityPosY: freshCity.posY ?? 0,
      worldId: freshCity.worldId ?? undefined,
    });
    const effectiveProduction = effective.production;

    const resourceSnapshotAt = new Date();
    const resourceSettlement = settleCityResourceLedger(
      { gold: freshCity.gold, wood: freshCity.wood, stone: freshCity.stone, food: freshCity.food, gems: freshCity.gems },
      effectiveProduction,
      stats.storage,
      new Date(freshCity.lastResourceUpdate ?? freshCity.createdAt),
      resourceSnapshotAt
    );
    const resources = resourceSettlement.resources;

    const snapshot = {
      ...freshCity,
      lastResourceUpdate: resourceSettlement.lastResourceUpdate.toISOString(),
      buildings,
      units,
      unitCatalog,
      buildQueues,
      trainingQueues,
      cityTechs,
      researchQueue,
      activeResearch,
      allianceMembership,
      resources,
      ...stats,
      production: effectiveProduction,
      seasonModifiers: effective.totalMultiplier,
      worldTerrainKind: effective.terrainKind,
      terrainProductionModifier: effective.terrainModifier,
      techBonuses,
      allianceEffects: activeAllianceEffects,
    };

    setBoundedCacheEntry(citySnapshotCache, cityId, { data: snapshot, cachedAt: Date.now() }, CITY_SNAPSHOT_TTL_MS, CITY_SNAPSHOT_CACHE_MAX_ENTRIES);
    return snapshot;
  } catch (error) {
    const cached = getFreshCacheEntry(citySnapshotCache, cityId, CITY_SNAPSHOT_TTL_MS);
    if (cached) {
      console.warn(`[City ${cityId}] Serving cached snapshot after transient read failure: ${String((error as any)?.message ?? error)}`);
      return cached.data;
    }
    throw error;
  }
}

async function normalizeActiveBuildQueues(cityId: string, queues: any[]) {
  const byBuilding = new Map<string, any[]>();
  for (const queue of queues) {
    const queueKey = `${queue.cityId}:${queue.buildingType}`;
    const list = byBuilding.get(queueKey) ?? [];
    list.push(queue);
    byBuilding.set(queueKey, list);
  }

  const normalized: any[] = [];
  for (const group of byBuilding.values()) {
    group.sort((a, b) => {
      const startedDiff = new Date(b.startedAt).getTime() - new Date(a.startedAt).getTime();
      if (startedDiff !== 0) return startedDiff;
      const levelDiff = (b.targetLevel ?? 0) - (a.targetLevel ?? 0);
      if (levelDiff !== 0) return levelDiff;
      return 0;
    });

    const [primary, ...duplicates] = group;
    if (!primary) continue;

    for (const dup of duplicates) {
      await deleteRecordBySelector(COLLECTIONS.BUILD_QUEUES, dup);
    }

    const buildingRes = await getRecordByLogicalId(COLLECTIONS.BUILDINGS, primary.buildingId) as any;
    const currentLevel = buildingRes.data?.level ?? 0;
    if (currentLevel >= (primary.targetLevel ?? 0)) {
      await deleteRecordBySelector(COLLECTIONS.BUILD_QUEUES, primary);
      continue;
    }

    normalized.push(primary);
  }

  normalized.sort((a, b) => new Date(a.startedAt).getTime() - new Date(b.startedAt).getTime());
  return normalized;
}

async function reconcileExpiredBuildQueues(cityId: string) {
  const queuesRes = await db.from(COLLECTIONS.BUILD_QUEUES)
    .eq("cityId", cityId)
    .eq("isComplete", false)
    .get() as any;

  const activeQueues = (queuesRes.data ?? []).slice().sort((a: any, b: any) => new Date(a.startedAt).getTime() - new Date(b.startedAt).getTime());
  if (activeQueues.length === 0) return;

  const byBuilding = new Map<string, any[]>();
  for (const queue of activeQueues) {
    const queueKey = `${queue.cityId}:${queue.buildingType}`;
    const list = byBuilding.get(queueKey) ?? [];
    list.push(queue);
    byBuilding.set(queueKey, list);
  }

  const now = new Date();
  for (const queues of byBuilding.values()) {
    queues.sort((a, b) => {
      const startedDiff = new Date(b.startedAt).getTime() - new Date(a.startedAt).getTime();
      if (startedDiff !== 0) return startedDiff;
      const levelDiff = (b.targetLevel ?? 0) - (a.targetLevel ?? 0);
      if (levelDiff !== 0) return levelDiff;
      return 0;
    });

    const [primary, ...duplicates] = queues;

    for (const dup of duplicates) {
      await deleteRecordBySelector(COLLECTIONS.BUILD_QUEUES, dup);
    }

    if (!primary) continue;
    if (new Date(primary.completesAt) > now) continue;

    const buildingRes = await getRecordByLogicalId(COLLECTIONS.BUILDINGS, primary.buildingId) as any;
    if (buildingRes.data) {
      await mergeRecordBySelector(COLLECTIONS.BUILDINGS, buildingRes.data, {
        level: primary.targetLevel,
        upgradedAt: now.toISOString(),
      });
    }

    await deleteRecordBySelector(COLLECTIONS.BUILD_QUEUES, primary);

    const cityBuildings = await db.from(COLLECTIONS.BUILDINGS)
      .eq("cityId", cityId)
      .get() as any;

    const stats = calculateCityStats(cityBuildings.data ?? []);
    const cityRes = await getRecordByLogicalId(COLLECTIONS.CITIES, cityId) as any;
    if (cityRes.data) {
      await mergeRecordBySelector(COLLECTIONS.CITIES, cityRes.data, {
        goldPerHour: stats.production.goldPerHour,
        woodPerHour: stats.production.woodPerHour,
        stonePerHour: stats.production.stonePerHour,
        foodPerHour: stats.production.foodPerHour,
        maxGold: stats.storage.maxGold,
        maxWood: stats.storage.maxWood,
        maxStone: stats.storage.maxStone,
        maxFood: stats.storage.maxFood,
      });
    }
  }
}

async function cleanupDuplicateBuildings(cityId: string) {
  const buildingsRes = await db.from(COLLECTIONS.BUILDINGS).eq("cityId", cityId).get() as any;
  const buildings = normalizeLegacyDefenseBuildings((buildingsRes.data ?? []));
  const activeQueuesRes = await db.from(COLLECTIONS.BUILD_QUEUES)
    .eq("cityId", cityId)
    .eq("isComplete", false)
    .get() as any;
  const activeBuildingIds = new Set<string>((activeQueuesRes.data ?? []).map((queue: any) => queue.buildingId));
  const deduped = normalizeBuildingsByType(buildings as any[], activeBuildingIds);
  if (deduped.removed.length === 0) return;

  const queueUpdates: Promise<any>[] = [];
  for (const removed of deduped.removed as any[]) {
    const primary = deduped.primaryByType.get(String(removed.type));
    if (!primary) continue;

    queueUpdates.push(
      db.from(COLLECTIONS.BUILD_QUEUES)
        .eq("cityId", cityId)
        .eq("buildingId", removed.id)
        .eq("isComplete", false)
        .merge({ buildingId: primary.id, buildingType: primary.type })
        .execute()
    );
  }

  await Promise.all([
    ...queueUpdates,
    ...deduped.removed.map((building) =>
      deleteRecordBySelector(COLLECTIONS.BUILDINGS, building)
    ),
  ]);
}

// ─── Starter Data ───

// Starter data moved to domain/cityCreation.ts (shared by auth register)

// ─── Routes ───

const cityRouter = new Hono();

// Bootstrap for authenticated user: ensure game profile + a starter city exists.
cityRouter.post("/bootstrap", requireMatecitoAuth(), async (c) => {
  const startedAt = performance.now();
  const userId = c.get("userId");
  try {
    const body = await c.req.json().catch(() => ({}));
    const desiredCityName =
      typeof body.cityName === "string" && body.cityName.trim().length >= 2 ? body.cityName.trim() : generateCityName(userId);

    // Game profile doc (separate from Matecito Auth users).
    const profileRes = await db.from(COLLECTIONS.USERS).eq("id", userId).getFirst() as any;
    if (!profileRes.data) {
      const now = new Date().toISOString();
      await db.from(COLLECTIONS.USERS).insert({
        id: userId,
        email: typeof body.email === "string" ? body.email : null,
        name: typeof body.name === "string" ? body.name : generatePlayerName(userId),
        createdAt: now,
        updatedAt: now,
      });
    }

    const requestedCityId = typeof body.cityId === "string" && body.cityId.trim() ? body.cityId.trim() : null;
    const requestedWorldId = typeof body.worldId === "string" && body.worldId.trim() ? body.worldId.trim() : null;
    const existingCity = requestedCityId
      ? await prisma.city.findFirst({ where: { id: requestedCityId, userId }, select: { id: true, worldId: true, race: true, name: true } })
      : await prisma.city.findFirst({
          where: { userId, ...(requestedWorldId ? { worldId: requestedWorldId } : {}) },
          orderBy: [{ createdAt: "asc" }, { id: "asc" }],
          select: { id: true, worldId: true, race: true, name: true },
        });
    if (requestedCityId && !existingCity) return c.json({ error: "La ciudad no pertenece a tu cuenta.", code: "CITY_NOT_OWNED" }, 403);
    if (existingCity && requestedWorldId && existingCity.worldId !== requestedWorldId) {
      return c.json({ error: "La ciudad no pertenece al mundo seleccionado.", code: "CITY_WORLD_MISMATCH" }, 400);
    }

    let selectedWorldId = requestedWorldId ?? existingCity?.worldId ?? null;
    if (!selectedWorldId) {
      const firstWorld = await prisma.world.findFirst({ where: { status: "ACTIVE" }, orderBy: [{ sortOrder: "asc" }, { createdAt: "asc" }], select: { id: true } });
      selectedWorldId = firstWorld?.id ?? null;
    }
    if (!selectedWorldId) return c.json({ error: "No hay mundos disponibles.", code: "WORLD_UNAVAILABLE" }, 503);
    const world = await prisma.world.findUnique({ where: { id: selectedWorldId }, select: { id: true, status: true } });
    if (!world || world.status !== "ACTIVE") return c.json({ error: "El mundo seleccionado no está disponible.", code: "WORLD_UNAVAILABLE" }, 404);

    let cityId = existingCity?.id ?? null;
    let isNewPlayer = false;
    if (!cityId) {
      const race = typeof body.race === "string" ? body.race.trim().toUpperCase() : "";
      if (!(race in RACES)) return c.json({ error: "Selecciona una raza válida para este mundo.", code: "RACE_REQUIRED" }, 400);
      const created = await createStarterCityForUser({ userId, cityName: desiredCityName, race, worldId: selectedWorldId });
      if ("error" in created) return c.json({ error: created.error, code: "CITY_CREATE_FAILED" }, 503);
      cityId = created.cityId;
      isNewPlayer = true;
    }
    if (isNewPlayer) {
      try {
        const { createActivityFeedEntry } = await import('./activityFeed.js');
        await createActivityFeedEntry('PLAYER_JOINED', desiredCityName, cityId!, { userId });
      } catch (_) { /* non-critical */ }
    }

    const userRow = await prisma.user.findUnique({ where: { id: userId }, select: { tutorialStep: true } });
    const durationMs = Math.round(performance.now() - startedAt);
    if (durationMs >= 500) console.info(`[perf] bootstrap user=${userId} city=${cityId} ${durationMs}ms`);
    const city = isNewPlayer
      ? await prisma.city.findUnique({ where: { id: cityId! }, select: { id: true, worldId: true, race: true, name: true } })
      : existingCity;
    return c.json({ city: city ?? { id: cityId, worldId: selectedWorldId }, cityId, worldId: city?.worldId ?? selectedWorldId, tutorialStep: userRow?.tutorialStep ?? 0, created: isNewPlayer });
  } catch (error) {
    const durationMs = Math.round(performance.now() - startedAt);
    console.error(`[bootstrap] failed user=${userId} ${durationMs}ms`, error);
    return c.json({
      error: error instanceof Error ? error.message : "Bootstrap failed",
      code: "BOOTSTRAP_FAILED",
    }, 500);
  }
});

// Create Starter City (guest flow — rate limited)
cityRouter.post("/create", rateLimit({ name: "city-create", windowMs: 60_000 * 10, max: 3 }), async (c) => {
  const body = await c.req.json().catch(() => ({}));
  const cityName = typeof body.name === "string" && body.name.trim().length >= 2
    ? body.name.trim()
    : generateCityName(String(Date.now()));

  const now = new Date().toISOString();
  const userId = genId();

  // Create user placeholder
  await db.from(COLLECTIONS.USERS).insert({
    id: userId,
    email: `player_${Date.now()}@etheria.game`,
    name: generatePlayerName(userId),
    createdAt: now,
  });

  const created = await createStarterCityForUser({ userId, cityName });
  if ("error" in created) return c.json({ error: created.error }, 503);

  return c.json({ city: { id: created.cityId }, cityId: created.cityId, message: "City created with starter buildings" });
});

// ─── List cities (for attack target selection) ───

cityRouter.get("/list/all", requireMatecitoAuth(), async (c) => {
  const worldId = await resolveRequestWorldId(c.get("userId"), c.req.query("worldId"), c.req.query("cityId"));
  if (!worldId) return c.json({ error: "City not found in the requested world" }, 403);
  const rawCities = await prisma.city.findMany({
    where: { worldId },
    orderBy: { createdAt: "desc" },
    take: TARGET_CITY_LIMIT,
  });
  const memberships = await prisma.allianceMember.findMany({
    where: { worldId, userId: { in: rawCities.map((city) => city.userId) } },
    select: { userId: true, allianceId: true },
  });
  const allianceByUser = new Map(memberships.map((m: any) => [`${m.userId}:${m.worldId}`, m.allianceId]));
  const powerByCity = await getCityPowerMap(rawCities.map((city: any) => city.id));

  const cities = rawCities.map((city: any) => ({
    id: city.id,
    name: city.name,
    userId: city.userId,
    allianceId: allianceByUser.get(`${city.userId}:${city.worldId}`) ?? null,
    posX: city.posX,
    posY: city.posY,
    power: powerByCity.get(city.id)?.total ?? 0,
  }));
  return c.json({ cities });
});

cityRouter.get("/ranking/all", requireMatecitoAuth(), async (c) => {
  const worldId = await resolveRequestWorldId(c.get("userId"), c.req.query("worldId"), c.req.query("cityId"));
  if (!worldId) return c.json({ error: "City not found in the requested world" }, 403);
  const cities = await prisma.city.findMany({ where: { worldId }, orderBy: { createdAt: "desc" }, take: RANKING_CITY_LIMIT });
  const powerByCity = await getCityPowerMap(cities.map((city) => city.id));

  const members = await prisma.allianceMember.findMany({
    where: { worldId, userId: { in: cities.map((city) => city.userId) } },
    select: { userId: true, worldId: true, allianceId: true },
  });
  const memberByUserId = new Map<string, string>(members.map((m: any) => [`${m.userId}:${m.worldId}`, m.allianceId]));
  const allianceIds = [...new Set(members.map((m) => m.allianceId))];
  const alliances = allianceIds.length > 0
    ? await prisma.alliance.findMany({ where: { id: { in: allianceIds } }, select: { id: true, name: true } })
    : [];
  const allianceByAllianceId = new Map<string, string>(alliances.map((a: any) => [a.id, a.name]));

  const ranking = cities
    .map((city) => {
      const power = powerByCity.get(city.id) ?? { buildings: 0, army: 0, research: 0, total: 0 };
      const allianceId = memberByUserId.get(`${city.userId}:${city.worldId}`);
      return {
        cityId: city.id,
        cityName: city.name,
        userId: city.userId,
        posX: city.posX,
        posY: city.posY,
        allianceId: allianceId ?? null,
        allianceName: allianceId ? allianceByAllianceId.get(allianceId) ?? null : null,
        power: power.total,
        powerBreakdown: {
          buildings: power.buildings,
          army: power.army,
          research: power.research,
        },
      };
    })
    .sort((a, b) => b.power - a.power)
    .map((entry, index) => ({ rank: index + 1, ...entry }));

  return c.json({ ranking });
});

cityRouter.patch("/:id/name", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);

  const body = await c.req.json().catch(() => ({}));
  const name = typeof body.name === "string" ? body.name.trim() : "";
  if (name.length < 2 || name.length > 30) {
    return c.json({ error: "City name must be between 2 and 30 characters" }, 400);
  }

  await mergeRecordBySelector(COLLECTIONS.CITIES, ownership, {
    name,
    updatedAt: new Date().toISOString(),
  });

  return c.json({ success: true, city: { ...ownership, name } });
});

// World map endpoints must be registered before "/:id" to avoid route capture.
cityRouter.get("/world-map/viewport", requireMatecitoAuth(), async (c) => {
  const userId = c.get("userId");
  const worldId = await resolveRequestWorldId(userId, c.req.query("worldId"), c.req.query("cityId"));
  if (!worldId) return c.json({ error: "City not found in the requested world" }, 403);
  const config = await getWorldConfig(worldId);
  const viewport = validateWorldMapViewport({
    minX: c.req.query("minX"), minY: c.req.query("minY"),
    maxX: c.req.query("maxX"), maxY: c.req.query("maxY"),
    zoom: c.req.query("zoom") ?? 0.16,
  }, config);
  if (!viewport) return c.json({ error: "El rectángulo visible no es válido para este mundo.", code: "INVALID_VIEWPORT" }, 400);
  const sector = viewportSectorRange(viewport, config);
  const where = {
    worldId,
    sectorX: { gte: sector.minX, lte: sector.maxX },
    sectorY: { gte: sector.minY, lte: sector.maxY },
  };
  let coarse = viewport.zoom <= 0.055;
  let cities: any[] = [];
  let camps: any[] = [];
  let clusters: any[] = [];
  const adaptiveDensity = c.req.query("density") === "adaptive";
  const campViewport = adaptiveDensity ? expandToDisplayRegions(viewport, config.map) : viewport;
  const campSector = viewportSectorRange(campViewport, config);
  const campWhere = {
    worldId,
    sectorX: { gte: campSector.minX, lte: campSector.maxX },
    sectorY: { gte: campSector.minY, lte: campSector.maxY },
  };
  const readSectorClusters = async () => {
    const [cityGroups, campGroups] = await Promise.all([
      prisma.city.groupBy({ by: ["sectorX", "sectorY"], where, _count: { _all: true }, _sum: { power: true } }),
      prisma.barbarianCamp.groupBy({ by: ["sectorX", "sectorY"], where: { ...campWhere, status: "ACTIVE" }, _count: { _all: true } }),
    ]);
    const combined = new Map<string, any>();
    const getRegion = (sectorX: number, sectorY: number) => {
      const cellX = Math.min(config.map.terrainCols - 1, sectorX * 64 + 32);
      const cellY = Math.min(config.map.terrainRows - 1, sectorY * 64 + 32);
      const worldX = cellX / (config.map.terrainCols - 1) * config.map.width - config.map.width / 2;
      const worldY = cellY / (config.map.terrainRows - 1) * config.map.height - config.map.height / 2;
      return displayRegionForPosition(worldX, worldY, config.map);
    };
    for (const group of cityGroups) {
      const { regionX, regionY } = getRegion(group.sectorX, group.sectorY);
      const key = `${regionX}:${regionY}`;
      const item = combined.get(key) ?? { regionX, regionY, cityCount: 0, campCount: 0, totalPower: 0 };
      item.cityCount += group._count._all;
      item.totalPower += group._sum.power ?? 0;
      combined.set(key, item);
    }
    for (const group of campGroups) {
      const { regionX, regionY } = getRegion(group.sectorX, group.sectorY);
      const key = `${regionX}:${regionY}`;
      const item = combined.get(key) ?? { regionX, regionY, cityCount: 0, campCount: 0, totalPower: 0 };
      item.campCount += group._count._all;
      combined.set(key, item);
    }
    return [...combined.values()].map((item) => {
      return {
        id: `cluster:${worldId}:${item.regionX}:${item.regionY}`,
        posX: -config.map.width * 0.5 + (item.regionX + 0.5) * (config.map.width / WORLD_DISPLAY_REGIONS),
        posY: -config.map.height * 0.5 + (item.regionY + 0.5) * (config.map.height / WORLD_DISPLAY_REGIONS),
        cityCount: item.cityCount,
        campCount: item.campCount,
        totalPower: item.totalPower,
      };
    });
  };
  if (coarse) {
    clusters = await readSectorClusters();
  } else {
    const [cityRows, campRows] = await Promise.all([
      prisma.city.findMany({
        where: { ...where, posX: { gte: Math.floor(viewport.minX), lte: Math.ceil(viewport.maxX) }, posY: { gte: Math.floor(viewport.minY), lte: Math.ceil(viewport.maxY) } },
        select: { id: true, name: true, posX: true, posY: true, userId: true, worldId: true, power: true, race: true },
        take: 1501,
      }),
      prisma.barbarianCamp.findMany({
        where: { ...campWhere, status: "ACTIVE", posX: { gte: Math.floor(campViewport.minX), lte: Math.ceil(campViewport.maxX) }, posY: { gte: Math.floor(campViewport.minY), lte: Math.ceil(campViewport.maxY) } },
        select: { id: true, name: true, level: true, archetype: true, posX: true, posY: true, zoneId: true, status: true, worldId: true },
        take: 1501,
      }),
    ]);
    if (cityRows.length > 1500 || campRows.length > 1500) {
      // Preserve the map at dense locations by returning a sector overview;
      // do not fail the whole viewport just because a large city cluster exists.
      coarse = true;
      clusters = await readSectorClusters();
    } else {
      cities = cityRows;
      camps = campRows;
      if (adaptiveDensity && campRows.length > 24) {
        const grouped = clusterDenseBarbarianCamps(campRows, viewport, config.map, worldId);
        camps = grouped.detailCamps;
        clusters = grouped.clusters;
      }
    }
  }
  // Cursor is captured before the snapshot reads. Changes racing with the
  // snapshot are replayed after subscribe; duplicates are safer than gaps.
  const revision = await prisma.realtimeOutboxEvent.findFirst({ where: { worldId }, orderBy: { id: "desc" }, select: { id: true } });
  const [mapUsers, memberships] = await Promise.all([
    cities.length ? prisma.user.findMany({ where: { id: { in: [...new Set(cities.map((item) => item.userId))] } }, select: { id: true, heraldry: true } }) : Promise.resolve([]),
    cities.length ? prisma.allianceMember.findMany({ where: { userId: { in: [...new Set(cities.map((item) => item.userId))] }, worldId }, select: { userId: true, allianceId: true, alliance: { select: { name: true, tag: true, heraldry: true } } } }) : Promise.resolve([]),
  ]);
  const heraldryByUser = new Map(mapUsers.map((item) => [item.id, item.heraldry]));
  const membershipByUser = new Map(memberships.map((item: any) => [item.userId, item]));
  const publicCities = cities.map((city) => {
    const membership: any = membershipByUser.get(city.userId);
    return {
      id: city.id, name: city.name, posX: city.posX, posY: city.posY,
      userId: city.userId, worldId: city.worldId, power: city.power, race: city.race,
      allianceId: membership?.allianceId ?? null,
      allianceName: membership?.alliance?.name ?? null,
      allianceTag: membership?.alliance?.tag ?? null,
      heraldry: heraldryByUser.get(city.userId) ?? null,
      allianceHeraldry: membership?.alliance?.heraldry ?? null,
    };
  });
  let movements: any[] = [];
  if (!coarse) {
    const projections = await prisma.$queryRaw<Array<{
      sourceId: string; sourceType: string; movementType: string; status: string; isOwn: boolean;
      fromX: number; fromY: number; toX: number; toY: number;
      path: unknown; startedAt: Date; arrivesAt: Date; resolvedAt: Date | null; returnsAt: Date | null;
    }>>`
      SELECT p."sourceId", p."sourceType", p."movementType", p."status", p."fromX", p."fromY", p."toX", p."toY", p."path",
             p."startedAt", p."arrivesAt", p."resolvedAt", p."returnsAt",
             CASE
               WHEN p."sourceType" = 'battle' THEN EXISTS (
                 SELECT 1 FROM "battles" b JOIN "cities" c ON c."id" = b."attackerCityId"
                 WHERE b."id" = p."sourceId" AND c."userId" = ${userId} AND c."worldId" = p."worldId")
               WHEN p."sourceType" = 'barbarian_battle' THEN EXISTS (
                 SELECT 1 FROM "barbarian_battles" b JOIN "cities" c ON c."id" = b."attackerCityId"
                 WHERE b."id" = p."sourceId" AND c."userId" = ${userId} AND c."worldId" = p."worldId")
               WHEN p."sourceType" = 'trade_caravan' THEN EXISTS (
                 SELECT 1 FROM "trade_caravans" t JOIN "cities" c
                   ON c."id" IN (t."senderCityId", t."recipientCityId")
                 WHERE t."id" = p."sourceId" AND c."userId" = ${userId} AND c."worldId" = p."worldId")
               ELSE FALSE
             END AS "isOwn"
      FROM "world_map_movement_projections" p
      WHERE p."worldId" = ${worldId}
        AND p."status" IN ('MARCHING', 'RETURNING')
        AND p."minX" <= ${viewport.maxX} AND p."maxX" >= ${viewport.minX}
        AND p."minY" <= ${viewport.maxY} AND p."maxY" >= ${viewport.minY}
        AND box(point(p."minX", p."minY"), point(p."maxX", p."maxY"))
            && box(point(${viewport.minX}, ${viewport.minY}), point(${viewport.maxX}, ${viewport.maxY}))
      ORDER BY p."arrivesAt" ASC, p."id" ASC
      LIMIT 2000
    `;
    movements = projections.filter((movement) => pathIntersectsViewport(movement.path, viewport)).map((movement) => ({
      id: movement.sourceId,
      isOwn: movement.isOwn,
      type: movement.movementType,
      status: movement.status,
      from: { x: movement.fromX, y: movement.fromY, name: "Tropas" },
      to: { x: movement.toX, y: movement.toY, name: "Marcha" },
      startedAt: movement.startedAt.toISOString(),
      arrivesAt: movement.arrivesAt.toISOString(),
      ...(movement.resolvedAt ? { resolvedAt: movement.resolvedAt.toISOString() } : {}),
      ...(movement.returnsAt ? { returnsAt: movement.returnsAt.toISOString() } : {}),
      path: Array.isArray(movement.path) ? movement.path : [],
    }));
  }
  const map = config.map;
  // Use the exact V3 terrain identity served by /world/terrain/manifest.
  // Rebuilding a second, similar-looking revision string here diverges when
  // the preset, generator version, or active authoring design changes.
  const terrainVersion = (await ensureWorldTerrain(worldId, map.terrainPreset)).version;
  const payload = {
    worldId,
    entityRevision: revision?.id.toString() ?? "0",
    map: { ...map, terrainVersion },
    cities: publicCities,
    barbarianCamps: camps,
    clusters,
    movements,
    zoomLevel: coarse ? "overview" : "regional",
    serverTime: new Date().toISOString(),
  };
  const responseBody = JSON.stringify(payload);
  recordTerrainMetric("entity_viewport_response", undefined, {
    entityViewportRequests: 1,
    entityViewportBytes: Buffer.byteLength(responseBody),
    entityViewportCities: publicCities.length,
    entityViewportCamps: camps.length,
    entityViewportClusters: clusters.length,
    entityViewportMovements: movements.length,
  });
  // Viewport entities carry the terrain revision used by the active world.
  // Keep them paired with the no-store terrain manifest instead of letting a
  // browser, proxy, or CDN replay a one-second-old snapshot after publication.
  return c.body(responseBody, 200, { "Content-Type": "application/json; charset=UTF-8", "Cache-Control": "private, no-store, no-cache, must-revalidate, max-age=0" });
});

cityRouter.get("/world-map", requireMatecitoAuth(), async (c) => {
  const userId = c.get("userId");
  const requestedWorldId = c.req.query('worldId');
  const requestedCityId = c.req.query('cityId');
  const worldId = await resolveRequestWorldId(userId, requestedWorldId, requestedCityId);
  if (!worldId) return c.json({ error: "City not found in the requested world" }, 403);
  const homeCityResult = requestedCityId
    ? await db.from(COLLECTIONS.CITIES).eq("id", requestedCityId).eq("userId", userId).getFirst() as any
    : await db.from(COLLECTIONS.CITIES).eq("userId", userId).eq("worldId", worldId).getFirst() as any;
  const homeCity = homeCityResult?.data ?? null;
  let campsQuery = db.from(COLLECTIONS.BARBARIAN_CAMPS).eq("status", "ACTIVE");
  campsQuery = campsQuery.eq("worldId", worldId);
  const [config, cities, camps] = await Promise.all([
    getWorldConfig(worldId),
    db.from(COLLECTIONS.CITIES).eq("worldId", worldId).limit(WORLD_MAP_CITY_LIMIT).get() as any,
    campsQuery.limit(WORLD_MAP_CAMP_LIMIT).get() as any,
  ]);

  // The list is capped for map performance; always include the home city even
  // when it falls outside that page of public cities.
  const worldCities = [...(cities.data ?? [])];
  if (homeCity && !worldCities.some((city: any) => city.id === homeCity.id)) {
    worldCities.unshift(homeCity);
  }

  const mapUserIds = [...new Set(worldCities.map((city: any) => city.userId))] as string[];
  const mapMemberships = mapUserIds.length > 0
    ? await prisma.allianceMember.findMany({
        where: { userId: { in: mapUserIds }, ...(worldId ? { worldId } : {}) },
        select: { userId: true, worldId: true, allianceId: true },
      })
    : [];
  const mapAllianceByUser = new Map(mapMemberships.map((m: any) => [`${m.userId}:${m.worldId}`, m.allianceId]));
  const mapAllianceIds = [...new Set(mapMemberships.map((membership) => membership.allianceId))];
  const [mapPlayers, mapAlliances] = await Promise.all([
    mapUserIds.length > 0
      ? prisma.user.findMany({ where: { id: { in: mapUserIds } }, select: { id: true, heraldry: true } })
      : Promise.resolve([]),
    mapAllianceIds.length > 0
      ? prisma.alliance.findMany({ where: { id: { in: mapAllianceIds } }, select: { id: true, heraldry: true } })
      : Promise.resolve([]),
  ]);
  const playerHeraldryByUser = new Map(mapPlayers.map((player) => [player.id, player.heraldry]));
  const allianceHeraldryById = new Map(mapAlliances.map((alliance) => [alliance.id, alliance.heraldry]));

  // Whitelist public fields only — full city rows include resources, tech
  // bonuses and other private state that must not leak to other players.
  const publicCities = worldCities.map((city: any) => ({
    id: city.id,
    name: city.name,
    posX: city.posX,
    posY: city.posY,
    userId: city.userId,
    worldId: city.worldId,
    power: city.power,
    race: city.race,
    allianceId: mapAllianceByUser.get(`${city.userId}:${city.worldId}`) ?? null,
    heraldry: playerHeraldryByUser.get(city.userId) ?? null,
    allianceHeraldry: mapAllianceByUser.get(`${city.userId}:${city.worldId}`)
      ? allianceHeraldryById.get(mapAllianceByUser.get(`${city.userId}:${city.worldId}`)!) ?? null
      : null,
  }));

  const m = config.map;
  const terrainVersion = (await ensureWorldTerrain(worldId, m.terrainPreset)).version;

  return c.json({
    worldId: worldId ?? null,
    map: { ...config.map, terrainVersion },
    spawn: config.spawn,
    cities: publicCities,
    barbarianCamps: camps.data ?? [],
  });
});

cityRouter.get("/world/movements", requireMatecitoAuth(), async (c) => {
  const worldId = await resolveRequestWorldId(c.get("userId"), c.req.query("worldId"), c.req.query("cityId"));
  if (!worldId) return c.json({ error: "City not found in the requested world" }, 403);
  const movements = await getActiveMovements(worldId);
  return c.json({ movements });
});

cityRouter.get("/:id/activity", requireMatecitoAuth(), async (c) => {
  const ownership = await assertCityOwner(c.req.param("id"), c.get("userId"));
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const activities = await getPlayerWorldActivities(c.get("userId"), ownership.worldId);
  return c.json({ activities, worldId: ownership.worldId, cityId: ownership.id, serverTime: new Date().toISOString() });
});

cityRouter.get("/:id/play-initial", requireMatecitoAuth(), async (c) => {
  const startedAt = performance.now();
  const id = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(id, userId);
  if (!ownership) return c.json({ error: "City not found", code: "CITY_NOT_FOUND" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  try {
    const snapshot = await getPlayInitialSnapshot(id);
    if (!snapshot) return c.json({ error: "City not found", code: "CITY_NOT_FOUND" }, 404);
    return c.json(snapshot);
  } catch (error) {
    const durationMs = Math.round(performance.now() - startedAt);
    console.error(`[play-initial] failed city=${id} ${durationMs}ms`, error);
    return c.json({
      error: error instanceof Error ? error.message : "Failed to load play initial",
      code: "PLAY_INITIAL_FAILED",
    }, 500);
  }
});

// Get city
cityRouter.get("/:id/public", async (c) => {
  const id = c.req.param("id");
  const city = await prisma.city.findUnique({ where: { id }, select: { id: true, name: true, race: true, userId: true, worldId: true, posX: true, posY: true, createdAt: true } });
  if (!city) return c.json({ error: "City not found" }, 404);
  const [powerMap, membership, player] = await Promise.all([
    getCityPowerMap([id]),
    prisma.allianceMember.findFirst({ where: { userId: city.userId, worldId: city.worldId }, select: { allianceId: true } }),
    prisma.user.findUnique({ where: { id: city.userId }, select: { name: true, avatar: true, heraldry: true } }),
  ]);
  const alliance = membership ? await prisma.alliance.findUnique({ where: { id: membership.allianceId }, select: { name: true, tag: true } }) : null;
  const allCities = await prisma.city.findMany({ where: { worldId: city.worldId }, select: { id: true }, orderBy: { createdAt: 'asc' } });
  const rank = allCities.findIndex((c: any) => c.id === id) + 1;
  const power = powerMap.get(id);
  const { getCookie } = await import('hono/cookie');
  const { getSessionUserId, SESSION_COOKIE } = await import('../domain/authService.js');
  const requesterId = await getSessionUserId(getCookie(c, SESSION_COOKIE) ?? null);
  let worldStats: Record<string, number> | null = null;
  if (requesterId && await prisma.city.findFirst({ where: { userId: requesterId, worldId: city.worldId }, select: { id: true } })) {
    const profile = await (prisma as any).playerWorldProfile.findUnique({
      where: { userId_worldId: { userId: city.userId, worldId: city.worldId } },
      select: {
        pvpWins: true, pvpLosses: true, pvpUnitsKilled: true, pvpUnitsLost: true,
        defenseWins: true, defenseLosses: true, defenseUnitsKilled: true, defenseUnitsLost: true,
        caravansDelivered: true, marketOffersAccepted: true, resourcesSent: true, resourcesReceived: true,
        pveWins: true, pveLosses: true, pveCampWins: true, pveBotWins: true,
        pveUnitsKilled: true, pveUnitsLost: true, citiesFounded: true,
        buildingLevelsGained: true, technologiesCompleted: true,
      },
    });
    if (profile) worldStats = profile;
  }
  return c.json({
    id: city.id,
    playerId: city.userId,
    name: city.name,
    cityName: city.name,
    playerName: player?.name ?? "Comandante",
    avatar: player?.avatar ?? null,
    heraldry: player?.heraldry ?? null,
    race: city.race,
    posX: city.posX,
    posY: city.posY,
    createdAt: city.createdAt,
    power: power?.total ?? 0,
    allianceName: alliance?.name ?? null,
    allianceTag: alliance?.tag ?? null,
    rank,
    ...(worldStats ? { worldStats } : {}),
  });
});

cityRouter.get("/:id", requireMatecitoAuth(), async (c) => {
  const id = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(id, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const city = await getCityWithResources(id);
  if (!city) return c.json({ error: "City not found" }, 404);
  return c.json(city);
});

// Create building
cityRouter.post("/:id/build", requireMatecitoAuth(), userRateLimit({ name: "game-action", windowMs: 10_000, max: 20 }), zValidator("json", CreateBuildingRequestSchema), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const data = c.req.valid("json");
  try {
    const result = await createBuildingAction({ cityId, ...data, actor: { type: "human", userId } });
    advanceDailyQuest(cityId, 'UPGRADE_BUILDING').catch(() => {});
    unlockAchievement(userId, 'first_building').catch(() => {});
    return c.json(result);
  } catch (error) {
    return actionErrorResponse(c, error);
  }
});

// Upgrade building
cityRouter.post("/:id/buildings/:buildingId/upgrade", requireMatecitoAuth(), userRateLimit({ name: "game-action", windowMs: 10_000, max: 20 }), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const buildingId = c.req.param("buildingId");
  try {
    const result = await upgradeBuildingAction({ cityId, buildingId, actor: { type: "human", userId } });
    advanceDailyQuest(cityId, 'UPGRADE_BUILDING').catch(() => {});
    unlockAchievement(userId, 'first_building').catch(() => {});
    // Check level milestones from result
    const newLevel = (result as any)?.building?.level ?? (result as any)?.level;
    if (newLevel >= 5) unlockAchievement(userId, 'level_5_building').catch(() => {});
    if (newLevel >= 10) unlockAchievement(userId, 'level_10_building').catch(() => {});
    return c.json(result);
  } catch (error) {
    return actionErrorResponse(c, error);
  }
});

cityRouter.post("/:id/build-queues/:queueId/cancel", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const queueId = c.req.param("queueId");

  const city = await getCityWithResources(cityId);
  if (!city) return c.json({ error: "City not found" }, 404);

  const queueRes = await getRecordByLogicalId(COLLECTIONS.BUILD_QUEUES, queueId) as any;

  const queue = queueRes.data;
  if (!queue || queue.cityId !== cityId || queue.isComplete === true || queue.isComplete === "true") {
    return c.json({ error: "Build queue not found" }, 404);
  }

  const buildingRes = await getRecordByLogicalId(COLLECTIONS.BUILDINGS, queue.buildingId) as any;
  if (!buildingRes.data) {
    await deleteRecordBySelector(COLLECTIONS.BUILD_QUEUES, queue);
    return c.json({ error: "Building not found for queue" }, 409);
  }

  const cost = getBuildingCost(queue.buildingType as BuildingType, queue.targetLevel);
  const refund = calculateCancellationRefund(cost);
  const nowIso = new Date().toISOString();

  const nextResources = {
    gold: Math.min(city.maxGold, city.resources.gold + refund.gold),
    wood: Math.min(city.maxWood, city.resources.wood + refund.wood),
    stone: Math.min(city.maxStone, city.resources.stone + refund.stone),
    food: Math.min(city.maxFood, city.resources.food + refund.food),
    gems: city.resources.gems + refund.gems,
  };

  await mergeRecordBySelector(COLLECTIONS.CITIES, city, {
    gold: nextResources.gold,
    wood: nextResources.wood,
    stone: nextResources.stone,
    food: nextResources.food,
    gems: nextResources.gems,
    lastResourceUpdate: nowIso,
  });

  await deleteRecordBySelector(COLLECTIONS.BUILD_QUEUES, queue);
  await rescheduleBuildQueues(cityId, new Date(nowIso));

  return c.json({
    success: true,
    queueId,
    refund,
    resources: nextResources,
  });
});

// Train units
cityRouter.post("/:id/train", requireMatecitoAuth(), userRateLimit({ name: "game-action", windowMs: 10_000, max: 20 }), zValidator("json", TrainUnitsRequestSchema), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const data = c.req.valid("json");
  try {
    const result = await trainUnitsAction({ cityId, ...data, actor: { type: "human", userId } });
    advanceDailyQuest(cityId, 'TRAIN_UNITS', data.count ?? 1).catch(() => {});
    return c.json(result);
  } catch (error) {
    return actionErrorResponse(c, error);
  }
});

cityRouter.post("/:id/training-queues/:queueId/cancel", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const queueId = c.req.param("queueId");

  const city = await getCityWithResources(cityId);
  if (!city) return c.json({ error: "City not found" }, 404);

  const queueRes = await getRecordByLogicalId(COLLECTIONS.TRAINING_QUEUES, queueId) as any;
  const queue = queueRes.data;
  if (!queue || queue.cityId !== cityId || queue.isComplete === true || queue.isComplete === "true") {
    return c.json({ error: "Training queue not found" }, 404);
  }

  const cost = applyTrainingCostReduction(
    getUnitCost(queue.unitType as UnitType, Number(queue.count ?? 1)),
    city.techBonuses?.trainingCostReduction ?? 0
  );
  const refund = calculateCancellationRefund(cost);
  const nowIso = new Date().toISOString();
  const nextResources = {
    gold: Math.min(city.maxGold, city.resources.gold + refund.gold),
    wood: Math.min(city.maxWood, city.resources.wood + refund.wood),
    stone: Math.min(city.maxStone, city.resources.stone + refund.stone),
    food: Math.min(city.maxFood, city.resources.food + refund.food),
    gems: city.resources.gems + refund.gems,
  };

  await mergeRecordBySelector(COLLECTIONS.CITIES, city, {
    gold: nextResources.gold,
    wood: nextResources.wood,
    stone: nextResources.stone,
    food: nextResources.food,
    gems: nextResources.gems,
    lastResourceUpdate: nowIso,
  });
  await deleteRecordBySelector(COLLECTIONS.TRAINING_QUEUES, queue);
  await rescheduleTrainingQueues(cityId, new Date(nowIso));

  return c.json({ success: true, queueId, refund, resources: nextResources });
});

// Attack
cityRouter.post("/:id/attack", requireMatecitoAuth(), userRateLimit({ name: "attack", windowMs: 60_000, max: 30 }), zValidator("json", AttackRequestSchema), async (c) => {
  const attackerCityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(attackerCityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const data = c.req.valid("json");
  try {
    return c.json(await attackCityAction({
      attackerCityId,
      targetCityId: data.targetCityId,
      units: data.units as any,
      actor: { type: "human", userId },
    }));
  } catch (error) {
    return actionErrorResponse(c, error);
  }
});

// Trade / Send resources
cityRouter.post("/:id/trade", requireMatecitoAuth(), userRateLimit({ name: "trade", windowMs: 60_000, max: 10 }), zValidator("json", SendResourcesRequestSchema), async (c) => {
  const senderCityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(senderCityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const data = c.req.valid("json");
  try {
    return c.json(await sendResourcesAction({
      senderCityId,
      recipientCityId: data.recipientCityId,
      resources: data.resources,
      actor: { type: "human" },
    }));
  } catch (error) {
    return actionErrorResponse(c, error);
  }
});

// Get queues
cityRouter.get("/:id/queue", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);

  const [buildQueuesRes, trainingQueuesRes] = await Promise.all([
    db.from(COLLECTIONS.BUILD_QUEUES).eq("cityId", cityId).eq("isComplete", false).get(),
    db.from(COLLECTIONS.TRAINING_QUEUES).eq("cityId", cityId).eq("isComplete", false).get(),
  ]);

  const buildQueues = (buildQueuesRes as any).data ?? [];
  const trainingQueues = (trainingQueuesRes as any).data ?? [];

  buildQueues.sort((a: any, b: any) => new Date(a.startedAt).getTime() - new Date(b.startedAt).getTime());
  trainingQueues.sort((a: any, b: any) => new Date(a.startedAt).getTime() - new Date(b.startedAt).getTime());

  return c.json({ buildQueues, trainingQueues });
});

// ─── Battle Reports ───

cityRouter.get("/:id/battles/reports", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);

  const [reports, barbBattles] = await Promise.all([
    prisma.battleReport.findMany({
      where: { cityId },
      orderBy: { createdAt: "desc" },
      take: 30,
    }),
    prisma.barbarianBattle.findMany({
      where: { attackerCityId: cityId, status: "DONE" as any },
      orderBy: { resolvedAt: "desc" },
      take: 20,
    }),
  ]);

  const barbReports = barbBattles.map((b) => {
    const result = b.result as any ?? {};
    const loot = b.loot as any ?? {};
    // Normalize attackerLosses/defenderLosses to {TYPE: count} object like BattleReport
    const toLossObj = (arr: any[]) => {
      if (!Array.isArray(arr)) return {};
      return Object.fromEntries(arr.map((u: any) => [u.type, u.count ?? u.lost ?? 0]));
    };
    const outcome = result.outcome ?? result.result ?? "UNKNOWN";
    return {
      id: `barb_${b.id}`,
      cityId,
      attackerCityId: cityId,
      defenderCityId: null,
      targetCampId: b.targetCampId,
      isBarbarian: true,
      status: outcome === "WIN" ? "VICTORY" : outcome === "DEFEAT" ? "DEFEAT" : "DEFEAT",
      attackerName: "Tu ciudad",
      defenderName: `Campamento bárbaro`,
      attackerLosses: toLossObj(result.attackerLosses ?? []),
      defenderLosses: toLossObj(result.defenderLosses ?? result.campLosses ?? []),
      loot: { gold: loot.gold ?? 0, wood: loot.wood ?? 0, stone: loot.stone ?? 0, food: loot.food ?? 0, gems: loot.gems ?? 0 },
      isBarbarianAttack: true,
      read: true,
      createdAt: (b.resolvedAt ?? b.arrivesAt).toISOString(),
    };
  });

  const allReports = [...serializeRecord(reports), ...barbReports]
    .sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime())
    .slice(0, 40);

  return c.json({ reports: allReports });
});

cityRouter.post("/:id/battles/reports/:reportId/read", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);

  const reportId = c.req.param("reportId");
  await prisma.battleReport.update({ where: { id: reportId }, data: { read: true } });

  return c.json({ success: true });
});

// ─── Active Battles ───

cityRouter.get("/:id/battles/active", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);

  const [pvpBattles, barbBattles] = await Promise.all([
    prisma.battle.findMany({
      where: {
        OR: [{ attackerCityId: cityId }, { defenderCityId: cityId }],
        status: { in: ["MARCHING", "RETURNING"] as any },
      },
      orderBy: [{ arrivesAt: "asc" }],
      take: 20,
    }),
    prisma.barbarianBattle.findMany({
      where: {
        attackerCityId: cityId,
        status: { in: ["MARCHING", "RETURNING"] as any },
      },
      orderBy: [{ arrivesAt: "asc" }],
      take: 10,
    }),
  ]);

  const barbBattlesNormalized = barbBattles.map((b) => ({
    ...b,
    defenderCityId: null,
    targetCampId: b.targetCampId,
    isBarbarian: true,
  }));

  return c.json({ battles: serializeRecord([...pvpBattles, ...barbBattlesNormalized].sort((a, b) => new Date(a.arrivesAt).getTime() - new Date(b.arrivesAt).getTime())) });
});

// ─── Tech / Research ───

cityRouter.get("/:id/techs", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);

  const [cityTechs, researchQueue] = await Promise.all([
    prisma.cityTech.findMany({ where: { cityId } }),
    prisma.researchQueue.findMany({
      where: { cityId, isComplete: false },
      orderBy: [{ completesAt: "asc" }, { startedAt: "asc" }],
    }),
  ]);

  return c.json(buildTechResponse(cityTechs, researchQueue));
});

cityRouter.post("/:id/research", requireMatecitoAuth(), userRateLimit({ name: "game-action", windowMs: 10_000, max: 20 }), zValidator("json", StartResearchRequestSchema), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const data = c.req.valid("json");
  try {
    return c.json(await startResearchAction({ cityId, techId: data.techId, actor: { type: "human", userId } }));
  } catch (error) {
    return actionErrorResponse(c, error);
  }
});

cityRouter.post("/:id/research-queues/:queueId/cancel", requireMatecitoAuth(), async (c) => {
  const cityId = c.req.param("id");
  const userId = c.get("userId");
  const ownership = await assertCityOwner(cityId, userId);
  if (!ownership) return c.json({ error: "City not found" }, 404);
  if (ownership === "FORBIDDEN") return c.json({ error: "Not authorized" }, 403);
  const queueId = c.req.param("queueId");

  const city = await getCityWithResources(cityId);
  if (!city) return c.json({ error: "City not found" }, 404);

  const queueRes = await getRecordByLogicalId(COLLECTIONS.RESEARCH_QUEUES, queueId) as any;
  const queue = queueRes.data;
  if (!queue || queue.cityId !== cityId || queue.isComplete === true || queue.isComplete === "true") {
    return c.json({ error: "Research queue not found" }, 404);
  }

  const cost = getResearchCost(queue.techId, Number(queue.targetLevel ?? 1));
  const refund = calculateCancellationRefund(cost);
  const nowIso = new Date().toISOString();
  const nextResources = {
    gold: Math.min(city.maxGold, city.resources.gold + refund.gold),
    wood: Math.min(city.maxWood, city.resources.wood + refund.wood),
    stone: Math.min(city.maxStone, city.resources.stone + refund.stone),
    food: Math.min(city.maxFood, city.resources.food + refund.food),
    gems: city.resources.gems + refund.gems,
  };

  await mergeRecordBySelector(COLLECTIONS.CITIES, city, {
    gold: nextResources.gold,
    wood: nextResources.wood,
    stone: nextResources.stone,
    food: nextResources.food,
    gems: nextResources.gems,
    lastResourceUpdate: nowIso,
  });
  await deleteRecordBySelector(COLLECTIONS.RESEARCH_QUEUES, queue);
  await rescheduleResearchQueues(cityId, new Date(nowIso));

  return c.json({ success: true, queueId, refund, resources: nextResources });
});

export { cityRouter };
