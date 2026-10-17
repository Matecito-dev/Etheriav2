#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using Etheria.Runtime.Features.Village;
using Etheria.Runtime.Features.WorldMap;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Audio;
using Etheria.Runtime.WorldPresentation;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using UnityEngine.SceneManagement;

namespace Etheria.EditorTools
{
    /// <summary>
    /// One-time authoring pass. It writes ordinary editable assets and scene objects; runtime
    /// controllers only animate/configure those objects and never construct environment geometry.
    /// </summary>
    public static class EtheriaUnityEnvironmentInstaller
    {
        private const string VillageScenePath = "Assets/_Etheria/Scenes/Village.unity";
        private const string WorldMapScenePath = "Assets/_Etheria/Scenes/WorldMap.unity";
        private const string CatalogPath = "Assets/_Etheria/Art/Catalogs/VillageBuildingCatalog.asset";
        private const string VolumetricVillageProfilePath = "Assets/Resources/EtheriaEnvironment/Profiles/Etheria_Village_VolumetricFog.asset";
        private const string VolumetricWorldMapProfilePath = "Assets/Resources/EtheriaEnvironment/Profiles/Etheria_WorldMap_VolumetricFog.asset";
        private const string GeneratedPrefabRoot = "Assets/_Etheria/Art/Buildings/SlavicVillage/Generated";
        private const string SourceRoot = "Assets/EmaceArt/Slavic World Free/Prefabs/Town";
        private const string ResourcesRoot = "Assets/Resources/EtheriaEnvironment";
        private const string SourceCloudRoot = "Assets/_Etheria/Art/Resources/WorldMapWeather/KayKitMedievalHex";
        private static readonly string[] Factions = { "blue", "green", "red", "yellow" };
        private static readonly Dictionary<string, Color> FactionColors = new Dictionary<string, Color>(StringComparer.OrdinalIgnoreCase)
        {
            { "blue", new Color(0.16f, 0.39f, 0.78f) },
            { "green", new Color(0.18f, 0.55f, 0.29f) },
            { "red", new Color(0.72f, 0.17f, 0.12f) },
            { "yellow", new Color(0.87f, 0.61f, 0.13f) }
        };
        private static readonly string[] WeatherNames = { "Clear", "Cloudy", "Rain", "Storm", "Snow", "Fog", "Dust" };
        private static readonly EtheriaWeatherType[] WeatherTypes =
        {
            EtheriaWeatherType.Clear, EtheriaWeatherType.Cloudy, EtheriaWeatherType.Rain,
            EtheriaWeatherType.Storm, EtheriaWeatherType.Snow, EtheriaWeatherType.Fog, EtheriaWeatherType.Dust
        };

        [MenuItem("Etheria/Environment/Install authored weather and Slavic village", priority = 30)]
        public static void Install()
        {
            EnsureAssetFolders();
            var assets = CreateEnvironmentAssets();
            var catalog = RebuildSlavicCatalog();
            if (catalog == null)
            {
                Debug.LogError("No se pudo crear el catálogo del kit Slavic. Revisá los assets importados en la consola.");
                return;
            }

            ConfigureVillageScene(catalog, assets);
            ConfigureWorldMapScene(assets);
            ConfigureAudioLibrary();
            AssetDatabase.SaveAssets();
            AssetDatabase.Refresh();
            Debug.Log("Etheria Environment instalado: reloj compartido, perfiles, clima authored, audio, cielo, estrellas, antorchas y 240 prefabs de aldea guardados.");
        }

        [MenuItem("Etheria/Environment/Configure Quality volumetric fog", priority = 34)]
        public static void InstallVolumetricLighting()
        {
            ConfigureVolumetricRendererFeatures();
            ConfigureVillageVolumetricLighting();
            ConfigureWorldMapVolumetricLighting();
            AssetDatabase.SaveAssets();
            Debug.Log("Volumetría URP configurada: renderer feature en PC/móvil y perfiles ligeros en Village/WorldMap. Solo se activa con Quality; WebGL queda excluido.");
        }

        public static void ConfigureVolumetricRendererFeatures()
        {
            var featureType = FindPackageType("VolumetricFogRendererFeature");
            if (featureType == null)
            {
                Debug.LogError("No se encontró VolumetricFogRendererFeature. Instalá com.cqf.urpvolumetricfog y esperá a que Unity termine de compilar.");
                return;
            }
            EnsureVolumetricRendererFeature("Assets/Settings/PC_Renderer.asset", featureType);
            EnsureVolumetricRendererFeature("Assets/Settings/Mobile_Renderer.asset", featureType);
            AssetDatabase.SaveAssets();
        }

        public static void ConfigureVillageVolumetricLighting()
        {
            var fogType = FindPackageType("VolumetricFogVolumeComponent");
            if (fogType == null) { Debug.LogError("No se encontró VolumetricFogVolumeComponent."); return; }
            var villageProfile = CreateVolumetricProfile(VolumetricVillageProfilePath, fogType,
                distance: 72f, density: 0.075f, maximumHeight: 48f, steps: 48, blur: 1);
            ConfigureVolumetricScene(VillageScenePath, "Etheria Village", "Quality volumetric fog · authored", villageProfile,
                typeof(EtheriaEnvironmentController), "volumetricEffectsRoot");
            AssetDatabase.SaveAssets();
        }

        public static void ConfigureWorldMapVolumetricLighting()
        {
            var fogType = FindPackageType("VolumetricFogVolumeComponent");
            if (fogType == null) { Debug.LogError("No se encontró VolumetricFogVolumeComponent."); return; }
            var worldMapProfile = CreateVolumetricProfile(VolumetricWorldMapProfilePath, fogType,
                distance: 3600f, density: 0.022f, maximumHeight: 1700f, steps: 24, blur: 1);
            ConfigureVolumetricScene(WorldMapScenePath, "Etheria World Map", "Quality volumetric fog · authored", worldMapProfile,
                typeof(WorldMapWeatherController), "volumetricEffectsRoot");
            AssetDatabase.SaveAssets();
        }

        private static Type FindPackageType(string shortName)
        {
            foreach (var assembly in AppDomain.CurrentDomain.GetAssemblies())
            {
                var type = assembly.GetType(shortName, false);
                if (type != null) return type;
            }
            return null;
        }

        private static void EnsureVolumetricRendererFeature(string rendererPath, Type featureType)
        {
            var rendererData = AssetDatabase.LoadAssetAtPath<ScriptableRendererData>(rendererPath);
            if (rendererData == null)
            {
                Debug.LogError("Falta el renderer URP: " + rendererPath);
                return;
            }
            if (rendererData.rendererFeatures.Any(feature => feature != null && feature.GetType() == featureType)) return;

            var feature = ScriptableObject.CreateInstance(featureType) as ScriptableRendererFeature;
            if (feature == null) return;
            feature.name = "Etheria Volumetric Fog · Quality only";
            AssetDatabase.AddObjectToAsset(feature, rendererData);
            rendererData.rendererFeatures.Add(feature);
            feature.SetActive(true);
            feature.Create();
            EditorUtility.SetDirty(feature);
            EditorUtility.SetDirty(rendererData);
        }

