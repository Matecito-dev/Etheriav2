# KayKit Medieval Hexagon Pack

- Creator: Kay Lousberg (KayKit), [kaylousberg.com](https://kaylousberg.com/)
- Source repository: [KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0](https://github.com/KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0)
- Source revision: `84fa4e91af6a88989be7c99e0891cede11f2ca38` (2026-10-07)
- License: CC0 1.0 Universal. The original pack license is preserved in `LICENSE.txt`.
- Imported files: the pack's `Assets/gltf/` source tree and linked texture atlases, copied to this directory without geometry or texture edits.
- Runtime use: complete GLTF building models render five visual tiers; the straight stone wall and gate models form the low rectangular perimeter. Other selected models render river-bank plants, bridges, props, and construction workers in Three.js. Main landscape vegetation uses the separately attributed Quaternius Stylized Nature subset. KayKit models remain loaded locally; there is no external asset request at runtime.
- Godot village use: `gltf/buildings/blue/`, `green/`, `red/`, and `yellow/` supply the larger race-colored playable buildings through `features/buildings/voxel_asset_registry.gd` (including `building_castle_<color>.gltf` for the Town Hall); `fence_wood_straight.gltf` frames the stable paddock. The neutral wall pieces remain available as optional editor assets; the default village no longer builds a perimeter wall. Orc barracks and automatic banners use `gltf/decoration/props/flag_yellow.gltf`. The original files and textures are used without edits.
- Unity World Map use: `gltf/buildings/{blue,green,red,yellow}/building_castle_<color>.gltf` are referenced by the `WORLD_MAP_CASTLE` visual entry in `Assets/_Etheria/Art/Catalogs/VillageBuildingCatalog.asset`. Human/default, elf, dwarf and orc cities resolve to blue, green, red and yellow respectively. Models are used as map markers at close zoom; city IDs and strategic coordinates remain server-owned. No source model or texture is modified.
- Source pack README: `SOURCE_README.md`.
