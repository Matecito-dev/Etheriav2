using System;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Models;
using UnityEngine;
using UnityEngine.InputSystem;
using UnityEngine.InputSystem.EnhancedTouch;
using UnityEngine.UIElements;
using Touch = UnityEngine.InputSystem.EnhancedTouch.Touch;

namespace Etheria.Runtime.Features.WorldMap
{
    /// <summary>Bounded oblique world-map camera. Strategic north is Unity +Z.</summary>
    [DisallowMultipleComponent]
    public sealed class WorldMapCameraController : MonoBehaviour
    {
        [SerializeField] private Camera viewCamera;
        [SerializeField, Range(25f, 60f)] private float pitchDegrees = 42f;
        [SerializeField, Min(1f)] private float initialZoomDivisor = 8f;
        [SerializeField, Min(1f), Tooltip("Límite de zoom in: tamaño ortográfico mínimo, en unidades del mundo.")]
        private float zoomInLimit = 240f;
        [SerializeField, Min(1f), Tooltip("Límite de zoom out: tamaño ortográfico máximo, en unidades del mundo.")]
        private float zoomOutLimit = 14000f;
        [SerializeField, Min(0.1f)] private float dragSensitivity = 1f;
        [SerializeField, Min(1f)] private float zoomSensitivity = 0.12f;

        private UIDocument _hudDocument;
        private static readonly string[] HudInputBlockerClasses =
        {
            "building-panel", "game-modal-overlay"
        };
        private WorldMapChunkStreamer _terrainStreamer;
        private Vector2 _target;
        private Vector2 _worldSize;
        private float _focusElevation;
        private float _minZoom;
        private float _maxZoom;
        private bool _configured;
        private bool _dragging;
        private bool _pressBeganOnMap;
        private Vector2 _lastPointerPosition;
        private Vector2 _pressPosition;
        private float _lastPinchDistance;
        private float _lastReportedZoom = -1f;
        private Vector2 _lastReportedTarget = new Vector2(float.NaN, float.NaN);
        private float _lastAspect;

        public event Action<RectBounds, float> ViewportChanged;
        public event Action<Vector2> MapClicked;
        public float OrthographicSize => viewCamera != null ? viewCamera.orthographicSize : 1f;
        public Vector2 Target => _target;
        public float MinZoom => _minZoom;
        public float MaxZoom => _maxZoom;

        public Camera ViewCamera => viewCamera;

        public void Configure(WorldTerrainManifestDto manifest, float focusX, float focusY)
        {
            if (manifest == null || viewCamera == null) return;
            _worldSize = new Vector2(manifest.width, manifest.height);
            _terrainStreamer = FindFirstObjectByType<WorldMapChunkStreamer>();
            _focusElevation = 0f;
            var aspect = Mathf.Max(0.35f, viewCamera.aspect > 0f ? viewCamera.aspect : (float)Screen.width / Mathf.Max(1, Screen.height));
            _lastAspect = aspect;
            UpdateZoomLimits(aspect);
            _target = new Vector2(focusX, focusY);
            _configured = true;
            viewCamera.orthographic = true;
            viewCamera.orthographicSize = Mathf.Clamp(Mathf.Min(_maxZoom, _worldSize.y / initialZoomDivisor), _minZoom, _maxZoom);
            viewCamera.transform.rotation = Quaternion.Euler(pitchDegrees, 0f, 0f);
            ClampTarget();
            PositionCamera();
            FindHudDocument();
            ReportViewport(true);
        }

        public void ZoomBy(float direction)
        {
            if (!_configured || Mathf.Abs(direction) < 0.001f) return;
            var center = new Vector2(Screen.width * 0.5f, Screen.height * 0.5f);
            ZoomAt(center, direction);
        }

        public void CenterOnHome(float x, float y)
        {
            CenterOnStrategic(x, y);
        }

        public void CenterOnStrategic(float x, float y)
        {
            if (!_configured) return;
            _target = new Vector2(x, y);
            ClampTarget();
            PositionCamera();
            ReportViewport(true);
        }

