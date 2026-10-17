using System;
using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Shared conversions between strategic API coordinates, EWC1 samples and Unity X/Z.</summary>
    public static class WorldMapCoordinateMapper
    {
        public static Vector3 StrategicToWorld(float x, float y, float height = 0f)
        {
            return new Vector3(x, height, y);
        }

        public static Vector2 WorldToStrategic(Vector3 position)
        {
            return new Vector2(position.x, position.z);
        }

        public static Vector2Int StrategicToCell(float x, float y, int columns, int rows, float width, float height)
        {
            if (columns < 2 || rows < 2 || width <= 0f || height <= 0f)
                throw new ArgumentOutOfRangeException("The world dimensions must describe a non-empty terrain grid.");
            var col = Mathf.Clamp(Mathf.FloorToInt((x + width * 0.5f) / width * (columns - 1)), 0, columns - 1);
            var row = Mathf.Clamp(Mathf.FloorToInt((y + height * 0.5f) / height * (rows - 1)), 0, rows - 1);
            return new Vector2Int(col, row);
        }

        public static Vector2 StrategicViewportZoom(float orthographicSize, float maxSize, float minSize)
        {
            var normalized = Mathf.InverseLerp(maxSize, minSize, orthographicSize);
            var zoom = Mathf.Lerp(0f, 4f, normalized);
            return new Vector2(zoom, normalized);
        }

        public static void GetVisibleChunkBounds(Rect viewport, int columns, int rows, int chunkCells,
            float width, float height, out int minChunkX, out int minChunkY, out int maxChunkX, out int maxChunkY)
        {
            var min = StrategicToCell(viewport.min, columns, rows, width, height);
            var max = StrategicToCell(viewport.max, columns, rows, width, height);
            var chunkCols = Mathf.CeilToInt((columns - 1f) / chunkCells);
            var chunkRows = Mathf.CeilToInt((rows - 1f) / chunkCells);
            minChunkX = Mathf.Clamp(min.x / chunkCells, 0, chunkCols - 1);
            minChunkY = Mathf.Clamp(min.y / chunkCells, 0, chunkRows - 1);
            maxChunkX = Mathf.Clamp(max.x / chunkCells, 0, chunkCols - 1);
            maxChunkY = Mathf.Clamp(max.y / chunkCells, 0, chunkRows - 1);
        }

        private static Vector2Int StrategicToCell(Vector2 point, int columns, int rows, float width, float height)
        {
            return StrategicToCell(point.x, point.y, columns, rows, width, height);
        }
    }
}
