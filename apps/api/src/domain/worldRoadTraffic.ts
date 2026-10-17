import { Prisma, prisma } from "@etheria/database";
import { ensureWorldTerrain } from "./worldTerrainRuntime.js";
import { worldTerrainKindAt } from "./worldMovementTerrain.js";
import type { TerrainCache } from "./worldTerrainBuilder.js";

export const WORLD_ROAD_TRAFFIC_CELL_SIZE = 300;
const PUBLICATION_DELAY_MS = 24 * 60 * 60 * 1000;
const MAX_EVENT_WEIGHT = 4;
const MAX_SEGMENT_INTENSITY = 100;
const MAX_EVENT_PATH_POINTS = 2_000;

export type TrafficPoint = { x: number; y: number };
export type TrafficKind = "TRADE" | "MILITARY";

export function trafficWeightFromUnits(value: unknown) {
  let count = 0;
  if (Array.isArray(value)) count = value.reduce<number>((sum, unit) => sum + Math.max(0, Number((unit as any)?.count) || 0), 0);
  else if (value && typeof value === "object") count = Object.values(value as Record<string, unknown>)
    .reduce<number>((sum, amount) => sum + Math.max(0, Number(amount) || 0), 0);
  return clamp(1 + Math.log2(Math.max(1, count)) / 5, 1, MAX_EVENT_WEIGHT);
}

export function trafficWeightFromResources(value: unknown) {
  const amount = value && typeof value === "object"
    ? Object.values(value as Record<string, unknown>).reduce<number>((sum, item) => sum + Math.max(0, Number(item) || 0), 0)
    : 0;
  return clamp(1 + Math.log10(Math.max(1, amount)) / 4, 1, MAX_EVENT_WEIGHT);
}

export function reverseWorldTrafficPath(value: unknown) {
  const path = normalizePath(value);
  return path.reverse();
}

/** Insert the hidden source event in the same transaction as the completed movement leg. */
export async function recordWorldRoadTrafficTx(tx: any, input: {
  worldId?: string | null;
  sourceKey: string;
  kind: TrafficKind;
  path: unknown;
  weight?: number;
  occurredAt: Date;
}) {
  if (!input.worldId || !input.sourceKey) return;
  const path = normalizePath(input.path);
  if (path.length < 2) return;
  await tx.worldRoadTrafficEvent.createMany({
    data: [{
      id: crypto.randomUUID(), worldId: input.worldId, sourceKey: input.sourceKey,
      kind: input.kind, path, weight: clamp(input.weight ?? 1, 1, MAX_EVENT_WEIGHT),
      releaseAt: new Date(input.occurredAt.getTime() + PUBLICATION_DELAY_MS),
    }],
    skipDuplicates: true,
  });
}

/** Fold a small bounded batch of released events into sparse, anonymous terrain cells. */
export async function processWorldRoadTraffic(now = new Date(), take = 4): Promise<number> {
  const due = await (prisma as any).worldRoadTrafficEvent.findMany({
    where: { processedAt: null, releaseAt: { lte: now } },
    orderBy: { releaseAt: "asc" },
    take: Math.max(1, Math.min(20, take)),
    select: { id: true, worldId: true, kind: true, path: true, weight: true, createdAt: true },
  });
  let processed = 0;
  for (const event of due) {
    try {
      const terrain = await ensureWorldTerrain(event.worldId);
      const contributions = sampleTrafficCells(terrain, normalizePath(event.path), event.kind, event.weight);
      await (prisma as any).$transaction(async (tx: any) => {
        const claimed = await tx.worldRoadTrafficEvent.updateMany({
          where: { id: event.id, processedAt: null, releaseAt: { lte: now } },
          data: { processedAt: now, path: Prisma.DbNull },
        });
        if (!claimed.count) return;
        await upsertTrafficSegments(tx, event.worldId, event.kind, contributions, event.createdAt);
      });
      processed++;
    } catch (error) {
      console.error("[world-road-traffic] event processing failed", event.id, error);
    }
  }
  return processed;
}

