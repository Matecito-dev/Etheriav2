import { Worker } from 'node:worker_threads';
import * as path from 'node:path';
import * as os from 'node:os';
import type { TerrainSource } from './terrainRender.js';

const POOL_SIZE = Math.min(2, Math.max(1, os.cpus().length - 1));
const MAX_TERRAIN_POOLS = 3;
const MAX_QUEUED_TASKS_PER_POOL = 128;

export class TerrainRenderCapacityError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "TerrainRenderCapacityError";
  }
}

interface PendingTask {
  msg: object;
  resolve: (buf: Buffer) => void;
  reject: (err: Error) => void;
}

interface WorkerPool {
  version: string;
  workers: Worker[];
  workerBusy: boolean[];
  taskQueue: PendingTask[];
  pending: Map<number, { resolve: (buf: Buffer) => void; reject: (err: Error) => void }>;
}

const pools = new Map<string, WorkerPool>();
let currentVersion = '';
let nextId = 1;

function spawnWorker(src: TerrainSource, pool: WorkerPool) {
  const workerPath = path.join(__dirname, 'tileRenderWorker.js');
  const worker = new Worker(workerPath, { workerData: src });
  pool.workers.push(worker);
  pool.workerBusy.push(false);

  worker.on('message', (msg: { id: number; buf?: Buffer; err?: string }) => {
    const task = pool.pending.get(msg.id);
    if (!task) return;
    pool.pending.delete(msg.id);
    const workerIndex = pool.workers.indexOf(worker);
    if (workerIndex >= 0) pool.workerBusy[workerIndex] = false;
    if (msg.err) task.reject(new Error(msg.err));
    else task.resolve(Buffer.from(msg.buf!));
    drainQueue(pool);
  });

  worker.on('error', (error) => {
    const workerIndex = pool.workers.indexOf(worker);
    if (workerIndex >= 0) {
      pool.workers.splice(workerIndex, 1);
      pool.workerBusy.splice(workerIndex, 1);
    }
    for (const [id, task] of pool.pending) {
      pool.pending.delete(id);
      task.reject(error);
    }
    if (pools.get(pool.version) === pool && pool.workers.length < POOL_SIZE) {
      spawnWorker(src, pool);
    }
    drainQueue(pool);
  });

  return worker;
}

function drainQueue(pool: WorkerPool) {
  while (pool.taskQueue.length > 0) {
    const workerIndex = pool.workerBusy.indexOf(false);
    if (workerIndex < 0) break;
    const task = pool.taskQueue.shift()!;
    const worker = pool.workers[workerIndex];
    pool.workerBusy[workerIndex] = true;
    const id = nextId++;
    pool.pending.set(id, { resolve: task.resolve, reject: task.reject });
    try {
      worker.postMessage({ id, ...(task.msg as object) });
    } catch (error) {
      pool.pending.delete(id);
      pool.workerBusy[workerIndex] = false;
      task.reject(error instanceof Error ? error : new Error(String(error)));
    }
  }
}

export function ensurePool(src: TerrainSource): void {
  let pool = pools.get(src.version);
  if (pool) {
    pools.delete(src.version);
    pools.set(src.version, pool);
    currentVersion = src.version;
    return;
  }

  if (pools.size >= MAX_TERRAIN_POOLS) {
    const idleVersion = [...pools.entries()].find(([, candidate]) => candidate.taskQueue.length === 0 && candidate.pending.size === 0)?.[0];
    if (idleVersion === undefined) {
      throw new TerrainRenderCapacityError("All terrain render pools are busy");
    }
    const idlePool = pools.get(idleVersion);
    pools.delete(idleVersion);
    if (idlePool) void Promise.all(idlePool.workers.map((worker) => worker.terminate().catch(() => 0)));
  }

  pool = { version: src.version, workers: [], workerBusy: [], taskQueue: [], pending: new Map() };
  pools.set(src.version, pool);
  currentVersion = src.version;
  for (let i = 0; i < POOL_SIZE; i++) spawnWorker(src, pool);
}

function dispatch(msg: object, version = currentVersion): Promise<Buffer> {
  const pool = pools.get(version);
  if (!pool) return Promise.reject(new TerrainRenderCapacityError(`No terrain render pool available for ${version}`));
  return new Promise<Buffer>((resolve, reject) => {
    if (pool.taskQueue.length + pool.pending.size >= MAX_QUEUED_TASKS_PER_POOL) {
      reject(new TerrainRenderCapacityError("Terrain render queue is full"));
      return;
    }
    pool.taskQueue.push({ msg, resolve, reject });
    drainQueue(pool);
  });
}

export function renderTile(z: number, x: number, y: number, version?: string): Promise<Buffer> {
  return dispatch({ kind: 'tile', z, x, y }, version);
}

export function renderOverview(variant: string, version?: string): Promise<Buffer> {
  return dispatch({ kind: 'overview', variant }, version);
}

export async function disposePool(): Promise<void> {
  const allPools = [...pools.values()];
  pools.clear();
  currentVersion = '';
  const workers: Worker[] = [];
  for (const pool of allPools) {
    for (const task of pool.taskQueue) task.reject(new Error('Terrain render pool disposed'));
    for (const task of pool.pending.values()) task.reject(new Error('Terrain render pool disposed'));
    pool.pending.clear();
    pool.taskQueue = [];
    workers.push(...pool.workers);
  }
  await Promise.all(workers.map(worker => worker.terminate().catch(() => 0)));
}
