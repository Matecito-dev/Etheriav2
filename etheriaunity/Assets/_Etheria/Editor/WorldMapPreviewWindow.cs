#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using Etheria.Runtime.Features.WorldMap;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Features.Village;
using Etheria.Runtime.Models;
using Etheria.Runtime.Session;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEditor.UIElements;
using UnityEngine;
using UnityEngine.Networking;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;
using UnityEngine.UIElements;

namespace Etheria.EditorTools
{
    /// <summary>
    /// Loads an authenticated EWC1 viewport into temporary scene objects so artists can
    /// inspect the exact active terrain and public city/camp placement without entering Play.
    /// Preview objects are never serialized into the game scene.
    /// </summary>
    public sealed class WorldMapPreviewWindow : EditorWindow
    {
        private const string ScenePath = "Assets/_Etheria/Scenes/WorldMap.unity";
        private const string PrefApiUrl = "Etheria.WorldMapPreview.ApiUrl";
        private const string LocalApiUrl = "http://127.0.0.1:4000";
        private const string ProductionApiUrl = "https://api.conquestofetheria.com";
        private const int MaxPreviewChunks = 64;
        private const int MaxConcurrentChunkRequests = 3;

        private readonly List<PendingRequest> _requests = new List<PendingRequest>();
        private readonly Queue<ChunkCoord> _chunkRequests = new Queue<ChunkCoord>();
        private readonly Dictionary<string, TerrainChunkData> _chunks = new Dictionary<string, TerrainChunkData>();
        private readonly Queue<TerrainChunkData> _meshBuildQueue = new Queue<TerrainChunkData>();

        private TextField _apiUrlField;
        private PopupField<string> _worldField;
        private PopupField<string> _cityField;
        private FloatField _centerXField;
        private FloatField _centerYField;
        private FloatField _radiusField;
        private DropdownField _lodField;
        private HelpBox _statusBox;
        private ProgressBar _progress;
        private Button _loadWorldsButton;
        private Button _previewButton;
        private Button _clearButton;

        private WorldsResponse _worldsResponse;
        private WorldDto[] _availableWorlds = Array.Empty<WorldDto>();
        private OwnedCityDto[] _availableCities = Array.Empty<OwnedCityDto>();
        private int _selectedWorldIndex = -1;
        private int _selectedCityIndex = -1;
        private int _cityRequestGeneration;
        private string _worldId;
        private string _cityId;
        private string _sessionCookie;
        private WorldTerrainManifestDto _manifest;
        private WorldMapViewportDto _viewport;
        private RectBounds _bounds;
        private Scene _worldMapScene;
        private Vector2 _center;
        private int _expectedChunks;
        private int _completedChunks;
        private int _activeChunkRequests;
        private int _failedChunks;
        private int _apiGeneration;
        private bool _loading;
        private bool _cityPositionReady;
        private bool _autoLoadAfterAccountSelection;
        private bool _viewportPending;
        private bool _meshBuildStarted;
        private bool _buildingMeshes;
        private string _viewportError;
        private string _lastNotice;

        [MenuItem("Etheria/World Map/Preview in Scene View", priority = 25)]
        public static void Open()
        {
            var window = GetWindow<WorldMapPreviewWindow>();
            window.titleContent = new GUIContent("World Map Preview");
            window.minSize = new Vector2(390f, 490f);
            window.Show();
        }

        [MenuItem("Etheria/World Map/Load my active world preview", priority = 24)]
        public static void LoadMyActiveWorldPreview()
        {
            // This command is specifically for the live world, so make the source explicit.
            // The general preview menu remains configurable for local development.
            // A domain reload can discard the static root reference while leaving
            // DontSave preview objects in the open scene. Remove every stale root
            // before loading, otherwise successive previews stack on top of each other.
            WorldMapPreviewScene.Clear();
            EditorPrefs.SetString(PrefApiUrl, ProductionApiUrl);
            var window = GetWindow<WorldMapPreviewWindow>();
            window.titleContent = new GUIContent("World Map Preview · VPS");
            window.minSize = new Vector2(390f, 490f);
            window.Show();
            if (window._apiUrlField != null)
                window._apiUrlField.SetValueWithoutNotify(ProductionApiUrl);
            window._autoLoadAfterAccountSelection = true;
            window.LoadWorlds();
        }

        public void CreateGUI()
        {
            rootVisualElement.Clear();
            rootVisualElement.style.paddingLeft = 12;
            rootVisualElement.style.paddingRight = 12;
            rootVisualElement.style.paddingTop = 10;
            rootVisualElement.style.paddingBottom = 12;

            rootVisualElement.Add(new Label("World Map · previsualización de datos activos")
            {
                style = { unityFontStyleAndWeight = FontStyle.Bold, fontSize = 14, marginBottom = 6 }
            });
            rootVisualElement.Add(new HelpBox(
                "Carga solo los chunks EWC1 del viewport elegido. El área azul fuera del rectángulo es terreno que esta vista previa no cargó; la Scene View del Editor es libre. En Play, el mapa completo se transmite por streaming y la cámara queda dentro de sus límites. La vista previa no altera ni guarda datos de partida.",
                HelpBoxMessageType.Info));

            var apiRow = new VisualElement();
            apiRow.style.flexDirection = FlexDirection.Row;
            _apiUrlField = new TextField("API") { value = DefaultApiUrl() };
            _apiUrlField.style.flexGrow = 1;
            apiRow.Add(_apiUrlField);
            var productionButton = new Button(() => _apiUrlField.value = ProductionApiUrl) { text = "VPS" };
            productionButton.style.marginTop = 18;
            apiRow.Add(productionButton);
            rootVisualElement.Add(apiRow);

            _worldField = new PopupField<string>("Mundo", new List<string> { "Cargar la cuenta primero" }, 0);
            rootVisualElement.Add(_worldField);
            _worldField.RegisterValueChangedCallback(_ => SelectWorld(_worldField.index));

            _cityField = new PopupField<string>("Ciudad propia (autorización)", new List<string> { "—" }, 0);
            rootVisualElement.Add(_cityField);
            _cityField.RegisterValueChangedCallback(_ => SelectCity(_cityField.index));

            var coordinateRow = new VisualElement { style = { flexDirection = FlexDirection.Row } };
            _centerXField = new FloatField("Centro X");
            _centerYField = new FloatField("Centro Y");
            _centerXField.style.flexGrow = 1;
            _centerYField.style.flexGrow = 1;
            _centerXField.SetValueWithoutNotify(0f);
            _centerYField.SetValueWithoutNotify(0f);
            _centerXField.RegisterValueChangedCallback(evt => _center.x = evt.newValue);
            _centerYField.RegisterValueChangedCallback(evt => _center.y = evt.newValue);
            coordinateRow.Add(_centerXField);
            coordinateRow.Add(_centerYField);
            rootVisualElement.Add(coordinateRow);

            var areaRow = new VisualElement { style = { flexDirection = FlexDirection.Row } };
            _radiusField = new FloatField("Radio del viewport (mundo)") { value = 10000f };
            _radiusField.style.flexGrow = 1;
            _lodField = new DropdownField("LOD terreno", new List<string> { "1 · detalle", "2 · medio", "4 · vista amplia" }, 2);
            _lodField.style.flexGrow = 1;
            areaRow.Add(_radiusField);
            areaRow.Add(_lodField);
            rootVisualElement.Add(areaRow);

            var buttonRow = new VisualElement { style = { flexDirection = FlexDirection.Row, marginTop = 6 } };
            _loadWorldsButton = new Button(LoadWorlds) { text = "Leer mundos de mi cuenta" };
            _loadWorldsButton.style.flexGrow = 1;
            _previewButton = new Button(LoadPreview) { text = "Cargar vista en Scene View" };
            _previewButton.style.flexGrow = 1;
            _clearButton = new Button(ClearPreview) { text = "Limpiar" };
            buttonRow.Add(_loadWorldsButton);
            buttonRow.Add(_previewButton);
            buttonRow.Add(_clearButton);
            rootVisualElement.Add(buttonRow);

            _progress = new ProgressBar { title = "Chunks", lowValue = 0, highValue = 1, value = 0 };
            _progress.style.marginTop = 8;
            rootVisualElement.Add(_progress);
            _statusBox = new HelpBox("Iniciá sesión en la app de Unity de esta PC y luego cargá los mundos.", HelpBoxMessageType.None);
            _statusBox.style.marginTop = 4;
            rootVisualElement.Add(_statusBox);

            rootVisualElement.Add(new HelpBox(
                "Los marcadores de ciudad incluyen jugadores y bots que devuelve el viewport. La API actual no etiqueta públicamente cada ciudad como bot o jugador; los campamentos sí vienen separados. Para recorrer otras zonas, cambiá el centro X/Y y volvé a cargar.",
                HelpBoxMessageType.Warning));

            RefreshButtons();
        }

