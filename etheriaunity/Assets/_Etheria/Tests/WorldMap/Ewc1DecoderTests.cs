using System.IO;
using System.IO.Compression;
using Etheria.Runtime.Features.WorldMap.Terrain;
using NUnit.Framework;

namespace Etheria.Tests.WorldMap
{
    public sealed class Ewc1DecoderTests
    {
        [Test]
        public void DecodesRawPacketAndKeepsFiveLayerOffsets()
        {
            var packet = BuildPacket(129, 129, 1, 1, 1, 69, 69, 60, 60, 4, 4);

            Assert.That(Ewc1Decoder.TryDecode(packet, "v3:fixture", 64, out var chunk, out var error), Is.True, error);
            Assert.That(chunk.ChunkX, Is.EqualTo(1));
            Assert.That(chunk.ChunkY, Is.EqualTo(1));
            Assert.That(chunk.TerrainVersion, Is.EqualTo("v3:fixture"));
            Assert.That(chunk.SampleCount, Is.EqualTo(69 * 69));
            Assert.That(chunk.BiomeCodes[0], Is.EqualTo(10));
            Assert.That(chunk.Heights[0], Is.EqualTo(40));
            Assert.That(chunk.RiverFlow[0], Is.EqualTo(70));
            Assert.That(chunk.LakeMask[0], Is.EqualTo(1));
            Assert.That(chunk.Moisture[0], Is.EqualTo(130));
            Assert.That(chunk.SampleColumnCoordinates[0], Is.EqualTo(60));
            Assert.That(chunk.SampleColumnCoordinates[4], Is.EqualTo(64));
            Assert.That(chunk.SampleColumnCoordinates[chunk.LocalChunkColumn], Is.EqualTo(64));
            Assert.That(chunk.SampleIndex(1, 0), Is.EqualTo(1));
        }

        [Test]
        public void DecodesGzipAndClampsOnlyTheIrregularFinalWorldEdgeSample()
        {
            var packet = Gzip(BuildPacket(130, 130, 1, 1, 4, 19, 19, 60, 60, 1, 1));

            Assert.That(Ewc1Decoder.TryDecode(packet, "edge", 64, out var chunk, out var error), Is.True, error);
            Assert.That(chunk.LodStep, Is.EqualTo(4));
            Assert.That(chunk.SampleColumnCoordinates[0], Is.EqualTo(60));
            Assert.That(chunk.SampleColumnCoordinates[1], Is.EqualTo(64));
            Assert.That(chunk.SampleColumnCoordinates[17], Is.EqualTo(128));
            Assert.That(chunk.SampleColumnCoordinates[18], Is.EqualTo(129));
            Assert.That(chunk.SampleRowCoordinates[18], Is.EqualTo(129));
        }

        [TestCase("EWX1", 1, 1, 5, 69, 69, "El encabezado")]
        [TestCase("EWC1", 2, 1, 5, 69, 69, "versión")]
        [TestCase("EWC1", 1, 3, 5, 69, 69, "LOD")]
        [TestCase("EWC1", 1, 1, 4, 69, 69, "cinco capas")]
        public void RejectsUnknownHeaderFields(string magic, int version, int lod, int layers,
            int sampleColumns, int sampleRows, string messagePart)
        {
            var packet = BuildPacket(129, 129, 1, 1, 1, 69, 69, 60, 60, 4, 4);
            WriteAscii(packet, 0, magic);
            WriteUInt16(packet, 4, (ushort)version);
            packet[6] = (byte)lod;
            packet[7] = (byte)layers;
            WriteUInt16(packet, 48, (ushort)sampleColumns);
            WriteUInt16(packet, 50, (ushort)sampleRows);

            Assert.That(Ewc1Decoder.TryDecode(packet, "", 64, out var chunk, out var error), Is.False);
            Assert.That(chunk, Is.Null);
            Assert.That(error, Does.Contain(messagePart));
        }

        [Test]
        public void RejectsOutOfBoundsAndMismatchedChunkOrigins()
        {
            var packet = BuildPacket(129, 129, 1, 1, 1, 69, 69, 60, 60, 4, 4);
            WriteUInt32(packet, 8, 2);
            Assert.That(Ewc1Decoder.TryDecode(packet, "", 64, out _, out var boundsError), Is.False);
            Assert.That(boundsError, Does.Contain("fuera de los límites"));

            packet = BuildPacket(129, 129, 1, 1, 1, 69, 69, 60, 60, 4, 4);
            WriteUInt16(packet, 44, 3);
            Assert.That(Ewc1Decoder.TryDecode(packet, "", 64, out _, out var originError), Is.False);
            Assert.That(originError, Does.Contain("origen local"));
        }

        [Test]
        public void RejectsTruncatedPacketsAndCorruptGzip()
        {
            Assert.That(Ewc1Decoder.TryDecode(new byte[] { 1, 2, 3, 4 }, "", 64, out _, out _), Is.False);
            Assert.That(Ewc1Decoder.TryDecode(new byte[] { 0x1f, 0x8b, 0, 0 }, "", 64, out _, out _), Is.False);

            var valid = BuildPacket(129, 129, 1, 1, 1, 69, 69, 60, 60, 4, 4);
            Assert.That(Ewc1Decoder.TryDecode(valid, "", 64, out _, out _), Is.True);
            Assert.That(Ewc1Decoder.TryDecode(new byte[valid.Length - 1], "", 64, out _, out _), Is.False);
        }

