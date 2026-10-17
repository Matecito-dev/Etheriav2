#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using Etheria.Runtime.Features.Village;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;

namespace Etheria.EditorTools
{
    /// <summary>
    /// One-time scene baker for the village. It writes ordinary mesh/material assets and
    /// editable scene objects; no terrain is generated at runtime.
    /// </summary>
    public static class VillageVoxelTerrainBaker
    {
        private const string ScenePath = "Assets/_Etheria/Scenes/Village.unity";
        private const string AssetFolder = "Assets/_Etheria/Art/Terrain/VillageVoxel";
        private const float Cell = 0.35f;
        private const int CellsX = 124;
        private const int CellsZ = 80;
        private const float HalfX = CellsX * Cell * 0.5f;
        private const float HalfZ = CellsZ * Cell * 0.5f;
        private static readonly string TerrainRootName = "Terreno voxel · Aldea";
        internal static Vector3[][] RoadSeedPoints => new[]
        {
            new[] { new Vector3(-2.4f,.025f,-1.7f), new Vector3(-4.0f,.025f,-3.2f), new Vector3(-4.5f,.025f,-4.6f), new Vector3(-4.5f,.025f,-5.0f) },
            new[] { new Vector3(-2.5f,.025f,.1f), new Vector3(-4.3f,.025f,.25f), new Vector3(-5.7f,.025f,.15f) },
            new[] { new Vector3(-1.7f,.025f,-2.4f), new Vector3(-4.0f,.025f,-3.7f), new Vector3(-7.0f,.025f,-5.2f), new Vector3(-9.2f,.025f,-5.7f) },
            new[] { new Vector3(.1f,.025f,-2.6f), new Vector3(.5f,.025f,-3.8f), new Vector3(1.4f,.025f,-5.0f) },
            new[] { new Vector3(2.4f,.025f,.0f), new Vector3(4.3f,.025f,.1f), new Vector3(6.0f,.025f,.0f) },
            new[] { new Vector3(2.0f,.025f,1.8f), new Vector3(3.0f,.025f,3.4f), new Vector3(3.8f,.025f,4.7f) },
            new[] { new Vector3(-1.8f,.025f,2.0f), new Vector3(-2.7f,.025f,3.5f), new Vector3(-3.5f,.025f,4.6f) },
            new[] { new Vector3(-2.2f,.025f,1.4f), new Vector3(-4.7f,.025f,3.0f), new Vector3(-7.5f,.025f,5.1f), new Vector3(-9.4f,.025f,5.6f) },
        };

        private sealed class MeshBuilder
        {
            private readonly List<Vector3> _vertices = new List<Vector3>();
            private readonly List<Vector2> _uvs = new List<Vector2>();
            private readonly List<Vector4> _tangents = new List<Vector4>();
            private readonly List<int>[] _triangles;

            public MeshBuilder(int submeshes) { _triangles = new List<int>[submeshes]; for (var i = 0; i < submeshes; i++) _triangles[i] = new List<int>(); }

            public void Quad(Vector3 a, Vector3 b, Vector3 c, Vector3 d, int material, Vector3 normal)
            {
                var start = _vertices.Count;
                AddVertex(a, normal); AddVertex(b, normal); AddVertex(c, normal); AddVertex(d, normal);
                var triangles = _triangles[Mathf.Clamp(material, 0, _triangles.Length - 1)];
                if (Vector3.Dot(Vector3.Cross(b - a, c - a), normal) >= 0f)
                {
                    triangles.Add(start); triangles.Add(start + 1); triangles.Add(start + 2);
                    triangles.Add(start); triangles.Add(start + 2); triangles.Add(start + 3);
                }
                else
                {
                    triangles.Add(start); triangles.Add(start + 2); triangles.Add(start + 1);
                    triangles.Add(start); triangles.Add(start + 3); triangles.Add(start + 2);
                }
            }

