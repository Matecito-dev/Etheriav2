using System;
using System.Globalization;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Reads the authenticated, server-filtered public entities for the visible world rectangle.</summary>
    public static class WorldMapViewportApi
    {
        public static void Load(EtheriaApiClient api, string worldId, string cityId, RectBounds bounds,
            float zoom, Action<WorldMapViewportDto, string> completed)
        {
            if (api == null)
            {
                completed?.Invoke(null, "No está configurado EtheriaApiClient.");
                return;
            }
            if (string.IsNullOrWhiteSpace(worldId) || string.IsNullOrWhiteSpace(cityId))
            {
                completed?.Invoke(null, "Falta el mundo o la ciudad activa para consultar el mapa.");
                return;
            }

            var path = "/city/world-map/viewport?worldId=" + Uri.EscapeDataString(worldId) +
                       "&cityId=" + Uri.EscapeDataString(cityId) +
                       "&minX=" + Format(bounds.MinX) + "&minY=" + Format(bounds.MinY) +
                       "&maxX=" + Format(bounds.MaxX) + "&maxY=" + Format(bounds.MaxY) +
                       "&zoom=" + Format(Math.Max(0f, Math.Min(4f, zoom))) +
                       "&density=adaptive";
            api.Get(path, response =>
            {
                if (response == null || !response.IsSuccess)
                {
                    completed?.Invoke(null, DescribeError(response));
                    return;
                }

                WorldMapViewportDto viewport;
                try { viewport = UnityEngine.JsonUtility.FromJson<WorldMapViewportDto>(response.Body); }
                catch (Exception exception)
                {
                    UnityEngine.Debug.LogException(exception);
                    completed?.Invoke(null, "No se pudieron mostrar las ciudades y marchas. Volvé a intentarlo.");
                    return;
                }
                if (viewport == null || viewport.worldId != worldId || viewport.map == null)
                {
                    completed?.Invoke(null, "Las entidades de este mundo no están disponibles en este momento.");
                    return;
                }
                completed?.Invoke(viewport, "");
            });
        }

        private static string Format(float value) => value.ToString("0.###", CultureInfo.InvariantCulture);

        private static string DescribeError(ApiResponse response)
        {
            return "No se pudieron cargar las entidades del mapa. Volvé a intentarlo.";
        }

        [Serializable] private sealed class WorldMapApiError { public string error; public string code; }
    }

    [Serializable]
    public struct RectBounds
    {
        public float MinX, MinY, MaxX, MaxY;
        public RectBounds(float minX, float minY, float maxX, float maxY)
        {
            MinX = minX; MinY = minY; MaxX = maxX; MaxY = maxY;
        }
    }
}
