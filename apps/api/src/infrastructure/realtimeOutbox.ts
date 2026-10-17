export type RealtimeEventWrite = {
  sourceKey: string;
  type: string;
  worldId?: string | null;
  cityId?: string | null;
  targetUserIds?: string[];
  allianceId?: string | null;
  channel?: string | null;
  regionKey?: string | null;
  isPublic?: boolean;
  payload: Record<string, unknown>;
  occurredAt?: Date;
};

/** Write a durable event in the same Prisma transaction as the game action. */
export async function enqueueRealtimeEventTx(tx: any, event: RealtimeEventWrite): Promise<void> {
  const data = {
    sourceKey: event.sourceKey,
    type: event.type,
    worldId: event.worldId ?? null,
    cityId: event.cityId ?? null,
    targetUserIds: [...new Set(event.targetUserIds ?? [])],
    allianceId: event.allianceId ?? null,
    channel: event.channel ?? null,
    regionKey: event.regionKey ?? null,
    isPublic: event.isPublic ?? false,
    payload: event.payload,
    occurredAt: event.occurredAt ?? new Date(),
  };
  await tx.realtimeOutboxEvent.upsert({
    where: { sourceKey: event.sourceKey },
    create: data,
    update: {},
  });
}

