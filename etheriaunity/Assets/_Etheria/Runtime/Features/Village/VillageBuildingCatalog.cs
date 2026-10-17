using System;
using UnityEngine;

namespace Etheria.Runtime.Features.Village
{
    [Serializable]
    public sealed class VillageFactionModels
    {
        [Tooltip("Presentation faction key: blue, green, red or yellow.")]
        public string faction;
        [Tooltip("Five art-only visual tiers, matching city levels 1–5, 6–10, 11–15, 16–20 and 21–25.")]
        public GameObject[] visualTiers = new GameObject[5];
    }

    [Serializable]
    public sealed class VillageBuildingModels
    {
        public string buildingType;
        public VillageFactionModels[] factions;
    }

    /// <summary>Editable mapping from authoritative building IDs to race/tier art.</summary>
    [CreateAssetMenu(menuName = "Etheria/Village/Building Model Catalog", fileName = "VillageBuildingCatalog")]
    public sealed class VillageBuildingCatalog : ScriptableObject
    {
        [SerializeField] private VillageBuildingModels[] buildings = Array.Empty<VillageBuildingModels>();

        public VillageBuildingModels[] Buildings => buildings;

        public void ReplaceEntries(VillageBuildingModels[] entries)
        {
            buildings = entries ?? Array.Empty<VillageBuildingModels>();
        }

        public bool TryResolve(string buildingType, string race, int level, out GameObject model)
        {
            model = null;
            if (string.IsNullOrWhiteSpace(buildingType)) return false;

            var faction = FactionForRace(race);
            var visualTier = Mathf.Clamp((Mathf.Max(1, level) - 1) / 5, 0, 4);
            foreach (var building in buildings)
            {
                if (building == null || !string.Equals(building.buildingType, buildingType, StringComparison.OrdinalIgnoreCase)) continue;
                foreach (var factionModels in building.factions ?? Array.Empty<VillageFactionModels>())
                {
                    if (factionModels == null || !string.Equals(factionModels.faction, faction, StringComparison.OrdinalIgnoreCase)) continue;
                    var tiers = factionModels.visualTiers;
                    if (tiers == null || tiers.Length == 0) return false;
                    model = tiers[Mathf.Min(visualTier, tiers.Length - 1)];
                    return model != null;
                }
            }
            return false;
        }

        public static string FactionForRace(string race)
        {
            switch ((race ?? string.Empty).Trim().ToUpperInvariant())
            {
                case "ELF": return "green";
                case "DWARF": return "red";
                case "ORC": return "yellow";
                default: return "blue";
            }
        }
    }
}
