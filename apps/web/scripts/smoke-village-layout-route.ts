import assert from "node:assert/strict";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const webRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
try {
  process.loadEnvFile(resolve(webRoot, ".env.local"));
} catch (error) {
  if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
}

assert.ok(process.env.DATABASE_URL, "DATABASE_URL must point to the local PostgreSQL database.");

const testSecret = `layout-route-smoke-${crypto.randomUUID()}`;
Reflect.set(process.env, "NODE_ENV", "production");
Reflect.set(process.env, "ADMIN_SECRET", testSecret);

async function main() {
  const { normalizeVillageLayout } = await import("../src/lib/villageLayout");
  const dimensionRoundTrip = normalizeVillageLayout({
    wall: { enabled: true, clearanceX: 1.95, clearanceZ: 1.75, width: 33.26, depth: 23.4, gateSide: "south" },
  });
  assert.equal(dimensionRoundTrip.wall.width, 33.26, "Layout normalization must preserve the authored wall width.");
  assert.equal(dimensionRoundTrip.wall.depth, 23.4, "Layout normalization must preserve the authored wall depth.");
  const authoredObjectsRoundTrip = normalizeVillageLayout({
    sceneObjects: [
      { id: "smoke-guard-point", kind: "npc_spawn", npcType: "guard", x: 0.4, z: 0.6, scale: 1, rotation: 0, source: "manual" },
      { id: "smoke-fireflies", kind: "ambient_effect", effectType: "fireflies", intensity: 1.2, x: 0.6, z: 0.4, scale: 1, rotation: 0, source: "manual" },
    ],
    editor: { layers: { npcSpawns: false, effects: false } },
  });
  assert.equal(authoredObjectsRoundTrip.sceneObjects[0]?.kind, "npc_spawn", "Layout normalization must retain guard spawn points.");
  assert.equal(authoredObjectsRoundTrip.sceneObjects[1]?.kind, "ambient_effect", "Layout normalization must retain local ambient effects.");
  assert.equal(authoredObjectsRoundTrip.sceneObjects[1]?.intensity, 1.2, "Layout normalization must retain effect intensity.");
  assert.equal(authoredObjectsRoundTrip.editor?.layers?.npcSpawns, false, "Layout normalization must retain the spawn-point layer state.");
  assert.equal(authoredObjectsRoundTrip.editor?.layers?.effects, false, "Layout normalization must retain the effect layer state.");

  const { GET, POST } = await import("../app/api/editor/layout/route");
  const endpoint = "http://localhost/api/editor/layout";

  const unauthenticated = await GET(new Request(`${endpoint}?history=1`));
  const wrongSecret = await GET(new Request(`${endpoint}?history=1`, {
    headers: { "X-Admin-Secret": "not-the-test-secret" },
  }));
  assert.equal(unauthenticated.status, 401, "Production history must reject anonymous reads.");
  assert.equal(wrongSecret.status, 401, "Production history must reject an incorrect secret.");

  const historyResponse = await GET(new Request(`${endpoint}?history=1`, {
    headers: { "X-Admin-Secret": testSecret },
  }));
  assert.equal(historyResponse.status, 200, "The temporary secret must authorize a PostgreSQL history read.");
  const history = await historyResponse.json() as { versions?: unknown[] };
  assert.ok(Array.isArray(history.versions), "The authorized route must return revision history.");

  const currentResponse = await GET(new Request(endpoint));
  assert.equal(currentResponse.status, 200, "The shared layout must be readable from PostgreSQL.");
  const current = await currentResponse.json() as {
    revision: number;
    modelSelections?: Record<string, unknown>;
  };
  assert.ok(Number.isInteger(current.revision), "The current layout must carry its database revision.");

  const invalidLayout = structuredClone(current);
  invalidLayout.modelSelections ??= {};
  invalidLayout.modelSelections.__route_smoke_invalid_asset = {
    assetId: "invalid-smoke-asset",
    url: "https://example.invalid/model.glb",
    resourceBaseUrl: "https://example.invalid/",
    format: "GLB",
    origin: "En juego",
  };

  const invalidPublish = await POST(new Request(endpoint, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "If-Match": `"${current.revision}"`,
      "X-Admin-Secret": testSecret,
    },
    body: JSON.stringify(invalidLayout),
  }));
  assert.equal(invalidPublish.status, 422, "Invalid model URLs must be rejected before publication.");

  const afterResponse = await GET(new Request(endpoint));
  assert.equal(afterResponse.status, 200);
  const after = await afterResponse.json() as { revision: number };
  assert.equal(after.revision, current.revision, "A rejected layout must not create a PostgreSQL revision.");

  console.log(JSON.stringify({
    anonymousHistory: unauthenticated.status,
    wrongSecretHistory: wrongSecret.status,
    authorizedHistory: historyResponse.status,
    historyCount: history.versions.length,
    invalidPublish: invalidPublish.status,
    revisionBeforeAndAfter: current.revision,
  }));
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : "Village layout route smoke failed.");
  process.exitCode = 1;
});
