#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using System.Text.RegularExpressions;
using Etheria.Runtime.Features.Village;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;

namespace Etheria.EditorTools
{
    /// <summary>
    /// One-time migration importer for the current shared village composition.
    /// After creation, the Unity scene transforms are the editable presentation source.
    /// </summary>
    public static class EtheriaVillageSceneAuthoring
    {
        private const string ScenePath = "Assets/_Etheria/Scenes/Village.unity";
        private const string CatalogPath = "Assets/_Etheria/Art/Catalogs/VillageBuildingCatalog.asset";
        private const string SourceLayoutPath = "Assets/_Etheria/Editor/SourceData/village-layout.json";
        private const string ExportLayoutPath = "Assets/_Etheria/Editor/Exports/village-layout-unity.json";
        private const float LayoutWidth = 42.64f;
        private const float LayoutDepth = 25.65f;
        private const float CompositionScale = 0.82f;
        private const float BuildingArtScale = 1.25f;

        private static readonly string[] Factions = { "blue", "green", "red", "yellow" };
        private static readonly BuildingSeed[] StarterBuildings =
        {
            new BuildingSeed("TOWN_HALL", "Ayuntamiento", 10, 10, "building_castle"),
            new BuildingSeed("BARRACKS", "Cuartel", 2, 10, "building_barracks", "building_archeryrange", "building_archeryrange", "building_blacksmith", "building_blacksmith"),
            new BuildingSeed("FARM", "Granja", 10, 2, "building_windmill"),
            new BuildingSeed("QUARRY", "Cantera", 2, 2, "building_blacksmith"),
            new BuildingSeed("GOLD_MINE", "Mina de oro", 18, 2, "building_mine"),
            new BuildingSeed("STABLE", "Establo", 16, 10, "building_home_A", "building_home_B", "building_home_B", "building_home_B", "building_home_B"),
            new BuildingSeed("ALLIANCE_CENTER", "Centro de alianzas", 2, 18, "building_tavern"),
            new BuildingSeed("LIBRARY", "Biblioteca", 10, 18, "building_church"),
            new BuildingSeed("STORAGE", "Almacén", 18, 18, "building_home_A", "building_home_B", "building_home_B", "building_home_B", "building_home_B"),
            new BuildingSeed("LUMBER_MILL", "Aserradero", 2, 6, "building_lumbermill"),
            new BuildingSeed("MARKET", "Mercado", 16, 14, "building_market"),
            new BuildingSeed("TOWER", "Torre", 22, 10, "building_tower_base", "building_tower_A", "building_tower_B", "building_tower_catapult", "building_tower_catapult"),
        };

        [MenuItem("Etheria/Village/Rebuild faction model catalog", priority = 20)]
        public static void RebuildModelCatalog()
        {
            BuildModelCatalog(out _);
        }

        [MenuItem("Etheria/Village/Open canonical scene %#F9", priority = 19)]
        public static void OpenCanonicalVillageScene()
        {
            if (!File.Exists(ScenePath))
            {
                Debug.LogError("Todavía no existe la escena canónica de aldea. Ejecutá Create canonical editable scene primero.");
                return;
            }
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return;
            EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single);
        }