        private void OnEnable()
        {
            EditorApplication.update += EditorUpdate;
        }

        private void OnDisable()
        {
            CancelRequests();
            EditorApplication.update -= EditorUpdate;
            EditorPrefs.SetString(PrefApiUrl, _apiUrlField != null ? _apiUrlField.value : DefaultApiUrl());
        }

        private static string DefaultApiUrl()
        {
            var saved = EditorPrefs.GetString(PrefApiUrl, "");
            if (!string.IsNullOrWhiteSpace(saved)) return saved;
            var environment = Environment.GetEnvironmentVariable("ETHERIA_API_URL");
            return string.IsNullOrWhiteSpace(environment) ? LocalApiUrl : environment.Trim().TrimEnd('/');
        }

        private void LoadWorlds()
        {
            WakeEditorUpdate();
            if (!PrepareSession()) return;
            SetStatus("Consultando los mundos y ciudades de tu cuenta…", HelpBoxMessageType.Info);
            _loadWorldsButton?.SetEnabled(false);
            SendGet("/auth/worlds", false, response =>
            {
                _loadWorldsButton?.SetEnabled(true);
                if (!response.Success)
                {
                    SetStatus(response.StatusCode == 401 ? "La sesión guardada no pertenece al VPS. Abrí EtheriaBoot, iniciá sesión con la API https://api.conquestofetheria.com y volvé a cargar esta vista." : response.ErrorText, response.StatusCode == 401 ? HelpBoxMessageType.Warning : HelpBoxMessageType.Error);
                    return;
                }

                try { _worldsResponse = JsonUtility.FromJson<WorldsResponse>(response.Text); }
                catch (Exception exception)
                {
                    SetStatus("No se pudo interpretar /auth/worlds: " + exception.Message, HelpBoxMessageType.Error);
                    return;
                }
                _availableWorlds = (_worldsResponse?.worlds ?? Array.Empty<WorldDto>())
                    .Where(item => item != null && !string.IsNullOrWhiteSpace(item.id)).ToArray();
                var labels = _availableWorlds
                    .Select(item => (string.IsNullOrWhiteSpace(item.name) ? item.slug : item.name) + " · " + item.id)
                    .ToList();
                if (labels.Count == 0)
                {
                    _autoLoadAfterAccountSelection = false;
                    _worldId = null;
                    _cityId = null;
                    _cityPositionReady = false;
                    SetPopupChoices(_worldField, new List<string> { "La cuenta no tiene mundos" }, 0);
                    SetPopupChoices(_cityField, new List<string> { "—" }, 0);
                    SetStatus("La API no devolvió mundos con ciudades para esta cuenta.", HelpBoxMessageType.Warning);
                    return;
                }
                SetPopupChoices(_worldField, labels, 0);
                SelectWorld(0);
                if (!_autoLoadAfterAccountSelection)
                    SetStatus("Cuenta cargada. Elegí mundo y ciudad para centrar la vista.", HelpBoxMessageType.Info);
            });
        }

        private void SelectWorld(int index)
        {
            var worlds = _availableWorlds;
            if (index < 0 || index >= worlds.Length || worlds[index] == null) return;
            _selectedWorldIndex = index;
            var world = worlds[index];
            _worldId = world.id;
            _availableCities = (world.cities ?? Array.Empty<OwnedCityDto>())
                .Where(city => city != null && !string.IsNullOrWhiteSpace(city.id)).ToArray();
            var labels = _availableCities
                .Select(city => (string.IsNullOrWhiteSpace(city.name) ? "Aldea" : city.name) + " · " + city.race + " · " + city.id)
                .ToList();
            if (labels.Count == 0)
            {
                _autoLoadAfterAccountSelection = false;
                _cityId = null;
                _cityPositionReady = false;
                _selectedCityIndex = -1;
                SetPopupChoices(_cityField, new List<string> { "Sin ciudad propia en este mundo" }, 0);
                RefreshButtons();
                return;
            }
            SetPopupChoices(_cityField, labels, 0);
            SelectCity(0);
        }

        private void SelectCity(int index)
        {
            var cities = _availableCities;
            if (index < 0 || index >= cities.Length || cities[index] == null) return;
            _selectedCityIndex = index;
            _cityId = cities[index].id;
            _cityPositionReady = false;
            RefreshButtons();
            if (!PrepareSession()) return;
            SetStatus("Leyendo la posición de la ciudad elegida…", HelpBoxMessageType.Info);

            var generation = ++_cityRequestGeneration;
            SendGet("/city/" + Uri.EscapeDataString(_cityId) + "/play-initial", false, response =>
            {
                if (generation != _cityRequestGeneration) return;
                if (!response.Success)
                {
                    SetStatus(response.ErrorText, HelpBoxMessageType.Error);
                    if (_autoLoadAfterAccountSelection)
                    {
                        _autoLoadAfterAccountSelection = false;
                        SetStatus(response.ErrorText, HelpBoxMessageType.Error);
                    }
                    return;
                }
                CitySnapshotResponse snapshot;
                try { snapshot = JsonUtility.FromJson<CitySnapshotResponse>(response.Text); }
                catch (Exception exception)
                {
                    SetStatus("No se pudo leer la posición de la ciudad: " + exception.Message, HelpBoxMessageType.Error);
                    if (_autoLoadAfterAccountSelection)
                    {
                        _autoLoadAfterAccountSelection = false;
                    }
                    return;
                }
                if (snapshot?.city == null)
                {
                    SetStatus("La API no devolvió la ciudad elegida.", HelpBoxMessageType.Error);
                    if (_autoLoadAfterAccountSelection)
                    {
                        _autoLoadAfterAccountSelection = false;
                        SetStatus("La API no devolvió la ciudad elegida.", HelpBoxMessageType.Error);
                    }
                    return;
                }
                _center = new Vector2(snapshot.city.posX, snapshot.city.posY);
                _cityPositionReady = true;
                _centerXField?.SetValueWithoutNotify(_center.x);
                _centerYField?.SetValueWithoutNotify(_center.y);
                Repaint();
                if (_autoLoadAfterAccountSelection)
                {
                    _autoLoadAfterAccountSelection = false;
                    LoadPreview();
                }
            });
        }

        private bool PrepareSession()
        {
            var baseUrl = ApiBaseUrl();
            if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var uri) ||
                (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
            {
                SetStatus("La URL de API debe ser HTTP o HTTPS válida.", HelpBoxMessageType.Error);
                return false;
            }
            try { _sessionCookie = EtheriaSessionStore.LoadCookie(); }
            catch (Exception exception)
            {
                SetStatus("No se pudo leer la sesión protegida de esta PC: " + exception.Message, HelpBoxMessageType.Error);
                return false;
            }
            if (string.IsNullOrWhiteSpace(_sessionCookie))
            {
                SetStatus("No hay sesión guardada en este Editor. Iniciá sesión en EtheriaBoot usando la misma API que el preview y volvé a esta herramienta.", HelpBoxMessageType.Warning);
                return false;
            }
            return true;
        }

