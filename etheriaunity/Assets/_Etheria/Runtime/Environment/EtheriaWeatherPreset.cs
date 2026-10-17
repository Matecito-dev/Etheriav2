using UnityEngine;

namespace Etheria.Runtime.WorldPresentation
{
    public enum EtheriaWeatherType { Clear, Cloudy, Rain, Storm, Snow, Fog, Dust }

    /// <summary>Presentation values for one deterministic server-world weather kind.</summary>
    [CreateAssetMenu(menuName = "Etheria/Environment/Weather Preset", fileName = "WeatherPreset")]
    public sealed class EtheriaWeatherPreset : ScriptableObject
    {
        [SerializeField] private EtheriaWeatherType weatherType;
        [SerializeField, Range(0f, 1f)] private float cloudCoverage;
        [SerializeField, Range(0f, 1f)] private float precipitation;
        [SerializeField, Range(0f, 1f)] private float fogDensity;
        [SerializeField, Range(0f, 1f)] private float wetness;
        [SerializeField, Min(0f)] private float windSpeed = 1f;
        [SerializeField] private Color ambientTint = Color.white;
        [SerializeField, Min(0f)] private float rainEmission = 500f;
        [SerializeField, Min(0f)] private float snowEmission = 220f;

        public EtheriaWeatherType WeatherType => weatherType;
        public float CloudCoverage => cloudCoverage;
        public float Precipitation => precipitation;
        public float FogDensity => fogDensity;
        public float Wetness => wetness;
        public float WindSpeed => windSpeed;
        public Color AmbientTint => ambientTint;
        public float RainEmission => rainEmission;
        public float SnowEmission => snowEmission;

        public void Configure(EtheriaWeatherType type, float clouds, float precip, float fog,
            float surfaceWetness, float wind, Color tint, float rainRate, float snowRate)
        {
            weatherType = type;
            cloudCoverage = Mathf.Clamp01(clouds);
            precipitation = Mathf.Clamp01(precip);
            fogDensity = Mathf.Clamp01(fog);
            wetness = Mathf.Clamp01(surfaceWetness);
            windSpeed = Mathf.Max(0f, wind);
            ambientTint = tint;
            rainEmission = Mathf.Max(0f, rainRate);
            snowEmission = Mathf.Max(0f, snowRate);
        }
    }
}