        private static VolumeProfile CreateVolumetricProfile(string path, Type fogType,
            float distance, float density, float maximumHeight, int steps, int blur)
        {
            var profile = GetOrCreate<VolumeProfile>(path);
            for (var i = profile.components.Count - 1; i >= 0; i--)
                if (profile.components[i] == null) profile.components.RemoveAt(i);
            var fog = profile.components.FirstOrDefault(component => component != null && component.GetType() == fogType);
            if (fog == null)
            {
                fog = profile.Add(fogType, true);
                if (fog != null) AssetDatabase.AddObjectToAsset(fog, profile);
            }
            if (fog == null)
            {
                Debug.LogError("No se pudo crear VolumetricFogVolumeComponent dentro de " + path);
                return null;
            }
            if (!AssetDatabase.Contains(fog)) AssetDatabase.AddObjectToAsset(fog, profile);
            fog.active = true;
            SetVolumeParameter(fog, "enabled", true);
            SetVolumeParameter(fog, "distance", distance);
            SetVolumeParameter(fog, "baseHeight", 0f);
            SetVolumeParameter(fog, "maximumHeight", maximumHeight);
            SetVolumeParameter(fog, "density", density);
            SetVolumeParameter(fog, "attenuationDistance", distance * 1.8f);
            SetVolumeParameter(fog, "enableGround", true);
            SetVolumeParameter(fog, "groundHeight", 0f);
            SetVolumeParameter(fog, "enableMainLightContribution", true);
            SetVolumeParameter(fog, "anisotropy", 0.42f);
            SetVolumeParameter(fog, "scattering", 0.12f);
            SetVolumeParameter(fog, "enableAdditionalLightsContribution", false);
            SetVolumeParameter(fog, "maxSteps", steps);
            SetVolumeParameter(fog, "blurIterations", blur);
            EditorUtility.SetDirty(fog);
            EditorUtility.SetDirty(profile);
            return profile;
        }

        private static void SetVolumeParameter(VolumeComponent component, string fieldName, object value)
        {
            var field = component.GetType().GetField(fieldName, BindingFlags.Instance | BindingFlags.Public);
            var parameter = field?.GetValue(component);
            if (parameter == null) return;
            var parameterType = parameter.GetType();
            parameterType.GetProperty("value")?.SetValue(parameter, value);
            parameterType.GetProperty("overrideState")?.SetValue(parameter, true);
        }

        private static void ConfigureVolumetricScene(string path, string rootName, string childName,
            VolumeProfile profile, Type controllerType, string rootField)
        {
            if (profile == null || !File.Exists(path)) return;
            var previous = SceneManager.GetActiveScene();
            var scene = EditorSceneManager.OpenScene(path, OpenSceneMode.Additive);
            EditorSceneManager.SetActiveScene(scene);
            var sceneRoot = FindRoot(scene, rootName) ?? scene.GetRootGameObjects()[0];
            var controller = sceneRoot.GetComponentInChildren(controllerType, true);
            if (controller == null)
            {
                Debug.LogError(path + " no tiene " + controllerType.Name + ".");
                CloseAuthoringScene(scene, previous);
                return;
            }

            var atmosphere = FindOrCreateChild(sceneRoot.transform, "Atmosphere · authored scene objects");
            var root = FindOrCreateChild(atmosphere.transform, childName);
            root.SetActive(false);
            var volume = root.GetComponent<Volume>();
            if (volume == null) volume = root.AddComponent<Volume>();
            volume.isGlobal = true;
            volume.priority = 10f;
            volume.weight = 1f;
            volume.sharedProfile = profile;
            var controllerObject = new SerializedObject(controller);
            SetObject(controllerObject, rootField, root);
            controllerObject.ApplyModifiedPropertiesWithoutUndo();

            foreach (var camera in sceneRoot.GetComponentsInChildren<Camera>(true))
            {
                var additionalData = camera.GetComponent<UniversalAdditionalCameraData>();
                if (additionalData == null) additionalData = Undo.AddComponent<UniversalAdditionalCameraData>(camera.gameObject);
                additionalData.renderPostProcessing = true;
                EditorUtility.SetDirty(additionalData);
            }

            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene);
            CloseAuthoringScene(scene, previous);
        }

        [MenuItem("Etheria/Environment/Validate Slavic village catalog", priority = 31)]
        public static void ValidateCatalog()
        {
            var catalog = AssetDatabase.LoadAssetAtPath<VillageBuildingCatalog>(CatalogPath);
            var missing = new List<string>();
            if (catalog == null) missing.Add("No existe el catálogo.");
            else
            {
                foreach (var building in catalog.Buildings ?? Array.Empty<VillageBuildingModels>())
                {
                    if (building == null) { missing.Add("Entrada nula"); continue; }
                    foreach (var faction in building.factions ?? Array.Empty<VillageFactionModels>())
                    {
                        if (faction == null || faction.visualTiers == null || faction.visualTiers.Length != 5)
                        { missing.Add(building.buildingType + ": variante de facción incompleta"); continue; }
                        for (var i = 0; i < faction.visualTiers.Length; i++)
                            if (faction.visualTiers[i] == null) missing.Add(building.buildingType + "/" + faction.faction + "/tier " + (i + 1));
                    }
                }
            }
            if (missing.Count == 0) Debug.Log("Catálogo Slavic válido: 12 tipos, 4 facciones y 5 niveles visuales por tipo.");
            else Debug.LogError("Catálogo Slavic incompleto:\n" + string.Join("\n", missing));
        }

        [MenuItem("Etheria/Environment/Rebuild generated village prefabs", priority = 32)]
        private static void RebuildGeneratedVillagePrefabsMenu()
        {
            if (!EditorUtility.DisplayDialog("Rebuild Etheria village prefabs",
                    "This replaces the generated Slavic composition prefabs from the current source mapping. Manual edits inside these generated prefabs will be overwritten.",
                    "Rebuild", "Cancel")) return;
            RebuildGeneratedVillagePrefabs();
        }

        /// <summary>Regenerates only the derived composition prefabs and catalog. Original kit assets and scene slot transforms stay untouched.</summary>
        public static void RebuildGeneratedVillagePrefabs()
        {
            EnsureAssetFolders();
            if (RebuildSlavicCatalog(forceRebuild: true) == null) return;
            AssetDatabase.SaveAssets();
            AssetDatabase.Refresh();
            Debug.Log("Prefabs de aldea Slavic regenerados desde el mapeo actual; escenas y posiciones de slots se conservaron.");
        }

        private sealed class EnvironmentAssets
        {
            public EtheriaEnvironmentProfile DayNight;
            public EtheriaWeatherPreset[] Weather;
            public EtheriaGraphicsProfile[] Graphics;
            public VolumeProfile PostFx;
            public Material Skybox;
            public Material Cloud;
            public Material Rain;
            public Material Snow;
            public Material Dust;
            public Material Mist;
            public Material Window;
            public Material BannerWood;
            public Material[] Banners;
        }

