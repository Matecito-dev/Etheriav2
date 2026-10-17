import { Worker } from "node:worker_threads";
import * as os from "node:os";
import * as path from "node:path";
import { existsSync } from "node:fs";
import type { TerrainCache } from "./worldTerrainBuilder.js";
import type { getWorldConfig } from "./worldConfig.js";
import type { WorldTerrainPreset } from "./worldTerrainPresets.js";

const WORKER_COUNT = Math.min(2, Math.max(1, os.cpus().length - 1));
const MAX_QUEUED_BUILDS = 32;
type WorldConfig = Awaited<ReturnType<typeof getWorldConfig>>;

type BuildTask = {
  id: number;
  worldConfig: WorldConfig;
  preset: WorldTerrainPreset;
  resolve: (terrain: TerrainCache) => void;
  reject: (error: Error) => void;
  signal?: AbortSignal;
  abortListener?: () => void;
};

export class TerrainGenerationAbortedError extends Error {
  constructor() {
    super("World terrain generation was cancelled");
    this.name = "TerrainGenerationAbortedError";
  }
}

export class TerrainGenerationCapacityError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "TerrainGenerationCapacityError";
  }
}

const workers: Worker[] = [];
const queue: BuildTask[] = [];
const active = new Map<Worker, number>();
const pending = new Map<number, BuildTask>();
let nextTaskId = 1;

function workerEntry(): { file: string; execArgv?: string[] } {
  const compiled = path.join(__dirname, "worldTerrainGenerationWorker.js");
  if (existsSync(compiled)) return { file: compiled };
  const source = path.join(__dirname, "worldTerrainGenerationWorker.ts");
  const bootstrap = path.join(
    __dirname,
    "worldTerrainGenerationWorkerBootstrap.cjs",
  );
  // Register tsx inside the worker: its ESM specifier resolver is main-thread only.
  // Passing just `--import tsx` leaves `.js` -> `.ts` imports unresolved on Node 24.
  if (existsSync(source) && existsSync(bootstrap))
    return { file: bootstrap, execArgv: [] };
  throw new Error(`World terrain worker was not found near ${__dirname}`);
}

function failWorker(worker: Worker, error: Error) {
  const index = workers.indexOf(worker);
  if (index < 0) return;
  workers.splice(index, 1);
  const taskId = active.get(worker);
  active.delete(worker);
  if (taskId !== undefined) {
    const task = pending.get(taskId);
    pending.delete(taskId);
    if (task) {
      if (task.signal && task.abortListener) task.signal.removeEventListener("abort", task.abortListener);
      task.reject(error);
    }
  }
  try {
    spawnWorker();
  } catch (spawnError) {
    for (const task of queue.splice(0)) {
      if (task.signal && task.abortListener) task.signal.removeEventListener("abort", task.abortListener);
      task.reject(spawnError instanceof Error ? spawnError : new Error(String(spawnError)));
    }
  }
  drainQueue();
}

function spawnWorker() {
  const entry = workerEntry();
  const worker = new Worker(
    entry.file,
    entry.execArgv ? { execArgv: entry.execArgv } : undefined,
  );
  worker.unref();
  workers.push(worker);
  worker.on(
    "message",
    (message: { id: number; terrain?: TerrainCache; error?: string }) => {
      const taskId = active.get(worker);
      if (taskId === undefined || taskId !== message.id) return;
      active.delete(worker);
      worker.unref();
      const task = pending.get(taskId);
      pending.delete(taskId);
      if (!task) return;
      if (task.signal && task.abortListener) task.signal.removeEventListener("abort", task.abortListener);
      if (message.error || !message.terrain)
        task.reject(
          new Error(message.error ?? "Terrain worker returned no result"),
        );
      else task.resolve(message.terrain);
      drainQueue();
    },
  );
  worker.on("error", (error) => failWorker(worker, error));
  worker.on("exit", (code) => {
    if (code !== 0)
      failWorker(worker, new Error(`Terrain worker exited with code ${code}`));
  });
}

function ensureWorkers() {
  while (workers.length < WORKER_COUNT) spawnWorker();
}

function drainQueue() {
  for (const worker of workers) {
    if (active.has(worker)) continue;
    const task = queue.shift();
    if (!task) return;
    active.set(worker, task.id);
    worker.ref();
    pending.set(task.id, task);
    try {
      worker.postMessage({
        id: task.id,
        worldConfig: task.worldConfig,
        preset: task.preset,
      });
    } catch (error) {
      active.delete(worker);
      worker.unref();
      pending.delete(task.id);
      if (task.signal && task.abortListener) task.signal.removeEventListener("abort", task.abortListener);
      task.reject(error instanceof Error ? error : new Error(String(error)));
    }
  }
}

export function generateWorldTerrainInWorker(
  worldConfig: WorldConfig,
  preset: WorldTerrainPreset,
  signal?: AbortSignal,
): Promise<TerrainCache> {
  if (signal?.aborted) return Promise.reject(new TerrainGenerationAbortedError());
  try {
    ensureWorkers();
  } catch (error) {
    return Promise.reject(
      error instanceof Error ? error : new Error(String(error)),
    );
  }
  if (queue.length >= MAX_QUEUED_BUILDS) {
    return Promise.reject(
      new TerrainGenerationCapacityError(
        "World terrain generation queue is full",
      ),
    );
  }
  return new Promise((resolve, reject) => {
    const task: BuildTask = { id: nextTaskId++, worldConfig, preset, resolve, reject, signal };
    if (signal) {
      task.abortListener = () => {
        const queuedIndex = queue.indexOf(task);
        if (queuedIndex >= 0) {
          queue.splice(queuedIndex, 1);
          signal.removeEventListener("abort", task.abortListener!);
          reject(new TerrainGenerationAbortedError());
          drainQueue();
          return;
        }

        const worker = workers.find((candidate) => active.get(candidate) === task.id);
        if (!worker) return;
        active.delete(worker);
        pending.delete(task.id);
        signal.removeEventListener("abort", task.abortListener!);
        reject(new TerrainGenerationAbortedError());
        const workerIndex = workers.indexOf(worker);
        if (workerIndex >= 0) workers.splice(workerIndex, 1);
        void worker.terminate().catch(() => 0).finally(() => {
          try {
            spawnWorker();
          } catch (error) {
            const spawnError = error instanceof Error ? error : new Error(String(error));
            for (const queued of queue.splice(0)) {
              if (queued.signal && queued.abortListener) queued.signal.removeEventListener("abort", queued.abortListener);
              queued.reject(spawnError);
            }
          }
          drainQueue();
        });
      };
      signal.addEventListener("abort", task.abortListener, { once: true });
    }
    queue.push(task);
    drainQueue();
  });
}

/** Stop worker threads cleanly for one-shot profiling and process shutdown. */
export async function shutdownWorldTerrainGenerationPool() {
  const error = new Error("World terrain generation pool was shut down");
  for (const task of queue.splice(0)) {
    if (task.signal && task.abortListener) task.signal.removeEventListener("abort", task.abortListener);
    task.reject(error);
  }
  const activeWorkers = workers.splice(0);
  for (const worker of activeWorkers) {
    const taskId = active.get(worker);
    if (taskId !== undefined) {
      active.delete(worker);
      const task = pending.get(taskId);
      if (task) {
        if (task.signal && task.abortListener) task.signal.removeEventListener("abort", task.abortListener);
        task.reject(error);
      }
      pending.delete(taskId);
    }
  }
  await Promise.all(activeWorkers.map((worker) => worker.terminate()));
}
