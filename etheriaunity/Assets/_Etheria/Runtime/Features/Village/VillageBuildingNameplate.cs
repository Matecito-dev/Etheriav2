using UnityEngine;
#if UNITY_EDITOR
using UnityEditor;
#endif

namespace Etheria.Runtime.Features.Village
{
    /// <summary>Editable world-space nameplate kept readable as the village camera zooms.</summary>
    [ExecuteAlways]
    [DisallowMultipleComponent]
    public sealed class VillageBuildingNameplate : MonoBehaviour
    {
        [SerializeField] private TextMesh title;
        [SerializeField] private TextMesh shadow;
        [SerializeField, Min(0.1f)] private float characterSize = 0.24f;
        [SerializeField, Min(6f)] private float targetScreenHeight = 9f;

        public void Configure(string value)
        {
            EnsureTextMeshes();
            SetText(value);
        }

        public void SetText(string value)
        {
            EnsureTextMeshes();
            title.text = value ?? string.Empty;
            shadow.text = title.text;
        }

        public void SetHeight(float localHeight)
        {
            var position = transform.localPosition;
            position.y = localHeight;
            transform.localPosition = position;
        }

        private void LateUpdate()
        {
            var camera = Camera.main;
#if UNITY_EDITOR
            if (camera == null && !Application.isPlaying && SceneView.lastActiveSceneView != null)
                camera = SceneView.lastActiveSceneView.camera;
#endif
            if (camera == null || title == null) return;

            var towardCamera = camera.transform.position - transform.position;
            if (towardCamera.sqrMagnitude > 0.0001f)
            {
                var facing = Quaternion.LookRotation(towardCamera.normalized, camera.transform.up);
                if (Quaternion.Angle(transform.rotation, facing) > 0.05f)
                    transform.rotation = facing;
            }

            var screenHeight = Mathf.Max(1f, camera.pixelHeight > 0 ? camera.pixelHeight : Screen.height);
            var worldUnitsPerPixel = camera.orthographic
                ? camera.orthographicSize * 2f / screenHeight
                : Vector3.Distance(camera.transform.position, transform.position) *
                  Mathf.Tan(camera.fieldOfView * 0.5f * Mathf.Deg2Rad) * 2f / screenHeight;
            var desiredWorldScale = worldUnitsPerPixel * targetScreenHeight;
            var parentScale = transform.parent != null ? transform.parent.lossyScale : Vector3.one;
            var desiredScale = new Vector3(
                desiredWorldScale / Mathf.Max(0.001f, parentScale.x),
                desiredWorldScale / Mathf.Max(0.001f, parentScale.y),
                desiredWorldScale / Mathf.Max(0.001f, parentScale.z));
            if ((transform.localScale - desiredScale).sqrMagnitude > 0.000001f)
                transform.localScale = desiredScale;

            EnsureReadable(title);
            EnsureReadable(shadow);
        }

        private static void EnsureReadable(TextMesh mesh)
        {
            if (mesh == null) return;
            var scale = mesh.transform.localScale;
            if (scale.x > 0f)
            {
                scale.x = -scale.x;
                mesh.transform.localScale = scale;
            }
        }

        private void EnsureTextMeshes()
        {
            if (title == null)
            {
                title = CreateText("Name · light", new Color(1f, 0.91f, 0.68f, 1f), 21);
                title.characterSize = characterSize;
            }
            if (shadow == null)
            {
                shadow = CreateText("Name · shadow", new Color(0.025f, 0.025f, 0.022f, 0.92f), 20);
                shadow.characterSize = characterSize;
                shadow.transform.localPosition = new Vector3(0.05f, -0.08f, -0.02f);
            }
        }

        private TextMesh CreateText(string objectName, Color color, int sortingOrder)
        {
            var child = new GameObject(objectName);
            child.transform.SetParent(transform, false);
            var mesh = child.AddComponent<TextMesh>();
            mesh.font = Resources.GetBuiltinResource<Font>("LegacyRuntime.ttf");
            mesh.fontSize = 64;
            mesh.characterSize = characterSize;
            mesh.anchor = TextAnchor.MiddleCenter;
            mesh.alignment = TextAlignment.Center;
            mesh.fontStyle = FontStyle.Bold;
            mesh.color = color;
            mesh.richText = false;
            var renderer = child.GetComponent<MeshRenderer>();
            renderer.sortingOrder = sortingOrder;
            renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;
            renderer.receiveShadows = false;
            return mesh;
        }
    }
}
