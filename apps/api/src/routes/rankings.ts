import { Hono } from 'hono';
import { requireMatecitoAuth } from '../infrastructure/authMiddleware.js';
import { prisma } from '@etheria/database';
import { getCityPowerMap } from '../domain/cityPower.js';

export const rankingsRouter = new Hono();

const categories = ['military', 'defense', 'commerce', 'pve', 'development', 'power'] as const;
type RankingCategory = typeof categories[number];
const primaryByCategory: Record<RankingCategory, string> = {
  military: 'pvpWins',
  defense: 'defenseWins',
  commerce: 'commerceTransactions',
  pve: 'pveWins',
  development: 'developmentProgress',
  power: 'power',
};
const prismaClient = prisma as any;

async function resolveWorldId(userId: string, requestedWorldId?: string | null, cityId?: string | null) {
  if (cityId) {
    const selected = await prisma.city.findUnique({ where: { id: cityId }, select: { userId: true, worldId: true } });
    if (!selected || selected.userId !== userId) return { worldId: null, error: 'City not found' };
    if (requestedWorldId && selected.worldId !== requestedWorldId) return { worldId: null, error: 'City is outside the requested world' };
    return { worldId: selected.worldId, error: null };
  }
  if (requestedWorldId) {
    const ownCity = await prisma.city.findFirst({ where: { userId, worldId: requestedWorldId }, select: { id: true } });
    if (!ownCity) return { worldId: null, error: 'You do not have a city in this world' };
    return { worldId: requestedWorldId, error: null };
  }
  const oldestCity = await prisma.city.findFirst({ where: { userId }, orderBy: [{ createdAt: 'asc' }, { id: 'asc' }], select: { worldId: true } });
  return { worldId: oldestCity?.worldId ?? null, error: oldestCity ? null : 'City not found' };
}

async function getWorldRows(worldId: string, category: RankingCategory, includeBots = false, requesterId?: string) {
  const profiles = await prismaClient.playerWorldProfile.findMany({
    where: { worldId, user: { isBot: includeBots } },
    include: { user: { select: { id: true, name: true, heraldry: true, isBot: true } } },
  });
  const userIds = profiles.map((profile: any) => profile.userId);
  const [cities, memberships] = await Promise.all([
    prisma.city.findMany({
      where: { worldId, userId: { in: userIds } },
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    }),
    userIds.length ? prisma.allianceMember.findMany({
      where: { worldId, userId: { in: userIds } },
      include: { alliance: { select: { id: true, name: true, tag: true } } },
    }) : Promise.resolve([]),
  ]);
  const cityByUser = new Map<string, any[]>();
  const powerByUser = new Map<string, number>();
  const powerByCity = await getCityPowerMap(cities.map((city: any) => city.id));
  for (const city of cities as any[]) {
    const list = cityByUser.get(city.userId) ?? [];
    list.push(city);
    cityByUser.set(city.userId, list);
    powerByUser.set(city.userId, (powerByUser.get(city.userId) ?? 0) + (powerByCity.get(city.id)?.total ?? 0));
  }
  const membershipByUser = new Map((memberships as any[]).map((membership) => [membership.userId, membership]));
  const rows = (profiles as any[]).map((profile) => {
    const playerCities = cityByUser.get(profile.userId) ?? [];
    const stats = {
      pvpWins: profile.pvpWins,
      pvpLosses: profile.pvpLosses,
      pvpUnitsKilled: profile.pvpUnitsKilled,
      pvpUnitsLost: profile.pvpUnitsLost,
      defenseWins: profile.defenseWins,
      defenseLosses: profile.defenseLosses,
      defenseUnitsKilled: profile.defenseUnitsKilled,
      defenseUnitsLost: profile.defenseUnitsLost,
      caravansDelivered: profile.caravansDelivered,
      marketOffersAccepted: profile.marketOffersAccepted,
      resourcesSent: profile.resourcesSent,
      resourcesReceived: profile.resourcesReceived,
      pveWins: profile.pveWins,
      pveLosses: profile.pveLosses,
      pveCampWins: profile.pveCampWins,
      pveBotWins: profile.pveBotWins,
      pveUnitsKilled: profile.pveUnitsKilled,
      pveUnitsLost: profile.pveUnitsLost,
      citiesFounded: profile.citiesFounded,
      buildingLevelsGained: profile.buildingLevelsGained,
      technologiesCompleted: profile.technologiesCompleted,
    };
    const power = powerByUser.get(profile.userId) ?? 0;
    const commerceTransactions = stats.caravansDelivered + stats.marketOffersAccepted;
    const developmentProgress = stats.citiesFounded + stats.buildingLevelsGained + stats.technologiesCompleted;
    const primaryValue = category === 'power'
      ? power
      : category === 'commerce' ? commerceTransactions
        : category === 'development' ? developmentProgress
          : Number((stats as any)[primaryByCategory[category]] ?? 0);
    const membership: any = membershipByUser.get(profile.userId);
    const mainCity = playerCities[0] ?? null;
    return {
      userId: profile.userId,
      playerName: profile.user?.name ?? 'Comandante',
      heraldry: profile.user?.heraldry ?? null,
      isBot: profile.user?.isBot ?? false,
      cityId: mainCity?.id ?? null,
      cityName: mainCity?.name ?? null,
      cityCount: playerCities.length,
      power,
      primaryMetric: primaryByCategory[category],
      primaryValue,
      stats,
      alliance: membership?.alliance ? {
        id: membership.alliance.id,
        name: membership.alliance.name,
        tag: membership.alliance.tag,
      } : null,
      isMe: profile.userId === requesterId,
    };
  });
  rows.sort((a: any, b: any) => b.primaryValue - a.primaryValue || a.playerName.localeCompare(b.playerName) || a.userId.localeCompare(b.userId));
  return rows.map((row: any, index: number) => ({ rank: index + 1, ...row }));
}

