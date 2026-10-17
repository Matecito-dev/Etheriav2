import type { CronRequest, CronResponse } from './shared.js';
import { isCronAuthorized } from './shared.js';
import { ensureGameConfigsLoaded } from '../../src/app.js';
import { runQueueWorkerTickLeased } from '../../src/workers/queueWorker.js';
import { runSeasonWorkerTickLeased } from '../../src/workers/seasonWorker.js';
import { runBarbarianSpawnTickLeased } from '../../src/workers/barbarianSpawnWorker.js';
import { runBotWorkerTickLeased } from '../../src/workers/botWorker.js';

export default async function handler(req: CronRequest, res: CronResponse) {
  if (!isCronAuthorized(req)) return res.status(401).json({ error: 'Unauthorized' });
  await ensureGameConfigsLoaded();
  await runQueueWorkerTickLeased();
  await runSeasonWorkerTickLeased();
  await runBarbarianSpawnTickLeased();
  const botResult = await runBotWorkerTickLeased();
  return res.status(200).json({ ok: true, botResult });
}
