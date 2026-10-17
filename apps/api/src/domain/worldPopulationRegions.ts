import { prisma, Prisma } from '@etheria/database';
import { getWorldConfig } from './worldConfig.js';
import { ensureWorldTerrain } from './worldTerrainRuntime.js';
import { LOCAL_BARBARIAN_ZONE_CONFIGS } from './barbarianConfigData.js';
import { WorldVisualTerrainError } from './worldVisualTerrain.js';

export const STRATEGIC_REGION_COLUMNS = 10;
export const STRATEGIC_REGION_ROWS = 10;
export const CAMP_COUNT_REFERENCE = 12_174;

export function worldPositionToStrategicRegion(x: number, y: number, width: number, height: number) {
  const normalizedX = Math.max(0, Math.min(0.999999, (x + width * 0.5) / width));
  const normalizedY = Math.max(0, Math.min(0.999999, (y + height * 0.5) / height));
  const regionX = Math.min(STRATEGIC_REGION_COLUMNS - 1, Math.floor(normalizedX * STRATEGIC_REGION_COLUMNS));
  const regionY = Math.min(STRATEGIC_REGION_ROWS - 1, Math.floor(normalizedY * STRATEGIC_REGION_ROWS));
  return { x: regionX, y: regionY, key: `${regionX}:${regionY}` };
}

type CampReferenceCounts = {
  attacks: number;
  battles: number;
  alerts: number;
  moves: number;
  duels: number;
  trades: number;
};

type PopulationDbClient = Pick<typeof prisma,
  'barbarianAttack' | 'barbarianBattle' | 'barbarianMove' | 'barbarianDuel' | 'barbarianCampTrade' | 'barbarianAttackAlert' | 'barbarianCamp'>;

async function loadActiveCampReferences(worldId: string, ids: string[], client: PopulationDbClient = prisma) {
  if (ids.length === 0) return new Map<string, CampReferenceCounts>();
  const zero = (): CampReferenceCounts => ({ attacks: 0, battles: 0, alerts: 0, moves: 0, duels: 0, trades: 0 });
  const counts = new Map(ids.map((id) => [id, zero()]));
  const now = new Date();
  const [attacks, battles, moves, duels, trades, alerts] = await Promise.all([
    client.barbarianAttack.findMany({ where: { campId: { in: ids }, status: { in: ['MARCHING', 'ARRIVED', 'RETURNING'] } }, select: { campId: true } }),
    client.barbarianBattle.findMany({ where: { targetCampId: { in: ids }, camp: { worldId }, status: { in: ['MARCHING', 'RETURNING'] } }, select: { targetCampId: true } }),
    client.barbarianMove.findMany({ where: { campId: { in: ids }, camp: { worldId }, status: { in: ['MARCHING', 'RETURNING'] } }, select: { campId: true } }),
    client.barbarianDuel.findMany({ where: { status: { in: ['MARCHING', 'RETURNING'] }, OR: [{ attackerCampId: { in: ids } }, { defenderCampId: { in: ids } }] }, select: { attackerCampId: true, defenderCampId: true } }),
    client.barbarianCampTrade.findMany({ where: { status: { in: ['MARCHING', 'RETURNING'] }, OR: [{ fromCampId: { in: ids } }, { toCampId: { in: ids } }] }, select: { fromCampId: true, toCampId: true } }),
    client.barbarianAttackAlert.findMany({ where: { campId: { in: ids }, arrivesAt: { gt: now } }, select: { campId: true } }),
  ]);
  for (const row of attacks) counts.get(row.campId)!.attacks++;
  for (const row of battles) counts.get(row.targetCampId)!.battles++;
  for (const row of moves) counts.get(row.campId)!.moves++;
  for (const row of duels) {
    if (counts.has(row.attackerCampId)) counts.get(row.attackerCampId)!.duels++;
    if (counts.has(row.defenderCampId)) counts.get(row.defenderCampId)!.duels++;
  }
  for (const row of trades) {
    if (counts.has(row.fromCampId)) counts.get(row.fromCampId)!.trades++;
    if (counts.has(row.toCampId)) counts.get(row.toCampId)!.trades++;
  }
  for (const row of alerts) counts.get(row.campId)!.alerts++;
  return counts;
}