            private void AddVertex(Vector3 position, Vector3 normal)
            {
                _vertices.Add(position);
                if (Mathf.Abs(normal.y) >= Mathf.Abs(normal.x) && Mathf.Abs(normal.y) >= Mathf.Abs(normal.z))
                {
                    _uvs.Add(new Vector2(position.x, position.z));
                    _tangents.Add(new Vector4(1f, 0f, 0f, -Mathf.Sign(normal.y)));
                }
                else if (Mathf.Abs(normal.x) >= Mathf.Abs(normal.z))
                {
                    _uvs.Add(new Vector2(position.z, position.y));
                    _tangents.Add(new Vector4(0f, 0f, 1f, -Mathf.Sign(normal.x)));
                }
                else
                {
                    _uvs.Add(new Vector2(position.x, position.y));
                    _tangents.Add(new Vector4(1f, 0f, 0f, Mathf.Sign(normal.z)));
                }
            }

            public void Box(Vector3 center, Vector3 size, int material)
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
                Quad(p001, p101, p111, p011, material, Vector3.forward);
                Quad(p100, p000, p010, p110, material, Vector3.back);
                Quad(p000, p001, p011, p010, material, Vector3.left);
                Quad(p101, p100, p110, p111, material, Vector3.right);
                Quad(p010, p011, p111, p110, material, Vector3.up);
                Quad(p000, p100, p101, p001, material, Vector3.down);
            }

            public Mesh Build(string meshName)
            {
                var mesh = new Mesh { name = meshName, indexFormat = _vertices.Count > 65535 ? IndexFormat.UInt32 : IndexFormat.UInt16 };
                mesh.SetVertices(_vertices);
                mesh.SetUVs(0, _uvs);
                mesh.SetTangents(_tangents);
                mesh.subMeshCount = _triangles.Length;
                for (var i = 0; i < _triangles.Length; i++) mesh.SetTriangles(_triangles[i], i, false);
                mesh.RecalculateNormals();
                mesh.RecalculateBounds();
                return mesh;
            }
        }

        [MenuItem("Etheria/Village/Bake editable voxel terrain", priority = 18)]
        public static void Bake()
        {
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return;
            var scene = SceneManager.GetSceneByPath(ScenePath);
            if (!scene.IsValid() || !scene.isLoaded) scene = EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single);
            var sceneRoot = FindVillageRoot(scene);
            if (sceneRoot == null) { Debug.LogError("No encontré la raíz editable de Village.unity."); return; }

