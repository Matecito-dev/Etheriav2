import { resolve } from "node:path";
import dotenv from "dotenv";
import { serve } from "@hono/node-server";

// Benchmarks authenticated bootstrap or the read-only play snapshot against local PostgreSQL.
// It creates a short-lived session for an existing city owner and always removes it.
// No game state, queues, workers, or reports are changed.
dotenv.config({ path: resolve(process.cwd(), "../../.env"), quiet: true });
process.env.DATABASE_QUERY_METRICS = "true";
process.env.HTTP_REQUEST_LOGS = "false";

function readIntegerFlag(name: string, fallback: number, maximum: number) {
  const prefix = `--${name}=`;
  const argument = process.argv.find((entry) => entry.startsWith(prefix));
  if (!argument) return fallback;
  const value = Number(argument.slice(prefix.length));
  return Number.isInteger(value) && value > 0
    ? Math.min(value, maximum)
    : fallback;
}

function percentile(values: number[], percent: number) {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[
    Math.min(sorted.length - 1, Math.ceil((percent / 100) * sorted.length) - 1)
  ];
}

const requestCount = readIntegerFlag("requests", 100, 1000);
const concurrency = readIntegerFlag("concurrency", 5, 32);
const warmupCount = readIntegerFlag("warmup", 3, 50);
const endpoint =
  process.argv
    .find((entry) => entry.startsWith("--endpoint="))
    ?.slice("--endpoint=".length) ?? "snapshot";
if (endpoint !== "snapshot" && endpoint !== "bootstrap")
  throw new Error("Use --endpoint=snapshot or --endpoint=bootstrap.");
const transport =
  process.argv
    .find((entry) => entry.startsWith("--transport="))
    ?.slice("--transport=".length) ?? "fetch";
if (transport !== "fetch" && transport !== "http")
  throw new Error("Use --transport=fetch or --transport=http.");

