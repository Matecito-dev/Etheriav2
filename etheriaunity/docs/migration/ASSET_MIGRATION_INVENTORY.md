# Asset migration inventory

## Unity destination baseline

The Unity project initially contained only the URP sample scene, render settings, Input System sample actions, and tutorial readme art. No Etheria buildings, characters, terrain, HUD art, audio, or licenses had been imported. The active project path is the nested `etheriaunity/etheriaunity` folder.

## Read-only source inventories

Use the existing inventories in the Godot reference project as a starting point:

- `docs/godot-migration/ASSET_INVENTORY.md`
- `docs/godot-migration/FEATURE_INVENTORY.md`
- Existing asset/readme/attribution files in the Etheria monorepo and downloaded asset repositories.

These references must be inspected before copying assets. Preserve original files and attribution. Copy only assets with a documented license compatible with the intended distribution; do not copy the whole Godot `res://` folder.

## Unity inventory policy

| Asset group | Unity destination | State |
|---|---|---|
| HUD frames/icons/backgrounds | `Assets/_Etheria/Art/UI/` | First slice: seven existing Etheria troop icons converted from 512 WebP originals to optimized 128 PNG derivatives for Unity UI; originals remain unchanged. Hashes, source paths and unresolved creator/license metadata are in `Art/UI/ASSET_MIGRATION_RECORD.json` |
| Village building models by race/tier | `Assets/_Etheria/Art/Buildings/KayKitMedievalHex/` | Copied and imported: 93 original GLTF models plus linked binary buffers and atlas textures across blue, green, red, yellow and neutral sets; Unity generated 93 GLTF importer metadata files |
| Characters/units/animations | `Assets/_Etheria/Art/Characters/` | 2D troop UI icons imported separately under `Art/UI`; 3D character models, animations and their licenses are not yet inventoried/copied |
| World terrain/biome/roads/water | `Assets/_Etheria/Art/World/` | Not inventoried/copied |
| Sound/music/ambience | `Assets/_Etheria/Audio/` | Not inventoried/copied |
| Fonts/materials/shaders | `Assets/_Etheria/Art/Shared/` | Not inventoried/copied |

For each imported item, record stable asset ID, source repository/path, creator, license, attribution text, checksum, target platform variants, original/optimized relationship, and importer settings. Generated `.meta` files are Unity-owned and must stay with their assets. Mobile variants must be measured; do not include editor fixtures or unused full-resolution originals in player builds.

The troop icon derivatives are mapped by the editable `TrainingUnitOption.uxml` row template and loaded by stable resource names (`Units/warrior`, `Units/archer`, `Units/cavalry`, `Units/catapult`, `Units/spy`, `Units/pikeman`, `Units/crossbowman`). `SIEGE` and `CATAPULT` both use the existing catapult illustration because the web asset catalog maps both categories to that art. Source metadata does not identify an artist or license; provenance must be resolved before public asset redistribution.

## First migrated pack

`Art/Buildings/KayKitMedievalHex/` copies the source pack's building folders from the Godot reference without Godot `.import` sidecars or mesh/texture edits. The original CC0 license, source readme and attribution are retained beside the assets. `ASSET_MIGRATION_RECORD.json` contains stable IDs, source-relative file paths, byte sizes and SHA-256 checksums. Unity package dependency `com.unity.cloud.gltfast` is pinned to 6.14.1. The real Unity 6.3 project imported the 93 GLTF files; `VillageBuildingCatalog.asset` references the selected 12 building archetypes across four race colors and five art bands. No claim is made that those five bands contain unique models at every game level.