        private static bool BuildModelCatalog(out VillageBuildingCatalog catalog)
        {
            EnsureFolder("Assets/_Etheria/Art/Catalogs");
            catalog = AssetDatabase.LoadAssetAtPath<VillageBuildingCatalog>(CatalogPath);
            if (catalog == null)
            {
                catalog = ScriptableObject.CreateInstance<VillageBuildingCatalog>();
                AssetDatabase.CreateAsset(catalog, CatalogPath);
            }

            var entries = new List<VillageBuildingModels>(StarterBuildings.Length);
            var missing = new List<string>();
            foreach (var seed in StarterBuildings)
            {
                var factions = new VillageFactionModels[Factions.Length];
                for (var factionIndex = 0; factionIndex < Factions.Length; factionIndex++)
                {
                    var faction = Factions[factionIndex];
                    var tiers = new GameObject[5];
                    for (var tier = 0; tier < tiers.Length; tier++)
                    {
                        var modelName = seed.ModelForTier(tier);
                        var path = $"Assets/_Etheria/Art/Buildings/KayKitMedievalHex/gltf/buildings/{faction}/{modelName}_{faction}.gltf";
                        tiers[tier] = LoadImportedModel(path);
                        if (tiers[tier] == null) missing.Add(path);
                    }
                    factions[factionIndex] = new VillageFactionModels { faction = faction, visualTiers = tiers };
                }
                entries.Add(new VillageBuildingModels { buildingType = seed.type, factions = factions });
            }

            catalog.ReplaceEntries(entries.ToArray());
            EditorUtility.SetDirty(catalog);
            AssetDatabase.SaveAssets();
            if (missing.Count > 0)
            {
                Debug.LogError("Faltan modelos glTF importados para completar el catálogo. Verificá el paquete glTFast y la carpeta de assets:\n" + string.Join("\n", missing));
                return false;
            }
            else
                Debug.Log($"Catálogo de aldea actualizado: {entries.Count} edificios, cuatro facciones y cinco tiers visuales. Asset: {CatalogPath}");
            return true;
        }

        [MenuItem("Etheria/Village/Create canonical editable scene", priority = 21)]
        public static void CreateCanonicalVillageScene()
        {
            if (File.Exists(ScenePath))
            {
                EditorUtility.DisplayDialog("Escena ya existente", "La escena de aldea ya existe. Se conserva para no sobrescribir cambios manuales. Abrila desde Etheria Studio o el Project window.", "OK");
                EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single);
                return;
            }

            if (!BuildModelCatalog(out var catalog) || catalog == null || catalog.Buildings == null || catalog.Buildings.Length != StarterBuildings.Length)
            {
                EditorUtility.DisplayDialog("Catálogo incompleto", "No se pudo importar el catálogo completo de edificios. Revisá los errores de Console antes de crear la escena.", "OK");
                return;
            }

            EnsureFolder("Assets/_Etheria/Scenes");
            EnsureFolder("Assets/_Etheria/Art/Materials");
            var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
            var villageRoot = new GameObject("Etheria Village · Canonical Composition");
            var ground = CreateGround(villageRoot.transform);
            CreateLighting(villageRoot.transform);

            var anchors = ReadAnchors();
            var slots = new List<VillageBuildingSlot>(StarterBuildings.Length);
            foreach (var seed in StarterBuildings)
            {
                var tileKey = seed.x + ":" + seed.z;
                var anchor = anchors.TryGetValue(tileKey, out var sourceAnchor)
                    ? sourceAnchor
                    : new Anchor(seed.x / 24f, seed.z / 24f, 1f, 0f);
                var slotObject = new GameObject(seed.type + " · " + seed.displayName);
                slotObject.transform.SetParent(villageRoot.transform, false);
                slotObject.transform.localPosition = new Vector3((anchor.x - 0.5f) * LayoutWidth * CompositionScale, 0f,
                    (anchor.z - 0.5f) * LayoutDepth * CompositionScale);
                slotObject.transform.localRotation = Quaternion.Euler(0f, anchor.rotation * Mathf.Rad2Deg, 0f);
                slotObject.transform.localScale = Vector3.one * Mathf.Max(0.35f, anchor.scale) * BuildingArtScale;
                var slot = slotObject.AddComponent<VillageBuildingSlot>();
                slot.Configure(seed.type, seed.displayName, catalog);
                var preview = catalog.Buildings;
                var previewPrefab = ResolvePreviewModel(preview, seed.type);
                if (previewPrefab != null)
                {
                    var model = PrefabUtility.InstantiatePrefab(previewPrefab, scene) as GameObject;
                    if (model == null) model = UnityEngine.Object.Instantiate(previewPrefab);
                    model.name = "Editor Preview · blue · tier 1";
                    model.transform.SetParent(slot.transform.Find("Model"), false);
                    model.transform.localPosition = Vector3.zero;
                    model.transform.localRotation = Quaternion.identity;
                    model.transform.localScale = Vector3.one;
                }
                slot.RefreshNameplatePosition();
                slots.Add(slot);
            }

