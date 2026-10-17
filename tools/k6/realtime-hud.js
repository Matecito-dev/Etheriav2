import http from "k6/http";
import ws from "k6/ws";
import exec from "k6/execution";
import { check, sleep } from "k6";
import { Counter, Rate, Trend } from "k6/metrics";

const targetEnv = (__ENV.TARGET_ENV || "").toLowerCase();
const apiBase = (__ENV.API_BASE_URL || "").replace(/\/$/, "");
const realtimeBase = (__ENV.REALTIME_URL || "").replace(/\/$/, "");
const targetConnections = Number.parseInt(__ENV.TARGET_CONNECTIONS || "5", 10);
const reconnectProbe = __ENV.RECONNECT_PROBE === "true";
const maxStartsPerMinute = Number.parseInt(__ENV.MAX_CONNECTION_STARTS_PER_MINUTE || (reconnectProbe ? "10" : "15"), 10);
const holdSecondsOverride = Number.parseInt(__ENV.SOCKET_HOLD_SECONDS || "0", 10);
const authFixturesPath = __ENV.AUTH_FIXTURES_FILE || "";

const localHosts = new Set(["localhost", "127.0.0.1", "::1"]);
const productionHosts = new Set([
  "conquestofetheria.com",
  "www.conquestofetheria.com",
  "api.conquestofetheria.com",
]);

