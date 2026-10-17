# Voxel village asset provenance

The game view uses a curated subset of these packs, while the complete source downloads remain in the ignored Etheria workspace asset library.

- Felix Strefter, **Medieval Voxel Assets** — CC0 1.0 Universal. Official page: https://felixstrefter.itch.io/medieval-voxel-assets. The complete 27 MB archive was obtained from itch.io using its zero-price “No thanks, just take me to the downloads” flow on 2026-10-10. GLB files were copied without modifying their source geometry or embedded materials.
- Felix Strefter, **Dungeon Voxel Assets** — CC0 1.0 Universal. Official page: https://felixstrefter.itch.io/dungeon-voxel-assets. The complete 69 MB archive was obtained from itch.io using its zero-price download flow on 2026-10-10. GLB files were copied without modifying their source geometry or embedded materials.
- Dhil, **Medieval Voxel Pack (CC0-Based)** — CC0, voxelized from Quaternius CC0 medieval models. Official page: https://itsdhil.itch.io/medieval-voxel-pack-cc0-based. Selected `.vox` files were converted to GLB for Godot using `tools/vox_to_glb.py`; the original files remain in the Etheria source-pack library.
- padadu, **Voxel pack 06 - Medieval assets** — CC0 1.0 Universal. Official page: https://padadu.itch.io/voxel-pack-06-medieval-assets. `.vox` originals remain in the source-pack library; selected models are converted to GLB for Godot with the same local converter.
- Quaternius, **Medieval Village MegaKit — Standard** — CC0 1.0. Official pack: https://quaternius.com/packs/medievalvillagemegakit.html. The public Standard subset is already bundled in `assets/3d/quaternius-medieval-modular/`; paid Source kits and exclusive models were not accessed.
- Quaternius, **Stylized Nature MegaKit — Standard** — CC0 1.0. Official pack: https://quaternius.com/packs/stylizednaturemegakit.html. The public Standard subset is already bundled in `assets/3d/quaternius-stylized-nature/`; paid Source kits and exclusive models were not accessed.

Converter output is a presentation derivative: exposed voxel faces are merged into same-color quads, the source palette becomes PBR base-color materials, and the voxel coordinate axes are converted to Godot/glTF Y-up. No source model is modified in place. Game state, building IDs, anchors, footprints, and backend rules do not derive from model dimensions.

## Runtime use in the Godot village

- The complete Felix medieval and dungeon GLB sets are included in `felix-medieval/` and `felix-dungeon/GLFT/` so the in-editor selector can browse all 238 models without another download. Both sets are copied without geometry or material edits.
- Selected Dhil and padadu `.vox` models are converted into `vox/`. The originals and converted derivatives remain in the ignored Etheria workspace asset library; the converter can regenerate the derivatives.
- `features/buildings/voxel_asset_registry.gd` is the stable mapping for default building tiers, decoration, lamps and walls. The editor's model selector uses that same registry. `ASSET_MANIFEST.json` records the SHA-256 checksum, SPDX license, source, and conversion/copy note for every bundled GLB.
- The active village uses these voxel packs for buildings, lamps and props; Quaternius Stylized Nature supplies trees, bushes and quarry rocks. The Quaternius modular floor is in the editor catalog, but the default layout has no perimeter wall, plaza tiles or roads; those remain manually placeable. Terrain and roads use procedural shaders over authored height/path data. Five race-specific KayKit Adventurers (Knight, Barbarian or Rogue) run with `Running_A`; `features/village/npcs/village_voxel_guard.gd` is only the fallback. Existing HUD glyphs are interface art rather than village 3D models.
- `features/buildings/voxel_asset_registry.gd` records stable IDs and original source paths for the active packs. The game/editor design pipeline can publish selected source models only when its API allowlist recognizes the source pack; verify that list when adding a new pack. The API stores the optional Godot `assetPath` alongside the web URL; browser rendering continues to use the URL.

See `docs/VILLAGE_ASSETS_VOXEL.md` for the complete mapping and editor workflow. Rebuild checksums after changing model files with `python tools/build_voxel_asset_manifest.py`.
