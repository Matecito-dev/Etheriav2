using System.Globalization;
using Etheria.Runtime.Features.WorldMap;
using NUnit.Framework;

namespace Etheria.Tests.WorldMap
{
    public sealed class WorldMapLayersApiTests
    {
        [Test]
        public void ViewportPathEscapesWorldIdAndUsesInvariantDecimalCoordinates()
        {
            var previousCulture = CultureInfo.CurrentCulture;
            try
            {
                CultureInfo.CurrentCulture = CultureInfo.GetCultureInfo("es-AR");
                var path = WorldMapLayersApi.BuildViewportPath("world / 2",
                    new RectBounds(-1.25f, -2.5f, 3.75f, 4.5f), 1.125f);

                Assert.That(path, Is.EqualTo("/world/layers/viewport?worldId=world%20%2F%202&minX=-1.25&minY=-2.5&maxX=3.75&maxY=4.5&zoom=1.125"));
            }
            finally
            {
                CultureInfo.CurrentCulture = previousCulture;
            }
        }

        [Test]
        public void ViewportPathClampsZoomToServerRange()
        {
            var low = WorldMapLayersApi.BuildViewportPath("w", new RectBounds(0f, 0f, 1f, 1f), -2f);
            var high = WorldMapLayersApi.BuildViewportPath("w", new RectBounds(0f, 0f, 1f, 1f), 9f);

            Assert.That(low, Does.EndWith("&zoom=0"));
            Assert.That(high, Does.EndWith("&zoom=4"));
        }
    }
}