function totalReferences(value: CampReferenceCounts) {
  return value.attacks + value.battles + value.alerts + value.moves + value.duels + value.trades;
}

export type PopulationRegionTarget = {
  x: number;
  y: number;
  key: string;
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
  suitableLandCells: number;
  humanCities: number;
  botCities: number;
  activeCamps: number;
  targetCamps: number;
  deficit: number;
};

type CachedLandDistribution = { totalCells: number[]; suitableLandCells: number[] };
const landDistributionCache = new Map<string, CachedLandDistribution>();

function getLandDistribution(worldId: string, terrain: Awaited<ReturnType<typeof ensureWorldTerrain>>) {
  const cacheKey = `${worldId}:${terrain.version}`;
  const cached = landDistributionCache.get(cacheKey);
  if (cached) {
    landDistributionCache.delete(cacheKey);
    landDistributionCache.set(cacheKey, cached);
    return cached;
  }
  const regionCount = STRATEGIC_REGION_COLUMNS * STRATEGIC_REGION_ROWS;
  const distribution: CachedLandDistribution = {
    totalCells: Array(regionCount).fill(0),
    suitableLandCells: Array(regionCount).fill(0),
  };
  for (let y = 0; y < terrain.rows; y++) {
    const regionY = Math.min(STRATEGIC_REGION_ROWS - 1, Math.floor(y / (terrain.rows - 1) * STRATEGIC_REGION_ROWS));
    for (let x = 0; x < terrain.cols; x++) {
      const regionX = Math.min(STRATEGIC_REGION_COLUMNS - 1, Math.floor(x / (terrain.cols - 1) * STRATEGIC_REGION_COLUMNS));
      const regionIndex = regionY * STRATEGIC_REGION_COLUMNS + regionX;
      const cellIndex = y * terrain.cols + x;
      distribution.totalCells[regionIndex]++;
      if (terrain.cellsCode[cellIndex] !== 3 && terrain.lakeMask[cellIndex] === 0)
        distribution.suitableLandCells[regionIndex]++;
    }
  }
  landDistributionCache.set(cacheKey, distribution);
  while (landDistributionCache.size > 8) landDistributionCache.delete(landDistributionCache.keys().next().value!);
  return distribution;
}

/**
 * Region targets are guidance for placement, not a new hard population cap.
 * Terrain suitability is cached by the immutable EWM3 revision; live cities and
 * camps are refreshed on every worker pass. Bots occupy space but add no demand.
 */
