import { prisma } from "@etheria/database";

type ActivityRow = {
  id: string;
  type: string;
  status: string;
  title: string;
  startedAt?: string;
  arrivesAt?: string;
  returnsAt?: string;
  launchAt?: string;
};

/** Personal, permission-safe activity for the HUD. Unlike the public map feed,
 * this may include the user's own espionage and rally participation. */
export async function getPlayerWorldActivities(userId: string, worldId: string): Promise<ActivityRow[]> {
  const cities = await prisma.city.findMany({
    where: { userId, worldId },
    select: { id: true, name: true },
  });
  if (!cities.length) return [];
  const cityIds = cities.map((city) => city.id);
  const cityById = new Map(cities.map((city) => [city.id, city.name]));
  const [camps, battles, barbarianBattles, barbarianRaids, caravans, espionage, rallies] = await Promise.all([
    prisma.barbarianCamp.findMany({ where: { worldId }, select: { id: true, name: true } }),
    prisma.battle.findMany({
      where: { status: { in: ["MARCHING", "RETURNING"] }, OR: [{ attackerCityId: { in: cityIds } }, { defenderCityId: { in: cityIds } }] },
      select: { id: true, attackerCityId: true, defenderCityId: true, status: true, startedAt: true, arrivesAt: true, returnsAt: true },
    }),
    prisma.barbarianBattle.findMany({
      where: { attackerCityId: { in: cityIds }, status: { in: ["MARCHING", "RETURNING"] } },
      select: { id: true, attackerCityId: true, targetCampId: true, status: true, startedAt: true, arrivesAt: true, returnsAt: true },
    }),
    prisma.barbarianAttack.findMany({
      where: { targetCityId: { in: cityIds }, status: { in: ["MARCHING", "RETURNING"] } },
      select: { id: true, campId: true, targetCityId: true, status: true, startedAt: true, arrivesAt: true, returnsAt: true },
    }),
    prisma.tradeCaravan.findMany({
      where: { status: { in: ["MARCHING", "RETURNING"] }, OR: [{ senderCityId: { in: cityIds } }, { recipientCityId: { in: cityIds } }] },
      select: { id: true, senderCityId: true, recipientCityId: true, status: true, startedAt: true, arrivesAt: true, returnsAt: true },
    }),
    prisma.espionageMission.findMany({
      where: { spyCityId: { in: cityIds }, status: "TRAVELING" },
      select: { id: true, spyCityId: true, targetCityId: true, startedAt: true, arrivesAt: true },
    }),
    prisma.rallyAttack.findMany({
      where: {
        status: { in: ["OPEN", "LAUNCHED"] },
        OR: [{ createdByCityId: { in: cityIds } }, { participants: { some: { cityId: { in: cityIds } } } }],
      },
      select: { id: true, createdByCityId: true, targetCityId: true, targetCampId: true, launchAt: true, status: true, createdAt: true },
    }),
  ]);
  const campById = new Map(camps.map((camp) => [camp.id, camp.name]));
  const referencedCityIds = new Set<string>(cityIds);
  for (const battle of battles) { referencedCityIds.add(battle.attackerCityId); referencedCityIds.add(battle.defenderCityId); }
  for (const caravan of caravans) { referencedCityIds.add(caravan.senderCityId); referencedCityIds.add(caravan.recipientCityId); }
  for (const mission of espionage) { referencedCityIds.add(mission.spyCityId); referencedCityIds.add(mission.targetCityId); }
  for (const rally of rallies) if (rally.targetCityId) referencedCityIds.add(rally.targetCityId);
  const referencedCities = await prisma.city.findMany({ where: { id: { in: [...referencedCityIds] }, worldId }, select: { id: true, name: true } });
  for (const entry of referencedCities) cityById.set(entry.id, entry.name);
  const unknown = "Destino desconocido";
  const rows: ActivityRow[] = [];
  for (const battle of battles) {
    const outgoing = cityById.has(battle.attackerCityId);
    rows.push({
      id: battle.id,
      type: "ATTACK",
      status: battle.status,
      title: outgoing
        ? `Ataque · ${cityById.get(battle.attackerCityId) ?? unknown} → ${cityById.get(battle.defenderCityId) ?? unknown}`
        : `Defensa · ${cityById.get(battle.defenderCityId) ?? unknown} contra ${cityById.get(battle.attackerCityId) ?? unknown}`,
      startedAt: battle.startedAt.toISOString(), arrivesAt: battle.arrivesAt.toISOString(), returnsAt: battle.returnsAt?.toISOString(),
    });
  }
  for (const battle of barbarianBattles) rows.push({
    id: battle.id, type: "BARBARIAN_ATTACK", status: battle.status,
    title: `Marcha bárbara · ${cityById.get(battle.attackerCityId) ?? unknown} → ${campById.get(battle.targetCampId) ?? unknown}`,
    startedAt: battle.startedAt.toISOString(), arrivesAt: battle.arrivesAt.toISOString(), returnsAt: battle.returnsAt?.toISOString(),
  });
  for (const raid of barbarianRaids) rows.push({
    id: raid.id, type: "BARBARIAN_RAID", status: raid.status,
    title: `Incursión bárbara · ${campById.get(raid.campId) ?? "Campamento"} → ${cityById.get(raid.targetCityId) ?? unknown}`,
    startedAt: raid.startedAt.toISOString(), arrivesAt: raid.arrivesAt.toISOString(), returnsAt: raid.returnsAt?.toISOString(),
  });
  for (const caravan of caravans) {
    const outgoing = cityById.has(caravan.senderCityId);
    rows.push({
      id: caravan.id, type: "TRADE", status: caravan.status,
      title: `${outgoing ? "Caravana enviada" : "Caravana recibida"} · ${cityById.get(outgoing ? caravan.recipientCityId : caravan.senderCityId) ?? unknown}`,
      startedAt: caravan.startedAt.toISOString(), arrivesAt: caravan.arrivesAt.toISOString(), returnsAt: caravan.returnsAt?.toISOString(),
    });
  }
  for (const mission of espionage) rows.push({
    id: mission.id, type: "ESPIONAGE", status: "MARCHING",
    title: `Espionaje · ${cityById.get(mission.spyCityId) ?? unknown} → ${cityById.get(mission.targetCityId) ?? unknown}`,
    startedAt: mission.startedAt.toISOString(), arrivesAt: mission.arrivesAt.toISOString(),
  });
  for (const rally of rallies) {
    const target = rally.targetCityId
      ? cityById.get(rally.targetCityId) ?? unknown
      : campById.get(rally.targetCampId ?? "") ?? "Campamento bárbaro";
    rows.push({
      id: rally.id, type: "RALLY", status: rally.status,
      title: `${rally.status === "LAUNCHED" ? "Rally lanzado" : "Rally aliado"} · ${target}`,
      startedAt: rally.createdAt.toISOString(), launchAt: rally.launchAt.toISOString(), arrivesAt: rally.launchAt.toISOString(),
    });
  }
  return rows.sort((a, b) => new Date(a.arrivesAt ?? a.launchAt ?? 0).getTime() - new Date(b.arrivesAt ?? b.launchAt ?? 0).getTime());
}
