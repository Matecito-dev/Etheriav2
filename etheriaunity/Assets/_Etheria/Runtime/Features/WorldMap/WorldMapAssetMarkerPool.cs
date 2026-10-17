using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>
    /// Reuses a bounded number of imported 3D models for close World Map markers.
    /// Distant entities stay in the batched proxy mesh owned by WorldMapEntityRenderer.
    /// </summary>
    internal sealed class WorldMapAssetMarkerPool
    {
        private readonly Transform _parent;
        private readonly int _poolLimit;
        private readonly Dictionary<string, Marker> _active = new Dictionary<string, Marker>();
        private readonly Dictionary<int, Stack<GameObject>> _pooled = new Dictionary<int, Stack<GameObject>>();
        private readonly HashSet<string> _used = new HashSet<string>();
        private readonly Dictionary<int, ModelBounds> _bounds = new Dictionary<int, ModelBounds>();
        private int _pooledCount;

        public int ActiveCount => _active.Count;

        public WorldMapAssetMarkerPool(Transform parent, int poolLimit = 192)
        {
            _parent = parent;
            _poolLimit = Mathf.Max(0, poolLimit);
        }

        public void BeginFrame() => _used.Clear();

        public bool Set(string key, GameObject prefab, Vector3 position, Quaternion rotation, float targetHeight,
            string animationClip = null, float animationPhase = 0f)
        {
            if (string.IsNullOrWhiteSpace(key) || prefab == null || targetHeight <= 0f || _parent == null)
                return false;

            var prefabId = prefab.GetInstanceID();
            if (!_bounds.TryGetValue(prefabId, out var modelBounds))
            {
                modelBounds = MeasureBounds(prefab);
                _bounds[prefabId] = modelBounds;
            }
            if (modelBounds.Size.y <= 0.0001f) return false;

            if (_active.TryGetValue(key, out var existing) && existing.PrefabId != prefabId)
            {
                Release(key, existing);
                existing = null;
            }
            if (existing == null)
            {
                var instance = Take(prefabId, prefab);
                existing = new Marker(prefabId, instance);
                _active[key] = existing;
            }

            var scale = targetHeight / modelBounds.Size.y;
            var transform = existing.Instance.transform;
            transform.SetParent(_parent, false);
            transform.localScale = Vector3.one * scale;
            transform.rotation = rotation;
            transform.position = position - rotation * (Vector3.up * (modelBounds.Min.y * scale));
            existing.Instance.SetActive(true);
            ApplyAnimation(existing, animationClip, animationPhase);
            _used.Add(key);
            return true;
        }

        public bool Move(string key, Vector3 position, Quaternion rotation, float targetHeight)
        {
            if (!_active.TryGetValue(key, out var marker) || marker.Instance == null ||
                !_bounds.TryGetValue(marker.PrefabId, out var modelBounds) || modelBounds.Size.y <= 0.0001f)
                return false;
            var scale = targetHeight / modelBounds.Size.y;
            var transform = marker.Instance.transform;
            transform.rotation = rotation;
            transform.position = position - rotation * (Vector3.up * (modelBounds.Min.y * scale));
            return true;
        }

        public void EndFrame()
        {
            var stale = new List<string>();
            foreach (var key in _active.Keys)
                if (!_used.Contains(key)) stale.Add(key);
            foreach (var key in stale)
                if (_active.TryGetValue(key, out var marker)) Release(key, marker);
        }

        public void Clear()
        {
            foreach (var marker in _active.Values)
                if (marker.Instance != null) UnityEngine.Object.Destroy(marker.Instance);
            foreach (var stack in _pooled.Values)
                while (stack.Count > 0)
                {
                    var instance = stack.Pop();
                    if (instance != null) UnityEngine.Object.Destroy(instance);
                }
            _active.Clear();
            _pooled.Clear();
            _used.Clear();
            _bounds.Clear();
            _pooledCount = 0;
        }

        private GameObject Take(int prefabId, GameObject prefab)
        {
            if (_pooled.TryGetValue(prefabId, out var stack) && stack.Count > 0)
            {
                _pooledCount--;
                return stack.Pop();
            }
            var instance = UnityEngine.Object.Instantiate(prefab, _parent);
            instance.name = prefab.name + " · World Map";
            foreach (var renderer in instance.GetComponentsInChildren<Renderer>(true))
            {
                renderer.shadowCastingMode = ShadowCastingMode.Off;
                renderer.receiveShadows = false;
            }
            return instance;
        }

        private static void ApplyAnimation(Marker marker, string clipName, float phase)
        {
            var animation = marker.Animation;
            if (animation == null) return;
            if (string.IsNullOrWhiteSpace(clipName))
            {
                if (!string.IsNullOrEmpty(marker.ActiveClip)) animation.Stop();
                marker.ActiveClip = null;
                return;
            }

            var state = animation[clipName];
            if (state == null) return;
            state.wrapMode = WrapMode.Loop;
            if (marker.ActiveClip == clipName && animation.IsPlaying(clipName)) return;

            animation.Stop();
            state.time = state.length > 0f ? state.length * Mathf.Repeat(phase, 1f) : 0f;
            animation.Play(clipName);
            marker.ActiveClip = clipName;
        }

        private void Release(string key, Marker marker)
        {
            _active.Remove(key);
            if (marker.Instance == null) return;
            marker.Instance.SetActive(false);
            if (_pooledCount >= _poolLimit)
            {
                UnityEngine.Object.Destroy(marker.Instance);
                return;
            }
            if (!_pooled.TryGetValue(marker.PrefabId, out var stack))
            {
                stack = new Stack<GameObject>();
                _pooled.Add(marker.PrefabId, stack);
            }
            stack.Push(marker.Instance);
            _pooledCount++;
        }

        private static ModelBounds MeasureBounds(GameObject prefab)
        {
            var root = prefab.transform;
            var bounds = new Bounds();
            var found = false;
            foreach (var filter in prefab.GetComponentsInChildren<MeshFilter>(true))
            {
                if (filter.sharedMesh == null) continue;
                EncapsulateTransformedBounds(ref bounds, ref found,
                    root.worldToLocalMatrix * filter.transform.localToWorldMatrix, filter.sharedMesh.bounds);
            }
            foreach (var skin in prefab.GetComponentsInChildren<SkinnedMeshRenderer>(true))
            {
                if (skin.sharedMesh == null) continue;
                EncapsulateTransformedBounds(ref bounds, ref found,
                    root.worldToLocalMatrix * skin.transform.localToWorldMatrix, skin.sharedMesh.bounds);
            }
            return found ? new ModelBounds(bounds.min, bounds.size) : new ModelBounds(Vector3.zero, Vector3.zero);
        }

        private static void EncapsulateTransformedBounds(ref Bounds total, ref bool found, Matrix4x4 matrix, Bounds bounds)
        {
            var min = bounds.min;
            var max = bounds.max;
            for (var x = 0; x < 2; x++)
            for (var y = 0; y < 2; y++)
            for (var z = 0; z < 2; z++)
            {
                var point = new Vector3(x == 0 ? min.x : max.x, y == 0 ? min.y : max.y,
                    z == 0 ? min.z : max.z);
                point = matrix.MultiplyPoint3x4(point);
                if (!found)
                {
                    total = new Bounds(point, Vector3.zero);
                    found = true;
                }
                else total.Encapsulate(point);
            }
        }

        private sealed class Marker
        {
            public readonly int PrefabId;
            public readonly GameObject Instance;
            public readonly Animation Animation;
            public string ActiveClip;
            public Marker(int prefabId, GameObject instance)
            {
                PrefabId = prefabId;
                Instance = instance;
                Animation = instance.GetComponentInChildren<Animation>(true);
            }
        }

        private readonly struct ModelBounds
        {
            public readonly Vector3 Min;
            public readonly Vector3 Size;
            public ModelBounds(Vector3 min, Vector3 size) { Min = min; Size = size; }
        }
    }
}
