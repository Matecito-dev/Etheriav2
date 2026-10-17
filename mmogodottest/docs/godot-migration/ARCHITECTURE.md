# Etheria Godot architecture

## Boundary

Godot is a new presentation/input client. The current Hono API, Prisma data layer and PostgreSQL database stay authoritative and are not replaced by a second game backend. Game calculations and permissions continue to execute on the server. The current React app remains a fallback until the Godot parity matrix passes.

## Project layout

- app/app.tscn: single application root and scene router.
- `app/auth_screen.tscn` + `app/auth_screen.gd`: login/registration and world/race-selection presentation. It emits validated intent signals; it does not make HTTP requests or own session state.
- `app/app_root.gd`: authentication/session coordination, bootstrap, global city snapshot/layout loading, cross-view refresh and feature/panel routing. Feature controllers own their domain requests and response handling.
- `app/game_shell.tscn` + `app/game_shell.gd`: reusable play composition `WorldLayer/ViewportHost/GameViewport/SceneSlot`, `HudLayer/VillageHUD` and `ModalLayer`. It mounts one active 3D scene and relays HUD/map/building events through signals; it has no database access or game rules.
- `features/village/`: 3D town, authoring and layout data; `camera/village_camera_rig.gd` owns bounded camera framing, pan, zoom and terrain extent, while terrain, roads, walls, sky/lighting, exterior landscape, decorations, lamps and NPC movement are scene components with explicit roots. Per-type building scenes share the selectable visual container; city state and editor actions remain coordinated by the village view.
- features/worldmap/: terrain chunks, feature-local terrain/water/cloud shaders and materials, a dedicated weather/day-night component, vegetation, city/camp/movement models and camera.
- `features/<owner>/ui/`: panels grouped beside the feature they operate. `shared/ui/theme/` supplies common styling; shared scenes provide buttons, panels, progress bars, tooltips, modal backdrop, icon buttons and resource counters.
- `features/chat/social_feature_controller.tscn`: owns chat/mail/block panel integration and its API request/response lifecycle; AppRoot supplies active game context and shared modal styling.
- `features/alliance/alliance_feature_controller.tscn`: owns alliance loading and mutation requests/responses (membership, roles, leadership, diplomacy and objectives); AppRoot only refreshes the authoritative city snapshot and reopens the panel after successful mutations.
- `features/combat/operations_feature_controller.tscn`: owns target/city/rally/mission reads and attack, scout, espionage and rally actions; AppRoot refreshes the authoritative city snapshot after completed strategic operations.
- `features/notifications/alerts_feature_controller.tscn`: owns notification/report/barbarian/winter reads and read-state mutations, including refreshing the selected alerts mode after a successful change.
- `features/quests/quest_feature_controller.tscn`: owns progression and tutorial panels, their reads/actions, stale-response checks, and the first map-open quest event; AppRoot refreshes city state after a reward claim.
- `features/profile/profile_feature_controller.tscn`: owns world/category ranking reads and public-profile navigation/loading; the API remains responsible for filtering private statistics.
- `features/heraldry/heraldry_feature_controller.tscn`: owns the player-emblem editor and authenticated persistence; the `EtheriaHeraldry` autoload remains the shared shield/banner renderer.
- `features/economy/market_feature_controller.tscn`: owns offer/city/movement reads and market/caravan mutations; AppRoot refreshes authoritative city state after successful transactions.
- `features/worldmap/world_events_feature_controller.tscn`: owns current-event/Wonder reads and attack submission; AppRoot refreshes the city snapshot after a server-accepted attack.
- `features/worldmap/barbarian_camp_feature_controller.tscn`: owns selected camp detail, attack and scouting requests/responses; AppRoot synchronizes city state and reopens the camp after scouting.
- `features/combat/battle_reports_feature_controller.tscn`: owns battle-report/active-battle reads and report-read mutations; reading is reflected after a fresh API response.
- `features/city/city_actions_feature_controller.tscn`: owns building upgrade/construction, unit training, research and queue-cancel request/response lifecycles; it requests a fresh authoritative city snapshot after successful actions.
- `features/village/ui/village_hud.tscn` is the shared responsive HUD used by Play and the standalone `dev/village_hud_lab.tscn`; it owns layout/presentation and emits destination IDs while `app_root.gd` owns navigation and game actions.
- `core/network/api_client.gd`: HTTP, native session cookie, same-origin browser proxy, EWM3 binary requests and bounded safe-GET retries. Domain requests/response routing live beside feature controllers (chat, alliance, operations, alerts, quests, profile/heraldry, economy, world events, camps, battle reports and city actions); AppRoot handles account/bootstrap/global snapshot/layout coordination, and `features/worldmap/world_map_view.gd` handles map data.
- `core/autoload/graphics_settings.gd`: saved Low/Medium/High graphics presets. It applies FPS caps, reduces directional-shadow distance on Medium, disables scene shadows on Low while preserving each light's original setting, and exposes vegetation budgets to the world map.
- `features/buildings/common/building_visual.tscn`: common selectable container used by per-type scenes for real city buildings and visual planning buildings.
- `addons/etheria_village_editor/`: the Godot-native `EditorPlugin` and its 3D viewport input forwarding.
- `features/village/authoring/village_authoring.tscn` and `features/village/authoring/village_authoring.gd`: editable authoring root and synthetic race/building-level preview.
- `features/village/data/village_scene_builder.gd`: shared village-view instantiation used by authoring and `/play`.
- `features/village/data/village_layout_codec.gd` and `village_coordinates.gd`: JSON validation/atomic I/O and the normalized/world coordinate mapping.
- `features/village/authoring/`: the in-game editor, Godot editor dock and preview. They share the same layout shape and publish through the existing web API rather than connecting to PostgreSQL directly.
- `EtheriaAPI`, `EtheriaAudio` and `EtheriaHeraldry` are autoloads for transport/session, local audio preferences/buses and heraldry rendering; game actions and sound playback remain presentation-only.
- `app/app_root.gd`, `features/village/village_view.gd` and `features/worldmap/world_map_view.gd` coordinate global scene state and presentation. `app/auth_screen.tscn` owns auth UI, and `app/game_shell.tscn` keeps one active 3D child in `SceneSlot`; village terrain/roads/walls/landscape/buildings/decorations/lamps/NPC movement/camera are separate scenes. `buildings/village_building_renderer.tscn` owns real and planning building models, race/tier/selection resolution, labels and selection colliders; it receives terrain/model/bounds callbacks from the village. Village lighting/day-night and WorldMap weather/day-night are scene components. WorldMap chunk/biome/water mesh data is generated by `terrain/world_map_chunk_builder.gd` on the worker and queued/culled/released by `terrain/world_map_chunk_manager.tscn`; repeated nature models are batched by `vegetation/world_map_vegetation.tscn`, roads by `roads/world_map_roads.tscn`, city/camp/movement entities by `entities/world_map_entities.tscn`, and region/POI overlays by `points/world_map_points.tscn`. WorldMap view owns API/EWM3 orchestration and connects the components. AppRoot retains auth/bootstrap, global snapshot/layout synchronization, scene routing, HUD/modal mounting and cross-feature refresh coordination; domain-specific panels own their API lifecycles.
- assets/: bundled models, art, fonts, audio and source/license records.
- docs/godot-migration/: migration audit, API contracts, asset inventory and parity tracking.

