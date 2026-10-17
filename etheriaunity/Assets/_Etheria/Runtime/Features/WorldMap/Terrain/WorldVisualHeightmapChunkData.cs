using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    /// <summary>One streamed window of the visual-only 16-bit EWH1 surface.</summary>
    public sealed class WorldVisualHeightmapChunkData
    {
        public int ChunkX { get; internal set; }
        public int ChunkY { get; internal set; }
        public int GlobalColumns { get; internal set; }
        public int GlobalRows { get; internal set; }
        public int WorldWidth { get; internal set; }
        public int WorldHeight { get; internal set; }
        public int CoreStartX { get; internal set; }
        public int CoreStartY { get; internal set; }
        public int CoreEndX { get; internal set; }
        public int CoreEndY { get; internal set; }
        public int LodStep { get; internal set; }
        public int[] SampleX { get; internal set; }
        public int[] SampleY { get; internal set; }
        public ushort[] Heights { get; internal set; }

        public int SampleColumns => SampleX != null ? SampleX.Length : 0;
        public int SampleRows => SampleY != null ? SampleY.Length : 0;

        public int SampleIndex(int x, int y)
        {
            if (x < 0 || x >= SampleColumns || y < 0 || y >= SampleRows)
                throw new System.ArgumentOutOfRangeException("Heightmap sample lies outside its chunk.");
            return y * SampleColumns + x;
        }
    }
}
