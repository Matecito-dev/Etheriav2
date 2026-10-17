using UnityEngine;

namespace Etheria.Runtime.WorldPresentation
{
    /// <summary>Shared, Inspector-editable day/night presentation used by the village and World Map.</summary>
    [CreateAssetMenu(menuName = "Etheria/Environment/Day Night Profile", fileName = "EtheriaEnvironmentProfile")]
    public sealed class EtheriaEnvironmentProfile : ScriptableObject
    {
        [Header("Server-local clock")]
        [SerializeField, Range(0f, 24f)] private float sunriseHour = 6.25f;
        [SerializeField, Range(0f, 24f)] private float sunsetHour = 18.25f;
        [SerializeField, Range(0.1f, 3f)] private float twilightHours = 1.1f;
        [SerializeField, Range(0f, 360f)] private float sunAzimuth = 155f;

        [Header("Readable day and night")]
        [SerializeField, Min(0f)] private float daySunIntensity = 1.15f;
        [SerializeField, Min(0f)] private float nightSunIntensity = 0.24f;
        [SerializeField, Min(0f)] private float dayAmbientIntensity = 1.05f;
        [SerializeField, Min(0f)] private float nightAmbientIntensity = 0.78f;
        [SerializeField] private Color daySunColor = new Color(1f, 0.94f, 0.82f);
        [SerializeField] private Color dawnSunColor = new Color(1f, 0.66f, 0.39f);
        [SerializeField] private Color nightSunColor = new Color(0.48f, 0.61f, 0.88f);
        [SerializeField] private Color dayAmbientColor = new Color(0.70f, 0.78f, 0.91f);
        [SerializeField] private Color nightAmbientColor = new Color(0.39f, 0.49f, 0.68f);
        [SerializeField] private Color daySkyColor = new Color(0.54f, 0.73f, 0.91f);
        [SerializeField] private Color dawnSkyColor = new Color(0.96f, 0.57f, 0.36f);
        [SerializeField] private Color nightSkyColor = new Color(0.055f, 0.085f, 0.17f);
        [SerializeField, Min(0f)] private float daySkyExposure = 1f;
        [SerializeField, Min(0f)] private float nightSkyExposure = 0.35f;
        [SerializeField] private Material skyboxMaterial;
        [SerializeField, Range(0f, 1f)] private float nightLegibilityFloor = 0.72f;
        [SerializeField] private AnimationCurve daylightCurve = AnimationCurve.EaseInOut(0f, 0f, 1f, 1f);

        [Header("Effects")]
        [SerializeField, Range(0f, 1f)] private float cloudShadowStrength = 0.18f;
        [SerializeField, Range(0f, 1f)] private float wetnessResponse = 0.65f;

        public float SunriseHour => sunriseHour;
        public float SunsetHour => sunsetHour;
        public float TwilightHours => twilightHours;
        public float SunAzimuth => sunAzimuth;
        public float NightLegibilityFloor => nightLegibilityFloor;
        public float CloudShadowStrength => cloudShadowStrength;
        public float WetnessResponse => wetnessResponse;
        public Material SkyboxMaterial => skyboxMaterial;

        public float EvaluateDaylight(System.DateTimeOffset serverLocalTime)
        {
            var hour = (float)serverLocalTime.TimeOfDay.TotalHours;
            var dayLength = (sunsetHour - sunriseHour + 24f) % 24f;
            if (dayLength < 0.1f) dayLength = 12f;
            var elapsed = (hour - sunriseHour + 24f) % 24f;
            if (elapsed > dayLength) return 0f;
            var normalized = Mathf.Clamp01(elapsed / dayLength);
            var arch = Mathf.Sin(normalized * Mathf.PI);
            return daylightCurve != null ? Mathf.Clamp01(daylightCurve.Evaluate(arch)) : arch;
        }

        public Color EvaluateSunColor(float daylight, System.DateTimeOffset serverLocalTime)
        {
            daylight = Mathf.Clamp01(daylight);
            var hour = (float)serverLocalTime.TimeOfDay.TotalHours;
            var sunriseDistance = Mathf.Abs(Mathf.DeltaAngle(hour * 15f, sunriseHour * 15f)) / 15f;
            var sunsetDistance = Mathf.Abs(Mathf.DeltaAngle(hour * 15f, sunsetHour * 15f)) / 15f;
            var twilight = 1f - Mathf.Clamp01(Mathf.Min(sunriseDistance, sunsetDistance) / Mathf.Max(0.1f, twilightHours));
            var baseColor = Color.Lerp(nightSunColor, daySunColor, daylight);
            return Color.Lerp(baseColor, dawnSunColor, twilight * 0.72f);
        }

        public float EvaluateSunIntensity(float daylight) => Mathf.Lerp(nightSunIntensity, daySunIntensity, Mathf.Clamp01(daylight));
        public float EvaluateAmbientIntensity(float daylight) => Mathf.Lerp(
            Mathf.Max(nightAmbientIntensity, nightLegibilityFloor), dayAmbientIntensity, Mathf.Clamp01(daylight));
        public Color EvaluateAmbientColor(float daylight) => Color.Lerp(nightAmbientColor, dayAmbientColor, Mathf.Clamp01(daylight));
        public Color EvaluateSkyColor(float daylight, System.DateTimeOffset serverLocalTime)
        {
            var hour = (float)serverLocalTime.TimeOfDay.TotalHours;
            var sunriseDistance = Mathf.Abs(Mathf.DeltaAngle(hour * 15f, sunriseHour * 15f)) / 15f;
            var sunsetDistance = Mathf.Abs(Mathf.DeltaAngle(hour * 15f, sunsetHour * 15f)) / 15f;
            var twilight = 1f - Mathf.Clamp01(Mathf.Min(sunriseDistance, sunsetDistance) / Mathf.Max(0.1f, twilightHours));
            return Color.Lerp(Color.Lerp(nightSkyColor, daySkyColor, Mathf.Clamp01(daylight)), dawnSkyColor, twilight * 0.78f);
        }
        public float EvaluateSkyExposure(float daylight) => Mathf.Lerp(nightSkyExposure, daySkyExposure, Mathf.Clamp01(daylight));
    }
}
