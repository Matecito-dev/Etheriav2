using Etheria.Runtime.Models;
using UnityEngine;
using UnityEngine.AI;

namespace Etheria.Runtime.Features.Village
{
    /// <summary>
    /// Scene-authored building anchor. Its transform is the editable composition;
    /// binding a server snapshot only selects the race/tier model and state.
    /// </summary>
    [DisallowMultipleComponent]
    public sealed class VillageBuildingSlot : MonoBehaviour
    {
        [SerializeField] private string buildingType;
        [SerializeField] private string displayName;
        [SerializeField] private Transform modelRoot;
        [SerializeField] private BoxCollider selectionCollider;
        [SerializeField] private VillageBuildingNameplate nameplate;
        [SerializeField] private Transform entrancePoint;
        [SerializeField] private Transform workPoint;
        [SerializeField] private NavMeshObstacle navigationObstacle;
        [SerializeField, Min(0.1f)] private float colliderWidth = 3.2f;
        [SerializeField, Min(0.1f)] private float colliderHeight = 5f;
        [SerializeField, Min(0.1f)] private float colliderDepth = 3.2f;

        private GameObject _activeModel;

        public string BuildingType => buildingType;
        public string DisplayName => displayName;
        public string BuildingId { get; private set; }
        public int Level { get; private set; }
        public bool IsBound { get; private set; }
        public Transform EntrancePoint => entrancePoint;
        public Transform WorkPoint => workPoint;

        public void Configure(string type, string name, VillageBuildingCatalog catalog)
        {
            buildingType = type;
            displayName = name;
            if (modelRoot == null)
            {
                var root = new GameObject("Model");
                root.transform.SetParent(transform, false);
                modelRoot = root.transform;
            }
            if (selectionCollider == null) selectionCollider = GetComponent<BoxCollider>();
            if (selectionCollider == null) selectionCollider = gameObject.AddComponent<BoxCollider>();
            selectionCollider.size = new Vector3(colliderWidth, colliderHeight, colliderDepth);
            EnsureNavigationAnchorsAndObstacle();
            ConfigureNameplate();
        }

        public void EnsureNavigationAnchorsAndObstacle()
        {
            entrancePoint = EnsureAnchor("Entrance Point", entrancePoint,
                new Vector3(0f, 0.05f, colliderDepth * 0.5f + 0.7f));
            workPoint = EnsureAnchor("Work Point", workPoint,
                new Vector3(0f, 0.05f, colliderDepth * 0.5f + 1.05f));
            if (navigationObstacle == null) navigationObstacle = GetComponent<NavMeshObstacle>();
            if (navigationObstacle == null) navigationObstacle = gameObject.AddComponent<NavMeshObstacle>();
            navigationObstacle.shape = NavMeshObstacleShape.Box;
            navigationObstacle.center = new Vector3(0f, Mathf.Min(1.1f, colliderHeight * 0.28f), 0f);
            navigationObstacle.size = new Vector3(Mathf.Max(1.3f, colliderWidth * 0.78f),
                Mathf.Max(1.4f, colliderHeight * 0.56f), Mathf.Max(1.3f, colliderDepth * 0.78f));
            navigationObstacle.carving = true;
            navigationObstacle.carveOnlyStationary = true;
            navigationObstacle.enabled = true;
            SyncNavigationObstacleToCollider();
        }

        private void SyncNavigationObstacleToCollider()
        {
            if (navigationObstacle == null || selectionCollider == null) return;
            navigationObstacle.center = selectionCollider.center;
            navigationObstacle.size = selectionCollider.size + new Vector3(0.32f, 0.08f, 0.32f);
        }

        private Transform EnsureAnchor(string anchorName, Transform existing, Vector3 localPosition)
        {
            if (existing == null)
            {
                var anchor = transform.Find(anchorName);
                if (anchor == null)
                {
                    anchor = new GameObject(anchorName).transform;
                    anchor.SetParent(transform, false);
                    anchor.localPosition = localPosition;
                    anchor.localRotation = Quaternion.identity;
                }
                existing = anchor;
            }
            return existing;
        }

