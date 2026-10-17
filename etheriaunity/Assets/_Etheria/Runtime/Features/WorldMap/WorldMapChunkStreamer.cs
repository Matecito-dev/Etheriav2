using System;
using System.Collections.Generic;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Manifest-driven EWC1 streamer with view prioritization and a bounded active chunk cache.</summary>
    [DisallowMultipleComponent]
    public sealed class WorldMapChunkStreamer : MonoBehaviour
    {
        private const int MaxConcurrentRequests = 3;
        private const int MaxIntegrationsPerFrame = 1;
        private const int MaxCachedChunks = 80;
        private const float PrefetchChunkCount = 0.65f;

        [SerializeField] private Transform chunkRoot;
        [SerializeField] private Material groundMaterial;
        [SerializeField] private Material[] terrainMaterials = Array.Empty<Material>();
        [SerializeField] private Material waterMaterial;

        private readonly Dictionary<string, DesiredChunk> _desired = new Dictionary<string, DesiredChunk>();
        private readonly Dictionary<string, ChunkInstance> _chunks = new Dictionary<string, ChunkInstance>();
        private readonly HashSet<string> _inFlight = new HashSet<string>();
        private readonly Dictionary<string, float> _retryAfter = new Dictionary<string, float>();
        private readonly List<ChunkRequest> _pending = new List<ChunkRequest>();
        private readonly Queue<ReadyChunk> _ready = new Queue<ReadyChunk>();
        private WorldTerrainApi _terrainApi;
        private WorldTerrainManifestDto _manifest;
        private WorldVisualTerrainManifestDto _visualManifest;
        private Camera _camera;
        private Action<string, bool> _status;
        private int _activeRequests;
        private int _requestEpoch;
        private int _lod;
        private float _nextPruneAt;
        private bool _refreshingManifest;
        private RectBounds _lastBounds;
        private float _lastZoom;
        private int _integratedTotal;
        private int _cacheHits;

        public event Action TerrainUpdated;
        public event Action ManifestUpdated;

        public int ActiveChunkCount => _chunks.Count;
        public int IntegratedChunkCount => _integratedTotal;
        public int CacheHitCount => _cacheHits;
        public WorldTerrainManifestDto Manifest => _manifest;

        public void Configure(WorldTerrainApi terrainApi, WorldTerrainManifestDto manifest, Camera camera, Action<string, bool> status,
            WorldVisualTerrainManifestDto visualManifest = null)
        {
            foreach (var existing in _chunks.Values) DestroyChunk(existing);
            _chunks.Clear();
            _terrainApi = terrainApi;
            _manifest = manifest;
            _visualManifest = visualManifest;
            _camera = camera;
            _status = status;
            if (chunkRoot == null) chunkRoot = transform;
            EnsureMaterials();
            _desired.Clear();
            _pending.Clear();
            _ready.Clear();
            _inFlight.Clear();
            _retryAfter.Clear();
            _activeRequests = 0;
            _requestEpoch++;
        }

        public void SetViewport(RectBounds bounds, float zoom)
        {
            if (_manifest == null) return;
            _lastBounds = bounds;
            _lastZoom = zoom;
            var nextLod = SelectLod(zoom);
            var cellsPerWorldX = _manifest.width / Mathf.Max(1f, _manifest.cols - 1f);
            var cellsPerWorldY = _manifest.height / Mathf.Max(1f, _manifest.rows - 1f);
            var padX = _manifest.chunkCells * cellsPerWorldX * PrefetchChunkCount;
            var padY = _manifest.chunkCells * cellsPerWorldY * PrefetchChunkCount;
            var expanded = new RectBounds(
                Mathf.Max(-_manifest.width * 0.5f, bounds.MinX - padX),
                Mathf.Max(-_manifest.height * 0.5f, bounds.MinY - padY),
                Mathf.Min(_manifest.width * 0.5f, bounds.MaxX + padX),
                Mathf.Min(_manifest.height * 0.5f, bounds.MaxY + padY));
            WorldMapCoordinateMapper.GetVisibleChunkBounds(new Rect(expanded.MinX, expanded.MinY,
                    expanded.MaxX - expanded.MinX, expanded.MaxY - expanded.MinY), _manifest.cols, _manifest.rows,
                _manifest.chunkCells, _manifest.width, _manifest.height, out var minChunkX, out var minChunkY,
                out var maxChunkX, out var maxChunkY);

            var lodChanged = nextLod != _lod;
            _lod = nextLod;
            var nextDesired = new Dictionary<string, DesiredChunk>();
            var center = new Vector2((bounds.MinX + bounds.MaxX) * 0.5f, (bounds.MinY + bounds.MaxY) * 0.5f);
            for (var y = minChunkY; y <= maxChunkY; y++)
            for (var x = minChunkX; x <= maxChunkX; x++)
            {
                var key = CoordKey(x, y);
                var position = ChunkCenter(x, y);
                nextDesired[key] = new DesiredChunk(x, y, _lod, (position - center).sqrMagnitude);
            }

            if (lodChanged) InvalidateInflightRequests();
            _desired.Clear();
            foreach (var pair in nextDesired) _desired.Add(pair.Key, pair.Value);
            RebuildPending();

            foreach (var pair in _chunks)
            {
                var wanted = _desired.TryGetValue(pair.Key, out var desired) && desired.Lod == pair.Value.Lod;
                pair.Value.Root.SetActive(wanted);
                if (wanted) pair.Value.LastVisibleAt = Time.unscaledTime;
            }
        }

        private void Update()
        {
            if (HasExpiredRetry()) RebuildPending();
            IntegrateReadyChunks();
            PumpRequests();
            if (Time.unscaledTime >= _nextPruneAt)
            {
                _nextPruneAt = Time.unscaledTime + 2f;
                PruneCache();
            }
        }

        private int SelectLod(float zoom)
        {
            if (_manifest.supportedLodSteps == null || _manifest.supportedLodSteps.Length == 0) return 1;
            // LOD 4 is used for the server's coarse overview; LOD 1 only near the ground.
            var desired = zoom < 0.075f ? 4 : zoom < 0.72f ? 2 : 1;
            var best = _manifest.supportedLodSteps[0];
            foreach (var step in _manifest.supportedLodSteps)
                if (step <= desired && step >= best) best = step;
            return best;
        }

        private void RebuildPending()
        {
            _pending.Clear();
            foreach (var item in _desired)
            {
                if (_chunks.TryGetValue(item.Key, out var active) && active.Lod == item.Value.Lod)
                {
                    active.LastVisibleAt = Time.unscaledTime;
                    active.Root.SetActive(true);
                    _cacheHits++;
                    continue;
                }
                if (_inFlight.Contains(item.Key)) continue;
                if (_retryAfter.TryGetValue(item.Key, out var retryTime))
                {
                    if (Time.unscaledTime < retryTime) continue;
                    _retryAfter.Remove(item.Key);
                }
                _pending.Add(new ChunkRequest(item.Value.X, item.Value.Y, item.Value.Lod, item.Value.DistanceSquared));
            }
            _pending.Sort((a, b) => a.DistanceSquared.CompareTo(b.DistanceSquared));
        }

        private bool HasExpiredRetry()
        {
            foreach (var item in _retryAfter)
                if (Time.unscaledTime >= item.Value) return true;
            return false;
        }

        private void PumpRequests()
        {
            while (_activeRequests < MaxConcurrentRequests && _pending.Count > 0)
            {
                var request = _pending[0];
                _pending.RemoveAt(0);
                var key = CoordKey(request.X, request.Y);
                if (!_desired.TryGetValue(key, out var desired) || desired.Lod != request.Lod || _terrainApi == null) continue;
                _inFlight.Add(key);
                _activeRequests++;
                var epoch = _requestEpoch;
                _terrainApi.LoadChunk(_manifest, request.X, request.Y, request.Lod, (data, error) =>
                {
                    // Reconfigured views invalidate the whole request generation. A stale
                    // callback must not remove a newer request with the same chunk key.
                    if (epoch != _requestEpoch) return;
                    _inFlight.Remove(key);
                    _activeRequests = Mathf.Max(0, _activeRequests - 1);
                    if (!_desired.TryGetValue(key, out var current) || current.Lod != request.Lod)
                    {
                        RebuildPending();
                        return;
                    }
                    if (data == null)
                    {
                        _retryAfter[key] = Time.unscaledTime + 3f;
                        _status?.Invoke("No se pudo cargar el chunk " + request.X + "," + request.Y + ": " + error, true);
                        if (error != null && (error.IndexOf("TERRAIN_VERSION_STALE", StringComparison.OrdinalIgnoreCase) >= 0 ||
                                              error.IndexOf("TERRAIN_VERSION", StringComparison.OrdinalIgnoreCase) >= 0))
                            RefreshManifest();
                        RebuildPending();
                        return;
                    }
                    _retryAfter.Remove(key);
                    if (_visualManifest == null)
                    {
                        _ready.Enqueue(new ReadyChunk(key, data, null, request.Lod));
                        return;
                    }
                    var visualManifest = _visualManifest;
                    _terrainApi.LoadVisualChunk(visualManifest, request.X, request.Y, request.Lod, (visual, visualError) =>
                    {
                        if (epoch != _requestEpoch) return;
                        if (!_desired.TryGetValue(key, out var stillWanted) || stillWanted.Lod != request.Lod)
                        {
                            RebuildPending();
                            return;
                        }
                        if (visual == null && visualError != null &&
                            visualError.IndexOf("VISUAL_TERRAIN_VERSION", StringComparison.OrdinalIgnoreCase) >= 0)
                            RefreshVisualManifest();
                        _ready.Enqueue(new ReadyChunk(key, data, visual, request.Lod));
                    });
                });
            }
        }

        public void UpdateVisualManifest(WorldVisualTerrainManifestDto manifest)
        {
            var nextVersion = manifest != null ? manifest.version : "";
            var currentVersion = _visualManifest != null ? _visualManifest.version : "";
            if (nextVersion == currentVersion) return;
            _visualManifest = manifest;
            InvalidateInflightRequests();
            _pending.Clear();
            _ready.Clear();
            _retryAfter.Clear();
            foreach (var entry in _chunks.Values) DestroyChunk(entry);
            _chunks.Clear();
            RebuildPending();
        }

        private void RefreshVisualManifest()
        {
            if (_terrainApi == null || _manifest == null) return;
            _terrainApi.LoadVisualManifest(_manifest.worldId, (next, error) =>
            {
                if (next == null) return;
                UpdateVisualManifest(next);
            });
        }

        public void RefreshManifestIfStale(string observedTerrainVersion)
        {
            if (_manifest == null || string.IsNullOrWhiteSpace(observedTerrainVersion) ||
                observedTerrainVersion == _manifest.terrainVersion) return;
            RefreshManifest(observedTerrainVersion);
        }

        private void RefreshManifest(string observedTerrainVersion = null)
        {
            if (_refreshingManifest || _terrainApi == null || _manifest == null) return;
            _refreshingManifest = true;
            _terrainApi.LoadManifest(_manifest.worldId, (next, error) =>
            {
                _refreshingManifest = false;
                if (next == null)
                {
                    _status?.Invoke("El terreno quedó desactualizado y no se pudo renovar su manifiesto: " + error, true);
                    return;
                }
                if (next.terrainVersion == _manifest.terrainVersion)
                {
                    _status?.Invoke(string.IsNullOrWhiteSpace(observedTerrainVersion)
                        ? "Se confirmó la revisión actual del terreno."
                        : "Se confirmó el manifiesto; el mapa volverá a consultar las entidades para sincronizarse.", false);
                    return;
                }
                _manifest = next;
                InvalidateInflightRequests();
                _pending.Clear();
                _ready.Clear();
                _retryAfter.Clear();
                foreach (var entry in _chunks.Values) DestroyChunk(entry);
                _chunks.Clear();
                SetViewport(_lastBounds, _lastZoom);
                ManifestUpdated?.Invoke();
                TerrainUpdated?.Invoke();
            });
        }

        private void InvalidateInflightRequests()
        {
            _requestEpoch++;
            _inFlight.Clear();
            _activeRequests = 0;
        }

        private void IntegrateReadyChunks()
        {
            for (var i = 0; i < MaxIntegrationsPerFrame && _ready.Count > 0; i++)
            {
                var ready = _ready.Dequeue();
                if (!_desired.TryGetValue(ready.Key, out var desired) || desired.Lod != ready.Lod) continue;
                var meshes = Ewc1TerrainMeshBuilder.Build(ready.Data);
                if (meshes == null) continue;
                if (ready.Visual != null)
                {
                    var visualGround = WorldVisualHeightmapMeshBuilder.Build(ready.Data, ready.Visual);
                    if (visualGround != null)
                    {
                        if (meshes.Ground != null) Destroy(meshes.Ground);
                        meshes.Ground = visualGround;
                    }
                }
                ReplaceChunk(ready.Key, ready.Data.ChunkX, ready.Data.ChunkY, ready.Lod, ready.Data, ready.Visual, meshes);
                _integratedTotal++;
                TerrainUpdated?.Invoke();
            }
        }

        private void ReplaceChunk(string key, int x, int y, int lod, TerrainChunkData data,
            WorldVisualHeightmapChunkData visual, TerrainMeshPair meshes)
        {
            if (_chunks.TryGetValue(key, out var existing)) DestroyChunk(existing);
            var root = new GameObject("Terrain chunk " + x + "," + y + " · LOD " + lod);
            root.transform.SetParent(chunkRoot, false);
            var ground = CreateMeshObject(root.transform, visual != null ? "Smooth heightmap ground" : "Smooth EWC1 fallback ground", meshes.Ground, terrainMaterials);
            var water = CreateMeshObject(root.transform, "Water", meshes.Water, waterMaterial);
            water.SetActive(meshes.Water != null && meshes.Water.vertexCount > 0);
            _chunks[key] = new ChunkInstance(root, meshes, data, visual, lod, Time.unscaledTime);
        }

        public bool TrySampleHeight(float worldX, float worldY, out float height)
        {
            return TrySample(worldX, worldY, out _, out _, out height, out _);
        }

        public bool TrySampleClimate(float worldX, float worldY, out byte biome, out float moisture,
            out float height, out float hydrology)
        {
            return TrySample(worldX, worldY, out biome, out moisture, out height, out hydrology);
        }

        private bool TrySample(float worldX, float worldY, out byte biome, out float moisture,
            out float height, out float hydrology)
        {
            biome = 0;
            moisture = 0.5f;
            height = 0f;
            hydrology = 0f;
            if (_manifest == null) return false;
            var cell = WorldMapCoordinateMapper.StrategicToCell(worldX, worldY, _manifest.cols, _manifest.rows, _manifest.width, _manifest.height);
            var key = CoordKey(cell.x / _manifest.chunkCells, cell.y / _manifest.chunkCells);
            if (!_chunks.TryGetValue(key, out var chunk) || chunk.Data == null) return false;
            var data = chunk.Data;
            if (chunk.Visual != null && WorldVisualHeightmapMeshBuilder.TrySample(chunk.Visual, worldX, worldY, out height))
            {
                var visualCellX = Mathf.RoundToInt((worldX + _manifest.width * 0.5f) / _manifest.width * (_manifest.cols - 1));
                var visualCellY = Mathf.RoundToInt((worldY + _manifest.height * 0.5f) / _manifest.height * (_manifest.rows - 1));
                var visualColumn = ClosestSample(data.SampleColumnCoordinates, visualCellX);
                var visualRow = ClosestSample(data.SampleRowCoordinates, visualCellY);
                var visualIndex = data.SampleIndex(visualColumn, visualRow);
                biome = data.BiomeCodes[visualIndex];
                moisture = data.Moisture[visualIndex] / 255f;
                var riverValue = data.RiverFlow != null && visualIndex < data.RiverFlow.Length ? data.RiverFlow[visualIndex] / 255f : 0f;
                var lakeValue = data.LakeMask != null && visualIndex < data.LakeMask.Length && data.LakeMask[visualIndex] > 0 ? 1f : 0f;
                hydrology = Mathf.Max(riverValue, lakeValue);
                return true;
            }
            var sampleColumn = ClosestSample(data.SampleColumnCoordinates, cell.x);
            var sampleRow = ClosestSample(data.SampleRowCoordinates, cell.y);
            var index = data.SampleIndex(sampleColumn, sampleRow);
            if (data.Heights == null || data.BiomeCodes == null || data.Moisture == null ||
                index < 0 || index >= data.Heights.Length || index >= data.BiomeCodes.Length || index >= data.Moisture.Length)
                return false;
            biome = data.BiomeCodes[index];
            moisture = data.Moisture[index] / 255f;
            height = Ewc1TerrainMeshBuilder.QuantizeHeight(data.Heights[index]);
            var river = data.RiverFlow != null && index < data.RiverFlow.Length ? data.RiverFlow[index] / 255f : 0f;
            var lake = data.LakeMask != null && index < data.LakeMask.Length && data.LakeMask[index] > 0 ? 1f : 0f;
            hydrology = Mathf.Max(river, lake);
            return true;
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

        private static GameObject CreateMeshObject(Transform parent, string name, Mesh mesh, Material material)
        {
            return CreateMeshObject(parent, name, mesh, new[] { material });
        }

        private static GameObject CreateMeshObject(Transform parent, string name, Mesh mesh, Material[] materials)
        {
            var item = new GameObject(name);
            item.transform.SetParent(parent, false);
            var filter = item.AddComponent<MeshFilter>();
            var renderer = item.AddComponent<MeshRenderer>();
            filter.sharedMesh = mesh;
            renderer.sharedMaterials = materials;
            renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;
            renderer.receiveShadows = false;
            return item;
        }

        private void PruneCache()
        {
            if (_chunks.Count <= MaxCachedChunks) return;
            var remove = new List<string>();
            foreach (var entry in _chunks)
                if (!_desired.ContainsKey(entry.Key)) remove.Add(entry.Key);
            remove.Sort((a, b) => _chunks[a].LastVisibleAt.CompareTo(_chunks[b].LastVisibleAt));
            for (var index = 0; _chunks.Count > MaxCachedChunks && index < remove.Count; index++)
            {
                var key = remove[index];
                if (_chunks.TryGetValue(key, out var instance))
                {
                    DestroyChunk(instance);
                    _chunks.Remove(key);
                }
            }
        }

        private void EnsureMaterials()
        {
            var opaque = Shader.Find("Etheria/WorldMap/VertexColor");
            var transparent = Shader.Find("Etheria/WorldMap/VertexColorTransparent");
            if (groundMaterial == null && opaque != null)
                groundMaterial = new Material(opaque) { name = "Runtime World Terrain" };
            if (waterMaterial == null && transparent != null)
                waterMaterial = new Material(transparent) { name = "Runtime World Water" };
            if (groundMaterial == null) groundMaterial = new Material(Shader.Find("Sprites/Default")) { name = "Fallback World Terrain" };
            if (waterMaterial == null) waterMaterial = groundMaterial;
            if (terrainMaterials == null || terrainMaterials.Length != Ewc1TerrainMeshBuilder.GroundMaterialCount)
            {
                terrainMaterials = new Material[Ewc1TerrainMeshBuilder.GroundMaterialCount];
                for (var i = 0; i < terrainMaterials.Length; i++) terrainMaterials[i] = groundMaterial;
            }
        }

        private Vector2 ChunkCenter(int x, int y)
        {
            var col = Mathf.Min(_manifest.cols - 1, x * _manifest.chunkCells + _manifest.chunkCells * 0.5f);
            var row = Mathf.Min(_manifest.rows - 1, y * _manifest.chunkCells + _manifest.chunkCells * 0.5f);
            return new Vector2(col / (_manifest.cols - 1f) * _manifest.width - _manifest.width * 0.5f,
                row / (_manifest.rows - 1f) * _manifest.height - _manifest.height * 0.5f);
        }

        private static string CoordKey(int x, int y) => x + ":" + y;

        private static void DestroyChunk(ChunkInstance instance)
        {
            if (instance == null) return;
            if (instance.Root != null) Destroy(instance.Root);
            if (instance.Meshes != null)
            {
                if (instance.Meshes.Ground != null) Destroy(instance.Meshes.Ground);
                if (instance.Meshes.Water != null) Destroy(instance.Meshes.Water);
            }
        }

        private void OnDestroy()
        {
            foreach (var item in _chunks.Values) DestroyChunk(item);
            _chunks.Clear();
            if (groundMaterial != null && groundMaterial.name == "Runtime World Terrain") Destroy(groundMaterial);
            if (waterMaterial != null && waterMaterial.name == "Runtime World Water") Destroy(waterMaterial);
        }

        private sealed class DesiredChunk
        {
            public readonly int X, Y, Lod; public readonly float DistanceSquared;
            public DesiredChunk(int x, int y, int lod, float distanceSquared) { X = x; Y = y; Lod = lod; DistanceSquared = distanceSquared; }
        }
        private sealed class ChunkInstance
        {
            public readonly GameObject Root; public readonly TerrainMeshPair Meshes; public readonly TerrainChunkData Data; public readonly WorldVisualHeightmapChunkData Visual; public readonly int Lod; public float LastVisibleAt;
            public ChunkInstance(GameObject root, TerrainMeshPair meshes, TerrainChunkData data, WorldVisualHeightmapChunkData visual, int lod, float time) { Root = root; Meshes = meshes; Data = data; Visual = visual; Lod = lod; LastVisibleAt = time; }
        }
        private struct ChunkRequest
        {
            public readonly int X, Y, Lod; public readonly float DistanceSquared;
            public ChunkRequest(int x, int y, int lod, float distanceSquared) { X = x; Y = y; Lod = lod; DistanceSquared = distanceSquared; }
        }
        private struct ReadyChunk
        {
            public readonly string Key; public readonly TerrainChunkData Data; public readonly WorldVisualHeightmapChunkData Visual; public readonly int Lod;
            public ReadyChunk(string key, TerrainChunkData data, WorldVisualHeightmapChunkData visual, int lod) { Key = key; Data = data; Visual = visual; Lod = lod; }
        }
    }
}
