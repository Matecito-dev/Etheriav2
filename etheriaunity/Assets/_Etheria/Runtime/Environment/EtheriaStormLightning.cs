using Etheria.Runtime.Features.WorldMap;

namespace Etheria.Runtime.WorldPresentation
{
    /// <summary>Stable lightning pulses shared by the village and the strategic map.</summary>
    public static class EtheriaStormLightning
    {
        private const long WindowMilliseconds = 115000L;
        private const float PulseFraction = 0.025f;

        public static float Sample(WorldWeatherSample weather, long utcMilliseconds)
        {
            if (weather.Kind != WorldWeatherKind.Storm || weather.Intensity <= 0f) return 0f;
            var window = FloorDiv(utcMilliseconds, WindowMilliseconds);
            var roll = Hash01(weather.RegionX, weather.RegionZ, window);
            if (roll <= 0.52f) return 0f;

            var phaseMs = PositiveMod(utcMilliseconds, WindowMilliseconds);
            var phase = phaseMs / (float)WindowMilliseconds;
            if (phase >= PulseFraction) return 0f;
            return (1f - phase / PulseFraction) * weather.Intensity;
        }

        private static float Hash01(int x, int z, long window)
        {
            unchecked
            {
                uint value = (uint)x * 0x8DA6B343u;
                value ^= (uint)z * 0xD8163841u;
                value ^= (uint)window * 0xCB1AB31Fu;
                value ^= value >> 13;
                value *= 0x85EBCA6Bu;
                value ^= value >> 16;
                return (value & 0x00FFFFFFu) / 16777216f;
            }
        }

        private static long FloorDiv(long value, long divisor)
        {
            var quotient = value / divisor;
            return value % divisor < 0 ? quotient - 1 : quotient;
        }

        private static long PositiveMod(long value, long divisor)
        {
            var remainder = value % divisor;
            return remainder < 0 ? remainder + divisor : remainder;
        }
    }
}
