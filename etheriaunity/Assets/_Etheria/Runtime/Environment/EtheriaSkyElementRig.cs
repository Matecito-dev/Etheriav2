using UnityEngine;

namespace Etheria.Runtime.WorldPresentation
{
    /// <summary>
    /// Positions authored moon and star objects in camera space behind the playable geometry.
    /// Depth testing leaves the city/map unobstructed while the elements remain visible in the sky.
    /// </summary>
    [DisallowMultipleComponent]
    public sealed class EtheriaSkyElementRig : MonoBehaviour
    {
        [SerializeField] private Camera targetCamera;
        [SerializeField] private Light moonFill;
        [SerializeField] private Renderer moonVisual;
        [SerializeField] private ParticleSystem starEmitter;

        public void Apply(float daylight)
        {
            EtheriaEnvironmentCycle.ApplyCelestials(moonVisual, moonFill, starEmitter, daylight);
            if (targetCamera == null) return;

            var distance = Mathf.Max(10f, targetCamera.farClipPlane * 0.86f);
            var halfHeight = targetCamera.orthographic
                ? targetCamera.orthographicSize
                : distance * Mathf.Tan(targetCamera.fieldOfView * Mathf.Deg2Rad * 0.5f);
            var halfWidth = halfHeight * Mathf.Max(0.1f, targetCamera.aspect);
            if (moonVisual != null)
            {
                moonVisual.transform.localPosition = new Vector3(halfWidth * 0.62f, halfHeight * 0.62f, distance);
                var diameter = Mathf.Max(0.5f, halfHeight * 0.075f);
                moonVisual.transform.localScale = Vector3.one * diameter;
            }
            if (starEmitter != null)
            {
                starEmitter.transform.localPosition = new Vector3(0f, 0f, distance * 0.985f);
                var shape = starEmitter.shape;
                shape.shapeType = ParticleSystemShapeType.Box;
                shape.scale = new Vector3(halfWidth * 1.9f, halfHeight * 1.9f, 0.15f);
            }
        }
    }
}
