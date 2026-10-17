using Etheria.Runtime.Features.WorldMap;
using NUnit.Framework;
using UnityEngine;

namespace Etheria.Tests.WorldMap
{
    public sealed class WorldMapCoordinateMapperTests
    {
        [Test]
        public void StrategicCoordinatesMapToUnityXZWithoutChangingHeight()
        {
            var world = WorldMapCoordinateMapper.StrategicToWorld(125f, -500f, 18f);

            Assert.That(world, Is.EqualTo(new Vector3(125f, 18f, -500f)));
            Assert.That(WorldMapCoordinateMapper.WorldToStrategic(world), Is.EqualTo(new Vector2(125f, -500f)));
        }

        [Test]
        public void StrategicWorldEdgesMapToTheFirstAndLastTerrainSamples()
        {
            Assert.That(WorldMapCoordinateMapper.StrategicToCell(-40000f, -40000f, 1200, 1200, 80000f, 80000f),
                Is.EqualTo(Vector2Int.zero));
            Assert.That(WorldMapCoordinateMapper.StrategicToCell(40000f, 40000f, 1200, 1200, 80000f, 80000f),
                Is.EqualTo(new Vector2Int(1199, 1199)));
            Assert.That(WorldMapCoordinateMapper.StrategicToCell(0f, 0f, 1200, 1200, 80000f, 80000f),
                Is.EqualTo(new Vector2Int(599, 599)));
        }

        [Test]
        public void FullWorldViewportCoversAllManifestChunksIncludingIrregularEdge()
        {
            WorldMapCoordinateMapper.GetVisibleChunkBounds(new Rect(-40000f, -40000f, 80000f, 80000f),
                1200, 1200, 64, 80000f, 80000f,
                out var minChunkX, out var minChunkY, out var maxChunkX, out var maxChunkY);

            Assert.That(minChunkX, Is.Zero);
            Assert.That(minChunkY, Is.Zero);
            Assert.That(maxChunkX, Is.EqualTo(18));
            Assert.That(maxChunkY, Is.EqualTo(18));
        }

        [Test]
        public void ServerZoomStaysWithinItsSupportedZeroToFourRange()
        {
            Assert.That(WorldMapCoordinateMapper.StrategicViewportZoom(26000f, 26000f, 45f).x, Is.EqualTo(0f));
            Assert.That(WorldMapCoordinateMapper.StrategicViewportZoom(45f, 26000f, 45f).x, Is.EqualTo(4f));
            var middle = WorldMapCoordinateMapper.StrategicViewportZoom(13022.5f, 26000f, 45f).x;
            Assert.That(middle, Is.GreaterThan(1.9f).And.LessThan(2.1f));
        }
    }
}
