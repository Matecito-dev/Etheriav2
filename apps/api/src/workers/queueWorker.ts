import { db, COLLECTIONS } from '../infrastructure/matecito.js';
import { prisma } from '@etheria/database';
import {
  deleteRecordBySelector,
  getRecordByLogicalId,
  mergeRecordByLogicalId,
  mergeRecordBySelector,
} from '../infrastructure/matecitoRecord.js';
import { calculateCityStats } from '../domain/buildings.js';
import { resolveBattle, calculateLoot, calculateTravelTimeWithMultiplier, calculateTravelTime } from '../domain/battles.js';
import { getUnitStats } from '../domain/units.js';
import { addResources, settleCityResourceLedger } from '../domain/resources.js';
import { calculateTechBonuses } from '../domain/techs.js';
import { normalizeBuildingsByType } from '../domain/buildingNormalization.js';
import { calculateEffectiveProduction } from '../domain/production.js';
import { getSeasonState } from '../domain/seasons.js';
import type { BarbarianArchetype } from '@etheria/shared';
import { calculateEstimatedReward, calculateActualReward } from '../domain/barbarianRewardConfigData.js';
import { processBarbarianAttacks } from '../domain/barbarianAttacks.js';
import { processBarbarianMoves, processBarbarianDuels, processBarbarianCampTrades } from '../domain/barbarianAI.js';
import { LOCAL_BARBARIAN_ATTACK_CONFIG } from '../domain/barbarianAttackConfigData.js';
import { resolveWorldZone } from '../domain/worldZoneConfigData.js';
import { getWorldConfig } from '../domain/worldConfig.js';
import { calculateWorldMovementTerrainProfile } from '../domain/worldMovementTerrain.js';
import {
  evaluateWinterPressure,
  resetWinterState,
  DEFAULT_WINTER_PRESSURE_CONFIG,
  ZONE_WINTER_INTENSITY,
} from '../domain/winterPressure.js';
import type { UnitType, Season } from '@etheria/shared';
import { advanceDailyQuest } from '../routes/dailyQuests.js';
import { unlockAchievement } from '../routes/achievements.js';
import { finishWorkerMetric, startWorkerMetric } from '../infrastructure/perfMetrics.js';
import { getActiveEventEffect } from '../routes/events.js';
import { resolveEspionageMission } from '../routes/espionage.js';
import {
  ensurePlayerWorldProfile,
  calculateProtectedLootAmounts,
  isCityProtected,
  recordPlayerWorldEventsTx,
  sumResourceAmounts,
  sumUnitCounts,
} from '../domain/playerWorldProfiles.js';
import { publishConquestRecovery, recordConquestOutcomeTx } from '../routes/conquest.js';
import { enqueueRealtimeEventTx } from '../infrastructure/realtimeOutbox.js';
import { withWorkerLease } from '../infrastructure/workerLease.js';
import { processWorldRoadTraffic, recordWorldRoadTrafficTx, reverseWorldTrafficPath, trafficWeightFromResources, trafficWeightFromUnits } from '../domain/worldRoadTraffic.js';

let lastWorldRoadTrafficAt = 0;

async function enqueueMovementStateTx(
  tx: any,
  input: {
    movementId: string;
    movementType: 'ATTACK' | 'BARBARIAN_ATTACK' | 'TRADE' | 'ESPIONAGE' | 'EXPLORATION' | 'RALLY';
    status: string;
    cityIds: string[];
    arrivesAt?: Date | null;
    returnsAt?: Date | null;
    occurredAt?: Date;
  },
): Promise<void> {
  const cityIds = [...new Set(input.cityIds.filter(Boolean))];
  if (!cityIds.length) return;
  const cities = await tx.city.findMany({
    where: { id: { in: cityIds } },
    select: { id: true, userId: true, worldId: true },
  });
  const occurredAt = input.occurredAt ?? new Date();
  for (const city of cities) {
    if (!city.userId || !city.worldId) continue;
    await enqueueRealtimeEventTx(tx, {
      sourceKey: `movement-state:${input.movementId}:${input.status}:${city.userId}`,
      type: 'MOVEMENT_UPDATED',
      worldId: city.worldId,
      cityId: city.id,
      targetUserIds: [city.userId],
      payload: {
        movementId: input.movementId,
        movementType: input.movementType,
        status: input.status,
        arrivesAt: input.arrivesAt?.toISOString() ?? null,
        returnsAt: input.returnsAt?.toISOString() ?? null,
      },
      occurredAt,
    });
  }
}

let workerRunning = false;
let workerTickRunning = false;
let lastResourceTickAt = 0;
let lastWonderDayAt = 0;
let lastBarbarianAIAt = 0;
const BARBARIAN_AI_INTERVAL_MS = 5 * 60_000; // every 5 minutes
const WONDER_DAY_INTERVAL_MS = 24 * 60 * 60 * 1000;
const QUEUE_WORKER_INTERVAL_MS = Number(process.env.QUEUE_WORKER_INTERVAL_MS ?? 5000);
const RESOURCE_TICK_INTERVAL_MS = Number(process.env.RESOURCE_TICK_INTERVAL_MS ?? 60000);
const RESOURCE_TICK_MIN_ELAPSED_MS = Number(process.env.RESOURCE_TICK_MIN_ELAPSED_MS ?? 60000);
const RESOURCE_TICK_BATCH_SIZE = Number(process.env.RESOURCE_TICK_BATCH_SIZE ?? 100);
const QUEUE_DUE_BATCH_SIZE = Number(process.env.QUEUE_DUE_BATCH_SIZE ?? 100);
const BATTLE_DUE_BATCH_SIZE = Number(process.env.BATTLE_DUE_BATCH_SIZE ?? 100);

async function getActiveAllianceEffects(userId?: string, worldId?: string) {
  if (!userId || !worldId) return [];
  const membershipRes = await db.from(COLLECTIONS.ALLIANCE_MEMBERS).eq('userId', userId).eq('worldId', worldId).getFirst() as any;
  if (!membershipRes.data?.allianceId) return [];

  const effectsRes = await db.from(COLLECTIONS.ALLIANCE_EFFECTS).eq('allianceId', membershipRes.data.allianceId).get() as any;
  const now = Date.now();
  return (effectsRes.data ?? []).filter((effect: any) => !effect.expiresAt || new Date(effect.expiresAt).getTime() > now);
}

export function startQueueWorker(): void {
  if (workerRunning) return;
  workerRunning = true;

  console.log('⏱️  Queue worker started (tick every 5s)');

  setInterval(async () => {
    if (workerTickRunning) return;
    workerTickRunning = true;
    const metricStart = startWorkerMetric('queue');
    try {
      await runQueueWorkerTickLeased();
      finishWorkerMetric('queue', metricStart);
    } catch (err) {
      finishWorkerMetric('queue', metricStart, err);
      console.error('Queue worker error:', err);
    } finally {
      workerTickRunning = false;
    }
  }, QUEUE_WORKER_INTERVAL_MS);
}

export async function processQueueWorkerTick() {
  await processBuildQueues();
  await processTrainingQueues();
  await processResearchQueues();
  if (Date.now() - lastResourceTickAt >= RESOURCE_TICK_INTERVAL_MS) {
    lastResourceTickAt = Date.now();
    await processResourceTicks();
  }
  await processRallyLaunches();
  await processEspionageMissions();
  await processBattles();
  await processBattleReturns();
  await processBarbarianBattles();
  await processBarbarianReturns();
  await processBarbarianAttacks();
  await resolveBarbarianAttackArrivals();
  await processBarbarianAttackReturns();
  await processTradeCaravans();
  if (Date.now() - lastWorldRoadTrafficAt >= 15_000) {
    lastWorldRoadTrafficAt = Date.now();
    await processWorldRoadTraffic(new Date(), 4);
  }
  await processWonderDayTick();
  if (Date.now() - lastBarbarianAIAt >= BARBARIAN_AI_INTERVAL_MS) {
    lastBarbarianAIAt = Date.now();
    await processBarbarianMoves().catch(err => console.error('[barbarianAI] move error:', err));
    await processBarbarianDuels().catch(err => console.error('[barbarianAI] duel error:', err));
    await processBarbarianCampTrades().catch(err => console.error('[barbarianAI] trade error:', err));
  }
}

async function processWonderDayTick() {
  if (Date.now() - lastWonderDayAt < WONDER_DAY_INTERVAL_MS) return;
  lastWonderDayAt = Date.now();
  const res = await db.from(COLLECTIONS.WONDER).eq('id', 'world_wonder').getFirst() as any;
  const wonder = res.data;
  if (!wonder?.holderAllianceId) return;
  const days = (wonder.daysControlled ?? 0) + 1;
  await db.from(COLLECTIONS.WONDER).eq('id', 'world_wonder').merge({ daysControlled: days, updatedAt: new Date().toISOString() }).execute();
  if (days >= 7) {
    const { createActivityFeedEntry } = await import('../routes/activityFeed.js');
    const allianceRes = await db.from(COLLECTIONS.ALLIANCES).eq('id', wonder.holderAllianceId).getFirst() as any;
    await createActivityFeedEntry('WONDER_VICTORY', allianceRes.data?.name ?? 'Alianza', wonder.holderAllianceId, { cityId: wonder.holderCityId, daysControlled: days });
    await db.from(COLLECTIONS.WONDER).eq('id', 'world_wonder').merge({ daysControlled: 0, holderAllianceId: null, holderCityId: null, controlStartedAt: null, updatedAt: new Date().toISOString() }).execute();
  }
}

async function processEspionageMissions() {
  const now = new Date();
  const due = await prisma.espionageMission.findMany({
    where: { status: 'TRAVELING', arrivesAt: { lte: now } },
    take: 20,
  });
  for (const m of due) {
    try { await resolveEspionageMission(m.id); }
    catch (err) { console.error(`Espionage mission ${m.id} failed:`, err); }
  }
}

// ─── Build Queues ───

