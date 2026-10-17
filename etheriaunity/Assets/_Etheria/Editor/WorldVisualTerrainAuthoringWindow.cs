#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Models;
using UnityEditor;
using UnityEngine;
using UnityEngine.Networking;

namespace Etheria.EditorTools
{
    /// <summary>Editor-only heightmap authoring, preview and explicit publication workflow.</summary>
    public sealed class WorldVisualTerrainAuthoringWindow : EditorWindow
    {
        private const int VisualResolution = 2049;
        private const string OutputFolder = "Assets/_Etheria/Art/WorldMap/Generated";
        private const string RawAssetPath = OutputFolder + "/world_visual_2049.raw16";
        private const string MetadataAssetPath = OutputFolder + "/WorldVisualTerrain.asset";
        private const string DefaultApi = "https://api.conquestofetheria.com";

        [SerializeField] private string worldId = "default";
        [SerializeField] private string apiUrl = DefaultApi;
        [SerializeField] private string adminSecret = "";
        [SerializeField, Range(0f, 0.12f)] private float hillDetail = 0.018f;
        [SerializeField, Range(0f, 0.18f)] private float ridgeStrength = 0.055f;
        [SerializeField, Range(0f, 0.05f)] private float domainWarp = 0.008f;
        [SerializeField, Range(0, 50000)] private int hydraulicDroplets = 9000;
        [SerializeField, Range(0, 8)] private int thermalPasses = 3;

        private WorldTerrainManifestDto _terrainManifest;
        private int _baseVisualRevision;
        private string _visualVersion = "";
        private byte[] _baseBiomes, _baseHeights, _baseRivers, _baseLakes, _baseMoisture;
        private float[] _generatedHeights;
        private byte[] _landMask;
        private int _generationRow;
        private Texture2D _preview;
        private UnityWebRequest _request;
        private Action<Response> _requestCompleted;
        private Queue<(int x, int y)> _chunkQueue;
        private bool _loadingBase;
        private bool _generating;
        private bool _publishing;
        private string _status = "Cargá el EWC1 activo para crear un borrador visual.";
        private string _error = "";
        private string _contentHash = "";

        [MenuItem("Etheria/World Map/Heightmap Designer", priority = 24)]
        public static void Open()
        {
            var window = GetWindow<WorldVisualTerrainAuthoringWindow>("Terrain Designer");
            window.minSize = new Vector2(420f, 560f);
            window.Show();
        }

        private void OnEnable()
        {
            if (string.IsNullOrWhiteSpace(apiUrl)) apiUrl = DefaultApi;
            EditorApplication.update += Tick;
        }

        private void OnDisable()
        {
            EditorApplication.update -= Tick;
            EditorUtility.ClearProgressBar();
            CancelRequest();
            if (_preview != null) DestroyImmediate(_preview);
        }

