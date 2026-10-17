#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using Etheria.Runtime.Features.WorldMap;
using Etheria.Runtime.Features.WorldMap.Terrain;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace Etheria.EditorTools
{
    /// <summary>
    /// Builds the shared, editable terrain material library and wires it into the authored
    /// village scene and the EWC1 chunk streamer. Source maps remain untouched in SourceMaps.
    /// </summary>
    public static class EtheriaPbrMaterialLibraryBaker
    {
        private const string Root = "Assets/_Etheria/Art/Materials/PBR";
        private const string Sources = Root + "/SourceMaps";
        private const string Masks = Root + "/GeneratedMasks";
        private const string Materials = Root + "/Materials";
        private const string ShaderName = "Etheria/Terrain/PBR Vertex Palette";
        private const string VillageScenePath = "Assets/_Etheria/Scenes/Village.unity";
        private const string WorldMapScenePath = "Assets/_Etheria/Scenes/WorldMap.unity";
        private const string GroundMeshPath = "Assets/_Etheria/Art/Terrain/VillageVoxel/VillageVoxelGround.asset";
        private const string PathsMeshPath = "Assets/_Etheria/Art/Terrain/VillageVoxel/VillageVoxelPaths.asset";

        private sealed class Surface
        {
            public string name, maps;
            public Color tint;
            public float tileMeters, textureColor, normal, smoothness, metallic, ao;
            public Surface(string name, string maps, Color tint, float tileMeters,
                float textureColor, float normal, float smoothness, float metallic, float ao)
            {
                this.name = name; this.maps = maps; this.tint = tint; this.tileMeters = tileMeters;
                this.textureColor = textureColor; this.normal = normal; this.smoothness = smoothness;
                this.metallic = metallic; this.ao = ao;
            }
        }

        private static readonly Color[] VillageTints =
        {
            Hex("78944F"), Hex("8FA85F"), Hex("9BAE63"), Hex("718C49"),
            Hex("A78254"), Hex("A7AAA1"), Hex("B2A485"), Hex("AD8051"),
            Hex("B4A78D"), Hex("C4B99D")
        };

        [MenuItem("Etheria/Art/PBR/Build shared terrain materials", priority = 25)]
        public static void Build()
        {
            EnsureFolder("Assets/_Etheria/Art/Materials");
            EnsureFolder(Root);
            EnsureFolder(Masks);
            EnsureFolder(Materials);
            ConfigureSourceImporters();
            GeneratePackedMasks();

            var shader = Shader.Find(ShaderName);
            if (shader == null)
            {
                Debug.LogError("No se encontró el shader " + ShaderName + ". Revisá la consola de Unity antes de volver a generar los materiales.");
                return;
            }

            var village = CreateVillageMaterials(shader);
            var world = CreateWorldMaterials(shader);
            CreateMaterial(shader, "Shared_Wood", new Surface("Wood", "fine_grained_wood", Hex("B58A59"), .9f, .38f, .22f, .20f, 0f, .24f));
            UpdateVillageMeshData();
            ApplyVillageMaterials(village);
            ApplyWorldMapMaterials(world);
            AssetDatabase.SaveAssets();
            AssetDatabase.Refresh();
            Debug.Log("Biblioteca PBR lista: 10 variantes de terreno/caminos para la aldea, 7 superficies EWC1 y el material base compartido de madera. Geometría estratégica y datos EWC1 sin cambios.");
        }

        /// <summary>Used by the village scene baker; returns null until this library has been built.</summary>
        public static Material[] LoadVillageTerrainMaterials()
        {
            var result = new Material[10];
            for (var i = 0; i < result.Length; i++)
            {
                result[i] = AssetDatabase.LoadAssetAtPath<Material>(Materials + "/Village_" + VillageNames[i] + ".mat");
                if (result[i] == null) return null;
            }
            return result;
        }

        private static readonly string[] VillageNames =
        {
            "Grass_Deep", "Grass_Meadow", "Grass_Sunlit", "Grass_Moss", "Soil_Earth",
            "Stone_Slate", "Stone_Edge", "Path_Earth", "Path_Cobble", "Path_LightStone"
        };

        private static void ConfigureSourceImporters()
        {
            foreach (var id in new[] { "grass_ground", "forrest_ground_01", "rocky_terrain", "rock_01", "dirt_floor", "snow_02", "cobblestone_floor_001", "fine_grained_wood" })
            {
                ConfigureTexture(Sources + "/" + id + "_diff.jpg", TextureImporterType.Default, true, false, TextureImporterFormat.ETC2_RGB4);
                ConfigureTexture(Sources + "/" + id + "_nor_gl.png", TextureImporterType.NormalMap, false, false, TextureImporterFormat.ETC2_RGBA8);
                // ARM inputs are only made readable if their derived mask needs rebuilding.
                ConfigureTexture(Sources + "/" + id + "_arm.png", TextureImporterType.Default, false, false, TextureImporterFormat.ETC2_RGBA8);
            }
        }

        private static void ConfigureTexture(string path, TextureImporterType type, bool srgb, bool readable,
            TextureImporterFormat androidFormat)
        {
            var importer = AssetImporter.GetAtPath(path) as TextureImporter;
            if (importer == null)
            {
                Debug.LogWarning("Falta el mapa de materiales: " + path);
                return;
            }
            var android = importer.GetPlatformTextureSettings("Android");
            var changed = importer.textureType != type || importer.sRGBTexture != srgb ||
                          !importer.mipmapEnabled || importer.isReadable != readable ||
                          importer.maxTextureSize != 1024 || importer.textureCompression != TextureImporterCompression.Compressed ||
                          importer.compressionQuality != 75 || importer.wrapMode != TextureWrapMode.Repeat ||
                          importer.filterMode != FilterMode.Trilinear || importer.anisoLevel != 4 ||
                          !android.overridden || android.maxTextureSize != 1024 || android.format != androidFormat ||
                          android.textureCompression != TextureImporterCompression.Compressed || android.compressionQuality != 75;
            if (!changed) return;
            importer.textureType = type;
            importer.sRGBTexture = srgb;
            importer.mipmapEnabled = true;
            importer.isReadable = readable;
            importer.maxTextureSize = 1024;
            importer.textureCompression = TextureImporterCompression.Compressed;
            importer.compressionQuality = 75;
            importer.wrapMode = TextureWrapMode.Repeat;
            importer.filterMode = FilterMode.Trilinear;
            importer.anisoLevel = 4;
            android.name = "Android";
            android.overridden = true;
            android.maxTextureSize = 1024;
            android.format = androidFormat;
            android.textureCompression = TextureImporterCompression.Compressed;
            android.compressionQuality = 75;
            importer.SetPlatformTextureSettings(android);
            importer.SaveAndReimport();
        }

        private static void GeneratePackedMasks()
        {
            var ids = new[] { "grass_ground", "forrest_ground_01", "rocky_terrain", "rock_01", "dirt_floor", "snow_02", "cobblestone_floor_001", "fine_grained_wood" };
            foreach (var id in ids)
            {
                var sourcePath = Sources + "/" + id + "_arm.png";
                var destination = Masks + "/" + id + "_mask.png";
                if (File.Exists(Path.GetFullPath(destination)) &&
                    File.GetLastWriteTimeUtc(Path.GetFullPath(destination)) >= File.GetLastWriteTimeUtc(Path.GetFullPath(sourcePath)))
                    continue;

                ConfigureTexture(sourcePath, TextureImporterType.Default, false, true, TextureImporterFormat.ETC2_RGBA8);
                try
                {
                    var source = AssetDatabase.LoadAssetAtPath<Texture2D>(sourcePath);
                    if (source == null || !source.isReadable)
                    {
                        Debug.LogWarning("No se pudo leer el ARM para empaquetar la máscara: " + sourcePath);
                        continue;
                    }
                    var pixels = source.GetPixels32();
                    var packed = new Color32[pixels.Length];
                    for (var i = 0; i < pixels.Length; i++)
                    {
                        // Poly Haven ARM: R=AO, G=roughness, B=metallic.
                        // Etheria mask: R=metallic, G=AO, B=detail mask, A=smoothness.
                        packed[i] = new Color32(pixels[i].b, pixels[i].r, 255, (byte)(255 - pixels[i].g));
                    }
                    var image = new Texture2D(source.width, source.height, TextureFormat.RGBA32, false, true);
                    image.SetPixels32(packed);
                    image.Apply(false, false);
                    File.WriteAllBytes(Path.GetFullPath(destination), image.EncodeToPNG());
                    UnityEngine.Object.DestroyImmediate(image);
                    AssetDatabase.ImportAsset(destination, ImportAssetOptions.ForceUpdate);
                    ConfigureTexture(destination, TextureImporterType.Default, false, false, TextureImporterFormat.ETC2_RGBA8);
                }
                finally
                {
                    // Read/Write is only needed while packing. Keep raw source maps lean afterward.
                    ConfigureTexture(sourcePath, TextureImporterType.Default, false, false, TextureImporterFormat.ETC2_RGBA8);
                }
            }
        }

        private static Material[] CreateVillageMaterials(Shader shader)
        {
            var defs = new[]
            {
                new Surface(VillageNames[0], "grass_ground", VillageTints[0], 2.4f, .32f, .20f, .14f, 0f, .28f),
                new Surface(VillageNames[1], "forrest_ground_01", VillageTints[1], 2.1f, .28f, .18f, .14f, 0f, .26f),
                new Surface(VillageNames[2], "grass_ground", VillageTints[2], 2.2f, .30f, .17f, .14f, 0f, .24f),
                new Surface(VillageNames[3], "forrest_ground_01", VillageTints[3], 2.0f, .30f, .20f, .13f, 0f, .30f),
                new Surface(VillageNames[4], "dirt_floor", VillageTints[4], 2.2f, .42f, .22f, .12f, 0f, .30f),
                new Surface(VillageNames[5], "rock_01", VillageTints[5], 1.8f, .35f, .22f, .15f, 0f, .32f),
                new Surface(VillageNames[6], "rocky_terrain", VillageTints[6], 2.1f, .30f, .24f, .13f, 0f, .30f),
                new Surface(VillageNames[7], "dirt_floor", VillageTints[7], 1.7f, .46f, .22f, .14f, 0f, .25f),
                new Surface(VillageNames[8], "cobblestone_floor_001", VillageTints[8], 1.55f, .42f, .24f, .18f, 0f, .34f),
                new Surface(VillageNames[9], "cobblestone_floor_001", VillageTints[9], 1.8f, .34f, .18f, .16f, 0f, .28f)
            };
            var result = new Material[defs.Length];
            for (var i = 0; i < defs.Length; i++) result[i] = CreateMaterial(shader, "Village_" + defs[i].name, defs[i]);
            return result;
        }

        private static Material[] CreateWorldMaterials(Shader shader)
        {
            var legacyWaterShelf = AssetDatabase.LoadAssetAtPath<Material>("Assets/_Etheria/Art/Materials/WorldMapVoxelGround.mat");
            var result = new Material[Ewc1TerrainMeshBuilder.GroundMaterialCount];
            result[0] = CreateMaterial(shader, "World_Grass", new Surface("Grass", "grass_ground", Color.white, 32f, .13f, .12f, .12f, 0f, .22f));
            result[1] = CreateMaterial(shader, "World_Forest", new Surface("Forest", "forrest_ground_01", Color.white, 24f, .15f, .14f, .12f, 0f, .24f));
            result[2] = CreateMaterial(shader, "World_Mountain", new Surface("Mountain", "rocky_terrain", Color.white, 48f, .17f, .16f, .14f, 0f, .28f));
            result[3] = legacyWaterShelf;
            result[4] = CreateMaterial(shader, "World_Road", new Surface("Road", "cobblestone_floor_001", Color.white, 14f, .16f, .15f, .16f, 0f, .24f));
            result[5] = CreateMaterial(shader, "World_Soil", new Surface("Soil", "dirt_floor", Color.white, 28f, .14f, .13f, .12f, 0f, .26f));
            result[6] = CreateMaterial(shader, "World_Snow", new Surface("Snow", "snow_02", Color.white, 30f, .12f, .10f, .18f, 0f, .20f));
            result[7] = CreateMaterial(shader, "World_CliffRock", new Surface("Cliff Rock", "rock_01", Color.white, 18f, .17f, .16f, .14f, 0f, .28f));
            for (var i = 0; i < result.Length; i++)
                if (result[i] == null) Debug.LogError("No se pudo construir el material de terreno EWC1 en el slot " + i + ".");
            return result;
        }

        private static Material CreateMaterial(Shader shader, string assetName, Surface surface)
        {
            var diffuse = AssetDatabase.LoadAssetAtPath<Texture2D>(Sources + "/" + surface.maps + "_diff.jpg");
            var normal = AssetDatabase.LoadAssetAtPath<Texture2D>(Sources + "/" + surface.maps + "_nor_gl.png");
            var mask = AssetDatabase.LoadAssetAtPath<Texture2D>(Masks + "/" + surface.maps + "_mask.png");
            if (diffuse == null || normal == null || mask == null)
            {
                Debug.LogError("Faltan mapas para material " + assetName + " (base=" + (diffuse != null) + ", normal=" + (normal != null) + ", mask=" + (mask != null) + ").");
                return null;
            }

            var path = Materials + "/" + assetName + ".mat";
            var material = AssetDatabase.LoadAssetAtPath<Material>(path);
            if (material == null)
            {
                material = new Material(shader) { name = assetName };
                AssetDatabase.CreateAsset(material, path);
            }
            material.shader = shader;
            material.SetTexture("_BaseMap", diffuse);
            material.SetTexture("_BumpMap", normal);
            material.SetTexture("_MaskMap", mask);
            material.SetColor("_BaseColor", surface.tint);
            material.SetFloat("_BumpScale", surface.normal);
            material.SetFloat("_Metallic", surface.metallic);
            material.SetFloat("_Smoothness", surface.smoothness);
            material.SetFloat("_OcclusionStrength", surface.ao);
            material.SetFloat("_TextureColorStrength", surface.textureColor);
            var scale = new Vector2(1f / Mathf.Max(.1f, surface.tileMeters), 1f / Mathf.Max(.1f, surface.tileMeters));
            material.SetTextureScale("_BaseMap", scale);
            material.SetTextureScale("_BumpMap", scale);
            material.SetTextureScale("_MaskMap", scale);
            EditorUtility.SetDirty(material);
            return material;
        }

        private static void UpdateVillageMeshData()
        {
            RepairMesh(GroundMeshPath);
            RepairMesh(PathsMeshPath);
        }

        private static void RepairMesh(string path)
        {
            var mesh = AssetDatabase.LoadAssetAtPath<Mesh>(path);
            if (mesh == null)
            {
                Debug.LogWarning("No encontré la malla de aldea guardada para agregar UV PBR: " + path);
                return;
            }
            var vertices = mesh.vertices;
            var normals = mesh.normals;
            if (vertices == null || vertices.Length == 0 || normals == null || normals.Length != vertices.Length)
            {
                Debug.LogWarning("La malla no tiene normales válidas; se conservó sin modificar: " + path);
                return;
            }
            var uv = new Vector2[vertices.Length];
            var tangents = new Vector4[vertices.Length];
            for (var i = 0; i < vertices.Length; i++)
            {
                var n = normals[i];
                var p = vertices[i];
                if (Mathf.Abs(n.y) >= Mathf.Abs(n.x) && Mathf.Abs(n.y) >= Mathf.Abs(n.z))
                {
                    uv[i] = new Vector2(p.x, p.z);
                    tangents[i] = new Vector4(1f, 0f, 0f, -Mathf.Sign(n.y));
                }
                else if (Mathf.Abs(n.x) >= Mathf.Abs(n.z))
                {
                    uv[i] = new Vector2(p.z, p.y);
                    tangents[i] = new Vector4(0f, 0f, 1f, -Mathf.Sign(n.x));
                }
                else
                {
                    uv[i] = new Vector2(p.x, p.y);
                    tangents[i] = new Vector4(1f, 0f, 0f, Mathf.Sign(n.z));
                }
            }
            mesh.uv = uv;
            mesh.tangents = tangents;
            if (mesh.colors32 == null || mesh.colors32.Length != vertices.Length)
            {
                var white = new Color32[vertices.Length];
                for (var i = 0; i < white.Length; i++) white[i] = new Color32(255, 255, 255, 255);
                mesh.colors32 = white;
            }
            EditorUtility.SetDirty(mesh);
        }

        private static void ApplyVillageMaterials(Material[] materials)
        {
            var scene = OpenSceneForEdit(VillageScenePath, out var opened);
            if (!scene.IsValid()) return;
            var foundGround = false;
            var foundPaths = false;
            foreach (var root in scene.GetRootGameObjects())
            {
                foreach (var renderer in root.GetComponentsInChildren<MeshRenderer>(true))
                {
                    if (renderer.name == "Ground · continuous voxel plateau")
                    {
                        renderer.sharedMaterials = materials;
                        foundGround = true;
                        EditorUtility.SetDirty(renderer);
                    }
                    else if (renderer.name == "Paths · plaza and cobblestone spokes")
                    {
                        renderer.sharedMaterials = materials;
                        foundPaths = true;
                        EditorUtility.SetDirty(renderer);
                    }
                }
            }
            if (!foundGround || !foundPaths)
                Debug.LogWarning("No se encontraron todos los renderers de terreno/caminos en Village.unity (terreno=" + foundGround + ", caminos=" + foundPaths + ").");
            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene, VillageScenePath);
            CloseTemporaryScene(scene, opened);
        }

        private static void ApplyWorldMapMaterials(Material[] materials)
        {
            var scene = OpenSceneForEdit(WorldMapScenePath, out var opened);
            if (!scene.IsValid()) return;
            var updated = 0;
            foreach (var root in scene.GetRootGameObjects())
            foreach (var streamer in root.GetComponentsInChildren<WorldMapChunkStreamer>(true))
            {
                var serialized = new SerializedObject(streamer);
                var array = serialized.FindProperty("terrainMaterials");
                if (array == null || !array.isArray) continue;
                array.arraySize = materials.Length;
                for (var i = 0; i < materials.Length; i++) array.GetArrayElementAtIndex(i).objectReferenceValue = materials[i];
                serialized.ApplyModifiedPropertiesWithoutUndo();
                EditorUtility.SetDirty(streamer);
                updated++;
            }
            if (updated == 0) Debug.LogWarning("No encontré WorldMapChunkStreamer en WorldMap.unity; los materiales quedan generados y disponibles para asignarlos al componente.");
            else
            {
                EditorSceneManager.MarkSceneDirty(scene);
                EditorSceneManager.SaveScene(scene, WorldMapScenePath);
            }
            CloseTemporaryScene(scene, opened);
        }

        private static Scene OpenSceneForEdit(string path, out bool opened)
        {
            var scene = SceneManager.GetSceneByPath(path);
            opened = !scene.IsValid() || !scene.isLoaded;
            if (opened)
            {
                try { scene = EditorSceneManager.OpenScene(path, OpenSceneMode.Additive); }
                catch (Exception exception) { Debug.LogError("No se pudo abrir " + path + ": " + exception.Message); return default; }
            }
            return scene;
        }

        private static void CloseTemporaryScene(Scene scene, bool opened)
        {
            if (opened && scene.IsValid() && scene.isLoaded)
                EditorSceneManager.CloseScene(scene, true);
        }

        private static void EnsureFolder(string path)
        {
            if (AssetDatabase.IsValidFolder(path)) return;
            var parent = Path.GetDirectoryName(path)?.Replace('\\', '/');
            var name = Path.GetFileName(path);
            if (!string.IsNullOrEmpty(parent) && !AssetDatabase.IsValidFolder(parent)) EnsureFolder(parent);
            if (!string.IsNullOrEmpty(parent)) AssetDatabase.CreateFolder(parent, name);
        }

        private static Color Hex(string value)
        {
            ColorUtility.TryParseHtmlString("#" + value, out var result);
            return result;
        }
    }
}
#endif
