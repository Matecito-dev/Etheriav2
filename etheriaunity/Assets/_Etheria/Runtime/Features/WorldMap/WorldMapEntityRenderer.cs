using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Features.Village;
using Etheria.Runtime.Models;
using UnityEngine;
using UnityEngine.Rendering;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Renders authorized map entities with batched distant proxies and a bounded, animated close-zoom model layer.</summary>
    [DisallowMultipleComponent]
    public sealed class WorldMapEntityRenderer : MonoBehaviour
    {
        private const int MaxCityMarkers = 1500;
        private const int MaxCampMarkers = 1500;
        private const int MaxMovementRoutes = 500;

        [SerializeField] private Transform entityRoot;
        [SerializeField, Min(50f)] private float cityWidth = 220f;
        [SerializeField, Min(30f)] private float campWidth = 110f;
        [SerializeField, Min(100f)] private float clusterWidth = 900f;
        [Header("Imported 3D map markers")]
        [SerializeField] private VillageBuildingCatalog cityBuildingCatalog;
        [SerializeField, Min(1f)] private float cityModelHeight = 600f;
        [SerializeField, Min(1f)] private float campModelHeight = 110f;
        [SerializeField, Min(1f)] private float campClusterModelHeight = 340f;
        [SerializeField, Min(1f)] private float campGuardModelHeight = 86f;
        [SerializeField, Min(1f)] private float marchModelHeight = 170f;
        [SerializeField, Min(1f)] private float minModelPixelHeight = 22f;
        [SerializeField, Min(1f)] private float minCityModelPixelHeight = 8f;
        [SerializeField, Min(1f)] private float minCampModelPixelHeight = 13f;
        [SerializeField, Min(1f)] private float minCampClusterModelPixelHeight = 10f;
        [SerializeField, Min(0f)] private int maxDetailedCityModels = 56;
        [SerializeField, Min(0f)] private int maxDetailedCampModels = 40;
        [SerializeField, Min(0f)] private int maxDetailedCampClusterModels = 24;
        [SerializeField, Min(0f)] private int maxDetailedMarchModels = 24;
        [SerializeField] private float marchModelYawOffset = 180f;
        [Header("Cosmetic animated patrols")]
        [SerializeField] private bool enableCosmeticPatrols = true;
        [SerializeField, Min(0f)] private int maxDetailedCampGuardModels = 12;
        [SerializeField, Min(0f)] private int maxDetailedCityPatrols = 8;
        [SerializeField, Min(0f)] private int maxDetailedCampPatrols = 12;
        [SerializeField, Min(0f)] private float cityPatrolRadius = 210f;
        [SerializeField, Min(0f)] private float campPatrolRadius = 65f;
        [SerializeField, Min(1f)] private float patrolModelHeight = 145f;
        [SerializeField, Min(4f)] private float patrolCycleSeconds = 24f;
        [SerializeField, Min(1f)] private float minPatrolPixelHeight = 5f;
        [SerializeField] private string campModelResource = "WorldMapEntities/KayKitMedievalHex/tent";
        [SerializeField] private string campClusterModelResource = "WorldMapEntities/BarbarianCampCluster";
        [SerializeField] private string campGuardResource = "WorldMapEntities/KayKitAdventurers/Barbarian";
        [SerializeField] private string marchModelResource = "WorldMapEntities/KayKitAdventurers/Knight";

        private readonly List<Target> _targets = new List<Target>();
        private readonly List<WorldMapMovementDto> _movements = new List<WorldMapMovementDto>();
        private readonly List<ModelCandidate> _modelCandidates = new List<ModelCandidate>();
        private readonly List<DetailedMarch> _detailedMarches = new List<DetailedMarch>();
        private readonly List<PatrolRoute> _patrolRoutes = new List<PatrolRoute>();
        private readonly List<PatrolRoute> _detailedPatrols = new List<PatrolRoute>();
        private readonly HashSet<string> _detailedEntityKeys = new HashSet<string>();
        private WorldMapViewportDto _snapshot;
        private WorldMapChunkStreamer _terrain;
        private Camera _camera;
        private string _homeCityId;
        private double _serverClockOffset;
        private float _nextMovementUpdate;
        private float _nextPatrolUpdate;
        private MeshFilter _entityFilter;
        private MeshRenderer _entityRenderer;
        private MeshFilter _movementFilter;
        private MeshRenderer _movementRenderer;
        private Material _entityMaterial;
        private Material _movementMaterial;
        private Mesh _entityMesh;
        private Mesh _movementMesh;
        private WorldMapAssetMarkerPool _entityModelPool;
        private WorldMapAssetMarkerPool _marchModelPool;
        private GameObject _campPrefab;
        private GameObject _campClusterPrefab;
        private GameObject _campGuardPrefab;
        private GameObject _marchPrefab;

        public void Configure(Camera camera, WorldMapChunkStreamer terrain, string homeCityId)
        {
            _camera = camera;
            _terrain = terrain;
            _homeCityId = homeCityId;
            if (entityRoot == null) entityRoot = transform;
            if (_entityModelPool == null) _entityModelPool = new WorldMapAssetMarkerPool(entityRoot, 160);
            if (_marchModelPool == null) _marchModelPool = new WorldMapAssetMarkerPool(entityRoot, 48);
            _campPrefab = Resources.Load<GameObject>(campModelResource);
            _campClusterPrefab = Resources.Load<GameObject>(campClusterModelResource);
            _campGuardPrefab = Resources.Load<GameObject>(campGuardResource);
            _marchPrefab = Resources.Load<GameObject>(marchModelResource);
            EnsureRenderers();
        }

        public void SetSnapshot(WorldMapViewportDto snapshot)
        {
            if (snapshot == null) return;
            _snapshot = snapshot;
            _movements.Clear();
            if (snapshot.movements != null)
                foreach (var movement in snapshot.movements)
                    if (movement != null && _movements.Count < MaxMovementRoutes) _movements.Add(movement);
            if (DateTimeOffset.TryParse(snapshot.serverTime, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var serverTime))
                _serverClockOffset = (serverTime - DateTimeOffset.UtcNow).TotalSeconds;
            RebuildEntities();
            RebuildMovements();
        }

        public bool TrySelect(Vector2 screenPosition, out string detail)
        {
            return TrySelect(screenPosition, out detail, out _);
        }

        public bool TrySelect(Vector2 screenPosition, out string detail, out WorldMapCampDto selectedCamp)
        {
            return TrySelect(screenPosition, out detail, out selectedCamp, out _);
        }

        public bool TrySelect(Vector2 screenPosition, out string detail, out WorldMapCampDto selectedCamp,
            out WorldMapClusterDto selectedCluster)
        {
            detail = null;
            selectedCamp = null;
            selectedCluster = null;
            if (_camera == null || _targets.Count == 0) return false;
            var bestDistance = 34f * 34f;
            Target best = null;
            foreach (var target in _targets)
            {
                var screen = _camera.WorldToScreenPoint(target.Position);
                if (screen.z <= 0f) continue;
                var delta = new Vector2(screen.x, screen.y) - screenPosition;
                var distance = delta.sqrMagnitude;
                if (distance >= bestDistance) continue;
                bestDistance = distance;
                best = target;
            }
            if (best == null) return false;
            detail = best.Detail;
            selectedCamp = best.Camp;
            selectedCluster = best.Cluster;
            return true;
        }

        public void RefreshElevations()
        {
            if (_snapshot == null) return;
            RebuildEntities();
            RebuildMovements();
        }

        private void Update()
        {
            UpdateDetailedMarches();
            UpdateDetailedPatrols();
            if (_movements.Count == 0 || Time.unscaledTime < _nextMovementUpdate) return;
            _nextMovementUpdate = Time.unscaledTime + 0.45f;
            RebuildMovements();
        }

        private void RebuildEntities()
        {
            EnsureRenderers();
            _targets.Clear();
            _modelCandidates.Clear();
            _patrolRoutes.Clear();
            _detailedPatrols.Clear();
            _detailedEntityKeys.Clear();
            var vertices = new List<Vector3>(180_000);
            var colors = new List<Color32>(180_000);
            var triangles = new List<int>(270_000);
            var clusterPresentation = WorldMapClusterPresentation.Build(_snapshot.clusters);
            var displayClusters = clusterPresentation.Clusters;

            if (_snapshot.cities != null)
            {
                var limit = Mathf.Min(_snapshot.cities.Length, MaxCityMarkers);
                for (var i = 0; i < limit; i++)
                {
                    var city = _snapshot.cities[i];
                    if (city == null || string.IsNullOrWhiteSpace(city.id)) continue;
                    var isHome = city.id == _homeCityId;
                    var pos = WorldMapCoordinateMapper.StrategicToWorld(city.posX, city.posY, TerrainHeight(city.posX, city.posY));
                    var width = cityWidth * (isHome ? 1.18f : 1f);
                    var color = isHome ? new Color32(255, 211, 91, 255) : RaceColor(city.race);
                    if (TryResolveCityModel(city, out var cityModel))
                        AddModelCandidate("city:" + city.id, cityModel, pos, cityModelHeight * (isHome ? 1.08f : 1f), StableYaw(city.id), ModelKind.City);
                    if (enableCosmeticPatrols && _marchPrefab != null)
                        AddPatrolCandidate("city-patrol:" + city.id, _marchPrefab, pos, cityPatrolRadius,
                            patrolModelHeight, ModelKind.CityPatrol);
                    var alliance = string.IsNullOrWhiteSpace(city.allianceTag) ? city.allianceName : "[" + city.allianceTag + "]";
                    _targets.Add(new Target(city.id, pos + Vector3.up * width * 0.9f,
                        (isHome ? "Tu ciudad · " : "Ciudad · ") + (city.name ?? "Sin nombre") +
                        (string.IsNullOrWhiteSpace(alliance) ? "" : " · " + alliance) + " · poder " + city.power.ToString("N0")));
                }
            }

            if (_snapshot.barbarianCamps != null)
            {
                var limit = Mathf.Min(_snapshot.barbarianCamps.Length, MaxCampMarkers);
                for (var i = 0; i < limit; i++)
                {
                    var camp = _snapshot.barbarianCamps[i];
                    if (camp == null || string.IsNullOrWhiteSpace(camp.id)) continue;
                    var pos = WorldMapCoordinateMapper.StrategicToWorld(camp.posX, camp.posY, TerrainHeight(camp.posX, camp.posY));
                    var levelScale = Mathf.Clamp(0.72f + camp.level * 0.025f, 0.72f, 1.45f);
                    if (_campPrefab != null)
                        AddModelCandidate("camp:" + camp.id, _campPrefab, pos, campModelHeight * levelScale, StableYaw(camp.id), ModelKind.Camp);
                    if (_campGuardPrefab != null)
                    {
                        var guardPos = pos + new Vector3(campModelHeight * 0.30f, 0f, campModelHeight * 0.24f);
                        AddModelCandidate("camp-guard:" + camp.id, _campGuardPrefab, guardPos,
                            campGuardModelHeight * Mathf.Clamp(levelScale, 0.85f, 1.25f), StableYaw(camp.id + ":guard"), ModelKind.CampGuard);
                        if (enableCosmeticPatrols)
                            AddPatrolCandidate("camp-patrol:" + camp.id, _campGuardPrefab, pos, campPatrolRadius,
                                patrolModelHeight * Mathf.Clamp(levelScale, 0.85f, 1.2f), ModelKind.CampPatrol);
                    }
                    _targets.Add(new Target(camp.id, pos + Vector3.up * campWidth * 0.5f,
                        "Campamento bárbaro · nivel " + camp.level + " · " + (camp.archetype ?? "neutral"), camp));
                }
            }

            if (displayClusters != null)
            {
                foreach (var cluster in displayClusters)
                {
                    if (cluster == null) continue;
                    var pos = WorldMapCoordinateMapper.StrategicToWorld(cluster.posX, cluster.posY, TerrainHeight(cluster.posX, cluster.posY));
                    if (cluster.cityCount > 0 && cityBuildingCatalog != null &&
                        cityBuildingCatalog.TryResolve("WORLD_MAP_CASTLE", "HUMAN", 1, out var groupCastle))
                    {
                        var cityHeight = cityModelHeight * Mathf.Clamp(1.08f + Mathf.Log10(cluster.cityCount) * 0.12f, 1.08f, 1.55f);
                        AddModelCandidate("city-cluster:" + cluster.id, groupCastle, pos, cityHeight,
                            StableYaw(cluster.id), ModelKind.CityCluster);
                    }
                    if (cluster.campCount > 0 && (_campClusterPrefab != null || _campPrefab != null))
                    {
                        var campPosition = CampClusterVisualPosition(cluster, pos);
                        var markerHeight = campClusterModelHeight * Mathf.Clamp(1.0f + Mathf.Log10(cluster.campCount) * 0.14f, 1.0f, 1.45f);
                        AddModelCandidate("camp-cluster:" + cluster.id, _campClusterPrefab != null ? _campClusterPrefab : _campPrefab,
                            campPosition, markerHeight, StableYaw(cluster.id), ModelKind.CampCluster);
                    }
                }
            }

            var animationScale = AnimatedModelBudgetScale();
            var campGuardBudget = Mathf.RoundToInt(maxDetailedCampGuardModels * animationScale);
            var cityPatrolBudget = Mathf.RoundToInt(maxDetailedCityPatrols * animationScale);
            var campPatrolBudget = Mathf.RoundToInt(maxDetailedCampPatrols * animationScale);
            SelectDetailedModels(_modelCandidates,
                maxDetailedCityModels + maxDetailedCampModels + maxDetailedCampClusterModels + cityPatrolBudget + campPatrolBudget,
                _entityModelPool, _detailedEntityKeys, maxDetailedCityModels, maxDetailedCampModels,
                maxDetailedCampClusterModels, campGuardBudget, cityPatrolBudget, campPatrolBudget);
            foreach (var patrol in _patrolRoutes)
                if (_detailedEntityKeys.Contains(patrol.Key)) _detailedPatrols.Add(patrol);

            if (_snapshot.cities != null)
            {
                var limit = Mathf.Min(_snapshot.cities.Length, MaxCityMarkers);
                for (var i = 0; i < limit; i++)
                {
                    var city = _snapshot.cities[i];
                    if (city == null || string.IsNullOrWhiteSpace(city.id) || _detailedEntityKeys.Contains("city:" + city.id)) continue;
                    var isHome = city.id == _homeCityId;
                    var pos = WorldMapCoordinateMapper.StrategicToWorld(city.posX, city.posY, TerrainHeight(city.posX, city.posY) + 18f);
                    AppendCity(vertices, colors, triangles, pos, cityWidth * (isHome ? 1.18f : 1f),
                        isHome ? new Color32(255, 211, 91, 255) : RaceColor(city.race));
                }
            }

            if (_snapshot.barbarianCamps != null)
            {
                var limit = Mathf.Min(_snapshot.barbarianCamps.Length, MaxCampMarkers);
                for (var i = 0; i < limit; i++)
                {
                    var camp = _snapshot.barbarianCamps[i];
                    if (camp == null || string.IsNullOrWhiteSpace(camp.id)) continue;
                    var pos = WorldMapCoordinateMapper.StrategicToWorld(camp.posX, camp.posY, TerrainHeight(camp.posX, camp.posY) + 12f);
                    var levelScale = Mathf.Clamp(0.72f + camp.level * 0.025f, 0.72f, 1.45f);
                    var detailedTent = _detailedEntityKeys.Contains("camp:" + camp.id);
                    var detailedGuard = _detailedEntityKeys.Contains("camp-guard:" + camp.id);
                    AppendCamp(vertices, colors, triangles, pos, campWidth * levelScale,
                        camp.level >= 20 ? new Color32(166, 67, 43, 255) : new Color32(156, 111, 61, 255),
                        includeTents: !detailedTent, includeGuard: !detailedGuard);
                }
            }

            if (displayClusters != null)
            {
                foreach (var cluster in displayClusters)
                {
                    if (cluster == null) continue;
                    var pos = WorldMapCoordinateMapper.StrategicToWorld(cluster.posX, cluster.posY, TerrainHeight(cluster.posX, cluster.posY) + 10f);
                    var count = Mathf.Max(1, cluster.cityCount + cluster.campCount);
                    var width = clusterWidth * Mathf.Clamp(0.8f + Mathf.Log10(count) * 0.22f, 0.8f, 1.75f);
                    if (cluster.cityCount > 0 && !_detailedEntityKeys.Contains("city-cluster:" + cluster.id))
                        AppendCluster(vertices, colors, triangles, pos, width, new Color32(227, 181, 72, 255));
                    if (cluster.campCount > 0 && !_detailedEntityKeys.Contains("camp-cluster:" + cluster.id))
                    {
                        var campPosition = CampClusterVisualPosition(cluster, pos);
                        var campClusterWidth = Mathf.Clamp(420f + Mathf.Log10(cluster.campCount) * 125f, 420f, 980f);
                        AppendCampCluster(vertices, colors, triangles, campPosition, campClusterWidth, new Color32(156, 111, 61, 255));
                    }
                    var targetHeight = Mathf.Max(width, cluster.campCount > 0 ? campClusterModelHeight * 1.45f : 0f);
                    var targetPosition = cluster.cityCount > 0 && cluster.campCount > 0
                        ? Vector3.Lerp(pos, CampClusterVisualPosition(cluster, pos), 0.5f)
                        : cluster.campCount > 0 ? CampClusterVisualPosition(cluster, pos) : pos;
                    _targets.Add(new Target(cluster.id, targetPosition + Vector3.up * targetHeight,
                        "Sector · " + cluster.cityCount + " ciudades · " + cluster.campCount + " campamentos · poder " + cluster.totalPower.ToString("N0"),
                        cluster: cluster));
                }
            }

            SetMesh(_entityFilter, ref _entityMesh, vertices, colors, triangles);
        }

        private bool TryResolveCityModel(WorldMapCityDto city, out GameObject model)
        {
            model = null;
            if (cityBuildingCatalog == null) return false;
            // Map markers use the dedicated castle entry so city identity stays readable
            // without reusing the full-size village Town Hall model.
            return cityBuildingCatalog.TryResolve("WORLD_MAP_CASTLE", city.race, 1, out model)
                || cityBuildingCatalog.TryResolve("TOWN_HALL", city.race, 1, out model);
        }

        private void AddModelCandidate(string key, GameObject prefab, Vector3 position, float height, float yaw, ModelKind kind,
            float minimumPixelHeightOverride = -1f)
        {
            var defaultMinimumPixelHeight = kind == ModelKind.City || kind == ModelKind.CityCluster
                ? minCityModelPixelHeight
                : kind == ModelKind.CampCluster ? minCampClusterModelPixelHeight : minCampModelPixelHeight;
            var resolvedMinimumPixelHeight = minimumPixelHeightOverride > 0f ? minimumPixelHeightOverride : defaultMinimumPixelHeight;
            if (prefab == null || !IsModelLargeEnoughOnScreen(position, height, resolvedMinimumPixelHeight, out var pixelHeight)) return;
            _modelCandidates.Add(new ModelCandidate(key, prefab, position, height, yaw, pixelHeight, kind));
        }

        private void AddPatrolCandidate(string key, GameObject prefab, Vector3 center, float radius, float height, ModelKind kind)
        {
            if (prefab == null || string.IsNullOrWhiteSpace(key)) return;
            var phase = StableAnimationPhase(key);
            var angle = phase * Mathf.PI * 2f;
            var position = PatrolPoint(center, radius, angle);
            var yaw = Quaternion.LookRotation(new Vector3(-Mathf.Sin(angle), 0f, Mathf.Cos(angle)), Vector3.up).eulerAngles.y
                      + marchModelYawOffset;
            var candidateCount = _modelCandidates.Count;
            AddModelCandidate(key, prefab, position, height, yaw, kind, minPatrolPixelHeight);
            if (_modelCandidates.Count == candidateCount) return;
            _patrolRoutes.Add(new PatrolRoute(key, center, radius, height, phase));
        }

        private Vector3 PatrolPoint(Vector3 center, float radius, float angle)
        {
            var x = center.x + Mathf.Cos(angle) * radius;
            var z = center.z + Mathf.Sin(angle) * radius;
            var y = _terrain != null && _terrain.TrySampleHeight(x, z, out var sampledHeight) ? sampledHeight : center.y;
            return new Vector3(x, y, z);
        }

        private static float AnimatedModelBudgetScale()
        {
            var profile = Etheria.Runtime.WorldPresentation.EtheriaGraphicsQuality.Current;
            if (profile == null) return 0.55f;
            switch (profile.Tier)
            {
                case Etheria.Runtime.WorldPresentation.EtheriaGraphicsTier.Performance: return 0.4f;
                case Etheria.Runtime.WorldPresentation.EtheriaGraphicsTier.Balanced: return 0.7f;
                default: return 1f;
            }
        }

        private bool IsModelLargeEnoughOnScreen(Vector3 position, float height, out float pixelHeight)
        {
            return IsModelLargeEnoughOnScreen(position, height, minModelPixelHeight, out pixelHeight);
        }

        private bool IsModelLargeEnoughOnScreen(Vector3 position, float height, float minimumPixelHeight, out float pixelHeight)
        {
            pixelHeight = 0f;
            if (_camera == null || height <= 0f) return false;
            var pivot = position + Vector3.up * (height * 0.5f);
            var viewport = _camera.WorldToViewportPoint(pivot);
            if (viewport.z <= 0f || viewport.x < -0.08f || viewport.x > 1.08f || viewport.y < -0.08f || viewport.y > 1.08f)
                return false;
            var bottom = _camera.WorldToScreenPoint(position);
            var top = _camera.WorldToScreenPoint(position + Vector3.up * height);
            pixelHeight = Vector2.Distance(new Vector2(bottom.x, bottom.y), new Vector2(top.x, top.y));
            return pixelHeight >= minimumPixelHeight;
        }

        private void SelectDetailedModels(List<ModelCandidate> candidates, int candidateLimit,
            WorldMapAssetMarkerPool pool, HashSet<string> selected, int cityLimit, int campLimit, int clusterLimit = 0,
            int campGuardLimit = int.MaxValue, int cityPatrolLimit = int.MaxValue, int campPatrolLimit = int.MaxValue)
        {
            selected.Clear();
            if (pool == null) return;
            candidates.Sort((a, b) => b.PixelHeight.CompareTo(a.PixelHeight));
            pool.BeginFrame();
            var cities = 0;
            var camps = 0;
            var campClusters = 0;
            var campGuards = 0;
            var cityPatrols = 0;
            var campPatrols = 0;
            var selectedCount = 0;
            foreach (var candidate in candidates)
            {
                if (selectedCount >= candidateLimit) break;
                var cityKind = candidate.Kind == ModelKind.City || candidate.Kind == ModelKind.CityCluster;
                if (cityKind && cities >= cityLimit) continue;
                if (candidate.Kind == ModelKind.CampCluster && campClusters >= clusterLimit) continue;
                var campModelKind = candidate.Kind == ModelKind.Camp || candidate.Kind == ModelKind.CampGuard;
                if (campModelKind && camps >= campLimit) continue;
                if (candidate.Kind == ModelKind.CampGuard && campGuards >= campGuardLimit) continue;
                if (candidate.Kind == ModelKind.CityPatrol && cityPatrols >= cityPatrolLimit) continue;
                if (candidate.Kind == ModelKind.CampPatrol && campPatrols >= campPatrolLimit) continue;
                if (!pool.Set(candidate.Key, candidate.Prefab, candidate.Position,
                    Quaternion.Euler(0f, candidate.Yaw, 0f), candidate.Height,
                    AnimationFor(candidate.Kind), StableAnimationPhase(candidate.Key)))
                    continue;
                selected.Add(candidate.Key);
                selectedCount++;
                if (cityKind) cities++;
                else if (candidate.Kind == ModelKind.CampCluster) campClusters++;
                else if (candidate.Kind == ModelKind.CityPatrol) cityPatrols++;
                else if (candidate.Kind == ModelKind.CampPatrol) campPatrols++;
                else if (campModelKind)
                {
                    camps++;
                    if (candidate.Kind == ModelKind.CampGuard) campGuards++;
                }
            }
            pool.EndFrame();
        }

        private static Vector3 CampClusterVisualPosition(WorldMapClusterDto cluster, Vector3 position)
        {
            if (cluster == null || cluster.cityCount <= 0) return position;
            return position + Vector3.right * Mathf.Clamp(260f + Mathf.Log10(Mathf.Max(1, cluster.campCount)) * 45f, 260f, 420f);
        }

        private static float StableYaw(string id)
        {
            unchecked
            {
                var hash = 17;
                foreach (var character in id ?? string.Empty) hash = hash * 31 + character;
                return (uint)hash % 360f;
            }
        }

        private static string AnimationFor(ModelKind kind)
        {
            switch (kind)
            {
                case ModelKind.CampGuard: return "Idle";
                case ModelKind.March: return "Walking_A";
                case ModelKind.CityPatrol:
                case ModelKind.CampPatrol: return "Walking_A";
                default: return null;
            }
        }

        private static float StableAnimationPhase(string id)
        {
            unchecked
            {
                uint hash = 2166136261;
                foreach (var character in id ?? string.Empty) hash = (hash ^ character) * 16777619;
                return (hash & 0x00ffffff) / 16777216f;
            }
        }

        private void RebuildMovements()
        {
            EnsureRenderers();
            _modelCandidates.Clear();
            _detailedMarches.Clear();
            var vertices = new List<Vector3>(48_000);
            var colors = new List<Color32>(48_000);
            var triangles = new List<int>(72_000);
            var fallbackMarches = new List<FallbackMarch>();
            var now = DateTimeOffset.UtcNow.AddSeconds(_serverClockOffset);
            foreach (var movement in _movements)
            {
                if (movement == null) continue;
                var points = ResolvePath(movement);
                if (points.Count < 2) continue;
                var color = movement.isOwn ? new Color32(100, 207, 236, 230) : new Color32(236, 120, 71, 220);
                for (var i = 0; i < points.Count - 1; i++)
                {
                    var a = points[i]; var b = points[i + 1];
                    a.y = TerrainHeight(a.x, a.y) + 45f;
                    b.y = TerrainHeight(b.x, b.y) + 45f;
                    AppendRibbon(vertices, colors, triangles, a, b, 28f, color);
                }
                if (TryGetMovementProgress(movement, now, out var progress))
                {
                    var unit = PointAlongPath(points, progress, out var direction);
                    unit.y = TerrainHeight(unit.x, unit.z);
                    var key = "march:" + movement.id;
                    if (_marchPrefab != null && !string.IsNullOrWhiteSpace(movement.id) &&
                        IsModelLargeEnoughOnScreen(unit, marchModelHeight, out var pixels))
                    {
                        var yaw = direction.sqrMagnitude > 0.0001f
                            ? Quaternion.LookRotation(direction, Vector3.up).eulerAngles.y + marchModelYawOffset
                            : marchModelYawOffset;
                        _modelCandidates.Add(new ModelCandidate(key, _marchPrefab, unit, marchModelHeight,
                            yaw, pixels, ModelKind.March));
                        _detailedMarches.Add(new DetailedMarch(key, movement, points));
                    }
                    fallbackMarches.Add(new FallbackMarch(key, unit + Vector3.up * 16f,
                        movement.isOwn ? new Color32(112, 224, 255, 255) : new Color32(255, 123, 83, 255)));
                }
            }
            var marchBudget = Mathf.RoundToInt(maxDetailedMarchModels * AnimatedModelBudgetScale());
            SelectDetailedModels(_modelCandidates, marchBudget, _marchModelPool,
                _detailedMarchKeys, 0, marchBudget);
            foreach (var fallback in fallbackMarches)
                if (!_detailedMarchKeys.Contains(fallback.Key))
                    AppendCity(vertices, colors, triangles, fallback.Position, 120f, fallback.Color);
            for (var i = _detailedMarches.Count - 1; i >= 0; i--)
                if (!_detailedMarchKeys.Contains(_detailedMarches[i].Key)) _detailedMarches.RemoveAt(i);
            SetMesh(_movementFilter, ref _movementMesh, vertices, colors, triangles);
        }

        private readonly HashSet<string> _detailedMarchKeys = new HashSet<string>();

        private void UpdateDetailedMarches()
        {
            if (_marchModelPool == null || _detailedMarches.Count == 0) return;
            var now = DateTimeOffset.UtcNow.AddSeconds(_serverClockOffset);
            foreach (var march in _detailedMarches)
            {
                if (march.Movement == null || !TryGetMovementProgress(march.Movement, now, out var progress)) continue;
                var position = PointAlongPath(march.Path, progress, out var direction);
                position.y = TerrainHeight(position.x, position.z);
                var yaw = direction.sqrMagnitude > 0.0001f
                    ? Quaternion.LookRotation(direction, Vector3.up).eulerAngles.y + marchModelYawOffset
                    : marchModelYawOffset;
                _marchModelPool.Move(march.Key, position, Quaternion.Euler(0f, yaw, 0f), marchModelHeight);
            }
        }

        private void UpdateDetailedPatrols()
        {
            if (_entityModelPool == null || _detailedPatrols.Count == 0 || Time.unscaledTime < _nextPatrolUpdate) return;
            _nextPatrolUpdate = Time.unscaledTime + 0.1f;
            var nowSeconds = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0 + _serverClockOffset;
            var cycle = Mathf.Max(4f, patrolCycleSeconds);
            foreach (var patrol in _detailedPatrols)
            {
                // Server time + an ID-derived phase makes cosmetic routes reproducible on every client.
                // Reduce in double precision before casting: Unix time divided by a short
                // cycle loses sub-second precision as a float and makes patrols jump.
                var cyclePhase = (nowSeconds % cycle) / cycle;
                var phase = Mathf.Repeat((float)cyclePhase + patrol.Phase, 1f);
                var angle = phase * Mathf.PI * 2f;
                var position = PatrolPoint(patrol.Center, patrol.Radius, angle);
                var tangent = new Vector3(-Mathf.Sin(angle), 0f, Mathf.Cos(angle));
                var rotation = tangent.sqrMagnitude > 0.0001f
                    ? Quaternion.LookRotation(tangent, Vector3.up) * Quaternion.Euler(0f, marchModelYawOffset, 0f)
                    : Quaternion.identity;
                _entityModelPool.Move(patrol.Key, position, rotation, patrol.Height);
            }
        }

        private List<Vector3> ResolvePath(WorldMapMovementDto movement)
        {
            var points = new List<Vector3>();
            if (movement.path != null)
            {
                foreach (var point in movement.path)
                    points.Add(WorldMapCoordinateMapper.StrategicToWorld(point.x, point.y));
            }
            if (points.Count < 2 && movement.from != null && movement.to != null)
            {
                points.Clear();
                points.Add(WorldMapCoordinateMapper.StrategicToWorld(movement.from.x, movement.from.y));
                points.Add(WorldMapCoordinateMapper.StrategicToWorld(movement.to.x, movement.to.y));
            }
            if (string.Equals(movement.status, "RETURNING", StringComparison.OrdinalIgnoreCase)) points.Reverse();
            return points;
        }

        private static bool TryGetMovementProgress(WorldMapMovementDto movement, DateTimeOffset now, out float progress)
        {
            progress = 0f;
            var returning = string.Equals(movement.status, "RETURNING", StringComparison.OrdinalIgnoreCase);
            var startText = returning && !string.IsNullOrWhiteSpace(movement.resolvedAt) ? movement.resolvedAt : movement.startedAt;
            var endText = returning && !string.IsNullOrWhiteSpace(movement.returnsAt) ? movement.returnsAt : movement.arrivesAt;
            if (!DateTimeOffset.TryParse(startText, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var start) ||
                !DateTimeOffset.TryParse(endText, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var end) || end <= start) return false;
            progress = Mathf.Clamp01((float)((now - start).TotalSeconds / (end - start).TotalSeconds));
            return true;
        }

        private float TerrainHeight(float x, float y)
        {
            return _terrain != null && _terrain.TrySampleHeight(x, y, out var height) ? height : 0f;
        }

        private void EnsureRenderers()
        {
            if (entityRoot == null) entityRoot = transform;
            if (_entityFilter != null && _movementFilter != null) return;
            _entityFilter = CreateRenderer("Public entities", out _entityRenderer);
            _movementFilter = CreateRenderer("Authorized movements", out _movementRenderer);
            var shader = Shader.Find("Etheria/WorldMap/VertexColor");
            var transparent = Shader.Find("Etheria/WorldMap/VertexColorTransparent");
            if (shader == null) shader = Shader.Find("Sprites/Default");
            if (_entityMaterial == null) _entityMaterial = new Material(shader) { name = "Runtime World Entities" };
            if (_movementMaterial == null) _movementMaterial = new Material(transparent != null ? transparent : shader) { name = "Runtime World Movements" };
            _entityRenderer.sharedMaterial = _entityMaterial;
            _movementRenderer.sharedMaterial = _movementMaterial;
        }

        private MeshFilter CreateRenderer(string name, out MeshRenderer renderer)
        {
            var child = new GameObject(name);
            child.transform.SetParent(entityRoot, false);
            var filter = child.AddComponent<MeshFilter>();
            renderer = child.AddComponent<MeshRenderer>();
            renderer.shadowCastingMode = ShadowCastingMode.Off;
            renderer.receiveShadows = false;
            return filter;
        }

        private static void SetMesh(MeshFilter filter, ref Mesh mesh, List<Vector3> vertices, List<Color32> colors, List<int> triangles)
        {
            if (filter == null) return;
            if (mesh == null) mesh = new Mesh { name = "Batched world entities", indexFormat = IndexFormat.UInt32 };
            mesh.Clear(false);
            if (vertices.Count == 0)
            {
                filter.sharedMesh = mesh;
                return;
            }
            mesh.SetVertices(vertices);
            mesh.SetColors(colors);
            mesh.SetTriangles(triangles, 0, true);
            mesh.RecalculateNormals();
            mesh.RecalculateBounds();
            filter.sharedMesh = mesh;
        }

        private static void AppendCity(List<Vector3> v, List<Color32> c, List<int> t, Vector3 p, float size, Color32 color)
        {
            var half = size * 0.5f;
            var basePoint = p;
            AppendBox(v, c, t, basePoint + Vector3.up * size * 0.22f, new Vector3(size, size * 0.44f, size), Darken(color, 0.72f));
            var towerCenter = basePoint + Vector3.up * size * 0.58f;
            AppendBox(v, c, t, towerCenter, new Vector3(size * 0.42f, size * 0.72f, size * 0.42f), color);
            AppendPyramid(v, c, t, towerCenter + Vector3.up * size * 0.48f, size * 0.54f, size * 0.34f, Lighten(color, 1.18f));
            AppendBox(v, c, t, basePoint + new Vector3(half * 0.58f, size * 0.34f, 0f), new Vector3(size * 0.12f, size * 0.54f, size * 0.72f), color);
            AppendPyramid(v, c, t, basePoint + new Vector3(half * 0.58f, size * 0.66f, 0f), size * 0.18f, size * 0.44f, Lighten(color, 1.15f));
        }

        private static void AppendCamp(List<Vector3> v, List<Color32> c, List<int> t, Vector3 p, float size, Color32 color,
            bool includeTents = true, bool includeGuard = true)
        {
            var floorColor = Darken(color, 0.62f);
            AppendBox(v, c, t, p + Vector3.up * size * 0.035f, new Vector3(size * 1.25f, size * 0.07f, size * 1.05f), floorColor);
            if (includeTents)
            {
                AppendPyramid(v, c, t, p + new Vector3(-size * 0.25f, size * 0.34f, 0f), size * 0.48f, size * 0.48f, color);
                AppendPyramid(v, c, t, p + new Vector3(size * 0.23f, size * 0.29f, size * 0.12f), size * 0.38f, size * 0.40f, Lighten(color, 1.18f));
            }
            if (includeGuard)
                AppendBox(v, c, t, p + new Vector3(0f, size * 0.16f, -size * 0.32f), new Vector3(size * 0.12f, size * 0.30f, size * 0.12f), new Color32(242, 150, 60, 255));
        }

        private static void AppendCluster(List<Vector3> v, List<Color32> c, List<int> t, Vector3 p, float size, Color32 color)
        {
            AppendBox(v, c, t, p + Vector3.up * size * 0.04f, new Vector3(size, size * 0.08f, size), Darken(color, 0.58f));
            AppendCity(v, c, t, p + Vector3.up * size * 0.08f, size * 0.52f, color);
        }

        private static void AppendCampCluster(List<Vector3> v, List<Color32> c, List<int> t, Vector3 p, float size, Color32 color)
        {
            AppendBox(v, c, t, p + Vector3.up * size * 0.035f,
                new Vector3(size * 1.15f, size * 0.07f, size * 0.95f), Darken(color, 0.62f));
            AppendPyramid(v, c, t, p + new Vector3(-size * 0.20f, size * 0.32f, 0f),
                size * 0.42f, size * 0.42f, color);
            AppendPyramid(v, c, t, p + new Vector3(size * 0.20f, size * 0.28f, size * 0.10f),
                size * 0.34f, size * 0.36f, Lighten(color, 1.18f));
            AppendBox(v, c, t, p + new Vector3(size * 0.42f, size * 0.12f, -size * 0.36f),
                new Vector3(size * 0.08f, size * 0.24f, size * 0.08f), new Color32(238, 132, 47, 255));
        }

        private static void AppendBox(List<Vector3> v, List<Color32> c, List<int> t, Vector3 center, Vector3 size, Color32 color)
        {
            var h = size * 0.5f;
            var p000 = center + new Vector3(-h.x, -h.y, -h.z);
            var p001 = center + new Vector3(-h.x, -h.y, h.z);
            var p010 = center + new Vector3(-h.x, h.y, -h.z);
            var p011 = center + new Vector3(-h.x, h.y, h.z);
            var p100 = center + new Vector3(h.x, -h.y, -h.z);
            var p101 = center + new Vector3(h.x, -h.y, h.z);
            var p110 = center + new Vector3(h.x, h.y, -h.z);
            var p111 = center + new Vector3(h.x, h.y, h.z);
            AddQuad(v, c, t, p010, p011, p110, p111, Lighten(color, 1.08f));
            AddQuad(v, c, t, p000, p100, p001, p101, Darken(color, 0.58f));
            AddQuad(v, c, t, p000, p001, p010, p011, Darken(color, 0.78f));
            AddQuad(v, c, t, p100, p110, p101, p111, Darken(color, 0.68f));
            AddQuad(v, c, t, p001, p101, p011, p111, color);
            AddQuad(v, c, t, p000, p010, p100, p110, Darken(color, 0.72f));
        }

        private static void AppendPyramid(List<Vector3> v, List<Color32> c, List<int> t, Vector3 center, float width, float height, Color32 color)
        {
            var h = width * 0.5f;
            var bottom = center.y - height * 0.5f;
            var top = center.y + height * 0.5f;
            var p0 = new Vector3(center.x - h, bottom, center.z - h);
            var p1 = new Vector3(center.x - h, bottom, center.z + h);
            var p2 = new Vector3(center.x + h, bottom, center.z - h);
            var p3 = new Vector3(center.x + h, bottom, center.z + h);
            var apex = new Vector3(center.x, top, center.z);
            AddTriangle(v, c, t, p0, p1, apex, Darken(color, 0.8f));
            AddTriangle(v, c, t, p1, p3, apex, color);
            AddTriangle(v, c, t, p3, p2, apex, Lighten(color, 1.12f));
            AddTriangle(v, c, t, p2, p0, apex, Darken(color, 0.9f));
            AddQuad(v, c, t, p0, p1, p2, p3, Darken(color, 0.65f));
        }

        private static void AppendRibbon(List<Vector3> v, List<Color32> c, List<int> t, Vector3 a, Vector3 b, float width, Color32 color)
        {
            var direction = new Vector2(b.x - a.x, b.z - a.z);
            if (direction.sqrMagnitude < 0.001f) return;
            direction.Normalize();
            var side = new Vector3(-direction.y, 0f, direction.x) * width * 0.5f;
            AddQuad(v, c, t, a - side, a + side, b - side, b + side, color);
        }

        private static Vector3 PointAlongPath(List<Vector3> path, float progress)
        {
            return PointAlongPath(path, progress, out _);
        }

        private static Vector3 PointAlongPath(List<Vector3> path, float progress, out Vector3 direction)
        {
            direction = Vector3.forward;
            var length = 0f;
            for (var i = 0; i < path.Count - 1; i++) length += Vector3.Distance(path[i], path[i + 1]);
            var target = length * progress;
            for (var i = 0; i < path.Count - 1; i++)
            {
                var segment = Vector3.Distance(path[i], path[i + 1]);
                if (target <= segment)
                {
                    direction = path[i + 1] - path[i];
                    direction.y = 0f;
                    return Vector3.Lerp(path[i], path[i + 1], segment > 0.001f ? target / segment : 0f);
                }
                target -= segment;
            }
            if (path.Count > 1) direction = path[path.Count - 1] - path[path.Count - 2];
            direction.y = 0f;
            return path[path.Count - 1];
        }

        private static void AddQuad(List<Vector3> v, List<Color32> c, List<int> t, Vector3 a, Vector3 b, Vector3 d, Vector3 e, Color32 color)
        {
            var first = v.Count;
            v.Add(a); v.Add(b); v.Add(d); v.Add(e);
            c.Add(color); c.Add(color); c.Add(color); c.Add(color);
            t.Add(first); t.Add(first + 2); t.Add(first + 1);
            t.Add(first + 1); t.Add(first + 2); t.Add(first + 3);
        }

        private static void AddTriangle(List<Vector3> v, List<Color32> c, List<int> t, Vector3 a, Vector3 b, Vector3 d, Color32 color)
        {
            var first = v.Count;
            v.Add(a); v.Add(b); v.Add(d);
            c.Add(color); c.Add(color); c.Add(color);
            t.Add(first); t.Add(first + 1); t.Add(first + 2);
        }

        private static Color32 RaceColor(string race)
        {
            switch ((race ?? "").ToUpperInvariant())
            {
                case "ELF": return new Color32(76, 154, 105, 255);
                case "DWARF": return new Color32(182, 81, 52, 255);
                case "ORC": return new Color32(224, 174, 57, 255);
                default: return new Color32(72, 129, 190, 255);
            }
        }

        private static Color32 Darken(Color32 color, float factor) => new Color32((byte)(color.r * factor), (byte)(color.g * factor), (byte)(color.b * factor), color.a);
        private static Color32 Lighten(Color32 color, float factor) => new Color32((byte)Mathf.Min(255, color.r * factor), (byte)Mathf.Min(255, color.g * factor), (byte)Mathf.Min(255, color.b * factor), color.a);

        private void OnDestroy()
        {
            _entityModelPool?.Clear();
            _marchModelPool?.Clear();
            if (_entityMesh != null) Destroy(_entityMesh);
            if (_movementMesh != null) Destroy(_movementMesh);
            if (_entityMaterial != null) Destroy(_entityMaterial);
            if (_movementMaterial != null) Destroy(_movementMaterial);
        }

        private sealed class Target
        {
            public readonly string Id; public readonly Vector3 Position; public readonly string Detail;
            public readonly WorldMapCampDto Camp; public readonly WorldMapClusterDto Cluster;
            public Target(string id, Vector3 position, string detail, WorldMapCampDto camp = null, WorldMapClusterDto cluster = null)
            { Id = id; Position = position; Detail = detail; Camp = camp; Cluster = cluster; }
        }

        private enum ModelKind { City, CityCluster, Camp, CampGuard, CampCluster, March, CityPatrol, CampPatrol }

        private readonly struct ModelCandidate
        {
            public readonly string Key;
            public readonly GameObject Prefab;
            public readonly Vector3 Position;
            public readonly float Height;
            public readonly float Yaw;
            public readonly float PixelHeight;
            public readonly ModelKind Kind;
            public ModelCandidate(string key, GameObject prefab, Vector3 position, float height, float yaw,
                float pixelHeight, ModelKind kind)
            {
                Key = key; Prefab = prefab; Position = position; Height = height;
                Yaw = yaw; PixelHeight = pixelHeight; Kind = kind;
            }
        }

        private sealed class DetailedMarch
        {
            public readonly string Key;
            public readonly WorldMapMovementDto Movement;
            public readonly List<Vector3> Path;
            public DetailedMarch(string key, WorldMapMovementDto movement, List<Vector3> path)
            { Key = key; Movement = movement; Path = path; }
        }

        private readonly struct PatrolRoute
        {
            public readonly string Key;
            public readonly Vector3 Center;
            public readonly float Radius;
            public readonly float Height;
            public readonly float Phase;
            public PatrolRoute(string key, Vector3 center, float radius, float height, float phase)
            { Key = key; Center = center; Radius = radius; Height = height; Phase = phase; }
        }

        private readonly struct FallbackMarch
        {
            public readonly string Key;
            public readonly Vector3 Position;
            public readonly Color32 Color;
            public FallbackMarch(string key, Vector3 position, Color32 color)
            { Key = key; Position = position; Color = color; }
        }
    }
}
