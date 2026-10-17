# Etheria village editors

Etheria has two distinct editing surfaces. **Etheria Village Editor** is the Godot editor plugin for scene authoring. **Editor avanzado de aldea** in the running game is the existing runtime editor. They both read and write the shared village layout format; neither changes a player's actual buildings, levels, resources, or queues.

## Open the Godot editor plugin

1. Open this Godot project with Godot 4.7 or newer.
2. The project enables `addons/etheria_village_editor/plugin.cfg` in `project.godot`. If the project was already open when the setting was added, restart the editor or enable **Etheria Village Editor** from **Project → Project Settings → Plugins**.
3. Open `features/village/authoring/village_authoring.tscn`.
4. Use the **Etheria Village** dock and the 3D viewport. The preview is generated through the same `VillageSceneBuilder` and `VillageView` used by play.

The authoring scene starts with a synthetic preview city. The **Human** and **Orc** sample buttons load example layouts; the race and building-level controls only change the preview. Published composition is shared across races. Play still supplies each player's actual city snapshot and race-specific building models; Orc buildings resolve to the yellow model set.

## Source and revision flow

- `assets/layout/default_layout.json` is the bundled starting layout. The authoring root loads it through `VillageLayoutCodec`, preserves unrecognized fields, and exports live scene transforms, road control points, terrain, wall, plaza, lighting, and authored objects back into the JSON shape.
- **Save source file** writes the configured JSON path atomically and keeps the previous file as `.bak`. **Import JSON** validates before applying and adds the change to Godot Undo/Redo. **Export as…** writes a separate copy.
- **Compare remote** and **Load published** call the existing `${web_base_url}/api/editor/layout` endpoint. The web application/API remains the only route to PostgreSQL; the Godot project never opens a database connection.
- **Publish** validates the local data and checks the rendered building footprints for overlaps in the selected preview race before it reads the current remote revision. It then sends the JSON with `If-Match` and `X-Admin-Secret`. It refuses a publication if the remote revision changed since the last comparison. The local scene stays intact after a 409 conflict so the designer can compare, load, and reapply work.
- **History** and **Restore version** use the API's existing administrative history operations. Restore creates a new server revision and keeps the earlier versions.
- The admin secret is only held in the password field for the current editor session. It is not written into a scene, layout, or local configuration.
- Publishing requires the web API, its PostgreSQL configuration, and admin secret. If the chosen model is local-only, the API may also require its configured Blob token to promote the asset for production.

## Godot dock tools

### Objects and models

- Select a model in the 3D viewport to inspect its Etheria object metadata. The dock changes scale, rotation, and lock state; it can duplicate or delete supported objects. **Ctrl+D** duplicates the current selection. Undo/Redo restores layout snapshots.
- The searchable model list scans the bundled KayKit buildings/characters, Felix, Dungeon, Dhil, padadu, Kenney, and Quaternius packs. Applying a model updates the shared model-selection data; the default Orc buildings and automatic flags use KayKit's yellow assets.
- **Edificio de planificación** adds a visual-only building. It never creates a game building or changes the player's city.
- The decoration list places a tree, bush, garden, barrel, crate, cart, well, or house. **Farola** adds a light that can be moved, scaled, rotated, colored, and tuned for intensity and range.
- **Punto de guardia** places a persistent NPC spawn marker. Each published marker starts one guard on the nearest point of the collision-safe route. Markers must stay within 1.4 m of that route and the layout allows at most 12; when the layout has no markers, the village uses five default patrols. Moving roads/buildings replans the safe route, and moving, duplicating, or deleting a spawn marker updates the guard count when the edit ends.
- **Efecto ambiental** places local smoke, fireflies, embers, leaves, or mist. Select an effect to change its type and particle density. Both are stored on that object's stable `sceneObjects` record and appear in the published play composition.
- Select a decoration and set **Mostrar desde Ayuntamiento Nv.** to gate its appearance in play by the city's server-confirmed town-hall level. The editor always shows milestone decorations so they can be selected and adjusted. The value is stored as `requiredTownHallLevel` on the authored scene object; older layouts without it default to level 1.
- The eraser removes the nearest editable road, prop, lamp, or planning/visible building within its pick radius. It skips locked objects and protected generated lamps.
- The layer toggles show/hide buildings, roads, decoration, lights, guard spawn markers and walkers, ambient effects, and terrain. These are editor visibility controls; switching to play shows the published composition. Grid snapping applies to placements and to coordinates exported from the Godot viewport.

### Roads, terrain, wall, and lighting

- **Camino** uses two viewport clicks for a straight authored segment. The road points are separate scene handles so they can be moved in the editor. Roads are never attached to the town hall.
- **Terreno** offers raise, lower, flatten, smooth, and paint brushes over the saved terrain grid. Radius and strength are adjustable. A terrain stroke is one undoable action.
- The **Escena** tab controls wall width/depth and gate side/offset, plaza visibility and dimensions, real-time or fixed preview hour, sun and ambient intensity, window and lantern brightness, and shadows.
- The preview stores normalized world coordinates and keeps terrain elevations in the layout. Object placement is projected onto the ground plane; current ground height is applied by the village renderer.

