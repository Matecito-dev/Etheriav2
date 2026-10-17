# Etheria V2 — Unity migration master plan

## Goal

Migrate the player-facing Etheria V2 client from Godot 4 to Unity 6.3 LTS (6000.3) or a later LTS version verified against Unity's release/support documentation. Keep the Godot project intact as a functional reference until parity is demonstrated. Keep the current Next.js client operational during migration. The backend remains authoritative for identity, world selection, city state, rules, queues, combat, social permissions, and persistence.

Target platforms are Android portrait first, PC landscape, and Unity Web. Visual composition must live in normal Unity scenes, prefabs, UI Toolkit UXML/USS, and assets editable through Unity Editor and UI Builder. C# owns state, API contracts, and interactions; it must not recreate fixed layouts procedurally at runtime. Build an Etheria Studio EditorWindow for navigating canonical assets, screens, authoring workflows, and editor-only fixtures.

## Delivery phases

1. **Audit and foundation:** inventory Godot features, API contracts, assets, licenses, platform settings, and Unity project state. Create this migration documentation set. Pin a verified LTS and establish build/compile checks.
2. **Authenticated vertical slice:** health, session restore, login/register/logout, authenticated worlds/races, world selection, race and city bootstrap, then the real `play-initial` snapshot. Never synthesize server-owned game state.
3. **Canonical presentation:** editable auth/world selection/game shell scenes, responsive HUD, resources/production, queue strip and queue dialog, navigation, chat drawer, and ModalHost. Add Editor fixtures that cannot enter a player build.
4. **Village:** port the real composition, stable building identities, race/tier model catalog, labels, selection/actions, and authoritative city snapshot. Preserve authored layout and all models/assets/licenses.
5. **World Map:** highest technical priority after the vertical slice. Preserve deterministic WorldTerrainV3, EWM3/EWC1, manifest and regional chunks, LOD, terrain/biomes/water/roads, cities/camps/movements/weather, interaction, streaming, stale-request cancellation, and bounded memory. No whole-world download in normal play and no GameObject per cell.
6. **Game feature parity:** migrate all player-facing Godot capabilities, including construction/research/training queues, reports/mail, chat and alliance, market/trade, combat/scouting/rallies, quests/events/rankings/profile/settings/audio/graphics. Keep server permissions and calculations authoritative.
7. **Optimization and rollout:** catalog and legally attribute assets, optimize conservatively, measure cold/warm load, memory and frame times on Android/PC/Web. Keep Next.js until every feature row has evidence and rollback is viable.

## Product rules

- Godot and Next.js are read-only references during Unity implementation unless the user explicitly changes scope.
- No parallel JSON design truth for fixed visual layouts. JSON remains valid only for backend data/terrain contracts and interoperable village layout where the existing clients require it.
- Local scene saves affect local play/builds immediately. Shared strategic/world authoring is explicit and uses existing authorized APIs.
- Do not invent mechanics, races, assets, values, sample player state, or server responses. Editor-only fixtures are clearly isolated and excluded from production builds.
- Authentication uses the existing HTTP-only session cookie; do not introduce bearer tokens unless the backend contract changes.
- Never disable/remove the current web client before parity evidence exists.

## Current baseline

See `MIGRATION_PROGRESS.md`, `FEATURE_PARITY_MATRIX.md`, `API_CONTRACTS.md`, and `ASSET_MIGRATION_INVENTORY.md` for current evidence and remaining gates. The Unity project began as an untouched URP sample; it now targets Unity 6.3 LTS `6000.3.26f1`. The migration is in progress and is not considered complete until feature/platform parity is verified.
