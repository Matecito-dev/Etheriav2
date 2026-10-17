import { resolve } from "node:path";
import dotenv from "dotenv";
import { prisma } from "@etheria/database";
import { ensureWorldTerrain } from "../src/domain/worldTerrainRuntime.js";
import { findAvailableCitySpawn, type WorldPoint } from "../src/domain/cityCreation.js";
import { isWorldTerrainBuildable } from "../src/domain/worldMovementTerrain.js";
import { getWorldConfig } from "../src/domain/worldConfig.js";

dotenv.config({ path: resolve(process.cwd(), "../../.env"), quiet: true });

function readIntegerFlag(name: string, fallback: number, maximum: number) {
  const prefix = `--${name}=`;
  const argument = process.argv.find((entry) => entry.startsWith(prefix));
  if (!argument) return fallback;
  const value = Number(argument.slice(prefix.length));
  return Number.isInteger(value) && value > 0 ? Math.min(value, maximum) : fallback;
}

function percentile(values: number[], percent: number) {
  if (values.length === 0) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const rank = Math.max(0, Math.min(sorted.length - 1, Math.ceil(percent / 100 * sorted.length) - 1));
  return Number(sorted[rank].toFixed(1));
}

function nearestDistance(candidate: WorldPoint, occupied: WorldPoint[]) {
  let nearest = Number.POSITIVE_INFINITY;
  for (const city of occupied) nearest = Math.min(nearest, Math.hypot(candidate.x - city.x, candidate.y - city.y));
  return Number.isFinite(nearest) ? nearest : null;
}

const targetTotal = readIntegerFlag("target", 800, 1200);
const requestedWorld = process.argv.find((entry) => entry.startsWith("--world="))?.slice("--world=".length);

async function main() {
  try {
    const worlds = await prisma.world.findMany({
      where: requestedWorld ? { id: requestedWorld } : { status: "ACTIVE" },
      orderBy: { sortOrder: "asc" },
      select: { id: true, name: true, status: true },
    });
    if (worlds.length === 0) throw new Error(requestedWorld ? `World '${requestedWorld}' was not found.` : "No active worlds were found.");

    const reports = [];
    for (const world of worlds) {
      const [config, terrain, cities] = await Promise.all([
        getWorldConfig(world.id),
        ensureWorldTerrain(world.id),
        prisma.city.findMany({
          where: { worldId: world.id },
          // Bots are ordinary city owners for spacing purposes; count their city coordinates too.
          select: { posX: true, posY: true, user: { select: { isBot: true } } },
        }),
      ]);

      const occupied: WorldPoint[] = cities.map((city) => ({ x: city.posX ?? 0, y: city.posY ?? 0 }));
      const initialHumanCities = cities.filter((city) => !city.user.isBot).length;
      const initialBotCities = cities.length - initialHumanCities;
      const nearestDistances: number[] = [];
      let stoppedAt: { x: number; y: number } | null = null;
      let stopReason = cities.length >= targetTotal ? "target_already_reached" : "target_reached";

      while (occupied.length < targetTotal) {
        const candidate = findAvailableCitySpawn(occupied, config,
          (x, y) => isWorldTerrainBuildable(terrain, x, y));
        if (!candidate) {
          stoppedAt = occupied[occupied.length - 1] ?? null;
          stopReason = "allocator_found_no_valid_buildable_position";
          break;
        }
        const nearest = nearestDistance(candidate, occupied);
        if (nearest != null) nearestDistances.push(nearest);
        occupied.push(candidate);
      }

      reports.push({
        world: { id: world.id, name: world.name, status: world.status },
        terrain: {
          version: terrain.version,
          seed: terrain.seed,
          preset: terrain.preset,
          dimensions: `${terrain.width}x${terrain.height}`,
          grid: `${terrain.cols}x${terrain.rows}`,
        },
        spawnRules: {
          minimumCityDistance: config.spawn.minCityDistance,
          clusterRadius: config.spawn.clusterRadius,
          clusterTargetCities: config.spawn.clusterTargetPlayers,
          searchStep: config.spawn.clusterSearchStep,
          edgePadding: config.spawn.edgePadding,
        },
        targetTotal,
        startingCities: { total: cities.length, human: initialHumanCities, bot: initialBotCities },
        simulatedAdditionalCities: occupied.length - cities.length,
        observedTotal: occupied.length,
        stopReason,
        lastOccupiedPosition: stoppedAt,
        nearestPreviousCityDistance: {
          min: percentile(nearestDistances, 0),
          p10: percentile(nearestDistances, 10),
          median: percentile(nearestDistances, 50),
          p90: percentile(nearestDistances, 90),
          max: percentile(nearestDistances, 100),
          samples: nearestDistances.length,
        },
        note: stopReason === "target_reached"
          ? "The allocator reached the evaluation target; this is not a measured world maximum or a player cap."
          : "Placement stopped on the active terrain and current allocator rules; no account/world cap was changed.",
      });
    }

    console.log(JSON.stringify({
      mode: "read-only deterministic spawn simulation",
      targetTotal,
      worlds: reports,
    }, null, 2));
  } finally {
    await prisma.$disconnect();
  }
}

void main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
