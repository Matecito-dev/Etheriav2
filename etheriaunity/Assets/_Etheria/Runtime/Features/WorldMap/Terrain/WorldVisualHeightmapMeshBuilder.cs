using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    /// <summary>Builds the visual-only 16-bit height layer over unchanged EWC1 strategy data.</summary>
    public static class WorldVisualHeightmapMeshBuilder
    {
        public const float HeightScale = 3060f;

        public static Mesh Build(TerrainChunkData strategy, WorldVisualHeightmapChunkData visual)
        {
            if (strategy == null || visual == null || visual.Heights == null || visual.SampleX == null || visual.SampleY == null) return null;
            var startX = ArrayIndexOf(visual.SampleX, visual.CoreStartX);
            var endX = ArrayIndexOf(visual.SampleX, visual.CoreEndX);
            var startY = ArrayIndexOf(visual.SampleY, visual.CoreStartY);
            var endY = ArrayIndexOf(visual.SampleY, visual.CoreEndY);
            if (startX < 0 || endX <= startX || startY < 0 || endY <= startY) return null;

            var columns = endX - startX + 1;
            var rows = endY - startY + 1;
            var vertices = new List<Vector3>(columns * rows);
            var normals = new List<Vector3>(columns * rows);
            var colors = new List<Color32>(columns * rows);
            var uvs = new List<Vector2>(columns * rows);
            var tangents = new List<Vector4>(columns * rows);
            var triangles = new List<int>[Ewc1TerrainMeshBuilder.GroundMaterialCount];
            for (var i = 0; i < triangles.Length; i++) triangles[i] = new List<int>();

            for (var y = startY; y <= endY; y++)
            for (var x = startX; x <= endX; x++)
            {
                var globalX = visual.SampleX[x];
                var globalY = visual.SampleY[y];
                var worldX = WorldCoordinate(globalX, visual.GlobalColumns, visual.WorldWidth);
                var worldZ = WorldCoordinate(globalY, visual.GlobalRows, visual.WorldHeight);
                var xBefore = Mathf.Max(0, x - 1);
                var xAfter = Mathf.Min(visual.SampleColumns - 1, x + 1);
                var yBefore = Mathf.Max(0, y - 1);
                var yAfter = Mathf.Min(visual.SampleRows - 1, y + 1);
                var deltaX = Mathf.Max(0.001f, WorldCoordinate(visual.SampleX[xAfter], visual.GlobalColumns, visual.WorldWidth) -
                                             WorldCoordinate(visual.SampleX[xBefore], visual.GlobalColumns, visual.WorldWidth));
                var deltaZ = Mathf.Max(0.001f, WorldCoordinate(visual.SampleY[yAfter], visual.GlobalRows, visual.WorldHeight) -
                                             WorldCoordinate(visual.SampleY[yBefore], visual.GlobalRows, visual.WorldHeight));
                var left = Height(visual, xBefore, y);
                var right = Height(visual, xAfter, y);
                var north = Height(visual, x, yBefore);
                var south = Height(visual, x, yAfter);
                var normal = new Vector3(-(right - left) / deltaX, 1f, -(south - north) / deltaZ).normalized;
                var height = Height(visual, x, y);
                var strategic = SampleStrategy(strategy, worldX, worldZ);
                var color = Ewc1TerrainMeshBuilder.TerrainColor(strategic.biome, strategic.height, strategic.moisture,
                    globalY * visual.GlobalColumns + globalX, strategy.Seed);
                vertices.Add(new Vector3(worldX, height, worldZ));
                normals.Add(normal);
                colors.Add(color);
                uvs.Add(new Vector2(worldX, worldZ));
                tangents.Add(new Vector4(1f, 0f, 0f, -1f));
            }

            for (var y = 0; y < rows - 1; y++)
            for (var x = 0; x < columns - 1; x++)
            {
                var globalX = visual.SampleX[startX + x];
                var globalY = visual.SampleY[startY + y];
                var worldX = WorldCoordinate(globalX, visual.GlobalColumns, visual.WorldWidth);
                var worldZ = WorldCoordinate(globalY, visual.GlobalRows, visual.WorldHeight);
                var strategic = SampleStrategy(strategy, worldX, worldZ);
                var a = y * columns + x;
                var b = (y + 1) * columns + x;
                var c = y * columns + x + 1;
                var d = (y + 1) * columns + x + 1;
                var averageNormalY = (normals[a].y + normals[b].y + normals[c].y + normals[d].y) * 0.25f;
                var target = triangles[Ewc1TerrainMeshBuilder.SurfaceMaterialForVisual(strategic.biome,
                    strategic.height / 255f, averageNormalY, strategic.moisture, strategic.river, strategic.lake)];
                target.Add(a); target.Add(b); target.Add(c);
                target.Add(c); target.Add(b); target.Add(d);
            }

            var mesh = new Mesh { name = "EWH1 smooth visual terrain", subMeshCount = triangles.Length };
            if (vertices.Count > 65535) mesh.indexFormat = IndexFormat.UInt32;
            mesh.SetVertices(vertices);
            mesh.SetNormals(normals);
            mesh.SetColors(colors);
            mesh.SetUVs(0, uvs);
            mesh.SetTangents(tangents);
            for (var i = 0; i < triangles.Length; i++) mesh.SetTriangles(triangles[i], i, false);
            mesh.RecalculateBounds();
            return mesh;
        }

        public static bool TrySample(WorldVisualHeightmapChunkData visual, float worldX, float worldZ, out float height)
        {
            height = 0f;
            if (visual == null || visual.Heights == null || visual.SampleX == null || visual.SampleY == null) return false;
            var x = (worldX + visual.WorldWidth * 0.5f) / visual.WorldWidth * (visual.GlobalColumns - 1);
            var y = (worldZ + visual.WorldHeight * 0.5f) / visual.WorldHeight * (visual.GlobalRows - 1);
            if (x < visual.CoreStartX || x > visual.CoreEndX || y < visual.CoreStartY || y > visual.CoreEndY) return false;
            var ix = Closest(visual.SampleX, x);
            var iy = Closest(visual.SampleY, y);
            height = Height(visual, ix, iy);
            return true;
        }

        private static (byte biome, byte height, byte moisture, byte river, byte lake) SampleStrategy(TerrainChunkData data, float worldX, float worldZ)
        {
            var cellX = Mathf.RoundToInt((worldX + data.WorldWidth * 0.5f) / data.WorldWidth * (data.GlobalColumns - 1));
            var cellY = Mathf.RoundToInt((worldZ + data.WorldHeight * 0.5f) / data.WorldHeight * (data.GlobalRows - 1));
            var x = Closest(data.SampleColumnCoordinates, cellX);
            var y = Closest(data.SampleRowCoordinates, cellY);
            var i = data.SampleIndex(x, y);
            return (data.BiomeCodes[i], data.Heights[i], data.Moisture[i], data.RiverFlow[i], data.LakeMask[i]);
        }

        private static float Height(WorldVisualHeightmapChunkData data, int x, int y) =>
            data.Heights[data.SampleIndex(x, y)] / 65535f * HeightScale;

        private static float WorldCoordinate(int coordinate, int count, int size) =>
            coordinate / (float)(count - 1) * size - size * 0.5f;

        private static int ArrayIndexOf(int[] values, int value) => values != null ? System.Array.BinarySearch(values, value) : -1;

        private static int Closest(int[] coordinates, float value)
        {
            if (coordinates == null || coordinates.Length == 0) return 0;
            var index = System.Array.BinarySearch(coordinates, Mathf.RoundToInt(value));
            if (index >= 0) return index;
            index = ~index;
            if (index <= 0) return 0;
            if (index >= coordinates.Length) return coordinates.Length - 1;
            return Mathf.Abs(value - coordinates[index - 1]) <= Mathf.Abs(coordinates[index] - value) ? index - 1 : index;
        }
    }
}