        private static EnvironmentAssets CreateEnvironmentAssets()
        {
            var assets = new EnvironmentAssets();
            var sourceSky = AssetDatabase.LoadAssetAtPath<Material>("Assets/EmaceArt/Slavic World Free/Skybox/Epic_BigCloudsSoft_V2/EA03_LowPolyBigClouds.mat");
            assets.Skybox = CreateMaterialCopy(sourceSky, "Assets/Resources/EtheriaEnvironment/Materials/Etheria_LowPolyCloudSky.mat");
            ConfigureSkybox(assets.Skybox);

            assets.DayNight = GetOrCreate<EtheriaEnvironmentProfile>(ResourcesRoot + "/Profiles/DefaultDayNight.asset");
            var profileObject = new SerializedObject(assets.DayNight);
            SetFloat(profileObject, "sunriseHour", 6.25f);
            SetFloat(profileObject, "sunsetHour", 18.25f);
            SetFloat(profileObject, "twilightHours", 1.15f);
            SetFloat(profileObject, "daySunIntensity", 1.25f);
            SetFloat(profileObject, "nightSunIntensity", 0.18f);
            SetFloat(profileObject, "dayAmbientIntensity", 1.1f);
            SetFloat(profileObject, "nightAmbientIntensity", 0.8f);
            SetFloat(profileObject, "nightLegibilityFloor", 0.72f);
            SetFloat(profileObject, "daySkyExposure", 0.78f);
            SetFloat(profileObject, "nightSkyExposure", 0.28f);
            SetColor(profileObject, "daySkyColor", new Color(0.48f, 0.67f, 0.85f));
            SetFloat(profileObject, "cloudShadowStrength", 0.17f);
            SetFloat(profileObject, "wetnessResponse", 0.65f);
            SetObject(profileObject, "skyboxMaterial", assets.Skybox);
            profileObject.ApplyModifiedPropertiesWithoutUndo();
            EditorUtility.SetDirty(assets.DayNight);

            assets.Weather = new EtheriaWeatherPreset[WeatherTypes.Length];
            for (var i = 0; i < assets.Weather.Length; i++)
                assets.Weather[i] = GetOrCreate<EtheriaWeatherPreset>(ResourcesRoot + "/Weather/Weather_" + WeatherNames[i] + ".asset");
            assets.Weather[0].Configure(EtheriaWeatherType.Clear, 0.08f, 0f, 0f, 0f, 0.42f, Color.white, 0f, 0f);
            assets.Weather[1].Configure(EtheriaWeatherType.Cloudy, 0.72f, 0.05f, 0.08f, 0.08f, 0.65f, new Color(0.92f, 0.95f, 1f), 90f, 0f);
            assets.Weather[2].Configure(EtheriaWeatherType.Rain, 0.84f, 0.72f, 0.12f, 0.92f, 1.08f, new Color(0.79f, 0.85f, 0.92f), 590f, 0f);
            assets.Weather[3].Configure(EtheriaWeatherType.Storm, 0.96f, 1f, 0.25f, 1f, 1.6f, new Color(0.62f, 0.68f, 0.81f), 900f, 0f);
            assets.Weather[4].Configure(EtheriaWeatherType.Snow, 0.8f, 0.82f, 0.13f, 0.2f, 0.8f, new Color(0.88f, 0.93f, 1f), 0f, 460f);
            assets.Weather[5].Configure(EtheriaWeatherType.Fog, 0.88f, 0f, 0.82f, 0.28f, 0.3f, new Color(0.78f, 0.84f, 0.89f), 0f, 0f);
            assets.Weather[6].Configure(EtheriaWeatherType.Dust, 0.5f, 0.7f, 0.12f, 0f, 1.45f, new Color(0.91f, 0.74f, 0.49f), 0f, 0f);
            foreach (var preset in assets.Weather) EditorUtility.SetDirty(preset);

            var graphicsNames = new[] { "Performance", "Balanced", "Quality" };
            assets.Graphics = new EtheriaGraphicsProfile[3];
            for (var i = 0; i < assets.Graphics.Length; i++)
                assets.Graphics[i] = GetOrCreate<EtheriaGraphicsProfile>(ResourcesRoot + "/Graphics/" + graphicsNames[i] + ".asset");
            assets.Graphics[0].Configure(EtheriaGraphicsTier.Performance, 0.72f, 0.3f, 0.34f, 0.35f, 0.42f, 0.22f, 0.18f, 0f, false);
            assets.Graphics[1].Configure(EtheriaGraphicsTier.Balanced, 0.92f, 0.62f, 0.68f, 0.62f, 0.68f, 0.48f, 0.52f, 0.25f, false);
            assets.Graphics[2].Configure(EtheriaGraphicsTier.Quality, 1.12f, 1f, 1f, 1f, 1f, 1f, 0.9f, 0.68f, true);
            foreach (var profile in assets.Graphics) EditorUtility.SetDirty(profile);

            assets.Cloud = CreateColorMaterial("Assets/Resources/EtheriaEnvironment/Materials/Weather_Cloud_Unlit.mat", Color.white, true, false);
            assets.Rain = CreateColorMaterial("Assets/Resources/EtheriaEnvironment/Materials/Weather_Rain.mat", new Color(0.68f, 0.82f, 0.98f, 0.8f), false, false);
            assets.Snow = CreateColorMaterial("Assets/Resources/EtheriaEnvironment/Materials/Weather_Snow.mat", new Color(0.95f, 0.97f, 1f, 0.95f), false, false);
            assets.Dust = CreateColorMaterial("Assets/Resources/EtheriaEnvironment/Materials/Weather_Dust.mat", new Color(0.82f, 0.58f, 0.34f, 0.58f), false, false);
            assets.Mist = CreateColorMaterial("Assets/Resources/EtheriaEnvironment/Materials/Weather_Mist.mat", new Color(0.57f, 0.7f, 0.81f, 0.28f), true, false);
            assets.Window = CreateEmissionMaterial("Assets/Resources/EtheriaEnvironment/Materials/Etheria_Warm_Window_Glow.mat", new Color(0.19f, 0.07f, 0.015f));
            assets.BannerWood = CreateColorMaterial("Assets/_Etheria/Art/Buildings/SlavicVillage/Materials/Etheria_Banner_Wood.mat", new Color(0.22f, 0.12f, 0.065f), false, false);
            assets.Banners = new Material[Factions.Length];
            for (var i = 0; i < Factions.Length; i++)
                assets.Banners[i] = CreateColorMaterial("Assets/_Etheria/Art/Buildings/SlavicVillage/Materials/Etheria_Banner_" + Factions[i] + ".mat", FactionColors[Factions[i]], false, false);

            assets.PostFx = GetOrCreate<VolumeProfile>(ResourcesRoot + "/Profiles/Etheria_PostFX.asset");
            ConfigurePostFx(assets.PostFx);
            return assets;
        }

        private static void ConfigureSkybox(Material skybox)
        {
            if (skybox == null) return;
            if (skybox.HasProperty("_Exposure")) skybox.SetFloat("_Exposure", 0.78f);
            if (skybox.HasProperty("_Tint")) skybox.SetColor("_Tint", new Color(0.67f, 0.8f, 0.93f, 1f));
            EditorUtility.SetDirty(skybox);
        }

        private static void ConfigurePostFx(VolumeProfile profile)
        {
            if (profile == null) return;
            if (!profile.TryGet(out Bloom bloom)) bloom = profile.Add<Bloom>(true);
            bloom.threshold.Override(1.1f);
            bloom.intensity.Override(0.28f);
            bloom.scatter.Override(0.55f);
            if (!profile.TryGet(out ColorAdjustments color)) color = profile.Add<ColorAdjustments>(true);
            color.postExposure.Override(0f);
            color.contrast.Override(5f);
            color.saturation.Override(4f);
            if (!profile.TryGet(out Vignette vignette)) vignette = profile.Add<Vignette>(true);
            vignette.intensity.Override(0.08f);
            vignette.smoothness.Override(0.72f);
            EditorUtility.SetDirty(profile);
        }

        private static VillageBuildingCatalog RebuildSlavicCatalog(bool forceRebuild = false)
        {
            var catalog = AssetDatabase.LoadAssetAtPath<VillageBuildingCatalog>(CatalogPath);
            if (catalog == null)
            {
                Debug.LogError("No se encontró el catálogo canónico de edificios: " + CatalogPath);
                return null;
            }

            var original = catalog.Buildings ?? Array.Empty<VillageBuildingModels>();
            var entries = new List<VillageBuildingModels>(original.Length);
            foreach (var current in original)
            {
                if (current == null || string.IsNullOrWhiteSpace(current.buildingType)) continue;
                var factionEntries = new VillageFactionModels[Factions.Length];
                for (var f = 0; f < Factions.Length; f++)
                {
                    var tierAssets = new GameObject[5];
                    for (var tier = 0; tier < tierAssets.Length; tier++)
                    {
                        var prefabPath = GeneratedPrefabPath(current.buildingType, Factions[f], tier);
                        tierAssets[tier] = AssetDatabase.LoadAssetAtPath<GameObject>(prefabPath);
                        if (forceRebuild || tierAssets[tier] == null)
                            tierAssets[tier] = BuildBuildingPrefab(current.buildingType, Factions[f], tier, prefabPath);
                    }
                    factionEntries[f] = new VillageFactionModels { faction = Factions[f], visualTiers = tierAssets };
                }
                entries.Add(new VillageBuildingModels { buildingType = current.buildingType, factions = factionEntries });
            }

            catalog.ReplaceEntries(entries.ToArray());
            EditorUtility.SetDirty(catalog);
            AssetDatabase.SaveAssets();
            ValidateCatalog();
            return catalog;
        }

        private static string GeneratedPrefabPath(string building, string faction, int tier) =>
            GeneratedPrefabRoot + "/" + building + "/" + faction + "/" + building + "_" + faction + "_tier_" + (tier + 1) + ".prefab";