export async function loadWorldRoadTrafficViewport(worldId: string, bounds: {
  minX: number; minY: number; maxX: number; maxY: number;
}, width: number, height: number, now = new Date()) {
  if (!worldId || width <= 0 || height <= 0) return { revision: "0", segments: [] as TrafficViewportCell[] };
  if (![bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].every(Number.isFinite) ||
      bounds.maxX < -width / 2 || bounds.minX > width / 2 ||
      bounds.maxY < -height / 2 || bounds.minY > height / 2) {
    return { revision: "0", segments: [] as TrafficViewportCell[] };
  }
  const cellAt = (value: number, dimension: number) => Math.floor((value + dimension / 2) / WORLD_ROAD_TRAFFIC_CELL_SIZE);
  const minCellX = Math.max(0, cellAt(bounds.minX, width));
  const maxCellX = Math.max(minCellX, cellAt(bounds.maxX, width));
  const minCellY = Math.max(0, cellAt(bounds.minY, height));
  const maxCellY = Math.max(minCellY, cellAt(bounds.maxY, height));
  const where = {
    worldId,
    cellX: { gte: minCellX, lte: maxCellX },
    cellY: { gte: minCellY, lte: maxCellY },
  };
  const rows = await (prisma as any).worldRoadTrafficSegment.findMany({
    where,
    orderBy: { updatedAt: "desc" },
    take: 10_000,
    select: { cellX: true, cellY: true, kind: true, intensity: true, recoveryFactor: true, halfLifeDays: true, lastActivityAt: true, updatedAt: true },
  });
  const cells = new Map<string, TrafficViewportCell>();
  let revision = 0;
  for (const row of rows) {
    revision = Math.max(revision, row.updatedAt.getTime());
    const ageDays = Math.max(0, (now.getTime() - row.lastActivityAt.getTime()) / 86_400_000);
    const halfLife = Math.max(1, row.halfLifeDays / Math.max(0.25, row.recoveryFactor));
    const intensity = row.intensity * Math.pow(0.5, ageDays / halfLife);
    if (intensity < 0.025) continue;
    const key = `${row.cellX}:${row.cellY}`;
    const cell = cells.get(key) ?? {
      x: (row.cellX + 0.5) * WORLD_ROAD_TRAFFIC_CELL_SIZE - width / 2,
      y: (row.cellY + 0.5) * WORLD_ROAD_TRAFFIC_CELL_SIZE - height / 2,
      tradeIntensity: 0,
      militaryIntensity: 0,
    };
    if (row.kind === "TRADE") cell.tradeIntensity = Math.min(1, cell.tradeIntensity + intensity / MAX_SEGMENT_INTENSITY);
    else cell.militaryIntensity = Math.min(1, cell.militaryIntensity + intensity / MAX_SEGMENT_INTENSITY);
    cells.set(key, cell);
  }
  return { revision: revision ? new Date(revision).toISOString() : "0", segments: [...cells.values()] };
}

export type TrafficViewportCell = {
  x: number;
  y: number;
  tradeIntensity: number;
  militaryIntensity: number;
};

function normalizePath(value: unknown): TrafficPoint[] {
  const raw = Array.isArray(value) ? value : (value as any)?.path;
  if (!Array.isArray(raw)) return [];
  return raw.slice(0, MAX_EVENT_PATH_POINTS).flatMap((point: any) => {
    const x = Number(point?.x), y = Number(point?.y);
    return Number.isFinite(x) && Number.isFinite(y) ? [{ x, y }] : [];
  });
}

