using System;
using System.Diagnostics;
using System.Globalization;

namespace Etheria.Runtime.WorldPresentation
{
    /// <summary>
    /// Keeps the server's time anchor and advances it with a monotonic clock. Once synchronized,
    /// local wall-clock changes, sleep/resume and device timezone changes cannot alter Etheria time.
    /// </summary>
    public static class EtheriaServerClock
    {
        private static DateTimeOffset _anchorUtc = DateTimeOffset.UtcNow;
        private static long _anchorTimestamp = Stopwatch.GetTimestamp();
        private static int _utcOffsetMinutes;
        private static bool _hasServerAnchor;

        public static bool IsSynchronized => _hasServerAnchor;
        public static string TimeZoneId { get; private set; } = "UTC";
        public static int UtcOffsetMinutes => _utcOffsetMinutes;

        public static DateTimeOffset UtcNow
        {
            get
            {
                var elapsed = (Stopwatch.GetTimestamp() - _anchorTimestamp) / (double)Stopwatch.Frequency;
                return _anchorUtc.AddSeconds(Math.Max(0d, elapsed));
            }
        }

        public static DateTimeOffset LocalNow => UtcNow.ToOffset(TimeSpan.FromMinutes(_utcOffsetMinutes));
        public static long UtcNowMilliseconds => UtcNow.ToUnixTimeMilliseconds();

        public static bool Synchronize(string serverTime, string serverLocalTime = null,
            string serverTimeZone = null, int serverUtcOffsetMinutes = 0)
        {
            if (!DateTimeOffset.TryParse(serverTime, CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var parsed)) return false;

            _anchorUtc = parsed.ToUniversalTime();
            _anchorTimestamp = Stopwatch.GetTimestamp();
            _utcOffsetMinutes = Math.Max(-840, Math.Min(840, serverUtcOffsetMinutes));
            if (!string.IsNullOrWhiteSpace(serverTimeZone)) TimeZoneId = serverTimeZone;
            if (!string.IsNullOrWhiteSpace(serverLocalTime) &&
                DateTime.TryParse(serverLocalTime, CultureInfo.InvariantCulture, DateTimeStyles.None, out var local))
            {
                var derivedOffset = (local - parsed.UtcDateTime).TotalMinutes;
                if (Math.Abs(derivedOffset) <= 840d) _utcOffsetMinutes = (int)Math.Round(derivedOffset);
            }
            _hasServerAnchor = true;
            return true;
        }

        public static bool SynchronizeUtc(string serverTime) =>
            Synchronize(serverTime, null, TimeZoneId, _utcOffsetMinutes);
    }
}
