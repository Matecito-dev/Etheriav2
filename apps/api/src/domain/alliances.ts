import { prisma } from "@etheria/database";
import { db, COLLECTIONS } from '../infrastructure/matecito.js';

const prismaClient = prisma as any;

export async function resolveUserWorldId(userId: string, requestedWorldId?: string | null) {
  const city = requestedWorldId
    ? await prismaClient.city.findFirst({ where: { userId, worldId: requestedWorldId }, orderBy: { createdAt: "asc" }, select: { worldId: true } })
    : await prismaClient.city.findFirst({ where: { userId }, orderBy: { createdAt: "asc" }, select: { worldId: true } });
  return city?.worldId ?? null;
}

export async function getAllianceMembershipForUser(userId: string, requestedWorldId?: string | null) {
  const worldId = await resolveUserWorldId(userId, requestedWorldId);
  if (!worldId) return null;
  const membershipRes = await db.from(COLLECTIONS.ALLIANCE_MEMBERS)
    .eq('userId', userId).eq('worldId', worldId).getFirst() as any;
  const membership = membershipRes.data ?? null;
  if (!membership) return null;

  const allianceRes = await db.from(COLLECTIONS.ALLIANCES).eq('id', membership.allianceId).getFirst() as any;
  return { ...membership, alliance: allianceRes.data ?? null };
}

export async function getUserProfile(userId: string) {
  const profileRes = await db.from(COLLECTIONS.USERS).eq('id', userId).getFirst() as any;
  return profileRes.data ?? null;
}

export async function createAllianceForUser(input: { userId: string; worldId?: string; name: string; tag: string }) {
  const gate = await canUseAllianceCenter(input.userId, input.worldId);
  if (!gate.allowed) return { error: gate.reason ?? 'Alliance Center level 5 required' as const };
  const worldId = gate.city.worldId as string;
  const existingMembership = await getAllianceMembershipForUser(input.userId, worldId);
  if (existingMembership) return { error: 'User already belongs to an alliance in this world' as const };

  const duplicate = await db.from(COLLECTIONS.ALLIANCES).eq('tag', input.tag.toUpperCase()).eq('worldId', worldId).getFirst() as any;
  if (duplicate.data) return { error: 'Alliance tag already exists' as const };

  const now = new Date().toISOString();
  const allianceId = crypto.randomUUID();
  await db.from(COLLECTIONS.ALLIANCES).insert({
    id: allianceId,
    name: input.name.trim(),
    tag: input.tag.trim().toUpperCase(),
    ownerUserId: input.userId,
    worldId,
    createdAt: now,
    updatedAt: now,
  });

  await db.from(COLLECTIONS.ALLIANCE_MEMBERS).insert({
    id: crypto.randomUUID(),
    allianceId,
    userId: input.userId,
    worldId,
    role: 'LEADER',
    createdAt: now,
  });

  return { allianceId, membership: await getAllianceMembershipForUser(input.userId, worldId) };
}

export async function canUseAllianceCenter(userId: string, requestedWorldId?: string) {
  const city = requestedWorldId
    ? await prismaClient.city.findFirst({ where: { userId, worldId: requestedWorldId }, orderBy: { createdAt: "asc" } })
    : await prismaClient.city.findFirst({ where: { userId }, orderBy: { createdAt: "asc" } });
  if (!city) return { allowed: false, reason: 'City not found in this world', city: null as any };
  const buildingRes = await db.from(COLLECTIONS.BUILDINGS).eq('cityId', city.id).eq('type', 'ALLIANCE_CENTER').getFirst() as any;
  const level = Number(buildingRes.data?.level ?? 0);
  return { allowed: level >= 5, reason: level >= 5 ? null : 'Alliance Center level 5 required', city };
}

export function canManageAlliance(role: string | null | undefined) {
  return role === 'LEADER' || role === 'OFFICER' || role === 'DIPLOMAT';
}

export function canEditAllianceForum(role: string | null | undefined) {
  return role === 'LEADER' || role === 'OFFICER';
}

export async function joinAlliance(input: { userId: string; allianceId: string; worldId?: string }) {
  const allianceRes = await db.from(COLLECTIONS.ALLIANCES).eq('id', input.allianceId).getFirst() as any;
  const alliance = allianceRes.data;
  if (!alliance) return { error: 'Alliance not found' as const };
  if (input.worldId && input.worldId !== alliance.worldId) return { error: 'Alliance belongs to another world' as const };
  const worldId = await resolveUserWorldId(input.userId, alliance.worldId);
  if (!worldId) return { error: 'You need a city in this world to join this alliance' as const };
  const gate = await canUseAllianceCenter(input.userId, worldId);
  if (!gate.allowed) return { error: gate.reason ?? 'Alliance Center level 5 required' as const };
  const existingMembership = await getAllianceMembershipForUser(input.userId, worldId);
  if (existingMembership) return { error: 'User already belongs to an alliance in this world' as const };

  await db.from(COLLECTIONS.ALLIANCE_MEMBERS).insert({
    id: crypto.randomUUID(),
    allianceId: input.allianceId,
    userId: input.userId,
    worldId,
    role: 'MEMBER',
    createdAt: new Date().toISOString(),
  });

  return { membership: await getAllianceMembershipForUser(input.userId, worldId) };
}