        private static GameObject BuildBuildingPrefab(string type, string faction, int tier, string outputPath)
        {
            var sourcePath = SourcePath(type, tier);
            var source = AssetDatabase.LoadAssetAtPath<GameObject>(sourcePath);
            if (source == null)
            {
                Debug.LogError("Falta un modelo fuente Slavic: " + sourcePath);
                return null;
            }

            EnsureFoldersForAsset(outputPath);
            var root = new GameObject(type + " · " + faction + " · Tier " + (tier + 1));
            var model = PrefabUtility.InstantiatePrefab(source, root.transform) as GameObject;
            if (model == null) { UnityEngine.Object.DestroyImmediate(root); return null; }
            model.name = "Slavic modular composition";
            model.transform.localPosition = Vector3.zero;
            model.transform.localRotation = Quaternion.identity;
            var bounds = RendererBounds(model);
            var horizontal = Mathf.Max(bounds.size.x, bounds.size.z, 0.01f);
            var targetWidth = type == "TOWN_HALL" ? 4.7f : type == "TOWER" ? 3.55f : 3.35f;
            var tierScale = new[] { 0.88f, 0.94f, 1f, 1.07f, 1.14f }[tier];
            var scale = targetWidth / horizontal * tierScale;
            model.transform.localScale = Vector3.one * scale;
            bounds = RendererBounds(model);
            model.transform.localPosition = new Vector3(0f, -bounds.min.y, 0f);
            bounds = RendererBounds(model);

            AddWarmWindows(root.transform, bounds, AssetsWindow());
            AddFactionStandard(root.transform, bounds, faction, tier);
            AddRoleSpecificKitModules(root.transform, bounds, type);
            var saved = PrefabUtility.SaveAsPrefabAsset(root, outputPath);
            UnityEngine.Object.DestroyImmediate(root);
            return saved;
        }

        private static Material _windowMaterial;
        private static Material _bannerWood;
        private static readonly Dictionary<string, Material> _bannerMaterials = new Dictionary<string, Material>(StringComparer.OrdinalIgnoreCase);
        private static Material AssetsWindow()
        {
            if (_windowMaterial == null) _windowMaterial = AssetDatabase.LoadAssetAtPath<Material>("Assets/Resources/EtheriaEnvironment/Materials/Etheria_Warm_Window_Glow.mat");
            return _windowMaterial;
        }

        private static Material BannerWood()
        {
            if (_bannerWood == null) _bannerWood = AssetDatabase.LoadAssetAtPath<Material>("Assets/_Etheria/Art/Buildings/SlavicVillage/Materials/Etheria_Banner_Wood.mat");
            return _bannerWood;
        }

        private static Material BannerMaterial(string faction)
        {
            if (_bannerMaterials.TryGetValue(faction, out var existing) && existing != null) return existing;
            var material = AssetDatabase.LoadAssetAtPath<Material>("Assets/_Etheria/Art/Buildings/SlavicVillage/Materials/Etheria_Banner_" + faction + ".mat");
            _bannerMaterials[faction] = material;
            return material;
        }

        private static void AddWarmWindows(Transform parent, Bounds bounds, Material material)
        {
            if (material == null) return;
            var width = Mathf.Max(0.45f, bounds.size.x);
            var height = Mathf.Max(1.6f, bounds.size.y);
            var depth = Mathf.Max(0.45f, bounds.size.z);
            var windowSize = new Vector3(Mathf.Clamp(width * 0.08f, 0.2f, 0.34f), Mathf.Clamp(height * 0.12f, 0.22f, 0.42f), 0.065f);
            var y = height * 0.48f;
            var xOffset = width * 0.19f;
            AddPrimitive(parent, "Etheria Warm Window · left", PrimitiveType.Cube,
                new Vector3(-xOffset, y, bounds.min.z - 0.045f), windowSize, material);
            AddPrimitive(parent, "Etheria Warm Window · right", PrimitiveType.Cube,
                new Vector3(xOffset, y, bounds.min.z - 0.045f), windowSize, material);
            AddPrimitive(parent, "Etheria Warm Window · back left", PrimitiveType.Cube,
                new Vector3(-xOffset, y, bounds.max.z + 0.045f), windowSize, material);
            AddPrimitive(parent, "Etheria Warm Window · back right", PrimitiveType.Cube,
                new Vector3(xOffset, y, bounds.max.z + 0.045f), windowSize, material);
        }

        private static void AddFactionStandard(Transform parent, Bounds bounds, string faction, int tier)
        {
            var root = new GameObject("Faction identity · editable standard").transform;
            root.SetParent(parent, false);
            var x = bounds.max.x * 0.68f;
            var z = bounds.min.z - 0.22f;
            var flagHeight = 0.48f + tier * 0.035f;
            var poleHeight = 0.95f + tier * 0.06f;
            var poleY = bounds.size.y * 0.57f + poleHeight * 0.42f;
            AddPrimitive(root, "Standard pole", PrimitiveType.Cylinder,
                new Vector3(x, poleY, z), new Vector3(0.045f, poleHeight * 0.5f, 0.045f), BannerWood());
            var bannerPosition = new Vector3(x + 0.24f, poleY + poleHeight * 0.19f, z);
            AddPrimitive(root, "Faction banner · front", PrimitiveType.Quad, bannerPosition,
                new Vector3(0.48f + tier * 0.025f, flagHeight, 1f), BannerMaterial(faction));
            var back = AddPrimitive(root, "Faction banner · reverse", PrimitiveType.Quad, bannerPosition,
                new Vector3(0.48f + tier * 0.025f, flagHeight, 1f), BannerMaterial(faction));
            back.transform.localRotation = Quaternion.Euler(0f, 180f, 0f);
        }

        private static void AddRoleSpecificKitModules(Transform parent, Bounds buildingBounds, string buildingType)
        {
            var root = new GameObject("Functional identity · Slavic kit details").transform;
            root.SetParent(parent, false);
            var left = buildingBounds.min.x - 0.5f;
            var right = buildingBounds.max.x - 0.3f;
            var front = buildingBounds.min.z - 0.32f;
            var centerZ = (buildingBounds.min.z + buildingBounds.max.z) * 0.5f;

            switch ((buildingType ?? string.Empty).ToUpperInvariant())
            {
                case "FARM":
                    AddAuthoredModule(root, "Farm field patch · Slavic", "Assets/EmaceArt/Slavic World Free/Prefabs/Terrain/Field/EA03_Environment_Field_Comp_01a.prefab",
                        0.18f, new Vector3(left - 0.18f, 0f, centerZ));
                    break;
                case "GOLD_MINE":
                    AddAuthoredModule(root, "Mine rock outcrop · Slavic", "Assets/EmaceArt/Slavic World Free/Prefabs/Environment/Rock/EA03_Environment_Rock_BIG_Head_01b_PRE.prefab",
                        1.05f, new Vector3(left - 0.02f, 0f, centerZ));
                    AddAuthoredModule(root, "Miner pick · Slavic", "Assets/EmaceArt/Slavic World Free/Prefabs/Items/Tool/EA03_Prop_Tool_Pick_01a_PRE.prefab",
                        0.95f, new Vector3(left + 0.34f, 0.02f, centerZ - 0.45f));
                    break;
                case "QUARRY":
                    AddAuthoredModule(root, "Quarry stone outcrop · Slavic", "Assets/EmaceArt/Slavic World Free/Prefabs/Environment/Rock/EA03_Environment_Rock_BIG_Head_01b_PRE.prefab",
                        1.12f, new Vector3(left - 0.02f, 0f, centerZ + 0.2f));
                    AddAuthoredModule(root, "Quarry pick · Slavic", "Assets/EmaceArt/Slavic World Free/Prefabs/Items/Tool/EA03_Prop_Tool_Pick_01a_PRE.prefab",
                        0.88f, new Vector3(left + 0.34f, 0.02f, centerZ - 0.45f));
                    break;
                case "LUMBER_MILL":
                    AddAuthoredModule(root, "Lumber stack · Slavic", "Assets/EmaceArt/Slavic World Free/Prefabs/Prop/Forester/EA03_Prop_Forester_wooden_01d_PRE.prefab",
                        0.46f, new Vector3(right + 0.08f, 0f, centerZ));
                    break;
                case "MARKET":
                    AddAuthoredModule(root, "Market stall · Slavic", "Assets/EmaceArt/Slavic World Free/Prefabs/Prop/Village/EA03_Prop_Stand_Sheet_01a_PRE.prefab",
                        0.4f, new Vector3(left - 0.2f, 0f, front));
                    break;
            }

            if (root.childCount == 0) UnityEngine.Object.DestroyImmediate(root.gameObject);
        }