function sampleTrafficCells(terrain: TerrainCache, path: TrafficPoint[], kind: TrafficKind, weight: number) {
  const cells = new Map<string, { cellX: number; cellY: number; weight: number; recoveryFactor: number; halfLifeDays: number }>();
  if (path.length < 2) return [];
  const cellOf = (x: number, y: number) => ({
    cellX: clamp(Math.floor((x + terrain.width / 2) / WORLD_ROAD_TRAFFIC_CELL_SIZE), 0, Math.ceil(terrain.width / WORLD_ROAD_TRAFFIC_CELL_SIZE) - 1),
    cellY: clamp(Math.floor((y + terrain.height / 2) / WORLD_ROAD_TRAFFIC_CELL_SIZE), 0, Math.ceil(terrain.height / WORLD_ROAD_TRAFFIC_CELL_SIZE) - 1),
  });
  for (let index = 1; index < path.length; index++) {
    const from = path[index - 1], to = path[index];
    const distance = Math.hypot(to.x - from.x, to.y - from.y);
    const steps = Math.max(1, Math.ceil(distance / (WORLD_ROAD_TRAFFIC_CELL_SIZE * 0.45)));
    for (let step = index === 1 ? 0 : 1; step <= steps; step++) {
      const t = step / steps;
      const x = from.x + (to.x - from.x) * t, y = from.y + (to.y - from.y) * t;
      const cell = cellOf(x, y), key = `${cell.cellX}:${cell.cellY}`;
      if (cells.has(key)) continue;
      const moisture = moistureAt(terrain, x, y);
      const biome = worldTerrainKindAt(terrain, x, y);
      const biomeRecovery = biome === "DESERT" || biome === "TUNDRA" ? 0.72
        : biome === "FOREST" || biome === "SWAMP" || biome === "JUNGLE" ? 1.2
        : biome === "ROAD" ? 0.78 : 1;
      const recoveryFactor = clamp((0.72 + moisture * 0.75) * biomeRecovery, 0.45, 1.65);
      cells.set(key, {
        ...cell,
        weight: clamp(weight, 1, MAX_EVENT_WEIGHT),
        recoveryFactor,
        halfLifeDays: kind === "TRADE" ? 120 : 28,
      });
    }
  }
  return [...cells.values()];
}

function moistureAt(terrain: TerrainCache, x: number, y: number) {
  const col = clamp(Math.floor(((x + terrain.width / 2) / terrain.width) * terrain.cols), 0, terrain.cols - 1);
  const row = clamp(Math.floor(((y + terrain.height / 2) / terrain.height) * terrain.rows), 0, terrain.rows - 1);
  return (terrain.moisture[row * terrain.cols + col] ?? 128) / 255;
}

async function upsertTrafficSegments(tx: any, worldId: string, kind: TrafficKind,
  cells: ReturnType<typeof sampleTrafficCells>, activityAt: Date) {
  for (let start = 0; start < cells.length; start += 180) {
    const batch = cells.slice(start, start + 180);
    if (!batch.length) continue;
    const tuples = batch.map(cell => Prisma.sql`(
      ${worldId}, ${cell.cellX}, ${cell.cellY}, ${kind}::"WorldRoadTrafficKind",
      ${cell.weight}, ${cell.recoveryFactor}, ${cell.halfLifeDays}, ${activityAt}, ${activityAt}
    )`);
    await tx.$executeRaw(Prisma.sql`
      INSERT INTO "world_road_traffic_segments"
        ("worldId", "cellX", "cellY", "kind", "intensity", "recoveryFactor", "halfLifeDays", "lastActivityAt", "updatedAt")
      VALUES ${Prisma.join(tuples)}
      ON CONFLICT ("worldId", "cellX", "cellY", "kind") DO UPDATE SET
        "intensity" = LEAST(${MAX_SEGMENT_INTENSITY}, GREATEST(0,
          "world_road_traffic_segments"."intensity" * POWER(0.5,
            GREATEST(0, EXTRACT(EPOCH FROM (${activityAt}::timestamp - "world_road_traffic_segments"."lastActivityAt")) / 86400.0)
            / GREATEST(1.0, "world_road_traffic_segments"."halfLifeDays" / GREATEST(0.25, "world_road_traffic_segments"."recoveryFactor")))
          + EXCLUDED."intensity")),
        "recoveryFactor" = EXCLUDED."recoveryFactor",
        "halfLifeDays" = EXCLUDED."halfLifeDays",
        "lastActivityAt" = GREATEST("world_road_traffic_segments"."lastActivityAt", EXCLUDED."lastActivityAt"),
        "updatedAt" = CURRENT_TIMESTAMP
    `);
  }
}

function clamp(value: number, min: number, max: number) { return Math.max(min, Math.min(max, value)); }
