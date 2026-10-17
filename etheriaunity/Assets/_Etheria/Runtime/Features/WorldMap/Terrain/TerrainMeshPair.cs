using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    public sealed class TerrainMeshPair
    {
        public Mesh Ground { get; internal set; }
        public Mesh Water { get; internal set; }
    }
}
