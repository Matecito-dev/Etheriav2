using Etheria.Runtime.Features.Village;
using UnityEngine;
using UnityEngine.InputSystem;
using UnityEngine.InputSystem.EnhancedTouch;
using EnhancedTouchInput = UnityEngine.InputSystem.EnhancedTouch.Touch;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Village
{
    /// <summary>Portrait-first fixed isometric camera with bounded pan and pinch/scroll zoom.</summary>
    public sealed class VillageCameraController : MonoBehaviour
    {
        [SerializeField] private Camera viewCamera;
        [SerializeField] private VillageRuntimePresenter village;
        [SerializeField, Min(1f)] private float minimumZoom = 7f;
        [SerializeField, Min(1f)] private float maximumZoom = 32f;
        [SerializeField, Min(1f)] private float absoluteMaximumZoom = 48f;
        [SerializeField, Min(0.001f)] private float dragSensitivity = 1f;
        [SerializeField] private Vector2 mapHalfExtents = new Vector2(21.7f, 14f);
        [SerializeField] private Vector2 mapCenter = Vector2.zero;
        [SerializeField] private float terrainGroundY;
        [SerializeField, Range(0.05f, 0.3f)] private float touchDragThresholdInches = 0.1f;

        private UIDocument _hudDocument;
        private static readonly string[] HudInputBlockerClasses =
        {
            "building-panel", "game-modal-overlay"
        };
        private bool _dragging;
        private bool _pointerDown;
        private Vector2 _pointerDownPosition;
        private Vector2 _lastPointerPosition;
        private float _lastPinchDistance;
        private int _lastScreenWidth;
        private int _lastScreenHeight;

        public void Configure(Camera camera, VillageRuntimePresenter presenter, Vector2 halfExtents, float minZoom, float maxZoom)
        {
            viewCamera = camera;
            village = presenter;
            mapHalfExtents = halfExtents;
            minimumZoom = minZoom;
            maximumZoom = maxZoom;
            absoluteMaximumZoom = maxZoom;
            if (viewCamera != null) viewCamera.orthographicSize = Mathf.Min(maxZoom, 20f);
            RecalculateZoomLimit();
        }

        public void FitComposition(VillageBuildingSlot[] slots)
        {
            if (viewCamera == null || slots == null) return;
            var hasBounds = false;
            var bounds = new Bounds();
            foreach (var slot in slots)
            {
                if (slot == null || !slot.gameObject.activeInHierarchy) continue;
                foreach (var renderer in slot.GetComponentsInChildren<Renderer>())
                {
                    if (!renderer.enabled || renderer.GetComponentInParent<VillageBuildingNameplate>() != null) continue;
                    if (!hasBounds) { bounds = renderer.bounds; hasBounds = true; }
                    else bounds.Encapsulate(renderer.bounds);
                }
            }
            if (!hasBounds) return;

            var right = viewCamera.transform.right;
            var up = viewCamera.transform.up;
            var horizontalSpan = ProjectedSpan(bounds.extents, right);
            var verticalSpan = ProjectedSpan(bounds.extents, up);
            var aspect = Mathf.Max(0.35f, viewCamera.aspect);
            var fitSize = Mathf.Max(verticalSpan, horizontalSpan / aspect) * 0.57f;

            var center = bounds.center;
            var rigPosition = transform.position;
            rigPosition.x = center.x;
            rigPosition.z = center.z;
            transform.position = rigPosition;

            RecalculateZoomLimit();
            var terrainZoomLimit = maximumZoom;
            maximumZoom = terrainZoomLimit;
            viewCamera.orthographicSize = Mathf.Clamp(fitSize, minimumZoom, terrainZoomLimit);
            ClampToMap();
        }

        private static float ProjectedSpan(Vector3 halfExtents, Vector3 axis)
        {
            return 2f * (Mathf.Abs(axis.x) * halfExtents.x +
                         Mathf.Abs(axis.y) * halfExtents.y +
                         Mathf.Abs(axis.z) * halfExtents.z);
        }

        private void OnEnable()
        {
            EnhancedTouchSupport.Enable();
            _hudDocument = FindFirstObjectByType<UIDocument>();
            _lastScreenWidth = -1;
            RecalculateZoomLimit();
        }

        private void OnDisable()
        {
            EnhancedTouchSupport.Disable();
        }

        private void Update()
        {
            if (viewCamera == null) return;
            if (Screen.width != _lastScreenWidth || Screen.height != _lastScreenHeight)
                RecalculateZoomLimit();
            HandlePinch();
            HandlePointer();
            if (Mouse.current != null)
            {
                var scroll = Mouse.current.scroll.ReadValue().y;
                if (Mathf.Abs(scroll) > 0.01f && !IsPointerOverVillageHud(Mouse.current.position.ReadValue()))
                    Zoom(scroll * 0.01f);
            }
            ClampToMap();
        }

        private void HandlePointer()
        {
            if (EnhancedTouchInput.activeTouches.Count >= 2) return;
            var pointer = Pointer.current;
            if (pointer == null) return;
            var press = pointer.press;
            var position = pointer.position.ReadValue();

            if (press.wasPressedThisFrame)
            {
                _pointerDown = !IsPointerOverVillageHud(position);
                _dragging = false;
                _pointerDownPosition = position;
                _lastPointerPosition = position;
            }

            if (press.isPressed && _pointerDown)
            {
                var totalDelta = position - _pointerDownPosition;
                if (!_dragging && totalDelta.sqrMagnitude >= DragThresholdPixels(pointer) * DragThresholdPixels(pointer))
                    _dragging = true;

                if (!_dragging)
                {
                    _lastPointerPosition = position;
                    return;
                }

                var delta = position - _lastPointerPosition;
                var worldPerPixel = viewCamera.orthographicSize * 2f / Mathf.Max(1, Screen.height) * dragSensitivity;
                var right = Vector3.ProjectOnPlane(viewCamera.transform.right, Vector3.up).normalized;
                var up = Vector3.ProjectOnPlane(viewCamera.transform.up, Vector3.up).normalized;
                transform.position += -right * delta.x * worldPerPixel - up * delta.y * worldPerPixel;
                _lastPointerPosition = position;
            }

            if (press.wasReleasedThisFrame)
            {
                if (_pointerDown && !_dragging)
                {
                    var ray = viewCamera.ScreenPointToRay(_pointerDownPosition);
                    if (village == null || !village.TrySelect(ray, out _)) village?.ClearSelection();
                }
                _pointerDown = false;
                _dragging = false;
            }
        }

        private float DragThresholdPixels(Pointer pointer)
        {
            if (pointer != null && pointer.device is Mouse) return 5f;
            var dpi = Screen.dpi;
            return Mathf.Clamp(dpi > 1f ? dpi * touchDragThresholdInches : 18f, 18f, 48f);
        }

        private bool IsPointerOverVillageHud(Vector2 screenPosition)
        {
            if (_hudDocument == null) _hudDocument = FindFirstObjectByType<UIDocument>();
            if (_hudDocument == null || _hudDocument.rootVisualElement == null) return false;
            var panel = _hudDocument.rootVisualElement.panel;
            if (panel == null) return false;

            var panelPosition = RuntimePanelUtils.ScreenToPanel(panel, screenPosition);
            // Use visual bounds before relying on picking: a full-screen page may
            // be closed by its button while the camera is processing this gesture.
            // The visible page's bounds remain a hard input shield either way.
            var blockedByBounds = false;
            foreach (var className in HudInputBlockerClasses)
            {
                _hudDocument.rootVisualElement.Query<VisualElement>(className: className).ForEach(element =>
                {
                    if (!blockedByBounds && element.resolvedStyle.display != DisplayStyle.None &&
                        element.worldBound.Contains(panelPosition))
                        blockedByBounds = true;
                });
                if (blockedByBounds) return true;
            }
            var statusLabel = _hudDocument.rootVisualElement.Q<VisualElement>("status-label");
            if (statusLabel != null && statusLabel.resolvedStyle.display != DisplayStyle.None &&
                statusLabel.worldBound.Contains(panelPosition)) return true;

            for (var element = panel.Pick(panelPosition); element != null; element = element.parent)
            {
                // A close button can hide its page during the same pointer gesture.
                // Treat the control itself as a blocker as well as its page container,
                // so that the release never falls through to a building collider.
                if (element is Button || element is TextField || element is ScrollView ||
                    element is Toggle || element is DropdownField || element is Slider ||
                    element.ClassListContains("unity-base-field") ||
                    element.ClassListContains("game-topnav") ||
                    element.ClassListContains("queue-strip") ||
                    element.ClassListContains("world-status-strip") ||
                    element.ClassListContains("village-side-actions") ||
                    element.ClassListContains("chat-handle") ||
                    element.ClassListContains("chat-drawer") ||
                    element.ClassListContains("building-panel") ||
                    element.ClassListContains("game-modal-overlay") ||
                    element.ClassListContains("bottom-nav") ||
                    element.ClassListContains("status-label") ||
                    element.ClassListContains("more-menu") ||
                    element.ClassListContains("hud-activity-rail") ||
                    element.ClassListContains("world-map-tools") ||
                    element.ClassListContains("world-map-context") ||
                    element.ClassListContains("world-map-search-panel"))
                    return true;
            }
            return false;
        }

        private void HandlePinch()
        {
            var touches = EnhancedTouchInput.activeTouches;
            if (touches.Count < 2)
            {
                _lastPinchDistance = 0f;
                return;
            }

            if (IsPointerOverVillageHud(touches[0].screenPosition) || IsPointerOverVillageHud(touches[1].screenPosition))
            {
                _pointerDown = false;
                _dragging = false;
                _lastPinchDistance = 0f;
                return;
            }

            _pointerDown = false;
            _dragging = false;
            var distance = Vector2.Distance(touches[0].screenPosition, touches[1].screenPosition);
            if (_lastPinchDistance > 0f && distance > 0.01f)
                Zoom((_lastPinchDistance - distance) * 0.018f);
            _lastPinchDistance = distance;
        }

        private void Zoom(float delta)
        {
            viewCamera.orthographicSize = Mathf.Clamp(viewCamera.orthographicSize - delta, minimumZoom, maximumZoom);
        }

        private void ClampToMap()
        {
            if (viewCamera == null) return;
            if (!TryGetGroundFootprint(out var footprint)) return;

            var minX = mapCenter.x - mapHalfExtents.x;
            var maxX = mapCenter.x + mapHalfExtents.x;
            var minZ = mapCenter.y - mapHalfExtents.y;
            var maxZ = mapCenter.y + mapHalfExtents.y;
            var shiftX = 0f;
            var shiftZ = 0f;
            if (footprint.size.x <= mapHalfExtents.x * 2f + 0.01f)
            {
                if (footprint.min.x < minX) shiftX = minX - footprint.min.x;
                else if (footprint.max.x > maxX) shiftX = maxX - footprint.max.x;
            }
            else shiftX = mapCenter.x - footprint.center.x;

            if (footprint.size.z <= mapHalfExtents.y * 2f + 0.01f)
            {
                if (footprint.min.z < minZ) shiftZ = minZ - footprint.min.z;
                else if (footprint.max.z > maxZ) shiftZ = maxZ - footprint.max.z;
            }
            else shiftZ = mapCenter.y - footprint.center.z;

            var position = transform.position;
            position.x += shiftX;
            position.z += shiftZ;
            transform.position = position;
        }

        private void RecalculateZoomLimit()
        {
            if (viewCamera == null) return;

            _lastScreenWidth = Screen.width;
            _lastScreenHeight = Screen.height;
            var originalSize = viewCamera.orthographicSize;
            var low = Mathf.Max(0.5f, minimumZoom);
            var high = Mathf.Max(low, absoluteMaximumZoom);
            if (!FootprintFits(low)) low = 0.5f;

            var best = low;
            for (var i = 0; i < 14; i++)
            {
                var candidate = (low + high) * 0.5f;
                if (FootprintFits(candidate))
                {
                    best = candidate;
                    low = candidate;
                }
                else high = candidate;
            }

            maximumZoom = Mathf.Max(0.5f, best);
            minimumZoom = Mathf.Min(minimumZoom, maximumZoom);
            viewCamera.orthographicSize = Mathf.Clamp(originalSize, minimumZoom, maximumZoom);
        }

        private bool FootprintFits(float size)
        {
            var originalSize = viewCamera.orthographicSize;
            viewCamera.orthographicSize = size;
            var fits = TryGetGroundFootprint(out var footprint) &&
                       footprint.size.x <= mapHalfExtents.x * 2f + 0.01f &&
                       footprint.size.z <= mapHalfExtents.y * 2f + 0.01f;
            viewCamera.orthographicSize = originalSize;
            return fits;
        }

        private bool TryGetGroundFootprint(out Bounds footprint)
        {
            footprint = default;
            if (viewCamera == null) return false;

            var ground = new Plane(Vector3.up, new Vector3(0f, terrainGroundY, 0f));
            var corners = new[]
            {
                new Vector2(0f, 0f), new Vector2(1f, 0f),
                new Vector2(0f, 1f), new Vector2(1f, 1f)
            };
            var found = false;
            foreach (var corner in corners)
            {
                var ray = viewCamera.ViewportPointToRay(new Vector3(corner.x, corner.y, 0f));
                if (!ground.Raycast(ray, out var distance) || distance < 0f) return false;
                var point = ray.GetPoint(distance);
                if (!found)
                {
                    footprint = new Bounds(point, Vector3.zero);
                    found = true;
                }
                else footprint.Encapsulate(point);
            }
            return found;
        }
    }
}