export async function getPopulationRegionTargets(worldId: string): Promise<PopulationRegionTarget[]> {
  if (!worldId || worldId === 'local') throw new WorldVisualTerrainError('El director de población requiere un mundo persistente.', 400, 'INVALID_WORLD');
  const world = await prisma.world.findUnique({ where: { id: worldId }, select: { id: true } });
  if (!world) throw new WorldVisualTerrainError('El mundo no existe.', 404, 'WORLD_NOT_FOUND');
  const [config, terrain, cities, camps, bots] = await Promise.all([
    getWorldConfig(worldId),
    ensureWorldTerrain(worldId),
    prisma.city.findMany({ where: { worldId }, select: { id: true, posX: true, posY: true } }),
    prisma.barbarianCamp.findMany({ where: { worldId, status: 'ACTIVE' }, select: { posX: true, posY: true } }),
    prisma.botPlayer.findMany({ where: { worldId }, select: { cityId: true } }),
  ]);
  const land = getLandDistribution(worldId, terrain);
  const regions: PopulationRegionTarget[] = Array.from({ length: STRATEGIC_REGION_COLUMNS * STRATEGIC_REGION_ROWS }, (_, index) => {
    const x = index % STRATEGIC_REGION_COLUMNS;
    const y = Math.floor(index / STRATEGIC_REGION_COLUMNS);
    const width = config.map.width / STRATEGIC_REGION_COLUMNS;
    const height = config.map.height / STRATEGIC_REGION_ROWS;
    return {
      x, y, key: `${x}:${y}`,
      minX: -config.map.width * 0.5 + x * width,
      minY: -config.map.height * 0.5 + y * height,
      maxX: -config.map.width * 0.5 + (x + 1) * width,
      maxY: -config.map.height * 0.5 + (y + 1) * height,
      suitableLandCells: land.suitableLandCells[index],
      humanCities: 0, botCities: 0, activeCamps: 0, targetCamps: 0, deficit: 0,
    };
  });
  const botCityIds = new Set(bots.map((bot) => bot.cityId));
  for (const city of cities) {
    const cell = worldPositionToStrategicRegion(city.posX, city.posY, config.map.width, config.map.height);
    const region = regions[cell.y * STRATEGIC_REGION_COLUMNS + cell.x];
    if (botCityIds.has(city.id)) region.botCities++;
    else region.humanCities++;
  }
  for (const camp of camps) {
    const cell = worldPositionToStrategicRegion(camp.posX, camp.posY, config.map.width, config.map.height);
    regions[cell.y * STRATEGIC_REGION_COLUMNS + cell.x].activeCamps++;
  }
  const suitableTotal = regions.reduce((sum, region) => sum + region.suitableLandCells, 0);
  const capacity = LOCAL_BARBARIAN_ZONE_CONFIGS.reduce((sum, zone) => sum + zone.maxDensity, 0);
  const weighted = regions.map((region) => ({
    region,
    weight: (suitableTotal > 0 ? region.suitableLandCells / suitableTotal : 0) * (1 + Math.min(4, region.humanCities) * 0.08),
  }));
  const weightTotal = weighted.reduce((sum, item) => sum + item.weight, 0);
  let assigned = 0;
  const remainders: Array<{ index: number; fraction: number }> = [];
  for (let index = 0; index < weighted.length; index++) {
    const exact = weightTotal > 0 ? capacity * weighted[index].weight / weightTotal : 0;
    weighted[index].region.targetCamps = Math.floor(exact);
    assigned += weighted[index].region.targetCamps;
    remainders.push({ index, fraction: exact - weighted[index].region.targetCamps });
  }
  remainders.sort((a, b) => b.fraction - a.fraction);
  for (let index = 0; index < capacity - assigned && remainders.length > 0; index++)
    weighted[remainders[index % remainders.length].index].region.targetCamps++;
  for (const region of regions) region.deficit = region.targetCamps - region.activeCamps;
  return regions;
}

export async function getMostUnderservedPopulationRegion(worldId: string, excludedKeys: ReadonlySet<string> = new Set()) {
  const regions = await getPopulationRegionTargets(worldId);
  return regions
    .filter((region) => region.deficit > 0 && region.suitableLandCells > 0 && !excludedKeys.has(region.key))
    .sort((a, b) => b.deficit - a.deficit || b.suitableLandCells - a.suitableLandCells)[0] ?? null;
}

async function previewCampArchiveWithClient(worldId: string, campIds: string[], client: PopulationDbClient) {
  const uniqueIds = [...new Set(campIds.filter(Boolean))];
  if (!worldId || worldId === 'local' || uniqueIds.length === 0 || uniqueIds.length > 500)
    throw new WorldVisualTerrainError('Indicá un mundo y entre 1 y 500 campamentos para previsualizar.', 400, 'INVALID_CAMP_ARCHIVE_REQUEST');
  const camps = await client.barbarianCamp.findMany({ where: { worldId, id: { in: uniqueIds } }, select: { id: true, status: true, zoneId: true, posX: true, posY: true, level: true } });
  const references = await loadActiveCampReferences(worldId, uniqueIds, client);
  const eligible: string[] = [];
  const blocked: Array<{ id: string; reason: string; references?: CampReferenceCounts }> = [];
  for (const campId of uniqueIds) {
    const camp = camps.find((value) => value.id === campId);
    if (!camp) { blocked.push({ id: campId, reason: 'No existe en el mundo indicado.' }); continue; }
    if (camp.status !== 'ACTIVE') { blocked.push({ id: camp.id, reason: `Estado ${camp.status}; solo se archivan campamentos activos.` }); continue; }
    const counts = references.get(camp.id) ?? { attacks: 0, battles: 0, alerts: 0, moves: 0, duels: 0, trades: 0 };
    if (totalReferences(counts) > 0) { blocked.push({ id: camp.id, reason: 'Tiene combate, alerta o movimiento activo; se conserva hasta que termine.', references: counts }); continue; }
    eligible.push(camp.id);
  }
  return { worldId, requested: uniqueIds.length, eligible, blocked, safeToArchive: blocked.length === 0 && eligible.length === uniqueIds.length };
}