        public void ConfigureNameplate()
        {
            EnsureNameplate();
            nameplate.Configure(displayName);
            RefreshNameplatePosition();
        }

        public void Bind(BuildingSnapshotDto building, string race, VillageBuildingCatalog catalog)
        {
            if (building == null || catalog == null)
            {
                ClearBinding();
                return;
            }

            if (!catalog.TryResolve(building.type, race, building.level, out var model))
            {
                ClearBinding();
                Debug.LogWarning($"No hay modelo de aldea para {building.type}, {race}, nivel {building.level}.", this);
                return;
            }

            ClearModel();
            if (modelRoot == null) modelRoot = transform;
            _activeModel = Instantiate(model, modelRoot, false);
            _activeModel.name = $"{building.type}_{VillageBuildingCatalog.FactionForRace(race)}_visual_{Mathf.Clamp((building.level - 1) / 5 + 1, 1, 5)}";
            _activeModel.transform.localPosition = Vector3.zero;
            _activeModel.transform.localRotation = Quaternion.identity;
            _activeModel.transform.localScale = Vector3.one;

            if (nameplate != null)
            {
                nameplate.SetText($"{displayName} · Nv {building.level}");
                RefreshNameplatePosition();
            }

            BuildingId = building.id;
            Level = building.level;
            IsBound = true;
            gameObject.SetActive(true);
            FitSelectionCollider();
        }

        public void ClearBinding()
        {
            ClearModel();
            BuildingId = null;
            Level = 0;
            IsBound = false;
            gameObject.SetActive(false);
        }

        private void ClearModel()
        {
            if (modelRoot != null)
            {
                for (var index = modelRoot.childCount - 1; index >= 0; index--)
                {
                    var child = modelRoot.GetChild(index).gameObject;
                    if (Application.isPlaying) Destroy(child);
                    else DestroyImmediate(child);
                }
            }
            _activeModel = null;
        }

        private void FitSelectionCollider()
        {
            if (selectionCollider == null || _activeModel == null) return;
            var renderers = _activeModel.GetComponentsInChildren<Renderer>();
            if (renderers.Length == 0) return;

            var bounds = new Bounds(renderers[0].bounds.center, renderers[0].bounds.size);
            for (var i = 1; i < renderers.Length; i++) bounds.Encapsulate(renderers[i].bounds);
            selectionCollider.center = transform.InverseTransformPoint(bounds.center);
            var size = bounds.size;
            size.x = Mathf.Max(size.x, colliderWidth * 0.75f);
            size.y = Mathf.Max(size.y, colliderHeight * 0.75f);
            size.z = Mathf.Max(size.z, colliderDepth * 0.75f);
            selectionCollider.size = size;
            SyncNavigationObstacleToCollider();
        }

        public void EnsureNameplate()
        {
            if (nameplate != null) return;
            var nameplateObject = transform.Find("Building Nameplate");
            if (nameplateObject == null)
            {
                nameplateObject = new GameObject("Building Nameplate").transform;
                nameplateObject.SetParent(transform, false);
            }
            nameplate = nameplateObject.GetComponent<VillageBuildingNameplate>();
            if (nameplate == null) nameplate = nameplateObject.gameObject.AddComponent<VillageBuildingNameplate>();
        }

        public void RefreshNameplatePosition()
        {
            EnsureNameplate();
            var top = colliderHeight * 0.5f;
            if (modelRoot != null)
            {
                foreach (var renderer in modelRoot.GetComponentsInChildren<Renderer>())
                {
                    var localTop = transform.InverseTransformPoint(renderer.bounds.max).y;
                    top = Mathf.Max(top, localTop);
                }
            }
            nameplate.SetHeight(top + 0.65f);
        }
    }
}
