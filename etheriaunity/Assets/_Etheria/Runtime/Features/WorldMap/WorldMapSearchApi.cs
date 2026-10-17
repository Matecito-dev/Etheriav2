using System;
using System.Globalization;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap
{
    [Serializable] public sealed class WorldMapSearchResponseDto
    {
        public string worldId;
        public WorldMapSearchResultDto[] results;
    }

    [Serializable] public sealed class WorldMapSearchResultDto
    {
        public string kind;
        public string id;
        public string name;
        public float x;
        public float y;
        public string race;
        public long power;
        public string tag;
        public string type;
        public WorldMapSearchAllianceDto alliance;
    }

    [Serializable] public sealed class WorldMapSearchAllianceDto
    {
        public string id;
        public string name;
        public string tag;
    }

    [Serializable] public sealed class WorldMapFavoritesResponseDto
    {
        public string worldId;
        public WorldMapFavoriteDto[] favorites;
    }

    [Serializable] public sealed class WorldMapFavoriteWriteResponseDto
    {
        public WorldMapFavoriteDto favorite;
    }

    [Serializable] public sealed class WorldMapFavoriteDto
    {
        public string id;
        public string kind;
        public string key;
        public string targetId;
        public float x;
        public float y;
        public string label;
        public string createdAt;
    }

    [Serializable] public sealed class WorldMapFavoriteTargetRequestDto
    {
        public string worldId;
        public string kind;
        public string targetId;
        public string label;
    }

    [Serializable] public sealed class WorldMapFavoriteCoordinateRequestDto
    {
        public string worldId;
        public string kind;
        public float x;
        public float y;
        public string label;
    }

    /// <summary>Contracts for the existing authenticated /world/map search and favorite endpoints.</summary>
    public static class WorldMapSearchApi
    {
        public static string BuildSearchPath(string worldId, string query, string kind)
        {
            var safeKind = string.IsNullOrWhiteSpace(kind) ? "all" : kind.Trim().ToLowerInvariant();
            return "/world/map/search?worldId=" + Uri.EscapeDataString(worldId ?? "") +
                "&q=" + Uri.EscapeDataString((query ?? "").Trim()) + "&kind=" + Uri.EscapeDataString(safeKind);
        }

        public static string BuildFavoritesPath(string worldId) =>
            "/world/map/favorites?worldId=" + Uri.EscapeDataString(worldId ?? "");

        public static string BuildDeleteFavoritePath(string worldId, string favoriteId) =>
            "/world/map/favorites/" + Uri.EscapeDataString(favoriteId ?? "") +
            "?worldId=" + Uri.EscapeDataString(worldId ?? "");

        public static string FormatCoordinate(float value) =>
            value.ToString("0.###", CultureInfo.InvariantCulture);

        public static void Search(EtheriaApiClient api, string worldId, string query, string kind,
            Action<WorldMapSearchResponseDto, string> completed)
        {
            if (api == null) { completed?.Invoke(null, "No se pudo realizar la búsqueda. Volvé a intentarlo."); return; }
            api.Get(BuildSearchPath(worldId, query, kind), response =>
            {
                if (!response.IsSuccess) { completed?.Invoke(null, "No se pudo completar la búsqueda. Revisá tu conexión e intentá de nuevo."); return; }
                try { completed?.Invoke(JsonUtility.FromJson<WorldMapSearchResponseDto>(response.Body), null); }
                catch (Exception exception) { Debug.LogException(exception); completed?.Invoke(null, "No se pudo mostrar la búsqueda. Volvé a intentarlo."); }
            });
        }

        public static void LoadFavorites(EtheriaApiClient api, string worldId,
            Action<WorldMapFavoritesResponseDto, string> completed)
        {
            if (api == null) { completed?.Invoke(null, "No se pudo realizar la búsqueda. Volvé a intentarlo."); return; }
            api.Get(BuildFavoritesPath(worldId), response =>
            {
                if (!response.IsSuccess) { completed?.Invoke(null, "No se pudieron cargar tus ubicaciones guardadas. Volvé a intentarlo."); return; }
                try { completed?.Invoke(JsonUtility.FromJson<WorldMapFavoritesResponseDto>(response.Body), null); }
                catch (Exception exception) { Debug.LogException(exception); completed?.Invoke(null, "No se pudieron mostrar tus ubicaciones guardadas."); }
            });
        }

        public static void AddTargetFavorite(EtheriaApiClient api, string worldId, string kind, string targetId,
            string label, Action<WorldMapFavoriteDto, string> completed)
        {
            if (api == null) { completed?.Invoke(null, "No se pudo realizar la búsqueda. Volvé a intentarlo."); return; }
            var request = new WorldMapFavoriteTargetRequestDto
            {
                worldId = worldId, kind = kind, targetId = targetId, label = label ?? ""
            };
            api.PostJson("/world/map/favorites", JsonUtility.ToJson(request), response => CompleteFavorite(response, completed));
        }

        public static void AddCoordinateFavorite(EtheriaApiClient api, string worldId, float x, float y,
            string label, Action<WorldMapFavoriteDto, string> completed)
        {
            if (api == null) { completed?.Invoke(null, "No se pudo realizar la búsqueda. Volvé a intentarlo."); return; }
            var request = new WorldMapFavoriteCoordinateRequestDto
            {
                worldId = worldId, kind = "COORDINATE", x = x, y = y, label = label ?? ""
            };
            api.PostJson("/world/map/favorites", JsonUtility.ToJson(request), response => CompleteFavorite(response, completed));
        }

        public static void DeleteFavorite(EtheriaApiClient api, string worldId, string favoriteId, Action<string> completed)
        {
            if (api == null) { completed?.Invoke("No se pudo realizar la búsqueda. Volvé a intentarlo."); return; }
            api.Delete(BuildDeleteFavoritePath(worldId, favoriteId), response =>
                completed?.Invoke(response.IsSuccess ? null : "No se pudo quitar la ubicación guardada. Volvé a intentarlo."));
        }

        private static void CompleteFavorite(ApiResponse response, Action<WorldMapFavoriteDto, string> completed)
        {
            if (!response.IsSuccess) { completed?.Invoke(null, "No se pudo guardar la ubicación. Volvé a intentarlo."); return; }
            try
            {
                var body = JsonUtility.FromJson<WorldMapFavoriteWriteResponseDto>(response.Body);
                completed?.Invoke(body != null ? body.favorite : null, null);
            }
            catch (Exception exception) { Debug.LogException(exception); completed?.Invoke(null, "No se pudo guardar la ubicación. Volvé a intentarlo."); }
        }
    }
}
