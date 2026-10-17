import type { Season, WorldSeasonState, WorldZone } from '@etheria/shared';
import { LOCAL_WORLD_ZONE_CONFIGS, resolveWorldZone } from './worldZoneConfigData.js';
import { getSeasonState } from './seasons.js';
import { getWorldConfig } from './worldConfig.js';
import { LOCAL_SEASON_CONFIG } from './seasonConfigData.js';
import { getActiveEventEffect } from '../routes/events.js';
import { getTerrainKindAtWorldPosition } from './worldTerrainRuntime.js';
import type { TerrainKind } from './worldTerrainConfigData.js';

export interface BaseProduction {
  goldPerHour: number;
  woodPerHour: number;
  stonePerHour: number;
  foodPerHour: number;
}

export interface EffectiveProductionResult {
  production: BaseProduction;
  seasonModifier: Record<string, number>;
  zoneModifier: Record<string, number>;
  terrainModifier: Record<string, number>;
  terrainKind: TerrainKind | null;
  totalMultiplier: Record<string, number>;
}

const NEUTRAL_TERRAIN_MODIFIER = { gold: 1, wood: 1, stone: 1, food: 1 };

function terrainProductionModifier(kind: TerrainKind | null) {
  switch (kind) {
    case 'FOREST': return { gold: 1, wood: 1.12, stone: 1, food: 1.02 };
    case 'TAIGA': return { gold: 1, wood: 1.10, stone: 1, food: 0.96 };
    case 'JUNGLE': return { gold: 1, wood: 1.10, stone: 1, food: 1.06 };
    case 'HILLS': return { gold: 1, wood: 1, stone: 1.12, food: 1 };
    case 'PLAINS': return { gold: 1, wood: 1, stone: 1, food: 1.10 };
    case 'SAVANNA': return { gold: 1.03, wood: 1, stone: 1, food: 1.07 };
    case 'DESERT': return { gold: 1.08, wood: 0.94, stone: 1.02, food: 0.92 };
    case 'SWAMP': return { gold: 1, wood: 1.04, stone: 1, food: 0.96 };
    case 'TUNDRA': return { gold: 1, wood: 0.96, stone: 1.04, food: 0.90 };
    case 'COAST': return { gold: 1.03, wood: 1, stone: 1, food: 1.06 };
    default: return NEUTRAL_TERRAIN_MODIFIER;
  }
}

