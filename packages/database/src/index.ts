import { PrismaClient } from "./generated/client";

export interface DatabaseQuerySample {
  operation: string;
  durationMs: number;
}

const QUERY_METRICS_ENABLED = process.env.DATABASE_QUERY_METRICS === "true";
const configuredQueryMetricLimit = Number(process.env.DATABASE_QUERY_METRICS_MAX_ENTRIES ?? 500);
const QUERY_METRIC_LIMIT = Number.isFinite(configuredQueryMetricLimit)
  ? Math.max(100, Math.min(10_000, Math.floor(configuredQueryMetricLimit)))
  : 500;

const globalForPrisma = globalThis as unknown as {
  prisma: PrismaClient | undefined;
  etheriaDatabaseQuerySamples?: DatabaseQuerySample[];
  etheriaDatabaseQueryMetricsListenerInstalled?: boolean;
  etheriaDatabaseQueryEventsEnabled?: boolean;
};

const databaseQueryEventsEnabled = globalForPrisma.prisma
  ? globalForPrisma.etheriaDatabaseQueryEventsEnabled === true
  : QUERY_METRICS_ENABLED;
const prismaOptions = databaseQueryEventsEnabled
  ? { log: [{ emit: "event" as const, level: "query" as const }] }
  : undefined;

export const prisma = globalForPrisma.prisma ?? new PrismaClient(prismaOptions);
globalForPrisma.etheriaDatabaseQueryEventsEnabled = databaseQueryEventsEnabled;

if (process.env.NODE_ENV !== "production") globalForPrisma.prisma = prisma;

if (databaseQueryEventsEnabled) {
  const samples = globalForPrisma.etheriaDatabaseQuerySamples ?? [];
  globalForPrisma.etheriaDatabaseQuerySamples = samples;
  if (!globalForPrisma.etheriaDatabaseQueryMetricsListenerInstalled) {
    const queryEventClient = prisma as unknown as {
      $on: (event: "query", callback: (sample: { query: string; duration: number }) => void) => void;
    };
    queryEventClient.$on("query", (event) => {
      const operation = event.query.match(/^\s*([a-z]+)/i)?.[1]?.toUpperCase() ?? "OTHER";
      samples.push({ operation, durationMs: Math.max(0, event.duration) });
      if (samples.length > QUERY_METRIC_LIMIT) samples.splice(0, samples.length - QUERY_METRIC_LIMIT);
    });
    globalForPrisma.etheriaDatabaseQueryMetricsListenerInstalled = true;
  }
}

function percentile(values: number[], percentileValue: number) {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  const index = Math.min(sorted.length - 1, Math.max(0, Math.ceil((percentileValue / 100) * sorted.length) - 1));
  return sorted[index];
}

/** Aggregate only operation and duration; SQL text and bound parameters are never retained. */
export function getDatabaseQuerySnapshot() {
  const samples = globalForPrisma.etheriaDatabaseQuerySamples ?? [];
  const byOperation = new Map<string, number[]>();
  for (const sample of samples) {
    const durations = byOperation.get(sample.operation) ?? [];
    durations.push(sample.durationMs);
    byOperation.set(sample.operation, durations);
  }
  return {
    enabled: databaseQueryEventsEnabled,
    sampledQueries: samples.length,
    byOperation: [...byOperation.entries()]
      .map(([operation, durations]) => ({
        operation,
        count: durations.length,
        p50: percentile(durations, 50),
        p95: percentile(durations, 95),
        max: Math.max(...durations),
      }))
      .sort((a, b) => b.p95 - a.p95),
  };
}

export * from "./generated/client";