export function previewCampArchive(worldId: string, campIds: string[]) {
  return previewCampArchiveWithClient(worldId, campIds, prisma);
}

export async function archiveCamps(worldId: string, campIds: string[], reason: string) {
  const uniqueIds = [...new Set(campIds.filter(Boolean))];
  if (!worldId || worldId === 'local' || uniqueIds.length === 0 || uniqueIds.length > 500)
    throw new WorldVisualTerrainError('Indicá un mundo y entre 1 y 500 campamentos para archivar.', 400, 'INVALID_CAMP_ARCHIVE_REQUEST');
  const safeReason = (reason || 'Archivado manualmente desde Population Director').trim().slice(0, 240);
  return prisma.$transaction(async (tx) => {
    // Serialize archive attempts for this world; gameplay rows and coordinates remain untouched.
    await tx.$queryRaw`SELECT "id" FROM "barbarian_camps" WHERE "worldId" = ${worldId} AND "id" IN (${Prisma.join(uniqueIds)}) FOR UPDATE`;
    const preview = await previewCampArchiveWithClient(worldId, uniqueIds, tx);
    if (!preview.safeToArchive)
      throw new WorldVisualTerrainError(JSON.stringify(preview), 409, 'CAMP_ARCHIVE_BLOCKED');
    const updated = await tx.barbarianCamp.updateMany({
      where: { worldId, id: { in: preview.eligible }, status: 'ACTIVE' },
      data: { status: 'ARCHIVED', archivedAt: new Date(), archiveReason: safeReason },
    });
    if (updated.count !== preview.eligible.length)
      throw new WorldVisualTerrainError('Cambió el conjunto de campamentos antes de completar el archivo.', 409, 'CAMP_ARCHIVE_CONFLICT');
    return { worldId, archivedCount: updated.count, archivedIds: preview.eligible, reason: safeReason };
  });
}

