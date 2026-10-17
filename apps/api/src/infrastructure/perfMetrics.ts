import { readFileSync } from "node:fs";
import { writeFile } from "node:fs/promises";

export interface RequestMetric {
  id: number;
  timestamp: string;
  method: string;
  path: string;
  status: number;
  durationMs: number;
}

export interface WorkerMetric {
  name: string;
  lastStartedAt: string | null;
  lastFinishedAt: string | null;
  lastDurationMs: number | null;
  lastError: string | null;
  runs: number;
}

const configuredMaxRequestMetrics = Number(process.env.PERF_METRICS_MAX_ENTRIES ?? 500);
const MAX_REQUEST_METRICS = Number.isFinite(configuredMaxRequestMetrics)
  ? Math.max(100, Math.min(10_000, Math.floor(configuredMaxRequestMetrics)))
  : 500;
const WORKER_METRICS_PATH = process.env.WORKER_METRICS_PATH ?? "/tmp/etheria-worker-metrics.json";
const requestMetrics: RequestMetric[] = [];
const workerMetrics = new Map<string, WorkerMetric>();
let nextRequestMetricId = 1;
let workerMetricsWriteQueue: Promise<void> = Promise.resolve();
const REALTIME_SAMPLE_LIMIT = 1000;
const realtimeMessageDurations: number[] = [];
const realtimeDispatchDurations: number[] = [];
const realtimeCounters = {
  activeConnections: 0,
  totalConnections: 0,
  incomingMessages: 0,
  incomingMessageErrors: 0,
  dispatchedEvents: 0,
  deliveredEvents: 0,
  dispatchRuns: 0,
};
const terrainMetricSamples = new Map<string, number[]>();
const terrainCounters: Record<string, number> = {
  ensureCalls: 0,
  cacheHits: 0,
  baseCacheHits: 0,
  generationJoins: 0,
  generationRuns: 0,
  generationErrors: 0,
  designCompositions: 0,
  manifestBytes: 0,
  chunkCacheHits: 0,
  chunkCacheMisses: 0,
  ewc1SerializedBytes: 0,
  ewm3CacheHits: 0,
  ewm3CacheMisses: 0,
  ewm3SerializedBytes: 0,
};
let terrainRuntimeState: Record<string, number> = {};

function percentile(values: number[], percentileValue: number) {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  const index = Math.min(sorted.length - 1, Math.max(0, Math.ceil((percentileValue / 100) * sorted.length) - 1));
  return sorted[index];
}

export function recordRequestMetric(metric: Omit<RequestMetric, "id" | "timestamp">) {
  requestMetrics.push({
    id: nextRequestMetricId++,
    timestamp: new Date().toISOString(),
    ...metric,
  });

  if (requestMetrics.length > MAX_REQUEST_METRICS) {
    requestMetrics.splice(0, requestMetrics.length - MAX_REQUEST_METRICS);
  }
}

export function startWorkerMetric(name: string) {
  const current = workerMetrics.get(name) ?? {
    name,
    lastStartedAt: null,
    lastFinishedAt: null,
    lastDurationMs: null,
    lastError: null,
    runs: 0,
  };
  current.lastStartedAt = new Date().toISOString();
  workerMetrics.set(name, current);
  return performance.now();
}

export function finishWorkerMetric(name: string, startedAt: number, error?: unknown) {
  const current = workerMetrics.get(name) ?? {
    name,
    lastStartedAt: null,
    lastFinishedAt: null,
    lastDurationMs: null,
    lastError: null,
    runs: 0,
  };
  current.lastFinishedAt = new Date().toISOString();
  current.lastDurationMs = Math.round(performance.now() - startedAt);
  current.lastError = error ? (error instanceof Error ? error.message : String(error)) : null;
  current.runs += 1;
  workerMetrics.set(name, current);
  const snapshot = JSON.stringify([...workerMetrics.values()]);
  workerMetricsWriteQueue = workerMetricsWriteQueue
    .catch(() => undefined)
    .then(() => writeFile(WORKER_METRICS_PATH, snapshot, "utf8"))
    .then(() => undefined)
    .catch(() => undefined); // Metrics are best-effort and must never block worker processing.
}

function pushRealtimeSample(target: number[], value: number) {
  if (!Number.isFinite(value) || value < 0) return;
  target.push(Math.round(value * 100) / 100);
  if (target.length > REALTIME_SAMPLE_LIMIT) target.splice(0, target.length - REALTIME_SAMPLE_LIMIT);
}

