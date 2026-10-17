using System;
using System.Collections.Generic;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Models;
using UnityEngine;
using UnityEngine.Rendering;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>
    /// Batches the server's viewport roads, region boundaries, POIs and deterministic decorations.
    /// Layer roots/materials stay as scene references so the map presentation remains editable in Unity.
    /// </summary>
    [DisallowMultipleComponent]
    public sealed class WorldMapLayersRenderer : MonoBehaviour
    {
        private const int MaxRoads = 4000;
        private const int MaxRoadSegments = 32000;
        private const int MaxPois = 1500;
        private const int MaxDecorations = 1500;
        private const int MaxRegionCells = 512 * 512;
        private const int MaxRegionBoundarySegments = 15000;

        [Header("Editable scene layer roots")]
        [SerializeField] private Transform roadsRoot;
        [SerializeField] private Transform regionsRoot;
        [SerializeField] private Transform pointsOfInterestRoot;
        [SerializeField] private Transform decorationsRoot;
        [SerializeField] private Transform trafficRoot;
        [Header("Scene materials (vertex-color shaders are used when left empty)")]
        [SerializeField] private Material roadsMaterial;
        [SerializeField] private Material regionMaterial;
        [SerializeField] private Material pointsOfInterestMaterial;
        [SerializeField] private Material decorationsMaterial;

        private WorldMapChunkStreamer _terrain;
        private Camera _camera;
        private WorldMapLayersViewportDto _snapshot;
        private readonly List<Target> _targets = new List<Target>(1800);
        private MeshFilter _roadsFilter;
        private MeshFilter _regionsFilter;
        private MeshFilter _poisFilter;
        private MeshFilter _decorationsFilter;
        private MeshFilter _trafficFilter;
        private Mesh _roadsMesh;
        private Mesh _regionsMesh;
        private Mesh _poisMesh;
        private Mesh _decorationsMesh;
        private Mesh _trafficMesh;
        private Material _ownedOpaqueMaterial;
        private Material _ownedTransparentMaterial;
        private int _renderedRoads;
        private int _renderedPois;
        private int _renderedDecorations;
        private string _trafficRevision;

        public int RenderedRoads => _renderedRoads;
        public int RenderedPointsOfInterest => _renderedPois;
        public int RenderedDecorations => _renderedDecorations;
        public bool HasSnapshot => _snapshot != null;
        public string TrafficRevision => _trafficRevision;

        public void Configure(Camera camera, WorldMapChunkStreamer terrain)
        {
            _camera = camera;
            _terrain = terrain;
            EnsureRenderers();
            if (_snapshot != null) Rebuild();
        }

        public void SetSnapshot(WorldMapLayersViewportDto snapshot)
        {
            var staticRevisionChanged = _snapshot == null || snapshot == null ||
                !string.Equals(_snapshot.terrainVersion, snapshot.terrainVersion, StringComparison.Ordinal);
            var trafficRevisionChanged = _snapshot == null || snapshot == null ||
                !string.Equals(_snapshot.trafficRevision, snapshot.trafficRevision, StringComparison.Ordinal);
            _snapshot = snapshot;
            if (staticRevisionChanged) Rebuild();
            else if (trafficRevisionChanged) BuildTraffic();
        }

        public void Clear()
        {
            _snapshot = null;
            _targets.Clear();
            _renderedRoads = _renderedPois = _renderedDecorations = 0;
            EnsureRenderers();
            SetMesh(_roadsFilter, ref _roadsMesh, null, null, null);
            SetMesh(_regionsFilter, ref _regionsMesh, null, null, null);
            SetMesh(_poisFilter, ref _poisMesh, null, null, null);
            SetMesh(_decorationsFilter, ref _decorationsMesh, null, null, null);
            SetMesh(_trafficFilter, ref _trafficMesh, null, null, null);
        }

        public void RefreshElevations()
        {
            if (_snapshot != null) Rebuild();
        }

        public bool TrySelect(Vector2 screenPosition, out string detail)
        {
            detail = null;
            if (_camera == null || _targets.Count == 0) return false;
            var bestDistance = 30f * 30f;
            Target best = null;
            foreach (var target in _targets)
            {
                var screen = _camera.WorldToScreenPoint(target.Position);
                if (screen.z <= 0f) continue;
                var distance = (new Vector2(screen.x, screen.y) - screenPosition).sqrMagnitude;
                if (distance >= bestDistance) continue;
                bestDistance = distance;
                best = target;
            }
            if (best == null) return false;
            detail = best.Detail;
            return true;
        }

        public void SetRoadsVisible(bool visible) => SetVisible(roadsRoot, visible);
        public void SetRegionsVisible(bool visible) => SetVisible(regionsRoot, visible);
        public void SetPointsOfInterestVisible(bool visible) => SetVisible(pointsOfInterestRoot, visible);
        public void SetDecorationsVisible(bool visible) => SetVisible(decorationsRoot, visible);

        private void Rebuild()
        {
            EnsureRenderers();
            _targets.Clear();
            _renderedRoads = _renderedPois = _renderedDecorations = 0;
            if (_snapshot == null)
            {
                SetMesh(_roadsFilter, ref _roadsMesh, null, null, null);
                SetMesh(_regionsFilter, ref _regionsMesh, null, null, null);
                SetMesh(_poisFilter, ref _poisMesh, null, null, null);
                SetMesh(_decorationsFilter, ref _decorationsMesh, null, null, null);
                SetMesh(_trafficFilter, ref _trafficMesh, null, null, null);
                return;
            }

            BuildRoads();
            BuildRegions();
            BuildPointsOfInterest();
            BuildDecorations();
            BuildTraffic();
        }

        private void BuildTraffic()
        {
            EnsureRenderers();
            _trafficRevision = _snapshot != null ? _snapshot.trafficRevision : null;
            var vertices = new List<Vector3>(48_000);
            var colors = new List<Color32>(48_000);
            var triangles = new List<int>(72_000);
            var segments = _snapshot != null ? _snapshot.trafficSegments : null;
            if (segments != null)
            {
                var count = Mathf.Min(segments.Length, 10_000);
                var cellSize = Mathf.Max(1f, _snapshot.trafficCellSize);
                var manifest = _terrain != null ? _terrain.Manifest : null;
                var width = manifest != null ? manifest.width : 80_000f;
                var cells = new Dictionary<Vector2Int, WorldMapTrafficSegmentDto>(count);
                for (var i = 0; i < count; i++)
                {
                    var segment = segments[i];
                    if (segment == null || !IsFinite(segment.x) || !IsFinite(segment.y)) continue;
                    var trade = Mathf.Clamp01(segment.tradeIntensity);
                    var military = Mathf.Clamp01(segment.militaryIntensity);
                    var total = Mathf.Max(trade, military);
                    if (total < 0.025f) continue;
                    var cellX = Mathf.RoundToInt((segment.x + width * 0.5f) / cellSize - 0.5f);
                    var cellY = Mathf.RoundToInt((segment.y + width * 0.5f) / cellSize - 0.5f);
                    cells[new Vector2Int(cellX, cellY)] = segment;
                }

                // The server publishes anonymous cell intensities, never movement endpoints.
                // Connect adjacent occupied cells into soft trails without touching static roads.
                var neighbors = new[] { Vector2Int.right, Vector2Int.up, new Vector2Int(1, 1), new Vector2Int(-1, 1) };
                foreach (var pair in cells)
                {
                    var cell = pair.Value;
                    var hasNeighbor = false;
                    foreach (var offset in neighbors)
                    {
                        if (!cells.TryGetValue(pair.Key + offset, out var next)) continue;
                        hasNeighbor = true;
                        var diagonalScale = offset.x != 0 && offset.y != 0 ? 0.72f : 1f;
                        var a = AtTerrain(cell.x, cell.y, 7f);
                        var b = AtTerrain(next.x, next.y, 7f);
                        var trade = Mathf.Min(Mathf.Clamp01(cell.tradeIntensity), Mathf.Clamp01(next.tradeIntensity));
                        if (trade > 0.025f)
                        {
                            var alpha = (byte)Mathf.RoundToInt(Mathf.Lerp(35f, 108f, trade));
                            var corridorWidth = (30f + 38f * Mathf.Sqrt(trade)) * diagonalScale;
                            AppendRibbon(vertices, colors, triangles, a, b, corridorWidth, new Color32(211, 163, 91, alpha));
                        }
                        var military = Mathf.Min(Mathf.Clamp01(cell.militaryIntensity), Mathf.Clamp01(next.militaryIntensity));
                        if (military > 0.025f)
                        {
                            var alpha = (byte)Mathf.RoundToInt(Mathf.Lerp(28f, 82f, military));
                            var corridorWidth = (23f + 28f * Mathf.Sqrt(military)) * diagonalScale;
                            AppendRibbon(vertices, colors, triangles, a + Vector3.up * 1.25f,
                                b + Vector3.up * 1.25f, corridorWidth, new Color32(174, 104, 87, alpha));
                        }
                    }
                    if (!hasNeighbor)
                    {
                        var position = AtTerrain(cell.x, cell.y, 7f);
                        if (cell.tradeIntensity > 0.025f)
                            AppendDiamond(vertices, colors, triangles, position, 82f,
                                new Color32(211, 163, 91, (byte)Mathf.RoundToInt(28f + Mathf.Clamp01(cell.tradeIntensity) * 46f)));
                        if (cell.militaryIntensity > 0.025f)
                            AppendDiamond(vertices, colors, triangles, position + Vector3.up * 1.25f, 62f,
                                new Color32(174, 104, 87, (byte)Mathf.RoundToInt(24f + Mathf.Clamp01(cell.militaryIntensity) * 34f)));
                    }
                }
            }
            SetMesh(_trafficFilter, ref _trafficMesh, vertices, colors, triangles);
        }

        private void BuildRoads()
        {
            var vertices = new List<Vector3>(80_000);
            var colors = new List<Color32>(80_000);
            var triangles = new List<int>(120_000);
            var roads = _snapshot.roads;
            var segments = 0;
            if (roads != null)
            {
                var count = Mathf.Min(roads.Length, MaxRoads);
                for (var r = 0; r < count && segments < MaxRoadSegments; r++)
                {
                    var road = roads[r];
                    if (road == null) continue;
                    var points = road.points != null && road.points.Length > 1 ? road.points : road.path;
                    if (points == null || points.Length < 2) continue;
                    var isMain = string.Equals(road.kind, "KING'S_ROAD", StringComparison.OrdinalIgnoreCase);
                    var width = isMain ? 30f : 16f;
                    var color = isMain ? new Color32(167, 119, 68, 245) : new Color32(135, 112, 81, 225);
                    var drewRoad = false;
                    for (var p = 0; p + 1 < points.Length && segments < MaxRoadSegments; p++)
                    {
                        var aPoint = points[p];
                        var bPoint = points[p + 1];
                        if (!IsFinite(aPoint.x) || !IsFinite(aPoint.y) || !IsFinite(bPoint.x) || !IsFinite(bPoint.y)) continue;
                        var a = WorldMapCoordinateMapper.StrategicToWorld(aPoint.x, aPoint.y,
                            TerrainHeight(aPoint.x, aPoint.y) + 8f);
                        var b = WorldMapCoordinateMapper.StrategicToWorld(bPoint.x, bPoint.y,
                            TerrainHeight(bPoint.x, bPoint.y) + 8f);
                        AppendRibbon(vertices, colors, triangles, a, b, width, color);
                        if (vertices.Count > 0) { segments++; drewRoad = true; }
                    }
                    if (drewRoad) _renderedRoads++;
                }
            }
            SetMesh(_roadsFilter, ref _roadsMesh, vertices, colors, triangles);
        }

        private void BuildRegions()
        {
            var vertices = new List<Vector3>(24_000);
            var colors = new List<Color32>(24_000);
            var triangles = new List<int>(36_000);
            var map = _snapshot.regionMap;
            byte[] ids = null;
            if (map != null && map.cols > 0 && map.rows > 0 && map.globalCols > 0 && map.globalRows > 0 &&
                (long)map.cols * map.rows <= MaxRegionCells && !string.IsNullOrEmpty(map.ids))
            {
                try { ids = Convert.FromBase64String(map.ids); }
                catch (FormatException) { ids = null; }
            }
            if (ids != null && ids.Length == map.cols * map.rows)
            {
                var manifest = _terrain != null ? _terrain.Manifest : null;
                if (manifest != null)
                {
                    var stepX = manifest.width / (float)map.globalCols;
                    var stepY = manifest.height / (float)map.globalRows;
                    var color = new Color32(236, 202, 119, 150);
                    var boundarySegments = 0;
                    for (var row = 0; row < map.rows && boundarySegments < MaxRegionBoundarySegments; row++)
                    for (var col = 0; col < map.cols && boundarySegments < MaxRegionBoundarySegments; col++)
                    {
                        var index = row * map.cols + col;
                        var id = ids[index];
                        var x = -manifest.width * 0.5f + (map.originCol + col + 0.5f) * stepX;
                        var y = -manifest.height * 0.5f + (map.originRow + row + 0.5f) * stepY;
                        if (col + 1 < map.cols && id != ids[index + 1])
                            AppendRibbon(vertices, colors, triangles,
                                AtTerrain(x + stepX * 0.5f, y - stepY * 0.5f, 5f),
                                AtTerrain(x + stepX * 0.5f, y + stepY * 0.5f, 5f), 10f, color);
                        if (col + 1 < map.cols && id != ids[index + 1]) boundarySegments++;
                        if (row + 1 < map.rows && id != ids[index + map.cols])
                            AppendRibbon(vertices, colors, triangles,
                                AtTerrain(x - stepX * 0.5f, y + stepY * 0.5f, 5f),
                                AtTerrain(x + stepX * 0.5f, y + stepY * 0.5f, 5f), 10f, color);
                        if (row + 1 < map.rows && id != ids[index + map.cols]) boundarySegments++;
                    }
                }
            }

            if (_snapshot.regions != null)
            {
                foreach (var region in _snapshot.regions)
                {
                    if (region == null || !IsFinite(region.centroidX) || !IsFinite(region.centroidY)) continue;
                    var position = AtTerrain(region.centroidX, region.centroidY, 16f);
                    if (_targets.Count < 1800)
                        _targets.Add(new Target(position + Vector3.up * 95f,
                            "Región · " + (string.IsNullOrWhiteSpace(region.name) ? region.id : region.name)));
                    AppendDiamond(vertices, colors, triangles, position, 90f, new Color32(219, 177, 88, 220));
                }
            }
            SetMesh(_regionsFilter, ref _regionsMesh, vertices, colors, triangles);
        }

        private void BuildPointsOfInterest()
        {
            var vertices = new List<Vector3>(48_000);
            var colors = new List<Color32>(48_000);
            var triangles = new List<int>(72_000);
            if (_snapshot.pois != null)
            {
                var count = Mathf.Min(_snapshot.pois.Length, MaxPois);
                for (var i = 0; i < count; i++)
                {
                    var poi = _snapshot.pois[i];
                    if (poi == null || !IsFinite(poi.x) || !IsFinite(poi.y)) continue;
                    var position = AtTerrain(poi.x, poi.y, 18f);
                    var color = PoiColor(poi.type);
                    AppendPyramid(vertices, colors, triangles, position + Vector3.up * 48f, 78f, 96f, color);
                    AppendBox(vertices, colors, triangles, position + Vector3.up * 13f,
                        new Vector3(88f, 14f, 88f), Darken(color, 0.58f));
                    _targets.Add(new Target(position + Vector3.up * 150f,
                        (string.IsNullOrWhiteSpace(poi.name) ? "Punto de interés" : poi.name) + " · " + (poi.type ?? "POI")));
                    _renderedPois++;
                }
            }
            SetMesh(_poisFilter, ref _poisMesh, vertices, colors, triangles);
        }

        private void BuildDecorations()
        {
            var vertices = new List<Vector3>(90_000);
            var colors = new List<Color32>(90_000);
            var triangles = new List<int>(135_000);
            if (_snapshot.decorations != null)
            {
                var sourceCount = _snapshot.decorations.Length;
                var count = Mathf.Min(sourceCount, MaxDecorations);
                for (var i = 0; i < count; i++)
                {
                    // Sample across the full server ordering when the viewport is dense;
                    // taking only the prefix would bias a row-major world toward one corner.
                    var sourceIndex = count == sourceCount ? i : (int)((long)i * sourceCount / count);
                    var item = _snapshot.decorations[sourceIndex];
                    if (item == null || !IsFinite(item.x) || !IsFinite(item.y)) continue;
                    var position = AtTerrain(item.x, item.y, 9f);
                    var randomScale = 0.84f + PositiveVariantScale(item.variant) * 0.32f;
                    AppendDecoration(vertices, colors, triangles, item.kind, position, randomScale, item.variant);
                    _renderedDecorations++;
                }
            }
            SetMesh(_decorationsFilter, ref _decorationsMesh, vertices, colors, triangles);
        }

        private void EnsureRenderers()
        {
            ResolveRoots();
            var opaqueShader = Shader.Find("Etheria/WorldMap/VertexColor") ?? Shader.Find("Sprites/Default");
            var transparentShader = Shader.Find("Etheria/WorldMap/VertexColorTransparent") ?? opaqueShader;
            if (opaqueShader != null && _ownedOpaqueMaterial == null)
                _ownedOpaqueMaterial = new Material(opaqueShader) { name = "Runtime World Static Layers" };
            if (transparentShader != null && _ownedTransparentMaterial == null)
                _ownedTransparentMaterial = new Material(transparentShader) { name = "Runtime World Region Overlay" };

            _roadsFilter = EnsureFilter(roadsRoot, "Road network", roadsMaterial != null ? roadsMaterial : _ownedOpaqueMaterial);
            _regionsFilter = EnsureFilter(regionsRoot, "Region boundaries", regionMaterial != null ? regionMaterial : _ownedTransparentMaterial);
            _poisFilter = EnsureFilter(pointsOfInterestRoot, "World points of interest", pointsOfInterestMaterial != null ? pointsOfInterestMaterial : _ownedOpaqueMaterial);
            _decorationsFilter = EnsureFilter(decorationsRoot, "World decorations", decorationsMaterial != null ? decorationsMaterial : _ownedOpaqueMaterial);
            _trafficFilter = EnsureFilter(trafficRoot, "Anonymous traffic footprints", _ownedTransparentMaterial ?? roadsMaterial);
        }

        private void ResolveRoots()
        {
            if (roadsRoot == null) roadsRoot = CreateLayerRoot("Roads · viewport API");
            if (regionsRoot == null) regionsRoot = CreateLayerRoot("Regions · viewport API");
            if (pointsOfInterestRoot == null) pointsOfInterestRoot = CreateLayerRoot("POI · viewport API");
            if (decorationsRoot == null) decorationsRoot = CreateLayerRoot("Decorations · viewport API");
            if (trafficRoot == null) trafficRoot = CreateLayerRoot("Traffic footprints · viewport API");
        }

        private Transform CreateLayerRoot(string layerName)
        {
            var child = new GameObject(layerName);
            child.transform.SetParent(transform, false);
            return child.transform;
        }

        private static MeshFilter EnsureFilter(Transform root, string objectName, Material material)
        {
            if (root == null) return null;
            var filter = root.GetComponent<MeshFilter>();
            if (filter == null) filter = root.gameObject.AddComponent<MeshFilter>();
            var renderer = root.GetComponent<MeshRenderer>();
            if (renderer == null) renderer = root.gameObject.AddComponent<MeshRenderer>();
            renderer.sharedMaterial = material;
            renderer.shadowCastingMode = ShadowCastingMode.Off;
            renderer.receiveShadows = false;
            root.name = objectName;
            return filter;
        }

        private Vector3 AtTerrain(float x, float y, float offset)
        {
            return WorldMapCoordinateMapper.StrategicToWorld(x, y, TerrainHeight(x, y) + offset);
        }

        private float TerrainHeight(float x, float y)
        {
            return _terrain != null && _terrain.TrySampleHeight(x, y, out var height) ? height : 0f;
        }

        private static void AppendDecoration(List<Vector3> v, List<Color32> c, List<int> t,
            string kind, Vector3 p, float scale, int variant)
        {
            switch ((kind ?? "").ToLowerInvariant())
            {
                case "broadleaf":
                    AppendBox(v, c, t, p + Vector3.up * (42f * scale), new Vector3(22f, 84f, 22f) * scale, new Color32(102, 72, 43, 255));
                    AppendOctahedron(v, c, t, p + Vector3.up * (148f * scale), 116f * scale,
                        variant % 2 == 0 ? new Color32(64, 119, 55, 255) : new Color32(88, 137, 62, 255));
                    AppendOctahedron(v, c, t, p + new Vector3(30f, 200f, 18f) * scale, 82f * scale, new Color32(100, 151, 69, 255));
                    break;
                case "pine":
                    AppendBox(v, c, t, p + Vector3.up * (34f * scale), new Vector3(17f, 68f, 17f) * scale, new Color32(86, 62, 38, 255));
                    AppendPyramid(v, c, t, p + Vector3.up * (100f * scale), 120f * scale, 122f * scale, new Color32(25, 93, 57, 255));
                    AppendPyramid(v, c, t, p + Vector3.up * (163f * scale), 93f * scale, 115f * scale, new Color32(27, 111, 62, 255));
                    AppendPyramid(v, c, t, p + Vector3.up * (222f * scale), 62f * scale, 105f * scale, new Color32(37, 127, 68, 255));
                    break;
                case "rock":
                    AppendBox(v, c, t, p + Vector3.up * 26f, new Vector3(72f, 52f, 62f) * scale,
                        variant % 2 == 0 ? new Color32(114, 119, 116, 255) : new Color32(131, 119, 100, 255));
                    break;
                case "bush":
                    AppendOctahedron(v, c, t, p + Vector3.up * (31f * scale), 74f * scale, new Color32(64, 123, 58, 255));
                    AppendOctahedron(v, c, t, p + new Vector3(28f, 25f, 8f) * scale, 52f * scale, new Color32(91, 144, 62, 255));
                    break;
                case "grass":
                    var grass = variant % 2 == 0 ? new Color32(116, 151, 63, 255) : new Color32(139, 157, 74, 255);
                    AppendBlade(v, c, t, p + Vector3.up * 5f, new Vector3(0f, 34f, 5f), grass);
                    AppendBlade(v, c, t, p + Vector3.up * 4f, new Vector3(5f, 26f, 0f), Darken(grass, 0.88f));
                    break;
            }
        }

        private static float PositiveVariantScale(int variant) => (Mathf.Abs(variant) % 11) / 10f;
        private static bool IsFinite(float value) => !float.IsNaN(value) && !float.IsInfinity(value);
        private static void SetVisible(Transform root, bool visible) { if (root != null) root.gameObject.SetActive(visible); }

        private static Color32 PoiColor(string type)
        {
            switch ((type ?? "").ToUpperInvariant())
            {
                case "RESOURCE": case "RESOURCE_DEPOSIT": case "FERTILE_VALLEY": return new Color32(235, 184, 74, 255);
                case "HARBOR": case "NATURAL_HARBOR": case "LAKE": case "BAY": case "RIVER_CROSSING": return new Color32(89, 180, 215, 255);
                case "PEAK": case "RANGE": case "MOUNTAIN_PASS": return new Color32(186, 200, 197, 255);
                default: return new Color32(208, 145, 83, 255);
            }
        }

        private static void AppendRibbon(List<Vector3> v, List<Color32> c, List<int> t,
            Vector3 a, Vector3 b, float width, Color32 color)
        {
            var direction = new Vector2(b.x - a.x, b.z - a.z);
            if (direction.sqrMagnitude < 0.01f) return;
            direction.Normalize();
            var side = new Vector3(-direction.y, 0f, direction.x) * width * 0.5f;
            AddQuad(v, c, t, a - side, a + side, b - side, b + side, color);
        }

        private static void AppendDiamond(List<Vector3> v, List<Color32> c, List<int> t,
            Vector3 center, float width, Color32 color)
        {
            var half = width * 0.5f;
            var y = center.y;
            var a = new Vector3(center.x - half, y, center.z);
            var b = new Vector3(center.x, y, center.z + half);
            var d = new Vector3(center.x + half, y, center.z);
            var e = new Vector3(center.x, y, center.z - half);
            AddQuad(v, c, t, a, b, d, e, color);
        }

        private static void AppendBox(List<Vector3> v, List<Color32> c, List<int> t, Vector3 center, Vector3 size, Color32 color)
        {
            var h = size * 0.5f;
            var p000 = center + new Vector3(-h.x, -h.y, -h.z); var p001 = center + new Vector3(-h.x, -h.y, h.z);
            var p010 = center + new Vector3(-h.x, h.y, -h.z); var p011 = center + new Vector3(-h.x, h.y, h.z);
            var p100 = center + new Vector3(h.x, -h.y, -h.z); var p101 = center + new Vector3(h.x, -h.y, h.z);
            var p110 = center + new Vector3(h.x, h.y, -h.z); var p111 = center + new Vector3(h.x, h.y, h.z);
            AddQuad(v, c, t, p010, p011, p110, p111, Lighten(color, 1.1f));
            AddQuad(v, c, t, p000, p100, p001, p101, Darken(color, 0.6f));
            AddQuad(v, c, t, p000, p001, p010, p011, Darken(color, 0.78f));
            AddQuad(v, c, t, p100, p110, p101, p111, Darken(color, 0.68f));
            AddQuad(v, c, t, p001, p101, p011, p111, color);
            AddQuad(v, c, t, p000, p010, p100, p110, Darken(color, 0.72f));
        }

        private static void AppendPyramid(List<Vector3> v, List<Color32> c, List<int> t,
            Vector3 center, float width, float height, Color32 color)
        {
            var h = width * 0.5f; var bottom = center.y - height * 0.5f; var top = center.y + height * 0.5f;
            var p0 = new Vector3(center.x - h, bottom, center.z - h); var p1 = new Vector3(center.x - h, bottom, center.z + h);
            var p2 = new Vector3(center.x + h, bottom, center.z - h); var p3 = new Vector3(center.x + h, bottom, center.z + h);
            var apex = new Vector3(center.x, top, center.z);
            AddTriangle(v, c, t, p0, p1, apex, Darken(color, 0.8f)); AddTriangle(v, c, t, p1, p3, apex, color);
            AddTriangle(v, c, t, p3, p2, apex, Lighten(color, 1.12f)); AddTriangle(v, c, t, p2, p0, apex, Darken(color, 0.9f));
            AddQuad(v, c, t, p0, p1, p2, p3, Darken(color, 0.65f));
        }

        private static void AppendOctahedron(List<Vector3> v, List<Color32> c, List<int> t, Vector3 center, float radius, Color32 color)
        {
            var top = center + Vector3.up * radius; var bottom = center - Vector3.up * radius;
            var left = center + Vector3.left * radius; var right = center + Vector3.right * radius;
            var front = center + Vector3.forward * radius; var back = center + Vector3.back * radius;
            AddTriangle(v, c, t, top, front, right, Lighten(color, 1.1f)); AddTriangle(v, c, t, top, right, back, color);
            AddTriangle(v, c, t, top, back, left, Darken(color, 0.9f)); AddTriangle(v, c, t, top, left, front, Lighten(color, 1.04f));
            AddTriangle(v, c, t, bottom, right, front, color); AddTriangle(v, c, t, bottom, back, right, Darken(color, 0.82f));
            AddTriangle(v, c, t, bottom, left, back, Darken(color, 0.88f)); AddTriangle(v, c, t, bottom, front, left, color);
        }

        private static void AppendBlade(List<Vector3> v, List<Color32> c, List<int> t, Vector3 root, Vector3 tipOffset, Color32 color)
        {
            var tip = root + tipOffset;
            var side = new Vector3(4f, 0f, 0f);
            AddTriangle(v, c, t, root - side, root + side, tip, color);
        }

        private static void AddQuad(List<Vector3> v, List<Color32> c, List<int> t, Vector3 a, Vector3 b, Vector3 d, Vector3 e, Color32 color)
        {
            var first = v.Count; v.Add(a); v.Add(b); v.Add(d); v.Add(e);
            c.Add(color); c.Add(color); c.Add(color); c.Add(color);
            t.Add(first); t.Add(first + 2); t.Add(first + 1); t.Add(first + 1); t.Add(first + 2); t.Add(first + 3);
        }

        private static void AddTriangle(List<Vector3> v, List<Color32> c, List<int> t, Vector3 a, Vector3 b, Vector3 d, Color32 color)
        {
            var first = v.Count; v.Add(a); v.Add(b); v.Add(d); c.Add(color); c.Add(color); c.Add(color); t.Add(first); t.Add(first + 1); t.Add(first + 2);
        }

        private static Color32 Darken(Color32 color, float factor) =>
            new Color32((byte)(color.r * factor), (byte)(color.g * factor), (byte)(color.b * factor), color.a);
        private static Color32 Lighten(Color32 color, float factor) =>
            new Color32((byte)Mathf.Min(255, color.r * factor), (byte)Mathf.Min(255, color.g * factor), (byte)Mathf.Min(255, color.b * factor), color.a);

        private static void SetMesh(MeshFilter filter, ref Mesh mesh, List<Vector3> vertices,
            List<Color32> colors, List<int> triangles)
        {
            if (filter == null) return;
            if (mesh == null) mesh = new Mesh { name = "Batched world viewport layer", indexFormat = IndexFormat.UInt32 };
            mesh.Clear(false);
            if (vertices == null || vertices.Count == 0) { filter.sharedMesh = mesh; return; }
            mesh.SetVertices(vertices); mesh.SetColors(colors); mesh.SetTriangles(triangles, 0, true);
            mesh.RecalculateNormals(); mesh.RecalculateBounds(); filter.sharedMesh = mesh;
        }

        private void OnDestroy()
        {
            if (_roadsMesh != null) Destroy(_roadsMesh); if (_regionsMesh != null) Destroy(_regionsMesh);
            if (_poisMesh != null) Destroy(_poisMesh); if (_decorationsMesh != null) Destroy(_decorationsMesh);
            if (_trafficMesh != null) Destroy(_trafficMesh);
            if (_ownedOpaqueMaterial != null) Destroy(_ownedOpaqueMaterial);
            if (_ownedTransparentMaterial != null) Destroy(_ownedTransparentMaterial);
        }

        private sealed class Target
        {
            public readonly Vector3 Position;
            public readonly string Detail;
            public Target(Vector3 position, string detail) { Position = position; Detail = detail; }
        }
    }
}
