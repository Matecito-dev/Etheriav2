using UnityEditor;
using UnityEngine;

namespace Etheria.EditorTools.Audio
{
    /// <summary>Apply compact, mobile-friendly defaults when Etheria audio assets are imported.</summary>
    public sealed class EtheriaAudioImportProfile : AssetPostprocessor
    {
        private void OnPreprocessAudio()
        {
            var importer = (AudioImporter)assetImporter;
            var settings = importer.defaultSampleSettings;
            var path = assetPath.Replace('\\', '/').ToLowerInvariant();
            var isMusic = path.Contains("/etheriaaudio/music/");
            var isLoop = path.Contains("/etheriaaudio/ambience/") || path.EndsWith("/construction-site.ogg");

            settings.loadType = isMusic || isLoop ? AudioClipLoadType.Streaming : AudioClipLoadType.DecompressOnLoad;
            settings.compressionFormat = AudioCompressionFormat.Vorbis;
            settings.quality = isMusic ? 0.5f : 0.72f;
            settings.sampleRateSetting = AudioSampleRateSetting.OptimizeSampleRate;
            importer.defaultSampleSettings = settings;

            // Spatial cues are mono to reduce memory and avoid unnecessary stereo positioning.
            importer.forceToMono = path.Contains("/village/buildings/") ||
                                   path.Contains("/village/construction/") ||
                                   path.EndsWith("/battle-clash.wav") ||
                                   path.EndsWith("/effects-sprite.wav");
        }
    }
}