        private void OnEnable()
        {
            EnhancedTouchSupport.Enable();
            FindHudDocument();
        }

        private void OnDisable()
        {
            EnhancedTouchSupport.Disable();
            _dragging = false;
        }

        private void Update()
        {
            if (!_configured || viewCamera == null) return;
            var aspect = Mathf.Max(0.35f, viewCamera.aspect > 0f ? viewCamera.aspect : (float)Screen.width / Mathf.Max(1, Screen.height));
            if (Mathf.Abs(aspect - _lastAspect) > 0.02f)
            {
                _lastAspect = aspect;
                UpdateZoomLimits(aspect);
                viewCamera.orthographicSize = Mathf.Clamp(viewCamera.orthographicSize, _minZoom, _maxZoom);
            }
            HandlePinch();
            HandlePointer();
            if (Mouse.current != null)
            {
                var wheel = Mouse.current.scroll.ReadValue().y;
                var mousePosition = Mouse.current.position.ReadValue();
                if (Mathf.Abs(wheel) > 0.01f && !IsPointerOverHud(mousePosition)) ZoomAt(mousePosition, Mathf.Sign(wheel));
            }
            if (Keyboard.current != null)
            {
                if (Keyboard.current.equalsKey.wasPressedThisFrame || Keyboard.current.numpadPlusKey.wasPressedThisFrame) ZoomBy(1f);
                if (Keyboard.current.minusKey.wasPressedThisFrame || Keyboard.current.numpadMinusKey.wasPressedThisFrame) ZoomBy(-1f);
            }
            ClampTarget();
            PositionCamera();
            ReportViewport(false);
        }

        private void HandlePointer()
        {
            if (Touch.activeTouches.Count >= 2) return;
            var pointer = Pointer.current;
            if (pointer == null || pointer.press == null) return;
            var position = pointer.position.ReadValue();
            if (pointer.press.wasPressedThisFrame)
            {
                _lastPointerPosition = position;
                _pressPosition = position;
                _pressBeganOnMap = !IsPointerOverHud(position);
                _dragging = _pressBeganOnMap;
            }
            if (pointer.press.isPressed && _dragging)
            {
                var delta = position - _lastPointerPosition;
                if (delta.sqrMagnitude > 0.001f)
                {
                    var worldPerPixel = 2f * viewCamera.orthographicSize / Mathf.Max(1f, Screen.height) * dragSensitivity;
                    // Move the camera opposite the pointer so terrain follows the drag; +Z is north.
                    _target.x -= delta.x * worldPerPixel;
                    _target.y -= delta.y * worldPerPixel / Mathf.Max(0.2f, Mathf.Sin(pitchDegrees * Mathf.Deg2Rad));
                }
                _lastPointerPosition = position;
            }
            if (pointer.press.wasReleasedThisFrame)
            {
                if (_pressBeganOnMap && (position - _pressPosition).sqrMagnitude < 36f)
                    MapClicked?.Invoke(position);
                _dragging = false;
                _pressBeganOnMap = false;
            }
        }

        private void HandlePinch()
        {
            if (Touch.activeTouches.Count < 2)
            {
                _lastPinchDistance = 0f;
                return;
            }
            var first = Touch.activeTouches[0];
            var second = Touch.activeTouches[1];
            var distance = Vector2.Distance(first.screenPosition, second.screenPosition);
            if (_lastPinchDistance > 1f && distance > 1f)
            {
                var midpoint = (first.screenPosition + second.screenPosition) * 0.5f;
                if (!IsPointerOverHud(midpoint) && !IsPointerOverHud(first.screenPosition) && !IsPointerOverHud(second.screenPosition))
                    ZoomAt(midpoint, (distance - _lastPinchDistance) * 0.01f);
            }
            _lastPinchDistance = distance;
        }

        private void ZoomAt(Vector2 screenPosition, float direction)
        {
            if (!_configured || viewCamera == null) return;
            var before = ScreenToGround(screenPosition);
            var multiplier = Mathf.Exp(-direction * zoomSensitivity);
            viewCamera.orthographicSize = Mathf.Clamp(viewCamera.orthographicSize * multiplier, _minZoom, _maxZoom);
            PositionCamera();
            var after = ScreenToGround(screenPosition);
            _target += before - after;
            ClampTarget();
            PositionCamera();
        }

