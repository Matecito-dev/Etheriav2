using System;
using System.Collections.Generic;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Searches the authenticated player's active world and manages saved map locations.</summary>
    public sealed class WorldMapSearchController : MonoBehaviour
    {
        private EtheriaApiClient _api;
        private VisualElement _root, _panel, _results, _favorites;
        private TextField _query;
        private DropdownField _kind;
        private Label _state;
        private Button _toggle, _close, _searchButton, _searchTab, _favoritesTab, _saveCenter;
        private string _worldId;
        private int _generation, _searchEpoch, _favoritesEpoch;
        private bool _bound, _showingFavorites;
        private Action<string, bool> _status;
        private Action<float, float> _focus;
        private Func<Vector2?> _visibleCenter;

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> status,
            Action<float, float> focus, Func<Vector2?> visibleCenter)
        {
            _api = api;
            _root = root;
            _status = status;
            _focus = focus;
            _visibleCenter = visibleCenter;
            _toggle = root?.Q<Button>("world-search-toggle");
            _panel = root?.Q<VisualElement>("world-map-search-panel");
            _close = root?.Q<Button>("world-search-close");
            _query = root?.Q<TextField>("world-search-query");
            _kind = root?.Q<DropdownField>("world-search-kind");
            _searchButton = root?.Q<Button>("world-search-submit");
            _searchTab = root?.Q<Button>("world-search-tab");
            _favoritesTab = root?.Q<Button>("world-favorites-tab");
            _saveCenter = root?.Q<Button>("world-save-center");
            _results = root?.Q<VisualElement>("world-search-results");
            _favorites = root?.Q<VisualElement>("world-favorites-results");
            _state = root?.Q<Label>("world-search-state");
            if (_panel == null || _toggle == null || _query == null || _results == null || _favorites == null)
            {
                Debug.LogWarning("World Map search UI is missing from AppShell.uxml.");
                return;
            }

            if (_kind != null)
            {
                _kind.choices = new List<string> { "Todo", "Ciudades", "Alianzas", "Puntos de interés", "Coordenadas" };
                _kind.SetValueWithoutNotify("Todo");
            }
            _panel.AddToClassList("hidden");
            if (_bound) return;
            _bound = true;
            _toggle.clicked += TogglePanel;
            if (_close != null) _close.clicked += () => _panel.AddToClassList("hidden");
            if (_searchButton != null) _searchButton.clicked += Search;
            if (_searchTab != null) _searchTab.clicked += ShowSearchTab;
            if (_favoritesTab != null) _favoritesTab.clicked += ShowFavoritesTab;
            if (_saveCenter != null) _saveCenter.clicked += SaveVisibleCenter;
            _query.RegisterCallback<KeyDownEvent>(OnQueryKeyDown);
        }

        public void Configure(string worldId)
        {
            var changed = !string.Equals(_worldId, worldId, StringComparison.Ordinal);
            if (changed)
            {
                _generation++;
                _searchEpoch++;
                _worldId = worldId;
                _showingFavorites = false;
                _results?.Clear();
                _favorites?.Clear();
                if (_state != null) _state.text = "Buscá ciudades, alianzas, puntos de interés o coordenadas.";
            }
            if (!string.IsNullOrWhiteSpace(_worldId)) RefreshFavorites();
        }

        public void HidePanel() => _panel?.AddToClassList("hidden");

        public void RefreshFavorites()
        {
            if (string.IsNullOrWhiteSpace(_worldId) || _favorites == null) return;
            var generation = _generation;
            var requestEpoch = ++_favoritesEpoch;
            WorldMapSearchApi.LoadFavorites(_api, _worldId, (response, error) =>
            {
                if (generation != _generation || requestEpoch != _favoritesEpoch || this == null) return;
                if (response == null)
                {
                    if (_showingFavorites) SetState("No se pudieron cargar tus ubicaciones guardadas.");
                    _status?.Invoke("No se pudieron cargar los favoritos del mapa: " + error, true);
                    return;
                }
                RenderFavorites(response.favorites ?? Array.Empty<WorldMapFavoriteDto>());
            });
        }

        private void TogglePanel()
        {
            if (_panel.ClassListContains("hidden"))
            {
                _panel.RemoveFromClassList("hidden");
                if (_showingFavorites) RefreshFavorites();
            }
            else _panel.AddToClassList("hidden");
        }

        private void ShowSearchTab()
        {
            _showingFavorites = false;
            _results.RemoveFromClassList("hidden");
            _favorites.AddToClassList("hidden");
            _searchTab?.AddToClassList("world-search-tab-selected");
            _favoritesTab?.RemoveFromClassList("world-search-tab-selected");
            SetState("Buscá por nombre o escribí X, Y para ir a una coordenada.");
        }

        private void ShowFavoritesTab()
        {
            _showingFavorites = true;
            _results.AddToClassList("hidden");
            _favorites.RemoveFromClassList("hidden");
            _searchTab?.RemoveFromClassList("world-search-tab-selected");
            _favoritesTab?.AddToClassList("world-search-tab-selected");
            SetState("Cargando ubicaciones guardadas…");
            RefreshFavorites();
        }

        private void OnQueryKeyDown(KeyDownEvent evt)
        {
            if (evt.keyCode != KeyCode.Return && evt.keyCode != KeyCode.KeypadEnter) return;
            Search();
            evt.StopPropagation();
        }

        private void Search()
        {
            if (string.IsNullOrWhiteSpace(_worldId)) { SetState("No hay un mundo activo."); return; }
            var query = (_query.value ?? "").Trim();
            if (query.Length < 2) { SetState("Escribí al menos 2 caracteres o una coordenada."); return; }
            ShowSearchTab();
            _results.Clear();
            SetState("Buscando en este mundo…");
            var generation = _generation;
            var epoch = ++_searchEpoch;
            WorldMapSearchApi.Search(_api, _worldId, query, SelectedKind(), (response, error) =>
            {
                if (generation != _generation || epoch != _searchEpoch || this == null) return;
                if (response == null)
                {
                    SetState("No se pudo completar la búsqueda.");
                    _status?.Invoke("Falló la búsqueda del World Map: " + error, true);
                    return;
                }
                var found = response.results ?? Array.Empty<WorldMapSearchResultDto>();
                foreach (var result in found) AddSearchRow(result);
                SetState(found.Length == 0 ? "No encontramos resultados en este mundo." : found.Length + " resultados · tocá uno para centrar el mapa.");
            });
        }

        private string SelectedKind()
        {
            var value = _kind != null ? _kind.value : "Todo";
            switch (value)
            {
                case "Ciudades": return "city";
                case "Alianzas": return "alliance";
                case "Puntos de interés": return "poi";
                case "Coordenadas": return "coordinate";
                default: return "all";
            }
        }

        private void AddSearchRow(WorldMapSearchResultDto result)
        {
            var row = new VisualElement();
            row.AddToClassList("world-location-row");
            var focus = new Button(() => Focus(result.x, result.y, result.name)) { text = "" };
            focus.AddToClassList("world-location-focus");
            var name = new Label(string.IsNullOrWhiteSpace(result.name) ? "Ubicación" : result.name);
            name.AddToClassList("world-location-name");
            var detail = new Label(Describe(result));
            detail.AddToClassList("world-location-detail");
            focus.Add(name);
            focus.Add(detail);
            row.Add(focus);
            if (CanFavorite(result))
            {
                var save = new Button(() => SaveResult(result)) { text = "☆" };
                save.AddToClassList("world-location-save");
                save.tooltip = "Guardar ubicación";
                row.Add(save);
            }
            _results.Add(row);
        }

        private void RenderFavorites(WorldMapFavoriteDto[] favorites)
        {
            _favorites.Clear();
            foreach (var favorite in favorites)
            {
                var row = new VisualElement();
                row.AddToClassList("world-location-row");
                var focus = new Button(() => Focus(favorite.x, favorite.y, favorite.label)) { text = "" };
                focus.AddToClassList("world-location-focus");
                var name = new Label(string.IsNullOrWhiteSpace(favorite.label) ? "Ubicación guardada" : favorite.label);
                name.AddToClassList("world-location-name");
                var detail = new Label(KindLabel(favorite.kind) + " · " + WorldMapSearchApi.FormatCoordinate(favorite.x) + ", " + WorldMapSearchApi.FormatCoordinate(favorite.y));
                detail.AddToClassList("world-location-detail");
                focus.Add(name);
                focus.Add(detail);
                var remove = new Button(() => RemoveFavorite(favorite)) { text = "×" };
                remove.AddToClassList("world-location-remove");
                remove.tooltip = "Quitar ubicación guardada";
                row.Add(focus);
                row.Add(remove);
                _favorites.Add(row);
            }
            if (favorites.Length == 0) SetState("Todavía no guardaste ubicaciones en este mundo.");
            else SetState(favorites.Length + " ubicaciones guardadas en este mundo.");
        }

        private void SaveResult(WorldMapSearchResultDto result)
        {
            var generation = _generation;
            var label = result.name ?? "";
            Action<WorldMapFavoriteDto, string> complete = (favorite, error) =>
            {
                if (generation != _generation || this == null) return;
                if (favorite == null) { SetState("No se pudo guardar la ubicación."); _status?.Invoke("No se pudo guardar el favorito: " + error, true); return; }
                SetState("Ubicación guardada.");
                RefreshFavorites();
            };
            if (string.Equals(result.kind, "city", StringComparison.OrdinalIgnoreCase))
                WorldMapSearchApi.AddTargetFavorite(_api, _worldId, "CITY", result.id, label, complete);
            else if (string.Equals(result.kind, "poi", StringComparison.OrdinalIgnoreCase))
                WorldMapSearchApi.AddTargetFavorite(_api, _worldId, "POI", result.id, label, complete);
            else WorldMapSearchApi.AddCoordinateFavorite(_api, _worldId, result.x, result.y, label, complete);
        }

        private void SaveVisibleCenter()
        {
            if (string.IsNullOrWhiteSpace(_worldId)) { SetState("No hay un mundo activo."); return; }
            var center = _visibleCenter != null ? _visibleCenter() : null;
            if (!center.HasValue) { SetState("El centro del mapa todavía no está disponible."); return; }
            var point = center.Value;
            var label = "Coordenada " + WorldMapSearchApi.FormatCoordinate(point.x) + ", " + WorldMapSearchApi.FormatCoordinate(point.y);
            var generation = _generation;
            WorldMapSearchApi.AddCoordinateFavorite(_api, _worldId, point.x, point.y, label, (favorite, error) =>
            {
                if (generation != _generation || this == null) return;
                if (favorite == null) { SetState("No se pudo guardar el centro del mapa."); _status?.Invoke("No se pudo guardar la coordenada: " + error, true); return; }
                SetState("Centro del mapa guardado.");
                RefreshFavorites();
            });
        }

        private void RemoveFavorite(WorldMapFavoriteDto favorite)
        {
            var generation = _generation;
            WorldMapSearchApi.DeleteFavorite(_api, _worldId, favorite.id, error =>
            {
                if (generation != _generation || this == null) return;
                if (!string.IsNullOrEmpty(error)) { SetState("No se pudo quitar la ubicación."); _status?.Invoke("No se pudo eliminar el favorito: " + error, true); return; }
                RefreshFavorites();
            });
        }

        private void Focus(float x, float y, string name)
        {
            _focus?.Invoke(x, y);
            _status?.Invoke("Mapa centrado · " + (string.IsNullOrWhiteSpace(name) ? "ubicación" : name) + " (" +
                WorldMapSearchApi.FormatCoordinate(x) + ", " + WorldMapSearchApi.FormatCoordinate(y) + ")", false);
        }

        private static bool CanFavorite(WorldMapSearchResultDto result) =>
            string.Equals(result.kind, "city", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(result.kind, "poi", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(result.kind, "coordinate", StringComparison.OrdinalIgnoreCase);

        private static string Describe(WorldMapSearchResultDto result)
        {
            var kind = KindLabel(result.kind);
            var coordinates = WorldMapSearchApi.FormatCoordinate(result.x) + ", " + WorldMapSearchApi.FormatCoordinate(result.y);
            if (result.alliance != null && !string.IsNullOrWhiteSpace(result.alliance.name))
                return kind + " · " + result.alliance.name + " · " + coordinates;
            if (!string.IsNullOrWhiteSpace(result.tag)) return kind + " · [" + result.tag + "] · " + coordinates;
            if (!string.IsNullOrWhiteSpace(result.type)) return kind + " · " + result.type + " · " + coordinates;
            return kind + " · " + coordinates;
        }

        private static string KindLabel(string kind)
        {
            switch ((kind ?? "").ToLowerInvariant())
            {
                case "city": return "Ciudad";
                case "alliance": return "Alianza";
                case "poi": return "Punto de interés";
                case "coordinate": return "Coordenada";
                default: return string.IsNullOrWhiteSpace(kind) ? "Ubicación" : kind;
            }
        }

        private void SetState(string message)
        {
            if (_state != null) _state.text = message ?? "";
        }
    }
}
