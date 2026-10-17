# Unity client API contracts

Source of truth: the existing Hono API in the Etheria monorepo (`apps/api/src/routes/*`) and its deployed configuration. The Unity client must not edit or replace backend behavior as part of the client migration.

## Transport and identity

- JSON uses `Accept: application/json` and `Content-Type: application/json`.
- Authentication is the HTTP-only `etheria_session` cookie. The API does not accept bearer tokens. Native Unity keeps only the cookie pair needed for the session in a device-local store; browser builds use the browser's same-origin cookie and must not try to set/read `Cookie` from WebGL code.
- API base URL is environment/configuration driven. Editor local development defaults to `http://127.0.0.1:4000`; Android and standalone Unity defaults are `https://api.conquestofetheria.com`, editable on `EtheriaApiClient` in the Boot scene. Native builds can override through `ETHERIA_API_URL`. Web uses the app-origin `/api` proxy where configured.
- WebGL's realtime gateway URL is separately configurable in `EtheriaApiClient`, because a site's `/api` HTTP rewrite does not guarantee that its host proxies WebSocket upgrades. The current OVH target uses `wss://api.conquestofetheria.com/realtime`; local WebGL deployments should set their own gateway URL. The production API `/health` returned HTTP 200 on 2026-10-13. The web-origin `https://conquestofetheria.com/api/health` returned HTTP 502 in the same check; WebGL same-origin routing remains unverified.
- GET may use bounded retry on network/timeout/408/5xx and server-directed 429. Mutations are never blindly retried; use server-supported idempotency keys only when a contract defines them.
- Parse `{ error, code, issues }` without assuming every error has every field. A 401 expires the session; 403 is authorization/suspension and must not be shown as a bad password.

## Authenticated realtime

- `POST /auth/realtime/ticket` uses the current cookie session and accepts `{ cityId, worldId }`. The server verifies the city belongs to the account/world and returns a single-use ticket that expires after 30 seconds.
- Connect to `ws(s)://<API-origin>/realtime`, then send `{ type: "AUTH", ticket, lastEventId }` as the first text frame. The ticket, not a browser/native cookie header, authenticates the socket.
- Gateway controls include `AUTH_OK`, `EVENT` (`eventId`, `eventType`, optional world/city/region metadata and event data), `REPLAY_COMPLETE`, `SNAPSHOT_REQUIRED`, `PING`/`PONG`, and subscription acknowledgements. Replay cursors are decimal strings; clients must not parse them as floating-point numbers.
- Unity's native client and WebGL browser bridge implement this handshake, replay cursor, reconnection and recent-event deduplication for chat events. WebGL uses the browser's `WebSocket` through a small Unity `.jslib` plugin; both transports refresh chat from REST rather than trusting event payloads. The source integration is in place, but an actual WebGL build and live browser session still need verification. Map AOI, movement/rally and alliance-dashboard events are not yet consumed.

## First playable flow

| Method/path | Use |
|---|---|
| `GET /health` | Connectivity check; public, includes server time/status |
| `POST /auth/register` | `{ email, password, name?, cityName?, remember? }`; creates account/session, does not create a city in the current service |
| `POST /auth/login` | `{ email, password, remember? }`; returns user and optional cityId/worldId; may return banned details with 403 |
| `GET /auth/me` | Restore/validate current cookie session; 401 means signed out |
| `GET /auth/worlds` | Authenticated active worlds, current user's cities grouped per world, and race definitions |
| `POST /city/bootstrap` | Existing selection: `{ worldId, cityId? }`; new city: `{ worldId, race, cityName? }`; server chooses/creates city and returns authoritative IDs |
| `GET /city/:id/play-initial` | Authenticated initial game snapshot; ownership required. `city.units` and keyed `city.unitCatalog` include owned counts, server unlock state, stats, per-unit costs and base training time |
| `GET /city/:id` | Full owned city snapshot including resources and queues |
  | `POST /city/:id/build` | `{ type, positionX, positionY }`; the client takes an available building type and suggested grid position from `city.buildingAvailability` in `play-initial`; server rechecks ownership, uniqueness, bounds, occupancy and resources, then creates the level-1 building and deducts cost |
| `GET /city/:id/techs` | Authenticated technology catalog and city progress; includes `techs` with current/max level, server availability/block reason, next-level cost/time, prerequisites, plus the active research and queue |
| `POST /city/:id/research` | `{ techId }`; server checks requirements, queue slots, resources and active event timing, then deducts cost and schedules the research |
| `GET /city/list/all?cityId=:ownedCity&worldId=:world` | Same-world public city candidates for target selection; Unity filters the current player's own cities and displays only public name, coordinates, alliance, and power |
| `POST /city/:id/attack` | `{ targetCityId, units: [{ type, count }] }`; server verifies ownership, world, target protection and unit availability, atomically deducts units, then schedules the battle march |
| `GET /world/barbarians/:campId` | Public camp detail `{ camp, army, estimatedReward }`; Unity calls this only for a camp selected from the authenticated viewport of the active world |
| `POST /world/barbarians/:campId/attack` | `{ cityId, units: [{ type, count }] }`; supported camp force types are WARRIOR, ARCHER, CAVALRY, SIEGE and SPY. The API verifies ownership, active camp, same world and unit availability before consuming troops and scheduling the march |
| `POST /world/scout` | `{ cityId, targetType: "CITY"|"BARBARIAN_CAMP", targetId }`; server validates the target, resolves detection, consumes/losses spies as applicable and creates the private intelligence report |
| `POST /espionage/send` | `{ spyCityId, targetCityId }`; server validates same-world/protection and spy availability, consumes one spy and creates a timed mission |
| `GET /city/:id/battles/active` | Owned-city active incoming/outgoing and barbarian marches; Unity displays these without resolving or changing them locally |
| `GET /espionage/missions?cityId=:ownedCity` | Recent espionage missions launched by the owned city |