async function run() {
  const [
    { app },
    { prisma },
    { createSession, deleteSessionByToken, getSessionUserId, SESSION_COOKIE },
    { db, COLLECTIONS },
  ] = await Promise.all([
    import("../src/app.js"),
    import("@etheria/database"),
    import("../src/domain/authService.js"),
    import("../src/infrastructure/matecito.js"),
  ]);

  let sessionToken: string | undefined;
  let httpServer: ReturnType<typeof serve> | undefined;
  let baseUrl = "http://etheria.local";
  const querySamples: Array<{ operation: string; durationMs: number }> = [];
  const queryClient = prisma as unknown as {
    $on: (
      event: "query",
      callback: (sample: { query: string; duration: number }) => void,
    ) => void;
  };
  queryClient.$on("query", (sample) => {
    const operation =
      sample.query.match(/^\s*([a-z]+)/i)?.[1]?.toUpperCase() ?? "OTHER";
    querySamples.push({ operation, durationMs: Math.max(0, sample.duration) });
  });

  try {
    const city = await prisma.city.findFirst({
      orderBy: [{ createdAt: "asc" }, { id: "asc" }],
      select: { id: true, userId: true, name: true },
    });
    if (!city)
      throw new Error(
        "No local city exists to profile the read-only snapshot route.",
      );
    const cityId = city.id;
    const cityUserId = city.userId;
    const cityName = city.name;
    if (endpoint === "bootstrap") {
      const profile = (await db
        .from(COLLECTIONS.USERS)
        .eq("id", cityUserId)
        .getFirst()) as any;
      if (!profile.data)
        throw new Error(
          "Refusing to profile bootstrap: the selected city owner has no game profile, so bootstrap could write one.",
        );
    }

    const session = await createSession(cityUserId, false);
    sessionToken = session.token;

    if (transport === "http") {
      baseUrl = await new Promise<string>((resolveAddress, reject) => {
        httpServer = serve(
          { fetch: app.fetch, hostname: "127.0.0.1", port: 0 },
          (address) => resolveAddress(`http://127.0.0.1:${address.port}`),
        );
        httpServer.once("error", reject);
      });
    }

    async function requestEndpoint() {
      const startedAt = performance.now();
      const isBootstrap = endpoint === "bootstrap";
      const response = await app.fetch(
        new Request(
          isBootstrap
            ? `${baseUrl}/city/bootstrap`
            : `${baseUrl}/city/${cityId}/play-initial`,
          {
            method: isBootstrap ? "POST" : "GET",
            headers: {
              cookie: `${SESSION_COOKIE}=${encodeURIComponent(session.token)}`,
              ...(isBootstrap ? { "content-type": "application/json" } : {}),
            },
            ...(isBootstrap ? { body: JSON.stringify({ cityName }) } : {}),
          },
        ),
      );
      const body = await response.text();
      const appDuration = response.headers
        .get("server-timing")
        ?.match(/dur=([\d.]+)/)?.[1];
      return {
        status: response.status,
        durationMs: performance.now() - startedAt,
        appDurationMs: appDuration ? Number(appDuration) : null,
        responseBytes: Buffer.byteLength(body),
      };
    }

    const warmupSamples: Awaited<ReturnType<typeof requestEndpoint>>[] = [];
    for (let index = 0; index < warmupCount; index += 1) {
      const result = await requestEndpoint();
      if (result.status !== 200)
        throw new Error(`Warmup ${endpoint} returned ${result.status}.`);
      warmupSamples.push(result);
    }
    querySamples.length = 0;

    const samples: Awaited<ReturnType<typeof requestEndpoint>>[] = [];
    while (samples.length < requestCount) {
      const batchSize = Math.min(concurrency, requestCount - samples.length);
      samples.push(
        ...(await Promise.all(
          Array.from({ length: batchSize }, () => requestEndpoint()),
        )),
      );
    }

    const durations = samples.map((sample) => sample.durationMs);
    const appDurations = samples
      .map((sample) => sample.appDurationMs)
      .filter((value): value is number => value !== null);
    const failures = samples.filter((sample) => sample.status !== 200);
    const byOperation = new Map<string, number[]>();
    for (const sample of querySamples) {
      const values = byOperation.get(sample.operation) ?? [];
      values.push(sample.durationMs);
      byOperation.set(sample.operation, values);
    }

    console.log(
      JSON.stringify(
        {
          target:
            endpoint === "bootstrap"
              ? `Authenticated Hono POST /city/bootstrap for an existing player with an existing game profile and city, local PostgreSQL, ${transport === "http" ? "local Node HTTP socket (no TLS/Caddy)" : "in-process (no socket/TLS)"}`
              : `Authenticated read-only Hono GET /city/:id/play-initial, local PostgreSQL, ${transport === "http" ? "local Node HTTP socket (no TLS/Caddy)" : "in-process (no socket/TLS)"}`,
          transport,
          requests: requestCount,
          concurrency,
          warmup: {
            requests: warmupCount,
            firstRequestMs: Number(
              (warmupSamples[0]?.durationMs ?? 0).toFixed(2),
            ),
            maxMs: Number(
              Math.max(
                ...warmupSamples.map((sample) => sample.durationMs),
              ).toFixed(2),
            ),
          },
          temporarySession:
            "created for existing city owner and scheduled for deletion",
          gameStateWrites: 0,
          http: {
            status200: samples.length - failures.length,
            failures: failures.length,
            p50Ms: Number(percentile(durations, 50).toFixed(2)),
            p95Ms: Number(percentile(durations, 95).toFixed(2)),
            maxMs: Number(Math.max(...durations).toFixed(2)),
            averageMs: Number(
              (
                durations.reduce((sum, value) => sum + value, 0) /
                durations.length
              ).toFixed(2),
            ),
            serverTimingP50Ms: Number(percentile(appDurations, 50).toFixed(2)),
            serverTimingP95Ms: Number(percentile(appDurations, 95).toFixed(2)),
            responseBytes: samples[0]?.responseBytes ?? 0,
          },
          databaseQueries: [...byOperation.entries()].map(
            ([operation, values]) => ({
              operation,
              count: values.length,
              p50Ms: Number(percentile(values, 50).toFixed(2)),
              p95Ms: Number(percentile(values, 95).toFixed(2)),
              maxMs: Number(Math.max(...values).toFixed(2)),
            }),
          ),
        },
        null,
        2,
      ),
    );

    if (failures.length > 0) process.exitCode = 1;
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  } finally {
    if (httpServer) {
      const closeAllConnections = (
        httpServer as typeof httpServer & { closeAllConnections?: () => void }
      ).closeAllConnections;
      closeAllConnections?.call(httpServer);
      await new Promise<void>((resolveClose, rejectClose) => {
        httpServer!.close((error) =>
          error ? rejectClose(error) : resolveClose(),
        );
      }).catch((error) => {
        console.error(
          `Failed to close the temporary benchmark HTTP server: ${error instanceof Error ? error.message : String(error)}`,
        );
        process.exitCode = 1;
      });
    }
    if (sessionToken) {
      try {
        await deleteSessionByToken(sessionToken);
        if (await getSessionUserId(sessionToken))
          throw new Error(
            "Temporary benchmark session is still active after deletion.",
          );
      } catch (error) {
        console.error(
          `Failed to remove the temporary benchmark session: ${error instanceof Error ? error.message : String(error)}`,
        );
        process.exitCode = 1;
      }
    }
    try {
      const { shutdownWorldTerrainGenerationPool } =
        await import("../src/domain/worldTerrainGenerationPool.js");
      await shutdownWorldTerrainGenerationPool();
    } catch (error) {
      console.error(
        `Failed to stop the temporary terrain worker pool: ${error instanceof Error ? error.message : String(error)}`,
      );
      process.exitCode = 1;
    }
    await prisma.$disconnect();
  }
}

void run().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