async function processBuildQueues() {
  const nowDate = new Date();
  const now = nowDate.toISOString();
  const initialQueues = {
    data: await prisma.buildQueue.findMany({
      where: { isComplete: false, completesAt: { lte: nowDate } },
      orderBy: [{ completesAt: 'asc' }, { startedAt: 'asc' }],
      take: QUEUE_DUE_BATCH_SIZE,
    }),
  };

  const cityIds = new Set<string>((initialQueues.data ?? []).map((queue: any) => queue.cityId));
  for (const cityId of cityIds) {
    await cleanupDuplicateBuildings(cityId);
  }

  const queues = initialQueues;

  const byBuilding = new Map<string, any[]>();
  for (const queue of queues.data ?? []) {
    const queueKey = `${queue.cityId}:${queue.buildingType}`;
    const list = byBuilding.get(queueKey) ?? [];
    list.push(queue);
    byBuilding.set(queueKey, list);
  }

  for (const group of byBuilding.values()) {
    group.sort((a, b) => {
      const startedDiff = new Date(b.startedAt).getTime() - new Date(a.startedAt).getTime();
      if (startedDiff !== 0) return startedDiff;
      const targetDiff = (b.targetLevel ?? 0) - (a.targetLevel ?? 0);
      if (targetDiff !== 0) return targetDiff;
      return 0;
    });

    const [primary, ...duplicates] = group;
    if (!primary) continue;

    const allQueues = [...group];

    const cityBuildingsRes = await db.from(COLLECTIONS.BUILDINGS)
      .eq('cityId', primary.cityId)
      .get() as any;

    const normalizedBuildings = normalizeBuildingsByType((cityBuildingsRes.data ?? []) as any[]);
    const canonicalBuilding = normalizedBuildings.kept.find((building: any) => building.type === primary.buildingType) ?? null;
    const currentLevel = canonicalBuilding?.level ?? 0;

    if (currentLevel >= (primary.targetLevel ?? 0)) {
      await deleteBuildQueues(allQueues);
      continue;
    }

    if (new Date(primary.completesAt) <= new Date(now)) {
      const owner = await prisma.city.findUnique({ where: { id: primary.cityId }, select: { userId: true, worldId: true, createdAt: true } });
      if (owner) await ensurePlayerWorldProfile(owner.userId, owner.worldId, owner.createdAt);
      const completed = await (prisma as any).$transaction(async (tx: any) => {
        const claimed = await tx.buildQueue.updateMany({
          where: { id: primary.id, isComplete: false, completesAt: { lte: nowDate } },
          data: { isComplete: true },
        });
        if (!claimed.count) return false;
        const freshBuilding = canonicalBuilding?.id
          ? await tx.building.findUnique({ where: { id: canonicalBuilding.id } })
          : null;
        if (!freshBuilding) {
          await tx.buildQueue.deleteMany({ where: { id: { in: allQueues.map((queue) => queue.id) } } });
          return false;
        }
        if (freshBuilding && freshBuilding.level < primary.targetLevel) {
          await tx.building.update({ where: { id: freshBuilding.id }, data: { level: primary.targetLevel, upgradedAt: nowDate } });
        }
        await tx.buildQueue.deleteMany({ where: { id: { in: allQueues.map((queue) => queue.id) } } });
        const updatedBuildings = await tx.building.findMany({ where: { cityId: primary.cityId } });
        const stats = calculateCityStats(updatedBuildings as any[]);
        await tx.city.update({ where: { id: primary.cityId }, data: {
          goldPerHour: stats.production.goldPerHour,
          woodPerHour: stats.production.woodPerHour,
          stonePerHour: stats.production.stonePerHour,
          foodPerHour: stats.production.foodPerHour,
          maxGold: stats.storage.maxGold,
          maxWood: stats.storage.maxWood,
          maxStone: stats.storage.maxStone,
          maxFood: stats.storage.maxFood,
        } });
        const gained = Math.max(0, primary.targetLevel - (freshBuilding?.level ?? currentLevel));
        if (owner && gained > 0) {
          await recordPlayerWorldEventsTx(tx, [{
            sourceKey: `building-level:${primary.id}`,
            userId: owner.userId,
            worldId: owner.worldId,
            type: 'BUILDING_LEVEL_GAINED',
            deltas: { buildingLevelsGained: gained },
          }], nowDate);
        }
        if (owner) await enqueueRealtimeEventTx(tx, {
          sourceKey: `building-completed:${primary.id}`,
          type: 'BUILDING_COMPLETED',
          worldId: owner.worldId,
          cityId: primary.cityId,
          targetUserIds: [owner.userId],
          payload: { queueId: primary.id, buildingId: primary.buildingId, buildingType: primary.buildingType, level: primary.targetLevel },
          occurredAt: nowDate,
        });
        return true;
      });
      if (completed) console.log(`✅ Build completed: ${primary.buildingType} → L${primary.targetLevel} (city: ${primary.cityId})`);
    }
  }
}

async function deleteBuildQueues(queues: any[]) {
  await Promise.all(
    queues.map((queue) => deleteRecordBySelector(COLLECTIONS.BUILD_QUEUES, queue))
  );
}

