using System;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Connects the authored WorldMap scene to authenticated terrain and public viewport data.</summary>
    [DisallowMultipleComponent]
    public sealed class WorldMapSceneController : MonoBehaviour
    {
        [SerializeField] private Camera mapCamera;
        [SerializeField] private WorldMapCameraController cameraController;
        [SerializeField] private WorldTerrainApi terrainApi;
        [SerializeField] private WorldMapChunkStreamer chunkStreamer;
        [SerializeField] private WorldMapEntityRenderer entityRenderer;
        [SerializeField] private WorldMapLayersRenderer staticLayersRenderer;
        [SerializeField] private WorldMapWeatherController weatherController;
        [SerializeField, Min(0.1f)] private float entityRequestDebounceSeconds = 0.35f;
        [SerializeField, Min(0.1f)] private float layerRequestDebounceSeconds = 0.55f;
        [SerializeField, Min(15f)] private float trafficRefreshIntervalSeconds = 60f;

        private EtheriaApiClient _api;
        private string _worldId;
        private string _cityId;
        private Vector2 _home;
        private Action<string, bool> _status;
        private float _nextEntityRequestAt;
        private float _nextLayerRequestAt;
        private float _lastViewportChangeAt;
        private int _configureEpoch;
        private int _entityRequestEpoch;
        private int _layerRequestEpoch;
        private bool _manifestReady;
        private bool _entitiesNeedRefresh;
        private bool _layersNeedRefresh;
        private bool _layerRequestInFlight;
        private int _activeLayerRequestEpoch;
        private int _terrainRevisionMismatchCount;
        private bool _elevationRefreshPending;
        private float _elevationRefreshAt;
        private float _nextTrafficRefreshAt;
        private Vector2? _pendingStrategicFocus;

        public bool IsReady => _manifestReady;
        public WorldMapCameraController CameraController => cameraController;
        public event Action<WorldMapCampDto> CampSelected;
        public bool IsConfiguredFor(string worldId, string cityId) => _manifestReady && _worldId == worldId && _cityId == cityId;

        public void Configure(EtheriaApiClient api, string worldId, string cityId, float homeX, float homeY,
            Action<string, bool> status)
        {
            if (IsConfiguredFor(worldId, cityId)) return;
            _api = api;
            _worldId = worldId;
            _cityId = cityId;
            _home = new Vector2(homeX, homeY);
            _status = status;
            _configureEpoch++;
            _entityRequestEpoch++;
            _layerRequestEpoch++;
            _manifestReady = false;
            _entitiesNeedRefresh = false;
            _layersNeedRefresh = false;
            _layerRequestInFlight = false;
            if (terrainApi == null) terrainApi = GetComponent<WorldTerrainApi>();
            if (chunkStreamer == null) chunkStreamer = GetComponentInChildren<WorldMapChunkStreamer>(true);
            if (entityRenderer == null) entityRenderer = GetComponentInChildren<WorldMapEntityRenderer>(true);
            if (staticLayersRenderer == null) staticLayersRenderer = GetComponentInChildren<WorldMapLayersRenderer>(true);
            if (weatherController == null) weatherController = GetComponentInChildren<WorldMapWeatherController>(true);
            if (cameraController == null && mapCamera != null) cameraController = mapCamera.GetComponent<WorldMapCameraController>();
            if (mapCamera == null && cameraController != null) mapCamera = cameraController.ViewCamera;
            if (terrainApi == null || chunkStreamer == null || entityRenderer == null || staticLayersRenderer == null || cameraController == null || mapCamera == null)
            {
                Debug.LogError("World Map is missing one or more authored scene components.", this);
                _status?.Invoke("El mapa no está listo en este momento. Volvé a intentarlo.", true);
                return;
            }
            terrainApi.Configure(api);
            cameraController.ViewportChanged -= OnViewportChanged;
            cameraController.MapClicked -= OnMapClicked;
            chunkStreamer.TerrainUpdated -= OnTerrainUpdated;
            chunkStreamer.ManifestUpdated -= OnManifestUpdated;
            cameraController.ViewportChanged += OnViewportChanged;
            cameraController.MapClicked += OnMapClicked;
            chunkStreamer.TerrainUpdated += OnTerrainUpdated;
            chunkStreamer.ManifestUpdated += OnManifestUpdated;
            entityRenderer.Configure(mapCamera, chunkStreamer, cityId);
            staticLayersRenderer.Configure(mapCamera, chunkStreamer);
            staticLayersRenderer.Clear();

            _status?.Invoke("Cargando World Map…", false);
            var epoch = _configureEpoch;
            terrainApi.LoadManifest(worldId, (manifest, error) =>
            {
                if (epoch != _configureEpoch || this == null) return;
                if (manifest == null)
                {
                    _status?.Invoke("No se pudo cargar el terreno: " + error, true);
                    return;
                }
                cameraController.Configure(manifest, _home.x, _home.y);
                if (_pendingStrategicFocus.HasValue)
                {
                    var focus = _pendingStrategicFocus.Value;
                    cameraController.CenterOnStrategic(focus.x, focus.y);
                    _pendingStrategicFocus = null;
                }
                terrainApi.LoadVisualManifest(worldId, (visualManifest, visualError) =>
                {
                    if (epoch != _configureEpoch || this == null) return;
                    // A visual layer authored against an older strategic surface is
                    // ignored; EWC1 remains the compatible source of the fallback.
                    if (visualManifest != null && visualManifest.baseTerrainVersion != manifest.terrainVersion)
                        visualManifest = null;
                    chunkStreamer.Configure(terrainApi, manifest, mapCamera, _status, visualManifest);
                    weatherController?.Configure(api, worldId, manifest, cameraController, chunkStreamer,
                        mapCamera.GetComponentInChildren<Light>(true));
                    _manifestReady = true;
                    _entitiesNeedRefresh = true;
                    _layersNeedRefresh = true;
                    _lastViewportChangeAt = Time.unscaledTime - entityRequestDebounceSeconds;
                    if (cameraController.TryGetViewport(out var initialBounds))
                        chunkStreamer.SetViewport(initialBounds, WorldMapCoordinateMapper.StrategicViewportZoom(
                            mapCamera.orthographicSize, cameraController.MaxZoom, cameraController.MinZoom).x);
                    var visualLabel = visualManifest != null ? " · heightmap 16-bit r" + visualManifest.revision : " · relieve EWC1 suave";
                    _status?.Invoke("World Map cargado · " + manifest.cols + " × " + manifest.rows + " · EWC1 " + manifest.terrainVersion + visualLabel, false);
                });
            });
        }

        private void Update()
        {
            if (_elevationRefreshPending && Time.unscaledTime >= _elevationRefreshAt)
            {
                _elevationRefreshPending = false;
                entityRenderer?.RefreshElevations();
                staticLayersRenderer?.RefreshElevations();
            }
            if (!_manifestReady) return;
            if (Time.unscaledTime >= _nextTrafficRefreshAt)
            {
                _nextTrafficRefreshAt = Time.unscaledTime + Mathf.Max(15f, trafficRefreshIntervalSeconds);
                _layersNeedRefresh = true;
            }
            var settled = Time.unscaledTime - _lastViewportChangeAt >= entityRequestDebounceSeconds;
            if (_entitiesNeedRefresh && Time.unscaledTime >= _nextEntityRequestAt && settled)
                RequestEntities();
            if (_layersNeedRefresh && Time.unscaledTime >= _nextLayerRequestAt &&
                !_layerRequestInFlight && Time.unscaledTime - _lastViewportChangeAt >= layerRequestDebounceSeconds)
                RequestStaticLayers();
        }

        private void RequestEntities()
        {
            if (!cameraController.TryGetViewport(out var bounds)) return;
            _nextEntityRequestAt = Time.unscaledTime + 0.5f;
            _entitiesNeedRefresh = false;
            var zoom = WorldMapCoordinateMapper.StrategicViewportZoom(mapCamera.orthographicSize,
                cameraController.MaxZoom, cameraController.MinZoom).x;
            var requestEpoch = ++_entityRequestEpoch;
            WorldMapViewportApi.Load(_api, _worldId, _cityId, bounds, zoom, (snapshot, error) =>
            {
                if (requestEpoch != _entityRequestEpoch || this == null) return;
                if (snapshot == null)
                {
                    _status?.Invoke("No se pudieron cargar las entidades del mapa: " + error, true);
                    return;
                }
                var terrainManifest = chunkStreamer.Manifest;
                if (terrainManifest != null && snapshot.map != null &&
                    !string.IsNullOrWhiteSpace(snapshot.map.terrainVersion) &&
                    snapshot.map.terrainVersion != terrainManifest.terrainVersion)
                {
                    _terrainRevisionMismatchCount++;
                    _entitiesNeedRefresh = true;
                    var retryDelay = Mathf.Min(8f, 1.25f * Mathf.Pow(2f, Mathf.Min(3, _terrainRevisionMismatchCount - 1)));
                    _nextEntityRequestAt = Time.unscaledTime + retryDelay;
                    var message = _terrainRevisionMismatchCount < 4
                        ? "Actualizando el mapa para mostrar los últimos cambios…"
                        : "El mapa está tardando en sincronizarse. Las ciudades y marchas aparecerán en unos segundos.";
                    _status?.Invoke(message, _terrainRevisionMismatchCount >= 4);
                    chunkStreamer.RefreshManifestIfStale(snapshot.map.terrainVersion);
                    return;
                }
                _terrainRevisionMismatchCount = 0;
                entityRenderer.SetSnapshot(snapshot);
                weatherController?.SetAuthoritativeServerTime(snapshot.serverTime);
                var cityCount = snapshot.cities?.Length ?? 0;
                var campCount = snapshot.barbarianCamps?.Length ?? 0;
                var groupedCities = 0;
                var groupedCamps = 0;
                if (snapshot.clusters != null)
                    foreach (var cluster in snapshot.clusters)
                    {
                        if (cluster == null) continue;
                        groupedCities += cluster.cityCount;
                        groupedCamps += cluster.campCount;
                    }
                _status?.Invoke("World Map · " + (cityCount + groupedCities) + " ciudades · " +
                    (campCount + groupedCamps) + " campamentos (" + groupedCamps + " agrupados) · " +
                    (snapshot.movements?.Length ?? 0) + " marchas visibles", false);
            });
        }

        private void RequestStaticLayers()
        {
            if (!cameraController.TryGetViewport(out var bounds)) return;
            var zoom = WorldMapCoordinateMapper.StrategicViewportZoom(mapCamera.orthographicSize,
                cameraController.MaxZoom, cameraController.MinZoom).x;
            var requestEpoch = ++_layerRequestEpoch;
            _activeLayerRequestEpoch = requestEpoch;
            _layerRequestInFlight = true;
            var requestedTerrainVersion = chunkStreamer.Manifest != null ? chunkStreamer.Manifest.terrainVersion : "";
            _layersNeedRefresh = false;
            _nextLayerRequestAt = Time.unscaledTime + 0.75f;
            WorldMapLayersApi.Load(_api, _worldId, bounds, zoom, (layers, error) =>
            {
                if (_activeLayerRequestEpoch == requestEpoch) _layerRequestInFlight = false;
                if (requestEpoch != _layerRequestEpoch || this == null) return;
                if (layers == null)
                {
                    _status?.Invoke("No se pudieron cargar las capas del World Map: " + error, true);
                    _layersNeedRefresh = true;
                    _nextLayerRequestAt = Time.unscaledTime + 3f;
                    return;
                }
                var activeVersion = chunkStreamer.Manifest != null ? chunkStreamer.Manifest.terrainVersion : "";
                if (!string.IsNullOrWhiteSpace(activeVersion) && layers.terrainVersion != activeVersion)
                {
                    staticLayersRenderer.Clear();
                    _layersNeedRefresh = true;
                    _nextLayerRequestAt = Time.unscaledTime + 3f;
                    _status?.Invoke("Las capas y el terreno pertenecen a revisiones distintas. Sincronizando…", false);
                    chunkStreamer.RefreshManifestIfStale(layers.terrainVersion);
                    return;
                }
                if (requestedTerrainVersion != activeVersion) return;
                staticLayersRenderer.SetSnapshot(layers);
                _nextTrafficRefreshAt = Time.unscaledTime + Mathf.Max(15f, trafficRefreshIntervalSeconds);
            });
        }

        public void ZoomIn() => cameraController?.ZoomBy(1f);
        public void ZoomOut() => cameraController?.ZoomBy(-1f);
        public void CenterOnHome() => cameraController?.CenterOnHome(_home.x, _home.y);
        public void CenterOnStrategic(float x, float y)
        {
            if (!_manifestReady || cameraController == null)
            {
                _pendingStrategicFocus = new Vector2(x, y);
                return;
            }
            cameraController.CenterOnStrategic(x, y);
        }

        private void OnViewportChanged(RectBounds bounds, float zoom)
        {
            if (!_manifestReady) return;
            _lastViewportChangeAt = Time.unscaledTime;
            _entityRequestEpoch++;
            _layerRequestEpoch++;
            _entitiesNeedRefresh = true;
            _layersNeedRefresh = true;
            chunkStreamer.SetViewport(bounds, zoom);
        }

        private void OnMapClicked(Vector2 screenPosition)
        {
            if (entityRenderer != null && entityRenderer.TrySelect(screenPosition, out var detail, out var camp, out var cluster))
            {
                if (cluster != null)
                {
                    cameraController?.CenterOnStrategic(cluster.posX, cluster.posY);
                    cameraController?.ZoomBy(3f);
                    _status?.Invoke(detail + " · acercando para ver las entidades", false);
                    return;
                }
                _status?.Invoke(detail, false);
                if (camp != null) CampSelected?.Invoke(camp);
            }
            else if (staticLayersRenderer != null && staticLayersRenderer.TrySelect(screenPosition, out detail))
                _status?.Invoke(detail, false);
        }

        private void OnTerrainUpdated()
        {
            _elevationRefreshPending = true;
            _elevationRefreshAt = Time.unscaledTime + 0.35f;
        }

        private void OnManifestUpdated()
        {
            _terrainRevisionMismatchCount = 0;
            _entityRequestEpoch++;
            _layerRequestEpoch++;
            _entitiesNeedRefresh = true;
            _layersNeedRefresh = true;
            staticLayersRenderer?.Clear();
            _nextEntityRequestAt = Time.unscaledTime;
            _nextLayerRequestAt = Time.unscaledTime;
            _lastViewportChangeAt = Time.unscaledTime - entityRequestDebounceSeconds;
            if (terrainApi != null && !string.IsNullOrWhiteSpace(_worldId))
            {
                var epoch = _configureEpoch;
                terrainApi.LoadVisualManifest(_worldId, (visualManifest, error) =>
                {
                    if (epoch != _configureEpoch || this == null) return;
                    if (chunkStreamer != null && chunkStreamer.Manifest != null && visualManifest != null &&
                        visualManifest.baseTerrainVersion != chunkStreamer.Manifest.terrainVersion)
                        visualManifest = null;
                    chunkStreamer?.UpdateVisualManifest(visualManifest);
                });
            }
        }

        private void OnDestroy()
        {
            if (cameraController != null)
            {
                cameraController.ViewportChanged -= OnViewportChanged;
                cameraController.MapClicked -= OnMapClicked;
            }
            if (chunkStreamer != null) chunkStreamer.TerrainUpdated -= OnTerrainUpdated;
            if (chunkStreamer != null) chunkStreamer.ManifestUpdated -= OnManifestUpdated;
            _entityRequestEpoch++;
            _layerRequestEpoch++;
        }
    }
}