        private void OnGUI()
        {
            EditorGUILayout.LabelField("Etheria · Heightmap Designer", EditorStyles.boldLabel);
            EditorGUILayout.HelpBox("EWH1 modifica solo el relieve visual. Ciudades, campamentos, agua estratégica, rutas y reglas continúan usando EWM3/EWC1.", MessageType.Info);
            worldId = EditorGUILayout.TextField("Mundo", worldId);
            apiUrl = EditorGUILayout.TextField("API", apiUrl);
            adminSecret = EditorGUILayout.PasswordField("Clave admin (solo sesión)", adminSecret);
            EditorGUILayout.Space(6f);

            using (new EditorGUILayout.HorizontalScope())
            {
                GUI.enabled = !_loadingBase && !_generating && !_publishing && !string.IsNullOrWhiteSpace(worldId);
                if (GUILayout.Button("Cargar base EWC1", GUILayout.Height(28f))) BeginLoadBase();
                GUI.enabled = !_loadingBase && !_generating && !_publishing && _baseHeights != null;
                if (GUILayout.Button("Generar 2049²", GUILayout.Height(28f))) BeginGenerate();
                GUI.enabled = true;
            }

            EditorGUILayout.Space(4f);
            EditorGUILayout.LabelField("Parámetros de relieve", EditorStyles.boldLabel);
            hillDetail = EditorGUILayout.Slider("Ondulación de baja escala", hillDetail, 0f, 0.12f);
            ridgeStrength = EditorGUILayout.Slider("Crestas de cordillera", ridgeStrength, 0f, 0.18f);
            domainWarp = EditorGUILayout.Slider("Domain warp", domainWarp, 0f, 0.05f);
            hydraulicDroplets = EditorGUILayout.IntSlider("Erosión hidráulica (gotas)", hydraulicDroplets, 0, 50000);
            thermalPasses = EditorGUILayout.IntSlider("Erosión térmica (pasadas)", thermalPasses, 0, 8);

            EditorGUILayout.Space(6f);
            using (new EditorGUILayout.HorizontalScope())
            {
                GUI.enabled = !_loadingBase && !_generating && !_publishing;
                if (GUILayout.Button("Cancelar", GUILayout.Height(24f))) CancelWork();
                GUI.enabled = !_loadingBase && !_generating && !_publishing && _generatedHeights != null;
                if (GUILayout.Button("Guardar borrador", GUILayout.Height(24f))) SaveDraft();
                GUI.enabled = !_loadingBase && !_generating && !_publishing && _generatedHeights != null && !string.IsNullOrWhiteSpace(adminSecret);
                if (GUILayout.Button("Aplicar al mundo", GUILayout.Height(24f))) BeginPublish();
                GUI.enabled = true;
            }

            EditorGUILayout.Space(6f);
            EditorGUILayout.HelpBox(string.IsNullOrWhiteSpace(_error) ? _status : _error,
                string.IsNullOrWhiteSpace(_error) ? MessageType.None : MessageType.Error);
            if (_terrainManifest != null)
                EditorGUILayout.LabelField("Base", _terrainManifest.terrainVersion + " · " + _terrainManifest.cols + " × " + _terrainManifest.rows + " · revisión visual " + _baseVisualRevision);
            if (!string.IsNullOrWhiteSpace(_contentHash)) EditorGUILayout.LabelField("SHA-256", _contentHash);
            if (_preview != null)
            {
                var width = Mathf.Max(100f, position.width - 24f);
                var size = Mathf.Min(width, 320f);
                var rect = GUILayoutUtility.GetRect(size, size, GUILayout.ExpandWidth(false));
                rect.width = size; rect.height = size;
                EditorGUI.DrawPreviewTexture(rect, _preview, null, ScaleMode.ScaleToFit);
            }
        }

        private void BeginLoadBase()
        {
            CancelWork();
            _error = "";
            _loadingBase = true;
            _status = "Leyendo manifiesto estratégico…";
            SendGet("/world/terrain/manifest?worldId=" + Uri.EscapeDataString(worldId), response =>
            {
                if (!response.success) { Fail("No se pudo leer EWC1: " + response.message); return; }
                try { _terrainManifest = JsonUtility.FromJson<WorldTerrainManifestDto>(response.text); }
                catch (Exception exception) { Fail("Manifiesto inválido: " + exception.Message); return; }
                var validation = WorldTerrainApi.ValidateManifest(_terrainManifest, worldId);
                if (validation.Length > 0) { Fail(validation); return; }
                _baseVisualRevision = 0;
                _visualVersion = "";
                _status = "Comprobando la revisión visual publicada…";
                SendGet("/world/visual-terrain/manifest?worldId=" + Uri.EscapeDataString(worldId), visualResponse =>
                {
                    if (visualResponse.success)
                    {
                        try
                        {
                            var visual = JsonUtility.FromJson<WorldVisualTerrainManifestDto>(visualResponse.text);
                            if (WorldTerrainApi.ValidateVisualManifest(visual, worldId).Length == 0 && visual.baseTerrainVersion == _terrainManifest.terrainVersion)
                            { _baseVisualRevision = visual.revision; _visualVersion = visual.version; }
                        }
                        catch { /* An invalid optional visual layer means revision zero for this authoring flow. */ }
                    }
                    AllocateBaseLayers();
                    QueueBaseChunks();
                });
            });
        }

        private void AllocateBaseLayers()
        {
            var count = _terrainManifest.cols * _terrainManifest.rows;
            _baseBiomes = new byte[count]; _baseHeights = new byte[count]; _baseRivers = new byte[count];
            _baseLakes = new byte[count]; _baseMoisture = new byte[count];
        }

