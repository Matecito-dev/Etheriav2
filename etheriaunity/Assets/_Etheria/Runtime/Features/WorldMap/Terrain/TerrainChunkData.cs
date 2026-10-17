namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    /// <summary>
    /// One immutable-by-convention EWC1 sample window. The five byte layers use
    /// row-major sample indexing and remain in the server's global terrain grid.
    /// </summary>
    public sealed class TerrainChunkData
    {
        public int ChunkX { get; internal set; }
        public int ChunkY { get; internal set; }
        public int GlobalColumns { get; internal set; }
        public int GlobalRows { get; internal set; }
        public int WorldWidth { get; internal set; }
        public int WorldHeight { get; internal set; }
        public uint Seed { get; internal set; }
        public int OriginColumn { get; internal set; }
        public int OriginRow { get; internal set; }
        public int LocalChunkColumn { get; internal set; }
        public int LocalChunkRow { get; internal set; }
        public int SampleColumns { get; internal set; }
        public int SampleRows { get; internal set; }
        public int LodStep { get; internal set; }
        public int ChunkCells { get; internal set; }
        public string TerrainVersion { get; internal set; }
        public byte[] BiomeCodes { get; internal set; }
        public byte[] Heights { get; internal set; }
        public byte[] RiverFlow { get; internal set; }
        public byte[] LakeMask { get; internal set; }
        public byte[] Moisture { get; internal set; }
        public int[] SampleColumnCoordinates { get; internal set; }
        public int[] SampleRowCoordinates { get; internal set; }

        public int SampleCount => SampleColumns * SampleRows;

        public int SampleIndex(int column, int row)
        {
            if (column < 0 || column >= SampleColumns || row < 0 || row >= SampleRows)
                throw new System.ArgumentOutOfRangeException("Sample coordinates are outside this EWC1 chunk.");
            return row * SampleColumns + column;
        }
    }
}
