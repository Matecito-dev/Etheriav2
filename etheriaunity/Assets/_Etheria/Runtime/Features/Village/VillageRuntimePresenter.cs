using System;
using System.Collections.Generic;
using Etheria.Runtime.Models;
using UnityEngine;

namespace Etheria.Runtime.Features.Village
{
    /// <summary>Applies an authoritative play-initial snapshot to authored village anchors.</summary>
    public sealed class VillageRuntimePresenter : MonoBehaviour
    {
        [SerializeField] private VillageBuildingCatalog catalog;
        [SerializeField] private VillageBuildingSlot[] slots = Array.Empty<VillageBuildingSlot>();
        [SerializeField] private VillageNpcDirector npcDirector;

        public event Action<VillageBuildingSlot> BuildingSelected;
        public event Action BuildingDeselected;
        public string Race { get; private set; }
        public string CityName { get; private set; }
        public string CityId { get; private set; }

        public void BindSnapshot(CitySnapshotDto city)
        {
            if (city == null || city.buildings == null)
                throw new ArgumentException("El snapshot no contiene la lista real de edificios de la ciudad.", nameof(city));
            if (catalog == null) throw new InvalidOperationException("Falta asignar VillageBuildingCatalog en la escena.");

            CityName = city.name;
            CityId = city.id;
            Race = city.race;
            var byType = new Dictionary<string, BuildingSnapshotDto>(StringComparer.OrdinalIgnoreCase);
            foreach (var building in city.buildings)
            {
                if (building == null || string.IsNullOrWhiteSpace(building.type)) continue;
                if (!byType.TryGetValue(building.type, out var current) || building.level > current.level)
                    byType[building.type] = building;
            }

            foreach (var slot in slots)
            {
                if (slot == null) continue;
                if (byType.TryGetValue(slot.BuildingType, out var building)) slot.Bind(building, Race, catalog);
                else slot.ClearBinding();
            }

            if (npcDirector != null) npcDirector.BindSnapshot(city);

            var cameraController = FindFirstObjectByType<VillageCameraController>();
            if (cameraController != null) cameraController.FitComposition(slots);
        }

        public bool TrySelect(Ray ray, out VillageBuildingSlot selected)
        {
            selected = null;
            if (!Physics.Raycast(ray, out var hit, 500f)) return false;
            selected = hit.collider.GetComponentInParent<VillageBuildingSlot>();
            if (selected == null || !selected.IsBound) return false;
            BuildingSelected?.Invoke(selected);
            return true;
        }

        public void ClearSelection()
        {
            BuildingDeselected?.Invoke();
        }

        public void Configure(VillageBuildingCatalog buildingCatalog, VillageBuildingSlot[] authoredSlots,
            VillageNpcDirector authoredNpcDirector = null)
        {
            catalog = buildingCatalog;
            slots = authoredSlots ?? Array.Empty<VillageBuildingSlot>();
            npcDirector = authoredNpcDirector;
        }
    }
}