## World terrain streaming (EWC1)

| Method/path | Use |
|---|---|
| `GET /world/terrain/manifest?worldId=:id` | Public world terrain manifest: EWC1 version, world/revision, dimensions, chunk size/count, LOD steps, layer order and cache key |
| `GET /world/terrain/chunks/:cx/:cy?worldId=:id&lod=1\|2\|4&version=:terrainVersion` | Public gzip EWC1 chunk; response headers identify format, terrain revision, chunk and LOD |
| `GET /world/layers/viewport?worldId=:id&minX=:x&minY=:y&maxX=:x&maxY=:y&zoom=0..4` | Bounded static layers for one visible rectangle: terrain revision, cropped region-map window, roads, region centroids, POIs, decorations and truncation flags. This is static map presentation and contains no player/troop state. |
| `GET /world/season?worldId=:id` | Public current season state for that world. Unity uses `season.currentSeason` only to derive cosmetic temperature/weather; timestamps remain server-authored, and weather never changes gameplay. |
| `GET /world/map/search?worldId=:id&q=:query&kind=all|city|alliance|poi|coordinate` | Authenticated, same-world public search for city/alliance/POI names or an `x,y` coordinate. Results expose display identity and strategic coordinates only; the server verifies that the account owns a city in the requested world. |
| `GET /world/map/favorites?worldId=:id` | Lists the authenticated player's saved locations in that world. |
| `POST /world/map/favorites` | `{ worldId, kind: CITY|POI|COORDINATE, targetId?, x?, y?, label? }`; server resolves city/POI coordinates, bounds-checks coordinate favorites and enforces the per-world limit. Upsert is idempotent. |
| `DELETE /world/map/favorites/:id?worldId=:id` | Removes only the authenticated player's favorite in the specified world. |

EWC1 v1 has a 52-byte little-endian header followed by five row-major byte arrays in manifest order: `biome`, `height`, `riverFlow`, `lakeMask`, `moisture`. The server currently advertises 64-cell chunks and LOD steps 1/2/4; the client reads chunk size from the manifest rather than assuming it globally. The payload may reach Unity already decompressed by the platform handler, so the decoder accepts both gzip and raw packets. A 409 `TERRAIN_VERSION_STALE` requires a fresh manifest and discarding in-flight chunks from the previous revision. Chunk data is bounded and validated against both the header and manifest before it may be meshed.

The static-layer viewport is also revision-checked before its geometry is aligned to streamed heights. Roads use strategic `{x,y}` points, POIs use `{id,type,name,x,y}`, region summaries use centroid coordinates, and cropped region IDs are base64 row-major bytes with global grid dimensions and origin offsets.

Register returns no city; onboarding therefore continues through world/race selection and `POST /city/bootstrap`. If a user already has a city, the client offers the city returned by `/auth/worlds` and does not guess race/world IDs.

## Follow-on route groups

Construction/research/training/cancel: `POST /city/:id/build` with `{ type, positionX, positionY }`, `/city/:id/buildings/:buildingId/upgrade`, `/city/:id/build-queues/:queueId/cancel`, `/city/:id/research` with `{ techId }`, `/city/:id/research-queues/:queueId/cancel`, `POST /city/:id/train` with `{ unitType, count }` (`count` 1–1000), `/city/:id/training-queues/:queueId/cancel`, `/city/:id/queue`. Building availability and suggested placement are read from the owned city’s `play-initial` snapshot; create revalidates uniqueness, bounds, occupancy, and resources. Technology/unit unlocks, queue capacity, costs, resource deduction, event-adjusted timing and persistence remain server-authoritative.

Map: `/world/terrain/manifest`, regional terrain chunk routes, legacy `/world/terrain-3d` (EWM3 gzip), `/city/world-map`, `/city/world/movements`, `/world/barbarians`, roads, regions, POI and season routes. Exact payloads and bounds must be read from the route implementation before adding DTOs.

Social/progression: `/chat/*`, alliance routes, `/mail/*`, `/blocks`, `/rankings`, `/quests`, `/daily-quests`, `/achievements`, `/events/current`, `/wonder`, tutorial, reports, and notification routes. Realtime reuses the authenticated ticket/WebSocket/outbox protocol. Implement each from current route schemas; do not infer payloads from labels.