        [Test]
        public void BuildsOneBatchedMeshUsingGlobalWorldCoordinates()
        {
            var packet = BuildPacket(129, 129, 1, 1, 1, 69, 69, 60, 60, 4, 4);
            Assert.That(Ewc1Decoder.TryDecode(packet, "mesh", 64, out var chunk, out var error), Is.True, error);

            var meshes = Ewc1TerrainMeshBuilder.Build(chunk);
            Assert.That(meshes, Is.Not.Null);
            Assert.That(meshes.Ground.vertexCount, Is.GreaterThan(0));
            Assert.That(meshes.Water.vertexCount, Is.GreaterThan(0));
            Assert.That(meshes.Ground.bounds.min.x, Is.EqualTo(0f).Within(0.01f));
            Assert.That(meshes.Ground.bounds.max.x, Is.EqualTo(40_000f).Within(0.01f));
            Assert.That(meshes.Ground.bounds.min.z, Is.EqualTo(0f).Within(0.01f));
            Assert.That(meshes.Ground.bounds.max.z, Is.EqualTo(40_000f).Within(0.01f));

            UnityEngine.Object.DestroyImmediate(meshes.Ground);
            UnityEngine.Object.DestroyImmediate(meshes.Water);
        }

        [Test]
        public void AdjacentChunkMeshesMeetAtTheSameStrategicCoordinate()
        {
            var leftPacket = BuildPacket(129, 129, 0, 0, 1, 69, 69, 0, 0, 0, 0);
            var rightPacket = BuildPacket(129, 129, 1, 0, 1, 69, 69, 60, 0, 4, 0);
            Assert.That(Ewc1Decoder.TryDecode(leftPacket, "seam", 64, out var left, out var leftError), Is.True, leftError);
            Assert.That(Ewc1Decoder.TryDecode(rightPacket, "seam", 64, out var right, out var rightError), Is.True, rightError);

            var leftMesh = Ewc1TerrainMeshBuilder.Build(left);
            var rightMesh = Ewc1TerrainMeshBuilder.Build(right);
            Assert.That(leftMesh.Ground.bounds.max.x, Is.EqualTo(rightMesh.Ground.bounds.min.x).Within(0.01f));

            UnityEngine.Object.DestroyImmediate(leftMesh.Ground);
            UnityEngine.Object.DestroyImmediate(leftMesh.Water);
            UnityEngine.Object.DestroyImmediate(rightMesh.Ground);
            UnityEngine.Object.DestroyImmediate(rightMesh.Water);
        }

        private static byte[] BuildPacket(int globalColumns, int globalRows, int chunkX, int chunkY,
            int lod, int sampleColumns, int sampleRows, int originColumn, int originRow,
            int localChunkColumn, int localChunkRow)
        {
            var count = sampleColumns * sampleRows;
            var bytes = new byte[Ewc1Decoder.HeaderBytes + count * Ewc1Decoder.LayerCount];
            WriteAscii(bytes, 0, "EWC1");
            WriteUInt16(bytes, 4, 1);
            bytes[6] = (byte)lod;
            bytes[7] = Ewc1Decoder.LayerCount;
            WriteUInt32(bytes, 8, (uint)chunkX);
            WriteUInt32(bytes, 12, (uint)chunkY);
            WriteUInt32(bytes, 16, (uint)globalColumns);
            WriteUInt32(bytes, 20, (uint)globalRows);
            WriteUInt32(bytes, 24, 80_000);
            WriteUInt32(bytes, 28, 80_000);
            WriteUInt32(bytes, 32, 17);
            WriteUInt32(bytes, 36, (uint)originColumn);
            WriteUInt32(bytes, 40, (uint)originRow);
            WriteUInt16(bytes, 44, (ushort)localChunkColumn);
            WriteUInt16(bytes, 46, (ushort)localChunkRow);
            WriteUInt16(bytes, 48, (ushort)sampleColumns);
            WriteUInt16(bytes, 50, (ushort)sampleRows);
            FillLayer(bytes, Ewc1Decoder.HeaderBytes, count, 10);
            FillLayer(bytes, Ewc1Decoder.HeaderBytes + count, count, 40);
            FillLayer(bytes, Ewc1Decoder.HeaderBytes + count * 2, count, 70);
            FillLayer(bytes, Ewc1Decoder.HeaderBytes + count * 3, count, 1);
            FillLayer(bytes, Ewc1Decoder.HeaderBytes + count * 4, count, 130);
            return bytes;
        }

        private static byte[] Gzip(byte[] value)
        {
            using (var output = new MemoryStream())
            {
                using (var gzip = new GZipStream(output, CompressionMode.Compress, true))
                    gzip.Write(value, 0, value.Length);
                return output.ToArray();
            }
        }

        private static void FillLayer(byte[] bytes, int offset, int count, byte value)
        {
            for (var i = 0; i < count; i++) bytes[offset + i] = value;
        }

        private static void WriteAscii(byte[] bytes, int offset, string value)
        {
            for (var i = 0; i < value.Length; i++) bytes[offset + i] = (byte)value[i];
        }

        private static void WriteUInt16(byte[] bytes, int offset, ushort value)
        {
            bytes[offset] = (byte)value;
            bytes[offset + 1] = (byte)(value >> 8);
        }

        private static void WriteUInt32(byte[] bytes, int offset, uint value)
        {
            bytes[offset] = (byte)value;
            bytes[offset + 1] = (byte)(value >> 8);
            bytes[offset + 2] = (byte)(value >> 16);
            bytes[offset + 3] = (byte)(value >> 24);
        }
    }
}