        private void QueueBaseChunks()
        {
            _chunkQueue = new Queue<(int x, int y)>();
            for (var y = 0; y < _terrainManifest.chunkRows; y++)
                for (var x = 0; x < _terrainManifest.chunkCols; x++) _chunkQueue.Enqueue((x, y));
            _loadingBase = true;
            _status = "Descargando chunks EWC1…";
            RequestNextBaseChunk();
        }

        private void RequestNextBaseChunk()
        {
            if (_chunkQueue == null || _chunkQueue.Count == 0)
            {
                _loadingBase = false;
                _status = "Base EWC1 cargada: " + _terrainManifest.cols + " × " + _terrainManifest.rows + ".";
                Repaint();
                return;
            }
            var coordinate = _chunkQueue.Dequeue();
            var path = "/world/terrain/chunks/" + coordinate.x + "/" + coordinate.y + "?worldId=" +
                       Uri.EscapeDataString(worldId) + "&lod=1&version=" + Uri.EscapeDataString(_terrainManifest.terrainVersion);
            SendGetBytes(path, response =>
            {
                if (!response.success) { Fail("No se pudo descargar chunk EWC1 " + coordinate.x + "," + coordinate.y + ": " + response.message); return; }
                if (!Ewc1Decoder.TryDecode(response.bytes, _terrainManifest.terrainVersion, _terrainManifest.chunkCells,
                        out var chunk, out var decodeError)) { Fail(decodeError); return; }
                CopyCoreLayer(chunk, coordinate.x, coordinate.y, chunk.BiomeCodes, _baseBiomes);
                CopyCoreLayer(chunk, coordinate.x, coordinate.y, chunk.Heights, _baseHeights);
                CopyCoreLayer(chunk, coordinate.x, coordinate.y, chunk.RiverFlow, _baseRivers);
                CopyCoreLayer(chunk, coordinate.x, coordinate.y, chunk.LakeMask, _baseLakes);
                CopyCoreLayer(chunk, coordinate.x, coordinate.y, chunk.Moisture, _baseMoisture);
                _status = "Cargando EWC1 · " + (_terrainManifest.chunkRows * _terrainManifest.chunkCols - _chunkQueue.Count) + "/" + (_terrainManifest.chunkRows * _terrainManifest.chunkCols);
                Repaint();
                RequestNextBaseChunk();
            });
        }

        private void CopyCoreLayer(TerrainChunkData chunk, int chunkX, int chunkY, byte[] source, byte[] destination)
        {
            var startX = chunkX * chunk.ChunkCells;
            var startY = chunkY * chunk.ChunkCells;
            var endX = Mathf.Min(chunk.GlobalColumns - 1, startX + chunk.ChunkCells);
            var endY = Mathf.Min(chunk.GlobalRows - 1, startY + chunk.ChunkCells);
            for (var y = startY; y <= endY; y++)
            {
                var localY = Array.BinarySearch(chunk.SampleRowCoordinates, y);
                if (localY < 0) continue;
                for (var x = startX; x <= endX; x++)
                {
                    var localX = Array.BinarySearch(chunk.SampleColumnCoordinates, x);
                    if (localX < 0) continue;
                    var localIndex = chunk.SampleIndex(localX, localY);
                    destination[y * chunk.GlobalColumns + x] = source[localIndex];
                }
            }
        }

        private void BeginGenerate()
        {
            if (_baseHeights == null || _terrainManifest == null) return;
            if (_generatedHeights != null) Array.Clear(_generatedHeights, 0, _generatedHeights.Length);
            _generatedHeights = new float[VisualResolution * VisualResolution];
            _landMask = new byte[_generatedHeights.Length];
            _generationRow = 0;
            _generating = true;
            _error = "";
            _contentHash = "";
            _status = "Generando el heightmap visual determinista…";
            if (_preview != null) { DestroyImmediate(_preview); _preview = null; }
        }

        private void Tick()
        {
            if (_generating) GenerateRows(12);
            if (_request != null && _request.isDone)
            {
                if (_publishing) FinishPublish();
                else FinishGetRequest();
            }
            Repaint();
        }

