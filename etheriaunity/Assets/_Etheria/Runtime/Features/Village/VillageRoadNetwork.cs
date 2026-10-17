using System;
using UnityEngine;

namespace Etheria.Runtime.Features.Village
{
    /// <summary>References the editable road curves and their baked scene geometry.</summary>
    [DisallowMultipleComponent]
    public sealed class VillageRoadNetwork : MonoBehaviour
    {
        [SerializeField] private VillageRoadSpline[] roads = Array.Empty<VillageRoadSpline>();
        [SerializeField] private Transform plaza;
        [SerializeField] private Texture2D naturalWearMask;
        [SerializeField, Min(0)] private int wearSimulationTrips;
        [SerializeField] private Renderer wearOverlayRenderer;
        private MaterialPropertyBlock _wearPropertyBlock;

        public VillageRoadSpline[] Roads => roads ?? Array.Empty<VillageRoadSpline>();
        public Transform Plaza => plaza;
        public Texture2D NaturalWearMask => naturalWearMask;
        public int WearSimulationTrips => wearSimulationTrips;

        public void Configure(VillageRoadSpline[] authoredRoads, Transform authoredPlaza)
        {
            roads = authoredRoads ?? Array.Empty<VillageRoadSpline>();
            plaza = authoredPlaza;
        }

        public void ConfigureWearMask(Texture2D mask, int simulatedTrips, Renderer overlayRenderer = null)
        {
            naturalWearMask = mask;
            wearSimulationTrips = Mathf.Max(0, simulatedTrips);
            if (overlayRenderer != null) wearOverlayRenderer = overlayRenderer;
        }

        /// <summary>Small weather response only; full foot traffic is baked in the editor.</summary>
        public void ApplyWeatherPresentation(float wetness, float dailyActivity)
        {
            if (wearOverlayRenderer == null) return;
            _wearPropertyBlock ??= new MaterialPropertyBlock();
            wearOverlayRenderer.GetPropertyBlock(_wearPropertyBlock);
            var amount = Mathf.Clamp01(wetness * 0.55f + dailyActivity * 0.18f);
            _wearPropertyBlock.SetColor("_BaseColor", Color.Lerp(new Color(0.48f, 0.34f, 0.19f, 0.08f),
                new Color(0.22f, 0.19f, 0.15f, 0.24f), amount));
            wearOverlayRenderer.SetPropertyBlock(_wearPropertyBlock);
        }

        public bool TryGetDeterministicRoadPoint(int seed, out Vector3 point)
        {
            point = Vector3.zero;
            var candidates = Roads;
            if (candidates.Length == 0) return false;
            var road = candidates[Mathf.Abs(seed) % candidates.Length];
            if (road == null || road.SplineContainer == null || road.SplineContainer.Splines.Count == 0) return false;
            var sample = Mathf.Repeat((Mathf.Abs(seed * 7919) % 10000) / 10000f, 1f);
            point = road.SplineContainer.EvaluatePosition(0, sample);
            return true;
        }
    }
}