export async function calculateEffectiveProduction(
  baseProduction: BaseProduction,
  options: {
    techBonuses?: Record<string, unknown>;
    allianceEffects?: any[];
    seasonState?: WorldSeasonState | null;
    cityPosX?: number;
    cityPosY?: number;
    worldId?: string | null;
  } = {}
): Promise<EffectiveProductionResult> {
  const {
    techBonuses,
    allianceEffects = [],
    seasonState,
    cityPosX = 0,
    cityPosY = 0,
    worldId,
  } = options;

  // Step 1: Start with base production
  let production = { ...baseProduction };

  // Step 2: Apply tech bonuses (keep precision, floor at the end)
  const resourceBonus = (techBonuses as any)?.resourceProdBonus ?? {};
  const allianceProductionBonus = allianceEffects
    .filter((effect: any) => effect.type === 'PEACE_PRODUCTION')
    .reduce((sum: number, effect: any) => sum + Number(effect.value ?? 0), 0);

  const bonusFor = (resource: string) =>
    (resourceBonus.all ?? 0) + (resourceBonus[resource] ?? 0) + allianceProductionBonus;

  let rawProduction = {
    goldPerHour: production.goldPerHour * (1 + bonusFor('gold')),
    woodPerHour: production.woodPerHour * (1 + bonusFor('wood')),
    stonePerHour: production.stonePerHour * (1 + bonusFor('stone')),
    foodPerHour: production.foodPerHour * (1 + bonusFor('food')),
  };

  // Step 3: Apply season modifier
  const seasonModifier: Record<string, number> = { gold: 1, wood: 1, stone: 1, food: 1 };
  if (seasonState && seasonState.intensity > 0) {
    const season = seasonState.currentSeason as Season;
    const intensity = seasonState.intensity;

    // Season effects on resources loaded from config
    const effects = LOCAL_SEASON_CONFIG.resourceModifiers[season] ?? {};
    for (const [resource, baseMod] of Object.entries(effects)) {
      seasonModifier[resource] = 1 + baseMod * intensity;
    }
  }

  rawProduction = {
    goldPerHour: rawProduction.goldPerHour * seasonModifier.gold,
    woodPerHour: rawProduction.woodPerHour * seasonModifier.wood,
    stonePerHour: rawProduction.stonePerHour * seasonModifier.stone,
    foodPerHour: rawProduction.foodPerHour * seasonModifier.food,
  };

  // Step 4: Apply geographic zone modifier
  const zoneModifier: Record<string, number> = { gold: 1, wood: 1, stone: 1, food: 1 };
  if (cityPosX !== 0 || cityPosY !== 0 || worldId) {
    const worldConfig = await getWorldConfig(worldId ?? undefined);
    const zone = resolveWorldZone(cityPosX, cityPosY, worldConfig.map.width, worldConfig.map.height);
    const resourceMods = zone.resourceModifiers ?? {};

    for (const [resource, mod] of Object.entries(resourceMods)) {
      zoneModifier[resource] = 1 + mod;
    }
  }

  const terrainKind = worldId
    ? await getTerrainKindAtWorldPosition(worldId, cityPosX, cityPosY)
    : null;
  const terrainModifier = terrainProductionModifier(terrainKind);

  rawProduction = {
    goldPerHour: rawProduction.goldPerHour * zoneModifier.gold * terrainModifier.gold,
    woodPerHour: rawProduction.woodPerHour * zoneModifier.wood * terrainModifier.wood,
    stonePerHour: rawProduction.stonePerHour * zoneModifier.stone * terrainModifier.stone,
    foodPerHour: rawProduction.foodPerHour * zoneModifier.food * terrainModifier.food,
  };

  // Step 5: Apply daily event production multiplier
  const eventEffect = getActiveEventEffect();
  if (eventEffect?.type === 'PRODUCTION_MULTIPLIER') {
    const m = eventEffect.value;
    rawProduction = {
      goldPerHour: rawProduction.goldPerHour * m,
      woodPerHour: rawProduction.woodPerHour * m,
      stonePerHour: rawProduction.stonePerHour * m,
      foodPerHour: rawProduction.foodPerHour * m,
    };
  }

  // Step 6: Floor once at the end and ensure non-negative
  production = {
    goldPerHour: Math.max(0, Math.floor(rawProduction.goldPerHour)),
    woodPerHour: Math.max(0, Math.floor(rawProduction.woodPerHour)),
    stonePerHour: Math.max(0, Math.floor(rawProduction.stonePerHour)),
    foodPerHour: Math.max(0, Math.floor(rawProduction.foodPerHour)),
  };

  // Calculate total multiplier for transparency
  const totalMultiplier: Record<string, number> = {
    gold: seasonModifier.gold * zoneModifier.gold * terrainModifier.gold,
    wood: seasonModifier.wood * zoneModifier.wood * terrainModifier.wood,
    stone: seasonModifier.stone * zoneModifier.stone * terrainModifier.stone,
    food: seasonModifier.food * zoneModifier.food * terrainModifier.food,
  };

  return { production, seasonModifier, zoneModifier, terrainModifier, terrainKind, totalMultiplier };
}

export async function getCityEffectiveProduction(
  city: {
    posX: number;
    posY: number;
    techBonuses?: any;
    userId?: string;
    worldId?: string;
  },
  baseProduction: BaseProduction
): Promise<EffectiveProductionResult> {
  const seasonState = await getSeasonState(city.worldId);

  let allianceEffects: any[] = [];
  if (city.userId) {
    // Would need to import from alliances.ts, but to avoid circular deps
    // we fetch directly here
    const { db, COLLECTIONS } = await import('../infrastructure/matecito.js');
    const membershipRes = await db.from(COLLECTIONS.ALLIANCE_MEMBERS)
      .eq('userId', city.userId).eq('worldId', city.worldId ?? 'default').getFirst() as any;
    if (membershipRes.data?.allianceId) {
      const effectsRes = await db.from(COLLECTIONS.ALLIANCE_EFFECTS).eq('allianceId', membershipRes.data.allianceId).get() as any;
      const now = Date.now();
      allianceEffects = (effectsRes.data ?? []).filter((effect: any) => !effect.expiresAt || new Date(effect.expiresAt).getTime() > now);
    }
  }

  return calculateEffectiveProduction(baseProduction, {
    techBonuses: city.techBonuses,
    allianceEffects,
    seasonState,
    cityPosX: city.posX,
    cityPosY: city.posY,
    worldId: city.worldId,
  });
}
