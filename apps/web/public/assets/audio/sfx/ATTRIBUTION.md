# Shared effect sprite

- Output: effects-sprite.wav, mono PCM16 at 48 kHz.
- Built from the local CC0 effect files ui-click.wav, construction.wav, and battle-clash.wav by apps/web/scripts/build-audio-sprite.mjs.
- Processing: the 44.1 kHz UI clip is resampled to 48 kHz; 120 ms silent gaps separate the three clips. The original WAV files are retained unchanged beside the sprite.
- License: the source recordings are CC0 as recorded in the asset catalog and manifest. This generated sprite adds no third-party material.
- Rebuild from the apps/web workspace with pnpm build:audio-sprite.
- Runtime: AudioEngine fetches this one file and plays the UI, construction, or battle range from the generated apps/web/src/data/audioSprite.json offsets.
