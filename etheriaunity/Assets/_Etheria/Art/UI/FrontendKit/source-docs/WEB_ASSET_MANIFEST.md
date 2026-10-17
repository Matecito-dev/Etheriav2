# Etheria asset catalog

This catalog records the asset work in this pass and the current provenance known in the repository. It does not change the license or ownership of older files.

## Updated assets

| Area | Assets | Use |
|---|---|---|
| Units | `units/etheria/*.webp` | Seven transparent, 512×512 pixel-art sprites used by training, army, battle, and queue UI. The original sprites in `units/` remain untouched. |
| World map | `map/barbarian-camp-v2.webp` | Transparent isometric barbarian-camp marker; the original `barbarian-camp.png` remains available. |
| World map | `map/player-village-v2.webp` | New transparent, isometric player-village marker, optimized to 640×497 WebP; `map/player-village.png` remains available. |
| World map | `map/decor/*.webp` | Five optimized, transparent Kenney Medieval RTS trees and rocks, placed deterministically over matching V3 biomes. |
| World map 3D | `apps/web/src/components/worldmap/WorldMap3D.tsx` | Three.js/WebGL2 renderer; terrain is decoded and meshed in chunks by `worldTerrainWorker.ts`. Existing world dimensions, seed, entities, and coordinates remain authoritative. |
| World map 3D | KayKit Medieval Hex CC0 GLTF castles and towers, KayKit Adventurers CC0 `Knight.glb` / `Barbarian.glb`, plus the KayKit tent | Cities render a full 3D castle and distant tower (Orcs use yellow, other races get a stable color variant); barbarian camps render a tent and idle animated guard; non-trade troop movements use animated 3D walking models. Source and license records are next to each pack. |
| World map weather | KayKit Medieval Hex CC0 `cloud_big.gltf` and `cloud_small.gltf`, plus bounded Three.js particle geometry | Regional clouds use bundled GLTFs; rain, snow, and dust use capped particles near the camera. Weather is deterministic from world seed, terrain moisture/elevation/biome, season, region, and a 15-minute interval. It is visual only and does not alter movement or combat. |
| World map 3D | Quaternius Stylized Nature trees, medium rocks, common bushes, flowering bushes, and tall grass GLTFs | CC0 models are scattered deterministically by V3 biome and instanced per terrain chunk. Detailed vegetation hides at global-map zoom to reduce draw calls; source, revision, license, and local source pack are recorded in `village/quaternius-stylized-nature/ATTRIBUTION.md`. |
| World map 3D | Procedural terrain detail shader and river/lake instance geometry in `WorldMap3D.tsx` and `worldTerrainWorker.ts` | Terrain gets seed-stable, world-space surface variation; animated water aligns with the drainage slope and uses V3 river-flow and lake masks. Neither changes game terrain or pathfinding. |
| World map and alliance UI | `apps/web/src/components/AllianceEmblem.tsx` and `apps/web/src/components/worldmap/WorldMap3D.tsx` | Reuse the stable heraldic configuration for city flags and alliance standards. |
| World map | `apps/api/src/domain/worldRoads.ts` and `apps/web/src/components/worldmap/WorldMap3D.tsx` | API-generated deterministic A* roads render as terrain-following ribbons, avoiding impassable water and mountain barriers. |
| World generation | `packages/shared/src/worldTerrainPresets.ts` and `apps/api/src/domain/worldTerrainGeneratorV3.ts` | Adds seven seed-stable V3 climate/relief profiles; worlds can store the default in `map.terrainPreset`. |
| City economy | `apps/api/src/domain/production.ts` and `apps/web/src/components/hud/TerrainProductionBadge.tsx` | Terrain modifies resource output, and the HUD displays the strongest local bonus. |
| Village 3D | `village/quaternius-medieval-modular/glTF/*`, `village/quaternius-stylized-nature/glTF/*`, `village/kaykit-medieval-hex/gltf/*`, and `village/kaykit-adventurers/Knight.glb` | A continuous meadow fills the view; two rivers run along the village, with a paved plaza, bridges, instanced trees/grass/rocks, curved roads, and a straight stone perimeter wall with a gate. Complete KayKit models form selectable houses with five level tiers. Up to two active sites show animated workers. Source records and licenses are beside the packs. |
| Village editor asset browser | `/dev/3d-assets`, `VillageDesignWorkbench.tsx`, and `/api/dev/3d-assets` | Search all cataloged 3D assets by name, category, collection, and runtime/source origin. GLB/GLTF assets can be assigned to building models; OBJ/FBX remain discoverable in the inspection catalog. Includes the full Kenney 3D CC0 source libraries plus the existing KayKit and Quaternius packs; the aggregated Kenney source is restricted to its `kenney/3D assets/` subtree when publishing. Selected source dependencies and licenses are recorded during promotion. |
| Village patrols | `VillageThreeScene.tsx` and `villageRoadNetwork.ts` | Animated KayKit Knight guards patrol the village. Routes stay inside the wall bounds, avoid scaled building footprints, and are checked again after smoothing; the scene creates up to six walkers on mobile and ten on desktop, depending on available safe routes. |
| Other village/landing art | `backgrounds/village-fullscreen.webp`, `backgrounds/village-isometric-base.webp`, `buildings/generated/*` | Existing raster art remains for landing, selection, and compact building-icon surfaces. The playable village view no longer uses the old forest-island panorama or the 2D building sprites. |
| Audio | audio/sfx/*.wav, audio/sfx/effects-sprite.wav, audio/ambience/village-water-flowing.ogg, and audio/village/* | CC0 short UI, construction, and battle effects share one generated PCM audio sprite; the original WAV sources remain. CC0 river ambience is spatialized to both banks; a single construction loop and varied wood/stone/metal/bell cues play at world positions. Howler caps concurrent spatial one-shots. Master, music, ambience, building, units, interface, and combat channels have separate saved volume controls; global mute silences all. |
| Shared game icons | `ui/etheria/icons/game-icons/**/*.svg` | 141 curated CC BY 3.0 Game Icons used across the HUD, navigation, resources, notifications, battle, alerts, menus, and editor context. The generated registry loads local CSS masks; per-icon attribution and the pinned source revision are in `ui/etheria/ATTRIBUTION.md`. |
| General UI icons | `ui/etheria/icons/kenney/*.png` | 105 Kenney CC0 white glyphs, rendered as CSS masks for controls such as close, settings, zoom, save, and navigation actions. |
| UI surfaces and controls | `ui/etheria/rpg-expansion/*.png` and `ui/etheria/fantasy-borders/*.png` | 87 Kenney RPG Expansion pieces skin buttons, tabs, and frames; 32 Fantasy UI Borders pieces supply 9-slice modal frames. The sources are CC0-1.0 and recorded beside the imported assets. |
| Editor controls | `apps/web/src/components/village/VillageDesignWorkbench.tsx` | Lucide React outline icons provide consistent transform, layer, time, file, and editor actions. The package is ISC; the pinned npm package and its license are in the lockfile and package install. |
| Legacy HUD reference | `ui/etheria-panels/*.png` | Three CC0 Kenney UI Pack Adventure frames retained for comparison. The active HUD now uses the newer RPG Expansion controls and Fantasy UI Borders instead. |

The full repository audit is in [Asset sources](../../../../docs/ASSET_SOURCES.md). It covers art libraries, code references, procedural generators, LPC sources, and the license constraints checked for each.

## UI and map integration

The existing art is now used in more game surfaces:

- Horizontal resource and navigation bars, the city plaque, and the village queue rail use dark jade surfaces with fine gold borders; nav destinations now use the shared game-icon registry.
- Modal panels use a responsive Kenney 9-slice frame. Shared Kenney buttons skin actions and tabs, while local CSS medallions keep unit and building art readable without the retired sprites.
- Notification toasts, notification lists, research and battle tabs, alerts, and editor controls all use the new icon systems. Game-specific emblems and 3D building art remain specialized assets.
- The world map repeats `map/water-tile.png` beneath terrain and overview art. City and barbarian markers use their illustrations with readable, relation-colored name plates; markers also refresh after images load. Biome-aware trees and rocks are drawn as a sparse layer over V3 terrain.
- Building, research, camp, and queue panels now show building, unit, technology, and resource art in their details.
- Queue categories and fallback icons, attack and winter alerts, battle states, tutorial steps, daily events, achievements, rankings, notifications, and market rows use the shared Game Icons SVG set. Settings links directly to its attribution record. General controls use Kenney glyphs; the 3D editor uses Lucide.

The new unit, camp, and world-map village illustrations were generated for Etheria. Their output was converted to WebP with alpha; they do not include assets copied from the repositories listed below. The playable village loads locally bundled KayKit and Quaternius GLTF models; the Quaternius modular pack remains downloaded and supplies one plaza floor tile. Source revisions and licenses are recorded beside the runtime files.

The full UI source repositories and packs remain in the ignored local `asset-library/source-packs/` tree for later selection. Older `ui/modal-actions/`, `ui/notifications/`, and `ui/nav-icons/` files are preserved on disk for manual cleanup, but the active client code has no references to those legacy sets.

## Asset paths repaired

- Technology art is PNG in `icons/techs/`; UI references now use `.png` instead of nonexistent `.webp` files.
- The registration page now uses the bundled `.webp` hero image.
- Landing showcase cards now use the bundled world-map, village, events, and update images instead of missing JPG paths.

## Existing inventory

The public asset tree includes generated building art with six level tiers, unit sprites and walk sheets, resource sheets, technology icons, map and village backgrounds, race emblems, interface panels and controls, seasonal art, landing illustrations, ten music tracks, and the three new sound effects.

## Provenance and reuse notes

- The curated [Tiddybub 2D asset library](https://github.com/Tiddybub/2d-assets) states that its packs are CC0 and provides a source record per pack. Verify the selected pack's source record before importing individual files.
- The current Etheria UI subset includes 141 Game Icons with per-author CC BY 3.0 attribution, 105 Kenney Game Icons, 87 Kenney RPG Expansion files, and 32 Kenney Fantasy UI Borders. Their import counts, revisions, licenses, and edits are recorded in `ui/etheria/manifest.json` and `ui/etheria/ATTRIBUTION.md`.
- `ui/etheria-panels/*.png` are selected from Kenney's [UI Pack Adventure](https://kenney.nl/assets/ui-pack-adventure), CC0-1.0. They remain in the asset set for comparison; the live HUD does not reference them. The original pack's `SOURCE.md` is included beside the files.
- [Kenney Medieval RTS](https://kenney.nl/assets/medieval-rts) is marked CC0 by Kenney.
- [Game Icons](https://github.com/game-icons/icons) is mostly CC BY 3.0, with some icons marked CC0. Imported icons need the relevant author attribution.
- The [Old-School Map Symbols module](https://github.com/abacus-tabletop-games/old-school-map-symbols) attributes its adapted map tiles to CC0 sources; its numbered pins include separate provenance details.
- [sound-cc0](https://github.com/code4fukui/sound-cc0) releases the three source recordings used here under CC0 1.0.

Older Etheria assets remain in place. Their original author/license details are not fully recorded here, so this catalog does not relicense them.

## World-map rendering notes

- The active gameplay map is rendered in 3D with an isometric orthographic camera. The previous Pixi renderer remains in the source tree but is not imported by the play view.
- WorldMap V3 is the only terrain generator. Each world's `map.terrainPreset` selects its climate and relief profile, and the generated terrain drives map rendering, movement, production, roads, and pathfinding.
- The API packages the existing biome, elevation, moisture, river-flow, and lake arrays as compressed `EWM3` data; the client decodes it and builds visible 64-cell chunks in a Web Worker at three mesh resolutions as zoom changes. Vegetation instances use the same chunks for visibility culling.
- City/camp selections, heraldry, movement ETAs, roads, region boundaries, POI labels, and the terrain editor remain visual/client interactions over the same world coordinates; no strategic rules change.
- Generated roads improve map legibility and connect cities to landmarks; they do not change march or caravan speed.
- Add further effects for movement and queue completion if the current sounds fit the final mix.
- Record source and license details for older art as each asset pack is audited.

## World map decoration provenance

- `map/decor/kenney-tree-01.webp`, `kenney-tree-02.webp`, `kenney-tree-03.webp`, `kenney-rock-01.webp`, and `kenney-rock-02.webp` are optimized from Kenney's [Medieval RTS pack](https://kenney.nl/assets/medieval-rts), distributed as CC0-1.0. The source pack and license record are available in [Tiddybub's curated asset library](https://github.com/Tiddybub/2d-assets/tree/main/fantasy/medieval-rts).
- Decorations are selected from the V3 biome grid with a stable world seed, so tree and rock placement stays consistent when the map is reopened.

## Village 3D model provenance

- The playable village uses modules from the [Quaternius Medieval Village MegaKit](https://quaternius.com/packs/medievalvillagemegakit.html), licensed CC0. The selected floor, wall, and roof models, all referenced GLTF buffers/textures, original standard-pack license, and source revision are recorded in `village/quaternius-medieval-modular/ATTRIBUTION.md`.
- The scene also retains the [KayKit Medieval Hexagon Pack](https://github.com/KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0), authored by Kay Lousberg and released as CC0 1.0. Its local GLTF source tree, original license, and pinned revision are recorded in `village/kaykit-medieval-hex/ATTRIBUTION.md`.
- Construction workers use the CC0 KayKit Adventurers Knight model in `village/kaykit-adventurers/`; the full source pack remains downloaded in the local asset library.
- Five visual tiers map to Etheria levels 1–5, 6–10, 11–15, 16–20, and 21–25. Quaternius roof scale/shape and civic tower details vary by tier; floor and façade choices follow building type. This remains visual and does not change gameplay balance or queue timing.
- Active construction queues reveal actual modular building pieces in stages and show a countdown beside the active building. Up to two KayKit workers animate at active sites; the old whole-model scaffold overlay was removed so it cannot cover the building parts.
- The playable background is a continuous procedural meadow without an island edge or rivers. Saved layout anchors map to a wide, shallow 3D village; the camera fits the settlement, centers on the Town Hall, and preserves relative zoom on resize. The automatic road plan builds an entrance street, civic links to the market and library, and obstacle-aware branches to all other game buildings. The `/editor` admin screen edits the same 3D scene and saves building anchors, hand-drawn road curves and widths, local decorations, wall margins and gate side, and plaza size through the existing layout endpoint. Deterministic house, garden, vegetation, and work-prop placement uses local KayKit and Quaternius GLBs and stays separate from authoritative city state. Building names appear on hover or selection. Construction workers, stage cues, spatial building accents, and saved audio channels are retained; the scene caps mobile pixel ratio and animation rate and respects reduced-motion preferences.
