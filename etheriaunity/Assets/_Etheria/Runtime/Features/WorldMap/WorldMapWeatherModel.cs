using System;
using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap
{
    public enum WorldWeatherKind
    {
        Clear,
        Cloudy,
        Rain,
        Storm,
        Snow,
        Fog,
        Sandstorm
    }

    /// <summary>Deterministic, presentation-only weather derived from the active world terrain.</summary>
    public struct WorldWeatherSample
    {
        public WorldWeatherKind Kind;
        public float Intensity;
        public float CloudCover;
        public float WindX;
        public float WindZ;
        public float Temperature;
        public float FogIntensity;
        public float RainIntensity;
        public float SnowIntensity;
        public float DustIntensity;
        public int RegionX;
        public int RegionZ;
        public long ValidFromMs;
        public long ValidUntilMs;
    }

    public static class WorldMapWeatherModel
    {
        public const float RegionSize = 2000f;
        public const long WeatherBucketMs = 15L * 60L * 1000L;
        public const long TransitionMs = 7500L;

        private static readonly string[] Biomes =
        {
            "PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT",
            "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"
        };

        public static WorldWeatherSample Sample(string worldId, uint seed, float x, float z,
            float worldWidth, float worldHeight, byte biomeCode, float moisture, float elevation,
            float riverOrLake, string season, long nowMs)
        {
            worldWidth = Mathf.Max(1f, worldWidth);
            worldHeight = Mathf.Max(1f, worldHeight);
            moisture = IsFinite(moisture) ? Mathf.Clamp01(moisture) : 0.5f;
            elevation = IsFinite(elevation) ? Mathf.Max(0f, elevation) : 0f;
            riverOrLake = IsFinite(riverOrLake) ? Mathf.Clamp01(riverOrLake) : 0f;

            var bucket = FloorDiv(nowMs, WeatherBucketMs);
            var validFrom = bucket * WeatherBucketMs;
            var regionX = Mathf.FloorToInt((x + worldWidth * 0.5f) / RegionSize);
            var regionZ = Mathf.FloorToInt((z + worldHeight * 0.5f) / RegionSize);
            var biome = biomeCode < Biomes.Length ? Biomes[biomeCode] : "PLAINS";
            var wetBiome = biome == "FOREST" || biome == "SWAMP" || biome == "JUNGLE" || biome == "TAIGA";
            var dryBiome = biome == "DESERT" || biome == "SAVANNA";
            var seasonName = (season ?? "SPRING").ToUpperInvariant();
            var seasonalTemperature = seasonName == "WINTER" ? -5f : seasonName == "SUMMER" ? 25f : seasonName == "AUTUMN" ? 9f : 15f;
            var temperature = seasonalTemperature - elevation / 190f;
            var humidity = Mathf.Clamp01(moisture * 0.76f + (wetBiome ? 0.18f : 0f) +
                (biome == "WATER" ? 0.2f : 0f) + riverOrLake * 0.1f);
            var regionKey = (worldId ?? "default") + ":" + seed + ":" + regionX + ":" + regionZ + ":" + bucket;
            var roll = Random01(regionKey + ":weather");
            var windAngle = Random01((worldId ?? "default") + ":" + seed + ":wind:" + bucket) * Mathf.PI * 2f;
            var windSpeed = 0.3f + Random01(regionKey + ":wind-speed") * 0.7f;
            var rainChance = Mathf.Clamp(0.07f + humidity * 0.56f + (wetBiome ? 0.08f : 0f), 0.06f, 0.76f);

            WorldWeatherKind kind;
            if (dryBiome && humidity < 0.42f && roll < 0.12f) kind = WorldWeatherKind.Sandstorm;
            else if (temperature <= 1f && roll < rainChance * 0.75f) kind = WorldWeatherKind.Snow;
            else if (roll < rainChance * 0.13f) kind = WorldWeatherKind.Storm;
            else if (roll < rainChance * 0.7f) kind = WorldWeatherKind.Rain;
            else if (wetBiome && roll < rainChance + 0.2f) kind = WorldWeatherKind.Fog;
            else if (roll < 0.67f || humidity > 0.68f) kind = WorldWeatherKind.Cloudy;
            else kind = WorldWeatherKind.Clear;

            var intensity = kind == WorldWeatherKind.Clear ? 0f : Mathf.Clamp(0.42f + roll * 0.55f, 0.2f, 1f);
            var cloudCover = kind == WorldWeatherKind.Clear ? 0.16f + roll * 0.13f
                : kind == WorldWeatherKind.Cloudy ? 0.5f + roll * 0.28f
                : kind == WorldWeatherKind.Fog ? 0.44f + roll * 0.3f
                : kind == WorldWeatherKind.Rain ? 0.72f + roll * 0.22f
                : kind == WorldWeatherKind.Storm ? 0.9f + roll * 0.1f
                : kind == WorldWeatherKind.Snow ? 0.68f + roll * 0.25f : 0.84f + roll * 0.15f;

            return new WorldWeatherSample
            {
                Kind = kind,
                Intensity = intensity,
                CloudCover = Mathf.Clamp01(cloudCover),
                WindX = Mathf.Cos(windAngle) * windSpeed,
                WindZ = Mathf.Sin(windAngle) * windSpeed,
                Temperature = temperature,
                FogIntensity = kind == WorldWeatherKind.Fog ? Mathf.Clamp(0.28f + humidity * 0.58f, 0.2f, 0.9f) : 0f,
                RainIntensity = kind == WorldWeatherKind.Rain || kind == WorldWeatherKind.Storm ? intensity : 0f,
                SnowIntensity = kind == WorldWeatherKind.Snow ? intensity : 0f,
                DustIntensity = kind == WorldWeatherKind.Sandstorm ? intensity : 0f,
                RegionX = regionX,
                RegionZ = regionZ,
                ValidFromMs = validFrom,
                ValidUntilMs = validFrom + WeatherBucketMs
            };
        }

        public static WorldWeatherSample Blend(WorldWeatherSample from, WorldWeatherSample to, float amount)
        {
            amount = SmoothStep(Mathf.Clamp01(amount));
            to.Intensity = Mathf.Lerp(from.Intensity, to.Intensity, amount);
            to.CloudCover = Mathf.Lerp(from.CloudCover, to.CloudCover, amount);
            to.WindX = Mathf.Lerp(from.WindX, to.WindX, amount);
            to.WindZ = Mathf.Lerp(from.WindZ, to.WindZ, amount);
            to.Temperature = Mathf.Lerp(from.Temperature, to.Temperature, amount);
            to.FogIntensity = Mathf.Lerp(from.FogIntensity, to.FogIntensity, amount);
            to.RainIntensity = Mathf.Lerp(from.RainIntensity, to.RainIntensity, amount);
            to.SnowIntensity = Mathf.Lerp(from.SnowIntensity, to.SnowIntensity, amount);
            to.DustIntensity = Mathf.Lerp(from.DustIntensity, to.DustIntensity, amount);
            return to;
        }

        public static float Random01(string value)
        {
            unchecked
            {
                uint hash = 2166136261;
                var input = value ?? string.Empty;
                for (var i = 0; i < input.Length; i++)
                {
                    hash ^= input[i];
                    hash *= 16777619;
                }
                return hash / (float)uint.MaxValue;
            }
        }

        private static long FloorDiv(long value, long divisor)
        {
            var quotient = value / divisor;
            return value < 0 && value % divisor != 0 ? quotient - 1 : quotient;
        }

        private static float SmoothStep(float value) => value * value * (3f - 2f * value);
        private static bool IsFinite(float value) => !float.IsNaN(value) && !float.IsInfinity(value);
    }
}
