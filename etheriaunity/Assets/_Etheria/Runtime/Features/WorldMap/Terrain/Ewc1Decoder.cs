using System;
using System.IO;
using System.IO.Compression;

namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    /// <summary>
    /// Defensive decoder for the backend's version 1 EWC1 packet. The API sends
    /// gzip-compressed packets; accepting an already-decompressed packet keeps
    /// the decoder independent from platform-specific UnityWebRequest behavior.
    /// </summary>
    public static class Ewc1Decoder
    {
        public const int HeaderBytes = 52;
        public const int LayerCount = 5;
        public const int MaxSampleDimension = 80;
        public const int MaxDecodedBytes = HeaderBytes + MaxSampleDimension * MaxSampleDimension * LayerCount;
        public const int MaxWorldCells = 1_440_000;

        public static bool TryDecode(byte[] payload, string terrainVersion, int chunkCells,
            out TerrainChunkData chunk, out string error)
        {
            chunk = null;
            error = "";
            if (payload == null || payload.Length < 4)
                return Fail("El paquete EWC1 está vacío o incompleto.", out error);

            byte[] bytes;
            if (IsGzip(payload))
            {
                if (!TryDecompress(payload, out bytes, out error)) return false;
            }
            else
            {
                bytes = payload;
            }

            if (bytes.Length < HeaderBytes || bytes[0] != (byte)'E' || bytes[1] != (byte)'W' ||
                bytes[2] != (byte)'C' || bytes[3] != (byte)'1')
                return Fail("El encabezado no corresponde a EWC1.", out error);

            var formatVersion = ReadUInt16(bytes, 4);
            var lod = bytes[6];
            var layerCount = bytes[7];
            if (formatVersion != 1) return Fail("La versión EWC1 no está soportada.", out error);
            if (lod != 1 && lod != 2 && lod != 4) return Fail("El LOD EWC1 debe ser 1, 2 o 4.", out error);
            if (layerCount != LayerCount) return Fail("El paquete EWC1 no contiene las cinco capas esperadas.", out error);
            if (chunkCells <= 0 || chunkCells > 512) return Fail("El tamaño de chunk indicado por el manifiesto es inválido.", out error);

            var chunkX = ReadUInt32(bytes, 8);
            var chunkY = ReadUInt32(bytes, 12);
            var globalColumns = ReadUInt32(bytes, 16);
            var globalRows = ReadUInt32(bytes, 20);
            var worldWidth = ReadUInt32(bytes, 24);
            var worldHeight = ReadUInt32(bytes, 28);
            var seed = ReadUInt32(bytes, 32);
            var originColumn = ReadUInt32(bytes, 36);
            var originRow = ReadUInt32(bytes, 40);
            var localChunkColumn = ReadUInt16(bytes, 44);
            var localChunkRow = ReadUInt16(bytes, 46);
            var sampleColumns = ReadUInt16(bytes, 48);
            var sampleRows = ReadUInt16(bytes, 50);

            var totalCells = (ulong)globalColumns * globalRows;
            if (globalColumns < 2 || globalRows < 2 || totalCells > MaxWorldCells)
                return Fail("Las dimensiones del mundo EWC1 son inválidas o exceden el límite soportado.", out error);
            if (worldWidth == 0 || worldHeight == 0 || worldWidth > int.MaxValue || worldHeight > int.MaxValue)
                return Fail("El tamaño físico del mundo EWC1 es inválido.", out error);
            if (sampleColumns < 2 || sampleRows < 2 || sampleColumns > MaxSampleDimension || sampleRows > MaxSampleDimension)
                return Fail("Las dimensiones muestreadas del chunk EWC1 exceden el rango soportado.", out error);

            var chunkColumns = ((ulong)globalColumns - 1 + (uint)chunkCells - 1) / (uint)chunkCells;
            var chunkRows = ((ulong)globalRows - 1 + (uint)chunkCells - 1) / (uint)chunkCells;
            if (chunkX >= chunkColumns || chunkY >= chunkRows)
                return Fail("El chunk EWC1 está fuera de los límites del mundo.", out error);

            var countLong = (ulong)sampleColumns * sampleRows;
            var expectedBytes = (ulong)HeaderBytes + countLong * LayerCount;
            if (expectedBytes != (ulong)bytes.Length || expectedBytes > MaxDecodedBytes)
                return Fail("El tamaño del paquete EWC1 no coincide con las dimensiones declaradas.", out error);

            var startColumn = (ulong)chunkX * (uint)chunkCells;
            var startRow = (ulong)chunkY * (uint)chunkCells;
            if (startColumn >= globalColumns - 1 || startRow >= globalRows - 1 ||
                localChunkColumn >= sampleColumns || localChunkRow >= sampleRows ||
                (ulong)originColumn + (ulong)localChunkColumn * lod != startColumn ||
                (ulong)originRow + (ulong)localChunkRow * lod != startRow)
                return Fail("El origen local del chunk no coincide con sus coordenadas estratégicas.", out error);

            if (originColumn >= globalColumns || originRow >= globalRows)
                return Fail("El origen muestreado del chunk excede el terreno.", out error);

            var sampleCount = (int)countLong;
            var layerBytes = sampleCount;
            var chunkData = new TerrainChunkData
            {
                ChunkX = (int)chunkX,
                ChunkY = (int)chunkY,
                GlobalColumns = (int)globalColumns,
                GlobalRows = (int)globalRows,
                WorldWidth = (int)worldWidth,
                WorldHeight = (int)worldHeight,
                Seed = seed,
                OriginColumn = (int)originColumn,
                OriginRow = (int)originRow,
                LocalChunkColumn = localChunkColumn,
                LocalChunkRow = localChunkRow,
                SampleColumns = sampleColumns,
                SampleRows = sampleRows,
                LodStep = lod,
                ChunkCells = chunkCells,
                TerrainVersion = terrainVersion ?? "",
                BiomeCodes = CopyLayer(bytes, HeaderBytes, layerBytes),
                Heights = CopyLayer(bytes, HeaderBytes + layerBytes, layerBytes),
                RiverFlow = CopyLayer(bytes, HeaderBytes + layerBytes * 2, layerBytes),
                LakeMask = CopyLayer(bytes, HeaderBytes + layerBytes * 3, layerBytes),
                Moisture = CopyLayer(bytes, HeaderBytes + layerBytes * 4, layerBytes)
            };

            if (!TryBuildSampleCoordinates(chunkData, out error)) return false;
            chunk = chunkData;
            return true;
        }

        private static bool TryBuildSampleCoordinates(TerrainChunkData chunk, out string error)
        {
            error = "";
            chunk.SampleColumnCoordinates = new int[chunk.SampleColumns];
            chunk.SampleRowCoordinates = new int[chunk.SampleRows];
            for (var i = 0; i < chunk.SampleColumns; i++)
            {
                var coordinate = chunk.OriginColumn + i * chunk.LodStep;
                // The wire format has a fixed LOD step, while the serializer may
                // append the world's final sample at an irregular edge (even in
                // a non-final chunk whose four-cell halo reaches that edge).
                if (i == chunk.SampleColumns - 1 && coordinate >= chunk.GlobalColumns)
                    coordinate = chunk.GlobalColumns - 1;
                if (coordinate < 0 || coordinate >= chunk.GlobalColumns ||
                    (i > 0 && coordinate <= chunk.SampleColumnCoordinates[i - 1]))
                    return Fail("Las muestras horizontales de EWC1 no son monótonas o están fuera del mundo.", out error);
                chunk.SampleColumnCoordinates[i] = coordinate;
            }
            for (var i = 0; i < chunk.SampleRows; i++)
            {
                var coordinate = chunk.OriginRow + i * chunk.LodStep;
                if (i == chunk.SampleRows - 1 && coordinate >= chunk.GlobalRows)
                    coordinate = chunk.GlobalRows - 1;
                if (coordinate < 0 || coordinate >= chunk.GlobalRows ||
                    (i > 0 && coordinate <= chunk.SampleRowCoordinates[i - 1]))
                    return Fail("Las muestras verticales de EWC1 no son monótonas o están fuera del mundo.", out error);
                chunk.SampleRowCoordinates[i] = coordinate;
            }
            return true;
        }

        private static byte[] CopyLayer(byte[] bytes, int offset, int count)
        {
            var result = new byte[count];
            Buffer.BlockCopy(bytes, offset, result, 0, count);
            return result;
        }

        private static bool IsGzip(byte[] payload) => payload.Length >= 2 && payload[0] == 0x1f && payload[1] == 0x8b;

        private static bool TryDecompress(byte[] compressed, out byte[] result, out string error)
        {
            result = null;
            error = "";
            try
            {
                using (var input = new MemoryStream(compressed, false))
                using (var gzip = new GZipStream(input, CompressionMode.Decompress, false))
                using (var output = new MemoryStream())
                {
                    var buffer = new byte[4096];
                    int read;
                    while ((read = gzip.Read(buffer, 0, buffer.Length)) > 0)
                    {
                        if (output.Length + read > MaxDecodedBytes)
                            return Fail("El chunk gzip supera el tamaño máximo permitido.", out error);
                        output.Write(buffer, 0, read);
                    }
                    result = output.ToArray();
                    return true;
                }
            }
            catch (InvalidDataException)
            {
                return Fail("El chunk EWC1 comprimido está corrupto.", out error);
            }
            catch (IOException)
            {
                return Fail("No se pudo leer el chunk EWC1 comprimido.", out error);
            }
        }

        private static ushort ReadUInt16(byte[] bytes, int offset) =>
            (ushort)(bytes[offset] | (bytes[offset + 1] << 8));

        private static uint ReadUInt32(byte[] bytes, int offset) =>
            (uint)(bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24));

        private static bool Fail(string message, out string error)
        {
            error = message;
            return false;
        }
    }
}