Rallies: `GET /rally/active?cityId=:ownedCity`, `POST /rally` with `{ cityId, targetCityId? | targetCampId?, minutesUntilLaunch? }`, `POST /rally/:id/join` with `{ cityId, units }`, and `POST /rally/:id/cancel` (optional `worldId` query). The Unity military modal now reads open rallies and exposes create for its selected city/camp target, join using the selected troop counts, and creator-city cancel. The server requires same-world alliance membership and validates target/world, launch time and troop availability; authorized-account launch behavior remains unverified.

### Mail and reports (current Unity slice)

- `GET /mail/messages` returns `{ inbox, sent, unreadCount }` (up to 40 received and 20 sent). Mail detail includes sender/recipient identity, subject, body, `readAt`, and timestamp.
- `POST /mail/messages` accepts `{ recipientCityId, subject, body }`; Unity builds recipient choices only from authenticated `/city/list/all?cityId=...&worldId=...` results and excludes the current player. The API remains authoritative for blocked users and final send validation.
- `POST /mail/messages/:id/read` accepts `{ read: boolean }` and changes the recipient's read state.
- `GET /reports` returns up to 50 private game reports and an unread count. `POST /reports/:id/read` marks a report for the authenticated user as read.
- `GET /city/:id/battles/reports` returns recent battle/barbarian results for an owned city; `POST /city/:id/battles/reports/:reportId/read` marks an eligible battle report read. Unity displays the returned summaries/losses/loot and never resolves or edits a battle.
- Unity refreshes these REST views on open and explicit refresh. Live delivery through the existing WebSocket is not part of this slice.

### Market and caravans (current Unity slice)

- `GET /market/offers?worldId=:world&cityId=:ownedCity` returns open offers visible in the player's world. Unity uses creator city/user IDs, resource amounts, expiry and the server-provided fee rate; it does not calculate fees or mutate offer state locally.
- `POST /market/offers` accepts `{ cityId, giveResource, giveAmount, wantResource, wantAmount }`; `POST /market/offers/:id/accept` accepts `{ cityId }`. Publishing, acceptance, fees, balances, ownership and same-world validation remain server-authoritative.
- `GET /city/list/all?worldId=:world&cityId=:ownedCity` supplies public same-world caravan destinations. `POST /city/:id/trade` accepts `{ recipientCityId, resources: { gold, wood, stone, food, gems } }`; the server validates both markets and cities, deducts resources and determines route duration/arrival.
- `GET /city/world/movements?worldId=:world&cityId=:ownedCity` supplies movement summaries. Unity shows only `TRADE` entries in the market panel and reads their public origin/destination/status/arrival fields.
- Unity refreshes these REST resources when the market opens or the player explicitly refreshes. Realtime movement changes are not part of this slice.

### Alliances (current Unity slice)

- `GET /alliances/me?worldId=:world` returns the server-computed city gate, membership, active-world alliance directory and (for a member) members, diplomacy, recent events, active effects and objectives. The member record's `alliance` property carries the alliance identity and presentation.
- `POST /alliances?worldId=:world` accepts `{ name, tag }`; `POST /alliances/:allianceId/join?worldId=:world` joins an existing alliance. The server checks the city/world, Alliance Center level and existing membership.
- `PATCH /alliances/me?worldId=:world` accepts `publicIntro` and/or `forumText` (2–600 and up to 2400 characters respectively, per the shared schema), or a `heraldry` configuration `{ shape, primaryColor, secondaryColor, symbol, pattern }`. Server role checks allow edits only to leader/officers; allowed heraldry choices are defined in `packages/shared/src/heraldry.ts`.
- Membership actions are `POST /alliances/me/leave`, `POST /alliances/me/disband`, `POST /alliances/members/:memberId/kick`, `PATCH /alliances/members/:memberId/role` with `{ role: "MEMBER"|"OFFICER"|"DIPLOMAT" }`, and `POST /alliances/members/:memberId/transfer`. The server enforces leadership, target-role, membership and last-leader constraints; the Unity UI mirrors known rules but treats API responses as final.
- `POST /alliances/diplomacy/peace?worldId=:world` accepts `{ targetAllianceId, durationHours }` where duration is 1–168; `POST /alliances/diplomacy/:treatyId/break?worldId=:world` breaks a treaty and applies server-owned effects. The dashboard is the source for treaty status and expiry.
- `POST /alliances/objectives/:objectiveId/contribute?worldId=:world` accepts `{ cityId, resources: { gold, wood, stone, food, gems } }`. The server verifies the owned city is in the alliance world, deducts resources and updates the objective.
- Unity renders member roles, diplomacy, objectives, effects and recent history from the dashboard and refreshes after mutations. Alliance activity is not yet delivered to this modal in real time; do not treat its last read as live state. The API currently returns member `userId` values rather than public player names in this dashboard.

## Privacy and authority

Server-provided IDs, resources, queues, prices, travel/combat results, memberships, and visibility are authoritative. Never include private troop/resource/battle payloads in public UI. Client presentation may interpolate approved timestamps but cannot complete a queue, resolve movement/combat, or award rewards locally.
