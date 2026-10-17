# Etheria asset inventory for Godot

This records source-to-runtime copies and licenses. Source archives remain in Etheria's separate `asset-library/source-packs/` directory and are not deleted by this work. `.import` files are Godot metadata, not artwork.

## 3D packs

| Pack | Runtime path | License | Village role/status |
|---|---|---|---|
| Felix Strefter Medieval Voxel Assets | `assets/3d/etheria-village-voxel/felix-medieval/` | CC0-1.0 | Selectable authored buildings and active lamps, flags, carts and props. |
| Felix Strefter Dungeon Voxel Assets | `assets/3d/etheria-village-voxel/felix-dungeon/GLFT/` | CC0-1.0 | Selectable: barrels, crates and dungeon props for authored layouts. |
| Dhil Medieval Voxel Pack | `assets/3d/etheria-village-voxel/vox/dhil/` | CC0-1.0 | Active: field detail on the farm; converted buildings, nature and props remain selectable. `Farm-0/1/2` are field details, not buildings. |
| padadu Voxel Pack 06 | `assets/3d/etheria-village-voxel/vox/padadu/` | CC0-1.0 | Selectable: converted wells, lamps and modular props. |
| Quaternius Medieval Village MegaKit Standard | `assets/3d/quaternius-medieval-modular/` | CC0-1.0 | Selectable modular stone floors; the shared layout currently has no plaza floor. The GLTF subset keeps its external buffers and textures. |
| Quaternius Stylized Nature MegaKit Standard | `assets/3d/quaternius-stylized-nature/` | CC0-1.0 | Active selector catalog, quarry rocks and instanced village-edge trees. |
| KayKit Medieval Hex | `assets/3d/kaykit-medieval-hex/` | CC0-1.0 | Active race-colored building silhouettes for all default village roles; Orcs use the yellow set. Its neutral wood fence is used by the stable paddock. |
| KayKit Adventurers | `assets/3d/kaykit-adventurers/` | CC0-1.0 | Active animated patrol models: Knight for humans/dwarves, Barbarian for Orcs, Rogue for Elves; `Running_A` is played in the village. Mage remains selectable. |
| Kenney Fantasy Town | `assets/3d/kenney-fantasy-town/` | CC0-1.0 | Catalogued props, stalls, banners, lanterns, trees, and hedges; the shared palette texture is included. |
| Quaternius Medieval Village wall subset | `assets/3d/quaternius-medieval-village/` | CC0-1.0 | Selectable optional textured wall and round-gate modules; the default village has no perimeter wall. Quaternius nature rocks add mine/quarry detail. |

Attribution is kept with each pack. The generated `ASSET_MANIFEST.json` files record stable IDs, paths, format, SHA-256, license, source and modification/copy notes. The Quaternius manifests additionally hash each external GLTF buffer and image dependency. The voxel conversion tool records Dhil/padadu derivatives; original `.vox` files remain in the source library.

The runtime village selector catalogs imported models from KayKit, Felix, Dungeon, Dhil, padadu, Kenney and Quaternius subsets. Each selector record keeps a stable source identity, local path, display category and CC0 license; Quaternius modules retain their external GLTF dependencies. To add another set, import its complete dependency tree into `assets/3d/`, record the origin mapping in `features/buildings/voxel_asset_registry.gd`, retain its license/attribution, update this inventory, regenerate checksums, and verify path round-tripping in `selection_for_path()` and `resolve_selection()`.

## UI, audio, and materials

- `assets/ui/etheria/` contains Etheria UI art/icons and pack-specific license records. Game Icons SVGs are CC BY 3.0 unless their file record says CC0; Kenney UI/game icon collections are CC0.
- `assets/audio/` contains CC0 interface/battle effects and ambience. The authored SFX sprite and sourced audio are inventoried with licenses.
- `assets/materials/polyhaven/` contains seven shared CC0 PBR sets at 1K: grass, rock, dirt/earth, snow, fine-grained wood, cobblestone and old stone. The WorldMap and village choose surfaces from biome, height, moisture and authored terrain material IDs. Sources and SHA-256 records are in `ATTRIBUTION.md`.
- Unit art from the Etheria source project retains its source path and checksum. No third-party license is asserted where no creator/license record was found.

## Build notes

- Prefer bundled local files and preserve GLTF dependencies; no remote asset URLs are required at runtime.
- The village uses instanced/multimesh landscape objects where applicable and keeps model dimensions separate from gameplay footprints and levels.
- Keep all downloaded source packs. Review this inventory before removing anything.
- Godot Web export is supported. The user explicitly said not to generate an APK/AAB yet.