## Runtime flow

1. The application checks /health and validates /auth/me using the stored Etheria session cookie.
2. If no session exists, show login or registration. Preserve server errors and banned-account states.
3. An authenticated account with no city chooses a world and race, then POSTs /city/bootstrap with worldId and race.
4. Load /city/:id/play-initial and hydrate client cache. The response's city/world identifiers become the active context.
5. Open the shared HUD and the city scene. Switching to the world map keeps the same active world and fetches only required data.
6. Player input sends commands to API routes. The scene reflects server responses/snapshots; local animations never grant resources or complete strategic actions.

The HTTP client retries only idempotent GET reads after transient transport failures, 408 or 5xx responses. It retries 429 only when the API gives a positive numeric `Retry-After`. Mutation requests are delivered once; if their response is lost, the UI asks the player to refresh authoritative state instead of silently repeating the action.

## Scene and code conventions

- One persistent AppRoot owns navigation, auth state and global UI overlays.
- Each major view is an instanced scene with enter/exit lifecycle and explicit cleanup of HTTP requests, timers, audio and generated mesh resources.
- Reusable components are packed scenes, not copied modal implementations.
- Resources and entity IDs use server identifiers. Visual definitions map server types/race/level to local bundled models.
- Network DTOs are treated as untrusted Variant until parsed and validated. Empty, outdated, partial, banned and unauthorized states get explicit UI.
- Keep world coordinate conversion in one module. City/camp/movement placement uses the existing world coordinates and seed.
- World map: `features/worldmap/world_map_view.gd` reads the existing EWM3 packet and public/authenticated map routes. `terrain/world_map_chunk_manager.tscn` builds only visible 64-cell chunks; its worker assembles packed mesh arrays, stale queued chunks are pruned when the camera/LOD changes, and Godot creates/releases render resources on the main thread. City, camp and moving-unit nodes outside the camera frustum are hidden and excluded from selection. Repeated nature meshes are grouped into per-asset `MultiMeshInstance3D` batches with deterministic transforms. The camera is orthographic, follows the authenticated city on entry, and clamps pan to configured world bounds. This is a first playable slice; profile mesh cost and memory on actual Android/Web targets before raising the LOD or entity caps.
- Graphics quality is a local presentation preference. Low/Medium/High changes frame caps (30/60/120), scene-light shadow distance and world-map vegetation/weather instance counts; it does not affect authoritative game state. Actual FPS, memory and battery still require device profiling.
- World-map weather is presentation-only. It samples the current EWM3 biome, moisture and elevation with the shared world seed, camera region and 15-minute time bucket; its deterministic cloud drift, precipitation, fog and storm flashes do not alter server gameplay. The client uses the API HTTP `Date` header to align that visual clock when available. Keep the behavior aligned with `worldWeather.ts`; verify that cloud motion and particle time advance while the map is open.
- World-map daylight follows local time with the village's eased 05:30–07:00 sunrise and 17:30–19:00 sunset; it adjusts sun direction/energy, sky, ambient light and cloud tint while weather cloud cover dims sunlight and storm flashes remain visible at night. Climate buckets continue to use the server-aligned clock; day/night is visual and never changes gameplay.
- Release chunk meshes, map labels, decorations and request listeners when leaving the map. Do not use chunk worker threads to create scene nodes or renderer resources.
- Keep editor/admin scenes behind the existing server permissions; never infer authorization from a hidden button.