function hostOf(value) {
  const match = value.match(/^[a-z][a-z0-9+.-]*:\/\/([^/:?#]+)/i);
  if (!match) throw new Error("API_BASE_URL y REALTIME_URL deben incluir protocolo y host.");
  return match[1].replace(/^\[|\]$/g, "").toLowerCase();
}

function validateTarget() {
  if (!apiBase || !realtimeBase || !authFixturesPath) {
    throw new Error("Definí API_BASE_URL, REALTIME_URL y AUTH_FIXTURES_FILE para un entorno de prueba.");
  }
  const apiHost = hostOf(apiBase);
  const realtimeHost = hostOf(realtimeBase);
  if ([...productionHosts].some((host) => apiHost === host || apiHost.endsWith(`.${host}`)
      || realtimeHost === host || realtimeHost.endsWith(`.${host}`))) {
    throw new Error("Este test rechaza dominios de producción de Etheria.");
  }
  if (targetEnv === "local") {
    if (!localHosts.has(apiHost) || !localHosts.has(realtimeHost)) {
      throw new Error("TARGET_ENV=local solo permite localhost, 127.0.0.1 o ::1.");
    }
    return;
  }
  if (targetEnv === "staging") {
    const allowed = new Set((__ENV.STAGING_HOST_ALLOWLIST || "")
      .split(",").map((host) => host.trim().toLowerCase()).filter(Boolean));
    if (__ENV.ALLOW_STAGING_LOAD_TESTS !== "I_UNDERSTAND_THIS_IS_NOT_PRODUCTION"
        || !allowed.has(apiHost) || !allowed.has(realtimeHost)) {
      throw new Error("Staging requiere opt-in explícito y ambos hosts exactos en STAGING_HOST_ALLOWLIST.");
    }
    return;
  }
  throw new Error("TARGET_ENV debe ser local o staging. No existe un modo producción.");
}

validateTarget();

const fixtures = JSON.parse(open(authFixturesPath));
if (!Array.isArray(fixtures) || fixtures.length < targetConnections) {
  throw new Error("AUTH_FIXTURES_FILE debe contener al menos un fixture único por conexión objetivo.");
}
const usedCookies = fixtures.slice(0, targetConnections).map((item) => item?.cookie).filter(Boolean);
const usedUsers = fixtures.slice(0, targetConnections).map((item) => item?.userId).filter(Boolean);
if (usedCookies.length !== targetConnections || new Set(usedCookies).size !== targetConnections
    || usedUsers.length !== targetConnections || new Set(usedUsers).size !== targetConnections) {
  throw new Error("Cada conexión requiere sesión y usuario únicos; no se imprimen sus valores.");
}
for (const item of fixtures.slice(0, targetConnections)) {
  if (typeof item.cityId !== "string" || typeof item.worldId !== "string" || typeof item.userId !== "string") {
    throw new Error("Cada fixture requiere userId, cityId y worldId propios del entorno de prueba.");
  }
}
if (!Number.isInteger(targetConnections) || targetConnections < 1 || targetConnections > fixtures.length) {
  throw new Error("TARGET_CONNECTIONS debe ser un entero positivo cubierto por los fixtures.");
}
if (!Number.isInteger(maxStartsPerMinute) || maxStartsPerMinute < 1 || maxStartsPerMinute > (reconnectProbe ? 10 : 15)) {
  throw new Error("La tasa excede los límites seguros del ticket WebSocket para una única IP.");
}

// Keep ticket requests under the current 20/min/IP limiter (15/min normally,
// 10/min for the two-ticket reconnect probe). One fixture maps to one user.
const rampSeconds = Math.max(1, Math.ceil(targetConnections * 60 / maxStartsPerMinute));
const holdSeconds = reconnectProbe
  ? Math.max(1, Math.min(holdSecondsOverride || 3, 30))
  : Math.max(holdSecondsOverride || 0, rampSeconds + 30);
const preAllocatedVUs = targetConnections;

export const options = {
  scenarios: {
    realtime_hud: {
      executor: "constant-arrival-rate",
      rate: targetConnections,
      timeUnit: `${rampSeconds}s`,
      duration: `${rampSeconds}s`,
      preAllocatedVUs,
      maxVUs: targetConnections,
      gracefulStop: `${holdSeconds + 15}s`,
      exec: "realtimeHud",
    },
  },
  thresholds: {
    checks: ["rate>0.99"],
    http_req_failed: ["rate<0.01"],
    http_req_duration: ["p(95)<1500"],
    ws_authenticated: ["rate>0.99"],
    ws_auth_duration: ["p(95)<5000"],
    ws_duplicate_events: ["count==0"],
    ...(reconnectProbe ? { ws_reconnect_resumed: ["rate>0.99"] } : {}),
  },
};

const wsAuthenticated = new Rate("ws_authenticated");
const wsAuthDuration = new Trend("ws_auth_duration", true);
const wsPongDuration = new Trend("ws_pong_duration", true);
const wsEvents = new Counter("ws_events_received");
const wsDuplicateEvents = new Counter("ws_duplicate_events");
const snapshotRequired = new Counter("ws_snapshot_required");
const reconnectResumed = new Rate("ws_reconnect_resumed");

function sessionHeaders(fixture) {
  return { Cookie: fixture.cookie, "Content-Type": "application/json" };
}

function readHudSnapshot(fixture) {
  const url = `${apiBase}/auth/hud-summary?cityId=${encodeURIComponent(fixture.cityId)}&worldId=${encodeURIComponent(fixture.worldId)}`;
  const response = http.get(url, {
    headers: sessionHeaders(fixture),
    tags: { name: "GET /auth/hud-summary" },
  });
  check(response, {
    "HUD snapshot is authorized": (r) => r.status === 200,
    "HUD snapshot is scoped to fixture world": (r) => {
      try { return r.status === 200 && r.json("worldId") === fixture.worldId; } catch { return false; }
    },
  });
  return response.status === 200;
}

function issueTicket(fixture) {
  const response = http.post(`${apiBase}/auth/realtime/ticket`, JSON.stringify({
    cityId: fixture.cityId,
    worldId: fixture.worldId,
  }), {
    headers: sessionHeaders(fixture),
    tags: { name: "POST /auth/realtime/ticket" },
  });
  const valid = check(response, {
    "realtime ticket is issued": (r) => r.status === 200,
  });
  if (!valid) return "";
  try { return String(response.json("ticket") || ""); } catch { return ""; }
}

function openAuthenticatedSocket(fixture, ticket, cursor, expectedResume, durationSeconds) {
  let authenticated = false;
  let authMetricRecorded = false;
  let authLatestEventId = cursor;
  let latestEventId = cursor;
  let pingSentAt = 0;
  const seenEvents = new Set();
  const response = ws.connect(`${realtimeBase}/realtime`, { tags: { name: "WS /realtime" } }, (socket) => {
    socket.on("open", () => {
      socket.send(JSON.stringify({ type: "AUTH", ticket, ...(cursor ? { lastEventId: cursor } : {}) }));
    });
    socket.on("message", (raw) => {
      let message;
      try { message = JSON.parse(raw); } catch { return; }
      if (message.type === "AUTH_OK") {
        authenticated = true;
        authMetricRecorded = true;
        wsAuthenticated.add(true);
        check(message, { "single-use ticket authenticates socket": (m) => m.type === "AUTH_OK" });
        authLatestEventId = String(message.latestEventId || cursor || "");
        wsAuthDuration.add(Date.now() - socket.openedAt);
        reconnectResumed.add(expectedResume ? message.resumed === true : true);
        if (expectedResume && message.resumed !== true) snapshotRequired.add(1);
        socket.send(JSON.stringify({ type: "SUBSCRIBE", channel: `world:${fixture.worldId}` }));
        // The gateway intentionally rejects private chat room IDs. This is a
        // read-only authorization check and cannot subscribe to another user's data.
        socket.send(JSON.stringify({ type: "SUBSCRIBE", channel: "chat:PRIVATE:load-probe" }));
      } else if (message.type === "REPLAY_COMPLETE") {
        latestEventId = String(message.latestEventId || authLatestEventId || "");
      } else if (message.type === "SNAPSHOT_REQUIRED") {
        snapshotRequired.add(1);
        latestEventId = String(message.latestEventId || latestEventId || "");
      } else if (message.type === "SUBSCRIBED") {
        check(message, { "authorized world subscription accepted": (m) => m.channel === `world:${fixture.worldId}` });
      } else if (message.type === "SUBSCRIPTION_DENIED") {
        check(message, { "private chat room subscription denied": (m) => m.channel === "chat:PRIVATE:load-probe" });
      } else if (message.type === "EVENT") {
        wsEvents.add(1);
        const eventId = String(message.eventId || "");
        if (eventId && seenEvents.has(eventId)) wsDuplicateEvents.add(1);
        if (eventId) seenEvents.add(eventId);
      } else if (message.type === "PONG" && pingSentAt) {
        wsPongDuration.add(Date.now() - pingSentAt);
        pingSentAt = 0;
      }
    });
    socket.on("error", () => {
      if (!authMetricRecorded) {
        authMetricRecorded = true;
        wsAuthenticated.add(false);
      }
    });
    socket.on("close", () => {
      if (!authMetricRecorded) {
        authMetricRecorded = true;
        wsAuthenticated.add(false);
      }
    });
    socket.openedAt = Date.now();
    socket.setInterval(() => {
      if (!authenticated) return;
      pingSentAt = Date.now();
      socket.send(JSON.stringify({ type: "PING" }));
    }, 25_000);
    socket.setTimeout(() => socket.close(), durationSeconds * 1000);
  });
  check(response, { "WebSocket upgrade accepted": (r) => r && r.status === 101 });
  return { authenticated, latestEventId, authLatestEventId };
}

export function realtimeHud() {
  const index = exec.scenario.iterationInTest;
  const fixture = fixtures[index];
  if (!fixture) {
    check(false, { "iteration has a unique fixture": () => false });
    return;
  }
  if (!readHudSnapshot(fixture)) return;
  const rounds = reconnectProbe ? 2 : 1;
  let cursor = "";
  for (let round = 0; round < rounds; round++) {
    const ticket = issueTicket(fixture);
    if (!ticket) return;
    const result = openAuthenticatedSocket(fixture, ticket, cursor, round > 0, holdSeconds);
    if (!result.authenticated && round === 0) return;
    cursor = result.latestEventId || result.authLatestEventId || cursor;
    if (round === 0 && reconnectProbe) {
      readHudSnapshot(fixture); // REST resync check between short-lived sockets.
      sleep(1);
    }
  }
}
