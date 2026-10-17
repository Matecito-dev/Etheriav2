using UnityEngine;

namespace Etheria.Runtime.WorldPresentation
{
    public enum EtheriaGraphicsTier { Performance, Balanced, Quality }

    /// <summary>Editable feature budget for Android/Web and PC.</summary>
    [CreateAssetMenu(menuName = "Etheria/Environment/Graphics Profile", fileName = "GraphicsProfile")]
    public sealed class EtheriaGraphicsProfile : ScriptableObject
    {
        [SerializeField] private EtheriaGraphicsTier tier;
        [SerializeField, Range(0f, 1.25f)] private float renderScale = 0.8f;
        [SerializeField, Range(0f, 1f)] private float particleScale = 0.4f;
        [SerializeField, Range(0f, 1f)] private float cloudScale = 0.35f;
        [SerializeField, Range(0f, 1f)] private float fogScale = 0.45f;
        [SerializeField, Range(0f, 1f)] private float wetnessScale = 0.45f;
        [SerializeField, Range(0f, 1f)] private float dynamicLightScale = 0.2f;
        [SerializeField, Range(0f, 1f)] private float shadowScale = 0.35f;
        [SerializeField, Range(0f, 1f)] private float postProcessingScale = 0f;
        [SerializeField] private bool allowVolumetricLight;

        public EtheriaGraphicsTier Tier => tier;
        public float RenderScale => renderScale;
        public float ParticleScale => particleScale;
        public float CloudScale => cloudScale;
        public float FogScale => fogScale;
        public float WetnessScale => wetnessScale;
        public float DynamicLightScale => dynamicLightScale;
        public float ShadowScale => shadowScale;
        public float PostProcessingScale => postProcessingScale;
        public bool AllowVolumetricLight => allowVolumetricLight;

        public void Configure(EtheriaGraphicsTier newTier, float scale, float particles, float clouds,
            float fog, float wetness, float dynamicLights, float shadows, float postProcessing, bool volumetric)
        {
            tier = newTier;
            renderScale = Mathf.Clamp(scale, 0f, 1.25f);
            particleScale = Mathf.Clamp01(particles);
            cloudScale = Mathf.Clamp01(clouds);
            fogScale = Mathf.Clamp01(fog);
            wetnessScale = Mathf.Clamp01(wetness);
            dynamicLightScale = Mathf.Clamp01(dynamicLights);
            shadowScale = Mathf.Clamp01(shadows);
            postProcessingScale = Mathf.Clamp01(postProcessing);
            allowVolumetricLight = volumetric;
        }
    }
}