export function recordRealtimeConnection(delta: 1 | -1) {
  if (delta > 0) realtimeCounters.totalConnections += 1;
  realtimeCounters.activeConnections = Math.max(0, realtimeCounters.activeConnections + delta);
}

export function recordRealtimeMessage(durationMs: number, failed = false) {
  realtimeCounters.incomingMessages += 1;
  if (failed) realtimeCounters.incomingMessageErrors += 1;
  pushRealtimeSample(realtimeMessageDurations, durationMs);
}

export function recordRealtimeDispatch(durationMs: number, events: number, delivered: number) {
  realtimeCounters.dispatchRuns += 1;
  realtimeCounters.dispatchedEvents += Math.max(0, events);
  realtimeCounters.deliveredEvents += Math.max(0, delivered);
  pushRealtimeSample(realtimeDispatchDurations, durationMs);
}

/** Bounded terrain-stage samples. Keep labels coarse; never attach world/player IDs. */
export function recordTerrainMetric(name: string, durationMs?: number, counters: Record<string, number> = {}) {
  for (const [key, value] of Object.entries(counters)) {
    if (Number.isFinite(value)) terrainCounters[key] = (terrainCounters[key] ?? 0) + value;
  }
  if (durationMs === undefined || !Number.isFinite(durationMs) || durationMs < 0) return;
  const samples = terrainMetricSamples.get(name) ?? [];
  samples.push(Math.round(durationMs * 100) / 100);
  if (samples.length > 600) samples.splice(0, samples.length - 600);
  terrainMetricSamples.set(name, samples);
}

export function setTerrainRuntimeState(state: Record<string, number>) {
  terrainRuntimeState = Object.fromEntries(Object.entries(state).filter(([, value]) => Number.isFinite(value)));
}

function summarize(values: number[]) {
  return {
    count: values.length,
    p50: percentile(values, 50),
    p95: percentile(values, 95),
    p99: percentile(values, 99),
    max: values.length ? Math.max(...values) : 0,
  };
}

function readExternalWorkerMetrics() {
  try {
    const parsed = JSON.parse(readFileSync(WORKER_METRICS_PATH, "utf8"));
    return Array.isArray(parsed) ? parsed as WorkerMetric[] : [];
  } catch {
    return [];
  }
}

export function getPerfSnapshot() {
  const byPath = new Map<string, RequestMetric[]>();
  for (const metric of requestMetrics) {
    const key = `${metric.method} ${metric.path}`;
    const list = byPath.get(key) ?? [];
    list.push(metric);
    byPath.set(key, list);
  }

  const memory = process.memoryUsage();
  return {
    requests: {
      total: requestMetrics.length,
      recent: [...requestMetrics].slice(-80).reverse(),
      slow: [...requestMetrics]
        .filter((metric) => metric.durationMs >= 500 || metric.status >= 500)
        .slice(-50)
        .reverse(),
      byPath: [...byPath.entries()]
        .map(([key, metrics]) => {
          const durations = metrics.map((metric) => metric.durationMs);
          return {
            key,
            count: metrics.length,
            errors: metrics.filter((metric) => metric.status >= 500).length,
            unauthorized: metrics.filter((metric) => metric.status === 401).length,
            p50: percentile(durations, 50),
            p95: percentile(durations, 95),
            p99: percentile(durations, 99),
            max: Math.max(...durations),
          };
        })
        .sort((a, b) => b.p95 - a.p95)
        .slice(0, 30),
    },
    workers: [...workerMetrics.values(), ...readExternalWorkerMetrics()]
      .filter((metric, index, metrics) => metrics.findIndex((item) => item.name === metric.name) === index)
      .sort((a, b) => a.name.localeCompare(b.name)),
    realtime: {
      ...realtimeCounters,
      incomingMessageDurationMs: summarize(realtimeMessageDurations),
      dispatchDurationMs: summarize(realtimeDispatchDurations),
    },
    terrain: {
      counters: { ...terrainCounters },
      runtime: { ...terrainRuntimeState },
      memory: {
        rssBytes: memory.rss,
        heapUsedBytes: memory.heapUsed,
        externalBytes: memory.external,
        arrayBuffersBytes: memory.arrayBuffers,
      },
      stages: Object.fromEntries([...terrainMetricSamples.entries()].map(([name, values]) => [name, summarize(values)])),
    },
  };
}