        private void GenerateRows(int rowsPerTick)
        {
            var seed = _terrainManifest.seed;
            var baseCols = _terrainManifest.cols;
            var baseRows = _terrainManifest.rows;
            var endRow = Mathf.Min(VisualResolution, _generationRow + rowsPerTick);
            for (var y = _generationRow; y < endRow; y++)
            {
                var sourceY = y / (float)(VisualResolution - 1) * (baseRows - 1);
                var y0 = Mathf.FloorToInt(sourceY); var y1 = Mathf.Min(baseRows - 1, y0 + 1); var fy = sourceY - y0;
                for (var x = 0; x < VisualResolution; x++)
                {
                    var sourceX = x / (float)(VisualResolution - 1) * (baseCols - 1);
                    var x0 = Mathf.FloorToInt(sourceX); var x1 = Mathf.Min(baseCols - 1, x0 + 1); var fx = sourceX - x0;
                    var i00 = y0 * baseCols + x0; var i10 = y0 * baseCols + x1;
                    var i01 = y1 * baseCols + x0; var i11 = y1 * baseCols + x1;
                    var low = Mathf.Lerp(_baseHeights[i00], _baseHeights[i10], fx);
                    var high = Mathf.Lerp(_baseHeights[i01], _baseHeights[i11], fx);
                    var normalized = Mathf.Lerp(low, high, fy) / 255f;
                    var nearX = Mathf.Clamp(Mathf.RoundToInt(sourceX), 0, baseCols - 1);
                    var nearY = Mathf.Clamp(Mathf.RoundToInt(sourceY), 0, baseRows - 1);
                    var baseIndex = nearY * baseCols + nearX;
                    var biome = _baseBiomes[baseIndex];
                    var water = biome == 3 || _baseLakes[baseIndex] > 0;
                    var outputIndex = y * VisualResolution + x;
                    if (water)
                    {
                        _generatedHeights[outputIndex] = normalized;
                        _landMask[outputIndex] = 0;
                        continue;
                    }
                    _landMask[outputIndex] = 1;
                    var warpedX = x + Noise(x * 0.004f, y * 0.004f, seed ^ 0x2c1b3c6d) * domainWarp * VisualResolution;
                    var warpedY = y + Noise(x * 0.004f + 113f, y * 0.004f - 79f, seed ^ 0x297a2d39) * domainWarp * VisualResolution;
                    var broad = Fbm(warpedX * 0.007f, warpedY * 0.007f, seed ^ 0x45d9f3b);
                    var detail = Fbm(warpedX * 0.026f, warpedY * 0.026f, seed ^ 0x119de1f3) - 0.5f;
                    var ridged = 1f - Mathf.Abs(Fbm(warpedX * 0.012f, warpedY * 0.012f, seed ^ 0x7f4a7c15) * 2f - 1f);
                    var mountainWeight = biome == 2 ? 1f : biome == 9 ? 0.58f : 0.12f;
                    var riverCarve = Mathf.Clamp01(_baseRivers[baseIndex] / 255f) * 0.012f;
                    var moisture = _baseMoisture[baseIndex] / 255f;
                    var regionDetail = hillDetail * ((broad - 0.5f) * 1.15f + detail * (0.4f + moisture * 0.65f));
                    var ridgeDetail = ridgeStrength * mountainWeight * Mathf.Pow(ridged, 2.2f);
                    _generatedHeights[outputIndex] = Mathf.Clamp01(normalized + regionDetail + ridgeDetail - riverCarve);
                }
            }
            _generationRow = endRow;
            EditorUtility.DisplayProgressBar("Etheria Heightmap", "Generando relieve " + _generationRow + "/" + VisualResolution, _generationRow / (float)VisualResolution);
            if (_generationRow < VisualResolution) return;
            EditorUtility.ClearProgressBar();
            _generating = false;
            try
            {
                ApplyHydraulicErosion(hydraulicDroplets, seed);
                ApplyThermalErosion(thermalPasses);
                BuildPreviewAndHash();
                _status = "Heightmap listo · 2049 × 2049 · listo para guardar o aplicar.";
            }
            catch (Exception exception)
            {
                _error = "No se pudo terminar el heightmap: " + exception.Message;
                _status = "Generación cancelada; corregí el problema y volvé a generar.";
                _generatedHeights = null;
                _landMask = null;
                _contentHash = "";
            }
        }

