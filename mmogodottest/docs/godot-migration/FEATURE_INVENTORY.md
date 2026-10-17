# Etheria feature inventory for the Godot port

Audit source: the Etheria monorepo at C:\\Users\\nexte\\OneDrive\\Escritorio\\programacion\\etheria. This inventory describes behavior found in the current React client, Hono API, shared package and Prisma schema. The backend remains authoritative during the migration.

## Player entry and account

- Public site and patch notes: landing page, version history and detail, privacy page.
- Account access: login, registration and mobile-specific login/register pages. Sessions use an HTTP-only cookie named etheria_session. A banned account receives the ban reason and expiry.
- Account identity: name, avatar, heraldry shield configuration, account creation date and moderation state. Godot renders the shared shield/banner configuration and edits it through the authenticated heraldry route; the API validates and persists it.
- First-run flow: choose an active world, choose one of four races (Human, Elf, Orc, Dwarf), then bootstrap a starter city. Existing players resume their city.
- World state is separate per world; identity, shield and achievements are global where the current data model says so.

## Main play shell

The /play route initializes authenticated game state, loads the player's city snapshot, watches notifications and synchronizes city data. The current view is a 3D village. A responsive HUD exposes the village, world map and social/progression panels. The old Pixi map source still exists but the current play view uses WorldMap3D.

### City, resources and construction

- Resources: gold, wood, stone, food and gems; current balances, storage capacity and hourly production. Server rules compute authoritative production, terrain modifiers and affordability. The client may animate projected balances between server updates.
- Buildings: Town Hall, Gold Mine, Lumber Mill, Quarry, Farm, Barracks, Stable, Alliance Center, Library, Storage, Tower and Market. Level, prerequisites, costs, construction duration, upgrade, queue progress and cancellation are server-owned.
- Construction: one or more timed build queues; queue completion is handled by workers and refreshed from server snapshots.
- Village presentation: published common layout, roads, walls, terrain, decorations and lights; player-owned buildings and levels are placed over it. Race-specific models and Orc yellow variants are visual choices. The editor lives under /dev/3d-assets and persists versioned layouts, revisions, asset references and prefabs.

### Army, research and combat

- Units: Warrior, Archer, Cavalry, Siege, Spy, Pikeman, Crossbowman and Catapult. Godot reads combat stats, researched modifiers, costs, base training durations and unlock states from the authenticated city snapshot; the server revalidates technology gates before enqueueing training.
- Training queues: create/cancel, timed completion and live counts.
- Research: technology catalog, prerequisites, research queue, levels and bonuses to production, units, walls and towers.
- PvP: city attacks, city/camp reconnaissance, city espionage, marching, active battles, arrivals, returns, battle reports, loot, read state and protection rules. Camp reconnaissance always consumes one spy and writes its report through the authenticated server action.
- Rallies: create, join and cancel coordinated attacks against a same-world player city or active barbarian camp.
- Conquest: current conquest/protection status and recovery display; this phase does not add actual city transfer.
- World movement terrain profile influences travel using the current server rules. Bot encounters are a separate classification from human PvP.

### World and exploration

- World selection and per-world season/state.
- V3 deterministic finite terrain: seed, dimensions, preset, elevation, biome/cell code, moisture, rivers, lakes and movement terrain profile. The client must consume the existing bytes and preserve coordinates.
- 3D strategic map: bounded isometric camera, zoom/pan, cities with player/alliance heraldry, barbarian camps, moving armies, roads, regions/borders, POIs, labels, relation colors and selection actions.
- Weather: deterministic regional weather derived from world seed, climate, season and time bucket; clouds, rain, snow, fog, storms, lightning and dust are presentation effects.
- Barbarian camps: camp levels/archetypes/status/power, detail panel, reconnaissance, attacks and rewards; camp targets for alliance rallies; barbarian army movement and attack alerts; winter pressure.
- Terrain editing and map administration are developer/admin tools, not player-authoritative terrain changes.

### Social, progression and world events

- Alliances: create/join/update/leave/disband, member roles/kicks/leadership transfer, world-scoped membership, heraldry, peace proposals/treaty breaks, effects, objectives and contributions.
- Communication: world/alliance chat; direct mail; read state; notifications; activity feed; battle and game reports; user blocks.
- Progression: tutorial step/advance/complete, quests, daily quests/claims, achievements, seasonal state and events, active buffs, wonders and rankings (military, defense, trade, PvE, development, power, plus bot rankings).
- Market: create and accept offers, resource movement and capacity checks.
- Profiles: public city/player details; same-world authenticated world statistics; shield/heraldry; city power and alliance identity.

### Administration and development

- Moderation/admin: users, audit, ban/mute/kick, chat moderation, operational status/logs/performance/restart/rebuild/deploy/reset, bot management and aggregate statistics.
- Development tools: 3D asset gallery, character gallery, village design workbench, asset/layout APIs and world terrain editor.
- Admin/development panels are inventoried here; their migration priority follows player parity and must not use production-dangerous operations by default.

## Authoritative boundaries

The API and PostgreSQL/Prisma own account/session validation, cities, resources, buildings, units, queues, combat, movement, alliances, messages and progression. Godot owns input, local presentation, camera, effects, UI, temporary client cache and accessible error/retry states. A client action never edits strategic state directly; it submits the matching API command and redraws from the response or refreshed snapshot.

## Parity rule

A feature is ported only after its API behavior, permission/error states, saved state, user-visible result and desktop/touch interaction have been checked against the current client. Reuse backend rules and existing assets; do not reimplement game balance in GDScript.

