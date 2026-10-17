using UnityEngine;
using UnityEngine.Rendering;

namespace Etheria.Runtime.WorldPresentation
{
    /// <summary>Shared day/night calculation. Both scene controllers render the same server-local time.</summary>
    public static class EtheriaEnvironmentCycle
    {
        private static MaterialPropertyBlock _celestialPropertyBlock;

        public static float Apply(Light sun, EtheriaEnvironmentProfile profile)
        {
            if (profile == null) return 1f;
            var localTime = EtheriaServerClock.LocalNow;
            var hour = (float)localTime.TimeOfDay.TotalHours;
            var daylight = profile.EvaluateDaylight(localTime);
            if (sun != null)
            {
                var hourAngle = (hour - 12f) * 15f;
                var elevation = Mathf.Lerp(-18f, 58f, daylight);
                sun.transform.rotation = Quaternion.Euler(90f - elevation, profile.SunAzimuth + hourAngle * 0.08f, 0f);
                sun.color = profile.EvaluateSunColor(daylight, localTime);
                sun.intensity = profile.EvaluateSunIntensity(daylight);
                var shadowScale = EtheriaGraphicsQuality.Current != null ? EtheriaGraphicsQuality.Current.ShadowScale : 0.35f;
                sun.shadows = shadowScale < 0.25f || QualitySettings.shadows == ShadowQuality.Disable
                    ? LightShadows.None : shadowScale < 0.65f ? LightShadows.Hard : LightShadows.Soft;
            }
            if (profile.SkyboxMaterial != null)
            {
                RenderSettings.skybox = profile.SkyboxMaterial;
                var skyColor = profile.EvaluateSkyColor(daylight, localTime);
                var skybox = profile.SkyboxMaterial;
                if (skybox.HasProperty("_Tint")) skybox.SetColor("_Tint", skyColor);
                if (skybox.HasProperty("_SkyTint")) skybox.SetColor("_SkyTint", skyColor);
                if (skybox.HasProperty("_Exposure")) skybox.SetFloat("_Exposure", profile.EvaluateSkyExposure(daylight));
            }
            RenderSettings.ambientMode = AmbientMode.Trilight;
            RenderSettings.ambientLight = profile.EvaluateAmbientColor(daylight);
            RenderSettings.ambientSkyColor = profile.EvaluateAmbientColor(daylight);
            RenderSettings.ambientEquatorColor = Color.Lerp(profile.EvaluateAmbientColor(daylight), profile.EvaluateSkyColor(daylight, localTime), 0.25f);
            RenderSettings.ambientGroundColor = Color.Lerp(profile.EvaluateAmbientColor(daylight), new Color(0.25f, 0.23f, 0.2f), 0.42f);
            RenderSettings.ambientIntensity = profile.EvaluateAmbientIntensity(daylight);
            return daylight;
        }

        public static void ApplyCelestials(Renderer moon, Light moonFill, ParticleSystem stars, float daylight)
        {
            var night = 1f - Mathf.Clamp01(daylight);
            if (moon != null)
            {
                if (_celestialPropertyBlock == null) _celestialPropertyBlock = new MaterialPropertyBlock();
                var block = _celestialPropertyBlock;
                moon.GetPropertyBlock(block);
                block.SetColor("_EmissionColor", new Color(0.32f, 0.47f, 0.82f) * (0.12f + night * 1.4f));
                moon.SetPropertyBlock(block);
            }
            if (moonFill != null) moonFill.intensity = night * 0.22f;
            if (stars != null)
            {
                var emission = stars.emission;
                var main = stars.main;
                emission.rateOverTime = Mathf.Lerp(0f, Mathf.Max(12f, main.maxParticles * 0.35f), night);
                if (night > 0.03f)
                {
                    if (!stars.isPlaying) stars.Play(true);
                }
                else if (stars.isPlaying) stars.Stop(true, ParticleSystemStopBehavior.StopEmitting);
            }
        }
    }
}