        private void ApplyHydraulicErosion(int droplets, uint seed)
        {
            if (droplets <= 0) return;
            uint state = seed ^ 0xa511e9b3u;
            for (var i = 0; i < droplets; i++)
            {
                var x = 1 + (int)(Next(ref state) % (VisualResolution - 2));
                var y = 1 + (int)(Next(ref state) % (VisualResolution - 2));
                var sediment = 0f;
                for (var step = 0; step < 20; step++)
                {
                    var index = y * VisualResolution + x;
                    if (_landMask[index] == 0) break;
                    var lowest = index; var lowestHeight = _generatedHeights[index];
                    for (var oy = -1; oy <= 1; oy++)
                    for (var ox = -1; ox <= 1; ox++)
                    {
                        if (ox == 0 && oy == 0) continue;
                        var candidateX = x + ox;
                        var candidateY = y + oy;
                        if (candidateX <= 0 || candidateX >= VisualResolution - 1 ||
                            candidateY <= 0 || candidateY >= VisualResolution - 1) continue;
                        var candidate = candidateY * VisualResolution + candidateX;
                        if (_landMask[candidate] != 0 && _generatedHeights[candidate] < lowestHeight)
                        { lowest = candidate; lowestHeight = _generatedHeights[candidate]; }
                    }
                    var delta = _generatedHeights[index] - lowestHeight;
                    if (lowest == index || delta < 0.00006f)
                    {
                        _generatedHeights[index] = Mathf.Clamp01(_generatedHeights[index] + sediment * 0.45f);
                        break;
                    }
                    var eroded = Mathf.Min(delta * 0.12f, 0.0007f);
                    _generatedHeights[index] -= eroded;
                    _generatedHeights[lowest] = Mathf.Clamp01(_generatedHeights[lowest] + sediment * 0.28f);
                    sediment += eroded * 0.58f;
                    x = lowest % VisualResolution;
                    y = lowest / VisualResolution;
                }
            }
        }

        private void ApplyThermalErosion(int passes)
        {
            if (passes <= 0) return;
            var delta = new float[_generatedHeights.Length];
            for (var pass = 0; pass < passes; pass++)
            {
                Array.Clear(delta, 0, delta.Length);
                for (var y = 1; y < VisualResolution - 1; y++)
                for (var x = 1; x < VisualResolution - 1; x++)
                {
                    var i = y * VisualResolution + x;
                    if (_landMask[i] == 0) continue;
                    var source = _generatedHeights[i];
                    var lowest = i; var lowestHeight = source;
                    var candidate = i - 1;
                    if (_landMask[candidate] != 0 && _generatedHeights[candidate] < lowestHeight)
                    { lowest = candidate; lowestHeight = _generatedHeights[candidate]; }
                    candidate = i + 1;
                    if (_landMask[candidate] != 0 && _generatedHeights[candidate] < lowestHeight)
                    { lowest = candidate; lowestHeight = _generatedHeights[candidate]; }
                    candidate = i - VisualResolution;
                    if (_landMask[candidate] != 0 && _generatedHeights[candidate] < lowestHeight)
                    { lowest = candidate; lowestHeight = _generatedHeights[candidate]; }
                    candidate = i + VisualResolution;
                    if (_landMask[candidate] != 0 && _generatedHeights[candidate] < lowestHeight)
                    { lowest = candidate; lowestHeight = _generatedHeights[candidate]; }
                    if (lowest == i || source - lowestHeight < 0.004f) continue;
                    var amount = Mathf.Min((source - lowestHeight - 0.004f) * 0.07f, 0.0008f);
                    delta[i] -= amount;
                    delta[lowest] += amount;
                }
                for (var i = 0; i < _generatedHeights.Length; i++)
                    if (_landMask[i] != 0) _generatedHeights[i] = Mathf.Clamp01(_generatedHeights[i] + delta[i]);
            }
        }

        private void BuildPreviewAndHash()
        {
            var raw = EncodeHeightmap();
            using (var sha = SHA256.Create()) _contentHash = BitConverter.ToString(sha.ComputeHash(raw)).Replace("-", "").ToLowerInvariant();
            _preview = new Texture2D(VisualResolution, VisualResolution, TextureFormat.RGBA32, false, true) { name = "EWH1 heightmap preview" };
            var pixels = new Color32[_generatedHeights.Length];
            for (var i = 0; i < pixels.Length; i++)
            {
                var value = (byte)Mathf.RoundToInt(_generatedHeights[i] * 255f);
                pixels[i] = new Color32(value, value, value, 255);
            }
            _preview.SetPixels32(pixels);
            _preview.Apply(false, true);
        }