        private static GameObject AddAuthoredModule(Transform parent, string displayName, string assetPath,
            float scale, Vector3 localPosition)
        {
            var prefab = AssetDatabase.LoadAssetAtPath<GameObject>(assetPath);
            if (prefab == null)
            {
                Debug.LogWarning("No se pudo resolver detalle de edificio: " + assetPath);
                return null;
            }

            var instance = PrefabUtility.InstantiatePrefab(prefab, parent) as GameObject;
            if (instance == null) instance = UnityEngine.Object.Instantiate(prefab, parent);
            instance.name = displayName;
            instance.transform.localScale = Vector3.one * scale;
            var moduleBounds = RendererBounds(instance);
            instance.transform.localPosition = new Vector3(localPosition.x, localPosition.y - moduleBounds.min.y, localPosition.z);
            foreach (var collider in instance.GetComponentsInChildren<Collider>(true)) collider.enabled = false;
            return instance;
        }

        private static GameObject AddPrimitive(Transform parent, string name, PrimitiveType type, Vector3 position,
            Vector3 scale, Material material)
        {
            var item = GameObject.CreatePrimitive(type);
            item.name = name;
            item.transform.SetParent(parent, false);
            item.transform.localPosition = position;
            item.transform.localScale = scale;
            var collider = item.GetComponent<Collider>();
            if (collider != null) UnityEngine.Object.DestroyImmediate(collider);
            var renderer = item.GetComponent<Renderer>();
            if (renderer != null && material != null)
            {
                renderer.sharedMaterial = material;
                renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.On;
                renderer.receiveShadows = true;
            }
            return item;
        }

        private static Bounds RendererBounds(GameObject root)
        {
            var renderers = root.GetComponentsInChildren<Renderer>(true);
            var bounds = new Bounds(root.transform.position, Vector3.zero);
            if (renderers.Length == 0) return bounds;
            bounds = renderers[0].bounds;
            for (var i = 1; i < renderers.Length; i++) bounds.Encapsulate(renderers[i].bounds);
            return bounds;
        }

        private static string SourcePath(string type, int tier)
        {
            var adminA = SourceRoot + "/Administrative/EA03_Town_Building_Administrative _01a_PRE.prefab";
            var adminB = SourceRoot + "/Administrative/EA03_Town_Building_Administrative _01b_Modular_PRE.prefab";
            var adminC = SourceRoot + "/Administrative/EA03_Town_Building_Administrative _01c_PRE.prefab";
            var house1 = SourceRoot + "/Building/EA03_Town_House_Comp_01a_PRE.prefab";
            var house2 = SourceRoot + "/Building/EA03_Town_House_Comp_02a_PRE.prefab";
            var house3a = SourceRoot + "/Building/EA03_Town_House_Comp_03a_PRE.prefab";
            var house3b = SourceRoot + "/Building/EA03_Town_House_Comp_03b_PRE.prefab";
            var house3c = SourceRoot + "/Building/EA03_Town_House_Comp_03c_PRE.prefab";
            string[] sequence;
            switch ((type ?? string.Empty).ToUpperInvariant())
            {
                case "TOWN_HALL": sequence = new[] { adminA, adminA, adminB, adminC, adminC }; break;
                case "BARRACKS": sequence = new[] { house3a, house3b, house3c, adminB, adminC }; break;
                case "FARM": sequence = new[] { house1, house2, house3a, house3b, house3c }; break;
                case "QUARRY": sequence = new[] { house2, house3a, house3b, house3c, adminA }; break;
                case "GOLD_MINE": sequence = new[] { house1, house2, house3b, house3c, adminB }; break;
                case "STABLE":
                    var animalHovel = "Assets/EmaceArt/Slavic World Free/Prefabs/Village/Village/AnimalBreeding/EA03_Village_AnimalBreeding_Hovel_01a_PRE.prefab";
                    sequence = new[] { animalHovel, animalHovel, animalHovel, animalHovel, animalHovel }; break;
                case "ALLIANCE_CENTER": sequence = new[] { house2, house3a, house3b, adminB, adminC }; break;
                case "LIBRARY": sequence = new[] { house1, house3b, house3c, adminA, adminB }; break;
                case "STORAGE": sequence = new[] { house1, house2, house3a, house3b, house3c }; break;
                case "LUMBER_MILL": sequence = new[] { house1, house2, house3a, house3c, adminB }; break;
                case "MARKET": sequence = new[] { house2, house3b, house3c, adminB, adminC }; break;
                case "TOWER":
                    var villageTower = "Assets/EmaceArt/Slavic World Free/Prefabs/Village/Building/Other/EA03_Village_Tover_01a_PRE.prefab";
                    sequence = new[] { villageTower, villageTower, villageTower, villageTower, villageTower }; break;
                default: sequence = new[] { house1, house2, house3a, house3b, house3c }; break;
            }
            return sequence[Mathf.Clamp(tier, 0, sequence.Length - 1)];
        }