        private string ApiBaseUrl() => (_apiUrlField != null ? _apiUrlField.value : DefaultApiUrl()).Trim().TrimEnd('/');

        private void LoadPreview()
        {
            WakeEditorUpdate();
            if (string.IsNullOrWhiteSpace(_worldId) || string.IsNullOrWhiteSpace(_cityId) || !_cityPositionReady)
            {
                SetStatus("Cargá tu cuenta y esperá a que se lea la posición de una ciudad propia.", HelpBoxMessageType.Warning);
                return;
            }
            if (!PrepareSession()) return;

            CancelRequests();
            _apiGeneration++;
            WorldMapPreviewScene.Clear();
            _loading = true;
            _meshBuildStarted = false;
            _buildingMeshes = false;
            _manifest = null;
            _viewport = null;
            _viewportError = null;
            _chunks.Clear();
            _chunkRequests.Clear();
            _meshBuildQueue.Clear();
            _completedChunks = _expectedChunks = _failedChunks = _activeChunkRequests = 0;
            _viewportPending = true;
            _previewButton?.SetEnabled(false);
            _progress.value = 0;
            _progress.title = "Leyendo manifiesto EWC1";
            SetStatus("Cargando el manifiesto del terreno y el viewport estratégico…", HelpBoxMessageType.Info);
            _worldMapScene = EnsureWorldMapScene();
            if (!_worldMapScene.IsValid() || !_worldMapScene.isLoaded)
            {
                FinishWithError("No se pudo abrir WorldMap.unity.");
                return;
            }

            var generation = _apiGeneration;
            SendGet("/world/terrain/manifest?worldId=" + Uri.EscapeDataString(_worldId), false, response =>
            {
                if (generation != _apiGeneration) return;
                if (!response.Success)
                {
                    _viewportPending = false;
                    FinishWithError(response.ErrorText);
                    return;
                }
                try { _manifest = JsonUtility.FromJson<WorldTerrainManifestDto>(response.Text); }
                catch (Exception exception)
                {
                    _viewportPending = false;
                    FinishWithError("Manifiesto inválido: " + exception.Message);
                    return;
                }
                var manifestError = WorldTerrainApi.ValidateManifest(_manifest, _worldId);
                if (!string.IsNullOrEmpty(manifestError))
                {
                    _viewportPending = false;
                    FinishWithError(manifestError);
                    return;
                }

                ComputeBoundsAndChunkQueue();
                if (!_loading) return;
                RequestViewport(generation);
                _progress.highValue = Mathf.Max(1, _expectedChunks);
                _progress.value = 0;
                _progress.title = "Chunks EWC1 · 0 / " + _expectedChunks;
                SetStatus("Descargando terreno EWC1 y entidades del rectángulo seleccionado…", HelpBoxMessageType.Info);
            });
        }

        private void ComputeBoundsAndChunkQueue()
        {
            var radius = Mathf.Clamp(_radiusField != null ? _radiusField.value : 10000f, 500f, 40000f);
            var halfWidth = _manifest.width * 0.5f;
            var halfHeight = _manifest.height * 0.5f;
            _bounds = new RectBounds(
                Mathf.Clamp(_center.x - radius, -halfWidth, halfWidth),
                Mathf.Clamp(_center.y - radius, -halfHeight, halfHeight),
                Mathf.Clamp(_center.x + radius, -halfWidth, halfWidth),
                Mathf.Clamp(_center.y + radius, -halfHeight, halfHeight));
            var rectangle = new Rect(_bounds.MinX, _bounds.MinY, _bounds.MaxX - _bounds.MinX, _bounds.MaxY - _bounds.MinY);
            WorldMapCoordinateMapper.GetVisibleChunkBounds(rectangle, _manifest.cols, _manifest.rows,
                _manifest.chunkCells, _manifest.width, _manifest.height,
                out var minChunkX, out var minChunkY, out var maxChunkX, out var maxChunkY);

            var coordinates = new List<ChunkCoord>();
            for (var y = minChunkY; y <= maxChunkY; y++)
            for (var x = minChunkX; x <= maxChunkX; x++)
                coordinates.Add(new ChunkCoord(x, y, ChunkDistanceSquared(x, y)));
            coordinates.Sort((a, b) => a.DistanceSquared.CompareTo(b.DistanceSquared));
            if (coordinates.Count > MaxPreviewChunks)
            {
                FinishWithError("La selección requiere " + coordinates.Count + " chunks. Reducí el radio para cargar hasta " + MaxPreviewChunks + " en una vista.");
                return;
            }
            _expectedChunks = coordinates.Count;
            foreach (var coordinate in coordinates) _chunkRequests.Enqueue(coordinate);
        }

        private float ChunkDistanceSquared(int chunkX, int chunkY)
        {
            var chunkWorldWidth = _manifest.width * _manifest.chunkCells / Mathf.Max(1f, _manifest.cols - 1f);
            var chunkWorldHeight = _manifest.height * _manifest.chunkCells / Mathf.Max(1f, _manifest.rows - 1f);
            var x = -_manifest.width * 0.5f + (chunkX + 0.5f) * chunkWorldWidth;
            var y = -_manifest.height * 0.5f + (chunkY + 0.5f) * chunkWorldHeight;
            return (new Vector2(x, y) - _center).sqrMagnitude;
        }

        private void RequestViewport(int generation)
        {
            var zoom = 0.8f;
            var path = "/city/world-map/viewport?worldId=" + Uri.EscapeDataString(_worldId) +
                       "&cityId=" + Uri.EscapeDataString(_cityId) +
                       "&minX=" + Format(_bounds.MinX) + "&minY=" + Format(_bounds.MinY) +
                       "&maxX=" + Format(_bounds.MaxX) + "&maxY=" + Format(_bounds.MaxY) +
                       "&zoom=" + Format(zoom) + "&density=adaptive";
            SendGet(path, false, response =>
            {
                if (generation != _apiGeneration) return;
                _viewportPending = false;
                if (!response.Success)
                {
                    _viewportError = response.ErrorText;
                    TryStartMeshBuild();
                    return;
                }
                try { _viewport = JsonUtility.FromJson<WorldMapViewportDto>(response.Text); }
                catch (Exception exception) { _viewportError = "Viewport inválido: " + exception.Message; }
                if (_viewport == null || _viewport.worldId != _worldId)
                    _viewportError = "El viewport pertenece a otro mundo o está incompleto.";
                TryStartMeshBuild();
            });
        }

        private void SendGet(string path, bool binary, Action<ApiResult> completed)
        {
            WakeEditorUpdate();
            UnityWebRequest request = null;
            try
            {
                request = UnityWebRequest.Get(ApiBaseUrl() + path);
                request.timeout = 30;
                if (!string.IsNullOrWhiteSpace(_sessionCookie)) request.SetRequestHeader("Cookie", _sessionCookie);
                var item = new PendingRequest { Request = request, Completed = completed, Generation = _apiGeneration, Binary = binary };
                item.Operation = request.SendWebRequest();
                _requests.Add(item);
            }
            catch (Exception exception)
            {
                request?.Dispose();
                completed?.Invoke(new ApiResult { ErrorText = "No se pudo iniciar la solicitud: " + exception.Message });
            }
        }

