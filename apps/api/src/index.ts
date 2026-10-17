import dotenv from 'dotenv';
if (!process.env.NEXT_PUBLIC_MATECITO_URL) {
  dotenv.config({ path: '../../.env' });
}

import { serve } from '@hono/node-server';
import { app, ensureGameConfigsLoaded } from './app.js';
import { startQueueWorker } from './workers/queueWorker.js';
import { startSeasonWorker } from './workers/seasonWorker.js';
import { startBarbarianSpawnWorker } from './workers/barbarianSpawnWorker.js';
import { startBotWorker } from './workers/botWorker.js';
import { prisma } from '@etheria/database';
import { ensureWorldTerrain } from './domain/worldTerrainRuntime.js';
import { attachRealtimeGateway } from './infrastructure/realtimeGateway.js';
import type { Server } from 'node:http';

const WORLD_TERRAIN_PREWARM_MAX = 2;

function worldTerrainPrewarmLimit() {
  const configured = process.env.WORLD_TERRAIN_PREWARM_LIMIT;
  if (configured === undefined) return 1;
  const parsed = Number(configured);
  return Number.isFinite(parsed)
    ? Math.max(0, Math.min(WORLD_TERRAIN_PREWARM_MAX, Math.floor(parsed)))
    : 1;
}

async function prewarmActiveWorldTerrains() {
  const limit = worldTerrainPrewarmLimit();
  if (limit === 0) return;

  try {
    const worlds = await prisma.world.findMany({
      where: { status: 'ACTIVE', cities: { some: {} } },
      orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }],
      take: limit,
      select: { id: true },
    });

    await Promise.all(worlds.map(async ({ id }) => {
      const startedAt = performance.now();
      try {
        await ensureWorldTerrain(id);
        console.info(`[perf] prewarmed world terrain ${id} ${Math.round(performance.now() - startedAt)}ms`);
      } catch (error) {
        // Warmup is best-effort; map/snapshot requests can still request terrain on demand.
        console.warn(`[perf] world terrain prewarm failed ${id}: ${String((error as any)?.message ?? error)}`);
      }
    }));
  } catch (error) {
    console.warn(`[perf] could not list active worlds for terrain prewarm: ${String((error as any)?.message ?? error)}`);
  }
}

async function bootstrap() {
  // Terrain is generated on demand by the map endpoints; API startup only
  // needs the game configs and default world to accept requests.
  await ensureGameConfigsLoaded();

  if (process.env.RUN_GAME_WORKERS !== 'false') {
    startQueueWorker();
    startSeasonWorker();
    startBarbarianSpawnWorker();
    startBotWorker();
  }

  const port = process.env.PORT ? parseInt(process.env.PORT) : 4000;
  const server = serve({ fetch: app.fetch, port }) as Server;
  attachRealtimeGateway(server);
  console.log(`Etheria API running at http://localhost:${port}`);
  // Prime the common world cache in a worker without delaying HTTP readiness.
  void prewarmActiveWorldTerrains();
}

bootstrap().catch((err) => {
  console.error('Failed to start:', err);
  process.exit(1);
});