            var presenterObject = new GameObject("Village Runtime Presenter");
            presenterObject.transform.SetParent(villageRoot.transform, false);
            var presenter = presenterObject.AddComponent<VillageRuntimePresenter>();
            presenter.Configure(catalog, slots.ToArray());

            var cameraController = CreateCamera(villageRoot.transform, presenter);
            cameraController.FitComposition(slots.ToArray());
            ground.isStatic = true;
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene, ScenePath);
            AssetDatabase.SaveAssets();
            EnsureBuildSettingsScene(ScenePath);
            EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single);
            Debug.Log("Escena de aldea creada con posiciones compartidas como punto de partida. A partir de ahora, mové edificios en esta escena: sus Transform son la composición editable.");
        }

        [MenuItem("Etheria/Village/Fit responsive camera", priority = 22)]
        public static void FitExistingVillageCamera()
        {
            if (!File.Exists(ScenePath))
            {
                Debug.LogError("Todavía no existe la escena canónica de aldea.");
                return;
            }

            var scene = OpenVillageSceneAdditive();
            var root = FindVillageRoot(scene);
            var presenter = root != null ? root.GetComponentInChildren<VillageRuntimePresenter>(true) : null;
            var cameraController = root != null ? root.GetComponentInChildren<VillageCameraController>(true) : null;
            if (presenter == null || cameraController == null)
            {
                Debug.LogError("La escena de aldea necesita VillageRuntimePresenter y VillageCameraController para ajustar la cámara.");
                return;
            }

            var camera = cameraController.GetComponentInChildren<Camera>();
            cameraController.Configure(camera, presenter, new Vector2(21.7f, 14f), 5f, 32f);
            cameraController.FitComposition(UnityEngine.Object.FindObjectsByType<VillageBuildingSlot>(FindObjectsSortMode.None));
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene, ScenePath);
            Debug.Log("Cámara responsiva guardada en Village.unity: encuadra los modelos editables y limita el paneo al terreno.");
        }

        [MenuItem("Etheria/Village/Refresh always-visible building labels", priority = 22)]
        public static void RefreshVillageLabels()
        {
            if (!File.Exists(ScenePath))
            {
                Debug.LogError("Todavía no existe la escena canónica de aldea.");
                return;
            }

            var scene = OpenVillageSceneAdditive();
            var root = FindVillageRoot(scene);
            if (root == null)
            {
                Debug.LogError("No se encontró la composición canónica de aldea.");
                return;
            }
            var updated = 0;
            foreach (var slot in root.GetComponentsInChildren<VillageBuildingSlot>(true))
            {
                if (slot == null) continue;
                slot.ConfigureNameplate();
                EditorUtility.SetDirty(slot);
                updated++;
            }
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene, ScenePath);
            Debug.Log($"Se agregaron y guardaron placas de nombre editables en {updated} anchors de edificio.");
        }

        [MenuItem("Etheria/Village/Export scene to interoperable layout JSON", priority = 24)]
        public static void ExportSceneLayout()
        {
            var villageScene = SceneManager.GetSceneByPath(ScenePath);
            if (!villageScene.IsValid() || !villageScene.isLoaded)
            {
                villageScene = EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Additive);
            }

            GameObject root = null;
            foreach (var sceneRoot in villageScene.GetRootGameObjects())
                if (sceneRoot.name == "Etheria Village · Canonical Composition") { root = sceneRoot; break; }
            if (root == null)
            {
                Debug.LogError("No se encontró la raíz de composición en la escena canónica Village.");
                return;
            }

            var sourcePath = Path.Combine(Directory.GetCurrentDirectory(), SourceLayoutPath);
            if (!File.Exists(sourcePath))
            {
                EditorUtility.DisplayDialog("Falta el layout de referencia", "No se encuentra " + SourceLayoutPath + ". No se sobrescribió ningún archivo.", "OK");
                return;
            }

            var slotsByType = new Dictionary<string, VillageBuildingSlot>(StringComparer.OrdinalIgnoreCase);
            foreach (var slot in root.GetComponentsInChildren<VillageBuildingSlot>(true))
            {
                if (slot == null || string.IsNullOrWhiteSpace(slot.BuildingType)) continue;
                if (!slotsByType.TryAdd(slot.BuildingType, slot))
                {
                    Debug.LogError("Hay más de un anchor con buildingType " + slot.BuildingType + ". La exportación se canceló para no producir un layout ambiguo.");
                    return;
                }
            }

            var json = File.ReadAllText(sourcePath);
            var anchorsMatch = Regex.Match(json, "(?<start>\\\"anchors\\\"\\s*:\\s*\\{)(?<body>[\\s\\S]*?)(?<end>\\n\\s*\\},\\s*\\\"roads\\\")");
            if (!anchorsMatch.Success)
            {
                Debug.LogError("El layout de referencia no contiene una sección anchors reconocible; no se exportó nada.");
                return;
            }

            var body = anchorsMatch.Groups["body"].Value;
            foreach (var seed in StarterBuildings)
            {
                if (!slotsByType.TryGetValue(seed.type, out var slot))
                {
                    Debug.LogError("Falta el anchor de escena para " + seed.type + ". La exportación se canceló.");
                    return;
                }

                var localPosition = root.transform.InverseTransformPoint(slot.transform.position);
                var localRotation = slot.transform.localEulerAngles;
                var localScale = slot.transform.localScale;
                if (Mathf.Abs(localRotation.x) > 0.01f || Mathf.Abs(localRotation.z) > 0.01f ||
                    Mathf.Abs(localScale.x - localScale.y) > 0.001f || Mathf.Abs(localScale.x - localScale.z) > 0.001f)
                {
                    Debug.LogError($"{seed.type} tiene inclinación o escala no uniforme, que el formato interoperable actual no puede representar. Ajustá ese Transform o extendé el contrato antes de exportar.");
                    return;
                }

                var key = seed.x + ":" + seed.z;
                var entry = Regex.Match(body, "(?<prefix>\\\"" + Regex.Escape(key) + "\\\"\\s*:\\s*)\\{[^{}]*\\}", RegexOptions.Singleline);
                if (!entry.Success)
                {
                    Debug.LogError("El layout de referencia no contiene el anchor " + key + ". La exportación se canceló.");
                    return;
                }

                var anchorX = 0.5f + localPosition.x / (LayoutWidth * CompositionScale);
                var anchorY = 0.5f + localPosition.z / (LayoutDepth * CompositionScale);
                var anchorScale = localScale.x / BuildingArtScale;
                var anchorRotation = Mathf.DeltaAngle(0f, localRotation.y) * Mathf.Deg2Rad;
                var replacement = $"{entry.Groups["prefix"].Value}{{\n      \"x\": {FormatNumber(anchorX)},\n      \"y\": {FormatNumber(anchorY)},\n      \"scale\": {FormatNumber(anchorScale)},\n      \"rotation\": {FormatNumber(anchorRotation)}\n    }}";
                body = body.Remove(entry.Index, entry.Length).Insert(entry.Index, replacement);
            }

            json = json.Remove(anchorsMatch.Groups["body"].Index, anchorsMatch.Groups["body"].Length).Insert(anchorsMatch.Groups["body"].Index, body);
            try
            {
                var probe = JsonUtility.FromJson<LayoutRootProbe>(json);
                if (probe == null || probe.version <= 0) throw new InvalidDataException("No se pudo validar el esquema versionado del layout exportado.");
            }
            catch (Exception exception)
            {
                Debug.LogError("El layout exportado no pasó la validación JSON. No se escribió archivo: " + exception.Message);
                return;
            }

            EnsureFolder("Assets/_Etheria/Editor/Exports");
            var exportPath = Path.Combine(Directory.GetCurrentDirectory(), ExportLayoutPath);
            File.WriteAllText(exportPath, json, new System.Text.UTF8Encoding(false));
            AssetDatabase.Refresh();
            Debug.Log("Layout exportado desde los Transform de Village.unity a " + ExportLayoutPath + ". El archivo fuente y los proyectos web/API no se modificaron.");
        }

        [MenuItem("Etheria/Village/Refresh labels, fit camera and export layout", priority = 25)]
        public static void PrepareCanonicalVillage()
        {
            RefreshVillageLabels();
            FitExistingVillageCamera();
            ExportSceneLayout();
        }

        private static string FormatNumber(float value)
        {
            return value.ToString("R", System.Globalization.CultureInfo.InvariantCulture);
        }

        private static Scene OpenVillageSceneAdditive()
        {
            var scene = SceneManager.GetSceneByPath(ScenePath);
            return scene.IsValid() && scene.isLoaded
                ? scene
                : EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Additive);
        }

        private static GameObject FindVillageRoot(Scene scene)
        {
            if (!scene.IsValid() || !scene.isLoaded) return null;
            foreach (var sceneRoot in scene.GetRootGameObjects())
                if (sceneRoot.name == "Etheria Village · Canonical Composition") return sceneRoot;
            return null;
        }

        private static void EnsureBuildSettingsScene(string scenePath)
        {
            var scenes = new List<EditorBuildSettingsScene>(EditorBuildSettings.scenes);
            foreach (var entry in scenes)
            {
                if (entry != null && entry.path == scenePath)
                {
                    if (!entry.enabled)
                    {
                        entry.enabled = true;
                        EditorBuildSettings.scenes = scenes.ToArray();
                    }
                    return;
                }
            }

            scenes.Add(new EditorBuildSettingsScene(scenePath, true));
            EditorBuildSettings.scenes = scenes.ToArray();
        }

        private static GameObject CreateGround(Transform parent)
        {
            var ground = GameObject.CreatePrimitive(PrimitiveType.Plane);
            ground.name = "Editable Village Ground";
            ground.transform.SetParent(parent, false);
            ground.transform.localScale = new Vector3(5.4f, 1f, 3.6f);
            ground.transform.localPosition = new Vector3(0f, -0.08f, 0f);
            var material = AssetDatabase.LoadAssetAtPath<Material>("Assets/_Etheria/Art/Materials/VillageGrass.mat");
            if (material == null)
            {
                var shader = Shader.Find("Universal Render Pipeline/Lit");
                if (shader == null) shader = Shader.Find("Standard");
                material = new Material(shader) { name = "Village Grass" };
                material.color = new Color(0.31f, 0.43f, 0.22f, 1f);
                AssetDatabase.CreateAsset(material, "Assets/_Etheria/Art/Materials/VillageGrass.mat");
            }
            ground.GetComponent<MeshRenderer>().sharedMaterial = material;
            return ground;
        }

        private static void CreateLighting(Transform parent)
        {
            var lighting = new GameObject("Lighting · editable");
            lighting.transform.SetParent(parent, false);
            var sun = new GameObject("Sun · real-time day presentation");
            sun.transform.SetParent(lighting.transform, false);
            sun.transform.rotation = Quaternion.Euler(48f, -32f, 0f);
            var directional = sun.AddComponent<Light>();
            directional.type = LightType.Directional;
            directional.intensity = 1.15f;
            directional.color = new Color(1f, 0.92f, 0.76f);
            directional.shadows = LightShadows.Soft;
            RenderSettings.ambientMode = AmbientMode.Trilight;
            RenderSettings.ambientSkyColor = new Color(0.58f, 0.68f, 0.73f);
            RenderSettings.ambientEquatorColor = new Color(0.40f, 0.49f, 0.36f);
            RenderSettings.ambientGroundColor = new Color(0.25f, 0.24f, 0.19f);
            RenderSettings.ambientIntensity = 1f;
        }

        private static VillageCameraController CreateCamera(Transform parent, VillageRuntimePresenter presenter)
        {
            var rig = new GameObject("Village Camera Rig");
            rig.transform.SetParent(parent, false);
            var cameraObject = new GameObject("Main Camera · isometric");
            cameraObject.transform.SetParent(rig.transform, false);
            cameraObject.transform.localPosition = new Vector3(0f, 32f, -35f);
            cameraObject.transform.LookAt(Vector3.zero);
            var camera = cameraObject.AddComponent<Camera>();
            cameraObject.tag = "MainCamera";
            camera.orthographic = true;
            camera.orthographicSize = 37f;
            camera.nearClipPlane = 0.1f;
            camera.farClipPlane = 220f;
            camera.allowHDR = false;
            cameraObject.AddComponent<AudioListener>();
            var controller = rig.AddComponent<VillageCameraController>();
            controller.Configure(camera, presenter, new Vector2(21.7f, 14f), 5f, 32f);
            return controller;
        }

        private static Dictionary<string, Anchor> ReadAnchors()
        {
            var result = new Dictionary<string, Anchor>(StringComparer.Ordinal);
            var sourcePath = Path.Combine(Directory.GetCurrentDirectory(), SourceLayoutPath);
            if (!File.Exists(sourcePath))
            {
                Debug.LogWarning("No se encontró el JSON de referencia de aldea. Se usarán posiciones iniciales del esquema compartido.");
                return result;
            }

            var json = File.ReadAllText(sourcePath);
            var section = Regex.Match(json, "\\\"anchors\\\"\\s*:\\s*\\{(?<body>[\\s\\S]*?)\\n\\s*\\},\\s*\\\"roads\\\"");
            if (!section.Success) return result;
            var entries = Regex.Matches(section.Groups["body"].Value, "\\\"(?<key>\\d+:\\d+)\\\"\\s*:\\s*\\{(?<body>[^}]*)\\}");
            foreach (Match entry in entries)
            {
                if (!TryNumber(entry.Groups["body"].Value, "x", out var x) || !TryNumber(entry.Groups["body"].Value, "y", out var z)) continue;
                TryNumber(entry.Groups["body"].Value, "scale", out var scale);
                TryNumber(entry.Groups["body"].Value, "rotation", out var rotation);
                result[entry.Groups["key"].Value] = new Anchor(x, z, scale > 0f ? scale : 1f, rotation);
            }
            return result;
        }

        private static bool TryNumber(string json, string key, out float value)
        {
            var match = Regex.Match(json, "\\\"" + Regex.Escape(key) + "\\\"\\s*:\\s*(?<value>-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)");
            return match.Success && float.TryParse(match.Groups["value"].Value,
                System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out value)
                ? true : AssignFalse(out value);
        }

        private static bool AssignFalse(out float value) { value = 0f; return false; }

        private static GameObject ResolvePreviewModel(VillageBuildingModels[] entries, string type)
        {
            foreach (var entry in entries)
            {
                if (!string.Equals(entry.buildingType, type, StringComparison.OrdinalIgnoreCase)) continue;
                foreach (var faction in entry.factions)
                    if (faction != null && faction.faction == "blue" && faction.visualTiers.Length > 0)
                        return faction.visualTiers[0];
            }
            return null;
        }

        private static GameObject LoadImportedModel(string path)
        {
            var root = AssetDatabase.LoadAssetAtPath<GameObject>(path);
            if (root != null) return root;
            foreach (var asset in AssetDatabase.LoadAllAssetsAtPath(path))
                if (asset is GameObject candidate && candidate.transform.parent == null) return candidate;
            return null;
        }

        private static void EnsureFolder(string path)
        {
            if (AssetDatabase.IsValidFolder(path)) return;
            var parent = Path.GetDirectoryName(path)?.Replace('\\', '/');
            var leaf = Path.GetFileName(path);
            if (!string.IsNullOrEmpty(parent) && !AssetDatabase.IsValidFolder(parent)) EnsureFolder(parent);
            if (!string.IsNullOrEmpty(parent)) AssetDatabase.CreateFolder(parent, leaf);
        }

        private readonly struct Anchor
        {
            public readonly float x, z, scale, rotation;
            public Anchor(float x, float z, float scale, float rotation) { this.x = x; this.z = z; this.scale = scale; this.rotation = rotation; }
        }

        private sealed class BuildingSeed
        {
            public readonly string type, displayName;
            public readonly int x, z;
            private readonly string[] _models;
            public BuildingSeed(string type, string displayName, int x, int z, params string[] models)
            { this.type = type; this.displayName = displayName; this.x = x; this.z = z; _models = models; }
            public string ModelForTier(int tier) => _models[Mathf.Min(tier, _models.Length - 1)];
        }

        [Serializable]
        private sealed class LayoutRootProbe
        {
            public int version;
        }
    }
}
#endif