        private void PumpChunkRequests()
        {
            while (_loading && _manifest != null && _activeChunkRequests < MaxConcurrentChunkRequests && _chunkRequests.Count > 0)
            {
                var coordinate = _chunkRequests.Dequeue();
                var lod = SelectedLod();
                if (_manifest.supportedLodSteps == null || Array.IndexOf(_manifest.supportedLodSteps, lod) < 0)
                    lod = _manifest.supportedLodSteps != null && _manifest.supportedLodSteps.Length > 0 ? _manifest.supportedLodSteps[_manifest.supportedLodSteps.Length - 1] : 4;
                var path = "/world/terrain/chunks/" + coordinate.X + "/" + coordinate.Y +
                           "?worldId=" + Uri.EscapeDataString(_worldId) + "&lod=" + lod +
                           "&version=" + Uri.EscapeDataString(_manifest.terrainVersion);
                var generation = _apiGeneration;
                _activeChunkRequests++;
                SendGet(path, true, response =>
                {
                    if (generation != _apiGeneration) return;
                    _activeChunkRequests = Mathf.Max(0, _activeChunkRequests - 1);
                    _completedChunks++;
                    if (!response.Success)
                    {
                        _failedChunks++;
                        _lastNotice = response.ErrorText;
                    }
                    else if (!Ewc1Decoder.TryDecode(response.Bytes, _manifest.terrainVersion, _manifest.chunkCells,
                                 out var data, out var error))
                    {
                        _failedChunks++;
                        _lastNotice = error;
                    }
                    else if (data == null || data.ChunkX != coordinate.X || data.ChunkY != coordinate.Y ||
                             data.LodStep != lod || data.GlobalColumns != _manifest.cols || data.GlobalRows != _manifest.rows ||
                             data.WorldWidth != _manifest.width || data.WorldHeight != _manifest.height || data.Seed != _manifest.seed)
                    {
                        _failedChunks++;
                        _lastNotice = "El chunk EWC1 no coincide con el manifiesto o la solicitud.";
                    }
                    else
                    {
                        _chunks[ChunkKey(coordinate.X, coordinate.Y)] = data;
                    }
                    UpdateProgress();
                    TryStartMeshBuild();
                });
            }
        }

        private void TryStartMeshBuild()
        {
            if (!_loading || _meshBuildStarted || _manifest == null || _viewportPending ||
                _chunkRequests.Count > 0 || _activeChunkRequests > 0 || _completedChunks < _expectedChunks)
                return;
            if (_chunks.Count == 0)
            {
                FinishWithError(string.IsNullOrWhiteSpace(_lastNotice) ? "No se pudo decodificar ningún chunk del terreno." : _lastNotice);
                return;
            }
            _meshBuildStarted = true;
            _buildingMeshes = true;
            var ordered = _chunks.Values.OrderBy(chunk => chunk.ChunkY).ThenBy(chunk => chunk.ChunkX);
            foreach (var chunk in ordered) _meshBuildQueue.Enqueue(chunk);
            WorldMapPreviewScene.Begin(_worldMapScene, _manifest, _chunks, _center, _radiusField.value);
            _progress.title = "Construyendo meshes en Scene View";
            SetStatus("Construyendo el terreno. Se integra un chunk por actualización del Editor…", HelpBoxMessageType.Info);
        }

        private void BuildOneChunk()
        {
            if (!_loading || !_buildingMeshes || _meshBuildQueue.Count == 0) return;
            var chunk = _meshBuildQueue.Dequeue();
            if (!WorldMapPreviewScene.AddTerrainChunk(chunk))
            {
                _failedChunks++;
                _lastNotice = "No se pudo generar la malla para el chunk " + chunk.ChunkX + "," + chunk.ChunkY + ".";
            }
            _progress.value = _expectedChunks - _meshBuildQueue.Count;
            _progress.title = "Mallas · " + (_expectedChunks - _meshBuildQueue.Count) + " / " + _expectedChunks;
            if (_meshBuildQueue.Count > 0) return;

            var cityCount = _viewport?.cities?.Length ?? 0;
            var campCount = _viewport?.barbarianCamps?.Length ?? 0;
            var clusterCount = _viewport?.clusters?.Length ?? 0;
            var groupedCities = _viewport?.clusters?.Sum(cluster => cluster != null ? cluster.cityCount : 0) ?? 0;
            var groupedCamps = _viewport?.clusters?.Sum(cluster => cluster != null ? cluster.campCount : 0) ?? 0;
            WorldMapPreviewScene.AddEntities(_viewport, _center, _manifest);
            var weatherSummary = WorldMapPreviewScene.AddWeatherPreview(_viewport, _center, _manifest, _radiusField.value);
            WorldMapPreviewScene.Focus(_center, _radiusField.value);
            _buildingMeshes = false;
            _loading = false;
            _previewButton?.SetEnabled(true);
            _clearButton?.SetEnabled(true);
            var summary = "Vista lista · " + _chunks.Count + " chunks · " + (cityCount + groupedCities) + " ciudades (incluye bots) · " +
                          (campCount + groupedCamps) + " campamentos, " + groupedCamps + " agrupados en " + clusterCount +
                          " sectores · " + weatherSummary + ".";
            if (_failedChunks > 0) summary += " " + _failedChunks + " cargas fallaron.";
            if (!string.IsNullOrWhiteSpace(_viewportError)) summary += " Entidades: " + _viewportError;
            else if (!string.IsNullOrWhiteSpace(_lastNotice)) summary += " " + _lastNotice;
            SetStatus(summary, _failedChunks > 0 || !string.IsNullOrWhiteSpace(_viewportError) ? HelpBoxMessageType.Warning : HelpBoxMessageType.Info);
            RefreshButtons();
        }

        private void UpdateProgress()
        {
            if (_progress == null) return;
            _progress.highValue = Mathf.Max(1, _expectedChunks);
            _progress.value = Mathf.Min(_completedChunks, _expectedChunks);
            _progress.title = "Chunks EWC1 · " + Mathf.Min(_completedChunks, _expectedChunks) + " / " + _expectedChunks +
                              (_failedChunks > 0 ? " · " + _failedChunks + " fallidos" : "");
        }

        private void EditorUpdate()
        {
            PollRequests();
            if (_loading) PumpChunkRequests();
            if (_loading && _viewport != null && _chunkRequests.Count == 0 && _activeChunkRequests == 0)
                TryStartMeshBuild();
            BuildOneChunk();
            if (_loading && _viewportPending == false && _manifest != null && _completedChunks >= _expectedChunks && !_meshBuildStarted)
                TryStartMeshBuild();
            RefreshButtons();
            if (_requests.Count == 0 && !_loading) EditorApplication.update -= EditorUpdate;
            Repaint();
        }

        private void WakeEditorUpdate()
        {
            EditorApplication.update -= EditorUpdate;
            EditorApplication.update += EditorUpdate;
        }

        private void PollRequests()
        {
            for (var index = _requests.Count - 1; index >= 0; index--)
            {
                var item = _requests[index];
                if (item?.Operation == null || !item.Operation.isDone) continue;
                _requests.RemoveAt(index);
                var request = item.Request;
                var result = new ApiResult
                {
                    StatusCode = request.responseCode,
                    Success = request.result == UnityWebRequest.Result.Success && request.responseCode >= 200 && request.responseCode < 300,
                    ErrorText = DescribeRequestError(item),
                    Text = item.Binary ? "" : request.downloadHandler?.text ?? "",
                    Bytes = request.downloadHandler?.data ?? Array.Empty<byte>()
                };
                request.Dispose();
                if (item.Generation == _apiGeneration) item.Completed?.Invoke(result);
            }
        }

