using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    /// <summary>
    /// Creates one smooth, batched ground mesh and one water mesh for an EWC1
    /// chunk. EWC1 remains the strategic source; only its visual interpretation
    /// changes here.
    /// </summary>
    public static class Ewc1TerrainMeshBuilder
    {
        public const int GroundMaterialCount = 8;
        private const int GrassMaterial = 0;
        private const int ForestMaterial = 1;
        private const int MountainMaterial = 2;
        private const int WaterShelfMaterial = 3;
        private const int RoadMaterial = 4;
        private const int SoilMaterial = 5;
        private const int SnowMaterial = 6;
        private const int CliffRockMaterial = 7;
        private const float HeightScale = 12f;
        private const byte RiverFlowThreshold = 72;

        private static readonly Color32[] BiomeColors =
        {
            new Color32(82, 120, 56, 255), new Color32(41, 87, 46, 255),
            new Color32(107, 110, 102, 255), new Color32(26, 79, 94, 255),
            new Color32(122, 92, 51, 255), new Color32(128, 133, 84, 255),
            new Color32(166, 133, 74, 255), new Color32(71, 87, 51, 255),
            new Color32(143, 153, 141, 255), new Color32(107, 115, 61, 255),
            new Color32(26, 69, 33, 255), new Color32(143, 133, 61, 255),
            new Color32(46, 79, 64, 255)
        };

        public static TerrainMeshPair Build(TerrainChunkData chunk)
        {
            if (chunk == null) return null;
            if (chunk.SampleColumns < 2 || chunk.SampleRows < 2 || chunk.ChunkCells <= 0 || chunk.LodStep <= 0)
                return null;
            if (!HasLayerLength(chunk.BiomeCodes, chunk) || !HasLayerLength(chunk.Heights, chunk) ||
                !HasLayerLength(chunk.RiverFlow, chunk) || !HasLayerLength(chunk.LakeMask, chunk) ||
                !HasLayerLength(chunk.Moisture, chunk) || chunk.SampleColumnCoordinates == null ||
                chunk.SampleColumnCoordinates.Length != chunk.SampleColumns || chunk.SampleRowCoordinates == null ||
                chunk.SampleRowCoordinates.Length != chunk.SampleRows)
                return null;

            var vertices = new List<Vector3>(chunk.SampleCount);
            var normals = new List<Vector3>(chunk.SampleCount);
            var colors = new List<Color32>(chunk.SampleCount);
            var uvs = new List<Vector2>(chunk.SampleCount);
            var tangents = new List<Vector4>(chunk.SampleCount);
            var indices = new List<int>[GroundMaterialCount];
            for (var i = 0; i < indices.Length; i++) indices[i] = new List<int>(chunk.SampleCount * 6 / GroundMaterialCount);
            var waterVertices = new List<Vector3>();
            var waterNormals = new List<Vector3>();
            var waterColors = new List<Color32>();
            var waterIndices = new List<int>();

            var chunkWidth = Mathf.Min(chunk.ChunkCells,
                chunk.GlobalColumns - 1 - chunk.ChunkX * chunk.ChunkCells);
            var chunkDepth = Mathf.Min(chunk.ChunkCells,
                chunk.GlobalRows - 1 - chunk.ChunkY * chunk.ChunkCells);
            if (chunkWidth <= 0 || chunkDepth <= 0) return null;

            var startColumn = chunk.LocalChunkColumn;
            var startRow = chunk.LocalChunkRow;
            var endColumn = Mathf.Min(chunk.SampleColumns - 1, startColumn + Mathf.CeilToInt((float)chunkWidth / chunk.LodStep));
            var endRow = Mathf.Min(chunk.SampleRows - 1, startRow + Mathf.CeilToInt((float)chunkDepth / chunk.LodStep));
            if (startColumn >= endColumn || startRow >= endRow) return null;

            // One shared vertex per sample gives the mesh a continuous surface.
            // EWC1 carries a four-cell halo, so central-difference normals use
            // the same neighbours on both sides of every chunk seam.
            for (var row = startRow; row <= endRow; row++)
            {
                var rowBefore = Mathf.Max(0, row - 1);
                var rowAfter = Mathf.Min(chunk.SampleRows - 1, row + 1);
                var zBefore = WorldCoordinate(chunk.SampleRowCoordinates[rowBefore], chunk.GlobalRows, chunk.WorldHeight);
                var zAfter = WorldCoordinate(chunk.SampleRowCoordinates[rowAfter], chunk.GlobalRows, chunk.WorldHeight);
                for (var column = startColumn; column <= endColumn; column++)
                {
                    var globalColumn = chunk.SampleColumnCoordinates[column];
                    var globalRow = chunk.SampleRowCoordinates[row];
                    var x = WorldCoordinate(globalColumn, chunk.GlobalColumns, chunk.WorldWidth);
                    var z = WorldCoordinate(globalRow, chunk.GlobalRows, chunk.WorldHeight);
                    var sample = chunk.SampleIndex(column, row);
                    var columnBefore = Mathf.Max(0, column - 1);
                    var columnAfter = Mathf.Min(chunk.SampleColumns - 1, column + 1);
                    var xBefore = WorldCoordinate(chunk.SampleColumnCoordinates[columnBefore], chunk.GlobalColumns, chunk.WorldWidth);
                    var xAfter = WorldCoordinate(chunk.SampleColumnCoordinates[columnAfter], chunk.GlobalColumns, chunk.WorldWidth);
                    var leftHeight = QuantizeHeight(chunk.Heights[chunk.SampleIndex(columnBefore, row)]);
                    var rightHeight = QuantizeHeight(chunk.Heights[chunk.SampleIndex(columnAfter, row)]);
                    var northHeight = QuantizeHeight(chunk.Heights[chunk.SampleIndex(column, rowBefore)]);
                    var southHeight = QuantizeHeight(chunk.Heights[chunk.SampleIndex(column, rowAfter)]);
                    var dx = Mathf.Max(0.001f, xAfter - xBefore);
                    var dz = Mathf.Max(0.001f, zAfter - zBefore);
                    var normal = new Vector3(-(rightHeight - leftHeight) / dx, 1f,
                        -(southHeight - northHeight) / dz).normalized;
                    var height = QuantizeHeight(chunk.Heights[sample]);
                    var color = TerrainColor(chunk.BiomeCodes[sample], chunk.Heights[sample],
                        chunk.Moisture[sample], globalRow * chunk.GlobalColumns + globalColumn, chunk.Seed);
                    AddTerrainVertex(vertices, normals, colors, uvs, tangents,
                        new Vector3(x, height, z), normal, color);
                }
            }

            var rowCount = endRow - startRow + 1;
            var columnCount = endColumn - startColumn + 1;
            for (var row = 0; row < rowCount - 1; row++)
            for (var column = 0; column < columnCount - 1; column++)
            {
                var sample = chunk.SampleIndex(startColumn + column, startRow + row);
                var a = row * columnCount + column;
                var b = (row + 1) * columnCount + column;
                var c = row * columnCount + column + 1;
                var d = (row + 1) * columnCount + column + 1;
                var averageNormalY = (normals[a].y + normals[b].y + normals[c].y + normals[d].y) * 0.25f;
                var material = indices[SurfaceMaterialForVisual(chunk.BiomeCodes[sample], chunk.Heights[sample] / 255f,
                    averageNormalY, chunk.Moisture[sample], chunk.RiverFlow[sample], chunk.LakeMask[sample])];
                // Row coordinates increase toward strategic north (+Z).
                material.Add(a); material.Add(b); material.Add(c);
                material.Add(c); material.Add(b); material.Add(d);

                var column0 = startColumn + column;
                var row0 = startRow + row;
                var column1 = column0 + 1;
                var row1 = row0 + 1;
                var x0 = WorldCoordinate(chunk.SampleColumnCoordinates[column0], chunk.GlobalColumns, chunk.WorldWidth);
                var x1 = WorldCoordinate(chunk.SampleColumnCoordinates[column1], chunk.GlobalColumns, chunk.WorldWidth);
                var z0 = WorldCoordinate(chunk.SampleRowCoordinates[row0], chunk.GlobalRows, chunk.WorldHeight);
                var z1 = WorldCoordinate(chunk.SampleRowCoordinates[row1], chunk.GlobalRows, chunk.WorldHeight);
                AppendWaterIfNeeded(chunk, sample, x0, x1, z0, z1,
                    QuantizeHeight(chunk.Heights[sample]), waterVertices, waterNormals, waterColors, waterIndices);
            }

            return new TerrainMeshPair
            {
                Ground = CreateGroundMesh("EWC1 ground", vertices, normals, colors, uvs, tangents, indices),
                Water = CreateMesh("EWC1 water", waterVertices, waterNormals, waterColors, waterIndices)
            };
        }

        public static int SurfaceMaterialForBiome(byte biome)
        {
            switch (biome)
            {
                case 1: case 7: case 10: case 12: return ForestMaterial;
                case 2: return MountainMaterial;
                case 3: return WaterShelfMaterial;
                case 4: return RoadMaterial;
                case 5: case 6: case 11: return SoilMaterial;
                case 8: return SnowMaterial;
                default: return GrassMaterial;
            }
        }

        /// <summary>Choose a terrain layer from immutable strategic inputs and the rendered surface slope.</summary>
        public static int SurfaceMaterialForVisual(byte biome, float normalizedHeight, float normalY,
            byte moisture, byte riverFlow, byte lakeMask)
        {
            if (biome == 3) return WaterShelfMaterial;
            if (normalY < 0.68f) return CliffRockMaterial;
            if (biome == 8 || normalizedHeight >= 0.78f) return SnowMaterial;
            if (lakeMask > 0 || riverFlow >= RiverFlowThreshold) return SoilMaterial;
            if (moisture >= 210 && normalY > 0.9f && biome != 1 && biome != 7 && biome != 10 && biome != 12)
                return ForestMaterial;
            return SurfaceMaterialForBiome(biome);
        }

        public static float QuantizeHeight(byte heightByte)
        {
            // Kept under its old name for callers compiled against the earlier
            // renderer; it no longer quantizes the strategic byte height.
            return heightByte * HeightScale;
        }

        private static void AppendWaterIfNeeded(TerrainChunkData chunk, int sample, float x0, float x1,
            float z0, float z1, float terrainHeight, List<Vector3> vertices, List<Vector3> normals,
            List<Color32> colors, List<int> indices)
        {
            var lake = chunk.LakeMask[sample] == 1;
            var flow = chunk.RiverFlow[sample];
            if (!lake && flow < RiverFlowThreshold) return;

            var centerX = (x0 + x1) * 0.5f;
            var centerZ = (z0 + z1) * 0.5f;
            var halfWidth = lake ? (x1 - x0) * 0.48f : (x1 - x0) * (0.12f + flow / 255f * 0.14f);
            var halfDepth = lake ? (z1 - z0) * 0.48f : (z1 - z0) * 0.44f;
            var y = terrainHeight + (lake ? 5f : 3.5f);
            var color = lake ? new Color32(34, 103, 130, 232) : new Color32(35, 122, 151, 232);
            AppendQuad(vertices, normals, colors, indices,
                new Vector3(centerX - halfWidth, y, centerZ - halfDepth),
                new Vector3(centerX - halfWidth, y, centerZ + halfDepth),
                new Vector3(centerX + halfWidth, y, centerZ - halfDepth),
                new Vector3(centerX + halfWidth, y, centerZ + halfDepth), Vector3.up, color);
        }

        private static Mesh CreateMesh(string name, List<Vector3> vertices, List<Vector3> normals,
            List<Color32> colors, List<int> indices)
        {
            var mesh = new Mesh { name = name };
            if (vertices.Count > 65535) mesh.indexFormat = IndexFormat.UInt32;
            mesh.SetVertices(vertices);
            mesh.SetNormals(normals);
            mesh.SetColors(colors);
            mesh.SetTriangles(indices, 0, true);
            mesh.RecalculateBounds();
            return mesh;
        }

        private static Mesh CreateGroundMesh(string name, List<Vector3> vertices, List<Vector3> normals,
            List<Color32> colors, List<Vector2> uvs, List<Vector4> tangents, List<int>[] indices)
        {
            var mesh = new Mesh { name = name, subMeshCount = indices.Length };
            if (vertices.Count > 65535) mesh.indexFormat = IndexFormat.UInt32;
            mesh.SetVertices(vertices);
            mesh.SetNormals(normals);
            mesh.SetColors(colors);
            mesh.SetUVs(0, uvs);
            mesh.SetTangents(tangents);
            for (var i = 0; i < indices.Length; i++) mesh.SetTriangles(indices[i], i, false);
            mesh.RecalculateBounds();
            return mesh;
        }

        private static void AddTerrainVertex(List<Vector3> vertices, List<Vector3> normals,
            List<Color32> colors, List<Vector2> uvs, List<Vector4> tangents,
            Vector3 position, Vector3 normal, Color32 color)
        {
            vertices.Add(position);
            normals.Add(normal);
            colors.Add(color);
            uvs.Add(ProjectWorldUv(position, normal));
            tangents.Add(WorldTangent(normal));
        }

        private static Vector2 ProjectWorldUv(Vector3 position, Vector3 normal)
        {
            if (Mathf.Abs(normal.y) >= Mathf.Abs(normal.x) && Mathf.Abs(normal.y) >= Mathf.Abs(normal.z))
                return new Vector2(position.x, position.z);
            if (Mathf.Abs(normal.x) >= Mathf.Abs(normal.z)) return new Vector2(position.z, position.y);
            return new Vector2(position.x, position.y);
        }

        private static Vector4 WorldTangent(Vector3 normal)
        {
            if (Mathf.Abs(normal.y) >= Mathf.Abs(normal.x) && Mathf.Abs(normal.y) >= Mathf.Abs(normal.z))
                return new Vector4(1f, 0f, 0f, -Mathf.Sign(normal.y));
            if (Mathf.Abs(normal.x) >= Mathf.Abs(normal.z))
                return new Vector4(0f, 0f, 1f, -Mathf.Sign(normal.x));
            return new Vector4(1f, 0f, 0f, Mathf.Sign(normal.z));
        }

        private static void AppendQuad(List<Vector3> vertices, List<Vector3> normals, List<Color32> colors,
            List<int> indices, Vector3 p0, Vector3 p1, Vector3 p2, Vector3 p3, Vector3 normal, Color32 color)
        {
            var first = vertices.Count;
            vertices.Add(p0); vertices.Add(p1); vertices.Add(p2); vertices.Add(p3);
            normals.Add(normal); normals.Add(normal); normals.Add(normal); normals.Add(normal);
            colors.Add(color); colors.Add(color); colors.Add(color); colors.Add(color);
            indices.Add(first); indices.Add(first + 1); indices.Add(first + 2);
            indices.Add(first + 2); indices.Add(first + 1); indices.Add(first + 3);
        }

        public static Color32 TerrainColor(byte biome, byte height, byte moisture, int globalIndex, uint seed)
        {
            var baseColor = BiomeColors[Mathf.Min(biome, (byte)(BiomeColors.Length - 1))];
            var hash = unchecked(((uint)globalIndex + 1u ^ seed) * 0x45d9f3bu);
            var variation = 0.92f + (hash & 255u) / 255f * 0.14f;
            var result = new Color(baseColor.r / 255f * variation, baseColor.g / 255f * variation,
                baseColor.b / 255f * variation, 1f);
            if (biome == 2 && height >= 83) result = new Color(0.72f, 0.73f, 0.69f, 1f);
            else if (biome == 2 && height > 68) result *= 1.13f;
            if (biome == 1 || biome == 7 || biome == 10)
                result.g *= 0.90f + moisture / 255f * 0.16f;
            if (biome == 3) result = new Color(0.10f, 0.31f, 0.37f, 1f);
            return result;
        }

        private static float WorldCoordinate(int coordinate, int count, int size)
        {
            return coordinate / (float)(count - 1) * size - size * 0.5f;
        }

        private static bool HasLayerLength(byte[] layer, TerrainChunkData chunk)
        {
            return layer != null && layer.Length == chunk.SampleCount;
        }
    }
}
