using UnityEngine;
using UnityEngine.Rendering;
using UniversalRenderPipelineAsset = UnityEngine.Rendering.Universal.UniversalRenderPipelineAsset;

namespace Etheria.Runtime.WorldPresentation
{
    /// <summary>Applies the named Etheria feature budget to Unity and the active render scale.</summary>
    public static class EtheriaGraphicsQuality
    {
        private const string PreferenceKey = "etheria.graphics.quality";
        private static EtheriaGraphicsProfile _current;
        private static float _previousScale = 1f;
        private static bool _initialized;
        private static int _revision;

        public static EtheriaGraphicsProfile Current
        {
            get
            {
                if (!_initialized) ApplyIndex(PlayerPrefs.GetInt(PreferenceKey, DefaultIndex));
                return _current;
            }
        }

        public static int DefaultIndex => Application.isMobilePlatform || Application.platform == RuntimePlatform.WebGLPlayer ? 0 : 1;
        public static int Revision => _revision;

        public static EtheriaGraphicsProfile ApplyIndex(int requestedIndex, bool persist = true)
        {
            var index = Mathf.Clamp(requestedIndex, 0, 2);
            var names = QualitySettings.names;
            var unityBaselineIndex = Application.isMobilePlatform || Application.platform == RuntimePlatform.WebGLPlayer
                ? 0 : Mathf.Min(1, Mathf.Max(0, names.Length - 1));
            QualitySettings.SetQualityLevel(unityBaselineIndex, true);
            if (persist)
            {
                PlayerPrefs.SetInt(PreferenceKey, index);
                PlayerPrefs.Save();
            }
            _initialized = true;
            _revision++;

            var profileName = index == 0 ? "Performance" : index == 1 ? "Balanced" : "Quality";
            _current = Resources.Load<EtheriaGraphicsProfile>("EtheriaEnvironment/Graphics/" + profileName);
            if (_current == null)
            {
                var fallbackScale = index == 0 ? 0.75f : index == 1 ? 0.9f : 1f;
                var fallbackUrp = GraphicsSettings.currentRenderPipeline as UniversalRenderPipelineAsset;
                if (fallbackUrp != null) fallbackUrp.renderScale = fallbackScale;
                else ScalableBufferManager.ResizeBuffers(fallbackScale, fallbackScale);
                _previousScale = fallbackScale;
                QualitySettings.shadowDistance = index == 0 ? 18f : index == 1 ? 36f : 60f;
                QualitySettings.shadows = index == 0 ? ShadowQuality.HardOnly : ShadowQuality.All;
                QualitySettings.shadowResolution = index == 2 ? ShadowResolution.Medium : ShadowResolution.Low;
                QualitySettings.lodBias = index == 0 ? 0.8f : index == 1 ? 1f : 1.35f;
                QualitySettings.antiAliasing = index == 2 ? 4 : index == 1 ? 2 : 0;
                return null;
            }

            var scale = Mathf.Clamp(_current.RenderScale, 0.5f, 1.25f);
            if (!Mathf.Approximately(scale, _previousScale))
            {
                // URP's renderScale controls its intermediate color/depth targets directly.
                // ScalableBufferManager only changes resolution when dynamic resolution is
                // enabled on a camera/platform, so it was not a reliable profile control.
                var urp = GraphicsSettings.currentRenderPipeline as UniversalRenderPipelineAsset;
                if (urp != null) urp.renderScale = scale;
                else ScalableBufferManager.ResizeBuffers(scale, scale);
                _previousScale = scale;
            }

            var tier = _current.Tier;
            QualitySettings.shadowDistance = tier == EtheriaGraphicsTier.Performance ? 18f : tier == EtheriaGraphicsTier.Balanced ? 36f : 60f;
            QualitySettings.shadowCascades = tier == EtheriaGraphicsTier.Quality ? 2 : tier == EtheriaGraphicsTier.Balanced ? 1 : 0;
            QualitySettings.shadows = tier == EtheriaGraphicsTier.Performance ? ShadowQuality.HardOnly : ShadowQuality.All;
            QualitySettings.shadowResolution = tier == EtheriaGraphicsTier.Quality ? ShadowResolution.Medium : ShadowResolution.Low;
            QualitySettings.lodBias = tier == EtheriaGraphicsTier.Performance ? 0.8f : tier == EtheriaGraphicsTier.Balanced ? 1f : 1.35f;
            QualitySettings.antiAliasing = tier == EtheriaGraphicsTier.Quality ? 4 : tier == EtheriaGraphicsTier.Balanced ? 2 : 0;
            return _current;
        }
    }
}