        private static string DescribeRequestError(PendingRequest item)
        {
            if (item == null || item.Request == null) return "No se recibió respuesta de la API.";
            var request = item.Request;
            if (request.result == UnityWebRequest.Result.Success && request.responseCode >= 200 && request.responseCode < 300) return "";
            if (request.responseCode == 401) return "La API rechazó la sesión (HTTP 401). Iniciá sesión en EtheriaBoot de esta PC.";
            if (!string.IsNullOrWhiteSpace(request.downloadHandler?.text))
            {
                try
                {
                    var error = JsonUtility.FromJson<PreviewApiError>(request.downloadHandler.text);
                    if (!string.IsNullOrWhiteSpace(error?.error)) return error.error + (string.IsNullOrWhiteSpace(error.code) ? "" : " (" + error.code + ")");
                }
                catch { }
            }
            return !string.IsNullOrWhiteSpace(request.error) ? request.error : "HTTP " + request.responseCode + ".";
        }

        private void CancelRequests()
        {
            _apiGeneration++;
            foreach (var item in _requests)
            {
                if (item?.Request == null) continue;
                item.Request.Abort();
                item.Request.Dispose();
            }
            _requests.Clear();
            _chunkRequests.Clear();
            _meshBuildQueue.Clear();
            _activeChunkRequests = 0;
            _loading = false;
            _buildingMeshes = false;
        }

        private void FinishWithError(string message)
        {
            _loading = false;
            _buildingMeshes = false;
            _viewportPending = false;
            _previewButton?.SetEnabled(true);
            SetStatus(message, HelpBoxMessageType.Error);
            RefreshButtons();
        }

        private void SetStatus(string message, HelpBoxMessageType type)
        {
            if (_statusBox == null) return;
            _statusBox.text = message ?? "";
            _statusBox.messageType = type;
        }

        private void RefreshButtons()
        {
            if (_previewButton != null) _previewButton.SetEnabled(!_loading && _cityPositionReady &&
                !string.IsNullOrWhiteSpace(_worldId) && !string.IsNullOrWhiteSpace(_cityId));
            if (_clearButton != null) _clearButton.SetEnabled(!_loading && WorldMapPreviewScene.HasPreview);
        }

        private void ClearPreview()
        {
            WorldMapPreviewScene.Clear();
            SetStatus("Vista previa temporal eliminada. La escena y el mundo activo no se modificaron.", HelpBoxMessageType.Info);
            RefreshButtons();
        }

        private int SelectedLod()
        {
            if (_lodField == null) return 4;
            return _lodField.index == 0 ? 1 : _lodField.index == 1 ? 2 : 4;
        }

        private Scene EnsureWorldMapScene()
        {
            var scene = EditorSceneManager.GetSceneByPath(ScenePath);
            if (scene.IsValid() && scene.isLoaded) return scene;
            return EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Additive);
        }

        private static void SetPopupChoices(PopupField<string> popup, List<string> choices, int index)
        {
            if (popup == null) return;
            if (choices == null || choices.Count == 0) choices = new List<string> { "—" };
            popup.choices = choices;
            popup.SetValueWithoutNotify(choices[Mathf.Clamp(index, 0, choices.Count - 1)]);
        }

        private static string Format(float value) => value.ToString("0.###", CultureInfo.InvariantCulture);
        private static string ChunkKey(int x, int y) => x + ":" + y;

        private sealed class PendingRequest
        {
            public UnityWebRequest Request;
            public UnityWebRequestAsyncOperation Operation;
            public Action<ApiResult> Completed;
            public int Generation;
            public bool Binary;
        }

        private sealed class ApiResult
        {
            public bool Success;
            public long StatusCode;
            public string Text;
            public byte[] Bytes;
            public string ErrorText;
        }

        [Serializable] private sealed class CitySnapshotResponse { public CitySnapshotDto city; }
        [Serializable] private sealed class PreviewApiError { public string error; public string code; }