rankingsRouter.get('/', requireMatecitoAuth(), async (c) => {
  const userId = c.get('userId');
  const requestedCategory = c.req.query('category') ?? 'power';
  if (!categories.includes(requestedCategory as RankingCategory)) return c.json({ error: 'Invalid ranking category', categories }, 400);
  const category = requestedCategory as RankingCategory;
  const resolved = await resolveWorldId(userId, c.req.query('worldId'), c.req.query('cityId'));
  if (!resolved.worldId) return c.json({ error: resolved.error ?? 'World not found' }, 403);
  const page = Math.max(1, Math.floor(Number(c.req.query('page') ?? 1) || 1));
  const limit = Math.min(100, Math.max(1, Math.floor(Number(c.req.query('limit') ?? 25) || 25)));
  const rows = await getWorldRows(resolved.worldId, category, false, userId);
  const start = (page - 1) * limit;
  return c.json({
    worldId: resolved.worldId,
    category,
    primaryMetric: primaryByCategory[category],
    rankings: rows.slice(start, start + limit),
    page,
    limit,
    total: rows.length,
    hasMore: start + limit < rows.length,
    nextPage: start + limit < rows.length ? page + 1 : null,
  });
});

rankingsRouter.get('/my-rank', requireMatecitoAuth(), async (c) => {
  const userId = c.get('userId');
  const requestedCategory = c.req.query('category') ?? 'power';
  if (!categories.includes(requestedCategory as RankingCategory)) return c.json({ error: 'Invalid ranking category', categories }, 400);
  const resolved = await resolveWorldId(userId, c.req.query('worldId'), c.req.query('cityId'));
  if (!resolved.worldId) return c.json({ error: resolved.error ?? 'World not found' }, 403);
  const rows = await getWorldRows(resolved.worldId, requestedCategory as RankingCategory, false, userId);
  const mine = rows.find((row: any) => row.userId === userId);
  return c.json({
    worldId: resolved.worldId,
    category: requestedCategory,
    rank: mine?.rank ?? 0,
    value: mine?.primaryValue ?? 0,
    primaryMetric: mine?.primaryMetric ?? primaryByCategory[requestedCategory as RankingCategory],
    power: mine?.power ?? 0,
    total: rows.length,
  });
});

/// Bot performance is intentionally separate from the human rankings.
rankingsRouter.get('/bots', requireMatecitoAuth(), async (c) => {
  const userId = c.get('userId');
  const resolved = await resolveWorldId(userId, c.req.query('worldId'), c.req.query('cityId'));
  if (!resolved.worldId) return c.json({ error: resolved.error ?? 'World not found' }, 403);
  const rows = await getWorldRows(resolved.worldId, 'pve', true, userId);
  const rankings = rows.map((row: any) => ({
    rank: row.rank,
    userId: row.userId,
    playerName: row.playerName,
    power: row.power,
    wins: row.stats.botWins,
    losses: row.stats.botLosses,
    unitsKilled: row.stats.botUnitsKilled,
    unitsLost: row.stats.botUnitsLost,
  })).sort((a: any, b: any) => b.wins - a.wins || b.power - a.power).map((row: any, index: number) => ({ ...row, rank: index + 1 }));
  return c.json({ worldId: resolved.worldId, classification: 'bots', rankings });
});