## Platforms

| Target | Renderer and input | Important integration |
|---|---|---|
| Windows/Linux desktop | Godot compatibility renderer, mouse/keyboard | API URL configurable; Cookie header supported by native HTTPRequest |
| Android | Compatibility renderer, touch/pinch and safe areas | Cleartext local HTTP is development-only; production must use HTTPS; cap mesh detail and memory |
| Web | Compatibility/WebGL, touch and mouse | Browser CORS, credentialed cookie, allowed-origin, PATCH preflight and deployment proxy must be solved before claiming parity |

The source API accepts a session cookie and has limited CORS configuration. Web export cannot be considered complete until it is tested in a browser. Do not weaken production CORS broadly. Prefer the same-origin API proxy; otherwise add an explicit development/production origin and a reviewed authentication transport.

## Backend and persistence

- Keep API writes authoritative and idempotent. Do not connect Godot directly to PostgreSQL.
- Do not run migrations or alter the database as part of the client port.
- Use existing JSON API endpoints and the EWM3 binary terrain response.
- The published shared village layout and revision API remain the current source for village composition.
- Keep client settings such as audio levels and optional last-selected world in user://; treat them only as preferences, never proof of ownership.
- Audio buses separate Master, Music, Ambient, Buildings, Units, Combat and UI. Audio preferences are stored in `user://etheria_audio.cfg`; unavailable stream catalogs must remain visible as incomplete instead of implying that music is playing.

## Quality bar for parity

For each feature, record source behavior, API calls, state/error cases, visual/input behavior and platform coverage. A feature moves to parity only when response/error handling, keyboard/touch interaction, cleanup and saved state all match the source. Keep React as rollback until the documented release checklist passes.

