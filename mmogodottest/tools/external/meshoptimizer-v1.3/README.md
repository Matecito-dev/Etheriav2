# meshoptimizer / gltfpack v1.3

- Source: <https://github.com/zeux/meshoptimizer/releases/tag/v1.3>
- License: MIT; full license is in `LICENSE.md`.
- Windows archive SHA-256: `f6e9c09d66af23da3da71b86f0652d2413e81c734e0aecd1cd3d0e6e6e8645c0`
- `gltfpack.exe` SHA-256: `a082a0db2332908133100332caeeddaa304afcf5e8094adc755ebdea8c720984`

`tools/optimize_gltf_assets.ps1` accepts explicit source paths under `assets/3d/` and writes optimized copies under `assets/optimized/gltfpack-v1.3/`. GLB sources produce a standalone `.opt.glb`; glTF sources produce `.opt.gltf` + `.opt.bin` and keep external textures shared by relative path. `manifest.json` records SHA-256 hashes for the model, binary buffers and textures, plus total package bytes and size change. It keeps named nodes, named materials and extras, and disables mesh quantization/extensions for compatibility with the project's Godot 4.7 Compatibility importer. The source files are never modified.

Run PowerShell from the Godot project root, specifying static assets only:

```powershell
.\tools\optimize_gltf_assets.ps1 -InputFiles @(
  'assets/3d/etheria-village-voxel/vox/dhil/Nature/Nature-4.glb'
)
```

Use `-Force` only to replace the generated copy for those exact input paths. Do not point runtime asset selectors at optimized copies until their imported appearance and behavior have been compared in the editor. A model with a negligible reduction should remain on its original file unless profiling or import validation shows another benefit.

Use only on static models in the first pass. Character rigs, animations, editor-selectable subparts and assets that depend on scene node names require separate visual/import review before their optimized copies are used.