export async function restoreCamps(worldId: string, campIds: string[]) {
  const uniqueIds = [...new Set(campIds.filter(Boolean))];
  if (!worldId || worldId === 'local' || uniqueIds.length === 0 || uniqueIds.length > 500)
    throw new WorldVisualTerrainError('Indicá un mundo y entre 1 y 500 campamentos para restaurar.', 400, 'INVALID_CAMP_RESTORE_REQUEST');
  return prisma.$transaction(async (tx) => {
    await tx.$queryRaw`SELECT "id" FROM "barbarian_camps" WHERE "worldId" = ${worldId} AND "id" IN (${Prisma.join(uniqueIds)}) FOR UPDATE`;
    const archived = await tx.barbarianCamp.findMany({
      where: { worldId, id: { in: uniqueIds }, status: 'ARCHIVED' },
      select: { id: true, posX: true, posY: true, zoneId: true },
    });
    const [activeCamps, cities] = await Promise.all([
      tx.barbarianCamp.findMany({ where: { worldId, status: 'ACTIVE' }, select: { id: true, posX: true, posY: true, zoneId: true } }),
      tx.city.findMany({ where: { worldId }, select: { id: true, posX: true, posY: true } }),
    ]);
    const conflicts: Array<{ id: string; withId: string; kind: 'camp' | 'city'; distance: number; minimumDistance: number }> = [];
    for (const camp of archived) {
      const config = LOCAL_BARBARIAN_ZONE_CONFIGS.find((zone) => zone.zoneId === camp.zoneId);
      const minCampDistance = config?.minDistanceBetweenCamps ?? 1800;
      const minCityDistance = config?.minDistanceToCities ?? 1000;
      for (const other of activeCamps) {
        const distance = Math.hypot(camp.posX - other.posX, camp.posY - other.posY);
        if (distance < minCampDistance) conflicts.push({ id: camp.id, withId: other.id, kind: 'camp', distance: Math.round(distance), minimumDistance: minCampDistance });
      }
      for (const city of cities) {
        const distance = Math.hypot(camp.posX - city.posX, camp.posY - city.posY);
        if (distance < minCityDistance) conflicts.push({ id: camp.id, withId: city.id, kind: 'city', distance: Math.round(distance), minimumDistance: minCityDistance });
      }
      activeCamps.push(camp);
    }
    if (conflicts.length) throw new WorldVisualTerrainError(JSON.stringify({ worldId, restoredCount: 0, conflicts: conflicts.slice(0, 250) }), 409, 'CAMP_RESTORE_CONFLICT');
    const result = await tx.barbarianCamp.updateMany({
      where: { worldId, id: { in: archived.map((camp) => camp.id) }, status: 'ARCHIVED' },
      data: { status: 'ACTIVE', archivedAt: null, archiveReason: null },
    });
    return { worldId, restoredCount: result.count, requested: uniqueIds.length, restoredIds: archived.map((camp) => camp.id) };
  });
}

