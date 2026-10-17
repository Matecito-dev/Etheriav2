import { prisma } from "@etheria/database";

export const INITIAL_WORLD_SHIELD_DAYS = 7;
export const CITY_RECOVERY_SHIELD_HOURS = 24;

export const PLAYER_WORLD_COUNTERS = [
  "pvpWins", "pvpLosses", "pvpUnitsKilled", "pvpUnitsLost",
  "defenseWins", "defenseLosses", "defenseUnitsKilled", "defenseUnitsLost",
  "caravansDelivered", "marketOffersAccepted", "resourcesSent", "resourcesReceived",
  "pveWins", "pveLosses", "pveCampWins", "pveBotWins", "pveUnitsKilled", "pveUnitsLost",
  "citiesFounded", "buildingLevelsGained", "technologiesCompleted",
  "botWins", "botLosses", "botUnitsKilled", "botUnitsLost",
] as const;

export type PlayerWorldCounter = typeof PLAYER_WORLD_COUNTERS[number];
export type PlayerWorldDeltas = Partial<Record<PlayerWorldCounter, number>>;
export type PlayerWorldEventInput = {
  sourceKey: string;
  userId: string;
  worldId: string;
  type: string;
  deltas: PlayerWorldDeltas;
};

const allowedCounters = new Set<string>(PLAYER_WORLD_COUNTERS);
const dbClient = prisma as any;

function asDate(value: Date | string | null | undefined, fallback: Date) {
  if (!value) return fallback;
  const date = value instanceof Date ? value : new Date(value);
  return Number.isNaN(date.getTime()) ? fallback : date;
}

export async function ensurePlayerWorldProfile(userId: string, worldId: string, joinedAtHint?: Date | string) {
  const existing = await dbClient.playerWorldProfile.findUnique({ where: { userId_worldId: { userId, worldId } } });
  if (existing) return existing;

  const oldestCity = await dbClient.city.findFirst({
    where: { userId, worldId },
    orderBy: [{ createdAt: "asc" }, { id: "asc" }],
    select: { createdAt: true },
  });
  const joinedAt = asDate(oldestCity?.createdAt ?? joinedAtHint, new Date());
  const initialShieldUntil = new Date(joinedAt.getTime() + INITIAL_WORLD_SHIELD_DAYS * 24 * 60 * 60 * 1000);
  return dbClient.playerWorldProfile.upsert({
    where: { userId_worldId: { userId, worldId } },
    create: { userId, worldId, joinedAt, initialShieldUntil },
    update: {},
  });
}

export async function getPlayerWorldProfile(userId: string, worldId: string, tx: any = dbClient) {
  return tx.playerWorldProfile.findUnique({ where: { userId_worldId: { userId, worldId } } });
}

export async function isInitialWorldShieldActive(userId: string, worldId: string, now = new Date(), tx: any = dbClient) {
  const profile = await getPlayerWorldProfile(userId, worldId, tx);
  return !!profile && !profile.shieldBrokenAt && profile.initialShieldUntil > now;
}

export async function isCityProtected(city: { id: string; userId: string; worldId: string; shieldExpiresAt?: Date | string | null }, now = new Date(), tx: any = dbClient) {
  const cityRecoveryActive = !!city.shieldExpiresAt && asDate(city.shieldExpiresAt, new Date(0)) > now;
  if (cityRecoveryActive) return true;
  return isInitialWorldShieldActive(city.userId, city.worldId, now, tx);
}

export async function breakInitialWorldShieldTx(tx: any, userId: string, worldId: string, now = new Date()) {
  await tx.playerWorldProfile.updateMany({
    where: { userId, worldId, shieldBrokenAt: null },
    data: { shieldBrokenAt: now },
  });
}

export async function recordPlayerWorldEventsTx(tx: any, events: PlayerWorldEventInput[], now = new Date()) {
  for (const event of events) {
    if (!event.sourceKey || !event.userId || !event.worldId) throw new Error("Competitive events require source, player and world IDs");
    const deltas = Object.fromEntries(Object.entries(event.deltas)
      .filter(([key, value]) => allowedCounters.has(key) && Number.isSafeInteger(value) && Number(value) > 0)
      .map(([key, value]) => [key, { increment: Number(value) }]));
    await tx.playerWorldEvent.create({
      data: {
        sourceKey: event.sourceKey,
        userId: event.userId,
        worldId: event.worldId,
        type: event.type,
        deltas: event.deltas as any,
        createdAt: now,
      },
    });
    if (Object.keys(deltas).length > 0) {
      await tx.playerWorldProfile.update({
        where: { userId_worldId: { userId: event.userId, worldId: event.worldId } },
        data: { ...deltas, updatedAt: now },
      });
    }
  }
}

export async function recordPlayerWorldEvents(events: PlayerWorldEventInput[], now = new Date()) {
  if (events.length === 0) return { recorded: 0, duplicate: false };
  for (const event of events) await ensurePlayerWorldProfile(event.userId, event.worldId, now);

  try {
    await dbClient.$transaction((tx: any) => recordPlayerWorldEventsTx(tx, events, now));
    return { recorded: events.length, duplicate: false };
  } catch (error: any) {
    if (error?.code === "P2002") return { recorded: 0, duplicate: true };
    throw error;
  }
}

export function sumUnitCounts(units: Record<string, number> | null | undefined) {
  return Object.values(units ?? {}).reduce((sum, count) => sum + Math.max(0, Math.floor(Number(count) || 0)), 0);
}

export function sumResourceAmounts(resources: Record<string, unknown> | null | undefined) {
  return ["gold", "wood", "stone", "food"].reduce((sum, key) => sum + Math.max(0, Math.floor(Number(resources?.[key]) || 0)), 0);
}

export function calculateProtectedLootAmounts(
  baseLoot: Record<string, number>,
  city: Record<string, any>,
  multiplier = 1,
) {
  const result: Record<string, number> = { gems: 0 };
  for (const resource of ["gold", "wood", "stone", "food"] as const) {
    const stock = Math.max(0, Number(city[resource]) || 0);
    const capacity = Math.max(0, Number(city[`max${resource[0].toUpperCase()}${resource.slice(1)}`]) || 0);
    const reserve = Math.min(stock, Math.floor(capacity * 0.2));
    const scaledLoot = Math.floor(Math.max(0, Number(baseLoot[resource]) || 0) * Math.max(0, multiplier));
    result[resource] = Math.min(scaledLoot, Math.max(0, stock - reserve));
  }
  return result;
}
