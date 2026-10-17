using System;
using System.IO;
using System.IO.Compression;

namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    /// <summary>Defensive decoder for gzip-compressed EWH1 visual height chunks.</summary>
    public static class Ewh1Decoder
    {
        public const int HeaderBytes = 64;
        public const int MaxSampleDimension = 160;
        public const int MaxDecodedBytes = HeaderBytes + MaxSampleDimension * 4 + MaxSampleDimension * MaxSampleDimension * 2;

        public static bool TryDecode(byte[] payload, out WorldVisualHeightmapChunkData chunk, out string error)
        {
            chunk = null;
            error = "";
            if (payload == null || payload.Length < HeaderBytes) return Fail("El paquete EWH1 está vacío o incompleto.", out error);
            byte[] bytes;
            if (payload.Length >= 2 && payload[0] == 0x1f && payload[1] == 0x8b)
            {
                try
                {
                    using (var input = new MemoryStream(payload, false))
                    using (var gzip = new GZipStream(input, CompressionMode.Decompress, false))
                    using (var output = new MemoryStream())
                    {
                        var buffer = new byte[4096];
                        int read;
                        while ((read = gzip.Read(buffer, 0, buffer.Length)) > 0)
                        {
                            if (output.Length + read > MaxDecodedBytes) return Fail("El chunk EWH1 supera el límite de tamaño.", out error);
                            output.Write(buffer, 0, read);
                        }
                        bytes = output.ToArray();
                    }
                }
                catch (InvalidDataException) { return Fail("El chunk EWH1 comprimido está corrupto.", out error); }
                catch (IOException) { return Fail("No se pudo leer el chunk EWH1.", out error); }
            }
            else bytes = payload;

            if (bytes.Length < HeaderBytes || bytes[0] != (byte)'E' || bytes[1] != (byte)'W' ||
                bytes[2] != (byte)'H' || bytes[3] != (byte)'1') return Fail("El encabezado no corresponde a EWH1.", out error);
            var version = ReadUInt16(bytes, 4);
            var lod = bytes[6];
            var chunkX = ReadUInt32(bytes, 8);
            var chunkY = ReadUInt32(bytes, 12);
            var cols = ReadUInt32(bytes, 16);
            var rows = ReadUInt32(bytes, 20);
            var width = ReadUInt32(bytes, 24);
            var height = ReadUInt32(bytes, 28);
            var coreStartX = ReadUInt32(bytes, 32);
            var coreStartY = ReadUInt32(bytes, 36);
            var coreEndX = ReadUInt32(bytes, 40);
            var coreEndY = ReadUInt32(bytes, 44);
            var sampleColumns = ReadUInt16(bytes, 48);
            var sampleRows = ReadUInt16(bytes, 50);
            var coordBytes = (sampleColumns + sampleRows) * 2;
            var count = (long)sampleColumns * sampleRows;
            if (version != 1 || (lod != 1 && lod != 2 && lod != 4)) return Fail("La versión o el LOD EWH1 no es compatible.", out error);
            if (cols != 2049 || rows != 2049 || width == 0 || height == 0 || sampleColumns < 2 || sampleRows < 2 ||
                sampleColumns > MaxSampleDimension || sampleRows > MaxSampleDimension || count > MaxSampleDimension * MaxSampleDimension)
                return Fail("Las dimensiones del chunk EWH1 no son válidas.", out error);
            if (coreStartX >= coreEndX || coreStartY >= coreEndY || coreEndX >= cols || coreEndY >= rows)
                return Fail("Los límites del chunk EWH1 no son válidos.", out error);
            if (HeaderBytes + coordBytes + count * 2 != bytes.Length)
                return Fail("El tamaño del paquete EWH1 no coincide con sus dimensiones.", out error);

            var offset = HeaderBytes;
            var sampleX = new int[sampleColumns];
            for (var i = 0; i < sampleColumns; i++, offset += 2)
            {
                sampleX[i] = ReadUInt16(bytes, offset);
                if (sampleX[i] >= cols || (i > 0 && sampleX[i] <= sampleX[i - 1])) return Fail("Las coordenadas X EWH1 no son válidas.", out error);
            }
            var sampleY = new int[sampleRows];
            for (var i = 0; i < sampleRows; i++, offset += 2)
            {
                sampleY[i] = ReadUInt16(bytes, offset);
                if (sampleY[i] >= rows || (i > 0 && sampleY[i] <= sampleY[i - 1])) return Fail("Las coordenadas Y EWH1 no son válidas.", out error);
            }
            var heights = new ushort[(int)count];
            for (var i = 0; i < heights.Length; i++, offset += 2) heights[i] = ReadUInt16(bytes, offset);
            if (sampleX[0] > coreStartX || sampleX[sampleX.Length - 1] < coreEndX ||
                sampleY[0] > coreStartY || sampleY[sampleY.Length - 1] < coreEndY)
                return Fail("El chunk EWH1 no incluye la superficie y el halo de sus bordes.", out error);

            chunk = new WorldVisualHeightmapChunkData
            {
                ChunkX = (int)chunkX, ChunkY = (int)chunkY, GlobalColumns = (int)cols, GlobalRows = (int)rows,
                WorldWidth = (int)width, WorldHeight = (int)height,
                CoreStartX = (int)coreStartX, CoreStartY = (int)coreStartY,
                CoreEndX = (int)coreEndX, CoreEndY = (int)coreEndY,
                LodStep = lod, SampleX = sampleX, SampleY = sampleY, Heights = heights
            };
            return true;
        }

        private static ushort ReadUInt16(byte[] bytes, int offset) => (ushort)(bytes[offset] | (bytes[offset + 1] << 8));
        private static uint ReadUInt32(byte[] bytes, int offset) => (uint)(bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24));
        private static bool Fail(string message, out string error) { error = message; return false; }
    }
}