### Local prefabs

- Select authored roads, decorations, and/or lamps, enter a name, and choose **Guardar selección como prefab**. Prefabs are stored per machine in `user://etheria-village-prefabs.json`, with an atomic replacement and `.bak` fallback.
- Choose a saved prefab, select **Colocar prefab**, then click the terrain. Placed objects receive new IDs and become part of the shared layout only after saving or publishing that layout.

## Runtime village data

The play renderer receives two inputs: the server-authored city snapshot and the shared visual layout. Building ownership and levels always come from the city snapshot. The shared layout supplies anchors, authored roads, terrain, wall/plaza geometry, lighting, and decorations. Race and level-specific models are resolved at render time. Planning buildings are editor-only and are not added to the city snapshot.

The packaged default composition is revision 19. Its twelve anchors form three open neighborhoods at normalized layout depth (`y`) 0.20, 0.50, and 0.80; the perimeter wall is disabled in the default design but can still be added from the editor. Roads and plaza flooring start empty so the author places paths manually. **The packaged JSON and PostgreSQL are not synchronized:** the last inspected API revision was 14 while `assets/layout/default_layout.json` is revision 19. `/play` consumes the published layout returned by the API when available, so this local composition appears in the Godot project but not in the web game until an authorized publication succeeds. Publishing requires the editor's current API connection and admin secret; it must create a new server revision. Do not assume the local file has been published. During play, the loaded shared layout supplies positions; scene markers remain an authoring convenience and cannot override a saved layout. A click traces visible model triangles and selects the nearest surface along the camera ray. Empty gaps do not fall through to another building's projected box; bounds are used only when imported geometry has no readable triangles, and ambiguous hits clear selection. Selected buildings get a gold ground ring following their mesh bounds and surviving queue snapshot refresh. `BuildingTierResolver` centralizes the five visual tier ranges while progression and level ownership stay on the API.

The play snapshot includes active `buildQueues`. When a queue references a building, the renderer preserves the building's current server-confirmed level, adds a lightweight timber scaffold, displays its target level and live percentage from the server's `startedAt`/`completesAt` timestamps, and disables the upgrade action in that building's panel. Once the server snapshot reports the completed level and removes the queue, the scaffolding disappears. A periodic snapshot refresh rebuilds only building visuals when levels or queues change; the terrain, camera, lights, NPCs, HUD, and open building selection stay in place.

The Godot village uses role-matched KayKit building models in the player's race palette; Orcs use the yellow set. Models render larger to establish a readable town scale, while level, ownership and collision rules remain unchanged. The default layout has no perimeter wall; its optional Quaternius wall and round gate remain available in the editor. The stable is represented by a KayKit house plus a wood-fence paddock, not Dhil's `Farm-0/1/2` field tools. Quaternius rocks, Dhil farm detail and Felix/Dungeon props mark work areas. Some roles share a house silhouette because the packs do not include twelve unique functional buildings. Five rigged KayKit Adventurers patrol with the imported `Running_A` clip (falling back to a walking clip where needed): Knight for humans/dwarves, Barbarian for orcs and Rogue for elves. Route planning detours around buildings and decorations. Quaternius Stylized Nature supplies the deterministic instanced outer landscape and is controlled by the terrain layer. Felix, Dungeon, Dhil, padadu, Kenney and additional Quaternius models remain searchable for manual replacement and decoration. The sky is a procedural Godot sky; scenery loads from local assets.

The authoring scene rebuilds its preview from the current JSON and renderer on open. A renderer revision check also replaces stale baked preview nodes in an already-open editor after the tool script reloads; the saved scene tree is only a preview, while the layout JSON remains the design source.

The React `/dev/3d-assets` workbench remains available for features that are still web-specific, including its full source catalog and browser-based asset workflow. The Godot dock scans assets already bundled in this Godot project and shows the selected model in an embedded 3D preview with license and source metadata; it does not download source packs or change the production manifest itself.

## Verification

- `tests/smoke_village_authoring_runner.tscn` checks layout validation/rejection, the 12-guard limit, ambient-effect and spawn-point schema round-trip, authoring-scene loading, and construction of the Godot dock.
- `tests/smoke_village_editor_runner.tscn` covers in-game layout editing: object transforms/locks, Orc model choice, lights, roads, prefabs, terrain, visual-only planning buildings, safe-route guard spawn points, effect type/density editing, and layer visibility.
- `tests/smoke_village_runner.tscn` checks all twelve building assets across four races, spacing between the mine/quarry, one interaction collider per building, pointer-ray selection at projected model centers, and the no-building-collider bounds fallback for the mine and quarry.
- `tests/smoke_hud_runner.tscn` checks responsive layout at 360×640, 390×844, 412×915, 720×1280 and 1280×720, with 44 px minimum touch targets.
- `tests/smoke_navigation_runner.tscn` checks the full Godot feature navigation and authenticated action wiring with a simulated API.

Automated checks do not replace a visual editor pass, a click test on the actual mine/quarry artwork, an authenticated publication/history test against the running web API, or Android touch/keyboard checks. The plugin requires Godot 4.7 because it uses the editor's `EditorDock` API.
