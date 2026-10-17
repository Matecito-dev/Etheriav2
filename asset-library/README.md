# Etheria local asset library

Full upstream packs stay on this machine so Etheria can try more options later. The game currently serves only selected files from `apps/web/public/assets`; it does not load from this library at runtime. The packs, source checkouts, and archives are ignored by Git. Nothing here is removed or pruned as part of the village redesign.

## Downloaded source packs

| Source | Local copy | Size on disk | Current use |
|---|---|---:|---|
| [Tiddybub 2D Assets](https://github.com/Tiddybub/2d-assets) | `source-packs/tiddybub-2d-assets/` | ~1.57 GB | Full CC0 pack library retained. Its Kenney Game Icons, RPG Expansion, and Fantasy UI Borders supply the active compact UI kit; UI Pack Adventure frames remain reference-only. |
| [CC0 Public Domain Sounds](https://github.com/lavenderdotpet/CC0-Public-Domain-Sounds) | `source-packs/cc0-public-domain-sounds/` | ~1.51 GB | Full CC0 sound collection retained; `30-cc0-sfx-loops/water_flowing.ogg` is copied as the village river ambience. |
| [KayKit Forest Nature](https://github.com/GeorgeQLe/assets-kaykit-3d-environments) | `source-packs/kaykit-environments/` | ~245 MB | Full forest pack retained; selected river-bank plants remain in the playable village. |
| [KayKit Adventurers](https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0) | `source-packs/kaykit-adventurers/` | ~124 MB | Full CC0 character pack retained for future village inhabitants and animation work. |
| [Quaternius RPG Characters](https://opengameart.org/content/lowpoly-rpg-characters) | `source-packs/quaternius-rpg-character-pack/`, `downloads/quaternius-rpg-characters-open-game-art.zip` | ~12.9 MB archive | Full six-character CC0 pack downloaded from the author's OpenGameArt submission after the official Drive folder returned a quota page. Retained for later use. |
| [Quaternius FreeModels](https://github.com/agentkaerf/FreeModels) | `source-packs/quaternius-freemodels/` | ~159 MB | Three Standard packs are present: Medieval Village, Fantasy Props, and Stylized Nature. The local runtime subset uses the medieval floors, walls, and roofs. |
| [Open Game SFX Index](https://github.com/Mcamento8/open-game-sfx-index) | `source-packs/open-game-sfx-index/` and `downloads/open-game-sfx-index-main.zip` | ~58 MB archive | The complete archive is retained because long upstream filenames do not extract reliably on this Windows checkout. Audio is CC0; metadata and code are MIT. |
| [Kenney Fantasy Town](https://kenney.nl/assets/fantasy-town-kit) | `source-packs/kenney-fantasy-town/`, `downloads/kenney-fantasy-town-kit-2.0.zip` | ~15 MB | Complete CC0 source pack retained for later village art selection. |
| [Kenney UI Audio](https://kenney.nl/assets/ui-audio) | `source-packs/kenney-ui-audio/`, `downloads/kenney-ui-audio.zip` | ~0.9 MB | Complete CC0 UI sound pack retained. |
| [sound-cc0](https://github.com/code4fukui/sound-cc0) | `source-packs/sound-cc0/` | ~2.3 MB | Full CC0 collection retained; existing Etheria click, construction, and battle sounds come from this repository. |
| [Weapons SFX](https://github.com/PanderMusubi/sound-effects-library-weapons) | `source-packs/sound-effects-library-weapons/` | ~0.4 MB | Full CC0 library retained for combat sound selection. |
| [jsfxr](https://github.com/chr15m/jsfxr) | `source-packs/jsfxr/` | ~0.4 MB | Sound generator source retained for future custom effects. |

## UI and icon source collections

The full source collections stay on disk so the user can review and prune them later. Etheria only serves the curated files under `apps/web/public/assets/ui/etheria/`; it does not load these source checkouts in the browser.

| Source | Local checkout | Downloaded revision | Use and license notes |
|---|---|---|---|
| [Game Icons](https://github.com/game-icons/icons) | `source-packs/game-icons-full/` | `82d9488` | Full SVG library (4,246 files). Most icon artwork is CC BY 3.0; author attribution is per directory. 141 curated icons are active; exact credits and edits are in the runtime attribution file. |
| [eturner58/game-assets](https://github.com/eturner58/game-assets) | `source-packs/eturner58-game-assets/` | `fc2cd35` | Full source catalog retained for discovery. Pack licenses vary; no files were copied directly. |
| [shorepine/kenney](https://github.com/shorepine/kenney) | `source-packs/shorepine-kenney/` | `3694c68` | Full Kenney asset mirror retained. Check the original pack's license and source record before extraction. |
| [RPGUI](https://github.com/RonenNess/RPGUI) | `source-packs/rpgui-reference/` | `048859e` | Full MIT source retained as a reference for RPG controls. No source artwork or code copied. |
| [RPG Awesome](https://github.com/nagoshiashumari/Rpg-Awesome) | `source-packs/rpg-awesome/` | `b7c987d` | Full BSD-2-Clause toolkit retained for icon research. Its glyphs credit Game Icons, so per-art attribution still needs review before reuse. |
| [Armoria](https://github.com/Azgaar/Armoria) | `source-packs/armoria-reference/` | `3904829` | Full MIT codebase retained to study heraldic composition. Some complex charges are non-commercial; no artwork copied. |
| [Lucide](https://github.com/lucide-icons/lucide) | `source-packs/lucide/` | `a04f228` | Full ISC source retained. Editor actions use the installed `lucide-react` package; this repository is also kept for later review. |
| [Tiddybub 2D Assets](https://github.com/Tiddybub/2d-assets) | `source-packs/tiddybub-2d-assets/` | `e0cbe0d` | Full CC0 pack archive. The active imported subset contains 105 Kenney glyphs, 87 RPG Expansion pieces, and 32 Fantasy UI Borders images; each source pack includes a `SOURCE.md`. |

`asset-library/downloads/` also contains the small search index used to locate sounds in Open Game SFX Index and the saved Google Drive quota response pages. Quaternius' Ultimate Modular Ruins folder currently returns “too many users”; its response is retained there. The RPG Character pack is now fully downloaded from the author's CC0 OpenGameArt submission. No paid tier or restricted download was used.

## Downloaded technical repositories

These are shallow Git checkouts in `tools-checkouts/`, kept locally for editor and asset-pipeline study. New references from this research use sparse checkout where useful; earlier checkouts may contain more of their upstream repository. They are not added as runtime dependencies. The short revision shown here is the exact downloaded HEAD; each checkout was clean when cataloged.

| Repository | Local checkout | Revision | Why it was kept |
|---|---|---|---|
| [cityGen](https://github.com/jmespadero/cityGen) | `cityGen/` | `f554a8c` | Procedural medieval settlement layout. |
| [The Wild Between](https://github.com/anandin/the-wild-between) | `the-wild-between/` | `001ecdd` | Three.js instanced vegetation reference. |
| [three-mesh-bvh](https://github.com/gkjohnson/three-mesh-bvh) | `three-mesh-bvh/` | `a4d077d` | Faster Three.js raycasts and spatial queries. |
| [recast-navigation-js](https://github.com/isaac-mason/recast-navigation-js) | `recast-navigation-js/` | `8769e8b` | Browser navigation mesh and crowd reference. |
| [Recast Navigation](https://github.com/recastnavigation/recastnavigation) | `recastnavigation/` | `9f4ce64` | Native navigation library source. |
| [three-terrain-lod](https://github.com/aiira-co/three-terrain-lod) | `three-terrain-lod/` | `4ebb2be` | Three.js terrain quadtree and level-of-detail reference. |
| [glTF Transform](https://github.com/donmccurdy/glTF-Transform) | `gltf-transform/` | `3797aad` | glTF inspection and asset optimization pipeline. |
| [glTF Transform (referenced fork)](https://github.com/sermonis/gltf-transform) | `gltf-transform-sermonis/` | `11a0817` | Exact repository URL named in the supplied asset notes. |
| [meshoptimizer](https://github.com/zeux/meshoptimizer) | `meshoptimizer/` | `4195af6` | Geometry and glTF optimization tooling. |
| [React Three Fiber](https://github.com/pmndrs/react-three-fiber) | `react-three-fiber/` | `d604b18` | React renderer for Three.js; Etheria still uses Three.js directly. |
| [Drei](https://github.com/pmndrs/drei) | `drei/` | `bf6f4ad` | React Three Fiber helpers. |
| [Koota](https://github.com/pmndrs/koota) | `koota/` | `cb1d015` | Entity-component architecture for future large simulations. |
| [Yuka](https://github.com/Mugen87/yuka) | `yuka/` | `1059130` | Steering and agent behavior reference. |
| [Rapier](https://github.com/dimforge/rapier) | `rapier/` | `3406750` | Physics library source for future gameplay needs. |
| [react-three-rapier](https://github.com/pmndrs/react-three-rapier) | `react-three-rapier/` | `ae5c3fe` | Rapier integration reference for React Three Fiber. |
| [Howler.js](https://github.com/goldfire/howler.js) | `howler/` | `1d30535` | Spatial audio and browser playback reference. |
| [Free Game Dev Assets catalog](https://github.com/TMHSDigital/Free-Game-Dev-Assets) | `free-game-dev-assets/` | `fca0bfb` | Source index and license pointers for asset packs. |
| [KayKit Medieval Hexagon](https://github.com/KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0) | `kaykit-medieval-hex/` | `84fa4e9` | Full upstream medieval model pack source. |
| [Kenney UI Audio mirror](https://github.com/Calinou/kenney-ui-audio) | `kenney-ui-audio/` | `8c3d81b` | Alternate source copy of the complete UI sound pack. |
| [Selo Empire: Medieval Settlement](https://github.com/SeloSlav/medieval-settlement-threejs) | `selo-medieval-settlement/` | `49f53cd` | Sparse `src/` + `docs/` checkout (72.1 MB); road and terrain-following mesh reference. The full repository is about 4.7 GB; its `public/` and `art-source/` packs are not downloaded. A few source textures and documentation screenshots remain only in this ignored local checkout and are not copied into Etheria. |
| [Symbios Tensor](https://github.com/TheJanusStream/symbios-tensor) | `symbios-tensor/` | `75fff49` | Rust source, examples, benches, and tests for road graphs and terrain-adapted layouts. |
| [Official Three.js Editor](https://github.com/mrdoob/three.js/tree/dev/editor) | `threejs-official-editor/` | `f8c51da` | Sparse `editor/` source from the Three.js MIT repository; hierarchy, commands, transforms, and serialization reference. |
| [KolyaVol Three.js Editor](https://github.com/KolyaVol/threejs-editor) | `kolyavol-threejs-editor/` | `1a46eae` | Next.js editor source and `public/` placeholders. README declares MIT; its public folder has no actual GLB models. |
| [World Editor](https://github.com/wojacklabs/world-editor) | `world-editor-reference/` | `9933e6d` | `app/`, `components/`, `docs/`, `lib/`, and `public/` retained locally for study (158.8 MB). No upstream license was found; do not copy its code/assets into Etheria unless clarified. |
| [Leva](https://github.com/pmndrs/leva) | `leva/` | `402a1e9` | `packages/` and `docs/` source for React scene controls; MIT; not installed. |
| [Camera Controls](https://github.com/yomotsu/camera-controls) | `camera-controls/` | `c516011` | `src/` and `examples/` for Three.js camera motion and limits; MIT; not installed. |
| [Postprocessing](https://github.com/pmndrs/postprocessing) | `postprocessing/` | `9cf03cf` | `src/` and `examples/` for selective Three.js effects; Zlib; not installed. |
| [Triplex](https://github.com/pmndrs/triplex) | `triplex/` | `3201263` | Sparse apps/packages/examples for React Three Fiber editor workflow; package licenses vary; not integrated. |
| [shadcn/ui](https://github.com/shadcn-ui/ui) | `shadcn-ui/` | `0132174` | Apps, packages, and templates for accessible React UI patterns; MIT; no components copied yet. |

The full checkouts, archives, and source packs are ignored by Git, so they remain available on this machine without bloating Etheria's source history. The supplied editor research contained tool/code repositories rather than a new CC0 building pack; the KayKit, Quaternius, and Kenney art packs listed above were already downloaded. Review each upstream license before copying additional files into the runtime.

## Runtime files selected for the village

- `apps/web/public/assets/village/kaykit-medieval-hex/gltf/`: existing KayKit environment pieces, vegetation, bridges, and fallback building models.
- `apps/web/public/assets/village/quaternius-medieval-modular/glTF/`: selected Quaternius floors, plaster/stone walls, round roofs, gate pieces, and their GLTF buffers/textures. Attribution and the original pack license are beside the files.
- `apps/web/public/assets/village/quaternius-stylized-nature/glTF/`: selected Quaternius trees, flower bushes, tall grass, and rocks. The scene uses a restrained scale and batches repeated models with Three.js `InstancedMesh`.
- `apps/web/public/assets/village/kaykit-adventurers/Knight.glb`: rigged character with embedded animation clips, cloned as a worker at active construction sites. The full pack remains in `source-packs/kaykit-adventurers/`.
- `apps/web/public/assets/audio/ambience/village-water-flowing.ogg`: CC0 loop spatialized across both river banks; its source license and attribution are next to it. The water ambience has its own saved slider in Settings and still obeys global mute.
- `apps/web/public/assets/audio/village/`: selected CC0 construction loop and varied wood, stone, metal, and bell cues. The full source library remains in `source-packs/cc0-public-domain-sounds/`.
- `apps/web/public/assets/audio/sfx/`: existing CC0 interface, building, and battle sounds.

The village scene uses a 34 m layout width so the saved 2D anchors leave enough space for the 3D building footprints. Quaternius roof modules now sit above the full-height wall modules; construction reveals those real pieces in stages instead of stacking a complete scaffold model over them. The wall is a low rectangular perimeter, tree canopies stay outside the building area, and the river channel has a narrow bank with slower, less repetitive ripples.

See [the asset source catalog](../docs/ASSET_SOURCES.md), [village 3D guide](../docs/VILLAGE_3D.md), and [runtime manifest](../apps/web/public/assets/ASSET_MANIFEST.md) for upstream license notes and the places where selected files are used.
