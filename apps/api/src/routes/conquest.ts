import { Hono } from 'hono';
import { requireMatecitoAuth } from '../infrastructure/authMiddleware.js';
import { db, COLLECTIONS } from '../infrastructure/matecito.js';
import { createNotification } from './notifications.js';
import { createActivityFeedEntry } from './activityFeed.js';
import { unlockAchievement } from './achievements.js';
import { CITY_RECOVERY_SHIELD_HOURS } from '../domain/playerWorldProfiles.js';
import { prisma } from '@etheria/database';

const genId = () => crypto.randomUUID();

export const conquestRouter = new Hono();

const WINS_REQUIRED = 3;

export type ConquestRecovery = {
  attackerCityId: string;
  defenderCityId: string;
  recoveryUntil: Date;
};

/** Update conquest progress in the battle-resolution transaction. */
export async function recordConquestOutcomeTx(
  tx: any,
  attackerCityId: string,
  defenderCityId: string,
  attackerWon: boolean,
  now: Date,
): Promise<{ wins: number; recovery: ConquestRecovery | null }> {
  const where = { attackerCityId_defenderCityId: { attackerCityId, defenderCityId } };
  if (!attackerWon) {
    const current = await tx.cityConquestProgress.findUnique({ where, select: { id: true, wins: true } });
    if (current?.wins) await tx.cityConquestProgress.update({ where: { id: current.id }, data: { wins: 0, updatedAt: now } });
    return { wins: 0, recovery: null };
  }

  // Increment is a database-side operation, serialized by the unique row.
  const progress = await tx.cityConquestProgress.upsert({
    where,
    create: { id: crypto.randomUUID(), attackerCityId, defenderCityId, wins: 1, winsRequired: WINS_REQUIRED, updatedAt: now },
    update: { wins: { increment: 1 }, updatedAt: now },
    select: { id: true, wins: true },
  });
  if (progress.wins < WINS_REQUIRED) return { wins: progress.wins, recovery: null };

  const recoveryUntil = new Date(now.getTime() + CITY_RECOVERY_SHIELD_HOURS * 60 * 60 * 1000);
  await tx.cityConquestProgress.update({ where: { id: progress.id }, data: { wins: 0, updatedAt: now } });
  await tx.city.update({ where: { id: defenderCityId }, data: { shieldExpiresAt: recoveryUntil } });
  return { wins: 0, recovery: { attackerCityId, defenderCityId, recoveryUntil } };
}

export async function publishConquestRecovery(recovery: ConquestRecovery) {
  const [attacker, defender] = await Promise.all([
    db.from(COLLECTIONS.CITIES).eq('id', recovery.attackerCityId).getFirst() as any,
    db.from(COLLECTIONS.CITIES).eq('id', recovery.defenderCityId).getFirst() as any,
  ]);
  if (!defender.data) return;
  await createNotification(
    defender.data.userId,
    'UNDER_ATTACK',
    'Escudo de recuperación activado',
    `${defender.data.name} recibió 24 horas de protección tras resistir tres ataques de ${attacker.data?.name ?? 'un enemigo'}.`,
    { attackerCityId: recovery.attackerCityId, defenderCityId: recovery.defenderCityId, recoveryUntil: recovery.recoveryUntil.toISOString() },
  );
  await createActivityFeedEntry('CITY_RECOVERY_SHIELD', attacker.data?.name ?? 'Ciudad', recovery.attackerCityId, {
    defenderName: defender.data.name,
    defenderCityId: recovery.defenderCityId,
    recoveryUntil: recovery.recoveryUntil.toISOString(),
  });
  if (attacker.data?.userId) unlockAchievement(attacker.data.userId, 'city_conqueror').catch(() => {});
}

// Called internally when a battle is won
export async function recordConquestWin(attackerCityId: string, defenderCityId: string) {
  const result = await prisma.$transaction((tx: any) => recordConquestOutcomeTx(tx, attackerCityId, defenderCityId, true, new Date()));
  if (result.recovery) await publishConquestRecovery(result.recovery);
  return { conquered: false, recoveryUntil: result.recovery?.recoveryUntil.toISOString() ?? null, wins: result.wins };
}

// Called internally when defender wins
export async function recordConquestDefeat(attackerCityId: string, defenderCityId: string) {
  await prisma.$transaction((tx: any) => recordConquestOutcomeTx(tx, attackerCityId, defenderCityId, false, new Date()));
}

conquestRouter.get('/status/:cityId', requireMatecitoAuth(), async (c) => {
  const userId = c.get('userId');
  const cityId = c.req.param('cityId');

  const cityRes = await db.from(COLLECTIONS.CITIES).eq('id', cityId).getFirst() as any;
  if (!cityRes.data || cityRes.data.userId !== userId) return c.json({ error: 'City not found' }, 404);

  const incomingRes = await db.from(COLLECTIONS.CITY_CONQUEST_PROGRESS)
    .eq('defenderCityId', cityId)
    .get() as any;

  const outgoingRes = await db.from(COLLECTIONS.CITY_CONQUEST_PROGRESS)
    .eq('attackerCityId', cityId)
    .get() as any;

  const enrichIncoming = await Promise.all((incomingRes.data ?? []).map(async (p: any) => {
    const attackerRes = await db.from(COLLECTIONS.CITIES).eq('id', p.attackerCityId).getFirst() as any;
    return { ...p, attackerName: attackerRes.data?.name };
  }));

  const enrichOutgoing = await Promise.all((outgoingRes.data ?? []).map(async (p: any) => {
    const defenderRes = await db.from(COLLECTIONS.CITIES).eq('id', p.defenderCityId).getFirst() as any;
    return { ...p, defenderName: defenderRes.data?.name };
  }));

  return c.json({
    incoming: enrichIncoming,
    outgoing: enrichOutgoing,
    winsRequired: WINS_REQUIRED,
  });
});
