# Etheria API contracts for the Godot client

Source: apps/api/src/app.ts and apps/api/src/routes/*.ts in the current Etheria monorepo. The API uses Hono and listens on port 4000 by default. The React app currently calls it through its /api proxy. Godot will use a configurable base URL, defaulting to http://127.0.0.1:4000.

## Transport and authentication

- JSON requests use Content-Type: application/json and Accept: application/json.
- Authentication is a server session cookie named etheria_session. Login/register return JSON and set the HTTP-only cookie; protected routes read that cookie. The API middleware does not currently accept a bearer token.
- Native Godot HTTPRequest can retain and resend the session cookie. Godot Web routes API calls through the current browser origin's `/api` Next rewrite, including PATCH, so browser auth uses the same-origin cookie and avoids direct API CORS. The Next host must keep the `/api/:path*` rewrite pointed at the game API; direct cross-origin web API access is unsupported.
- On Web startup the client must call `/auth/me` even when its native cookie store is empty: the browser owns the same-origin cookie and Godot must not try to read or set the forbidden `Cookie` header. On native platforms it restores only when a saved session cookie exists.
- Direct API CORS currently allows http://localhost:3000 plus WEB_ORIGIN entries, allows credentials and lists GET, POST, PUT, DELETE, OPTIONS. PATCH is used by existing routes but is not in the declared CORS method list; Godot Web avoids that cross-origin path through the same-origin Next rewrite. Any direct cross-origin client still needs the API CORS list updated.
- Errors are JSON, commonly { error, code }. Validation errors include an issues array. 401 means session invalid/expired; 403 may mean forbidden or banned; clients must keep those states distinct.
- The Godot client retries safe `GET` reads at most twice after a connection failure, timeout, HTTP 408, or 5xx response, with bounded exponential delays. It retries HTTP 429 only when the server supplies a positive numeric `Retry-After`, capped at three seconds. `GET /world/terrain-3d` has a 45-second attempt timeout and one retry because its binary body is larger. Mutating requests are never retried automatically, avoiding duplicate builds, marches, trades or claims when the response is lost. Authentication and validation errors are returned immediately.
- Android exports read `etheria/android_api_base_url`; it must be a public HTTPS origin. The editor continues to use `etheria/api_base_url` (localhost by default), and `ETHERIA_API_URL` can override either for local device testing. The Android loopback address points to the handset, not the developer machine.
- Login returns `{ error: "banned", reason, bannedUntil }` with HTTP 403 for a suspended account. The Godot login screen presents the reason and UTC expiry when supplied; it never treats the suspension as a bad password.
- GET /health is public. World terrain-3d is binary gzip with EWM3 format header, not JSON.

## Route inventory

Auth labels: public means no session middleware in the route; session means requireMatecitoAuth; admin means requireAdmin or the admin-only route group. Business logic and Zod schemas in the named route/domain files remain canonical.

### Health and account
| Method | Path | Access | Contract purpose |
|---|---|---|---|
| GET | /health | public | API status and server time |
| POST | /auth/register | public | Create account/session; email, password, optional name/cityName/remember |
| POST | /auth/login | public | Create session; email, password, remember; may return banned details |
| POST | /auth/logout | public | Revoke current cookie session |
| GET | /auth/me | cookie optional | Validate current session and return user, cityId, worldId |
| PATCH | /auth/heraldry | session | Persist validated player shield configuration |

### Worlds and city
| Method | Path | Access | Contract purpose |
|---|---|---|---|
| GET | /worlds | public | Active worlds and population/season summary |
| GET | /worlds/:id/config | public | World rules/configuration |
| POST | /city/bootstrap | session | Ensure player profile and starter city; accepts worldId, race and optional cityName |
| POST | /city/create | public legacy | Guest starter city flow; do not use for authenticated registration |
| GET | /city/list/all | session | City targets in the resolved world |
| GET | /city/ranking/all | session | City ranking in the resolved world |
| PATCH | /city/:id/name | session | Rename owned city |
| GET | /city/world-map | session | Public map entities filtered for player's world |
| GET | /city/world/movements | session | Active world troop/caravan movements |
| GET | /city/:id/play-initial | session | Initial snapshot, active battles, reports, alerts, techs and season |
| GET | /city/:id/public | public with optional same-world stats | Public city/player card; does not return private resources/troops |
| GET | /city/:id | session, owner | Full owned city state/resources/queues |
| POST | /city/:id/build | session, owner | Start construction |
| POST | /city/:id/buildings/:buildingId/upgrade | session, owner | Upgrade a building |
| POST | /city/:id/build-queues/:queueId/cancel | session, owner | Cancel construction |
| POST | /city/:id/train | session, owner | Queue unit training |
| POST | /city/:id/training-queues/:queueId/cancel | session, owner | Cancel unit training |
| POST | /city/:id/attack | session, owner | Launch city attack |
| POST | /city/:id/trade | session, owner | Send resources/caravan |
| GET | /city/:id/queue | session, owner | Current construction/training queues |
| GET | /city/:id/battles/reports | session, owner | Battle reports |
| POST | /city/:id/battles/reports/:reportId/read | session, owner | Mark battle report read |
| GET | /city/:id/battles/active | session, owner | Active marches/battles |
| GET | /city/:id/techs | session, owner | Technology definitions and progress |
| POST | /city/:id/research | session, owner | Start research |
| POST | /city/:id/research-queues/:queueId/cancel | session, owner | Cancel research |

### World exploration and barbarian actions
| Method | Path | Access | Contract purpose |
|---|---|---|---|
| POST | /world/scout | session | Scout target city/camp |
| GET | /world/season | public | Current season state |
| GET | /world/state | public | Active world state |
| GET | /world/config | public | Rules/config for selected world |
| GET | /world/regions | public | Region definitions |
| GET | /world/region-map | public | Cell-to-region mapping |
| GET | /world/region-borders | public | Renderable region boundary data |
| GET | /world/points-of-interest | public | POIs and map decoration |
| GET | /world/roads | public | Deterministic road graph/paths |
| GET | /world/barbarians | public | Active barbarian camps |
| GET | /world/barbarians/:id | public | Camp detail |
| POST | /world/barbarians/:id/attack | session | Attack a barbarian camp |
| GET | /world/barbarian-alerts/:cityId | session | Incoming barbarian alerts |
| POST | /world/barbarian-alerts/:id/read | session | Mark barbarian alert read |
| GET | /world/winter-pressure/:cityId | session | Winter pressure on a city |
| GET | /world/terrain | public | Existing terrain serialization |
| GET | /world/terrain-3d | public binary | EWM3 gzip terrain arrays |
| GET | /world/terrain-image | public image | Terrain overview render |
| GET | /world/terrain-tile/:z/:x/:y | public image | Terrain map tile |
| POST | /world/admin/repair-terrain | admin | Repair invalid terrain/entity placement |

### Social, trade, progression and reports
| Method | Path | Access | Contract purpose |
|---|---|---|---|
| GET, POST | /alliances/me and /alliances | session | Read membership or create an alliance |
| POST, PATCH | /alliances/:id/join, /alliances/me, /alliances/me/leave, /alliances/me/disband | session | Join/update/leave/disband |
| POST, PATCH | /alliances/members/:memberId/kick, /role, /transfer | session | Membership management |
| POST | /alliances/diplomacy/peace | session | Propose peace |
| POST | /alliances/diplomacy/:id/break | session | Break treaty |
| POST | /alliances/objectives/:id/contribute | session | Contribute to alliance objective |
| GET, POST | /chat/messages | session | Read/send world or alliance chat |
| GET, POST | /mail/messages | session | Read/send player mail |
| POST | /mail/messages/:id/read | session | Change mail read state |
| GET, POST | /market/offers | session | List/create trade offers |
| POST | /market/offers/:id/accept | session | Accept offer |
| GET | /reports | session | List game reports |
| POST | /reports/:id/read | session | Mark report read |
| GET | /notifications | session | List notifications |
| POST | /notifications/:id/read, /notifications/read-all | session | Mark notifications read |
| GET | /activity | session | Activity feed |
| GET | /achievements | session | Player achievements |
| GET | /quests | session | Quest list |
| POST | /quests/:id/claim | session | Claim quest reward |
| POST | /quests/events/open-map | session | Record map-open quest event |
| GET | /daily-quests | session | Daily quest list |
| POST | /daily-quests/:id/claim | session | Claim daily reward |
| GET | /rankings | session | World/category ranking |
| GET | /rankings/my-rank | session | Current player's placement |
| GET | /rankings/bots | session | Separate bot ranking |
| GET, POST | /rally/active and /rally | session | List/create rally |
| POST | /rally/:id/join, /rally/:id/cancel | session | Join/cancel rally |
| GET | /conquest/status/:cityId | session | Protection/conquest status |
| POST | /espionage/send | session | Launch espionage |
| GET | /espionage/missions | session | Espionage missions |
| GET | /events/current | public | Current events |
| GET | /events/effect | session | Player/world event effects |
| GET | /wonder | public | Wonder status |
| POST | /wonder/attack | session | Participate in wonder attack |
| GET | /tutorial/step | session | Current tutorial step |
| POST | /tutorial/advance, /tutorial/complete | session | Advance or complete tutorial |

### Administration
Admin routes are separate from player UI and must remain unavailable to regular users:
- /admin/ops: GET status, logs and perf; POST restart, rebuild, deploy and reset-world.
- /admin/users: GET list, audit and detail; POST ban, unban, mute, unmute and kick.
- /admin/chat: GET messages and DELETE a message.
- /admin/stats: GET overview, timeseries, top-players and bots.
- /admin/bots: GET/list, POST/create/tick/ensure-population, PATCH status and DELETE bot.

## Binary and timing details

- `GET /world/terrain-3d?worldId=<id>` returns `application/vnd.etheria.world-terrain`, `X-Etheria-Terrain-Format: EWM3`, with gzip transfer encoding. Godot `HTTPRequest` enables gzip handling and the parser also accepts a gzip byte stream. The decompressed body starts with ASCII `EWM3`; five little-endian uint32 values follow at offsets 4, 8, 12, 16 and 20 (`cols`, `rows`, `width`, `height`, `seed`). Starting at byte 24 are five `cols*rows` byte arrays in order: biome code, height, river flow, lake mask and moisture. Terrain positions preserve the web convention: `x=col/(cols-1)*width-width/2`, `z=row/(rows-1)*height-height/2`, elevation=`heightByte*12`. Do not invent a second generator.
- `GET /city/world-map?worldId=<id>&cityId=<id>` is session protected and returns `{ worldId, map, spawn, cities, barbarianCamps }`. City fields are server-whitelisted public identity, location, power, race and heraldry fields; camp map items contain public camp identity, level, archetype, position, status and estimated power. The Godot map must not infer private resource or troop counts.
- `GET /city/world/movements?worldId=<id>&cityId=<id>` is session protected and returns active movements with endpoints, absolute timestamps, status and optional waypoints. The client animates the visual unit along that server path; it does not resolve the movement.
- Roads, region definitions, region map and POI/decorations are public reads from `/world/roads`, `/world/regions`, `/world/region-map` and `/world/points-of-interest`, all scoped by the selected world. WorldMap3D requests them with the same `worldId` as the authenticated city.
- WorldMap weather is visual client state derived deterministically from the EWM3 seed, biome, moisture and height plus camera region, season and a 15-minute time bucket. It does not represent a server gameplay modifier. Godot uses the HTTP `Date` response header to reduce local clock drift; if unavailable, visuals use the device clock.
- `POST /city/:id/train` accepts `{ "unitType": <UnitType>, "count": 1..1000 }`. Godot mirrors the web UI research gates for Cavalry (`HORSE_BREEDING`), Siege/Catapult (`SIEGE_ENGINEERING`) and Crossbowman (`REINFORCED_BOWS`). The route validates affordability and queue capacity, but the current human training action does not enforce those tech unlocks server-side; close that API gap before relying on it as a security rule. Godot does not calculate costs or durations and refreshes from the returned snapshot.
- `POST /city/:id/attack` accepts `{ targetCityId, units: [{ type, count }] }`. The client uses the authenticated active city as the source and submits a target in its selected world. The server enforces ownership, same-world rules, protection, troop availability and combat; after success Godot refreshes the city snapshot and displays the server travel time.
- `POST /world/scout` accepts `{ cityId, targetType: "CITY"|"BARBARIAN_CAMP", targetId }`. The Operations panel can scout either same-world cities or active map camps, and the selected camp panel also offers direct reconnaissance. The server consumes a spy on camp scouting and writes the private report; city scouting applies its own detection rules. `POST /espionage/send` accepts `{ spyCityId, targetCityId }` and returns a travel ETA; `GET /espionage/missions?cityId=...` lists the authenticated city's missions. Private intelligence stays in server-owned reports and is not reconstructed by the map client.
- `/rally/active?cityId=...` lists open rallies visible to the player's same-world alliance. `POST /rally` accepts `{ cityId, targetCityId?, targetCampId?, minutesUntilLaunch: 5..120 }`; `POST /rally/:id/join` accepts `{ cityId, units }`. The client can select one same-world rival city or active camp as the target; it sends exactly one target ID. Alliance membership, world match, launch state and unit counts are server-validated. Rally rows resolve target names from the same-world city/camp list.
- `POST /city/:id/build` accepts `{ type, positionX, positionY }` with grid coordinates from 0 through 24. The Godot city overview chooses a free position based on current building footprints; the server rechecks ownership, duplicate limits, collisions, resources and concurrent updates before creating the building. On success, Godot reloads the authenticated snapshot and shows the new building in the village.
- `GET /world/barbarians/:id` returns `{ camp, army: { units, power }, estimatedReward }`. `POST /world/barbarians/:id/attack` accepts `{ "cityId": <owned city UUID>, "units": [{ "type": "WARRIOR"|"ARCHER"|"CAVALRY"|"SIEGE"|"SPY", "count": >=1 }] }` and returns a battle id, travel seconds and absolute arrival time. The server checks ownership, camp activity, available units and terrain-based travel time, then deducts dispatched units; the client must not calculate combat outcomes or rewards.
- `GET /city/:id/battles/reports` returns recent reports for the owned city, including outcomes, losses and loot; barbarian reports are normalized into the same shape and marked `isBarbarian`. `POST /city/:id/battles/reports/:reportId/read` marks an owned PvP report read; synthetic barbarian report IDs are display-only and must not be sent to this route. `GET /city/:id/battles/active` returns active battles involving the owned city. These authenticated routes back the Godot Reports screen.
- `GET /alliances/me?worldId=<active city world>` returns the membership dashboard, same-world alliance list, gate, members, diplomacy, events, active effects and objective state. The gate reflects the server's Alliance Center level requirement. Create/join and membership changes use the existing `/alliances` routes; role and diplomacy permissions are enforced on the server. `PATCH /alliances/me?worldId=...` accepts publicIntro, forumText and/or a validated heraldry configuration. Objective contributions accept `{ cityId, resources }` and must use a city owned by the player in that alliance world. After every mutation, Godot refreshes the authenticated city snapshot and dashboard.
- `GET /city/:id/techs` returns the technology catalog with per-city level, requirements, eligibility, next cost/time and active research queues. The play snapshot includes the same shape as `techs`. `POST /city/:id/research` accepts `{ "techId": <TechType> }`; `POST /city/:id/research-queues/:queueId/cancel` cancels an owned active queue and applies the server-calculated refund. Godot shows the returned rules and refreshes the snapshot; it does not calculate bonuses, prerequisites or refunds.
- `GET /city/:id/play-initial` includes `city.buildingAvailability`, a server-calculated catalog for every building type. `lifecycle` distinguishes `UNBUILT` from `BUILT`; `state` distinguishes `UNBUILT`, `UNDER_CONSTRUCTION`, `OPERATIONAL` and `UPGRADING`; `status` adds whether a missing building is `AVAILABLE` or `BLOCKED`. Available entries include authoritative level-one cost and a suggested free grid position; blocked entries explain `NO_SPACE` or `NOT_ENOUGH_RESOURCES`. This is a read-only hint and can become stale. `POST /city/:id/build` remains authoritative: it checks uniqueness, the 25×25 city bounds, the full building footprint, collisions and affordability before charging resources. The current game action creates a level-one building immediately, so `UNDER_CONSTRUCTION` is rendered when an active construction queue is returned but is not newly introduced as an economic rule by this client migration.
- `GET /market/offers?cityId=<owned city>&worldId=<city world>` lists open, unexpired offers in that world. `POST /market/offers` accepts `{ cityId, giveResource, giveAmount, wantResource, wantAmount }`; the city must own a Market building and the server deducts the offered amount plus fee. `POST /market/offers/:id/accept` accepts `{ cityId }`; the server validates the buyer's Market, same-world membership and resources, performs the exchange transactionally and returns updated balances. The Godot panel refreshes the city snapshot after either action.
- `GET /city/list/all?worldId=<city world>&cityId=<owned city>` returns public city targets in the resolved world. `POST /city/:id/trade` accepts `{ recipientCityId, resources: { gold, wood, stone, food, gems } }`; both cities need Market buildings and must be in the same world. The API deducts resources and creates the timed caravan; the Godot client only chooses the target/amount and displays the returned travel time.
- `GET /city/world/movements?worldId=<city world>&cityId=<owned city>` includes active same-world caravan movements with public endpoints and server timestamps. The client may display routes and arrival estimates but must not infer delivery, disclose caravan contents, or resolve the worker action.
- `GET /chat/messages?channel=GLOBAL|ALLIANCE|PRIVATE&worldId=<active city world>` returns only messages visible to the authenticated user and an `allianceId` when applicable. `POST /chat/messages?worldId=<active city world>` accepts `{ channel, message, recipientUserId? }`. Private recipients must belong to the same world; alliance membership, blocks, moderation mutes, and rate limits are enforced server-side. Godot refreshes the selected channel every five seconds while the chat panel is open.
- `GET /mail/messages` returns an authenticated user's inbox, sent messages and unread count. `POST /mail/messages` accepts `{ recipientCityId, subject, body }`; the target city determines the recipient and must satisfy the server's world and block rules. `POST /mail/messages/:id/read` accepts `{ read: true|false }` and only changes a message owned by the recipient.
- `GET /blocks` returns the authenticated user's blocked player IDs and names. `POST /blocks` accepts `{ userId }`; `DELETE /blocks/:userId` removes that block. The client does not attempt to locally override moderation or visibility rules.
- `GET /rankings?category=<power|military|defense|commerce|pve|development>&worldId=<active city world>&limit=50&page=1` returns public aggregate rows for human players in a verified world. `GET /rankings/my-rank?category=...&worldId=...` returns the current player's position and aggregate power. Bot classification is a separate `/rankings/bots` route and is not mixed into human rankings. Never display private resource, troop or battle payload data from these rows.
- `GET /events/current` returns the active event, today's event, upcoming schedule and UTC timing. Event modifiers remain server-owned; the client calendar is informational. `GET /wonder` returns current wonder control/progress. `POST /wonder/attack` accepts `{ cityId, units: [{ type, count }] }`; the server checks alliance/world membership, available troops and battle rules. Godot submits the owned city and selected units, then reloads the city snapshot on success; it does not resolve the battle or award control locally.
- `GET /world/barbarian-alerts/:cityId` returns warnings for the authenticated player's city; `POST /world/barbarian-alerts/:id/read` marks an owned warning as read. `GET /world/winter-pressure/:cityId` returns season, zone, current food, consumption, net balance, starvation estimate and winter state for an owned city. These are reports from server state; Godot does not simulate attacks or apply seasonal resource changes.
- `GET /tutorial/step` returns the account's current tutorial step; `POST /tutorial/advance` increments it up to step 4 and `POST /tutorial/complete` sets it complete. The tutorial text is client copy, while progress is stored by the authenticated API.
- Time-based queues are returned with absolute server timestamps. The client displays countdowns using serverTime when present and refreshes after completion; client clocks do not resolve or complete queues.
- Use the city id and world id returned by authenticated API data. Do not trust a locally saved city id as authority.

