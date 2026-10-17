using System.Collections.Generic;
using Etheria.Runtime.Models;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>
    /// Preserves world-anchored cluster coordinates received from the server.
    /// Client-side zoom buckets made aggregates slide across the map while panning.
    /// </summary>
    public static class WorldMapClusterPresentation
    {
        public sealed class Result
        {
            public readonly List<WorldMapClusterDto> Clusters = new List<WorldMapClusterDto>();
        }

        public static Result Build(WorldMapClusterDto[] sourceClusters)
        {
            var result = new Result();
            if (sourceClusters == null || sourceClusters.Length == 0) return result;
            foreach (var source in sourceClusters)
            {
                if (source == null) continue;
                result.Clusters.Add(new WorldMapClusterDto
                {
                    id = source.id,
                    posX = source.posX,
                    posY = source.posY,
                    cityCount = source.cityCount,
                    campCount = source.campCount,
                    totalPower = source.totalPower
                });
            }
            return result;
        }
    }
}
