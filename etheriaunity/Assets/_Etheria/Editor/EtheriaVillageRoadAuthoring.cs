#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using Etheria.Runtime.Features.Village;
using Etheria.Runtime.WorldPresentation;
using Unity.AI.Navigation;
using Unity.Behavior;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.AI;
using UnityEngine.SceneManagement;
using UnityEngine.Splines;
using Unity.Mathematics;

namespace Etheria.EditorTools
{
    /// <summary>
    /// One-time scene authoring tools. Outputs are regular editable scene objects, spline assets,
    /// baked meshes, a NavMeshData asset and profession profiles; no road mesh is built at runtime.
    /// </summary>
    public static class EtheriaVillageRoadAuthoring
    {
        private const string ScenePath = "Assets/_Etheria/Scenes/Village.unity";
        private const string TerrainAssetFolder = "Assets/_Etheria/Art/Terrain/VillageVoxel";
        private const string ProfileFolder = "Assets/_Etheria/Art/Characters/Village/Profiles";
        private const string NpcPrefabPath = "Assets/_Etheria/Art/Characters/Village/VillageResident.prefab";
        private const string KnightPath = "Assets/_Etheria/Art/Resources/WorldMapEntities/KayKitAdventurers/Knight.glb";
        private const string RoadLayerName = "Village Walkable";
        private const string RoadAreaName = "Village Road";
        private const string NetworkName = "Road Network · editable splines";

        private sealed class MeshAccumulator
        {
            private readonly List<Vector3> _vertices = new List<Vector3>();
            private readonly List<Vector2> _uvs = new List<Vector2>();
            private readonly List<int>[] _triangles = new List<int>[10];

            public MeshAccumulator() { for (var i = 0; i < _triangles.Length; i++) _triangles[i] = new List<int>(); }

            public void Quad(Vector3 a, Vector3 b, Vector3 c, Vector3 d, int material)
            {
                var first = _vertices.Count;
                _vertices.Add(a); _vertices.Add(b); _vertices.Add(c); _vertices.Add(d);
                _uvs.Add(new Vector2(a.x, a.z)); _uvs.Add(new Vector2(b.x, b.z));
                _uvs.Add(new Vector2(c.x, c.z)); _uvs.Add(new Vector2(d.x, d.z));
                var tris = _triangles[Mathf.Clamp(material, 0, _triangles.Length - 1)];
                if (Vector3.Cross(b - a, c - a).y >= 0f)
                {
                    tris.Add(first); tris.Add(first + 1); tris.Add(first + 2);
                    tris.Add(first); tris.Add(first + 2); tris.Add(first + 3);
                }
                else
                {
                    tris.Add(first); tris.Add(first + 2); tris.Add(first + 1);
                    tris.Add(first); tris.Add(first + 3); tris.Add(first + 2);
                }
            }

            public Mesh Build(string name)
            {
                var mesh = new Mesh { name = name, indexFormat = _vertices.Count > 65535
                    ? UnityEngine.Rendering.IndexFormat.UInt32 : UnityEngine.Rendering.IndexFormat.UInt16 };
                mesh.SetVertices(_vertices);
                mesh.SetUVs(0, _uvs);
                mesh.subMeshCount = _triangles.Length;
                for (var i = 0; i < _triangles.Length; i++) mesh.SetTriangles(_triangles[i], i, false);
                mesh.RecalculateNormals();
                mesh.RecalculateBounds();
                return mesh;
            }
        }

        [MenuItem("Etheria/Village/Build editable roads, navigation and NPC routines", priority = 26)]
        public static void BuildEditableVillageSystems()
        {
            var scene = EnsureVillageSceneLoaded();
            if (!scene.IsValid()) return;
            var root = FindRoot(scene, "Etheria Village · Canonical Composition");
            var terrain = root != null ? FindDescendant(root.transform, "Terreno voxel · Aldea") : null;
            if (root == null || terrain == null)
            {
                Debug.LogError("No encontré la raíz o el terreno voxel de Village.unity. No se cambió la escena.");
                return;
            }

            var roadNetwork = BuildRoadNetwork(terrain, scene);
            SetupVillageNavigation(root, terrain, scene);
            CreateProfessionAssets();
            var director = EnsureNpcDirector(root, roadNetwork);
            var presenter = root.GetComponentInChildren<VillageRuntimePresenter>(true);
            if (presenter != null)
                presenter.Configure(LoadCatalog(), FindSlots(root), director);

            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene);
            AssetDatabase.SaveAssets();
            Debug.Log("Aldea lista: caminos spline editables, mallas horneadas, NavMesh con obstáculos de edificios, anchors de entrada/trabajo y rutinas de NPC basadas en horario/colas reales. Abrí los SplineContainer bajo Road Network para editar curvas; el menú Etheria/Village permite volver a hornear.");
        }

