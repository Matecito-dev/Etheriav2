using System;
using System.Globalization;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Reads the existing bounded, public static-layer endpoint without changing its contract.</summary>
    public static class WorldMapLayersApi
    {
        private const int MaxRegionWindowCells = 512 * 512;

        public static string BuildViewportPath(string worldId, RectBounds bounds, float zoom)
        {
            return "/world/layers/viewport?worldId=" + Uri.EscapeDataString(worldId ?? "") +
                   "&minX=" + Format(bounds.MinX) + "&minY=" + Format(bounds.MinY) +
                   "&maxX=" + Format(bounds.MaxX) + "&maxY=" + Format(bounds.MaxY) +
                   "&zoom=" + Format(Math.Max(0f, Math.Min(4f, zoom)));
        }

        public static void Load(EtheriaApiClient api, string worldId, RectBounds bounds, float zoom,
            Action<WorldMapLayersViewportDto, string> completed)
        {
            if (api == null)
            {
                completed?.Invoke(null, "No está configurado EtheriaApiClient.");
                return;
            }
            if (string.IsNullOrWhiteSpace(worldId) || !IsFinite(bounds.MinX) || !IsFinite(bounds.MinY) ||
                !IsFinite(bounds.MaxX) || !IsFinite(bounds.MaxY) || bounds.MaxX <= bounds.MinX || bounds.MaxY <= bounds.MinY)
            {
                completed?.Invoke(null, "El mundo o el rectángulo visible de las capas no es válido.");
                return;
            }

            api.Get(BuildViewportPath(worldId, bounds, zoom), response =>
            {
                if (response == null || !response.IsSuccess)
                {
                    completed?.Invoke(null, DescribeError(response));
                    return;
                }

                WorldMapLayersViewportDto layers;
                try { layers = UnityEngine.JsonUtility.FromJson<WorldMapLayersViewportDto>(response.Body); }
                catch (Exception exception)
                {
                    completed?.Invoke(null, "No se pudieron interpretar las capas del World Map: " + exception.Message);
                    return;
                }

                var validationError = Validate(layers, worldId);
                completed?.Invoke(validationError.Length == 0 ? layers : null, validationError);
            });
        }

        private static string Validate(WorldMapLayersViewportDto layers, string requestedWorldId)
        {
            if (layers == null || layers.worldId != requestedWorldId)
                return "Los detalles del terreno no están disponibles en este momento.";
            if (string.IsNullOrWhiteSpace(layers.terrainVersion))
                return "Las capas del mapa no incluyen su versión de terreno.";
            if (layers.trafficSegments != null)
            {
                if (layers.trafficSegments.Length > 10_000) return "Acercate para ver los caminos de esta zona.";
                foreach (var segment in layers.trafficSegments)
                    if (segment == null || !IsFinite(segment.x) || !IsFinite(segment.y) ||
                        !IsFinite(segment.tradeIntensity) || !IsFinite(segment.militaryIntensity) ||
                        segment.tradeIntensity < 0f || segment.tradeIntensity > 1f ||
                        segment.militaryIntensity < 0f || segment.militaryIntensity > 1f)
                        return "La capa de huellas contiene valores inválidos.";
            }

            var window = layers.regionMap;
            if (window == null) return "No se pudieron mostrar las regiones de esta zona.";
            if (window.cols == 0 && window.rows == 0 && string.IsNullOrEmpty(window.ids)) return "";
            if (window.cols < 1 || window.rows < 1 || window.globalCols < window.cols || window.globalRows < window.rows ||
                window.originCol < 0 || window.originRow < 0 || window.originCol + window.cols > window.globalCols ||
                window.originRow + window.rows > window.globalRows || (long)window.cols * window.rows > MaxRegionWindowCells)
                return "La ventana regional excede los límites válidos.";
            try
            {
                if (Convert.FromBase64String(window.ids ?? "").Length != window.cols * window.rows)
                    return "La ventana regional tiene un tamaño de datos inválido.";
            }
            catch (FormatException)
            {
                return "La ventana regional no contiene datos Base64 válidos.";
            }
            return "";
        }

        private static string Format(float value) => value.ToString("0.###", CultureInfo.InvariantCulture);
        private static bool IsFinite(float value) => !float.IsNaN(value) && !float.IsInfinity(value);

        private static string DescribeError(ApiResponse response)
        {
            return "No se pudieron cargar los detalles del mapa. Volvé a intentarlo.";
        }

        [Serializable] private sealed class LayerApiError { public string error; public string code; }
    }
}
