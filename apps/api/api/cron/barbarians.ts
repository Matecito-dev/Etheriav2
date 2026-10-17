import { ensureGameConfigsLoaded } from '../../src/app.js';
import { runBarbarianSpawnTickLeased } from '../../src/workers/barbarianSpawnWorker.js';
import type { CronRequest, CronResponse } from './shared.js';
import { isCronAuthorized } from './shared.js';

export default async function handler(req: CronRequest, res: CronResponse) {
  if (!isCronAuthorized(req)) return res.status(401).json({ error: 'Unauthorized' });
  await ensureGameConfigsLoaded();
  await runBarbarianSpawnTickLeased();
  return res.status(200).json({ ok: true });
}