        private byte[] EncodeHeightmap()
        {
            var raw = new byte[_generatedHeights.Length * 2];
            for (var i = 0; i < _generatedHeights.Length; i++)
            {
                var value = (ushort)Mathf.RoundToInt(Mathf.Clamp01(_generatedHeights[i]) * 65535f);
                raw[i * 2] = (byte)(value & 255);
                raw[i * 2 + 1] = (byte)(value >> 8);
            }
            return raw;
        }

        private void SaveDraft()
        {
            if (_generatedHeights == null || _terrainManifest == null) return;
            EnsureAssetFolder();
            var raw = EncodeHeightmap();
            File.WriteAllBytes(RawAssetPath, raw);
            var metadata = AssetDatabase.LoadAssetAtPath<WorldVisualTerrainMetadata>(MetadataAssetPath);
            if (metadata == null)
            {
                metadata = CreateInstance<WorldVisualTerrainMetadata>();
                AssetDatabase.CreateAsset(metadata, MetadataAssetPath);
            }
            metadata.worldId = worldId;
            metadata.baseRevision = _baseVisualRevision;
            metadata.baseTerrainVersion = _terrainManifest.terrainVersion;
            metadata.seed = _terrainManifest.seed;
            metadata.width = _terrainManifest.width;
            metadata.height = _terrainManifest.height;
            metadata.columns = VisualResolution;
            metadata.rows = VisualResolution;
            metadata.contentHash = _contentHash;
            metadata.rawAssetPath = RawAssetPath;
            metadata.parametersJson = ParametersJson();
            EditorUtility.SetDirty(metadata);
            AssetDatabase.SaveAssets();
            AssetDatabase.Refresh();
            _status = "Borrador local guardado en " + RawAssetPath + ".";
            Repaint();
        }

        private void BeginPublish()
        {
            if (_generatedHeights == null || _terrainManifest == null || string.IsNullOrWhiteSpace(adminSecret)) return;
            SaveDraft();
            var path = apiUrl.TrimEnd('/') + "/world/admin/visual-terrain/" + Uri.EscapeDataString(worldId) + "/apply";
            var raw = File.ReadAllBytes(RawAssetPath);
            var request = new UnityWebRequest(path, "POST")
            {
                uploadHandler = new UploadHandlerRaw(raw),
                downloadHandler = new DownloadHandlerBuffer(),
                timeout = 120,
            };
            request.SetRequestHeader("Content-Type", "application/vnd.etheria.world-heightmap; charset=binary");
            request.SetRequestHeader("x-admin-secret", adminSecret);
            request.SetRequestHeader("x-etheria-base-revision", _baseVisualRevision.ToString());
            request.SetRequestHeader("x-etheria-base-terrain-version", _terrainManifest.terrainVersion);
            request.SetRequestHeader("x-etheria-terrain-seed", _terrainManifest.seed.ToString());
            request.SetRequestHeader("x-etheria-heightmap-sha256", _contentHash);
            request.SetRequestHeader("x-etheria-generator-version", "etheria-heightmap-designer-v1");
            request.SetRequestHeader("x-etheria-generator-parameters", ParametersJson());
            _request = request;
            _requestCompleted = null;
            _publishing = true;
            _status = "Publicando el heightmap validado…";
            _error = "";
            request.SendWebRequest();
        }

        private void FinishPublish()
        {
            _publishing = false;
            var response = new Response(_request);
            _request.Dispose(); _request = null;
            if (!response.success) { _error = "No se pudo aplicar: " + response.message; return; }
            _status = "Heightmap publicado. Volvé a entrar al mapa para cargar la revisión activa.";
            var result = JsonUtility.FromJson<ApplyResponse>(response.text);
            if (result != null && result.ok)
            {
                _baseVisualRevision = result.revision;
                _visualVersion = result.version;
            }
            adminSecret = "";
            Repaint();
        }

        private string ParametersJson() => JsonUtility.ToJson(new GeneratorParameters
        {
            hillDetail = hillDetail,
            ridgeStrength = ridgeStrength,
            domainWarp = domainWarp,
            hydraulicDroplets = hydraulicDroplets,
            thermalPasses = thermalPasses,
            source = "EWC1 upsample + deterministic noise + hydraulic/thermal erosion",
        });

        private void SendGet(string path, Action<Response> completed)
        {
            var request = UnityWebRequest.Get(apiUrl.TrimEnd('/') + path);
            request.timeout = 25;
            _request = request;
            _requestCompleted = completed;
            request.SendWebRequest();
        }

