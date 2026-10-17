#if UNITY_EDITOR
using System;
using System.IO;
using Etheria.Runtime.Features.Village;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace Etheria.EditorTools
{
    /// <summary>One-time editor migration from the baked voxel floor to editable Unity TerrainData.</summary>
    public static class VillageHeightmapTerrainMigrator
    {
        private const string ScenePath = "Assets/_Etheria/Scenes/Village.unity";
        private const string TerrainFolder = "Assets/_Etheria/Art/Terrain/VillageHeightmap";
        private const string TerrainDataPath = TerrainFolder + "/VillageTerrain.asset";
        private const int Resolution = 513;
        private const float Cell = 0.35f;
        private const float SizeX = 124f * Cell;
        private const float SizeZ = 80f * Cell;
        private const float SizeY = 6f;
        private const string OldTerrainRootName = "Terreno voxel · Aldea";
        private const string NewTerrainRootName = "Terrain · editable heightmap";
        private const string OldGroundName = "Ground · continuous voxel plateau";
        private const string LegacyPathCopyName = "Legacy baked paths · preserved as recovery copy";

        [MenuItem("Etheria/Village/Convert to editable heightmap terrain", priority = 18)]
        public static void Convert()
        {
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return;
            var scene = SceneManager.GetSceneByPath(ScenePath);
            if (!scene.IsValid() || !scene.isLoaded) scene = EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single);
            var root = FindVillageRoot(scene);
            if (root == null) { Debug.LogError("No se encontró la composición canónica de Village.unity."); return; }

            var terrainRoot = FindDirectChild(root.transform, OldTerrainRootName) ?? FindDirectChild(root.transform, NewTerrainRootName);
            if (terrainRoot == null) { Debug.LogError("No se encontró el suelo de la aldea para convertir."); return; }
            EnsureFolder("Assets/_Etheria/Art/Terrain");
            EnsureFolder(TerrainFolder);
            var terrainData = AssetDatabase.LoadAssetAtPath<TerrainData>(TerrainDataPath);
            if (terrainData == null)
            {
                terrainData = new TerrainData { name = "Village Terrain · 513" };
                AssetDatabase.CreateAsset(terrainData, TerrainDataPath);
            }
            BuildTerrainData(terrainData);

            var previousTerrain = terrainRoot.GetComponentInChildren<Terrain>(true);
            if (previousTerrain != null) UnityEngine.Object.DestroyImmediate(previousTerrain.gameObject);
            var terrainObject = new GameObject("Editable ground · TerrainData 513");
            terrainObject.transform.SetParent(terrainRoot, false);
            terrainObject.transform.localPosition = new Vector3(-SizeX * 0.5f, 0f, -SizeZ * 0.5f);
            var terrain = terrainObject.AddComponent<Terrain>();
            terrain.terrainData = terrainData;
            terrain.drawInstanced = true;
            terrain.heightmapPixelError = 5f;
            terrain.basemapDistance = 256f;
            var collider = terrainObject.AddComponent<TerrainCollider>();
            collider.terrainData = terrainData;

            var oldGround = FindDirectChild(terrainRoot, OldGroundName);
            if (oldGround != null) UnityEngine.Object.DestroyImmediate(oldGround.gameObject);
            var legacyPaths = FindDirectChild(terrainRoot, LegacyPathCopyName);
            if (legacyPaths != null) legacyPaths.gameObject.SetActive(false);
            terrainRoot.name = NewTerrainRootName;

            var camera = root.GetComponentInChildren<VillageCameraController>(true);
            var presenter = root.GetComponentInChildren<VillageRuntimePresenter>(true);
            var cameraComponent = camera != null ? camera.GetComponentInChildren<Camera>(true) : null;
            if (camera != null && cameraComponent != null)
            {
                camera.Configure(cameraComponent, presenter, new Vector2(SizeX * 0.5f, SizeZ * 0.5f), 5f, 32f);
                EditorUtility.SetDirty(camera);
                EditorUtility.SetDirty(cameraComponent);
            }

            EditorSceneManager.MarkSceneDirty(scene);
            AssetDatabase.SaveAssets();
            EditorSceneManager.SaveScene(scene, ScenePath);
            AssetDatabase.Refresh();
            Debug.Log("Village.unity usa ahora TerrainData 513 editable; edificios, splines de caminos y decoración permanecen en la escena. El suelo voxel viejo fue retirado y los caminos de recuperación quedaron ocultos.");
        }

        private static void BuildTerrainData(TerrainData data)
        {
            data.heightmapResolution = Resolution;
            data.size = new Vector3(SizeX, SizeY, SizeZ);
            data.alphamapResolution = Resolution;
            var layers = CreateLayers();
            data.terrainLayers = layers;
            var heights = new float[Resolution, Resolution];
            var alpha = new float[Resolution, Resolution, layers.Length];
            for (var y = 0; y < Resolution; y++)
            for (var x = 0; x < Resolution; x++)
            {
                var edge = Mathf.Min(Mathf.Min(x, Resolution - 1 - x), Mathf.Min(y, Resolution - 1 - y)) / (Resolution * 0.5f);
                var fade = Smooth01(Mathf.InverseLerp(0.012f, 0.12f, edge));
                var broad = ValueNoise(x * 0.009f + 17f, y * 0.009f - 31f, 227);
                var detail = ValueNoise(x * 0.033f + 121f, y * 0.033f + 73f, 8191);
                var rolling = 0.006f + (broad - 0.5f) * 0.0022f + (detail - 0.5f) * 0.0012f;
                heights[y, x] = Mathf.Clamp01(rolling * fade);

                var border = 1f - fade;
                var stone = Mathf.Clamp01((border - 0.65f) * 0.45f);
                var soil = Mathf.Clamp01(border - stone);
                var grass = Mathf.Max(0.02f, 1f - stone - soil);
                var total = grass + soil + stone;
                alpha[y, x, 0] = grass / total;
                alpha[y, x, 1] = soil / total;
                alpha[y, x, 2] = stone / total;
            }
            data.SetHeights(0, 0, heights);
            data.SetAlphamaps(0, 0, alpha);
            EditorUtility.SetDirty(data);
        }

        private static TerrainLayer[] CreateLayers()
        {
            var layers = new TerrainLayer[3];
            layers[0] = CreateLayer("Village meadow", "Assets/_Etheria/Art/Materials/PBR/SourceMaps/forrest_ground_01_diff.jpg",
                "Assets/_Etheria/Art/Materials/PBR/SourceMaps/forrest_ground_01_nor_gl.png", new Vector2(14f, 14f));
            layers[1] = CreateLayer("Village earth", "Assets/_Etheria/Art/Materials/PBR/SourceMaps/dirt_floor_diff.jpg",
                "Assets/_Etheria/Art/Materials/PBR/SourceMaps/dirt_floor_nor_gl.png", new Vector2(10f, 10f));
            layers[2] = CreateLayer("Village stone transition", "Assets/_Etheria/Art/Materials/PBR/SourceMaps/rocky_terrain_diff.jpg",
                "Assets/_Etheria/Art/Materials/PBR/SourceMaps/rocky_terrain_nor_gl.png", new Vector2(8f, 8f));
            return layers;
        }

        private static TerrainLayer CreateLayer(string name, string diffusePath, string normalPath, Vector2 tileSize)
        {
            var path = TerrainFolder + "/" + name.Replace(' ', '_') + ".terrainlayer";
            var layer = AssetDatabase.LoadAssetAtPath<TerrainLayer>(path);
            if (layer == null)
            {
                layer = new TerrainLayer { name = name };
                AssetDatabase.CreateAsset(layer, path);
            }
            layer.name = name;
            layer.diffuseTexture = AssetDatabase.LoadAssetAtPath<Texture2D>(diffusePath);
            layer.normalMapTexture = AssetDatabase.LoadAssetAtPath<Texture2D>(normalPath);
            layer.tileSize = tileSize;
            layer.tileOffset = Vector2.zero;
            EditorUtility.SetDirty(layer);
            return layer;
        }

        private static GameObject FindVillageRoot(Scene scene)
        {
            foreach (var root in scene.GetRootGameObjects())
                if (root.name.IndexOf("Etheria Village", StringComparison.OrdinalIgnoreCase) >= 0) return root;
            return scene.GetRootGameObjects().Length > 0 ? scene.GetRootGameObjects()[0] : null;
        }

        private static Transform FindDirectChild(Transform parent, string name)
        {
            if (parent == null) return null;
            foreach (Transform child in parent) if (child.name == name) return child;
            return null;
        }

        private static void EnsureFolder(string path)
        {
            if (AssetDatabase.IsValidFolder(path)) return;
            var parent = Path.GetDirectoryName(path)?.Replace('\\', '/');
            var name = Path.GetFileName(path);
            if (!string.IsNullOrEmpty(parent) && !string.IsNullOrEmpty(name)) EnsureFolder(parent);
            if (!string.IsNullOrEmpty(parent) && !AssetDatabase.IsValidFolder(path)) AssetDatabase.CreateFolder(parent, name);
        }

        private static float Smooth01(float value) => value * value * (3f - 2f * value);

        private static float ValueNoise(float x, float y, int seed)
        {
            var ix = Mathf.FloorToInt(x); var iy = Mathf.FloorToInt(y);
            var fx = x - ix; var fy = y - iy;
            fx = Smooth01(fx); fy = Smooth01(fy);
            var a = Hash(ix, iy, seed); var b = Hash(ix + 1, iy, seed);
            var c = Hash(ix, iy + 1, seed); var d = Hash(ix + 1, iy + 1, seed);
            return Mathf.Lerp(Mathf.Lerp(a, b, fx), Mathf.Lerp(c, d, fx), fy);
        }

        private static float Hash(int x, int y, int seed)
        {
            unchecked
            {
                uint value = (uint)(seed ^ x * 374761393 ^ y * 668265263);
                value = (value ^ (value >> 13)) * 1274126177u;
                value ^= value >> 16;
                return (value & 0x00ffffffu) / 16777215f;
            }
        }
    }
}
#endif
