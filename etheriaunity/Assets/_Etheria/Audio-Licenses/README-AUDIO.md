# Etheria audio library

This folder contains the audio copied from the Etheria Next.js client, retaining its subfolders and license files. Runtime lookup is by folder and clip filename; replace a clip with the same filename to audition a different version without changing code.

## Runtime mapping

- `music/`: ten ambient fantasy tracks, played in shuffled order after the first UI interaction, with a short silence between tracks.
- `sfx/ui-click.wav`: UI button click.
- `sfx/construction.wav`: confirmed start of a building or upgrade.
- `sfx/battle-clash.wav`: confirmed city or barbarian attack.
- `sfx/effects-sprite.wav`: generic world effect hook.
- `ambience/village-water-flowing.ogg`: quiet looping ambience while the world map scene is active.
- `village/buildings/`: material-specific one-shots when selecting village buildings.
- `village/construction/`: randomized hammer accents and the construction-site loop hook.

The audio import profile streams long music and ambience, and compresses effects with Vorbis. This keeps long tracks from being fully decoded into memory at once. The volume controls are local device preferences for Music, Ambience, Buildings, Units, Interface, Combat and Master.

## Credits and licenses

- Short UI/effect clips: sound-cc0 collection, CC0 1.0; source attribution/license files are preserved in `sfx/`.
- Village and construction sounds: CC0 Public Domain Sounds; source attribution/license files are preserved in `village/`.
- Fantasy music: AlkaKrab's *Free Fantasy Medieval Ambient Music Pack*. The artist permits commercial use; credit as “Music by AlkaKrab” is welcome. [Pack and license details](https://alkakrab.itch.io/free-fantasy-medieval-ambient-music-pack).
