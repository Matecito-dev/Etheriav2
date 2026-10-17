# Village building and construction audio

- Source: [CC0 Public Domain Sounds](https://github.com/lavenderdotpet/CC0-Public-Domain-Sounds). The full source library and its `LICENSE` remain in `asset-library/source-packs/cc0-public-domain-sounds/`.
- `construction/construction-site.ogg` comes from `100-cc0-sfx-2/sfx100v2_loop_construction_site.ogg`.
- `construction/stone_*.ogg` comes from `80-CC0-RPG-SFX/stones_*.ogg`.
- `construction/wood_hammer_*.ogg` and `construction/hammer_*.ogg` come from `100-CC0-wood-metal-SFX/`.
- `buildings/wood_hit_*.ogg` and `buildings/metal_hit_*.ogg` come from `100-CC0-wood-metal-SFX/`.
- `buildings/stone_*.ogg` comes from `80-CC0-RPG-SFX/stones_*.ogg`; `buildings/bell_*.ogg` comes from `100-CC0-SFX/`.
- All selected recordings are distributed as CC0 in the source collection. Copies are kept locally under `public/assets/audio/village/` for building accents and construction-stage effects.
- Runtime behavior: Howler positions one quiet site loop and short material cues in world space, varies the pitch and variant, and limits concurrent one-shots to three. Master, ambient, and building channels are independent; global mute applies to every Howler sound.