        private readonly struct ChunkCoord
        {
            public readonly int X, Y;
            public readonly float DistanceSquared;
            public ChunkCoord(int x, int y, float distanceSquared) { X = x; Y = y; DistanceSquared = distanceSquared; }
        }
    }

    /// <summary>Temporary geometry and labels drawn over the serialized WorldMap authoring scene.</summary>
    internal static class WorldMapPreviewScene
    {
        private const string PreviewRootName = "World Map Preview · temporary EWC1 data";
        private static readonly List<Mesh> GeneratedMeshes = new List<Mesh>();
        private static readonly List<Material> GeneratedMaterials = new List<Material>();
        private static readonly Dictionary<Color32, Material> MarkerMaterials = new Dictionary<Color32, Material>();
        private static readonly List<PreviewLabel> Labels = new List<PreviewLabel>();
        private static GameObject _root;
        private static Scene _scene;
        private static WorldTerrainManifestDto _manifest;
        private static Dictionary<string, TerrainChunkData> _chunks;
        private static Material[] _terrainMaterials;
        private static Material _waterMaterial;
        private static VillageBuildingCatalog _cityCatalog;
        private static GUIStyle _labelStyle;

        public static bool HasPreview => _root != null;

        public static void Begin(Scene scene, WorldTerrainManifestDto manifest,
            Dictionary<string, TerrainChunkData> chunks, Vector2 center, float radius)
        {
            Clear();
            _scene = scene;
            _manifest = manifest;
            _chunks = chunks;
            FindSceneMaterials();
            FindCityCatalog();
            _root = new GameObject(PreviewRootName)
            {
                hideFlags = HideFlags.DontSaveInEditor | HideFlags.DontSaveInBuild
            };
            SceneManager.MoveGameObjectToScene(_root, scene);
            SceneView.duringSceneGui -= DrawLabels;
            SceneView.duringSceneGui += DrawLabels;
            SceneView.RepaintAll();
        }

        public static bool AddTerrainChunk(TerrainChunkData data)
        {
            if (_root == null || data == null) return false;
            var pair = Ewc1TerrainMeshBuilder.Build(data);
            if (pair?.Ground == null) return false;
            AddMeshObject("Terrain " + data.ChunkX + "," + data.ChunkY + " · LOD " + data.LodStep,
                pair.Ground, _terrainMaterials, true);
            if (pair.Water != null && pair.Water.vertexCount > 0)
                AddMeshObject("Water " + data.ChunkX + "," + data.ChunkY, pair.Water,
                    _waterMaterial != null ? new[] { _waterMaterial } : _terrainMaterials, true);
            return true;
        }

        public static void AddEntities(WorldMapViewportDto viewport, Vector2 center, WorldTerrainManifestDto manifest)
        {
            if (_root == null || viewport == null) return;
            var cityPrefab = Resources.Load<GameObject>("WorldMapEntities/Buildings/CityMarker");
            var campPrefab = Resources.Load<GameObject>("WorldMapEntities/KayKitMedievalHex/tent");
            var campClusterPrefab = Resources.Load<GameObject>("WorldMapEntities/BarbarianCampCluster");
            var guardPrefab = Resources.Load<GameObject>("WorldMapEntities/KayKitAdventurers/Barbarian");
            var clusterPresentation = WorldMapClusterPresentation.Build(viewport.clusters);

            var cities = viewport.cities ?? Array.Empty<WorldMapCityDto>();
            var cityOrder = cities.Where(city => city != null)
                .OrderBy(city => (city.posX - center.x) * (city.posX - center.x) + (city.posY - center.y) * (city.posY - center.y))
                .ToArray();
            for (var index = 0; index < cityOrder.Length; index++)
            {
                var city = cityOrder[index];
                var ground = TerrainHeight(city.posX, city.posY);
                var position = WorldMapCoordinateMapper.StrategicToWorld(city.posX, city.posY, ground + 12f);
                var isDetailed = index < 56;
                var placed = false;
                if (isDetailed && _cityCatalog != null &&
                    (_cityCatalog.TryResolve("WORLD_MAP_CASTLE", city.race, 1, out var castle) ||
                     _cityCatalog.TryResolve("TOWN_HALL", city.race, 1, out castle)) && castle != null)
                    placed = InstantiateModel(castle, "Castillo · " + city.name, position, 600f, 0f);
                if (!placed && cityPrefab != null && isDetailed)
                    placed = InstantiateModel(cityPrefab, "Ciudad · " + city.name, position, 190f, 0f);
                if (!placed) CreateCityProxy(position, city.race, "Ciudad · " + city.name);
                if (Labels.Count < 450)
                    Labels.Add(new PreviewLabel(position + Vector3.up * 330f,
                        (string.IsNullOrWhiteSpace(city.name) ? "Ciudad" : city.name) + " · " + (city.race ?? ""),
                        RaceColor(city.race)));
            }

            var camps = viewport.barbarianCamps ?? Array.Empty<WorldMapCampDto>();
            var campOrder = camps.Where(camp => camp != null)
                .OrderBy(camp => (camp.posX - center.x) * (camp.posX - center.x) + (camp.posY - center.y) * (camp.posY - center.y))
                .ToArray();
            for (var index = 0; index < campOrder.Length; index++)
            {
                var camp = campOrder[index];
                var ground = TerrainHeight(camp.posX, camp.posY);
                var position = WorldMapCoordinateMapper.StrategicToWorld(camp.posX, camp.posY, ground + 8f);
                var scale = Mathf.Clamp(0.72f + camp.level * 0.025f, 0.72f, 1.45f);
                var detailed = index < 64;
                if (!detailed || campPrefab == null || !InstantiateModel(campPrefab, "Campamento · " + camp.name,
                        position, 110f * scale, 0f))
                    CreateCampProxy(position, scale, "Campamento · " + camp.name);
                if (detailed && guardPrefab != null)
                    InstantiateModel(guardPrefab, "Guardia · " + camp.name,
                        position + new Vector3(33f * scale, 0f, 26f * scale), 86f * scale, 0f);
                if (detailed && Labels.Count < 96)
                    Labels.Add(new PreviewLabel(position + Vector3.up * (145f * scale),
                        (string.IsNullOrWhiteSpace(camp.name) ? "Campamento" : camp.name) + " · Niv " + camp.level,
                        new Color(1f, 0.76f, 0.37f)));
            }

            var clusters = clusterPresentation.Clusters;
            foreach (var cluster in clusters)
            {
                if (cluster == null) continue;
                var position = WorldMapCoordinateMapper.StrategicToWorld(cluster.posX, cluster.posY,
                    TerrainHeight(cluster.posX, cluster.posY) + 22f);
                var campScale = Mathf.Clamp(1f + Mathf.Log10(Mathf.Max(1, cluster.campCount)) * 0.18f, 1f, 1.55f);
                if (cluster.cityCount > 0)
                {
                    var cityPlaced = _cityCatalog != null && _cityCatalog.TryResolve("WORLD_MAP_CASTLE", "HUMAN", 1, out var castle) &&
                                     InstantiateModel(castle, "Grupo de ciudades", position, 340f, 0f);
                    if (!cityPlaced) CreateCityProxy(position, "HUMAN", "Grupo de ciudades");
                }
                if (cluster.campCount > 0)
                {
                    var campPosition = position + (cluster.cityCount > 0 ? new Vector3(260f, 0f, 0f) : Vector3.zero);
                    var campModel = campClusterPrefab != null ? campClusterPrefab : campPrefab;
                    var campPlaced = campModel != null && InstantiateModel(campModel,
                        "Grupo de campamentos ×" + cluster.campCount, campPosition, 340f * campScale, 0f);
                    if (!campPlaced) CreateCampProxy(campPosition, campScale, "Grupo de campamentos ×" + cluster.campCount);
                }
                if (Labels.Count < 450)
                    Labels.Add(new PreviewLabel(position + Vector3.up * 285f,
                        cluster.cityCount + " ciudades · " + cluster.campCount + " campamentos", new Color(1f, 0.82f, 0.42f)));
            }
            SceneView.RepaintAll();
        }

        public static void Focus(Vector2 center, float radius)
        {
            var view = SceneView.lastActiveSceneView ?? EditorWindow.GetWindow<SceneView>();
            if (view == null) return;
            view.pivot = new Vector3(center.x, 0f, center.y);
            view.rotation = Quaternion.Euler(47f, 0f, 0f);
            // The preview only downloads chunks inside the selected radius.
            // Keep the viewport inside that loaded rectangle so it does not
            // frame black, unloaded terrain around the active world.
            view.size = Mathf.Clamp(radius * 0.78f, 500f, 40000f);
            view.Repaint();
            SceneView.RepaintAll();
        }

        public static string AddWeatherPreview(WorldMapViewportDto viewport, Vector2 center,
            WorldTerrainManifestDto manifest, float radius)
        {
            if (_root == null || manifest == null) return "clima no disponible";
            var controller = Resources.FindObjectsOfTypeAll<WorldMapWeatherController>()
                .FirstOrDefault(candidate => candidate != null && candidate.gameObject.scene == _scene);
            if (controller == null) return "clima visual solo en runtime";
            var serialized = new SerializedObject(controller);
            var sourceRoot = serialized.FindProperty("cloudRoot")?.objectReferenceValue as Transform;
            var cloudMaterial = serialized.FindProperty("cloudMaterial")?.objectReferenceValue as Material;
            if (sourceRoot == null || cloudMaterial == null || sourceRoot.childCount == 0)
                return "nubes sin asset asignado";

            var biome = (byte)0;
            var moisture = 0.5f;
            var elevation = 0f;
            var hydrology = 0f;
            var cell = WorldMapCoordinateMapper.StrategicToCell(center.x, center.y,
                manifest.cols, manifest.rows, manifest.width, manifest.height);
            var chunkX = cell.x / manifest.chunkCells;
            var chunkY = cell.y / manifest.chunkCells;
            if (_chunks != null && _chunks.TryGetValue(chunkX + ":" + chunkY, out var chunk))
            {
                var column = ClosestSample(chunk.SampleColumnCoordinates, cell.x);
                var row = ClosestSample(chunk.SampleRowCoordinates, cell.y);
                var index = chunk.SampleIndex(column, row);
                if (index >= 0 && index < chunk.BiomeCodes.Length)
                {
                    biome = chunk.BiomeCodes[index];
                    moisture = chunk.Moisture[index] / 255f;
                    elevation = Ewc1TerrainMeshBuilder.QuantizeHeight(chunk.Heights[index]);
                    hydrology = Mathf.Max(chunk.RiverFlow[index] / 255f, chunk.LakeMask[index] > 0 ? 1f : 0f);
                }
            }

            var serverTime = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            if (viewport != null && DateTimeOffset.TryParse(viewport.serverTime, CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal, out var parsedTime))
                serverTime = parsedTime.ToUnixTimeMilliseconds();
            var sample = WorldMapWeatherModel.Sample(manifest.worldId, manifest.seed,
                center.x, center.y, manifest.width, manifest.height, biome, moisture, elevation,
                hydrology, "SPRING", serverTime);

            var opacity = Mathf.Clamp(0.20f + sample.CloudCover * 0.58f, 0.24f, 0.82f);
            var cloudCount = Mathf.Clamp(Mathf.RoundToInt(Mathf.Lerp(3f, 10f, sample.CloudCover)), 3, sourceRoot.childCount);
            var spread = Mathf.Clamp(radius * 0.62f, WorldMapWeatherModel.RegionSize * 0.45f, 12000f);
            for (var i = 0; i < cloudCount; i++)
            {
                var source = sourceRoot.GetChild(i);
                var cloud = UnityEngine.Object.Instantiate(source.gameObject);
                SceneManager.MoveGameObjectToScene(cloud, _scene);
                cloud.name = "Clima · " + source.name;
                cloud.hideFlags = HideFlags.DontSaveInEditor | HideFlags.DontSaveInBuild;
                cloud.transform.SetParent(_root.transform, false);
                var hash = manifest.worldId + ":" + manifest.seed + ":editor-cloud:" + i;
                var x = (WorldMapWeatherModel.Random01(hash + ":x") * 2f - 1f) * spread;
                var z = (WorldMapWeatherModel.Random01(hash + ":z") * 2f - 1f) * spread;
                var y = Mathf.Max(850f, elevation + 700f) + WorldMapWeatherModel.Random01(hash + ":y") * 300f;
                cloud.transform.position = new Vector3(center.x + x, y, center.y + z);
                cloud.transform.rotation = Quaternion.Euler(0f, WorldMapWeatherModel.Random01(hash + ":r") * 360f, 0f);
                cloud.transform.localScale = source.localScale * Mathf.Clamp(radius / 2600f, 2.5f, 5f);
                cloud.SetActive(true);
                foreach (var renderer in cloud.GetComponentsInChildren<Renderer>(true))
                {
                    renderer.sharedMaterial = cloudMaterial;
                    renderer.shadowCastingMode = ShadowCastingMode.Off;
                    renderer.receiveShadows = false;
                    var block = new MaterialPropertyBlock();
                    renderer.GetPropertyBlock(block);
                    if (cloudMaterial.HasProperty("_BaseColor"))
                    {
                        var color = cloudMaterial.GetColor("_BaseColor");
                        color.a = opacity;
                        block.SetColor("_BaseColor", color);
                    }
                    if (cloudMaterial.HasProperty("_Color"))
                    {
                        var color = cloudMaterial.GetColor("_Color");
                        color.a = opacity;
                        block.SetColor("_Color", color);
                    }
                    renderer.SetPropertyBlock(block);
                }
            }

            var weatherName = sample.Kind switch
            {
                WorldWeatherKind.Cloudy => "nublado",
                WorldWeatherKind.Rain => "lluvia",
                WorldWeatherKind.Storm => "tormenta",
                WorldWeatherKind.Snow => "nieve",
                WorldWeatherKind.Fog => "niebla",
                WorldWeatherKind.Sandstorm => "polvo",
                _ => "despejado"
            };
            Labels.Add(new PreviewLabel(new Vector3(center.x, Mathf.Max(1100f, elevation + 1100f), center.y),
                "CLIMA · " + weatherName + " · nubes " + Mathf.RoundToInt(sample.CloudCover * 100f) + "%",
                new Color(0.79f, 0.87f, 0.96f)));
            return weatherName + " · nubes " + Mathf.RoundToInt(sample.CloudCover * 100f) + "% (estático en editor)";
        }

        public static void Clear()
        {
            SceneView.duringSceneGui -= DrawLabels;
            var staleRoots = Resources.FindObjectsOfTypeAll<GameObject>()
                // DontSave objects can survive an Editor domain reload without a
                // valid scene handle. The exact preview root name is unique to this
                // tool, so clean those orphaned roots as well as current-scene ones.
                .Where(item => item != null && item.name == PreviewRootName)
                .ToArray();
            var orphanMeshes = new HashSet<Mesh>();
            var orphanMaterials = new HashSet<Material>();
            foreach (var staleRoot in staleRoots)
            {
                foreach (var filter in staleRoot.GetComponentsInChildren<MeshFilter>(true))
                {
                    var mesh = filter != null ? filter.sharedMesh : null;
                    if (mesh != null && mesh.name.StartsWith("EWC1 ", StringComparison.Ordinal))
                        orphanMeshes.Add(mesh);
                }
                foreach (var renderer in staleRoot.GetComponentsInChildren<Renderer>(true))
                {
                    if (renderer == null) continue;
                    foreach (var material in renderer.sharedMaterials)
                        if (material != null && material.name.StartsWith("World Map Editor Preview", StringComparison.Ordinal))
                            orphanMaterials.Add(material);
                }
                UnityEngine.Object.DestroyImmediate(staleRoot);
            }
            foreach (var mesh in GeneratedMeshes)
                if (mesh != null) UnityEngine.Object.DestroyImmediate(mesh);
            foreach (var mesh in orphanMeshes)
                if (mesh != null) UnityEngine.Object.DestroyImmediate(mesh);
            foreach (var material in GeneratedMaterials)
                if (material != null) UnityEngine.Object.DestroyImmediate(material);
            foreach (var material in orphanMaterials)
                if (material != null) UnityEngine.Object.DestroyImmediate(material);
            GeneratedMeshes.Clear();
            GeneratedMaterials.Clear();
            MarkerMaterials.Clear();
            Labels.Clear();
            _root = null;
            _manifest = null;
            _chunks = null;
            _terrainMaterials = null;
            _waterMaterial = null;
            _cityCatalog = null;
            SceneView.RepaintAll();
        }

        private static void FindSceneMaterials()
        {
            WorldMapChunkStreamer streamer = null;
            foreach (var candidate in Resources.FindObjectsOfTypeAll<WorldMapChunkStreamer>())
            {
                if (candidate == null || candidate.gameObject.scene != _scene) continue;
                streamer = candidate;
                break;
            }
            if (streamer != null)
            {
                var serialized = new SerializedObject(streamer);
                var array = serialized.FindProperty("terrainMaterials");
                if (array != null && array.isArray)
                {
                    _terrainMaterials = new Material[array.arraySize];
                    for (var i = 0; i < array.arraySize; i++) _terrainMaterials[i] = array.GetArrayElementAtIndex(i).objectReferenceValue as Material;
                }
                _waterMaterial = serialized.FindProperty("waterMaterial")?.objectReferenceValue as Material;
            }
            if (_terrainMaterials == null || _terrainMaterials.Length != Ewc1TerrainMeshBuilder.GroundMaterialCount)
                _terrainMaterials = new Material[Ewc1TerrainMeshBuilder.GroundMaterialCount];
            var shader = Shader.Find("Etheria/WorldMap/VertexColor") ?? Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard");
            if (shader == null)
            {
                Debug.LogError("World Map Preview no pudo encontrar un shader para el terreno.");
                _terrainMaterials = null;
                return;
            }
            var fallback = new Material(shader) { name = "World Map Editor Preview fallback", hideFlags = HideFlags.HideAndDontSave };
            if (shader.name == "Etheria/WorldMap/VertexColor") fallback.color = Color.white;
            GeneratedMaterials.Add(fallback);
            for (var i = 0; i < _terrainMaterials.Length; i++)
                if (_terrainMaterials[i] == null) _terrainMaterials[i] = fallback;
            if (_waterMaterial == null)
            {
                var waterShader = Shader.Find("Etheria/WorldMap/VertexColorTransparent") ?? shader;
                if (waterShader == null) return;
                _waterMaterial = new Material(waterShader) { name = "World Map Editor Preview water fallback", hideFlags = HideFlags.HideAndDontSave };
                GeneratedMaterials.Add(_waterMaterial);
            }
        }

        private static void FindCityCatalog()
        {
            foreach (var candidate in Resources.FindObjectsOfTypeAll<WorldMapEntityRenderer>())
            {
                if (candidate == null || candidate.gameObject.scene != _scene) continue;
                var serialized = new SerializedObject(candidate);
                _cityCatalog = serialized.FindProperty("cityBuildingCatalog")?.objectReferenceValue as VillageBuildingCatalog;
                if (_cityCatalog != null) return;
            }
            var guids = AssetDatabase.FindAssets("t:VillageBuildingCatalog", new[] { "Assets/_Etheria/Art/Catalogs" });
            if (guids.Length > 0) _cityCatalog = AssetDatabase.LoadAssetAtPath<VillageBuildingCatalog>(AssetDatabase.GUIDToAssetPath(guids[0]));
        }

        private static void AddMeshObject(string name, Mesh mesh, Material[] materials, bool generated)
        {
            if (_root == null || mesh == null) return;
            if (generated) GeneratedMeshes.Add(mesh);
            var item = new GameObject(name) { hideFlags = HideFlags.DontSaveInEditor | HideFlags.DontSaveInBuild };
            item.transform.SetParent(_root.transform, false);
            var filter = item.AddComponent<MeshFilter>();
            var renderer = item.AddComponent<MeshRenderer>();
            filter.sharedMesh = mesh;
            renderer.sharedMaterials = materials;
            renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;
            renderer.receiveShadows = false;
        }

        private static bool InstantiateModel(GameObject prefab, string name, Vector3 position, float targetHeight, float yaw)
        {
            if (prefab == null || _root == null) return false;
            GameObject instance;
            try { instance = PrefabUtility.InstantiatePrefab(prefab, _scene) as GameObject; }
            catch { instance = null; }
            if (instance == null) return false;
            instance.name = name;
            instance.hideFlags = HideFlags.DontSaveInEditor | HideFlags.DontSaveInBuild;
            instance.transform.SetParent(_root.transform, false);
            instance.transform.localPosition = Vector3.zero;
            instance.transform.localRotation = Quaternion.identity;
            instance.transform.localScale = Vector3.one;
            var localBounds = ModelBounds(instance);
            if (localBounds.size.y <= 0.001f)
            {
                UnityEngine.Object.DestroyImmediate(instance);
                return false;
            }
            var scale = targetHeight / localBounds.size.y;
            var rotation = Quaternion.Euler(0f, yaw, 0f);
            instance.transform.localScale = Vector3.one * scale;
            instance.transform.rotation = rotation;
            instance.transform.position = position - rotation * (Vector3.up * (localBounds.min.y * scale));
            foreach (var renderer in instance.GetComponentsInChildren<Renderer>(true))
            {
                renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;
                renderer.receiveShadows = false;
            }
            return true;
        }

        private static Bounds ModelBounds(GameObject root)
        {
            var bounds = new Bounds();
            var found = false;
            var inverse = root.transform.worldToLocalMatrix;
            foreach (var renderer in root.GetComponentsInChildren<Renderer>(true))
            {
                var source = renderer.bounds;
                var matrix = inverse;
                var min = source.min;
                var max = source.max;
                for (var x = 0; x < 2; x++)
                for (var y = 0; y < 2; y++)
                for (var z = 0; z < 2; z++)
                {
                    var point = matrix.MultiplyPoint3x4(new Vector3(x == 0 ? min.x : max.x, y == 0 ? min.y : max.y, z == 0 ? min.z : max.z));
                    if (!found) { bounds = new Bounds(point, Vector3.zero); found = true; }
                    else bounds.Encapsulate(point);
                }
            }
            return bounds;
        }

        private static void CreateCityProxy(Vector3 position, string race, string name)
        {
            var color = RaceColor(race);
            var body = CreatePrimitive(PrimitiveType.Cube, name + " · proxy");
            body.transform.SetParent(_root.transform, false);
            body.transform.position = position + Vector3.up * 72f;
            body.transform.localScale = new Vector3(160f, 145f, 160f);
            SetColor(body, color * 0.8f);
            var roof = CreatePrimitive(PrimitiveType.Cylinder, name + " · roof proxy");
            roof.transform.SetParent(_root.transform, false);
            roof.transform.position = position + Vector3.up * 166f;
            roof.transform.localScale = new Vector3(128f, 48f, 128f);
            SetColor(roof, color);
        }

        private static void CreateCampProxy(Vector3 position, float scale, string name)
        {
            var baseObject = CreatePrimitive(PrimitiveType.Cube, name + " · proxy");
            baseObject.transform.SetParent(_root.transform, false);
            baseObject.transform.position = position + Vector3.up * 7f;
            baseObject.transform.localScale = new Vector3(112f * scale, 14f, 92f * scale);
            SetColor(baseObject, new Color(0.28f, 0.20f, 0.13f));
            var tent = CreatePrimitive(PrimitiveType.Capsule, name + " · tent proxy");
            tent.transform.SetParent(_root.transform, false);
            tent.transform.position = position + Vector3.up * (47f * scale);
            tent.transform.localScale = new Vector3(54f * scale, 48f * scale, 54f * scale);
            SetColor(tent, new Color(0.64f, 0.43f, 0.22f));
        }

        private static GameObject CreatePrimitive(PrimitiveType primitive, string name)
        {
            var item = GameObject.CreatePrimitive(primitive);
            item.name = name;
            item.hideFlags = HideFlags.DontSaveInEditor | HideFlags.DontSaveInBuild;
            var collider = item.GetComponent<Collider>();
            if (collider != null) UnityEngine.Object.DestroyImmediate(collider);
            return item;
        }

        private static void SetColor(GameObject item, Color color)
        {
            var renderer = item != null ? item.GetComponent<Renderer>() : null;
            if (renderer == null) return;
            var colorKey = (Color32)color;
            if (!MarkerMaterials.TryGetValue(colorKey, out var material) || material == null)
            {
                var shader = Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard");
                if (shader == null) return;
                material = new Material(shader)
                {
                    name = "World Map Preview marker",
                    color = color,
                    hideFlags = HideFlags.HideAndDontSave
                };
                GeneratedMaterials.Add(material);
                MarkerMaterials[colorKey] = material;
            }
            renderer.sharedMaterial = material;
            renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;
            renderer.receiveShadows = false;
        }

        private static float TerrainHeight(float worldX, float worldY)
        {
            if (_manifest == null || _chunks == null) return 0f;
            var cell = WorldMapCoordinateMapper.StrategicToCell(worldX, worldY, _manifest.cols, _manifest.rows, _manifest.width, _manifest.height);
            var chunkX = cell.x / _manifest.chunkCells;
            var chunkY = cell.y / _manifest.chunkCells;
            if (!_chunks.TryGetValue(chunkX + ":" + chunkY, out var data)) return 0f;
            var col = ClosestSample(data.SampleColumnCoordinates, cell.x);
            var row = ClosestSample(data.SampleRowCoordinates, cell.y);
            var index = data.SampleIndex(col, row);
            return index >= 0 && index < data.Heights.Length ? Ewc1TerrainMeshBuilder.QuantizeHeight(data.Heights[index]) : 0f;
        }

        private static int ClosestSample(int[] coordinates, int value)
        {
            if (coordinates == null || coordinates.Length == 0) return 0;
            var index = Array.BinarySearch(coordinates, value);
            if (index >= 0) return index;
            index = ~index;
            if (index <= 0) return 0;
            if (index >= coordinates.Length) return coordinates.Length - 1;
            return value - coordinates[index - 1] <= coordinates[index] - value ? index - 1 : index;
        }

        private static Color RaceColor(string race)
        {
            switch ((race ?? "").Trim().ToUpperInvariant())
            {
                case "ELF": return new Color(0.23f, 0.70f, 0.35f);
                case "DWARF": return new Color(0.78f, 0.24f, 0.18f);
                case "ORC": return new Color(0.90f, 0.64f, 0.16f);
                default: return new Color(0.27f, 0.48f, 0.88f);
            }
        }

        private static void DrawLabels(SceneView view)
        {
            if (_root == null || Labels.Count == 0) return;
            _labelStyle ??= new GUIStyle(EditorStyles.boldLabel)
            {
                fontSize = 10,
                alignment = TextAnchor.MiddleCenter,
                normal = { textColor = Color.white }
            };
            foreach (var label in Labels)
            {
                _labelStyle.normal.textColor = label.Color;
                Handles.Label(label.Position, label.Text, _labelStyle);
            }
        }

        private readonly struct PreviewLabel
        {
            public readonly Vector3 Position;
            public readonly string Text;
            public readonly Color Color;
            public PreviewLabel(Vector3 position, string text, Color color) { Position = position; Text = text; Color = color; }
        }
    }
}
#endif