        [MenuItem("Etheria/Village/Bake editable spline road meshes", priority = 27)]
        public static void BakeEditableRoadMeshes()
        {
            var scene = EnsureVillageSceneLoaded();
            if (!scene.IsValid()) return;
            var root = FindRoot(scene, "Etheria Village · Canonical Composition");
            var terrain = root != null ? FindDescendant(root.transform, "Terreno voxel · Aldea") : null;
            if (terrain == null) { Debug.LogError("No se encontró el terreno voxel de la aldea."); return; }
            var networkObject = FindDescendant(terrain, NetworkName);
            if (networkObject == null) { BuildEditableVillageSystems(); return; }
            var network = networkObject.GetComponent<VillageRoadNetwork>();
            if (network == null) { Debug.LogError("Falta VillageRoadNetwork en la escena."); return; }
            foreach (var road in network.Roads) BakeRoad(road);
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene);
            AssetDatabase.SaveAssets();
        }

        [MenuItem("Etheria/Village/Bake NavMesh and building obstacles", priority = 28)]
        public static void BakeVillageNavMesh()
        {
            var scene = EnsureVillageSceneLoaded();
            if (!scene.IsValid()) return;
            var root = FindRoot(scene, "Etheria Village · Canonical Composition");
            var terrain = root != null ? FindDescendant(root.transform, "Terreno voxel · Aldea") : null;
            if (root == null || terrain == null) { Debug.LogError("No se encontró la composición de aldea."); return; }
            SetupVillageNavigation(root, terrain, scene);
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene);
            AssetDatabase.SaveAssets();
        }

        [MenuItem("Etheria/Village/Simulate and bake natural foot-wear mask", priority = 29)]
        public static void BakeNaturalWearMask()
        {
            var scene = EnsureVillageSceneLoaded();
            var root = scene.IsValid() ? FindRoot(scene, "Etheria Village · Canonical Composition") : null;
            if (root == null) return;
            var terrain = FindDescendant(root.transform, "Terreno voxel · Aldea");
            var networkTransform = terrain != null ? FindDescendant(terrain, NetworkName) : null;
            var ground = terrain != null ? FindDescendant(terrain, "Ground · continuous voxel plateau") : null;
            var network = networkTransform != null ? networkTransform.GetComponent<VillageRoadNetwork>() : null;
            var groundFilter = ground != null ? ground.GetComponent<MeshFilter>() : null;
            if (network == null || groundFilter == null || groundFilter.sharedMesh == null)
            {
                Debug.LogError("Hornea primero las rutas y el NavMesh antes de simular desgaste.");
                return;
            }

            const int resolution = 256;
            var bounds = groundFilter.sharedMesh.bounds;
            var worldBounds = TransformBounds(groundFilter.transform, bounds);
            var intensity = new float[resolution * resolution];
            var slots = FindSlots(root);
            var routineProfiles = LoadProfessionAssets();
            var simulatedTrips = 0;
            foreach (var profile in routineProfiles)
            {
                if (profile == null || profile.RequiresActiveBuildQueue || profile.RequiresActiveResearchQueue || profile.RequiresActiveTrainingQueue) continue;
                var windows = profile.Schedule != null ? profile.Schedule.Windows : Array.Empty<VillageNpcScheduleWindow>();
                foreach (var window in windows)
                {
                    if (window.activity == VillageNpcActivity.Rest) continue;
                    var targetType = !string.IsNullOrWhiteSpace(window.targetBuildingType) && !window.targetBuildingType.StartsWith("$", StringComparison.Ordinal)
                        ? window.targetBuildingType : profile.PrimaryBuildingType;
                    foreach (var target in slots)
                    {
                        if (target == null || target.WorkPoint == null ||
                            (!string.IsNullOrWhiteSpace(targetType) && !string.Equals(target.BuildingType, targetType, StringComparison.OrdinalIgnoreCase))) continue;
                        foreach (var source in slots)
                        {
                            if (source == null || source == target || source.EntrancePoint == null) continue;
                            var path = new NavMeshPath();
                            if (!NavMesh.CalculatePath(source.EntrancePoint.position, target.WorkPoint.position, NavMesh.AllAreas, path) ||
                                path.status != NavMeshPathStatus.PathComplete) continue;
                            StampPath(path.corners, intensity, resolution, worldBounds, window.activity == VillageNpcActivity.Trade ? 0.85f : 0.55f);
                            simulatedTrips++;
                            if (simulatedTrips >= 240) break;
                        }
                        if (simulatedTrips >= 240) break;
                    }
                    if (simulatedTrips >= 240) break;
                }
                if (simulatedTrips >= 240) break;
            }

            var maskPath = TerrainAssetFolder + "/VillageNaturalWearMask.png";
            EnsureFolder(TerrainAssetFolder);
            var texture = new Texture2D(resolution, resolution, TextureFormat.R8, false, true) { name = "VillageNaturalWearMask", wrapMode = TextureWrapMode.Clamp, filterMode = FilterMode.Bilinear };
            var pixels = new Color32[resolution * resolution];
            for (var i = 0; i < pixels.Length; i++)
            {
                var value = Mathf.Clamp01(intensity[i]);
                pixels[i] = new Color32((byte)Mathf.RoundToInt(value * 255f), 0, 0, 255);
            }
            texture.SetPixels32(pixels);
            texture.Apply(false, false);
            File.WriteAllBytes(maskPath, texture.EncodeToPNG());
            UnityEngine.Object.DestroyImmediate(texture);
            AssetDatabase.ImportAsset(maskPath, ImportAssetOptions.ForceUpdate);
            var mask = AssetDatabase.LoadAssetAtPath<Texture2D>(maskPath);
            var wearOverlay = BuildWearOverlay(intensity, resolution, worldBounds, networkTransform);
            var networkSerialized = new SerializedObject(network);
            networkSerialized.FindProperty("naturalWearMask").objectReferenceValue = mask;
            networkSerialized.FindProperty("wearSimulationTrips").intValue = simulatedTrips;
            networkSerialized.FindProperty("wearOverlayRenderer").objectReferenceValue = wearOverlay;
            networkSerialized.ApplyModifiedPropertiesWithoutUndo();
            EditorUtility.SetDirty(network);
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene);
            Debug.Log($"Máscara y overlay de desgaste natural horneados desde {simulatedTrips} recorridos válidos del NavMesh. La textura queda disponible para retocar desde Unity; los constructores solo aparecen en runtime cuando hay una cola real.");
        }

        private static Renderer BuildWearOverlay(float[] intensity, int resolution, Bounds worldBounds, Transform parent)
        {
            var vertices = new List<Vector3>();
            var colors = new List<Color>();
            var triangles = new List<int>();
            var cellX = worldBounds.size.x / resolution;
            var cellZ = worldBounds.size.z / resolution;
            var y = worldBounds.min.y + 0.055f;
            for (var py = 0; py < resolution; py++)
            for (var px = 0; px < resolution; px++)
            {
                var value = intensity[py * resolution + px];
                if (value < 0.08f) continue;
                var center = new Vector3(worldBounds.min.x + (px + 0.5f) * cellX, y,
                    worldBounds.min.z + (py + 0.5f) * cellZ);
                center = parent.InverseTransformPoint(center);
                var start = vertices.Count;
                vertices.Add(center + new Vector3(-cellX * .52f, 0f, -cellZ * .52f));
                vertices.Add(center + new Vector3(cellX * .52f, 0f, -cellZ * .52f));
                vertices.Add(center + new Vector3(cellX * .52f, 0f, cellZ * .52f));
                vertices.Add(center + new Vector3(-cellX * .52f, 0f, cellZ * .52f));
                var color = new Color(.28f, .20f, .12f, Mathf.Clamp01(value * .62f));
                colors.Add(color); colors.Add(color); colors.Add(color); colors.Add(color);
                triangles.Add(start); triangles.Add(start + 2); triangles.Add(start + 1);
                triangles.Add(start); triangles.Add(start + 3); triangles.Add(start + 2);
            }
            var mesh = new Mesh { name = "VillageNaturalWearOverlay",
                indexFormat = vertices.Count > 65535 ? UnityEngine.Rendering.IndexFormat.UInt32 : UnityEngine.Rendering.IndexFormat.UInt16 };
            mesh.SetVertices(vertices); mesh.SetColors(colors); mesh.SetTriangles(triangles, 0, false);
            mesh.RecalculateNormals(); mesh.RecalculateBounds();
            mesh = SaveMesh(TerrainAssetFolder + "/VillageNaturalWearOverlay.asset", mesh);
            var overlay = FindDescendant(parent, "Simulated natural road wear · baked");
            if (overlay == null)
            {
                overlay = new GameObject("Simulated natural road wear · baked").transform;
                overlay.SetParent(parent, false);
            }
            var filter = overlay.gameObject.GetComponent<MeshFilter>();
            if (filter == null) filter = overlay.gameObject.AddComponent<MeshFilter>();
            if (filter == null || filter.gameObject != overlay.gameObject)
            {
                Debug.LogError("No se pudo adjuntar el MeshFilter al overlay de desgaste.");
                UnityEngine.Object.DestroyImmediate(mesh);
                return null;
            }
            filter.sharedMesh = mesh;
            var renderer = overlay.gameObject.GetComponent<MeshRenderer>();
            if (renderer == null) renderer = overlay.gameObject.AddComponent<MeshRenderer>();
            if (renderer == null)
            {
                Debug.LogError("No se pudo adjuntar el MeshRenderer al overlay de desgaste.");
                return null;
            }
            renderer.sharedMaterial = LoadWearMaterial();
            return renderer;
        }

        private static Material LoadWearMaterial()
        {
            const string materialPath = TerrainAssetFolder + "/VillageNaturalWearOverlay.mat";
            var material = AssetDatabase.LoadAssetAtPath<Material>(materialPath);
            if (material != null) return material;
            var shader = Shader.Find("Etheria/Village Natural Wear");
            if (shader == null) shader = Shader.Find("Universal Render Pipeline/Unlit");
            material = new Material(shader) { name = "Village Natural Wear · translucent vertex color" };
            if (material.HasProperty("_Surface")) material.SetFloat("_Surface", 1f);
            if (material.HasProperty("_ZWrite")) material.SetFloat("_ZWrite", 0f);
            material.renderQueue = (int)UnityEngine.Rendering.RenderQueue.Transparent;
            AssetDatabase.CreateAsset(material, materialPath);
            return material;
        }

        private static VillageRoadNetwork BuildRoadNetwork(Transform terrain, Scene scene)
        {
            var existing = FindDescendant(terrain, NetworkName);
            if (existing != null)
            {
                var existingNetwork = existing.GetComponent<VillageRoadNetwork>();
                if (existingNetwork != null)
                {
                    foreach (var road in existingNetwork.Roads) BakeRoad(road);
                    return existingNetwork;
                }
                UnityEngine.Object.DestroyImmediate(existing.gameObject);
            }

            var legacy = FindDescendant(terrain, "Paths · plaza and cobblestone spokes");
            var legacyRenderer = legacy != null ? legacy.GetComponent<MeshRenderer>() : null;
            var materials = legacyRenderer != null ? legacyRenderer.sharedMaterials : Array.Empty<Material>();
            if (materials.Length < 10)
            {
                Debug.LogError("No encontré el conjunto de materiales original de caminos; preservo el mesh antiguo y cancelo la conversión.");
                return null;
            }

            var networkObject = new GameObject(NetworkName);
            networkObject.transform.SetParent(terrain, false);
            var network = networkObject.AddComponent<VillageRoadNetwork>();
            var walkableLayer = EnsureLayer(RoadLayerName);
            var area = EnsureRoadArea();
            var plaza = BuildPlaza(networkObject.transform, materials, walkableLayer, area);
            var seeds = VillageVoxelTerrainBaker.RoadSeedPoints;
            var roads = new List<VillageRoadSpline>(seeds.Length);
            for (var i = 0; i < seeds.Length; i++)
            {
                var routeObject = new GameObject($"Road {i + 1:00} · spline");
                routeObject.transform.SetParent(networkObject.transform, false);
                var container = routeObject.AddComponent<SplineContainer>();
                var spline = new Spline();
                foreach (var point in seeds[i])
                    spline.Add(new BezierKnot(new float3(point.x, 0.025f, point.z)));
                spline.SetTangentMode(TangentMode.AutoSmooth);
                container.Spline = spline;
                var road = routeObject.AddComponent<VillageRoadSpline>();
                var meshObject = new GameObject("Baked cobble and packed-earth mesh");
                meshObject.transform.SetParent(routeObject.transform, false);
                meshObject.layer = walkableLayer;
                var filter = meshObject.AddComponent<MeshFilter>();
                var renderer = meshObject.AddComponent<MeshRenderer>();
                renderer.sharedMaterials = materials;
                var collider = meshObject.AddComponent<MeshCollider>();
                var modifier = meshObject.AddComponent<NavMeshModifier>();
                modifier.overrideArea = area >= 0;
                modifier.area = Mathf.Max(0, area);
                modifier.applyToChildren = true;
                road.Configure($"village-road-{i + 1:00}", VillageRoadKind.BuiltRoad, 1.45f, container, filter, collider);
                BakeRoad(road);
                roads.Add(road);
                Undo.RegisterCreatedObjectUndo(routeObject, "Create editable village road spline");
            }
            network.Configure(roads.ToArray(), plaza.transform);
            if (legacy != null)
            {
                legacy.name = "Legacy baked paths · preserved as recovery copy";
                legacy.gameObject.SetActive(false);
            }
            Undo.RegisterCreatedObjectUndo(networkObject, "Create editable village road network");
            if (legacyRenderer != null) Debug.Log("El mesh anterior queda desactivado como respaldo; la aldea usa ahora ocho SplineContainer editables y la plaza horneada.");
            return network;
        }

        private static GameObject BuildPlaza(Transform parent, Material[] materials, int layer, int roadArea)
        {
            var builder = new MeshAccumulator();
            for (var x = -6; x <= 6; x++)
            for (var z = -6; z <= 6; z++)
            {
                var jitterX = (Hash(x + 13, z + 19) - .5f) * .06f;
                var jitterZ = (Hash(x + 29, z + 7) - .5f) * .06f;
                var cx = x * .45f + jitterX;
                var cz = z * .45f + jitterZ;
                var half = .205f + Hash(x + 3, z + 31) * .018f;
                builder.Quad(new Vector3(cx - half, .075f, cz - half), new Vector3(cx + half, .075f, cz - half),
                    new Vector3(cx + half, .075f, cz + half), new Vector3(cx - half, .075f, cz + half),
                    Hash(x, z + 51) > .82f ? 9 : 8);
            }
            var plaza = new GameObject("Plaza · baked cobblestone");
            plaza.transform.SetParent(parent, false);
            plaza.layer = layer;
            var mesh = SaveMesh(TerrainAssetFolder + "/VillageRoadPlaza.asset", builder.Build("Village plaza · hand-worn cobblestone"));
            plaza.AddComponent<MeshFilter>().sharedMesh = mesh;
            plaza.AddComponent<MeshRenderer>().sharedMaterials = materials;
            plaza.AddComponent<MeshCollider>().sharedMesh = mesh;
            var modifier = plaza.AddComponent<NavMeshModifier>();
            modifier.overrideArea = roadArea >= 0;
            modifier.area = Mathf.Max(0, roadArea);
            return plaza;
        }

        private static void BakeRoad(VillageRoadSpline road)
        {
            if (road == null || road.SplineContainer == null || road.BakedMeshFilter == null) return;
            var container = road.SplineContainer;
            if (container.Splines.Count == 0 || container.Splines[0].Count < 2) return;
            var builder = new MeshAccumulator();
            var sampleCount = Mathf.Max(12, (container.Splines[0].Count - 1) * road.SamplesPerCurve);
            var points = new Vector3[sampleCount + 1];
            var tangents = new Vector3[sampleCount + 1];
            for (var i = 0; i <= sampleCount; i++)
            {
                var t = i / (float)sampleCount;
                points[i] = (Vector3)container.EvaluatePosition(0, t);
                tangents[i] = (Vector3)container.EvaluateTangent(0, t);
                points[i].y = .035f;
                tangents[i].y = 0f;
                if (tangents[i].sqrMagnitude < .0001f && i > 0) tangents[i] = points[i] - points[i - 1];
                tangents[i] = tangents[i].sqrMagnitude > .0001f ? tangents[i].normalized : Vector3.forward;
            }

            var halfWidth = road.Width * 0.5f;
            for (var i = 0; i < sampleCount; i++)
            {
                var sideA = new Vector3(-tangents[i].z, 0f, tangents[i].x) * halfWidth;
                var sideB = new Vector3(-tangents[i + 1].z, 0f, tangents[i + 1].x) * halfWidth;
                builder.Quad(points[i] - sideA, points[i] + sideA, points[i + 1] + sideB,
                    points[i + 1] - sideB, 7);
            }

            var paverStep = Mathf.Max(1, Mathf.RoundToInt(sampleCount / Mathf.Max(1f, Vector3.Distance(points[0], points[sampleCount]) / .48f)));
            var paverIndex = 0;
            for (var i = 0; i <= sampleCount; i += paverStep)
            {
                var side = new Vector3(-tangents[i].z, 0f, tangents[i].x);
                for (var lane = -1; lane <= 1; lane++)
                {
                    var jitter = (Hash(i + paverIndex, lane + 9) - .5f) * .09f;
                    var center = points[i] + side * (lane * road.Width * .27f + jitter);
                    var forward = tangents[i] * .19f;
                    var lateral = side * (.10f + Hash(paverIndex + lane, i + 7) * .035f);
                    center.y = .078f + (Hash(paverIndex, lane + 30) * .009f);
                    builder.Quad(center - forward - lateral, center + forward - lateral,
                        center + forward + lateral, center - forward + lateral,
                        Hash(paverIndex, lane + 31) > .75f ? 9 : 8);
                }
                paverIndex++;
            }

            var mesh = SaveMesh(TerrainAssetFolder + "/" + ToSafeAssetName(road.StableId) + ".asset",
                builder.Build(road.StableId + " · packed-earth base and stone pavers"));
            road.BakedMeshFilter.sharedMesh = mesh;
            if (road.BakedMeshCollider != null) road.BakedMeshCollider.sharedMesh = mesh;
            var renderer = road.BakedMeshFilter.GetComponent<MeshRenderer>();
            if (renderer != null) renderer.sharedMaterials = FindSharedRoadMaterials();
            EditorUtility.SetDirty(road);
        }

        private static Material[] FindSharedRoadMaterials()
        {
            var scene = SceneManager.GetSceneByPath(ScenePath);
            var root = FindRoot(scene, "Etheria Village · Canonical Composition");
            var terrain = root != null ? FindDescendant(root.transform, "Terreno voxel · Aldea") : null;
            var legacy = terrain != null ? FindDescendant(terrain, "Legacy baked paths · preserved as recovery copy") : null;
            var renderer = legacy != null ? legacy.GetComponent<MeshRenderer>() : null;
            if (renderer == null && terrain != null)
            {
                var all = terrain.GetComponentsInChildren<MeshRenderer>(true);
                foreach (var candidate in all)
                    if (candidate.sharedMaterials != null && candidate.sharedMaterials.Length >= 10) return candidate.sharedMaterials;
            }
            return renderer != null ? renderer.sharedMaterials : Array.Empty<Material>();
        }

        private static void SetupVillageNavigation(GameObject root, Transform terrain, Scene scene)
        {
            var walkableLayer = EnsureLayer(RoadLayerName);
            var roadArea = EnsureRoadArea();
            var ground = FindDescendant(terrain, "Ground · continuous voxel plateau");
            if (ground == null) { Debug.LogError("No se encontró el mesh collider del terreno para hornear navegación."); return; }
            SetLayerRecursively(ground.gameObject, walkableLayer);
            var groundCollider = ground.GetComponent<MeshCollider>();
            if (groundCollider == null) groundCollider = ground.gameObject.AddComponent<MeshCollider>();
            if (groundCollider.sharedMesh == null) groundCollider.sharedMesh = ground.GetComponent<MeshFilter>()?.sharedMesh;

            var slots = FindSlots(root);
            foreach (var slot in slots)
            {
                if (slot == null) continue;
                slot.EnsureNavigationAnchorsAndObstacle();
                EditorUtility.SetDirty(slot);
            }

            var networkObject = FindDescendant(terrain, NetworkName);
            var network = networkObject != null ? networkObject.GetComponent<VillageRoadNetwork>() : null;
            if (network != null)
                foreach (var road in network.Roads)
                {
                    if (road?.BakedMeshFilter == null) continue;
                    SetLayerRecursively(road.BakedMeshFilter.gameObject, walkableLayer);
                    var modifier = road.BakedMeshFilter.GetComponent<NavMeshModifier>();
                    if (modifier == null) modifier = road.BakedMeshFilter.gameObject.AddComponent<NavMeshModifier>();
                    modifier.overrideArea = roadArea >= 0;
                    modifier.area = Mathf.Max(0, roadArea);
                    modifier.applyToChildren = true;
                }

            var surface = root.GetComponent<NavMeshSurface>();
            if (surface == null) surface = root.AddComponent<NavMeshSurface>();
            surface.collectObjects = CollectObjects.All;
            surface.useGeometry = NavMeshCollectGeometry.PhysicsColliders;
            surface.layerMask = 1 << walkableLayer;
            surface.defaultArea = 0;
            surface.agentTypeID = NavMesh.GetSettingsByIndex(0).agentTypeID;
            surface.overrideTileSize = true;
            surface.tileSize = 128;
            surface.overrideVoxelSize = true;
            surface.voxelSize = 0.11f;
            surface.BuildNavMesh();
            if (surface.navMeshData != null && !EditorUtility.IsPersistent(surface.navMeshData))
            {
                var savedData = SaveNavMesh(TerrainAssetFolder + "/VillageNavMeshData.asset", surface.navMeshData);
                surface.navMeshData = savedData;
                surface.RemoveData();
                surface.AddData();
            }
            EditorUtility.SetDirty(surface);
            Debug.Log($"NavMesh aldea horneado: terreno/caminos en layer '{RoadLayerName}', {slots.Length} entradas de edificio con obstacle carving y {Mathf.Max(0, roadArea)} = área preferida de calle.");
        }

        private static VillageNpcDirector EnsureNpcDirector(GameObject root, VillageRoadNetwork network)
        {
            var director = root.GetComponent<VillageNpcDirector>();
            if (director == null) director = root.AddComponent<VillageNpcDirector>();
            var presenter = root.GetComponentInChildren<VillageRuntimePresenter>(true);
            var environment = root.GetComponent<EtheriaEnvironmentController>();
            var slots = FindSlots(root);
            var actorPrefab = BuildNpcPrefab();
            var profiles = LoadProfessionAssets();
            director.Configure(profiles, slots, network, environment, actorPrefab);
            EditorUtility.SetDirty(director);
            if (presenter != null)
            {
                var catalog = LoadCatalog();
                presenter.Configure(catalog, slots, director);
                EditorUtility.SetDirty(presenter);
            }
            return director;
        }

        private static void CreateProfessionAssets()
        {
            EnsureFolder("Assets/_Etheria/Art/Characters");
            EnsureFolder("Assets/_Etheria/Art/Characters/Village");
            EnsureFolder(ProfileFolder);
            CreateSchedule("Residents", new[]
            {
                Window(6, 12, VillageNpcActivity.Work, "FARM"), Window(12, 16, VillageNpcActivity.Trade, "MARKET"),
                Window(16, 20, VillageNpcActivity.Work, "FARM"), Window(20, 6, VillageNpcActivity.Rest, "FARM"),
            });
            CreateSchedule("Merchant", new[]
            {
                Window(6, 20, VillageNpcActivity.Trade, "MARKET"), Window(20, 6, VillageNpcActivity.Rest, "MARKET"),
            });
            CreateSchedule("Scholar", new[]
            {
                Window(7, 18, VillageNpcActivity.Work, "LIBRARY"), Window(18, 7, VillageNpcActivity.Rest, "LIBRARY"),
            });
            CreateSchedule("Guard", new[]
            {
                Window(6, 22, VillageNpcActivity.Patrol, "TOWER"), Window(22, 6, VillageNpcActivity.Guard, "BARRACKS"),
            });
            CreateSchedule("Builder", new[]
            {
                Window(6, 20, VillageNpcActivity.Work, "$BUILD_QUEUE"), Window(20, 6, VillageNpcActivity.Rest, "TOWN_HALL"),
            });

            CreateProfession("Residents", "Habitante", 3, new[] { "FARM" }, "FARM", false, false, false);
            CreateProfession("Merchant", "Comerciante", 2, new[] { "MARKET" }, "MARKET", false, false, false);
            CreateProfession("Scholar", "Erudito", 1, new[] { "LIBRARY" }, "LIBRARY", false, false, false);
            CreateProfession("Guard", "Guardia", 2, new[] { "BARRACKS" }, "TOWER", false, false, false);
            CreateProfession("Builder", "Constructor", 2, Array.Empty<string>(), "$BUILD_QUEUE", true, false, false);
            AssetDatabase.SaveAssets();
        }

        private static VillageNpcScheduleProfile CreateSchedule(string id, VillageNpcScheduleWindow[] windows)
        {
            var path = ProfileFolder + "/Schedule_" + id + ".asset";
            var asset = AssetDatabase.LoadAssetAtPath<VillageNpcScheduleProfile>(path);
            if (asset == null)
            {
                asset = ScriptableObject.CreateInstance<VillageNpcScheduleProfile>();
                AssetDatabase.CreateAsset(asset, path);
            }
            asset.Configure(windows);
            EditorUtility.SetDirty(asset);
            return asset;
        }

        private static VillageNpcProfessionProfile CreateProfession(string id, string label, int count,
            string[] requiredBuildings, string primaryBuilding, bool buildQueue, bool researchQueue, bool trainingQueue)
        {
            var path = ProfileFolder + "/Profession_" + id + ".asset";
            var asset = AssetDatabase.LoadAssetAtPath<VillageNpcProfessionProfile>(path);
            if (asset == null)
            {
                asset = ScriptableObject.CreateInstance<VillageNpcProfessionProfile>();
                AssetDatabase.CreateAsset(asset, path);
            }
            var schedule = AssetDatabase.LoadAssetAtPath<VillageNpcScheduleProfile>(ProfileFolder + "/Schedule_" + id + ".asset");
            asset.Configure(id.ToLowerInvariant(), label, count, requiredBuildings, primaryBuilding, schedule,
                buildQueue, researchQueue, trainingQueue);
            EditorUtility.SetDirty(asset);
            return asset;
        }

        private static VillageNpcScheduleWindow Window(int start, int end, VillageNpcActivity activity, string target) =>
            new VillageNpcScheduleWindow { startHour = start, endHour = end, activity = activity, targetBuildingType = target };

        private static VillageNpcProfessionProfile[] LoadProfessionAssets()
        {
            var result = new List<VillageNpcProfessionProfile>();
            foreach (var guid in AssetDatabase.FindAssets("t:VillageNpcProfessionProfile", new[] { ProfileFolder }))
            {
                var asset = AssetDatabase.LoadAssetAtPath<VillageNpcProfessionProfile>(AssetDatabase.GUIDToAssetPath(guid));
                if (asset != null) result.Add(asset);
            }
            result.Sort((a, b) => string.CompareOrdinal(a.ProfessionId, b.ProfessionId));
            return result.ToArray();
        }

        private static GameObject BuildNpcPrefab()
        {
            EnsureFolder("Assets/_Etheria/Art/Characters");
            EnsureFolder("Assets/_Etheria/Art/Characters/Village");
            var source = AssetDatabase.LoadAssetAtPath<GameObject>(KnightPath);
            if (source == null)
            {
                Debug.LogError("No se pudo cargar Knight.glb; el director queda configurado pero no instanciará personajes hasta asignar un prefab.");
                return AssetDatabase.LoadAssetAtPath<GameObject>(NpcPrefabPath);
            }
            var root = new GameObject("Village Resident · Knight rig");
            var visual = PrefabUtility.InstantiatePrefab(source) as GameObject;
            if (visual == null) visual = UnityEngine.Object.Instantiate(source);
            visual.name = "Animated KayKit Knight";
            visual.transform.SetParent(root.transform, false);
            visual.transform.localPosition = Vector3.zero;
            visual.transform.localRotation = Quaternion.identity;
            visual.transform.localScale = Vector3.one * 0.72f;
            root.AddComponent<NavMeshAgent>();
            var npc = root.AddComponent<VillageNpcAgent>();
            var behavior = root.AddComponent<BehaviorGraphAgent>();
            var animation = visual.GetComponentInChildren<Animation>(true);
            var serialized = new SerializedObject(npc);
            serialized.FindProperty("characterAnimation").objectReferenceValue = animation;
            serialized.FindProperty("behaviorAgent").objectReferenceValue = behavior;
            serialized.ApplyModifiedPropertiesWithoutUndo();
            var prefab = PrefabUtility.SaveAsPrefabAsset(root, NpcPrefabPath);
            UnityEngine.Object.DestroyImmediate(root);
            return prefab;
        }

        private static NavMeshData SaveNavMesh(string path, NavMeshData data)
        {
            EnsureFolder(Path.GetDirectoryName(path)?.Replace('\\', '/'));
            var existing = AssetDatabase.LoadAssetAtPath<NavMeshData>(path);
            if (existing == null) { AssetDatabase.CreateAsset(data, path); return data; }
            EditorUtility.CopySerialized(data, existing);
            UnityEngine.Object.DestroyImmediate(data);
            EditorUtility.SetDirty(existing);
            return existing;
        }

        private static Mesh SaveMesh(string path, Mesh mesh)
        {
            EnsureFolder(Path.GetDirectoryName(path)?.Replace('\\', '/'));
            var existing = AssetDatabase.LoadAssetAtPath<Mesh>(path);
            if (existing == null) { AssetDatabase.CreateAsset(mesh, path); return mesh; }
            EditorUtility.CopySerialized(mesh, existing);
            UnityEngine.Object.DestroyImmediate(mesh);
            EditorUtility.SetDirty(existing);
            return existing;
        }

        private static int EnsureLayer(string layerName)
        {
            var existing = LayerMask.NameToLayer(layerName);
            if (existing >= 0) return existing;
            var manager = AssetDatabase.LoadAllAssetsAtPath("ProjectSettings/TagManager.asset")[0];
            var serialized = new SerializedObject(manager);
            var layers = serialized.FindProperty("layers");
            for (var i = 8; i < layers.arraySize; i++)
            {
                var slot = layers.GetArrayElementAtIndex(i);
                if (!string.IsNullOrWhiteSpace(slot.stringValue)) continue;
                slot.stringValue = layerName;
                serialized.ApplyModifiedProperties();
                AssetDatabase.SaveAssets();
                return i;
            }
            Debug.LogError("No queda un layer libre para la geometría transitable de la aldea.");
            return 0;
        }

        private static int EnsureRoadArea()
        {
            var settings = AssetDatabase.LoadAllAssetsAtPath("ProjectSettings/NavMeshAreas.asset")[0];
            var serialized = new SerializedObject(settings);
            var areas = serialized.FindProperty("areas");
            for (var i = 3; i < areas.arraySize; i++)
            {
                var element = areas.GetArrayElementAtIndex(i);
                if (element.FindPropertyRelative("name").stringValue == RoadAreaName) return i;
            }
            for (var i = 3; i < areas.arraySize; i++)
            {
                var element = areas.GetArrayElementAtIndex(i);
                var name = element.FindPropertyRelative("name");
                if (!string.IsNullOrWhiteSpace(name.stringValue)) continue;
                name.stringValue = RoadAreaName;
                element.FindPropertyRelative("cost").floatValue = 0.72f;
                serialized.ApplyModifiedProperties();
                AssetDatabase.SaveAssets();
                return i;
            }
            Debug.LogWarning("No quedan áreas de navegación libres; las calles se mantendrán transitables con el costo Walkable.");
            return 0;
        }

        private static VillageBuildingCatalog LoadCatalog() => AssetDatabase.LoadAssetAtPath<VillageBuildingCatalog>("Assets/_Etheria/Art/Catalogs/VillageBuildingCatalog.asset");
        private static VillageBuildingSlot[] FindSlots(GameObject root) => root.GetComponentsInChildren<VillageBuildingSlot>(true);

        private static VillageBuildingSlot ResolveSlot(VillageBuildingSlot[] slots, string requested, string fallback)
        {
            var type = !string.IsNullOrWhiteSpace(requested) && !requested.StartsWith("$", StringComparison.Ordinal) ? requested : fallback;
            foreach (var slot in slots)
                if (slot != null && string.Equals(slot.BuildingType, type, StringComparison.OrdinalIgnoreCase)) return slot;
            return null;
        }

        private static void StampPath(Vector3[] corners, float[] intensity, int resolution, Bounds bounds, float amount)
        {
            if (corners == null || corners.Length < 2 || bounds.size.x <= 0f || bounds.size.z <= 0f) return;
            for (var segment = 1; segment < corners.Length; segment++)
            {
                var a = corners[segment - 1]; var b = corners[segment];
                var steps = Mathf.Max(1, Mathf.CeilToInt(Vector3.Distance(a, b) / 0.3f));
                for (var i = 0; i <= steps; i++)
                {
                    var point = Vector3.Lerp(a, b, i / (float)steps);
                    var x = Mathf.RoundToInt((point.x - bounds.min.x) / bounds.size.x * (resolution - 1));
                    var y = Mathf.RoundToInt((point.z - bounds.min.z) / bounds.size.z * (resolution - 1));
                    var radius = 2;
                    for (var oy = -radius; oy <= radius; oy++)
                    for (var ox = -radius; ox <= radius; ox++)
                    {
                        var px = x + ox; var py = y + oy;
                        if (px < 0 || py < 0 || px >= resolution || py >= resolution) continue;
                        var distance = Mathf.Sqrt(ox * ox + oy * oy);
                        if (distance > radius) continue;
                        var index = py * resolution + px;
                        intensity[index] = Mathf.Clamp01(intensity[index] + amount * (1f - distance / (radius + .5f)) * .15f);
                    }
                }
            }
        }

        private static Bounds TransformBounds(Transform transform, Bounds local)
        {
            var world = new Bounds(transform.TransformPoint(local.center), Vector3.zero);
            var extents = local.extents;
            for (var x = -1; x <= 1; x += 2)
            for (var y = -1; y <= 1; y += 2)
            for (var z = -1; z <= 1; z += 2)
                world.Encapsulate(transform.TransformPoint(local.center + Vector3.Scale(extents, new Vector3(x, y, z))));
            return world;
        }

        private static Scene EnsureVillageSceneLoaded()
        {
            var scene = SceneManager.GetSceneByPath(ScenePath);
            if (scene.IsValid() && scene.isLoaded) return scene;
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return default;
            return EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single);
        }

        private static GameObject FindRoot(Scene scene, string name)
        {
            if (!scene.IsValid() || !scene.isLoaded) return null;
            foreach (var root in scene.GetRootGameObjects()) if (root.name == name) return root;
            return null;
        }

        private static Transform FindDescendant(Transform parent, string name)
        {
            if (parent == null) return null;
            if (parent.name == name) return parent;
            for (var i = 0; i < parent.childCount; i++)
            {
                var result = FindDescendant(parent.GetChild(i), name);
                if (result != null) return result;
            }
            return null;
        }

        private static void SetLayerRecursively(GameObject target, int layer)
        {
            target.layer = layer;
            foreach (Transform child in target.transform) SetLayerRecursively(child.gameObject, layer);
        }

        private static float Hash(int x, int y)
        {
            unchecked
            {
                uint n = (uint)(x * 374761393 + y * 668265263);
                n = (n ^ (n >> 13)) * 1274126177u;
                n ^= n >> 16;
                return (n & 0x00ffffff) / 16777215f;
            }
        }

        private static string ToSafeAssetName(string value)
        {
            foreach (var invalid in Path.GetInvalidFileNameChars()) value = value.Replace(invalid, '_');
            return value.Replace(' ', '_');
        }

        private static void EnsureFolder(string path)
        {
            if (string.IsNullOrWhiteSpace(path) || AssetDatabase.IsValidFolder(path)) return;
            var parent = Path.GetDirectoryName(path)?.Replace('\\', '/');
            var leaf = Path.GetFileName(path);
            if (!string.IsNullOrEmpty(parent) && !AssetDatabase.IsValidFolder(parent)) EnsureFolder(parent);
            if (!string.IsNullOrEmpty(parent)) AssetDatabase.CreateFolder(parent, leaf);
        }
    }

    [CustomEditor(typeof(VillageRoadSpline))]
    public sealed class VillageRoadSplineInspector : UnityEditor.Editor
    {
        public override void OnInspectorGUI()
        {
            DrawDefaultInspector();
            EditorGUILayout.Space(8);
            if (GUILayout.Button("Bake this editable road mesh"))
                EtheriaVillageRoadAuthoring.BakeEditableRoadMeshes();
        }
    }
}
#endif
