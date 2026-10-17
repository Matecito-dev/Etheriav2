using System.Globalization;
using Etheria.Runtime.Features.WorldMap;
using NUnit.Framework;

namespace Etheria.Tests.WorldMap
{
    public sealed class WorldMapSearchApiTests
    {
        [Test]
        public void SearchPathEscapesInputsAndNormalizesKind()
        {
            var path = WorldMapSearchApi.BuildSearchPath("world / 2", " Puerto & Río ", "CITY");

            Assert.That(path, Is.EqualTo("/world/map/search?worldId=world%20%2F%202&q=Puerto%20%26%20R%C3%ADo&kind=city"));
        }

        [Test]
        public void FavoritePathsEscapeWorldAndFavoriteIdentifiers()
        {
            Assert.That(WorldMapSearchApi.BuildFavoritesPath("world 1"),
                Is.EqualTo("/world/map/favorites?worldId=world%201"));
            Assert.That(WorldMapSearchApi.BuildDeleteFavoritePath("world 1", "favorite/2"),
                Is.EqualTo("/world/map/favorites/favorite%2F2?worldId=world%201"));
        }

        [Test]
        public void CoordinatesUseInvariantDecimalSeparator()
        {
            var previousCulture = CultureInfo.CurrentCulture;
            try
            {
                CultureInfo.CurrentCulture = CultureInfo.GetCultureInfo("es-AR");
                Assert.That(WorldMapSearchApi.FormatCoordinate(12.5f), Is.EqualTo("12.5"));
            }
            finally { CultureInfo.CurrentCulture = previousCulture; }
        }
    }
}
