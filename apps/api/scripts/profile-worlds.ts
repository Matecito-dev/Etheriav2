import { resolve } from "node:path";
import dotenv from "dotenv";

// This probe calls the Hono app in-process and uses only the read-only GET /worlds route.
// It deliberately avoids starting queue, bot, season, or barbarian workers.
dotenv.config({ path: resolve(process.cwd(), "../../.env"), quiet: true });
process.env.DATABASE_QUERY_METRICS = "true";
process.env.HTTP_REQUEST_LOGS = "false";

async function run() {
  const [{ app }, { prisma }] = await Promise.all([
    import("../src/app.js"),
    import("@etheria/database"),
  ]);

type QuerySample = { operation: string; durationMs: number };
const querySamples: QuerySample[] = [];
const queryClient = prisma as unknown as {
  $on: (event: "query", callback: (sample: { query: string; duration: number }) => void) => void;
};
queryClient.$on("query", (sample) => {
  const operation = sample.query.match(/^\s*([a-z]+)/i)?.[1]?.toUpperCase() ?? "OTHER";
  querySamples.push({ operation, durationMs: Math.max(0, sample.duration) });
});

function readIntegerFlag(name: string, fallback: number, maximum: number) {
  const prefix = `--${name}=`;
  const argument = process.argv.find((entry) => entry.startsWith(prefix));
  if (!argument) return fallback;
  const value = Number(argument.slice(prefix.length));
  return Number.isInteger(value) && value > 0 ? Math.min(value, maximum) : fallback;
}

function percentile(values: number[], percent: number) {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.min(sorted.length - 1, Math.ceil(percent / 100 * sorted.length) - 1)];
}

const requestCount = readIntegerFlag("requests", 100, 2000);
const concurrency = readIntegerFlag("concurrency", 10, 64);
const warmupCount = readIntegerFlag("warmup", 5, 100);

async function requestWorlds() {
  const startedAt = performance.now();
  const response = await app.fetch(new Request("http://etheria.local/worlds"));
  const body = await response.text();
  const appDuration = response.headers.get("server-timing")?.match(/dur=([\d.]+)/)?.[1];
  return {
    status: response.status,
    durationMs: performance.now() - startedAt,
    appDurationMs: appDuration ? Number(appDuration) : null,
    responseBytes: Buffer.byteLength(body),
  };
}

  try {
  for (let index = 0; index < warmupCount; index += 1) {
    const result = await requestWorlds();
    if (result.status !== 200) throw new Error(`Warmup GET /worlds returned ${result.status}.`);
  }
  querySamples.length = 0;

  const samples: Awaited<ReturnType<typeof requestWorlds>>[] = [];
  while (samples.length < requestCount) {
    const batchSize = Math.min(concurrency, requestCount - samples.length);
    samples.push(...await Promise.all(Array.from({ length: batchSize }, () => requestWorlds())));
  }

  const durations = samples.map((sample) => sample.durationMs);
  const appDurations = samples.map((sample) => sample.appDurationMs).filter((value): value is number => value !== null);
  const failures = samples.filter((sample) => sample.status !== 200);
  const byOperation = new Map<string, number[]>();
  for (const sample of querySamples) {
    const values = byOperation.get(sample.operation) ?? [];
    values.push(sample.durationMs);
    byOperation.set(sample.operation, values);
  }

  console.log(JSON.stringify({
    target: "Hono app.fetch GET /worlds, local PostgreSQL, in-process (no socket/TLS)",
    databaseUrlHost: new URL(process.env.DATABASE_URL ?? "").host,
    requests: requestCount,
    concurrency,
    warmup: warmupCount,
    http: {
      status200: samples.length - failures.length,
      failures: failures.length,
      p50Ms: Number(percentile(durations, 50).toFixed(2)),
      p95Ms: Number(percentile(durations, 95).toFixed(2)),
      maxMs: Number(Math.max(...durations).toFixed(2)),
      averageMs: Number((durations.reduce((sum, value) => sum + value, 0) / durations.length).toFixed(2)),
      serverTimingP50Ms: Number(percentile(appDurations, 50).toFixed(2)),
      serverTimingP95Ms: Number(percentile(appDurations, 95).toFixed(2)),
      serverTimingMaxMs: Number(Math.max(...appDurations).toFixed(2)),
      responseBytes: samples[0]?.responseBytes ?? 0,
    },
    databaseQueries: [...byOperation.entries()].map(([operation, values]) => ({
      operation,
      count: values.length,
      p50Ms: Number(percentile(values, 50).toFixed(2)),
      p95Ms: Number(percentile(values, 95).toFixed(2)),
      maxMs: Number(Math.max(...values).toFixed(2)),
    })),
  }, null, 2));

  if (failures.length > 0) process.exitCode = 1;
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  } finally {
    await prisma.$disconnect();
  }
}

void run().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
