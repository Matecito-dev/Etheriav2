# Godot asset review for Etheria

This review uses the recommendations in the shared asset research. Etheria is currently focused on the native Godot app, its custom village and world authoring tools, the EWM3 world data, and the existing chat/notification APIs.

## HUD assets selected for the Godot redesign

The persistent game HUD reuses the local **Kenney UI Pack RPG Expansion** assets: `panel_brown.png` for the HUD rails, `panelInset_brown.png` for the always-visible resource cards, `buttonSquare_brown.png` and its pressed state for the chat edge handle, and the brown left/right arrows for the handle direction. These fit the voxel-medieval palette, scale cleanly in Godot, and are already covered by the CC0 record in `assets/ui/etheria/ATTRIBUTION.md`. Resource and navigation glyphs continue using the curated local Game Icons SVGs, whose author credits and CC-BY terms are recorded beside the collection. No new pack or runtime download is required.

Pixel UI Fantasy Free remains excluded because its pixel treatment would conflict with the current art direction. The existing chat drawer and controllers remain the data and real-time owners; the edge handle is only an alternate entry point to that persistent drawer.

## Integrated now: audio already used by the web client

The Godot project now uses the same local audio library as the web client. No web files or backend behavior were changed.

| Audio | Godot use | License / source record |
| --- | --- | --- |
| `sfx/ui-click.wav` | HUD and panel clicks | CC0 recording; source record is alongside the web copy. |
| `sfx/construction.wav` plus village hammer/stone/bell/metal variants | Building and upgrade starts; material-matched accents on selection; positional stage cues as server-timed construction progresses | CC0 recordings; `assets/audio/village/ATTRIBUTION.md` and `CC0-LICENSE.txt` retain the upstream details. |
| `sfx/battle-clash.wav` | Incoming attacks and completed battle reports | CC0 recording; source record is alongside the web copy. |
| `ambience/village-water-flowing.ogg` | Existing positional water sound on the World Map | CC0 1.0; see `assets/audio/ambience/ATTRIBUTION.md`. |
| `village/construction/construction-site.ogg` | Positional loop while a village building has an active construction or upgrade queue | CC0; same source and terms as the web copy. |
| `music/*.ogg` | Randomized, non-repeating ambient playlist on the Music bus | AlkaKrab's pack page allows commercial use. This is not CC0; credit `Music by AlkaKrab`. See `assets/audio/music/ATTRIBUTION.md`. |

The music files total about 49.4 MB compressed. They remain OGG and Godot loads one active playlist item at a time. Including all ten in an Android export will add approximately that source payload to the package; audio import/export may shift the final figure slightly.

Audio controls already exist in Settings and are stored per device: master, music, ambience, buildings, units, combat, UI, and mute. This integration makes the music and units sliders audible and keeps water/construction loops under their corresponding buses. Construction phase cues use the same progress bands as the web village; the phase clock reads the server-synchronized Unix time. Incoming chat, mail, and alerts ring once, while a message sent by the local player does not ring back. The generated web-only `effects-sprite.wav` is not needed in Godot because its three source effects are already separate files.

## Addons worth considering next

1. **Tree Maps** — strongest visual improvement for research progression. Try it as a presentation prototype around Etheria's existing research data and rules; do not let the addon own prerequisites, costs, or completion.
2. **Voxel Support** — useful only as an editor/import pipeline experiment if we author or receive MagicaVoxel `.vox` sources. Export optimized GLB to the game, and keep the current building models as runtime assets.
3. **Godot Asset Placer** — potentially useful for batch placement in the village authoring scene. First compare its transform/selection behavior with the existing Etheria Village Authoring dock; do not run both editors over the same objects.
4. **ProtonScatter** — evaluate in a separate authoring scene for non-strategic terrain vegetation. The current EWM3/chunk/LOD/MultiMesh path should remain the runtime owner; don't scatter thousands of runtime Nodes.
5. **Debug Draw 3D** — development-only option for visualizing chunks, AOI regions, routes, and colliders. Verify Compatibility and Android export before enabling it.

## Defer or avoid duplication

- **EasyChat** and **EasyNotify**: Etheria already has custom chat, real-time delivery, and notification controllers backed by its API/WebSocket. Replacing those UI widgets would not replace the game-specific permissions or event flow.
- **Asset Browser**: compare it with the existing asset inspector/catalog before adding a second browser to the editor.
- **Pixel UI Fantasy Free**: its pixel-art treatment conflicts with Etheria's current voxel-medieval interface.
- **Sky3D**: already present in the Godot project; keep the existing day/night controller authoritative.
- **Terrain3D** and **Map Province Creator**: not replacements for EWM3, the voxel chunk renderer, or the current world authoring format.
- **GdUnit4**: useful for a later testing-tool decision, but not a runtime addon and not needed to wire this audio pass.

Before adding any editor addon, check the exact upstream version/license, compatibility with Godot 4.7.2 and the Compatibility renderer, whether its files can be excluded from exports, and whether it duplicates Etheria's authoring tools.
