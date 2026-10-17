using System;
using UnityEngine;

namespace Etheria.Runtime.Features.Village
{
    public enum VillageNpcActivity { Rest, Work, Trade, Guard, Patrol }

    [Serializable]
    public struct VillageNpcScheduleWindow
    {
        [Range(0, 23)] public int startHour;
        [Range(0, 24)] public int endHour;
        public VillageNpcActivity activity;
        [Tooltip("Building type to visit; leave empty to choose a road point or the profile's primary building.")]
        public string targetBuildingType;
    }

    [CreateAssetMenu(menuName = "Etheria/Village/NPC Schedule", fileName = "VillageNpcSchedule")]
    public sealed class VillageNpcScheduleProfile : ScriptableObject
    {
        [SerializeField] private VillageNpcScheduleWindow[] windows = Array.Empty<VillageNpcScheduleWindow>();
        public VillageNpcScheduleWindow[] Windows => windows ?? Array.Empty<VillageNpcScheduleWindow>();

        public VillageNpcScheduleWindow Evaluate(int localHour)
        {
            foreach (var window in Windows)
            {
                var inRange = window.startHour <= window.endHour
                    ? localHour >= window.startHour && localHour < window.endHour
                    : localHour >= window.startHour || localHour < window.endHour;
                if (inRange) return window;
            }
            return new VillageNpcScheduleWindow { activity = VillageNpcActivity.Rest };
        }

        public void Configure(VillageNpcScheduleWindow[] authoredWindows) => windows = authoredWindows ?? Array.Empty<VillageNpcScheduleWindow>();
    }
}