        private Vector2 ScreenToGround(Vector2 screen)
        {
            var ray = viewCamera.ScreenPointToRay(screen);
            var plane = new Plane(Vector3.up, new Vector3(0f, ResolveFocusElevation(), 0f));
            if (!plane.Raycast(ray, out var distance)) return _target;
            var point = ray.GetPoint(distance);
            return new Vector2(point.x, point.z);
        }

        public bool TryGetViewport(out RectBounds bounds)
        {
            bounds = default;
            if (!_configured || viewCamera == null) return false;
            var corners = new[]
            {
                new Vector2(0, 0), new Vector2(Screen.width, 0),
                new Vector2(0, Screen.height), new Vector2(Screen.width, Screen.height)
            };
            var minX = float.PositiveInfinity; var minY = float.PositiveInfinity;
            var maxX = float.NegativeInfinity; var maxY = float.NegativeInfinity;
            var plane = new Plane(Vector3.up, new Vector3(0f, ResolveFocusElevation(), 0f));
            foreach (var corner in corners)
            {
                var ray = viewCamera.ScreenPointToRay(corner);
                if (!plane.Raycast(ray, out var distance)) continue;
                var point = ray.GetPoint(distance);
                minX = Mathf.Min(minX, point.x); maxX = Mathf.Max(maxX, point.x);
                minY = Mathf.Min(minY, point.z); maxY = Mathf.Max(maxY, point.z);
            }
            if (float.IsNaN(minX) || float.IsInfinity(minX) || float.IsNaN(minY) || float.IsInfinity(minY)) return false;
            bounds = new RectBounds(Mathf.Clamp(minX, -_worldSize.x * 0.5f, _worldSize.x * 0.5f),
                Mathf.Clamp(minY, -_worldSize.y * 0.5f, _worldSize.y * 0.5f),
                Mathf.Clamp(maxX, -_worldSize.x * 0.5f, _worldSize.x * 0.5f),
                Mathf.Clamp(maxY, -_worldSize.y * 0.5f, _worldSize.y * 0.5f));
            return bounds.MaxX > bounds.MinX && bounds.MaxY > bounds.MinY;
        }

        private void ClampTarget()
        {
            if (!_configured || viewCamera == null) return;
            var aspect = Mathf.Max(0.35f, viewCamera.aspect > 0f ? viewCamera.aspect : (float)Screen.width / Mathf.Max(1, Screen.height));
            var halfX = viewCamera.orthographicSize * aspect;
            var halfZ = viewCamera.orthographicSize / Mathf.Max(0.2f, Mathf.Sin(pitchDegrees * Mathf.Deg2Rad));
            var maxX = Mathf.Max(0f, _worldSize.x * 0.5f - halfX);
            var maxY = Mathf.Max(0f, _worldSize.y * 0.5f - halfZ);
            _target.x = Mathf.Clamp(_target.x, -maxX, maxX);
            _target.y = Mathf.Clamp(_target.y, -maxY, maxY);
        }

        private void UpdateZoomLimits(float aspect)
        {
            var pitch = Mathf.Sin(pitchDegrees * Mathf.Deg2Rad);
            // Keep explicit designer limits while also respecting the finite map bounds.
            // Smaller orthographic size means closer zoom; larger size means farther zoom.
            var fitMaxZoom = Mathf.Max(1f,
                Mathf.Min(_worldSize.x / (2f * aspect), _worldSize.y * pitch * 0.5f) * 0.96f);
            var closestAllowed = Mathf.Max(45f, zoomInLimit);
            var farthestAllowed = Mathf.Max(closestAllowed, zoomOutLimit);
            _maxZoom = Mathf.Min(fitMaxZoom, farthestAllowed);
            _minZoom = Mathf.Min(closestAllowed, _maxZoom);
        }