            EnsureFolders();
            RemoveOldTerrain(sceneRoot.transform);
            var materials = CreateMaterials();
            var root = new GameObject(TerrainRootName);
            root.transform.SetParent(sceneRoot.transform, false);
            root.transform.SetAsFirstSibling();
            CreateGround(root.transform, materials);
            CreatePaths(root.transform, materials);
            CreateDecorations(root.transform, materials);
            UpdateCamera(sceneRoot);
            EditorSceneManager.MarkSceneDirty(scene);
            AssetDatabase.SaveAssets();
            EditorSceneManager.SaveScene(scene, ScenePath);
            AssetDatabase.Refresh();
            Debug.Log("Aldea voxel horneada como mallas y objetos editables en Village.unity; se quitaron los hexágonos y la cámara queda limitada al terreno.");
        }

        private static GameObject FindVillageRoot(Scene scene)
        {
            foreach (var item in scene.GetRootGameObjects())
                if (item.name.IndexOf("Etheria Village", StringComparison.OrdinalIgnoreCase) >= 0) return item;
            return scene.GetRootGameObjects().Length > 0 ? scene.GetRootGameObjects()[0] : null;
        }

        private static void RemoveOldTerrain(Transform parent)
        {
            var remove = new List<GameObject>();
            foreach (Transform child in parent)
                if (child.name == TerrainRootName || child.name.IndexOf("KayKit Hex", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    child.name.IndexOf("Hexagonal", StringComparison.OrdinalIgnoreCase) >= 0)
                    remove.Add(child.gameObject);
            foreach (var item in remove) UnityEngine.Object.DestroyImmediate(item);
        }

        private static void EnsureFolders()
        {
            EnsureFolder("Assets/_Etheria/Art/Terrain");
            EnsureFolder(AssetFolder);
        }

        private static void EnsureFolder(string path)
        {
            if (AssetDatabase.IsValidFolder(path)) return;
            var parent = System.IO.Path.GetDirectoryName(path)?.Replace('\\', '/');
            var name = System.IO.Path.GetFileName(path);
            if (!string.IsNullOrEmpty(parent) && !AssetDatabase.IsValidFolder(parent)) EnsureFolder(parent);
            AssetDatabase.CreateFolder(parent, name);
        }

        private static Material[] CreateMaterials()
        {
            var pbr = EtheriaPbrMaterialLibraryBaker.LoadVillageTerrainMaterials();
            if (pbr != null && pbr.Length >= 10)
            {
                return new[]
                {
                    pbr[0], pbr[1], pbr[2], pbr[3], pbr[4], pbr[5], pbr[6], pbr[7], pbr[8], pbr[9],
                    SaveMaterial("Wood · trunk", new Color(0.25f, 0.16f, 0.09f)),
                    SaveMaterial("Leaves · forest", new Color(0.11f, 0.27f, 0.12f)),
                    SaveMaterial("Leaves · green", new Color(0.17f, 0.37f, 0.13f)),
                    SaveMaterial("Leaves · light", new Color(0.31f, 0.46f, 0.15f)),
                    SaveMaterial("Rock · gray", new Color(0.37f, 0.39f, 0.35f)),
                    SaveMaterial("Flower · gold", new Color(0.83f, 0.62f, 0.20f)),
                };
            }

            return new[]
            {
                SaveMaterial("Grass · deep", new Color(0.27f, 0.42f, 0.20f)),
                SaveMaterial("Grass · meadow", new Color(0.29f, 0.44f, 0.21f)),
                SaveMaterial("Grass · sunlit", new Color(0.31f, 0.46f, 0.22f)),
                SaveMaterial("Grass · moss", new Color(0.26f, 0.40f, 0.19f)),
                SaveMaterial("Soil · warm earth", new Color(0.30f, 0.20f, 0.12f)),
                SaveMaterial("Stone · slate", new Color(0.28f, 0.31f, 0.29f)),
                SaveMaterial("Stone · edge", new Color(0.38f, 0.36f, 0.29f)),
                SaveMaterial("Path · earth", new Color(0.40f, 0.30f, 0.19f)),
                SaveMaterial("Path · cobble", new Color(0.52f, 0.47f, 0.37f)),
                SaveMaterial("Path · light stone", new Color(0.61f, 0.55f, 0.43f)),
                SaveMaterial("Wood · trunk", new Color(0.25f, 0.16f, 0.09f)),
                SaveMaterial("Leaves · forest", new Color(0.11f, 0.27f, 0.12f)),
                SaveMaterial("Leaves · green", new Color(0.17f, 0.37f, 0.13f)),
                SaveMaterial("Leaves · light", new Color(0.31f, 0.46f, 0.15f)),
                SaveMaterial("Rock · gray", new Color(0.37f, 0.39f, 0.35f)),
                SaveMaterial("Flower · gold", new Color(0.83f, 0.62f, 0.20f)),
            };
        }

        private static Material SaveMaterial(string name, Color color)
        {
            var path = AssetFolder + "/" + SafeName(name) + ".mat";
            var material = AssetDatabase.LoadAssetAtPath<Material>(path);
            if (material == null)
            {
                var shader = Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard");
                material = new Material(shader) { name = name };
                AssetDatabase.CreateAsset(material, path);
            }
            material.color = color;
            if (material.HasProperty("_Smoothness")) material.SetFloat("_Smoothness", 0.08f);
            if (material.HasProperty("_Metallic")) material.SetFloat("_Metallic", 0f);
            EditorUtility.SetDirty(material);
            return material;
        }

        private static void CreateGround(Transform parent, Material[] materials)
        {
            var builder = new MeshBuilder(10);
            var startX = -HalfX;
            var startZ = -HalfZ;
            for (var x = 0; x < CellsX; x++)
            for (var z = 0; z < CellsZ; z++)
            {
                var x0 = startX + x * Cell;
                var x1 = x0 + Cell;
                var z0 = startZ + z * Cell;
                var z1 = z0 + Cell;
                var noise = Hash(x, z);
                var material = noise < 0.13f ? 0 : noise < 0.22f ? 2 : noise < 0.31f ? 3 : 1;
                builder.Quad(new Vector3(x0, 0f, z0), new Vector3(x1, 0f, z0),
                    new Vector3(x1, 0f, z1), new Vector3(x0, 0f, z1), material, Vector3.up);
            }

            // Chunky, layered perimeter: the plateau is still one continuous playable area.
            for (var layer = 0; layer < 3; layer++)
            {
                var y = -0.38f - layer * 0.75f;
                var height = 0.76f;
                for (var i = 0; i < CellsX; i++)
                {
                    var x = -HalfX + (i + 0.5f) * Cell;
                    var variation = Hash(i + 51, layer + 3);
                    var zWidth = 0.55f + variation * 0.25f;
                    var mat = layer == 0 ? (variation > 0.52f ? 4 : 6) : (variation > 0.4f ? 5 : 6);
                    builder.Box(new Vector3(x, y, -HalfZ - zWidth * 0.22f), new Vector3(Cell + 0.04f, height, zWidth), mat);
                    builder.Box(new Vector3(x, y, HalfZ + zWidth * 0.22f), new Vector3(Cell + 0.04f, height, zWidth), mat);
                }
                for (var i = 0; i < CellsZ; i++)
                {
                    var z = -HalfZ + (i + 0.5f) * Cell;
                    var variation = Hash(i + 19, layer + 8);
                    var xWidth = 0.55f + variation * 0.25f;
                    var mat = layer == 0 ? (variation > 0.52f ? 4 : 6) : (variation > 0.4f ? 5 : 6);
                    builder.Box(new Vector3(-HalfX - xWidth * 0.22f, y, z), new Vector3(xWidth, height, Cell + 0.04f), mat);
                    builder.Box(new Vector3(HalfX + xWidth * 0.22f, y, z), new Vector3(xWidth, height, Cell + 0.04f), mat);
                }
            }

            var mesh = SaveMesh("VillageVoxelGround", builder.Build("Village voxel · grass and stepped earth"));
            var ground = new GameObject("Ground · continuous voxel plateau");
            ground.transform.SetParent(parent, false);
            ground.AddComponent<MeshFilter>().sharedMesh = mesh;
            ground.AddComponent<MeshRenderer>().sharedMaterials = new[] { materials[0], materials[1], materials[2], materials[3], materials[4], materials[5], materials[6], materials[7], materials[8], materials[9] };
            ground.AddComponent<MeshCollider>().sharedMesh = mesh;
            ground.isStatic = true;
        }

        private static void CreatePaths(Transform parent, Material[] materials)
        {
            var builder = new MeshBuilder(10);
            // Broad central square and organic spokes to the authored building districts.
            builder.Quad(new Vector3(-2.9f,.025f,-2.9f), new Vector3(2.9f,.025f,-2.9f),
                new Vector3(2.9f,.025f,2.9f), new Vector3(-2.9f,.025f,2.9f), 7, Vector3.up);
            for (var x = -5; x <= 5; x++)
            for (var z = -5; z <= 5; z++)
            {
                var jitterX = (Hash(x + 13, z + 19) - .5f) * .06f;
                var jitterZ = (Hash(x + 29, z + 7) - .5f) * .06f;
                var cx = x * .52f + jitterX; var cz = z * .52f + jitterZ;
                var halfW = .21f + Hash(x + 3, z + 31) * .025f;
                var halfL = .20f + Hash(x + 41, z + 2) * .025f;
                builder.Quad(new Vector3(cx-halfW,.075f,cz-halfL), new Vector3(cx+halfW,.075f,cz-halfL),
                    new Vector3(cx+halfW,.075f,cz+halfL), new Vector3(cx-halfW,.075f,cz+halfL),
                    Hash(x, z + 51) > .82f ? 9 : 8, Vector3.up);
            }
            var roads = RoadSeedPoints;
            foreach (var road in roads) AddRibbon(builder, road, 1.15f, 7);

            // Broken stone pavers laid over packed earth, baked into the same mesh.
            foreach (var road in roads)
            {
                for (var segment = 0; segment < road.Length - 1; segment++)
                {
                    var a = road[segment]; var b = road[segment + 1];
                    var delta = b - a; delta.y = 0f;
                    var length = delta.magnitude;
                    if (length < .05f) continue;
                    var forward = delta / length;
                    var side = new Vector3(-forward.z, 0f, forward.x);
                    var count = Mathf.CeilToInt(length / .48f);
                    for (var step = 0; step < count; step++)
                    for (var lane = -1; lane <= 1; lane++)
                    {
                        var t = (step + .5f) / count;
                        var jitter = (Hash(segment * 13 + step, lane + 9) - .5f) * .12f;
                        var center = Vector3.Lerp(a, b, t) + side * (lane * .31f + jitter);
                        var halfL = .17f + Hash(step + 7, segment + lane + 20) * .04f;
                        var halfW = .115f + Hash(segment + 4, step + lane + 13) * .035f;
                        var p0 = center - forward * halfL - side * halfW;
                        var p1 = center + forward * halfL - side * halfW;
                        var p2 = center + forward * halfL + side * halfW;
                        var p3 = center - forward * halfL + side * halfW;
                        p0.y = p1.y = p2.y = p3.y = .075f;
                        builder.Quad(p0, p1, p2, p3, Hash(step, lane + segment + 30) > .74f ? 9 : 8, Vector3.up);
                    }
                }
            }

            var mesh = SaveMesh("VillageVoxelPaths", builder.Build("Village voxel · plaza and cobbled lanes"));
            var paths = new GameObject("Paths · plaza and cobblestone spokes");
            paths.transform.SetParent(parent, false);
            paths.AddComponent<MeshFilter>().sharedMesh = mesh;
            paths.AddComponent<MeshRenderer>().sharedMaterials = new[] { materials[0], materials[1], materials[2], materials[3], materials[4], materials[5], materials[6], materials[7], materials[8], materials[9] };
            paths.isStatic = true;
        }

        private static void AddRibbon(MeshBuilder builder, Vector3[] points, float width, int material)
        {
            for (var i = 0; i < points.Length - 1; i++)
            {
                var direction = points[i + 1] - points[i]; direction.y = 0f;
                if (direction.sqrMagnitude < .001f) continue;
                direction.Normalize();
                var side = new Vector3(-direction.z, 0f, direction.x) * (width * .5f);
                var a = points[i] - side; var b = points[i] + side;
                var c = points[i + 1] + side; var d = points[i + 1] - side;
                builder.Quad(a, b, c, d, material, Vector3.up);
            }
        }

        private static void CreateDecorations(Transform parent, Material[] materials)
        {
            var treeMeshes = new[] { CreateTreeMesh(materials), CreateTreeMesh(materials, true) };
            var rockMesh = CreateRockMesh();
            var flowerMesh = CreateFlowerMesh();
            var treePositions = new[]
            {
                new Vector3(-18.2f,0,-10.8f), new Vector3(-14.9f,0,-11.2f), new Vector3(-10.6f,0,-11.4f), new Vector3(-5.4f,0,-11.7f), new Vector3(.4f,0,-11.5f), new Vector3(6.4f,0,-11.6f), new Vector3(12.2f,0,-10.9f), new Vector3(17.8f,0,-10.5f),
                new Vector3(-18.7f,0,10.2f), new Vector3(-15.0f,0,11.0f), new Vector3(-10.3f,0,11.1f), new Vector3(-5.7f,0,11.6f), new Vector3(1.7f,0,11.5f), new Vector3(7.6f,0,11.4f), new Vector3(13.0f,0,10.9f), new Vector3(18.1f,0,9.7f),
                new Vector3(-19.0f,0,-4.2f), new Vector3(-18.8f,0,4.6f), new Vector3(19.0f,0,-4.5f), new Vector3(18.8f,0,3.7f),
            };
            for (var i = 0; i < treePositions.Length; i++)
            {
                var tree = CreateMeshObject("Voxel tree " + (i + 1).ToString("00"), treeMeshes[i % treeMeshes.Length], new[] { materials[10], materials[11], materials[12], materials[13] }, parent, treePositions[i]);
                var scale = .72f + Hash(i, 44) * .45f;
                tree.transform.localScale = new Vector3(scale, scale, scale);
                tree.transform.localRotation = Quaternion.Euler(0f, Hash(i + 2, 21) * 360f, 0f);
            }

            var rockPositions = new[]
            {
                new Vector3(-19f,0,-8f), new Vector3(-16f,0,-7.5f), new Vector3(-18.8f,0,7.5f), new Vector3(-13.2f,0,9.5f),
                new Vector3(19f,0,-8.2f), new Vector3(16.4f,0,-8.8f), new Vector3(19f,0,7.1f), new Vector3(14.8f,0,9.5f),
                new Vector3(-7f,0,-11.4f), new Vector3(9.6f,0,11.3f), new Vector3(-18f,0,.2f), new Vector3(18f,0,.3f),
            };
            foreach (var position in rockPositions)
            {
                var rock = CreateMeshObject("Voxel rock cluster", rockMesh, new[] { materials[14], materials[5], materials[6] }, parent, position);
                var scale = .7f + Hash(Mathf.RoundToInt(position.x * 10), Mathf.RoundToInt(position.z * 10)) * .55f;
                rock.transform.localScale = Vector3.one * scale;
                rock.transform.localRotation = Quaternion.Euler(0, Hash(Mathf.RoundToInt(position.z * 8), 37) * 360, 0);
            }

            for (var i = 0; i < 22; i++)
            {
                var x = -17.0f + (i * 7.37f % 34f);
                var z = (i % 2 == 0 ? -1f : 1f) * (7.2f + Hash(i + 5, 99) * 3.0f);
                if (NearBuilding(x, z, 4.5f)) continue;
                var flower = CreateMeshObject("Voxel meadow flowers", flowerMesh, new[] { materials[10], materials[15], materials[12] }, parent, new Vector3(x, .02f, z));
                flower.transform.localScale = Vector3.one * (.75f + Hash(i, 69) * .6f);
                flower.transform.localRotation = Quaternion.Euler(0, Hash(i + 11, 31) * 360f, 0);
            }
        }

        private static Mesh CreateTreeMesh(Material[] materials, bool broad = false)
        {
            var mesh = new MeshBuilder(4);
            mesh.Box(new Vector3(0, .85f, 0), new Vector3(.42f, 1.7f, .42f), 0);
            mesh.Box(new Vector3(-.12f, 1.45f, 0), new Vector3(.8f, .45f, .5f), 0);
            var s = broad ? 1.25f : 1f;
            mesh.Box(new Vector3(0, 2.05f, 0), new Vector3(1.65f * s, .8f, 1.55f * s), 1);
            mesh.Box(new Vector3(-.42f, 2.55f, .08f), new Vector3(1.15f * s, .7f, 1.25f * s), 2);
            mesh.Box(new Vector3(.43f, 2.48f, -.14f), new Vector3(1.0f * s, .72f, 1.05f * s), 3);
            mesh.Box(new Vector3(0, 3.0f, 0), new Vector3(.8f * s, .72f, .85f * s), 2);
            return SaveMesh(broad ? "VoxelTreeBroad" : "VoxelTree", mesh.Build(broad ? "Voxel tree · broad canopy" : "Voxel tree · layered canopy"));
        }

        private static Mesh CreateRockMesh()
        {
            var mesh = new MeshBuilder(3);
            mesh.Box(new Vector3(0, .36f, 0), new Vector3(1.1f, .65f, .95f), 0);
            mesh.Box(new Vector3(-.45f, .28f, .28f), new Vector3(.55f, .48f, .5f), 1);
            mesh.Box(new Vector3(.42f, .25f, -.25f), new Vector3(.62f, .4f, .58f), 2);
            mesh.Box(new Vector3(.1f, .76f, -.1f), new Vector3(.55f, .42f, .56f), 1);
            return SaveMesh("VoxelRockCluster", mesh.Build("Voxel rocks · clustered boulders"));
        }

        private static Mesh CreateFlowerMesh()
        {
            var mesh = new MeshBuilder(3);
            mesh.Box(new Vector3(0, .2f, 0), new Vector3(.06f, .4f, .06f), 0);
            mesh.Box(new Vector3(.09f, .38f, 0), new Vector3(.19f, .12f, .19f), 1);
            mesh.Box(new Vector3(-.12f, .34f, .08f), new Vector3(.12f, .1f, .13f), 2);
            mesh.Box(new Vector3(.03f, .3f, -.11f), new Vector3(.13f, .1f, .12f), 2);
            return SaveMesh("VoxelFlowers", mesh.Build("Voxel meadow · tiny flower cluster"));
        }

        private static GameObject CreateMeshObject(string name, Mesh mesh, Material[] materials, Transform parent, Vector3 position)
        {
            var item = new GameObject(name);
            item.transform.SetParent(parent, false);
            item.transform.localPosition = position;
            item.AddComponent<MeshFilter>().sharedMesh = mesh;
            item.AddComponent<MeshRenderer>().sharedMaterials = materials;
            item.isStatic = true;
            return item;
        }

        private static Mesh SaveMesh(string fileName, Mesh mesh)
        {
            var path = AssetFolder + "/" + fileName + ".asset";
            var existing = AssetDatabase.LoadAssetAtPath<Mesh>(path);
            if (existing != null) AssetDatabase.DeleteAsset(path);
            AssetDatabase.CreateAsset(mesh, path);
            return mesh;
        }

        private static void UpdateCamera(GameObject sceneRoot)
        {
            var presenter = sceneRoot.GetComponentInChildren<VillageRuntimePresenter>(true);
            var controller = sceneRoot.GetComponentInChildren<VillageCameraController>(true);
            var camera = controller != null ? controller.GetComponentInChildren<Camera>(true) : null;
            if (controller != null && camera != null)
            {
                controller.Configure(camera, presenter, new Vector2(HalfX, HalfZ), 5f, 32f);
                // Preview assets do not always expose their final runtime bounds in Edit Mode. Save a portrait-friendly
                // overview; runtime recalculates the terrain limit for the device's real aspect ratio before interaction.
                camera.orthographicSize = 16f;
                var serializedController = new SerializedObject(controller);
                var zoomLimit = serializedController.FindProperty("maximumZoom");
                if (zoomLimit != null) zoomLimit.floatValue = 32f;
                serializedController.ApplyModifiedPropertiesWithoutUndo();
                EditorUtility.SetDirty(camera);
                EditorUtility.SetDirty(controller);
            }
        }

        private static bool NearBuilding(float x, float z, float distance)
        {
            var points = new[] { new Vector2(0,0), new Vector2(-7.692f,0), new Vector2(-4.196f,6.1f), new Vector2(9.79f,-6.1f), new Vector2(-5.245f,-6.1f), new Vector2(9.79f,6.1f), new Vector2(7.692f,0), new Vector2(1.748f,-6.1f), new Vector2(11.888f,.421f), new Vector2(-11.189f,6.1f), new Vector2(4.196f,6.1f), new Vector2(-11.189f,-6.1f) };
            var p = new Vector2(x, z);
            foreach (var point in points) if (Vector2.Distance(point, p) < distance) return true;
            return false;
        }

        private static float Hash(int x, int y)
        {
            unchecked
            {
                var h = x * 374761393 + y * 668265263;
                h = (h ^ (h >> 13)) * 1274126177;
                h ^= h >> 16;
                return (h & 0x00ffffff) / 16777215f;
            }
        }

        private static string SafeName(string value)
        {
            foreach (var c in System.IO.Path.GetInvalidFileNameChars()) value = value.Replace(c, '_');
            return value.Replace(' ', '_').Replace('·', '-');
        }
    }
}
#endif