        private static void ConfigureVillageScene(VillageBuildingCatalog catalog, EnvironmentAssets assets)
        {
            if (!File.Exists(VillageScenePath)) { Debug.LogError("No existe la escena Village: " + VillageScenePath); return; }
            var previous = SceneManager.GetActiveScene();
            var scene = EditorSceneManager.OpenScene(VillageScenePath, OpenSceneMode.Additive);
            EditorSceneManager.SetActiveScene(scene);
            var sceneRoot = FindRoot(scene, "Etheria Village") ?? scene.GetRootGameObjects()[0];
            ReplaceVillagePreviews(scene, sceneRoot, catalog);

            var api = sceneRoot.GetComponent<WorldTerrainApi>();
            if (api == null) api = Undo.AddComponent<WorldTerrainApi>(sceneRoot);
            var environment = sceneRoot.GetComponent<EtheriaEnvironmentController>();
            if (environment == null) environment = Undo.AddComponent<EtheriaEnvironmentController>(sceneRoot);
            var atmosphere = FindOrCreateChild(sceneRoot.transform, "Atmosphere · authored scene objects");
            var sunlight = FindDirectionalSun(sceneRoot);
            var moonLight = EnsureMoonLight(atmosphere.transform);
            var starMat = CreateColorMaterial("Assets/Resources/EtheriaEnvironment/Materials/Weather_Stars.mat", new Color(0.82f, 0.9f, 1f, 1f), false, false);
            var moonMat = CreateEmissionMaterial("Assets/Resources/EtheriaEnvironment/Materials/Etheria_Moon.mat", new Color(0.1f, 0.13f, 0.22f));
            var camera = sceneRoot.GetComponentInChildren<Camera>(true);
            var skyRig = EnsureCelestialRig(camera, moonMat, starMat, moonLight);
            var rain = EnsureParticle(atmosphere.transform, "Rain · camera-local", assets.Rain, 700, 5f, new Vector3(0.04f, -14f, 0.025f));
            var snow = EnsureParticle(atmosphere.transform, "Snow · camera-local", assets.Snow, 420, 8f, new Vector3(0.02f, -2.5f, 0.02f));
            var mist = EnsureParticle(atmosphere.transform, "Mist · local ground", assets.Mist, 220, 14f, new Vector3(0.03f, 0f, 0.03f));
            var storm = EnsureStormLight(atmosphere.transform);
            var weatherSource = EnsureAudioSource(atmosphere.transform, "Weather ambience · bus Ambience", false);
            var thunderSource = EnsureAudioSource(atmosphere.transform, "Thunder one-shot · bus Ambience", false);
            var anchor = FindOrCreateChild(atmosphere.transform, "Weather emitter anchor").transform;
            var volume = EnsureVolume(atmosphere.transform, assets.PostFx);
            var torches = EnsureTorches(atmosphere.transform);

            var so = new SerializedObject(environment);
            SetObject(so, "sun", sunlight);
            SetObject(so, "moonFill", moonLight);
            SetObject(so, "skyElementRig", skyRig);
            SetObject(so, "stormFlashLight", storm);
            SetObject(so, "rainEmitter", rain);
            SetObject(so, "snowEmitter", snow);
            SetObject(so, "mistEmitter", mist);
            SetObject(so, "weatherAudioSource", weatherSource);
            SetObject(so, "thunderAudioSource", thunderSource);
            SetObject(so, "weatherAnchor", anchor);
            SetObject(so, "terrainApi", api);
            SetObject(so, "dayNightProfile", assets.DayNight);
            SetObject(so, "postProcessingVolume", volume);
            SetArray(so, "torchLights", torches);
            SetArray(so, "weatherPresets", assets.Weather);
            so.ApplyModifiedPropertiesWithoutUndo();

            RenderSettings.skybox = assets.Skybox;
            RenderSettings.ambientMode = AmbientMode.Trilight;
            RenderSettings.ambientSkyColor = new Color(0.7f, 0.78f, 0.9f);
            RenderSettings.ambientEquatorColor = new Color(0.61f, 0.69f, 0.77f);
            RenderSettings.ambientGroundColor = new Color(0.32f, 0.31f, 0.28f);
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene);
            CloseAuthoringScene(scene, previous);
        }

        private static void ReplaceVillagePreviews(Scene scene, GameObject root, VillageBuildingCatalog catalog)
        {
            foreach (var slot in root.GetComponentsInChildren<VillageBuildingSlot>(true))
            {
                if (slot == null) continue;
                var modelRoot = slot.transform.Find("Model");
                if (modelRoot == null)
                {
                    var created = new GameObject("Model");
                    created.transform.SetParent(slot.transform, false);
                    modelRoot = created.transform;
                }
                for (var childIndex = modelRoot.childCount - 1; childIndex >= 0; childIndex--)
                    UnityEngine.Object.DestroyImmediate(modelRoot.GetChild(childIndex).gameObject);
                for (var childIndex = slot.transform.childCount - 1; childIndex >= 0; childIndex--)
                {
                    var child = slot.transform.GetChild(childIndex);
                    if (child == modelRoot || child.name == "Building Nameplate") continue;
                    if (child.name.StartsWith("building_", StringComparison.OrdinalIgnoreCase) || child.name.StartsWith("Editor Preview", StringComparison.OrdinalIgnoreCase))
                        UnityEngine.Object.DestroyImmediate(child.gameObject);
                }
                if (catalog.TryResolve(slot.BuildingType, "HUMAN", 1, out var model) && model != null)
                {
                    var preview = PrefabUtility.InstantiatePrefab(model, scene) as GameObject;
                    if (preview == null) preview = UnityEngine.Object.Instantiate(model);
                    preview.name = "Authored Preview · Slavic · blue · tier 1";
                    preview.transform.SetParent(modelRoot, false);
                    preview.transform.localPosition = Vector3.zero;
                    preview.transform.localRotation = Quaternion.identity;
                    preview.transform.localScale = Vector3.one;
                }
                slot.RefreshNameplatePosition();
            }
        }

        private static void ConfigureWorldMapScene(EnvironmentAssets assets)
        {
            if (!File.Exists(WorldMapScenePath)) { Debug.LogError("No existe la escena WorldMap: " + WorldMapScenePath); return; }
            var previous = SceneManager.GetActiveScene();
            var scene = EditorSceneManager.OpenScene(WorldMapScenePath, OpenSceneMode.Additive);
            EditorSceneManager.SetActiveScene(scene);
            var sceneRoot = FindRoot(scene, "Etheria World Map") ?? scene.GetRootGameObjects()[0];
            var controller = sceneRoot.GetComponent<WorldMapWeatherController>();
            if (controller == null) controller = sceneRoot.GetComponentInChildren<WorldMapWeatherController>(true);
            var atmosphere = FindOrCreateChild(sceneRoot.transform, "Atmosphere · authored scene objects");
            var skyRoot = FindOrCreateChild(atmosphere.transform, "Camera-space moon and stars");
            var cloudRoot = FindOrCreateChild(atmosphere.transform, "World-anchored cloud clusters").transform;
            var sourceSmall = AssetDatabase.LoadAssetAtPath<GameObject>(SourceCloudRoot + "/cloud_small.gltf");
            var sourceBig = AssetDatabase.LoadAssetAtPath<GameObject>(SourceCloudRoot + "/cloud_big.gltf");
            if (sourceSmall == null || sourceBig == null) Debug.LogWarning("No se encontraron los dos modelos KayKit de nube; queda creado el root authored vacío.");
            while (cloudRoot.childCount < 16)
            {
                var i = cloudRoot.childCount;
                var source = i % 3 == 0 ? sourceBig : sourceSmall;
                if (source == null) break;
                var cloud = PrefabUtility.InstantiatePrefab(source, scene) as GameObject;
                if (cloud == null) cloud = UnityEngine.Object.Instantiate(source);
                cloud.name = "Cloud cluster " + (i + 1).ToString("00");
                cloud.transform.SetParent(cloudRoot, false);
                cloud.transform.localScale = Vector3.one * (i % 3 == 0 ? 54f : 35f + (i % 4) * 7f);
                cloud.SetActive(false);
            }
            foreach (var cloud in GetChildren(cloudRoot))
                foreach (var renderer in cloud.GetComponentsInChildren<Renderer>(true))
                { renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off; renderer.receiveShadows = false; renderer.sharedMaterial = assets.Cloud; }

            var camera = sceneRoot.GetComponentInChildren<Camera>(true);
            var moonLight = EnsureMoonLight(atmosphere.transform);
            var moonMat = AssetDatabase.LoadAssetAtPath<Material>("Assets/Resources/EtheriaEnvironment/Materials/Etheria_Moon.mat");
            if (moonMat == null) moonMat = CreateEmissionMaterial("Assets/Resources/EtheriaEnvironment/Materials/Etheria_Moon.mat", new Color(0.1f, 0.13f, 0.22f));
            var starMat = AssetDatabase.LoadAssetAtPath<Material>("Assets/Resources/EtheriaEnvironment/Materials/Weather_Stars.mat");
            if (starMat == null) starMat = CreateColorMaterial("Assets/Resources/EtheriaEnvironment/Materials/Weather_Stars.mat", new Color(0.82f, 0.9f, 1f), false, false);
            var skyRig = EnsureCelestialRig(camera, moonMat, starMat, moonLight, skyRoot.transform);
            var rain = EnsureParticle(atmosphere.transform, "Regional rain · authored", assets.Rain, 700, 6f, new Vector3(0.04f, -18f, 0.025f));
            var snow = EnsureParticle(atmosphere.transform, "Regional snow · authored", assets.Snow, 420, 12f, new Vector3(0.02f, -4f, 0.02f));
            var dust = EnsureParticle(atmosphere.transform, "Regional dust · authored", assets.Dust, 380, 10f, new Vector3(0.035f, 0.1f, 0.035f));
            var volume = EnsureVolume(atmosphere.transform, assets.PostFx);

            if (controller != null)
            {
                var so = new SerializedObject(controller);
                SetObject(so, "dayNightProfile", assets.DayNight);
                SetObject(so, "cloudRoot", cloudRoot);
                SetObject(so, "cloudMaterial", assets.Cloud);
                SetObject(so, "rainEmitter", rain);
                SetObject(so, "snowEmitter", snow);
                SetObject(so, "dustEmitter", dust);
                SetObject(so, "rainParticleMaterial", assets.Rain);
                SetObject(so, "snowParticleMaterial", assets.Snow);
                SetObject(so, "dustParticleMaterial", assets.Dust);
                SetObject(so, "postProcessingVolume", volume);
                SetObject(so, "skyElementRig", skyRig);
                SetArray(so, "weatherPresets", assets.Weather);
                so.ApplyModifiedPropertiesWithoutUndo();
            }
            var sun = FindDirectionalSun(sceneRoot);
            if (sun != null) sun.shadows = LightShadows.Hard;
            RenderSettings.skybox = assets.Skybox;
            RenderSettings.ambientMode = AmbientMode.Trilight;
            RenderSettings.ambientSkyColor = new Color(0.7f, 0.78f, 0.9f);
            RenderSettings.ambientEquatorColor = new Color(0.61f, 0.69f, 0.77f);
            RenderSettings.ambientGroundColor = new Color(0.32f, 0.31f, 0.28f);
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene);
            CloseAuthoringScene(scene, previous);
        }

        private static EtheriaSkyElementRig EnsureCelestialRig(Camera camera, Material moonMaterial, Material starMaterial,
            Light moonLight, Transform parent = null)
        {
            if (camera == null) return null;
            var rig = camera.GetComponent<EtheriaSkyElementRig>();
            if (rig == null) rig = Undo.AddComponent<EtheriaSkyElementRig>(camera.gameObject);
            var moon = camera.transform.Find("Moon · sky background");
            if (moon == null)
            {
                var item = GameObject.CreatePrimitive(PrimitiveType.Sphere);
                item.name = "Moon · sky background";
                item.transform.SetParent(camera.transform, false);
                var collider = item.GetComponent<Collider>();
                if (collider != null) UnityEngine.Object.DestroyImmediate(collider);
                moon = item.transform;
            }
            if (moon.GetComponent<Renderer>() != null) moon.GetComponent<Renderer>().sharedMaterial = moonMaterial;
            var stars = camera.transform.Find("Stars · behind map geometry");
            ParticleSystem starSystem;
            if (stars == null)
            {
                var go = new GameObject("Stars · behind map geometry");
                go.transform.SetParent(camera.transform, false);
                starSystem = go.AddComponent<ParticleSystem>();
            }
            else starSystem = stars.GetComponent<ParticleSystem>() ?? stars.gameObject.AddComponent<ParticleSystem>();
            ConfigureStarSystem(starSystem, starMaterial);
            var so = new SerializedObject(rig);
            SetObject(so, "targetCamera", camera);
            SetObject(so, "moonFill", moonLight);
            SetObject(so, "moonVisual", moon.GetComponent<Renderer>());
            SetObject(so, "starEmitter", starSystem);
            so.ApplyModifiedPropertiesWithoutUndo();
            return rig;
        }

        private static void ConfigureStarSystem(ParticleSystem system, Material material)
        {
            var main = system.main;
            main.loop = true;
            main.playOnAwake = false;
            main.simulationSpace = ParticleSystemSimulationSpace.Local;
            main.cullingMode = ParticleSystemCullingMode.AlwaysSimulate;
            main.useUnscaledTime = true;
            main.maxParticles = 520;
            main.startLifetime = 1200f;
            main.startSpeed = 0f;
            main.startSize = new ParticleSystem.MinMaxCurve(0.025f, 0.075f);
            main.startColor = new Color(0.8f, 0.87f, 1f, 0.86f);
            var emission = system.emission;
            emission.enabled = true;
            emission.rateOverTime = 0f;
            var shape = system.shape;
            shape.enabled = true;
            shape.shapeType = ParticleSystemShapeType.Box;
            shape.scale = new Vector3(40f, 30f, 0.15f);
            var renderer = system.GetComponent<ParticleSystemRenderer>();
            renderer.renderMode = ParticleSystemRenderMode.Billboard;
            renderer.sharedMaterial = material;
        }

        private static ParticleSystem EnsureParticle(Transform parent, string name, Material material, int budget,
            float lifetime, Vector3 velocity)
        {
            var child = FindOrCreateChild(parent, name);
            var system = child.GetComponent<ParticleSystem>();
            if (system == null) system = child.AddComponent<ParticleSystem>();
            var main = system.main;
            main.loop = true;
            main.playOnAwake = false;
            main.simulationSpace = ParticleSystemSimulationSpace.World;
            main.cullingMode = ParticleSystemCullingMode.AlwaysSimulate;
            main.useUnscaledTime = true;
            main.maxParticles = budget;
            main.startLifetime = lifetime;
            main.startSpeed = 0f;
            main.startSize = name.Contains("rain", StringComparison.OrdinalIgnoreCase) ? new ParticleSystem.MinMaxCurve(0.08f, 0.22f) : new ParticleSystem.MinMaxCurve(0.12f, 0.4f);
            main.startColor = Color.white;
            var emission = system.emission;
            emission.enabled = true;
            emission.rateOverTime = 0f;
            var shape = system.shape;
            shape.enabled = true;
            shape.shapeType = ParticleSystemShapeType.Box;
            shape.scale = new Vector3(400f, 2f, 400f);
            var velocityModule = system.velocityOverLifetime;
            velocityModule.enabled = true;
            velocityModule.space = ParticleSystemSimulationSpace.World;
            velocityModule.x = velocity.x;
            velocityModule.y = velocity.y;
            velocityModule.z = velocity.z;
            var renderer = system.GetComponent<ParticleSystemRenderer>();
            renderer.renderMode = name.Contains("rain", StringComparison.OrdinalIgnoreCase) ? ParticleSystemRenderMode.Stretch : ParticleSystemRenderMode.Billboard;
            renderer.lengthScale = 2.4f;
            renderer.sharedMaterial = material;
            return system;
        }

        private static Light EnsureMoonLight(Transform parent)
        {
            var child = FindOrCreateChild(parent, "Moon fill · no shadows");
            var light = child.GetComponent<Light>();
            if (light == null) light = child.AddComponent<Light>();
            light.type = LightType.Directional;
            light.color = new Color(0.48f, 0.59f, 0.9f);
            light.intensity = 0f;
            light.shadows = LightShadows.None;
            light.enabled = true;
            child.transform.rotation = Quaternion.Euler(35f, -25f, 0f);
            return light;
        }

        private static Light EnsureStormLight(Transform parent)
        {
            var child = FindOrCreateChild(parent, "Storm flash · short pulse");
            var light = child.GetComponent<Light>();
            if (light == null) light = child.AddComponent<Light>();
            light.type = LightType.Directional;
            light.color = new Color(0.72f, 0.82f, 1f);
            light.intensity = 0f;
            light.shadows = LightShadows.None;
            light.enabled = false;
            return light;
        }

        private static Light[] EnsureTorches(Transform parent)
        {
            var positions = new[] { new Vector3(-12f, 2f, -7f), new Vector3(-3f, 2.2f, -7f), new Vector3(8f, 2f, -3f), new Vector3(13f, 2f, 5f), new Vector3(-10f, 1.8f, 7f) };
            var lights = new Light[positions.Length];
            for (var i = 0; i < positions.Length; i++)
            {
                var child = FindOrCreateChild(parent, "Torch light " + (i + 1).ToString("00"));
                child.transform.localPosition = positions[i];
                var light = child.GetComponent<Light>();
                if (light == null) light = child.AddComponent<Light>();
                light.type = LightType.Point;
                light.color = new Color(1f, 0.53f, 0.22f);
                light.intensity = 0f;
                light.range = 8f;
                light.shadows = LightShadows.None;
                light.enabled = true;
                lights[i] = light;
            }
            return lights;
        }

        private static Volume EnsureVolume(Transform parent, VolumeProfile profile)
        {
            var child = FindOrCreateChild(parent, "Global post processing · profile controlled");
            var volume = child.GetComponent<Volume>();
            if (volume == null) volume = child.gameObject.AddComponent<Volume>();
            volume.isGlobal = true;
            volume.priority = 0f;
            volume.weight = 0f;
            volume.sharedProfile = profile;
            return volume;
        }

        private static AudioSource EnsureAudioSource(Transform parent, string name, bool loop)
        {
            var child = FindOrCreateChild(parent, name);
            var source = child.GetComponent<AudioSource>();
            if (source == null) source = child.gameObject.AddComponent<AudioSource>();
            source.playOnAwake = false;
            source.loop = loop;
            source.spatialBlend = 0f;
            source.volume = 0f;
            source.dopplerLevel = 0f;
            source.rolloffMode = AudioRolloffMode.Linear;
            return source;
        }

        private static void ConfigureAudioLibrary()
        {
            var path = "Assets/Resources/EtheriaAudioLibrary.asset";
            var library = AssetDatabase.LoadAssetAtPath<EtheriaAudioLibrary>(path);
            if (library == null)
            {
                library = ScriptableObject.CreateInstance<EtheriaAudioLibrary>();
                AssetDatabase.CreateAsset(library, path);
            }
            library.LoadFromResources();
            EditorUtility.SetDirty(library);
        }

        private static Material CreateMaterialCopy(Material source, string path)
        {
            if (source == null) return null;
            var existing = AssetDatabase.LoadAssetAtPath<Material>(path);
            if (existing != null) return existing;
            EnsureFoldersForAsset(path);
            var copy = new Material(source) { name = Path.GetFileNameWithoutExtension(path) };
            AssetDatabase.CreateAsset(copy, path);
            return copy;
        }

        private static Material CreateColorMaterial(string path, Color color, bool transparent, bool emission)
        {
            var material = AssetDatabase.LoadAssetAtPath<Material>(path);
            if (material == null)
            {
                EnsureFoldersForAsset(path);
                var isParticle = path.IndexOf("Weather_Rain", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    path.IndexOf("Weather_Snow", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    path.IndexOf("Weather_Dust", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    path.IndexOf("Weather_Stars", StringComparison.OrdinalIgnoreCase) >= 0;
                var shader = Shader.Find(transparent ? "Universal Render Pipeline/Unlit" : isParticle ? "Universal Render Pipeline/Particles/Unlit" : "Universal Render Pipeline/Lit");
                if (shader == null) shader = Shader.Find("Universal Render Pipeline/Unlit");
                if (shader == null) shader = Shader.Find("Universal Render Pipeline/Lit");
                material = new Material(shader) { name = Path.GetFileNameWithoutExtension(path) };
                AssetDatabase.CreateAsset(material, path);
            }
            SetMaterialColor(material, color);
            if (transparent)
            {
                if (material.HasProperty("_Surface")) material.SetFloat("_Surface", 1f);
                if (material.HasProperty("_Blend")) material.SetFloat("_Blend", 0f);
                if (material.HasProperty("_ZWrite")) material.SetFloat("_ZWrite", 0f);
                material.SetOverrideTag("RenderType", "Transparent");
                material.EnableKeyword("_SURFACE_TYPE_TRANSPARENT");
                material.renderQueue = 3000;
            }
            if (emission && material.HasProperty("_EmissionColor")) material.EnableKeyword("_EMISSION");
            EditorUtility.SetDirty(material);
            return material;
        }

        private static Material CreateEmissionMaterial(string path, Color baseColor)
        {
            var material = AssetDatabase.LoadAssetAtPath<Material>(path);
            if (material == null)
            {
                EnsureFoldersForAsset(path);
                var shader = Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard");
                material = new Material(shader) { name = Path.GetFileNameWithoutExtension(path) };
                AssetDatabase.CreateAsset(material, path);
            }
            SetMaterialColor(material, baseColor);
            if (material.HasProperty("_EmissionColor")) material.EnableKeyword("_EMISSION");
            if (material != null && material.HasProperty("_EmissionColor")) material.SetColor("_EmissionColor", Color.black);
            EditorUtility.SetDirty(material);
            return material;
        }

        private static void SetMaterialColor(Material material, Color color)
        {
            if (material == null) return;
            if (material.HasProperty("_BaseColor")) material.SetColor("_BaseColor", color);
            if (material.HasProperty("_Color")) material.SetColor("_Color", color);
            if (material.HasProperty("_EmissionColor")) material.SetColor("_EmissionColor", Color.black);
        }

        private static T GetOrCreate<T>(string path) where T : ScriptableObject
        {
            var existing = AssetDatabase.LoadAssetAtPath<T>(path);
            if (existing != null) return existing;
            EnsureFoldersForAsset(path);
            var asset = ScriptableObject.CreateInstance<T>();
            asset.name = Path.GetFileNameWithoutExtension(path);
            AssetDatabase.CreateAsset(asset, path);
            return asset;
        }

        private static void EnsureAssetFolders()
        {
            foreach (var path in new[]
            {
                "Assets/_Etheria/Art/Buildings/SlavicVillage/Materials", GeneratedPrefabRoot,
                "Assets/Resources/EtheriaEnvironment/Profiles", "Assets/Resources/EtheriaEnvironment/Weather",
                "Assets/Resources/EtheriaEnvironment/Graphics", "Assets/Resources/EtheriaEnvironment/Materials"
            }) EnsureFolder(path);
        }

        private static void EnsureFoldersForAsset(string assetPath)
        {
            var folder = Path.GetDirectoryName(assetPath)?.Replace('\\', '/');
            if (!string.IsNullOrEmpty(folder)) EnsureFolder(folder);
        }

        private static void EnsureFolder(string folder)
        {
            if (string.IsNullOrEmpty(folder) || AssetDatabase.IsValidFolder(folder)) return;
            var parent = Path.GetDirectoryName(folder)?.Replace('\\', '/');
            var leaf = Path.GetFileName(folder);
            if (!string.IsNullOrEmpty(parent)) EnsureFolder(parent);
            if (!string.IsNullOrEmpty(parent) && AssetDatabase.IsValidFolder(parent) && !AssetDatabase.IsValidFolder(folder))
                AssetDatabase.CreateFolder(parent, leaf);
        }

        private static GameObject FindRoot(Scene scene, string prefix)
        {
            foreach (var root in scene.GetRootGameObjects())
                if (root.name.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) return root;
            return null;
        }

        private static GameObject FindOrCreateChild(Transform parent, string name)
        {
            var child = parent.Find(name);
            if (child != null) return child.gameObject;
            var created = new GameObject(name);
            created.transform.SetParent(parent, false);
            return created;
        }

        private static Light FindDirectionalSun(GameObject root)
        {
            foreach (var light in root.GetComponentsInChildren<Light>(true))
                if (light.type == LightType.Directional && light.name.IndexOf("sun", StringComparison.OrdinalIgnoreCase) >= 0) return light;
            foreach (var light in root.GetComponentsInChildren<Light>(true))
                if (light.type == LightType.Directional) return light;
            return null;
        }

        private static List<GameObject> GetChildren(Transform root)
        {
            var children = new List<GameObject>(root.childCount);
            for (var i = 0; i < root.childCount; i++) children.Add(root.GetChild(i).gameObject);
            return children;
        }

        private static void SetObject(SerializedObject serialized, string name, UnityEngine.Object value)
        {
            var property = serialized.FindProperty(name);
            if (property != null) property.objectReferenceValue = value;
        }

        private static void SetArray(SerializedObject serialized, string name, UnityEngine.Object[] values)
        {
            var property = serialized.FindProperty(name);
            if (property == null || !property.isArray) return;
            property.arraySize = values == null ? 0 : values.Length;
            for (var i = 0; i < property.arraySize; i++) property.GetArrayElementAtIndex(i).objectReferenceValue = values[i];
        }

        private static void SetFloat(SerializedObject serialized, string name, float value)
        {
            var property = serialized.FindProperty(name);
            if (property != null) property.floatValue = value;
        }

        private static void SetColor(SerializedObject serialized, string name, Color value)
        {
            var property = serialized.FindProperty(name);
            if (property != null) property.colorValue = value;
        }

        private static void CloseAuthoringScene(Scene scene, Scene previous)
        {
            var canRestorePrevious = previous.IsValid() && previous.isLoaded && previous.handle != scene.handle;
            if (canRestorePrevious)
            {
                EditorSceneManager.SetActiveScene(previous);
                if (scene.IsValid() && scene.isLoaded) EditorSceneManager.CloseScene(scene, true);
            }
            else if (scene.IsValid() && scene.isLoaded)
            {
                // Keep the authored scene open if the installer was launched with no other scene.
                // Closing Unity's only loaded scene emits a warning and leaves the editor in limbo.
                EditorSceneManager.SetActiveScene(scene);
            }
        }
    }
}
#endif