        private void PositionCamera()
        {
            if (viewCamera == null) return;
            viewCamera.transform.rotation = Quaternion.Euler(pitchDegrees, 0f, 0f);
            var direction = viewCamera.transform.forward;
            var sinPitch = Mathf.Max(0.2f, Mathf.Sin(pitchDegrees * Mathf.Deg2Rad));
            var distance = Mathf.Max(10f, viewCamera.orthographicSize / sinPitch * 2f);
            var focus = new Vector3(_target.x, ResolveFocusElevation(), _target.y);
            // Orthographic projection is independent of camera distance. Keep the camera above
            // every possible EWC1/EWH1 elevation while aiming at the sampled ground point; this
            // prevents close zooms from placing the camera inside a mountain or chunk surface.
            var safeAltitude = WorldVisualHeightmapMeshBuilder.HeightScale + 128f;
            var clearanceDistance = Mathf.Max(0f, safeAltitude - focus.y) / sinPitch;
            distance = Mathf.Max(distance, clearanceDistance);
            viewCamera.transform.position = focus - direction * distance;
            viewCamera.nearClipPlane = 0.1f;
            // The world map weather layer sits above the streamed terrain. Keep it in the frustum
            // when zoomed into local areas; the former sub-kilometer clip hid all cloud models.
            viewCamera.farClipPlane = Mathf.Max(5000f, distance * 3f + viewCamera.orthographicSize * 3f);
        }

        private float ResolveFocusElevation()
        {
            if (_terrainStreamer == null) _terrainStreamer = FindFirstObjectByType<WorldMapChunkStreamer>();
            if (_terrainStreamer != null && _terrainStreamer.TrySampleHeight(_target.x, _target.y, out var height))
                _focusElevation = height;
            return _focusElevation;
        }

        private void ReportViewport(bool force)
        {
            if (!TryGetViewport(out var bounds)) return;
            var zoomChanged = Mathf.Abs(viewCamera.orthographicSize - _lastReportedZoom) > 0.5f;
            var targetChanged = (new Vector2(_target.x, _target.y) - _lastReportedTarget).sqrMagnitude > 4f;
            if (!force && !zoomChanged && !targetChanged) return;
            _lastReportedZoom = viewCamera.orthographicSize;
            _lastReportedTarget = _target;
            var zoom = WorldMapCoordinateMapper.StrategicViewportZoom(viewCamera.orthographicSize, _maxZoom, _minZoom).x;
            ViewportChanged?.Invoke(bounds, zoom);
        }

        private bool IsPointerOverHud(Vector2 screenPosition)
        {
            FindHudDocument();
            if (_hudDocument == null || _hudDocument.rootVisualElement == null) return false;
            var panel = _hudDocument.rootVisualElement.panel;
            if (panel == null) return false;
            var panelPosition = RuntimePanelUtils.ScreenToPanel(panel, screenPosition);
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
                // A UI button may close its page on pointer release. Block the
                // control itself so that the same gesture cannot also select a
                // city, camp, or other map entity underneath it.
                if (element is Button || element is TextField || element is ScrollView ||
                    element is Toggle || element is DropdownField || element is Slider ||
                    element.ClassListContains("unity-base-field") ||
                    element.ClassListContains("game-topnav") || element.ClassListContains("queue-strip") ||
                    element.ClassListContains("world-status-strip") ||
                    element.ClassListContains("village-side-actions") || element.ClassListContains("chat-handle") ||
                    element.ClassListContains("chat-drawer") ||
                    element.ClassListContains("building-panel") || element.ClassListContains("game-modal-overlay") ||
                    element.ClassListContains("bottom-nav") || element.ClassListContains("status-label") ||
                    element.ClassListContains("more-menu") || element.ClassListContains("hud-activity-rail") ||
                    element.ClassListContains("world-map-tools") || element.ClassListContains("world-map-context") ||
                    element.ClassListContains("world-map-search-panel")) return true;
            }
            return false;
        }

        private void FindHudDocument()
        {
            if (_hudDocument == null) _hudDocument = FindFirstObjectByType<UIDocument>();
        }
    }
}