async function cleanupDuplicateBuildings(cityId: string) {
  const buildingsRes = await db.from(COLLECTIONS.BUILDINGS).eq('cityId', cityId).get() as any;
  const activeQueuesRes = await db.from(COLLECTIONS.BUILD_QUEUES)
    .eq('cityId', cityId)
    .eq('isComplete', false)
    .get() as any;
  const activeBuildingIds = new Set<string>((activeQueuesRes.data ?? []).map((queue: any) => queue.buildingId));
  const deduped = normalizeBuildingsByType((buildingsRes.data ?? []) as any[], activeBuildingIds);
  if (deduped.removed.length === 0) return;

  const queueUpdates: Promise<any>[] = [];
  for (const removed of deduped.removed as any[]) {
    const primary = deduped.primaryByType.get(String(removed.type));
    if (!primary) continue;

    queueUpdates.push(
      db.from(COLLECTIONS.BUILD_QUEUES)
        .eq('cityId', cityId)
        .eq('buildingId', removed.id)
        .eq('isComplete', false)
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

// ─── Training Queues ───

async function processTrainingQueues() {
  const nowDate = new Date();
  const queues = {
    data: await prisma.trainingQueue.findMany({
      where: { isComplete: false, completesAt: { lte: nowDate } },
      orderBy: [{ completesAt: 'asc' }, { startedAt: 'asc' }],
      take: QUEUE_DUE_BATCH_SIZE,
    }),
  };

  for (const queue of queues.data ?? []) {
    if (new Date(queue.completesAt) <= nowDate) {
      const owner = await prisma.city.findUnique({ where: { id: queue.cityId }, select: { userId: true, worldId: true } });
      const completed = await prisma.$transaction(async (tx) => {
        const claimed = await tx.trainingQueue.updateMany({
          where: { id: queue.id, isComplete: false, completesAt: { lte: nowDate } },
          data: { isComplete: true },
        });
        if (!claimed.count) return false;
        await tx.cityUnit.upsert({
          where: { cityId_type: { cityId: queue.cityId, type: queue.unitType } },
          create: { id: crypto.randomUUID(), cityId: queue.cityId, type: queue.unitType, count: queue.count },
          update: { count: { increment: queue.count } },
        });
        if (owner) await enqueueRealtimeEventTx(tx, {
          sourceKey: `training-completed:${queue.id}`,
          type: 'TRAINING_COMPLETED',
          worldId: owner.worldId,
          cityId: queue.cityId,
          targetUserIds: [owner.userId],
          payload: { queueId: queue.id, unitType: queue.unitType, count: queue.count },
          occurredAt: nowDate,
        });
        return true;
      });
      if (completed) console.log(`✅ Training completed: ${queue.count} ${queue.unitType} (city: ${queue.cityId})`);
    }
  }
}

// ─── Resource Ticks ───

async function processResourceTicks() {
  const now = new Date();
  const winterWorlds = await prisma.worldSeasonState.findMany({
    where: { currentSeason: 'WINTER', intensity: { gt: 0 } },
    select: { worldId: true },
  });
  const winterWorldIds = winterWorlds.map((item) => item.worldId);
  const productionEventActive = getActiveEventEffect()?.type === 'PRODUCTION_MULTIPLIER';
  // Outside winter and production event windows, ordinary accrual is settled
  // from the shared ledger when a city is read or modified; don't sweep every
  // city on a minute timer.
  if (!winterWorldIds.length && !productionEventActive) return;
  const eligibleCities = await prisma.city.findMany({
    where: {
      lastResourceUpdate: {
        lte: new Date(now.getTime() - RESOURCE_TICK_MIN_ELAPSED_MS),
      },
      ...(!productionEventActive ? { worldId: { in: winterWorldIds } } : {}),
    },
    include: { units: true },
    orderBy: { lastResourceUpdate: 'asc' },
    take: RESOURCE_TICK_BATCH_SIZE,
  });

  if (eligibleCities.length === 0) return;

  // Season and map config are per-world: a winter in Etheria I must not
  // starve cities living in another world's summer.
  const worldIds = [...new Set(eligibleCities.map((c: any) => c.worldId ?? 'default'))];
  const seasonByWorld = new Map<string, any>();
  const configByWorld = new Map<string, any>();
  for (const wId of worldIds) {
    const state = await getSeasonState(wId).catch(() => null);
    seasonByWorld.set(wId, state);
    if (state?.currentSeason === 'WINTER') {
      configByWorld.set(wId, await getWorldConfig(wId));
    }
  }

  // Preload alliance effects to avoid N+1 queries per city
  const userIds = new Set(eligibleCities.map((city: any) => city.userId).filter(Boolean));
  const allianceEffectsByUserWorld = new Map<string, any[]>();
  if (userIds.size > 0) {
    const memberships = await prisma.allianceMember.findMany({
      where: { userId: { in: [...userIds] }, worldId: { in: worldIds } },
      select: { userId: true, worldId: true, allianceId: true },
    });
    const allianceIds = new Set(memberships.map((m: any) => m.allianceId).filter(Boolean));
    if (allianceIds.size > 0) {
      const nowMs = Date.now();
      const allEffects = await prisma.allianceEffect.findMany({
        where: {
          allianceId: { in: [...allianceIds] },
          expiresAt: { gt: new Date(nowMs) },
        },
      });
      const effectsByAllianceId = new Map<string, any[]>();
      for (const effect of allEffects) {
        const list = effectsByAllianceId.get(effect.allianceId) ?? [];
        list.push(effect);
        effectsByAllianceId.set(effect.allianceId, list);
      }
      for (const m of memberships) {
        if (m.allianceId) {
          allianceEffectsByUserWorld.set(`${m.userId}:${m.worldId}`, effectsByAllianceId.get(m.allianceId) ?? []);
        }
      }
    }
  }

  for (const city of eligibleCities) {
    const lastUpdate = new Date(city.lastResourceUpdate ?? city.createdAt);
    const hoursElapsed = Math.max(0, (now.getTime() - lastUpdate.getTime()) / (1000 * 60 * 60));

    if (hoursElapsed < 0.001) continue;

    const cityWorldId = (city as any).worldId ?? 'default';
    const seasonState = seasonByWorld.get(cityWorldId) ?? null;
    const isWinter = seasonState?.currentSeason === 'WINTER';
    const worldCfg = configByWorld.get(cityWorldId) ?? null;

    const activeAllianceEffects = allianceEffectsByUserWorld.get(`${city.userId}:${cityWorldId}`) ?? [];
    const effective = await calculateEffectiveProduction({
      goldPerHour: city.goldPerHour ?? 0,
      woodPerHour: city.woodPerHour ?? 0,
      stonePerHour: city.stonePerHour ?? 0,
      foodPerHour: city.foodPerHour ?? 0,
    }, {
      techBonuses: city.techBonuses ? city.techBonuses as Record<string, unknown> : undefined,
      allianceEffects: activeAllianceEffects,
      seasonState,
      cityPosX: city.posX ?? 0,
      cityPosY: city.posY ?? 0,
      worldId: cityWorldId,
    });

    const settlement = settleCityResourceLedger(
      { gold: city.gold, wood: city.wood, stone: city.stone, food: city.food, gems: city.gems },
      effective.production,
      { maxGold: city.maxGold, maxWood: city.maxWood, maxStone: city.maxStone, maxFood: city.maxFood },
      lastUpdate,
      now,
    );
    let newFood = settlement.resources.food;

    // Winter pressure: troop food consumption
    const units: Record<UnitType, number> = { WARRIOR: 0, ARCHER: 0, CAVALRY: 0, SIEGE: 0, SPY: 0, PIKEMAN: 0, CROSSBOWMAN: 0, CATAPULT: 0 };
    for (const u of city.units ?? []) {
      units[u.type as UnitType] = (units[u.type as UnitType] ?? 0) + u.count;
    }

    if (isWinter) {
      const totalTroops = Object.values(units).reduce((s, c) => s + c, 0);
      if (totalTroops > 0) {
        // Apply zone winter intensity to troop food consumption
        const zoneId = resolveWorldZone(city.posX ?? 0, city.posY ?? 0, worldCfg!.map.width, worldCfg!.map.height).id;
        const zoneIntensity = ZONE_WINTER_INTENSITY[zoneId] ?? 1.0;
        
        const winterState = evaluateWinterPressure(
          city as any,
          effective.production.foodPerHour,
          units,
          (city.winterState ?? null) as any,
          now,
          { ...DEFAULT_WINTER_PRESSURE_CONFIG, zoneIntensity } as any
        );

        // foodBalance already accounts for netFood (production - consumption) over elapsed time.
        // We apply the final food amount directly from the winter state balance,
        // clamped to storage cap.
        newFood = Math.min(city.maxFood, Math.max(0, Math.floor(winterState.foodBalance)));

        // Persist winter state and evaluation timestamp
        await db.from(COLLECTIONS.CITIES).eq('id', city.id).merge({
          winterState: {
            cityId: city.id,
            foodBalance: winterState.foodBalance,
            starvationHours: winterState.starvationHours,
            isStarving: winterState.isStarving,
            combatPenalty: winterState.combatPenalty,
            desertionLosses: winterState.desertionLosses,
          },
          lastWinterEvaluatedAt: now.toISOString(),
        }).execute() as any;

        // Apply desertion losses if starving long enough
        if (winterState.isStarving && winterState.starvationHours >= DEFAULT_WINTER_PRESSURE_CONFIG.desertionAfterHours) {
          for (const [type, loss] of Object.entries(winterState.desertionLosses)) {
            if ((loss as number) > 0) {
              const unitRecord = city.units?.find((u: any) => u.type === type);
              if (unitRecord) {
                const newCount = Math.max(0, unitRecord.count - (loss as number));
                if (newCount > 0) {
                  await db.from(COLLECTIONS.UNITS).eq('id', unitRecord.id).merge({ count: newCount }).execute() as any;
                } else {
                  await db.from(COLLECTIONS.UNITS).eq('id', unitRecord.id).delete() as any;
                }
              }
            }
          }
        }
      }
    } else {
      // Not winter: reset winter state if it exists so next winter starts fresh
      if (city.winterState) {
        const cleared = resetWinterState(city.id, newFood);
        await db.from(COLLECTIONS.CITIES).eq('id', city.id).merge({
          winterState: cleared,
          lastWinterEvaluatedAt: null,
        }).execute() as any;
      }
    }

    const newGold = settlement.resources.gold;
    const newWood = settlement.resources.wood;
    const newStone = settlement.resources.stone;

    await db.from(COLLECTIONS.CITIES).eq('id', city.id).merge({
        gold: newGold,
        wood: newWood,
        stone: newStone,
        food: newFood,
        lastResourceUpdate: settlement.lastResourceUpdate.toISOString(),
      }).execute() as any;
  }
}

// ─── Battle Resolution ───

async function processBattles() {
  const nowDate = new Date();
  const battles = {
    data: await prisma.battle.findMany({
      where: { status: 'MARCHING', arrivesAt: { lte: nowDate } },
      orderBy: { arrivesAt: 'asc' },
      take: BATTLE_DUE_BATCH_SIZE,
    }),
  };

  for (const battle of battles.data ?? []) {
    if (new Date(battle.arrivesAt) <= nowDate) {
      await resolveAndProcessBattle(battle);
    }
  }
}

async function resolveAndProcessBattle(battle: any) {
  const now = new Date();
  const nowIso = now.toISOString();
  const battleId = battle.id;

  console.log(`⚔️ Battle arrived: ${battleId}`);

  // Fetch defender's current units, resources, buildings, and tech bonuses
  const [defenderUnitsRes, defenderCityRes, attackerCityRes, defenderBuildingsRes] = await Promise.all([
    db.from(COLLECTIONS.UNITS).eq('cityId', battle.defenderCityId).get() as any,
    db.from(COLLECTIONS.CITIES).eq('id', battle.defenderCityId).getFirst() as any,
    db.from(COLLECTIONS.CITIES).eq('id', battle.attackerCityId).getFirst() as any,
    db.from(COLLECTIONS.BUILDINGS).eq('cityId', battle.defenderCityId).get() as any,
  ]);

  const defenderUnits: Record<string, number> = {};
  for (const u of defenderUnitsRes.data ?? []) {
    defenderUnits[u.type] = (defenderUnits[u.type] || 0) + u.count;
  }

  const attackerUnits: Record<string, number> = {};
  for (const u of battle.units) {
    attackerUnits[u.type] = (attackerUnits[u.type] || 0) + u.count;
  }

  const attackerCity = attackerCityRes.data;
  const defenderCity = defenderCityRes.data;
  const untouchedReturn = async (reason: string) => {
    const returnSeconds = 30;
    const returnsAt = new Date(now.getTime() + returnSeconds * 1000);
    await (prisma as any).$transaction(async (tx: any) => {
      const claimed = await tx.battle.updateMany({
        where: { id: battleId, status: 'MARCHING' },
        data: {
          status: 'RETURNING',
          resolvedAt: now,
          returnsAt,
          loot: { gold: 0, wood: 0, stone: 0, food: 0, gems: 0 },
          result: { victory: false, attackerLosses: {}, defenderLosses: {}, attackerSurvivors: attackerUnits, blocked: reason },
        },
      });
      if (!claimed.count) return;
      await recordWorldRoadTrafficTx(tx, {
        worldId: attackerCity?.worldId,
        sourceKey: `battle:${battleId}:outbound`,
        kind: 'MILITARY',
        path: battle.terrainSnapshot,
        weight: trafficWeightFromUnits(battle.units),
        occurredAt: now,
      });
      await enqueueMovementStateTx(tx, {
        movementId: battleId,
        movementType: 'ATTACK',
        status: 'RETURNING',
        cityIds: [battle.attackerCityId, battle.defenderCityId],
        returnsAt,
        occurredAt: now,
      });
    });
    console.warn(`Battle ${battleId} returned without combat: ${reason}`);
  };
  if (!attackerCity || !defenderCity) {
    await untouchedReturn('city_missing');
    return;
  }
  if ((attackerCity.worldId ?? 'default') !== (defenderCity.worldId ?? 'default')) {
    await untouchedReturn('cross_world');
    return;
  }
  if (await isCityProtected(defenderCity, now)) {
    await untouchedReturn('city_protected');
    return;
  }

  // WALL is legacy; TOWER now provides both the defensive bonus and tower damage.
  const defenderBuildings = defenderBuildingsRes.data ?? [];
  const tower = defenderBuildings.find((b: any) => b.type === 'TOWER');
  const wallLevel = Math.max(
    0,
    ...defenderBuildings
      .filter((b: any) => b.type === 'WALL' || b.type === 'TOWER')
      .map((b: any) => b.level ?? 0)
  );
  const towerLevel = tower?.level ?? 0;
  const defenderTechBonuses = defenderCityRes.data?.techBonuses ?? undefined;
  const attackerTechBonuses = attackerCityRes.data?.techBonuses ?? undefined;
  const attackerEffects = (await getActiveAllianceEffects(attackerCityRes.data?.userId, attackerCityRes.data?.worldId))
    .filter((effect: any) => effect.type === 'DISHONOR_ATTACK');
  const attackerAttackMultiplier = Math.max(0.1, 1 + attackerEffects.reduce((sum: number, effect: any) => sum + Number(effect.value ?? 0), 0));

  // Resolve battle
  const result = resolveBattle(
    attackerUnits as any,
    defenderUnits as any,
    wallLevel,
    towerLevel,
    attackerTechBonuses,
    defenderTechBonuses,
    attackerAttackMultiplier
  );

  // Calculate loot based on surviving attacker's carry
  const pvpEventEffect = getActiveEventEffect();
  const pvpLootMult = pvpEventEffect?.type === 'PVP_LOOT_MULTIPLIER' ? pvpEventEffect.value : 1;
  let loot = calculateProtectedLootAmounts(
    calculateLoot(result.attackerSurvivors, { gold: defenderCity.gold, wood: defenderCity.wood, stone: defenderCity.stone, food: defenderCity.food, gems: 0 }),
    defenderCity,
    pvpLootMult,
  );

  // Calculate return travel time (same distance, same slowest unit speed)
  const speeds = Object.entries(result.attackerSurvivors)
    .filter(([, count]) => count > 0)
    .map(([type]) => getUnitStats(type as any, 1, attackerTechBonuses).speed);
  const minSpeed = speeds.length > 0 ? Math.min(...speeds) : 60;
  const terrainSnapshot = battle.terrainSnapshot as { speedMultiplier?: number; travelTimeMultiplier?: number; terrainVersion?: string; path?: { x: number; y: number }[] } | null;
  const returnTerrainSpeed = terrainSnapshot?.speedMultiplier
    ?? (await calculateWorldMovementTerrainProfile(attackerCityRes.data?.worldId, { x: attackerCityRes.data?.posX ?? 0, y: attackerCityRes.data?.posY ?? 0 }, { x: defenderCityRes.data?.posX ?? 0, y: defenderCityRes.data?.posY ?? 0 })).speedMultiplier;
  const returnTime = calculateTravelTimeWithMultiplier(
    attackerCityRes.data?.posX ?? 0,
    attackerCityRes.data?.posY ?? 0,
    defenderCityRes.data?.posX ?? 0,
    defenderCityRes.data?.posY ?? 0,
    minSpeed,
    returnTerrainSpeed
  );
  const returnsAt = new Date(now.getTime() + returnTime * 1000).toISOString();

  const attackerName = attackerCityRes.data?.name ?? 'Unknown';
  const defenderName = defenderCityRes.data?.name ?? 'Unknown';
  const [attackerUser, defenderUser] = await Promise.all([
    prisma.user.findUnique({ where: { id: attackerCity.userId }, select: { isBot: true } }),
    prisma.user.findUnique({ where: { id: defenderCity.userId }, select: { isBot: true } }),
  ]);
  const worldId = attackerCity.worldId;
  const attackerIsBot = !!attackerUser?.isBot;
  const defenderIsBot = !!defenderUser?.isBot;
  const humanVsHuman = !attackerIsBot && !defenderIsBot && attackerCity.userId !== defenderCity.userId;
  const attackerLostCount = sumUnitCounts(result.attackerLosses);
  const defenderLostCount = sumUnitCounts(result.defenderLosses);
  const attackerWon = !!result.victory;
  const competitiveEvents: any[] = [];
  if (attackerCity.userId && defenderCity.userId && attackerCity.userId !== defenderCity.userId) {
    await Promise.all([
      ensurePlayerWorldProfile(attackerCity.userId, worldId),
      ensurePlayerWorldProfile(defenderCity.userId, worldId),
    ]);
    if (!attackerIsBot && !defenderIsBot) {
      competitiveEvents.push({
        sourceKey: `city-battle:${battleId}:${attackerCity.userId}`,
        userId: attackerCity.userId,
        worldId,
        type: 'PVP_BATTLE',
        deltas: {
          [attackerWon ? 'pvpWins' : 'pvpLosses']: 1,
          pvpUnitsKilled: defenderLostCount,
          pvpUnitsLost: attackerLostCount,
        },
      }, {
        sourceKey: `city-battle:${battleId}:${defenderCity.userId}`,
        userId: defenderCity.userId,
        worldId,
        type: 'PVP_DEFENSE',
        deltas: {
          [attackerWon ? 'pvpLosses' : 'pvpWins']: 1,
          pvpUnitsKilled: attackerLostCount,
          pvpUnitsLost: defenderLostCount,
          [attackerWon ? 'defenseLosses' : 'defenseWins']: 1,
          defenseUnitsKilled: attackerLostCount,
          defenseUnitsLost: defenderLostCount,
        },
      });
    } else {
      const humanIsAttacker = !attackerIsBot;
      const humanId = humanIsAttacker ? attackerCity.userId : defenderCity.userId;
      const botId = humanIsAttacker ? defenderCity.userId : attackerCity.userId;
      const humanWon = humanIsAttacker ? attackerWon : !attackerWon;
      const humanKilled = humanIsAttacker ? defenderLostCount : attackerLostCount;
      const humanLost = humanIsAttacker ? attackerLostCount : defenderLostCount;
      competitiveEvents.push({
        sourceKey: `bot-battle:${battleId}:${humanId}`,
        userId: humanId,
        worldId,
        type: 'PVE_BOT_BATTLE',
        deltas: {
          [humanWon ? 'pveWins' : 'pveLosses']: 1,
          pveBotWins: humanWon ? 1 : 0,
          pveUnitsKilled: humanKilled,
          pveUnitsLost: humanLost,
        },
      }, {
        sourceKey: `bot-battle:${battleId}:${botId}`,
        userId: botId,
        worldId,
        type: 'BOT_BATTLE',
        deltas: {
          [humanWon ? 'botLosses' : 'botWins']: 1,
          botUnitsKilled: humanLost,
          botUnitsLost: humanKilled,
        },
      });
    }
  }

  const resolutionState = await (prisma as any).$transaction(async (tx: any) => {
    const claimed = await tx.battle.updateMany({
      where: { id: battleId, status: 'MARCHING' },
      data: { status: 'ONGOING' },
    });
    if (!claimed.count) return 'skipped';
    const freshDefender = await tx.city.findUnique({ where: { id: battle.defenderCityId } });
    const freshAttacker = await tx.city.findUnique({ where: { id: battle.attackerCityId }, select: { worldId: true } });
    if (!freshDefender || !freshAttacker || freshAttacker.worldId !== freshDefender.worldId || await isCityProtected(freshDefender, now, tx)) {
      await tx.battle.update({
        where: { id: battleId },
        data: {
          status: 'RETURNING',
          resolvedAt: now,
          returnsAt: new Date(now.getTime() + 30_000),
          loot: { gold: 0, wood: 0, stone: 0, food: 0, gems: 0 },
          result: { victory: false, attackerLosses: {}, defenderLosses: {}, attackerSurvivors: attackerUnits, blocked: 'city_protected_or_cross_world' },
        },
      });
      await recordWorldRoadTrafficTx(tx, {
        worldId: freshAttacker?.worldId,
        sourceKey: `battle:${battleId}:outbound`,
        kind: 'MILITARY', path: battle.terrainSnapshot,
        weight: trafficWeightFromUnits(battle.units), occurredAt: now,
      });
      await enqueueMovementStateTx(tx, {
        movementId: battleId,
        movementType: 'ATTACK',
        status: 'RETURNING',
        cityIds: [battle.attackerCityId, battle.defenderCityId],
        returnsAt: new Date(now.getTime() + 30_000),
        occurredAt: now,
      });
      return 'blocked';
    }

    for (const [type, lossCount] of Object.entries(result.defenderLosses)) {
      const currentUnit = await tx.cityUnit.findFirst({ where: { cityId: battle.defenderCityId, type } });
      if (!currentUnit) continue;
      const remaining = Math.max(0, currentUnit.count - Number(lossCount));
      if (remaining > 0) await tx.cityUnit.update({ where: { id: currentUnit.id }, data: { count: remaining } });
      else await tx.cityUnit.delete({ where: { id: currentUnit.id } });
    }

    const freshBaseLoot = calculateLoot(result.attackerSurvivors, {
      gold: freshDefender.gold, wood: freshDefender.wood, stone: freshDefender.stone, food: freshDefender.food, gems: 0,
    });
    loot = result.victory
      ? calculateProtectedLootAmounts(freshBaseLoot, freshDefender, pvpLootMult)
      : { gold: 0, wood: 0, stone: 0, food: 0, gems: 0 };
    if (result.victory) {
      await tx.city.update({
        where: { id: battle.defenderCityId },
        data: {
          gold: Math.max(0, freshDefender.gold - loot.gold),
          wood: Math.max(0, freshDefender.wood - loot.wood),
          stone: Math.max(0, freshDefender.stone - loot.stone),
          food: Math.max(0, freshDefender.food - loot.food),
          lastResourceUpdate: now,
        },
      });
    }
    const conquest = humanVsHuman
      ? await recordConquestOutcomeTx(tx, battle.attackerCityId, battle.defenderCityId, attackerWon, now)
      : null;
    await tx.battle.update({
      where: { id: battleId },
      data: {
        status: 'RETURNING',
        conquestProcessed: humanVsHuman,
        resolvedAt: now,
        returnsAt: new Date(returnsAt),
        loot,
        result: {
          victory: result.victory,
          attackerLosses: result.attackerLosses,
          defenderLosses: result.defenderLosses,
          attackerSurvivors: result.attackerSurvivors,
        },
      },
    });
    await recordWorldRoadTrafficTx(tx, {
      worldId,
      sourceKey: `battle:${battleId}:outbound`,
      kind: 'MILITARY', path: battle.terrainSnapshot,
      weight: trafficWeightFromUnits(battle.units), occurredAt: now,
    });
    await tx.battleReport.createMany({ data: [
      {
        id: crypto.randomUUID(), battleId, cityId: battle.attackerCityId,
        attackerCityId: battle.attackerCityId, defenderCityId: battle.defenderCityId,
        attackerName, defenderName, status: result.victory ? 'VICTORY' : 'DEFEAT',
        attackerLosses: result.attackerLosses, defenderLosses: result.defenderLosses,
        loot: result.victory ? loot : undefined, read: false, createdAt: now,
      },
      {
        id: crypto.randomUUID(), battleId, cityId: battle.defenderCityId,
        attackerCityId: battle.attackerCityId, defenderCityId: battle.defenderCityId,
        attackerName, defenderName, status: result.victory ? 'DEFEAT' : 'VICTORY',
        attackerLosses: result.attackerLosses, defenderLosses: result.defenderLosses,
        loot: result.victory ? loot : undefined, read: false, createdAt: now,
      },
    ] });
    await recordPlayerWorldEventsTx(tx, competitiveEvents, now);
    await enqueueMovementStateTx(tx, {
      movementId: battleId,
      movementType: 'ATTACK',
      status: 'RETURNING',
      cityIds: [battle.attackerCityId, battle.defenderCityId],
      returnsAt: new Date(returnsAt),
      occurredAt: now,
    });
    return { state: 'resolved', recovery: conquest?.recovery ?? null };
  });
  if (resolutionState === 'skipped' || resolutionState === 'blocked') {
    if (resolutionState === 'blocked') console.warn(`Battle ${battleId} returned without combat due to protection/world validation`);
    return;
  }
  if (resolutionState.recovery) await publishConquestRecovery(resolutionState.recovery);

  console.log(
    `⚔️ Battle resolved: ${result.victory ? 'ATTACKER WON' : 'DEFENDER WON'} | ` +
    `Losses - ATK: ${JSON.stringify(result.attackerLosses)}, DEF: ${JSON.stringify(result.defenderLosses)} | ` +
    `Loot: ${JSON.stringify(loot)} | Returns at: ${returnsAt}`
  );

  // Activity feed: major victory when loot > 500 of any resource
  if (result.victory && loot && (loot.gold > 500 || loot.wood > 500 || loot.stone > 500 || loot.food > 500)) {
    try {
      const { createActivityFeedEntry } = await import('../routes/activityFeed.js');
      await createActivityFeedEntry('BATTLE_MAJOR_VICTORY', attackerName, battle.attackerCityId, { defenderName, loot });
    } catch (_) { /* non-critical */ }
  }

  // Daily quests + achievements for PvP
  if (result.victory) {
    const attackerCityId = battle.attackerCityId;
    const attackerUserRes = await db.from(COLLECTIONS.CITIES).eq('id', attackerCityId).getFirst() as any;
    const attackerUserId = attackerUserRes.data?.userId;
    advanceDailyQuest(attackerCityId, 'ATTACK_PLAYER').catch(() => {});
    if (attackerUserId) {
      unlockAchievement(attackerUserId, 'first_victory').catch(() => {});
    }
  }

  // Mark incoming attack reports as read for the defender
  const incomingReports = await db.from(COLLECTIONS.GAME_REPORTS)
    .eq("type", "INCOMING_ATTACK")
    .eq("cityId", battle.defenderCityId)
    .get() as any;
  for (const report of incomingReports.data ?? []) {
    if (report.payload?.battleId === battleId) {
      await db.from(COLLECTIONS.GAME_REPORTS).eq("id", report.id)
        .merge({ readAt: new Date().toISOString() }).execute();
    }
  }
}

// ─── Battle Returns ───

async function processBattleReturns() {
  const nowDate = new Date();
  const battles = {
    data: await prisma.battle.findMany({
      where: { status: 'RETURNING', returnsAt: { lte: nowDate } },
      orderBy: { returnsAt: 'asc' },
      take: BATTLE_DUE_BATCH_SIZE,
    }),
  };

  for (const battle of battles.data ?? []) {
    if (battle.returnsAt && new Date(battle.returnsAt) <= nowDate) {
      await processBattleReturn(battle);
    }
  }
}

async function processBattleReturn(battle: any) {
  const now = new Date().toISOString();
  const battleId = battle.id;

  console.log(`🏠 Battle return: ${battleId}`);

  const result = battle.result;
  if (!result) {
    console.error(`Battle ${battleId} has no result data`);
    return;
  }

  if (battle.rallyId) {
    const returned = await (prisma as any).$transaction(async (tx: any) => {
      const claimed = await tx.battle.updateMany({
        where: { id: battleId, status: 'RETURNING' },
        data: { status: result.victory ? 'VICTORY' : 'DEFEAT' },
      });
      if (!claimed.count) return false;
      const participants = await tx.rallyParticipant.findMany({ where: { rallyId: battle.rallyId }, select: { cityId: true, units: true } });
      const originCity = await tx.city.findUnique({ where: { id: battle.attackerCityId }, select: { worldId: true } });
      await recordWorldRoadTrafficTx(tx, {
        worldId: originCity?.worldId,
        sourceKey: `battle:${battleId}:return`, kind: 'MILITARY',
        path: reverseWorldTrafficPath(battle.terrainSnapshot),
        weight: trafficWeightFromUnits(result.attackerSurvivors), occurredAt: new Date(now),
      });
      const allocations = allocateRallySurvivors(participants, result.attackerSurvivors ?? {});
      for (const [key, count] of Object.entries(allocations)) {
        if (count <= 0) continue;
        const [cityId, type] = key.split(':');
        await tx.cityUnit.upsert({
          where: { cityId_type: { cityId, type } },
          create: { id: crypto.randomUUID(), cityId, type, count },
          update: { count: { increment: count } },
        });
      }
      if (result.victory && battle.loot) {
        const city = await tx.city.findUnique({ where: { id: battle.attackerCityId } });
        if (city) {
          const received = addResources(
            { gold: city.gold, wood: city.wood, stone: city.stone, food: city.food, gems: city.gems },
            battle.loot,
          );
          await tx.city.update({ where: { id: city.id }, data: {
            gold: Math.min(city.maxGold, received.gold),
            wood: Math.min(city.maxWood, received.wood),
            stone: Math.min(city.maxStone, received.stone),
            food: Math.min(city.maxFood, received.food),
            lastResourceUpdate: new Date(now),
          } });
        }
      }
      await enqueueMovementStateTx(tx, {
        movementId: battleId,
        movementType: 'RALLY',
        status: result.victory ? 'VICTORY' : 'DEFEAT',
        cityIds: participants.map((participant: { cityId: string }) => participant.cityId),
        occurredAt: new Date(now),
      });
      return true;
    });
    if (returned) console.log(`✅ Rally battle completed: ${result.victory ? 'VICTORY' : 'DEFEAT'} | surviving troops returned to their origin cities`);
    return;
  }

  const finalStatus = result.victory ? 'VICTORY' : 'DEFEAT';
  const returned = await (prisma as any).$transaction(async (tx: any) => {
    const claimed = await tx.battle.updateMany({
      where: { id: battleId, status: 'RETURNING' },
      data: { status: finalStatus },
    });
    if (!claimed.count) return false;

    for (const [type, count] of Object.entries(result.attackerSurvivors ?? {})) {
      const survivors = Math.max(0, Math.floor(Number(count) || 0));
      if (!survivors) continue;
      await tx.cityUnit.upsert({
        where: { cityId_type: { cityId: battle.attackerCityId, type } },
        create: { id: crypto.randomUUID(), cityId: battle.attackerCityId, type, count: survivors },
        update: { count: { increment: survivors } },
      });
    }

    const city = await tx.city.findUnique({ where: { id: battle.attackerCityId } });
    if (city) await recordWorldRoadTrafficTx(tx, {
      worldId: city.worldId,
      sourceKey: `battle:${battleId}:return`, kind: 'MILITARY',
      path: reverseWorldTrafficPath(battle.terrainSnapshot),
      weight: trafficWeightFromUnits(result.attackerSurvivors), occurredAt: new Date(now),
    });
    if (city && result.victory && battle.loot) {
      const received = addResources(
        { gold: city.gold, wood: city.wood, stone: city.stone, food: city.food, gems: city.gems ?? 0 },
        battle.loot,
      );
      await tx.city.update({ where: { id: city.id }, data: {
        gold: Math.min(city.maxGold, received.gold),
        wood: Math.min(city.maxWood, received.wood),
        stone: Math.min(city.maxStone, received.stone),
        food: Math.min(city.maxFood, received.food),
        lastResourceUpdate: new Date(now),
      } });
    }
    await enqueueMovementStateTx(tx, {
      movementId: battleId,
      movementType: battle.rallyId ? 'RALLY' : 'ATTACK',
      status: finalStatus,
      cityIds: [battle.attackerCityId, battle.defenderCityId],
      occurredAt: new Date(now),
    });
    return true;
  });

  if (returned) console.log(`✅ Battle completed: ${finalStatus} | Troops returned to ${battle.attackerCityId}`);
}

// ─── Barbarian Battle Resolution ───

async function processBarbarianBattles() {
  const nowDate = new Date();
  const battles = {
    data: await prisma.barbarianBattle.findMany({
      where: { status: 'MARCHING', arrivesAt: { lte: nowDate } },
      orderBy: { arrivesAt: 'asc' },
      take: BATTLE_DUE_BATCH_SIZE,
    }),
  };

  for (const battle of battles.data ?? []) {
    if (new Date(battle.arrivesAt) <= nowDate) {
      await resolveAndProcessBarbarianBattle(battle);
    }
  }
}

async function resolveAndProcessBarbarianBattle(battle: any) {
  const now = new Date();
  const nowIso = now.toISOString();
  const battleId = battle.id;

  console.log(`⚔️ Barbarian battle arrived: ${battleId}`);

  // Fetch attacker city for tech bonuses
  const attackerCityRes = await db.from(COLLECTIONS.CITIES).eq('id', battle.attackerCityId).getFirst() as any;
  const attackerCity = attackerCityRes.data;
  const attackerTechBonuses = attackerCity?.techBonuses ?? undefined;

  // Build attacker units record
  const attackerUnits: Record<string, number> = {};
  for (const u of battle.units) {
    attackerUnits[u.type] = (attackerUnits[u.type] || 0) + u.count;
  }

  // Fetch barbarian army
  const armyRes = await db.from(COLLECTIONS.BARBARIAN_ARMIES).eq('campId', battle.targetCampId).getFirst() as any;
  const army = armyRes.data;
  if (!army) {
    // Camp army missing, auto-victory
    await completeBarbarianCampBattle(battle, attackerCity, {
      victory: true,
      attackerLosses: {},
      defenderLosses: {},
      attackerSurvivors: attackerUnits,
      roundsFought: 0,
    }, { gold: 0, wood: 0, stone: 0, food: 0 }, now, now);
    return;
  }

  // Resolve battle (no wall/tower for barbarians, no defender tech)
  const result = resolveBattle(
    attackerUnits as any,
    army.units as any,
    0, // no wall
    0, // no tower
    attackerTechBonuses,
    undefined, // barbarians have no tech
    1 // no dishonor penalty for barbarian attacks
  );

  // Calculate return travel time
  const speeds = Object.entries(result.attackerSurvivors)
    .filter(([, count]) => (count as number) > 0)
    .map(([type]) => getUnitStats(type as any, 1, attackerTechBonuses).speed);
  const minSpeed = speeds.length > 0 ? Math.min(...speeds) : 60;
  const campRes = await db.from(COLLECTIONS.BARBARIAN_CAMPS).eq('id', battle.targetCampId).getFirst() as any;
  const camp = campRes.data;
  const outboundTerrain = battle.terrainSnapshot as { speedMultiplier?: number } | null;
  const returnTerrainSpeed = outboundTerrain?.speedMultiplier
    ?? (await calculateWorldMovementTerrainProfile(attackerCity?.worldId, { x: attackerCity?.posX ?? 0, y: attackerCity?.posY ?? 0 }, { x: camp?.posX ?? 0, y: camp?.posY ?? 0 })).speedMultiplier;
  const returnTime = camp && attackerCity
    ? calculateTravelTimeWithMultiplier(attackerCity.posX, attackerCity.posY, camp.posX, camp.posY, minSpeed, returnTerrainSpeed)
    : 10;
  const returnsAt = new Date(now.getTime() + returnTime * 1000).toISOString();

  // Calculate rewards if victory
  let loot = { gold: 0, wood: 0, stone: 0, food: 0 };
  if (result.victory) {
    if (camp) {
      const seasonState = await getSeasonState(camp.worldId ?? attackerCity?.worldId);
      const season = (seasonState?.currentSeason ?? 'SUMMER') as Season;
      const attackerPower = Object.values(result.attackerSurvivors).reduce((s: number, v: number) => s + v, 0) * 10;
      const defenderPower = army.power;
      const overkillRatio = defenderPower > 0 ? attackerPower / defenderPower : 1;
      loot = calculateActualReward(camp.archetype, camp.level, season, overkillRatio);
      const barbEventEffect = getActiveEventEffect();
      if (barbEventEffect?.type === 'BARBARIAN_LOOT_MULTIPLIER') {
        const m = barbEventEffect.value;
        loot = { gold: Math.floor(loot.gold * m), wood: Math.floor(loot.wood * m), stone: Math.floor(loot.stone * m), food: Math.floor(loot.food * m) };
      }
    }
  }

  const resolved = await completeBarbarianCampBattle(battle, attackerCity, {
    victory: result.victory,
    attackerLosses: result.attackerLosses,
    defenderLosses: result.defenderLosses,
    attackerSurvivors: result.attackerSurvivors,
    roundsFought: Math.ceil(result.victory
      ? (army.power * 2) / (Object.values(attackerUnits).reduce((s: number, v: number) => s + v, 0) * 10)
      : 10),
  }, loot, now, new Date(returnsAt));
  if (!resolved) return;

  console.log(
    `⚔️ Barbarian battle resolved: ${result.victory ? 'VICTORY' : 'DEFEAT'} | ` +
    `Losses: ${JSON.stringify(result.attackerLosses)} | Loot: ${JSON.stringify(loot)}`
  );

  if (result.victory) {
    try {
      const { createActivityFeedEntry } = await import('../routes/activityFeed.js');
      const cityRes = await db.from(COLLECTIONS.CITIES).eq('id', battle.attackerCityId).getFirst() as any;
      await createActivityFeedEntry('BARBARIAN_CAMP_CLEARED', cityRes.data?.name ?? 'Ciudad', battle.attackerCityId, { loot });

      // Daily quests + achievements for barbarian victory
      const attackerCityId = battle.attackerCityId;
      const attackerUserId = cityRes.data?.userId;
      advanceDailyQuest(attackerCityId, 'ATTACK_BARBARIAN').catch(() => {});
      if (attackerUserId) {
        unlockAchievement(attackerUserId, 'first_barbarian').catch(() => {});
        // Track barbarian kill count for Exterminador achievement
        const killsRes = await db.from(COLLECTIONS.PLAYER_ACHIEVEMENTS)
          .eq('userId', attackerUserId).eq('achievementKey', 'barbarian_kills_tracker').getFirst() as any;
        const kills = (killsRes.data?.count ?? 0) + 1;
        if (killsRes.data) {
          await db.from(COLLECTIONS.PLAYER_ACHIEVEMENTS).eq('id', killsRes.data.id).merge({ count: kills }).execute();
        } else {
          await db.from(COLLECTIONS.PLAYER_ACHIEVEMENTS).insert({ id: crypto.randomUUID(), userId: attackerUserId, achievementKey: 'barbarian_kills_tracker', count: 1 });
        }
        if (kills >= 100) unlockAchievement(attackerUserId, '100_barbarian_kills').catch(() => {});
      }
    } catch (_) { /* non-critical */ }
  }
}

// ─── Barbarian Battle Returns ───

async function processBarbarianReturns() {
  const nowDate = new Date();
  const battles = {
    data: await prisma.barbarianBattle.findMany({
      where: { status: 'RETURNING', returnsAt: { lte: nowDate } },
      orderBy: { returnsAt: 'asc' },
      take: BATTLE_DUE_BATCH_SIZE,
    }),
  };

  for (const battle of battles.data ?? []) {
    if (battle.returnsAt && new Date(battle.returnsAt) <= nowDate) {
      await processBarbarianReturn(battle);
    }
  }
}

async function processBarbarianReturn(battle: any) {
  const now = new Date().toISOString();
  const battleId = battle.id;

  console.log(`🏠 Barbarian battle return: ${battleId}`);

  const result = battle.result;
  if (!result) {
    console.error(`Barbarian battle ${battleId} has no result data`);
    return;
  }

  const finalStatus = result.victory ? 'VICTORY' : 'DEFEAT';
  const returned = await (prisma as any).$transaction(async (tx: any) => {
    const claimed = await tx.barbarianBattle.updateMany({
      where: { id: battleId, status: 'RETURNING' },
      data: { status: finalStatus },
    });
    if (!claimed.count) return false;
    for (const [type, count] of Object.entries(result.attackerSurvivors ?? {})) {
      const survivors = Math.max(0, Math.floor(Number(count) || 0));
      if (!survivors) continue;
      await tx.cityUnit.upsert({
        where: { cityId_type: { cityId: battle.attackerCityId, type } },
        create: { id: crypto.randomUUID(), cityId: battle.attackerCityId, type, count: survivors },
        update: { count: { increment: survivors } },
      });
    }
    const city = await tx.city.findUnique({ where: { id: battle.attackerCityId } });
    if (city) await recordWorldRoadTrafficTx(tx, {
      worldId: city.worldId,
      sourceKey: `barbarian-battle:${battleId}:return`, kind: 'MILITARY',
      path: reverseWorldTrafficPath(battle.terrainSnapshot),
      weight: trafficWeightFromUnits(result.attackerSurvivors), occurredAt: new Date(now),
    });
    if (city && result.victory && battle.loot) {
      const received = addResources(
        { gold: city.gold, wood: city.wood, stone: city.stone, food: city.food, gems: city.gems ?? 0 },
        battle.loot,
      );
      await tx.city.update({ where: { id: city.id }, data: {
        gold: Math.min(city.maxGold, received.gold),
        wood: Math.min(city.maxWood, received.wood),
        stone: Math.min(city.maxStone, received.stone),
        food: Math.min(city.maxFood, received.food),
        lastResourceUpdate: new Date(now),
      } });
      await tx.barbarianCamp.updateMany({ where: { id: battle.targetCampId }, data: { status: 'DESPAWNING', expiresAt: new Date(now) } });
      await tx.barbarianArmy.deleteMany({ where: { campId: battle.targetCampId } });
    }
    await enqueueMovementStateTx(tx, {
      movementId: battleId,
      movementType: 'BARBARIAN_ATTACK',
      status: finalStatus,
      cityIds: [battle.attackerCityId],
      occurredAt: new Date(now),
    });
    return true;
  });

  if (returned) console.log(`✅ Barbarian battle completed: ${finalStatus} | Troops returned to ${battle.attackerCityId}`);
}

// ─── Research Queues ───

async function processResearchQueues() {
  const nowDate = new Date();
  const queues = {
    data: await prisma.researchQueue.findMany({
      where: { isComplete: false, completesAt: { lte: nowDate } },
      orderBy: [{ completesAt: 'asc' }, { startedAt: 'asc' }],
      take: QUEUE_DUE_BATCH_SIZE,
    }),
  };

  for (const queue of queues.data ?? []) {
    if (new Date(queue.completesAt) <= nowDate) {
      const cityId = queue.cityId;
      const techId = queue.techId;
      const targetLevel = queue.targetLevel;
      const owner = await prisma.city.findUnique({ where: { id: cityId }, select: { userId: true, worldId: true, createdAt: true } });
      if (owner) await ensurePlayerWorldProfile(owner.userId, owner.worldId, owner.createdAt);
      const completed = await (prisma as any).$transaction(async (tx: any) => {
        const claimed = await tx.researchQueue.updateMany({
          where: { id: queue.id, isComplete: false, completesAt: { lte: nowDate } },
          data: { isComplete: true },
        });
        if (!claimed.count) return false;
        const existing = await tx.cityTech.findUnique({ where: { cityId_techId: { cityId, techId } } });
        const oldLevel = existing?.level ?? 0;
        if (oldLevel < targetLevel) {
          await tx.cityTech.upsert({
            where: { cityId_techId: { cityId, techId } },
            create: { id: crypto.randomUUID(), cityId, techId, level: targetLevel, unlockedAt: nowDate },
            update: { level: targetLevel, unlockedAt: nowDate },
          });
        }
        const cityTechs = await tx.cityTech.findMany({ where: { cityId }, select: { techId: true, level: true } });
        const bonuses = calculateTechBonuses(cityTechs as any[]);
        await tx.city.update({ where: { id: cityId }, data: { techBonuses: bonuses } });
        if (owner && oldLevel < targetLevel) {
          await recordPlayerWorldEventsTx(tx, [{
            sourceKey: `technology-completed:${queue.id}`,
            userId: owner.userId,
            worldId: owner.worldId,
            type: 'TECHNOLOGY_COMPLETED',
            deltas: { technologiesCompleted: 1 },
          }], nowDate);
        }
        if (owner && oldLevel < targetLevel) await enqueueRealtimeEventTx(tx, {
          sourceKey: `research-completed:${queue.id}`,
          type: 'RESEARCH_COMPLETED',
          worldId: owner.worldId,
          cityId,
          targetUserIds: [owner.userId],
          payload: { queueId: queue.id, techId, level: targetLevel },
          occurredAt: nowDate,
        });
        return true;
      });
      if (completed) console.log(`🔬 Research completed: ${techId} L${targetLevel} (city: ${cityId})`);
    }
  }
}

// ─── Barbarian Attack Resolution (Barbarian → Player) ───

async function resolveBarbarianAttackArrivals() {
  const nowDate = new Date();
  const attacks = {
    data: await prisma.barbarianAttack.findMany({
      where: { status: 'MARCHING', arrivesAt: { lte: nowDate } },
      orderBy: { arrivesAt: 'asc' },
      take: BATTLE_DUE_BATCH_SIZE,
    }),
  };

  for (const attack of attacks.data ?? []) {
    if (new Date(attack.arrivesAt) <= nowDate) {
      await resolveBarbarianAttack(attack);
    }
  }
}

async function resolveBarbarianAttack(attack: any) {
  const now = new Date();
  const nowIso = now.toISOString();
  const attackId = attack.id;

  console.log(`🏹 Barbarian attack arrived: ${attackId}`);

  // Fetch defender city
  const defenderCityRes = await db.from(COLLECTIONS.CITIES).eq('id', attack.targetCityId).getFirst() as any;
  const defenderCity = defenderCityRes.data;
  if (!defenderCity) {
    await db.from(COLLECTIONS.BARBARIAN_ATTACKS).eq('id', attackId).merge({ status: 'DEFEAT' }).execute() as any;
    return;
  }

  // Fetch defender units
  const defenderUnitsRes = await db.from(COLLECTIONS.UNITS).eq('cityId', attack.targetCityId).get() as any;
  const defenderUnits: Record<string, number> = {};
  for (const u of defenderUnitsRes.data ?? []) {
    defenderUnits[u.type] = (defenderUnits[u.type] || 0) + u.count;
  }

  // Fetch defender buildings for wall/tower
  const defenderBuildingsRes = await db.from(COLLECTIONS.BUILDINGS).eq('cityId', attack.targetCityId).get() as any;
  const defenderBuildings = defenderBuildingsRes.data ?? [];
  const tower = defenderBuildings.find((b: any) => b.type === 'TOWER');
  const wallLevel = Math.max(
    0,
    ...defenderBuildings
      .filter((b: any) => b.type === 'WALL' || b.type === 'TOWER')
      .map((b: any) => b.level ?? 0)
  );
  const towerLevel = tower?.level ?? 0;

  // Build attacker (barbarian) units
  const attackerUnits: Record<string, number> = {};
  for (const u of attack.units) {
    attackerUnits[u.type] = (attackerUnits[u.type] || 0) + u.count;
  }

  // Fetch camp for archetype info
  const campRes = await db.from(COLLECTIONS.BARBARIAN_CAMPS).eq('id', attack.campId).getFirst() as any;
  const camp = campRes.data;

  // Resolve battle (barbarian as attacker, city as defender)
  const defenderTechBonuses = defenderCity?.techBonuses ?? undefined;
  const result = resolveBattle(
    attackerUnits as any,
    defenderUnits as any,
    wallLevel,
    towerLevel,
    undefined, // barbarians have no tech
    defenderTechBonuses,
    1 // no multiplier
  );

  // Calculate loot if barbarians win
  let loot = { gold: 0, wood: 0, stone: 0, food: 0 };
  if (result.victory) {
    // The exact loot is recomputed against fresh stock and warehouse capacity
    // inside the resolution transaction below.
  }

  // Calculate return travel time
  const speeds = Object.entries(result.attackerSurvivors)
    .filter(([, count]) => (count as number) > 0)
    .map(([type]) => getUnitStats(type as any, 1).speed);
  const minSpeed = speeds.length > 0 ? Math.min(...speeds) : 60;
  const outboundTerrain = attack.terrainSnapshot as { speedMultiplier?: number } | null;
  const returnTerrainSpeed = outboundTerrain?.speedMultiplier
    ?? (camp ? (await calculateWorldMovementTerrainProfile(camp.worldId, { x: camp.posX, y: camp.posY }, { x: defenderCity.posX, y: defenderCity.posY })).speedMultiplier : 1);
  const returnTime = camp ? calculateTravelTimeWithMultiplier(camp.posX, camp.posY, defenderCity.posX, defenderCity.posY, minSpeed, returnTerrainSpeed) : 10;
  const returnsAt = new Date(now.getTime() + returnTime * 1000).toISOString();

  const defenderOwner = await prisma.user.findUnique({ where: { id: defenderCity.userId }, select: { isBot: true } });
  await ensurePlayerWorldProfile(defenderCity.userId, defenderCity.worldId, defenderCity.createdAt);
  const resolution = await (prisma as any).$transaction(async (tx: any) => {
    const claimed = await tx.barbarianAttack.updateMany({
      where: { id: attackId, status: 'MARCHING' },
      data: { status: 'RETURNING', resolvedAt: now, returnsAt: new Date(returnsAt) },
    });
    if (!claimed.count) return { state: 'skipped' };

    const freshCity = await tx.city.findUnique({ where: { id: attack.targetCityId } });
    if (!freshCity || !camp || camp.worldId !== freshCity.worldId || await isCityProtected(freshCity, now, tx)) {
      await tx.barbarianAttack.update({ where: { id: attackId }, data: {
        status: 'DEFEAT',
        result: { victory: false, attackerLosses: {}, defenderLosses: {}, attackerSurvivors: attackerUnits, blocked: 'city_protected_or_cross_world' },
        loot: { gold: 0, wood: 0, stone: 0, food: 0 },
      } });
      return { state: 'blocked' };
    }

    const actualDefenderLosses: Record<string, number> = {};
    for (const [type, requestedLoss] of Object.entries(result.defenderLosses)) {
      const unit = await tx.cityUnit.findUnique({ where: { cityId_type: { cityId: freshCity.id, type } } });
      const actualLoss = Math.min(unit?.count ?? 0, Number(requestedLoss));
      if (!unit || actualLoss <= 0) continue;
      actualDefenderLosses[type] = actualLoss;
      const remaining = unit.count - actualLoss;
      if (remaining > 0) await tx.cityUnit.update({ where: { id: unit.id }, data: { count: remaining } });
      else await tx.cityUnit.delete({ where: { id: unit.id } });
    }

    const actualLoot = { gold: 0, wood: 0, stone: 0, food: 0 };
    if (result.victory) {
      for (const resource of ['gold', 'wood', 'stone', 'food'] as const) {
        const stock = Math.max(0, Number(freshCity[resource] ?? 0));
        const capacity = Math.max(0, Number(freshCity[`max${resource[0].toUpperCase()}${resource.slice(1)}`] ?? 0));
        const reserve = Math.floor(capacity * 0.2);
        actualLoot[resource] = Math.max(0, Math.min(stock - reserve, Math.floor(stock * LOCAL_BARBARIAN_ATTACK_CONFIG.maxLootPercentage)));
      }
      await tx.city.update({ where: { id: freshCity.id }, data: {
        gold: Math.max(0, freshCity.gold - actualLoot.gold),
        wood: Math.max(0, freshCity.wood - actualLoot.wood),
        stone: Math.max(0, freshCity.stone - actualLoot.stone),
        food: Math.max(0, freshCity.food - actualLoot.food),
        lastResourceUpdate: now,
      } });
    }

    const finalResult = {
      victory: result.victory,
      attackerLosses: result.attackerLosses,
      defenderLosses: actualDefenderLosses,
      attackerSurvivors: result.attackerSurvivors,
      roundsFought: Math.ceil(result.victory ? 5 : 10),
    };
    await tx.barbarianAttack.update({ where: { id: attackId }, data: { result: finalResult, loot: actualLoot } });
    if (defenderOwner?.isBot) {
      await recordPlayerWorldEventsTx(tx, [{
        sourceKey: `barbarian-raid:${attackId}:${freshCity.userId}`,
        userId: freshCity.userId,
        worldId: freshCity.worldId,
        type: 'BOT_DEFENSE',
        deltas: {
          [result.victory ? 'botLosses' : 'botWins']: 1,
          botUnitsKilled: sumUnitCounts(actualDefenderLosses),
          botUnitsLost: sumUnitCounts(result.attackerLosses),
        },
      }], now);
    } else {
      await recordPlayerWorldEventsTx(tx, [{
        sourceKey: `barbarian-raid:${attackId}:${freshCity.userId}`,
        userId: freshCity.userId,
        worldId: freshCity.worldId,
        type: 'PVE_BARBARIAN_DEFENSE',
        deltas: {
          [result.victory ? 'pveLosses' : 'pveWins']: 1,
          pveUnitsKilled: sumUnitCounts(result.attackerLosses),
          pveUnitsLost: sumUnitCounts(actualDefenderLosses),
        },
      }], now);
    }
    return { state: 'resolved', result: finalResult, loot: actualLoot };
  });
  if (resolution.state !== 'resolved') {
    await db.from(COLLECTIONS.BARBARIAN_ATTACK_ALERTS)
      .eq('cityId', attack.targetCityId)
      .eq('campId', attack.campId)
      .delete() as any;
    return;
  }
  loot = resolution.loot;

  // Delete attack alert for this city
  await db.from(COLLECTIONS.BARBARIAN_ATTACK_ALERTS)
    .eq('cityId', attack.targetCityId)
    .eq('campId', attack.campId)
    .delete() as any;

  // Create battle reports
  const cityName = defenderCity.name ?? 'Unknown City';
  const campName = camp?.name ?? 'Barbarian Camp';

  // Defender (player) report
  await db.from(COLLECTIONS.BATTLE_REPORTS).insert({
    id: crypto.randomUUID(),
    battleId: attackId,
    cityId: attack.targetCityId,
    attackerCityId: null,
    defenderCityId: attack.targetCityId,
    attackerName: `${campName} (${attack.archetype})`,
    defenderName: cityName,
    status: resolution.result.victory ? 'DEFEAT' : 'VICTORY',
    attackerLosses: resolution.result.attackerLosses,
    defenderLosses: resolution.result.defenderLosses,
    loot: resolution.result.victory ? loot : undefined,
    read: false,
    createdAt: nowIso,
    barbarianCampId: attack.campId,
    isBarbarianAttack: true,
  });

  console.log(
    `🏹 Barbarian attack resolved: ${resolution.result.victory ? 'BARBARIANS WON' : 'CITY DEFENDED'} | ` +
    `Camp: ${campName} → City: ${cityName} | ` +
    `Loot: ${JSON.stringify(loot)}`
  );
}

// ─── Barbarian Attack Returns ───

async function processBarbarianAttackReturns() {
  const nowDate = new Date();
  const attacks = {
    data: await prisma.barbarianAttack.findMany({
      where: { status: 'RETURNING', returnsAt: { lte: nowDate } },
      orderBy: { returnsAt: 'asc' },
      take: BATTLE_DUE_BATCH_SIZE,
    }),
  };

  for (const attack of attacks.data ?? []) {
    if (attack.returnsAt && new Date(attack.returnsAt) <= nowDate) {
      await processBarbarianAttackReturn(attack);
    }
  }
}

async function processBarbarianAttackReturn(attack: any) {
  const now = new Date().toISOString();
  const attackId = attack.id;

  console.log(`🏠 Barbarian attack return: ${attackId}`);

  const result = attack.result;
  if (!result) {
    console.error(`Barbarian attack ${attackId} has no result data`);
    return;
  }

  // Return surviving barbarian troops to camp army
  if (result.attackerSurvivors && Object.values(result.attackerSurvivors).some((c) => (c as number) > 0)) {
    const armyRes = await db.from(COLLECTIONS.BARBARIAN_ARMIES).eq('campId', attack.campId).getFirst() as any;
    if (armyRes.data) {
      const currentUnits = armyRes.data.units ?? {};
      const updatedUnits = { ...currentUnits };

      for (const [type, count] of Object.entries(result.attackerSurvivors)) {
        if ((count as number) > 0) {
          updatedUnits[type] = (updatedUnits[type] ?? 0) + (count as number);
        }
      }

      await db.from(COLLECTIONS.BARBARIAN_ARMIES).eq('id', armyRes.data.id).merge({
        units: updatedUnits,
      }).execute() as any;
    }
  }

  // Mark attack as completed
  const finalStatus = result.victory ? 'VICTORY' : 'DEFEAT';
  await db.from(COLLECTIONS.BARBARIAN_ATTACKS).eq('id', attackId).merge({
    status: finalStatus,
  }).execute() as any;

  console.log(`✅ Barbarian attack completed: ${finalStatus} | Troops returned to camp ${attack.campId}`);
}
// ─── Trade Caravans ───

async function processTradeCaravans() {
  const now = new Date().toISOString();
  const [marchingRes, returningRes] = await Promise.all([
    db.from(COLLECTIONS.TRADE_CARAVANS).eq('status', 'MARCHING').get() as any,
    db.from(COLLECTIONS.TRADE_CARAVANS).eq('status', 'RETURNING').get() as any,
  ]);
  const caravans = [...(marchingRes.data ?? []), ...(returningRes.data ?? [])];

  for (const caravan of caravans) {
    if (caravan.status === 'MARCHING' && new Date(caravan.arrivesAt) <= new Date(now)) {
      await resolveTradeCaravanArrival(caravan);
      continue;
    }
    if (caravan.status === 'RETURNING' && caravan.returnsAt && new Date(caravan.returnsAt) <= new Date(now)) {
      await resolveTradeCaravanReturn(caravan);
    }
  }
}

async function resolveTradeCaravanArrival(caravan: any) {
  const now = new Date();
  const caravanId = caravan.id;

  console.log(`🚚 Trade caravan arrived: ${caravanId}`);
  const [sender, recipient] = await Promise.all([
    prisma.city.findUnique({ where: { id: caravan.senderCityId }, select: { id: true, userId: true, worldId: true } }),
    prisma.city.findUnique({ where: { id: caravan.recipientCityId }, select: { id: true, userId: true, worldId: true } }),
  ]);
  if (!sender || !recipient || sender.worldId !== recipient.worldId) {
    console.error(`Caravan ${caravanId} was not delivered: participant cities are missing or in different worlds`);
    return;
  }
  if (sender.userId !== recipient.userId) {
    await Promise.all([
      ensurePlayerWorldProfile(sender.userId, sender.worldId),
      ensurePlayerWorldProfile(recipient.userId, recipient.worldId),
    ]);
  }
  const departure = new Date(caravan.startedAt).getTime();
  const arrival = new Date(caravan.arrivesAt).getTime();
  const outboundDurationMs = Math.max(0, arrival - departure);
  const returnsAt = new Date(new Date(caravan.arrivesAt).getTime() + outboundDurationMs);
  await (prisma as any).$transaction(async (tx: any) => {
    const freshCaravan = await tx.tradeCaravan.findUnique({ where: { id: caravanId } });
    if (!freshCaravan || freshCaravan.status !== 'MARCHING') return;
    const freshRecipient = await tx.city.findUnique({ where: { id: caravan.recipientCityId } });
    const freshSender = await tx.city.findUnique({ where: { id: caravan.senderCityId }, select: { id: true, userId: true, worldId: true } });
    if (!freshRecipient || !freshSender || freshSender.worldId !== freshRecipient.worldId) return;
    const amount = (freshCaravan.resources ?? {}) as Record<string, number>;
    const delivered = addResources(
      { gold: freshRecipient.gold, wood: freshRecipient.wood, stone: freshRecipient.stone, food: freshRecipient.food, gems: freshRecipient.gems ?? 0 },
      { gold: amount.gold ?? 0, wood: amount.wood ?? 0, stone: amount.stone ?? 0, food: amount.food ?? 0, gems: amount.gems ?? 0 },
    );
    await tx.city.update({ where: { id: freshRecipient.id }, data: {
      gold: Math.min(freshRecipient.maxGold, delivered.gold),
      wood: Math.min(freshRecipient.maxWood, delivered.wood),
      stone: Math.min(freshRecipient.maxStone, delivered.stone),
      food: Math.min(freshRecipient.maxFood, delivered.food),
      lastResourceUpdate: now,
    } });
    await tx.tradeCaravan.update({ where: { id: caravanId }, data: {
      status: 'RETURNING', deliveredAt: now, resolvedAt: now, returnsAt,
    } });
    await recordWorldRoadTrafficTx(tx, {
      worldId: freshSender.worldId,
      sourceKey: `trade-caravan:${caravanId}:outbound`, kind: 'TRADE',
      path: freshCaravan.terrainSnapshot,
      weight: trafficWeightFromResources(amount), occurredAt: now,
    });
    await enqueueMovementStateTx(tx, {
      movementId: caravanId,
      movementType: 'TRADE',
      status: 'RETURNING',
      cityIds: [freshSender.id, freshRecipient.id],
      returnsAt,
      occurredAt: now,
    });
    if (freshSender.userId !== freshRecipient.userId) {
      const total = sumResourceAmounts(amount);
      await recordPlayerWorldEventsTx(tx, [
        {
          sourceKey: `caravan-delivered:${caravanId}:${freshSender.userId}`,
          userId: freshSender.userId,
          worldId: freshSender.worldId,
          type: 'CARAVAN_DELIVERED',
          deltas: { caravansDelivered: 1, resourcesSent: total },
        },
        {
          sourceKey: `caravan-delivered:${caravanId}:${freshRecipient.userId}`,
          userId: freshRecipient.userId,
          worldId: freshRecipient.worldId,
          type: 'CARAVAN_RECEIVED',
          deltas: { caravansDelivered: 1, resourcesReceived: total },
        },
      ], now);
    }
  });
  console.log(`✅ Resources delivered to city ${caravan.recipientCityId}: ${JSON.stringify(caravan.resources)}`);
}

export function runQueueWorkerTickLeased() {
  return withWorkerLease('game-queue', processQueueWorkerTick, 120_000);
}

function allocateRallySurvivors(participants: Array<{ cityId: string; units: any }>, survivors: Record<string, number>) {
  const origins = new Map<string, Map<string, number>>();
  for (const participant of participants) {
    const counts = new Map<string, number>();
    for (const unit of Array.isArray(participant.units) ? participant.units : []) {
      if (!unit?.type || !Number.isSafeInteger(unit.count) || unit.count <= 0) continue;
      counts.set(unit.type, (counts.get(unit.type) ?? 0) + unit.count);
    }
    origins.set(participant.cityId, counts);
  }

  const output: Record<string, number> = {};
  const types = new Set([...Object.keys(survivors), ...[...origins.values()].flatMap((map) => [...map.keys()])]);
  for (const type of types) {
    const shares = [...origins.entries()]
      .map(([cityId, counts]) => ({ cityId, count: counts.get(type) ?? 0 }))
      .filter((entry) => entry.count > 0);
    const total = shares.reduce((sum, share) => sum + share.count, 0);
    if (!total) continue;
    const remaining = Math.min(total, Math.max(0, Math.floor(Number(survivors[type]) || 0)));
    const portions = shares.map((share) => {
      const exact = remaining * share.count / total;
      return { cityId: share.cityId, count: Math.floor(exact), remainder: exact - Math.floor(exact) };
    });
    let unassigned = remaining - portions.reduce((sum, portion) => sum + portion.count, 0);
    portions.sort((a, b) => b.remainder - a.remainder || a.cityId.localeCompare(b.cityId));
    for (let index = 0; unassigned > 0; index = (index + 1) % portions.length) {
      portions[index].count++;
      unassigned--;
    }
    for (const portion of portions) output[`${portion.cityId}:${type}`] = portion.count;
  }
  return output;
}

async function completeBarbarianCampBattle(
  battle: any,
  attackerCity: any,
  result: Record<string, any>,
  loot: Record<string, number>,
  now: Date,
  returnsAt: Date,
) {
  const owner = attackerCity?.userId
    ? await prisma.user.findUnique({ where: { id: attackerCity.userId }, select: { isBot: true } })
    : null;
  if (attackerCity?.userId && attackerCity?.worldId) {
    await ensurePlayerWorldProfile(attackerCity.userId, attackerCity.worldId, attackerCity.createdAt);
  }
  const human = !!attackerCity?.userId && !owner?.isBot;
  const killed = sumUnitCounts(result.defenderLosses);
  const lost = sumUnitCounts(result.attackerLosses);
  const events = attackerCity?.userId && attackerCity?.worldId ? [{
    sourceKey: `barbarian-camp:${battle.id}:${attackerCity.userId}`,
    userId: attackerCity.userId,
    worldId: attackerCity.worldId,
    type: human ? 'PVE_BARBARIAN_CAMP' : 'BOT_BARBARIAN_CAMP',
    deltas: human
      ? {
          [result.victory ? 'pveWins' : 'pveLosses']: 1,
          pveCampWins: result.victory ? 1 : 0,
          pveUnitsKilled: killed,
          pveUnitsLost: lost,
        }
      : {
          [result.victory ? 'botWins' : 'botLosses']: 1,
          botUnitsKilled: killed,
          botUnitsLost: lost,
        },
  }] : [];

  return (prisma as any).$transaction(async (tx: any) => {
    const claimed = await tx.barbarianBattle.updateMany({
      where: { id: battle.id, status: 'MARCHING' },
      data: { status: 'RETURNING', resolvedAt: now, returnsAt, result, loot },
    });
    if (!claimed.count) return false;
    await recordWorldRoadTrafficTx(tx, {
      worldId: attackerCity?.worldId,
      sourceKey: `barbarian-battle:${battle.id}:outbound`, kind: 'MILITARY',
      path: battle.terrainSnapshot,
      weight: trafficWeightFromUnits(battle.units), occurredAt: now,
    });
    await recordPlayerWorldEventsTx(tx, events, now);
    await enqueueMovementStateTx(tx, {
      movementId: battle.id,
      movementType: 'BARBARIAN_ATTACK',
      status: 'RETURNING',
      cityIds: attackerCity?.id ? [attackerCity.id] : [],
      returnsAt,
      occurredAt: now,
    });
    return true;
  });
}

async function resolveTradeCaravanReturn(caravan: any) {
  const now = new Date().toISOString();
  await (prisma as any).$transaction(async (tx: any) => {
    const claimed = await tx.tradeCaravan.updateMany({
      where: { id: caravan.id, status: 'RETURNING' },
      data: { status: 'COMPLETED', completedAt: new Date(now) },
    });
    if (!claimed.count) return;
    const sender = await tx.city.findUnique({ where: { id: caravan.senderCityId }, select: { worldId: true } });
    if (sender) await recordWorldRoadTrafficTx(tx, {
      worldId: sender.worldId,
      sourceKey: `trade-caravan:${caravan.id}:return`, kind: 'TRADE',
      path: reverseWorldTrafficPath(caravan.terrainSnapshot),
      weight: trafficWeightFromResources(caravan.resources), occurredAt: new Date(now),
    });
    await enqueueMovementStateTx(tx, {
      movementId: caravan.id,
      movementType: 'TRADE',
      status: 'COMPLETED',
      cityIds: [caravan.senderCityId, caravan.recipientCityId],
      occurredAt: new Date(now),
    });
  });
}

// ─── Rally Launches ───

async function processRallyLaunches() {
  const now = new Date();
  const dueRallies = await prisma.rallyAttack.findMany({
    where: { status: 'OPEN', launchAt: { lte: now } },
    include: { participants: true },
    take: 10,
  });

  for (const rally of dueRallies) {
    try {
      await launchRally(rally);
    } catch (err) {
      console.error(`Rally launch failed ${rally.id}:`, err);
    }
  }
}

async function launchRally(rally: any) {
  const now = new Date();
  let launchResult: any;
  try {
    launchResult = await (prisma as any).$transaction(async (tx: any) => {
      const fresh = await tx.rallyAttack.findUnique({ where: { id: rally.id }, include: { participants: true } });
      if (!fresh || fresh.status !== 'OPEN' || new Date(fresh.launchAt) > now) return { state: 'skipped' };
      const participants = fresh.participants ?? [];
      const creator = await tx.city.findUnique({ where: { id: fresh.createdByCityId } });
      if (!creator || participants.length === 0) {
        await tx.rallyAttack.update({ where: { id: fresh.id }, data: { status: 'CANCELLED' } });
        return { state: 'cancelled' };
      }
      const participantCityIds = [...new Set(participants.map((p: any) => p.cityId))];
      const participantCities = await tx.city.findMany({ where: { id: { in: participantCityIds } } });
      const cityById = new Map<string, any>(participantCities.map((city: any) => [city.id, city] as [string, any]));
      if (participants.some((p: any) => cityById.get(p.cityId)?.userId !== p.userId || cityById.get(p.cityId)?.worldId !== creator.worldId)) {
        await tx.rallyAttack.update({ where: { id: fresh.id }, data: { status: 'CANCELLED' } });
        return { state: 'cancelled' };
      }

      const memberIds = [...new Set([creator.userId, ...participants.map((p: any) => p.userId)])];
      const memberships = await tx.allianceMember.findMany({
        where: { worldId: creator.worldId, userId: { in: memberIds } },
        select: { userId: true, allianceId: true },
      });
      const allianceByUser = new Map(memberships.map((m: any) => [m.userId, m.allianceId]));
      const allianceId = allianceByUser.get(creator.userId);
      if (!allianceId || participants.some((p: any) => allianceByUser.get(p.userId) !== allianceId)) {
        await tx.rallyAttack.update({ where: { id: fresh.id }, data: { status: 'CANCELLED' } });
        return { state: 'cancelled' };
      }

      const targetCity = fresh.targetCityId ? await tx.city.findUnique({ where: { id: fresh.targetCityId } }) : null;
      const targetCamp = fresh.targetCampId ? await tx.barbarianCamp.findUnique({ where: { id: fresh.targetCampId } }) : null;
      if ((!targetCity && !targetCamp) || (targetCity && (targetCity.worldId !== creator.worldId || targetCity.userId === creator.userId)) || (targetCamp && targetCamp.worldId !== creator.worldId)) {
        await tx.rallyAttack.update({ where: { id: fresh.id }, data: { status: 'CANCELLED' } });
        return { state: 'cancelled' };
      }
      if (targetCity && await isCityProtected(targetCity, now, tx)) {
        await tx.rallyAttack.update({ where: { id: fresh.id }, data: { status: 'CANCELLED' } });
        return { state: 'cancelled', reason: 'protected' };
      }

      const aggregate: Record<string, number> = {};
      const normalizedParticipants: Array<{ participant: any; units: Record<string, number> }> = [];
      for (const participant of participants) {
        const byType: Record<string, number> = {};
        const choices = Array.isArray(participant.units) ? participant.units : [];
        for (const choice of choices) {
          if (!choice?.type || !Number.isSafeInteger(choice.count) || choice.count <= 0) continue;
          byType[choice.type] = (byType[choice.type] ?? 0) + choice.count;
          aggregate[choice.type] = (aggregate[choice.type] ?? 0) + choice.count;
        }
        normalizedParticipants.push({ participant, units: byType });
      }
      const totalUnits = Object.values(aggregate).reduce((sum, count) => sum + count, 0);
      if (totalUnits <= 0) {
        await tx.rallyAttack.update({ where: { id: fresh.id }, data: { status: 'CANCELLED' } });
        return { state: 'cancelled' };
      }

      const speed = Math.min(...Object.keys(aggregate).map((type) => getUnitStats(type as any, 1, creator.techBonuses).speed));
      const target = targetCity ?? targetCamp;
      const terrainSnapshot = await calculateWorldMovementTerrainProfile(creator.worldId, { x: creator.posX, y: creator.posY }, { x: target.posX, y: target.posY });
      const travelSeconds = calculateTravelTimeWithMultiplier(creator.posX, creator.posY, target.posX, target.posY, speed || 60, terrainSnapshot.speedMultiplier);
      const arrivesAt = new Date(now.getTime() + travelSeconds * 1000);

      // Profiles exist for city owners by migration, but upsert here also covers
      // players created while a world is already running.
      const attackingUserIds = new Set([creator.userId, ...participants.map((p: any) => p.userId)]);
      if (targetCity) {
        for (const userId of attackingUserIds) {
          const city = participantCities.find((row: any) => row.userId === userId) ?? (creator.userId === userId ? creator : null);
          const joinedAt = city?.createdAt ?? now;
          await tx.playerWorldProfile.upsert({
            where: { userId_worldId: { userId, worldId: creator.worldId } },
            create: { userId, worldId: creator.worldId, joinedAt, initialShieldUntil: new Date(new Date(joinedAt).getTime() + 7 * 24 * 60 * 60 * 1000) },
            update: {},
          });
        }
      }

      for (const { participant, units } of normalizedParticipants) {
        for (const [type, count] of Object.entries(units)) {
          const changed = await tx.cityUnit.updateMany({
            where: { cityId: participant.cityId, type, count: { gte: count } },
            data: { count: { decrement: count } },
          });
          if (!changed.count) throw new Error('RALLY_INSUFFICIENT_UNITS');
          await tx.cityUnit.deleteMany({ where: { cityId: participant.cityId, type, count: 0 } });
        }
      }

      const units = Object.entries(aggregate).filter(([, count]) => count > 0).map(([type, count]) => ({ type, count }));
      let operationId: string;
      if (targetCity) {
        operationId = crypto.randomUUID();
        await tx.battle.create({ data: {
          id: operationId,
          attackerCityId: creator.id,
          defenderCityId: targetCity.id,
          rallyId: fresh.id,
          units,
          status: 'MARCHING',
          startedAt: now,
          arrivesAt,
          terrainSnapshot,
        } });
        for (const userId of attackingUserIds) {
          await tx.playerWorldProfile.updateMany({ where: { userId, worldId: creator.worldId, shieldBrokenAt: null }, data: { shieldBrokenAt: now } });
        }
      } else {
        operationId = crypto.randomUUID();
        await tx.barbarianBattle.create({ data: {
          id: operationId,
          attackerCityId: creator.id,
          targetCampId: targetCamp!.id,
          units,
          status: 'MARCHING',
          startedAt: now,
          arrivesAt,
          terrainSnapshot,
        } });
      }
      await tx.rallyAttack.update({ where: { id: fresh.id }, data: { status: 'LAUNCHED' } });
      return { state: 'launched', operationId, arrivesAt, participants, targetType: targetCity ? 'player' : 'camp' };
    });
  } catch (error: any) {
    if (error?.message !== 'RALLY_INSUFFICIENT_UNITS') throw error;
    await prisma.rallyAttack.updateMany({ where: { id: rally.id, status: 'OPEN' }, data: { status: 'CANCELLED' } });
    launchResult = { state: 'cancelled', reason: 'insufficient_units' };
  }

  if (launchResult?.state !== 'launched') return;
  for (const participant of launchResult.participants) {
    await db.from(COLLECTIONS.NOTIFICATIONS).insert({
      id: crypto.randomUUID(),
      userId: participant.userId,
      type: 'RALLY_LAUNCHED',
      message: 'El rally ha sido lanzado. Las tropas están en marcha.',
      payload: { rallyId: rally.id, operationId: launchResult.operationId },
      createdAt: new Date().toISOString(),
      read: false,
    });
  }
  console.log(`🚩 Rally ${rally.id} launched → ${launchResult.targetType} battle ${launchResult.operationId} arrives at ${launchResult.arrivesAt.toISOString()}`);
}
