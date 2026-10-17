using System;
using Unity.Behavior;
using UnityEngine;

namespace Etheria.Runtime.Features.Village
{
    [CreateAssetMenu(menuName = "Etheria/Village/NPC Profession", fileName = "VillageNpcProfession")]
    public sealed class VillageNpcProfessionProfile : ScriptableObject
    {
        [SerializeField] private string professionId;
        [SerializeField] private string displayName;
        [SerializeField, Min(0)] private int desiredCount = 2;
        [SerializeField] private string[] requiredBuildingTypes = Array.Empty<string>();
        [SerializeField] private bool requiresActiveBuildQueue;
        [SerializeField] private bool requiresActiveResearchQueue;
        [SerializeField] private bool requiresActiveTrainingQueue;
        [SerializeField] private string primaryBuildingType;
        [SerializeField] private VillageNpcScheduleProfile schedule;
        [SerializeField] private BehaviorGraph behaviorGraph;
        [SerializeField] private string idleClip = "Idle";
        [SerializeField] private string walkingClip = "Walking_A";
        [SerializeField, Min(0.1f)] private float walkingSpeed = 1.15f;
        [SerializeField] private bool seekShelterInBadWeather = true;

        public string ProfessionId => professionId;
        public string DisplayName => displayName;
        public int DesiredCount => desiredCount;
        public string[] RequiredBuildingTypes => requiredBuildingTypes ?? Array.Empty<string>();
        public bool RequiresActiveBuildQueue => requiresActiveBuildQueue;
        public bool RequiresActiveResearchQueue => requiresActiveResearchQueue;
        public bool RequiresActiveTrainingQueue => requiresActiveTrainingQueue;
        public string PrimaryBuildingType => primaryBuildingType;
        public VillageNpcScheduleProfile Schedule => schedule;
        public BehaviorGraph BehaviorGraph => behaviorGraph;
        public string IdleClip => idleClip;
        public string WalkingClip => walkingClip;
        public float WalkingSpeed => walkingSpeed;
        public bool SeekShelterInBadWeather => seekShelterInBadWeather;

        public void Configure(string id, string label, int count, string[] buildings, string mainBuilding,
            VillageNpcScheduleProfile timetable, bool buildQueue = false, bool researchQueue = false,
            bool trainingQueue = false, BehaviorGraph graph = null)
        {
            professionId = id;
            displayName = label;
            desiredCount = Mathf.Max(0, count);
            requiredBuildingTypes = buildings ?? Array.Empty<string>();
            primaryBuildingType = mainBuilding;
            schedule = timetable;
            requiresActiveBuildQueue = buildQueue;
            requiresActiveResearchQueue = researchQueue;
            requiresActiveTrainingQueue = trainingQueue;
            behaviorGraph = graph;
        }
    }
}
