using Etheria.Runtime.Features.WorldMap;
using NUnit.Framework;

namespace Etheria.Tests.WorldMap
{
    public sealed class WorldMapWeatherModelTests
    {
        [Test]
        public void SameWorldRegionSeasonAndQuarterHourProduceSameSnapshot()
        {
            var first = WorldMapWeatherModel.Sample("w-1", 945u, -1200f, 2300f, 80000f, 80000f,
                1, 0.72f, 60f, 0.2f, "AUTUMN", 1_800_000_000_000L);
            var second = WorldMapWeatherModel.Sample("w-1", 945u, -1180f, 2320f, 80000f, 80000f,
                1, 0.72f, 60f, 0.2f, "AUTUMN", 1_800_000_000_123L);

            Assert.That(first.RegionX, Is.EqualTo(second.RegionX));
            Assert.That(first.RegionZ, Is.EqualTo(second.RegionZ));
            Assert.That(first.ValidFromMs, Is.EqualTo(second.ValidFromMs));
            Assert.That(first.Kind, Is.EqualTo(second.Kind));
            Assert.That(first.WindX, Is.EqualTo(second.WindX));
            Assert.That(first.WindZ, Is.EqualTo(second.WindZ));
        }

        [Test]
        public void DifferentWorldSeedsDoNotShareTheSameWeatherKeyStream()
        {
            var first = WorldMapWeatherModel.Sample("w-1", 945u, 100f, 100f, 80000f, 80000f,
                0, 0.5f, 0f, 0f, "SPRING", 1_800_000_000_000L);
            var second = WorldMapWeatherModel.Sample("w-2", 945u, 100f, 100f, 80000f, 80000f,
                0, 0.5f, 0f, 0f, "SPRING", 1_800_000_000_000L);

            Assert.That(first.WindX == second.WindX && first.WindZ == second.WindZ, Is.False);
        }

        [Test]
        public void TransitionBlendsOldPrecipitationAndNewCloudCover()
        {
            var from = new WorldWeatherSample { Kind = WorldWeatherKind.Rain, RainIntensity = 0.8f, CloudCover = 0.7f };
            var to = new WorldWeatherSample { Kind = WorldWeatherKind.Clear, RainIntensity = 0f, CloudCover = 0.2f };

            var middle = WorldMapWeatherModel.Blend(from, to, 0.5f);

            Assert.That(middle.Kind, Is.EqualTo(WorldWeatherKind.Clear));
            Assert.That(middle.RainIntensity, Is.GreaterThan(0f).And.LessThan(0.8f));
            Assert.That(middle.CloudCover, Is.GreaterThan(0.2f).And.LessThan(0.7f));
        }
    }
}