        private void SendGetBytes(string path, Action<Response> completed)
        {
            var request = UnityWebRequest.Get(apiUrl.TrimEnd('/') + path);
            request.timeout = 25;
            _request = request;
            _requestCompleted = completed;
            request.SendWebRequest();
        }

        private void FinishGetRequest()
        {
            var request = _request;
            var completed = _requestCompleted;
            if (request == null) return;
            _request = null;
            _requestCompleted = null;
            var response = new Response(request);
            request.Dispose();
            completed?.Invoke(response);
            Repaint();
        }

        private void CancelWork()
        {
            _loadingBase = false; _generating = false; _publishing = false;
            _chunkQueue?.Clear();
            CancelRequest();
            EditorUtility.ClearProgressBar();
        }

        private void CancelRequest()
        {
            _requestCompleted = null;
            if (_request == null) return;
            _request.Abort(); _request.Dispose(); _request = null;
        }

        private void Fail(string message)
        {
            _loadingBase = false; _generating = false; _publishing = false;
            CancelRequest(); EditorUtility.ClearProgressBar(); _error = message; Repaint();
        }

        private static void EnsureAssetFolder()
        {
            if (!AssetDatabase.IsValidFolder("Assets/_Etheria/Art/WorldMap")) AssetDatabase.CreateFolder("Assets/_Etheria/Art", "WorldMap");
            if (!AssetDatabase.IsValidFolder(OutputFolder)) AssetDatabase.CreateFolder("Assets/_Etheria/Art/WorldMap", "Generated");
        }

        private static float Fbm(float x, float y, uint seed)
        {
            var value = 0f; var amplitude = 0.5f; var total = 0f;
            for (var octave = 0; octave < 4; octave++)
            {
                value += Noise(x, y, seed + (uint)octave * 0x9e3779b9u) * amplitude;
                total += amplitude; amplitude *= 0.5f; x *= 2.03f; y *= 2.03f;
            }
            return value / total;
        }

        private static float Noise(float x, float y, uint seed)
        {
            var ix = Mathf.FloorToInt(x); var iy = Mathf.FloorToInt(y);
            var fx = x - ix; var fy = y - iy;
            fx = fx * fx * (3f - 2f * fx); fy = fy * fy * (3f - 2f * fy);
            var a = Hash(ix, iy, seed); var b = Hash(ix + 1, iy, seed);
            var c = Hash(ix, iy + 1, seed); var d = Hash(ix + 1, iy + 1, seed);
            return Mathf.Lerp(Mathf.Lerp(a, b, fx), Mathf.Lerp(c, d, fx), fy);
        }

        private static float Hash(int x, int y, uint seed)
        {
            unchecked
            {
                uint h = seed ^ (uint)x * 0x8da6b343u ^ (uint)y * 0xd8163841u;
                h ^= h >> 16; h *= 0x7feb352du; h ^= h >> 15; h *= 0x846ca68bu; h ^= h >> 16;
                return h / 4294967295f;
            }
        }

        private static uint Next(ref uint state)
        {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5;
            return state;
        }

        private sealed class Response
        {
            public readonly bool success; public readonly long status; public readonly string message; public readonly string text; public readonly byte[] bytes;
            public Response(UnityWebRequest request)
            {
                status = request.responseCode; success = request.result == UnityWebRequest.Result.Success;
                message = success ? "HTTP " + status : "HTTP " + status + " · " + request.error + " · " + (request.downloadHandler?.text ?? "");
                text = request.downloadHandler?.text ?? ""; bytes = request.downloadHandler?.data ?? Array.Empty<byte>();
            }
        }

        [Serializable] private sealed class GeneratorParameters
        {
            public float hillDetail, ridgeStrength, domainWarp; public int hydraulicDroplets, thermalPasses; public string source;
        }
        [Serializable] private sealed class ApplyResponse { public bool ok; public int revision; public string version; }
    }

    public sealed class WorldVisualTerrainMetadata : ScriptableObject
    {
        public string worldId;
        public int baseRevision;
        public string baseTerrainVersion;
        public uint seed;
        public int width, height, columns, rows;
        public string contentHash;
        public string rawAssetPath;
        [TextArea] public string parametersJson;
    }
}
#endif