export async function getWorldPopulationAudit(worldId: string) {
  if (!worldId || worldId === 'local') throw new WorldVisualTerrainError('El diagnóstico requiere un mundo persistente.', 400, 'INVALID_WORLD');
  const world = await prisma.world.findUnique({ where: { id: worldId }, select: { id: true } });
  if (!world) throw new WorldVisualTerrainError('El mundo no existe.', 404, 'WORLD_NOT_FOUND');
  const [config, terrain] = await Promise.all([getWorldConfig(worldId), ensureWorldTerrain(worldId)]);
  const [cities, camps, bots, statusGroups, activeBattles, activeAttacks, activeMoves, activeTrades, activeDuels, alertReferences] = await Promise.all([
    prisma.city.findMany({ where: { worldId }, select: { id: true, posX: true, posY: true, userId: true } }),
    prisma.barbarianCamp.findMany({ where: { worldId }, select: { id: true, status: true, zoneId: true, posX: true, posY: true, level: true, spawnedAt: true, archivedAt: true } }),
    prisma.botPlayer.findMany({ where: { worldId }, select: { cityId: true } }),
    prisma.barbarianCamp.groupBy({ by: ['status'], where: { worldId }, _count: { _all: true } }),
    prisma.barbarianBattle.count({ where: { status: { in: ['MARCHING', 'RETURNING'] }, camp: { worldId } } }),
    prisma.barbarianAttack.count({ where: { status: { in: ['MARCHING', 'ARRIVED', 'RETURNING'] }, camp: { worldId } } }),
    prisma.barbarianMove.count({ where: { status: { in: ['MARCHING', 'RETURNING'] }, camp: { worldId } } }),
    prisma.barbarianCampTrade.count({ where: { status: { in: ['MARCHING', 'RETURNING'] }, OR: [{ fromCamp: { worldId } }, { toCamp: { worldId } }] } }),
    prisma.barbarianDuel.count({ where: { status: { in: ['MARCHING', 'RETURNING'] }, OR: [{ attackerCamp: { worldId } }, { defenderCamp: { worldId } }] } }),
    prisma.barbarianAttackAlert.count({ where: { camp: { worldId }, arrivesAt: { gt: new Date() } } }),
  ]);

  const regionCount = STRATEGIC_REGION_COLUMNS * STRATEGIC_REGION_ROWS;
  const regions = Array.from({ length: regionCount }, (_, index) => ({
    x: index % STRATEGIC_REGION_COLUMNS, y: Math.floor(index / STRATEGIC_REGION_COLUMNS), key: `${index % STRATEGIC_REGION_COLUMNS}:${Math.floor(index / STRATEGIC_REGION_COLUMNS)}`,
    totalCells: 0, suitableLandCells: 0, activeCamps: 0, archivedCamps: 0, cities: 0, humanCities: 0, botCities: 0,
    targetCamps: 0, suitability: 0, currentMinusTarget: 0,
  }));
  const regionAtCell = (x: number, y: number) => regions[
    Math.min(STRATEGIC_REGION_ROWS - 1, Math.floor(y / (terrain.rows - 1) * STRATEGIC_REGION_ROWS)) * STRATEGIC_REGION_COLUMNS +
    Math.min(STRATEGIC_REGION_COLUMNS - 1, Math.floor(x / (terrain.cols - 1) * STRATEGIC_REGION_COLUMNS))
  ];
  for (let y = 0; y < terrain.rows; y++)
  for (let x = 0; x < terrain.cols; x++) {
    const region = regionAtCell(x, y);
    region.totalCells++;
    const index = y * terrain.cols + x;
    if (terrain.cellsCode[index] !== 3 && terrain.lakeMask[index] === 0) region.suitableLandCells++;
  }

  const botCityIds = new Set(bots.map((bot) => bot.cityId));
  for (const city of cities) {
    const region = worldPositionToStrategicRegion(city.posX, city.posY, config.map.width, config.map.height);
    const target = regions[region.y * STRATEGIC_REGION_COLUMNS + region.x];
    target.cities++;
    if (botCityIds.has(city.id)) target.botCities++;
    else target.humanCities++;
  }
  for (const camp of camps) {
    const region = worldPositionToStrategicRegion(camp.posX, camp.posY, config.map.width, config.map.height);
    const target = regions[region.y * STRATEGIC_REGION_COLUMNS + region.x];
    if (camp.status === 'ACTIVE') target.activeCamps++;
    if (camp.status === 'ARCHIVED') target.archivedCamps++;
  }

  const suitableTotal = regions.reduce((sum, region) => sum + region.suitableLandCells, 0);
  const capacity = LOCAL_BARBARIAN_ZONE_CONFIGS.reduce((sum, zone) => sum + zone.maxDensity, 0);
  const weighted = regions.map((region) => {
    const land = suitableTotal > 0 ? region.suitableLandCells / suitableTotal : 0;
    const humanActivity = 1 + Math.min(4, region.humanCities) * 0.08;
    return { region, weight: land * humanActivity };
  });
  const weightTotal = weighted.reduce((sum, item) => sum + item.weight, 0);
  let assigned = 0;
  const remainders: Array<{ index: number; fraction: number }> = [];
  for (let index = 0; index < weighted.length; index++) {
    const item = weighted[index];
    const exact = weightTotal > 0 ? capacity * item.weight / weightTotal : 0;
    item.region.targetCamps = Math.floor(exact);
    assigned += item.region.targetCamps;
    remainders.push({ index, fraction: exact - item.region.targetCamps });
  }
  remainders.sort((a, b) => b.fraction - a.fraction);
  for (let index = 0; index < capacity - assigned; index++) weighted[remainders[index % remainders.length].index].region.targetCamps++;
  for (const region of regions) {
    region.suitability = region.totalCells > 0 ? region.suitableLandCells / region.totalCells : 0;
    region.currentMinusTarget = region.activeCamps - region.targetCamps;
  }

  const activeCamps = camps.filter((camp) => camp.status === 'ACTIVE');
  const outOfBounds = activeCamps.filter((camp) => Math.abs(camp.posX) > config.map.width * 0.5 || Math.abs(camp.posY) > config.map.height * 0.5).length;
  const exactPositionCounts = new Map<string, number>();
  for (const camp of activeCamps) {
    const key = `${camp.posX}:${camp.posY}`;
    exactPositionCounts.set(key, (exactPositionCounts.get(key) ?? 0) + 1);
  }
  const duplicatePositionGroups = [...exactPositionCounts.values()].filter((count) => count > 1).length;
  const cellSize = Math.max(2200, ...LOCAL_BARBARIAN_ZONE_CONFIGS.flatMap((zone) => [zone.minDistanceBetweenCamps, zone.minDistanceToCities]));
  const buckets = new Map<string, typeof activeCamps>();
  const cityBuckets = new Map<string, typeof cities>();
  for (const city of cities) {
    const key = `${Math.floor(city.posX / cellSize)}:${Math.floor(city.posY / cellSize)}`;
    const list = cityBuckets.get(key) ?? []; list.push(city); cityBuckets.set(key, list);
  }
  const tooClosePairs: Array<{ first: string; second: string; distance: number; minimumDistance: number }> = [];
  let tooClosePairCount = 0;
  const campsTooNearCity = new Set<string>();
  for (const camp of activeCamps) {
    const bx = Math.floor(camp.posX / cellSize); const by = Math.floor(camp.posY / cellSize);
    for (let oy = -1; oy <= 1; oy++)
    for (let ox = -1; ox <= 1; ox++) {
      const near = buckets.get(`${bx + ox}:${by + oy}`) ?? [];
      for (const other of near) {
        const distance = Math.hypot(camp.posX - other.posX, camp.posY - other.posY);
        const minimumDistance = Math.max(
          LOCAL_BARBARIAN_ZONE_CONFIGS.find((zone) => zone.zoneId === camp.zoneId)?.minDistanceBetweenCamps ?? 1800,
          LOCAL_BARBARIAN_ZONE_CONFIGS.find((zone) => zone.zoneId === other.zoneId)?.minDistanceBetweenCamps ?? 1800,
        );
        if (distance < minimumDistance) {
          tooClosePairCount++;
          if (tooClosePairs.length < 250) tooClosePairs.push({ first: other.id, second: camp.id, distance: Math.round(distance), minimumDistance });
        }
      }
    }
    const minCityDistance = LOCAL_BARBARIAN_ZONE_CONFIGS.find((zone) => zone.zoneId === camp.zoneId)?.minDistanceToCities ?? 1000;
    for (let oy = -1; oy <= 1; oy++)
    for (let ox = -1; ox <= 1; ox++)
      for (const city of cityBuckets.get(`${bx + ox}:${by + oy}`) ?? [])
        if (Math.hypot(camp.posX - city.posX, camp.posY - city.posY) < minCityDistance) campsTooNearCity.add(camp.id);
    const key = `${bx}:${by}`; const list = buckets.get(key) ?? []; list.push(camp); buckets.set(key, list);
  }

  const statusCounts = Object.fromEntries(statusGroups.map((group) => [group.status, group._count._all]));
  const zoneCounts = Object.fromEntries([...new Set(camps.map((camp) => camp.zoneId))].map((zoneId) => [zoneId,
    camps.filter((camp) => camp.zoneId === zoneId && camp.status === 'ACTIVE').length]));
  const activeReferenceCounts = { battles: activeBattles, attacks: activeAttacks, alerts: alertReferences, moves: activeMoves, trades: activeTrades, duels: activeDuels };
  return {
    worldId,
    world: { width: config.map.width, height: config.map.height, strategicGrid: `${terrain.cols}x${terrain.rows}`, regionGrid: '10x10', regionSize: { width: config.map.width / 10, height: config.map.height / 10 } },
    reportedCampCount: CAMP_COUNT_REFERENCE,
    campCountDifference: camps.length - CAMP_COUNT_REFERENCE,
    counts: { camps: camps.length, activeCamps: activeCamps.length, cities: cities.length, botCities: botCityIds.size, humanCities: cities.length - botCityIds.size },
    statusCounts,
    activeCampCountsByZone: zoneCounts,
    currentZoneCapacityCeiling: capacity,
    activeReferences: activeReferenceCounts,
    placement: { outOfBounds, duplicatePositionGroups, tooClosePairCount, campsTooNearCity: campsTooNearCity.size, tooClosePairs },
    regions,
  };
}
