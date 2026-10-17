# Etheria frontend asset kit in Unity

Imported from the Etheria Next.js frontend at `apps/web/public/assets` so HUD art is available directly in the Unity Project/Inspector. The original frontend files remain untouched.

## What is here

- `ui/`: the complete web UI asset tree. The Game Icons set has 141 SVGs (CC BY 3.0, per-author credit in `ui/etheria/ATTRIBUTION.md`); Kenney Game Icons has 105 PNGs (CC0-1.0); Kenney RPG Expansion has 87 files (CC0-1.0); Kenney Fantasy UI Borders has 32 files (CC0-1.0). The original manifest and detailed attribution were retained in `ui/etheria/`.
- `landing/`: seven brand/showcase images converted from WebP to Unity-friendly PNG/JPEG. The original WebP files remain in the web repository. The landscape art is used as the welcome background; the transparent Etheria logo is used on the welcome screen.
- `resources-icons/`: five 128×128 transparent resource icon crops used by the HUD top bar.
- Unity UI Toolkit raster fallbacks: every SVG referenced by the runtime styles has a `.unity.png` derivative (512 px maximum, preserving its aspect ratio). The SVG originals remain alongside them; Game Icons attribution and license information remain in `ui/etheria/`.
- `source-atlases/resources/`: original resource atlas and its TexturePacker frame metadata, kept for later UI selections.
- `source-docs/`: the frontend asset manifest and repository-wide source/licensing notes.

## HUD bindings

`../UI/Styles/FrontendKitIntegration.uss` applies the kit to the topnav, player crest, resource strip, queue tiles, queue progress, floating buttons, chat handle, bottom navigation, modals, chat drawer, welcome artwork, and world selection. Existing UI scripts, API bindings, and screen behavior are unchanged.

The bottom nav uses the imported village and map illustrations, the attributed heraldic Game Icon for alliance, an envelope for mail, and the Kenney grid icon for More. The full 265-icon pack and the other panel/decorative assets remain editable in the Project window; unused catalog assets are not all forced into the visible HUD.

## Licensing/provenance note

Third-party UI collections retain their source manifests, licenses, and attribution. The resource atlas and Etheria landing/logo artwork are already used by the Etheria frontend; the source documentation does not contain a separate per-file third-party attribution for those files. This import preserves them as Etheria project assets and does not claim a new external license.

`IMPORT_MANIFEST.json` records the hashes and dimensions of the Unity raster derivatives so they can be regenerated or audited against their original SVG sources.
