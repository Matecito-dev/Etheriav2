using System;
using System.Collections.Generic;
using Etheria.Runtime.Features.WorldMap;
using Etheria.Runtime.Models;
using Etheria.Runtime.WorldPresentation;
using UnityEngine;
using UnityEngine.AI;

namespace Etheria.Runtime.Features.Village
{
    /// <summary>Schedules a small pooled set of decorative villagers from the real city snapshot.</summary>
    [DisallowMultipleComponent]
    public sealed class VillageNpcDirector : MonoBehaviour
    {
        [SerializeField] private VillageNpcProfessionProfile[] professions = Array.Empty<VillageNpcProfessionProfile>();
        [SerializeField] private VillageBuildingSlot[] buildingSlots = Array.Empty<VillageBuildingSlot>();
        [SerializeField] private VillageRoadNetwork roadNetwork;
        [SerializeField] private EtheriaEnvironmentController environment;
        [SerializeField] private GameObject npcPrefab;
        [SerializeField, Range(10, 20)] private int performanceCap = 10;
        [SerializeField, Range(10, 20)] private int balancedCap = 14;
        [SerializeField, Range(10, 20)] private int qualityCap = 20;
        [SerializeField, Min(1f)] private float refreshSeconds = 4f;

        private readonly List<VillageNpcAgent> _pool = new List<VillageNpcAgent>();
        private readonly HashSet<string> _presentBuildings = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        private CitySnapshotDto _city;
        private float _nextRefresh;

        public int PooledCount => _pool.Count;

        public void Configure(VillageNpcProfessionProfile[] profiles, VillageBuildingSlot[] slots,
            VillageRoadNetwork roads, EtheriaEnvironmentController sharedEnvironment, GameObject actorPrefab)
        {
            professions = profiles ?? Array.Empty<VillageNpcProfessionProfile>();
            buildingSlots = slots ?? Array.Empty<VillageBuildingSlot>();
            roadNetwork = roads;
            environment = sharedEnvironment;
            npcPrefab = actorPrefab;
        }

        public void BindSnapshot(CitySnapshotDto city)
        {
            _city = city;
            _presentBuildings.Clear();
            if (city?.buildings != null)
                foreach (var building in city.buildings)
                    if (building != null && !string.IsNullOrWhiteSpace(building.type) && building.level > 0)
                        _presentBuildings.Add(building.type);
            _nextRefresh = 0f;
        }

        private void Update()
        {
            if (_city == null || Time.unscaledTime < _nextRefresh) return;
            _nextRefresh = Time.unscaledTime + Mathf.Max(1f, refreshSeconds);
            ReconcileResidents();
        }

        private void ReconcileResidents()
        {
            if (npcPrefab == null || professions == null || professions.Length == 0) return;
            var targetCount = 0;
            var activeProfiles = new List<VillageNpcProfessionProfile>();
            var activeBuildQueues = Active(_city.buildQueues);
            var activeResearchQueues = Active(_city.researchQueue);
            var activeTrainingQueues = Active(_city.trainingQueues);
            foreach (var profile in professions)
            {
                if (profile == null || !HasRequiredBuildings(profile)) continue;
                if (profile.RequiresActiveBuildQueue && activeBuildQueues.Count == 0) continue;
                if (profile.RequiresActiveResearchQueue && activeResearchQueues.Count == 0) continue;
                if (profile.RequiresActiveTrainingQueue && activeTrainingQueues.Count == 0) continue;
                for (var i = 0; i < profile.DesiredCount; i++)
                {
                    if (targetCount >= ProfileLimit()) break;
                    activeProfiles.Add(profile);
                    targetCount++;
                }
            }

            while (_pool.Count < targetCount)
            {
                var instance = Instantiate(npcPrefab, transform);
                instance.name = "Villager · pooled " + _pool.Count.ToString("00");
                instance.SetActive(false);
                var agent = instance.GetComponent<VillageNpcAgent>();
                if (agent == null) agent = instance.AddComponent<VillageNpcAgent>();
                _pool.Add(agent);
            }

            var localTime = EtheriaServerClock.LocalNow;
            var weather = environment != null ? environment.CurrentWeather : default;
            for (var i = 0; i < _pool.Count; i++)
            {
                var actor = _pool[i];
                if (actor == null) continue;
                if (i >= activeProfiles.Count)
                {
                    actor.gameObject.SetActive(false);
                    continue;
                }
                var profile = activeProfiles[i];
                actor.gameObject.SetActive(true);
                if (actor.Profile != profile) actor.Configure(profile);
                if (!TryChooseDestination(profile, i, localTime, weather, out var destination, out var rest))
                {
                    actor.gameObject.SetActive(false);
                    continue;
                }
                if (!NavMesh.SamplePosition(actor.transform.position, out var start, 4f, NavMesh.AllAreas))
                {
                    if (NavMesh.SamplePosition(destination, out start, 4f, NavMesh.AllAreas)) actor.transform.position = start.position;
                    else { actor.gameObject.SetActive(false); continue; }
                }
                var navAgent = actor.NavigationAgent;
                if (navAgent != null && !navAgent.isOnNavMesh && NavMesh.SamplePosition(actor.transform.position, out var spawn, 2f, NavMesh.AllAreas))
                    navAgent.Warp(spawn.position);
                if (rest) actor.RestAt(destination); else actor.GoTo(destination);
            }
        }

        private int ProfileLimit()
        {
            var profile = EtheriaGraphicsQuality.Current;
            if (profile == null) return Mathf.Clamp(performanceCap, 10, 20);
            switch (profile.Tier)
            {
                case EtheriaGraphicsTier.Quality: return Mathf.Clamp(qualityCap, 10, 20);
                case EtheriaGraphicsTier.Balanced: return Mathf.Clamp(balancedCap, 10, 20);
                default: return Mathf.Clamp(performanceCap, 10, 20);
            }
        }

        private bool HasRequiredBuildings(VillageNpcProfessionProfile profile)
        {
            foreach (var type in profile.RequiredBuildingTypes)
                if (!string.IsNullOrWhiteSpace(type) && !_presentBuildings.Contains(type)) return false;
            return true;
        }

        private bool TryChooseDestination(VillageNpcProfessionProfile profile, int actorIndex,
            DateTimeOffset localTime, WorldWeatherSample weather, out Vector3 destination, out bool rest)
        {
            rest = false;
            var schedule = profile.Schedule != null
                ? profile.Schedule.Evaluate(localTime.Hour)
                : new VillageNpcScheduleWindow { activity = VillageNpcActivity.Work, targetBuildingType = profile.PrimaryBuildingType };
            var isBadWeather = weather.Kind == WorldWeatherKind.Rain || weather.Kind == WorldWeatherKind.Storm ||
                weather.Kind == WorldWeatherKind.Snow || weather.Kind == WorldWeatherKind.Sandstorm;
            if (schedule.activity == VillageNpcActivity.Rest)
            {
                rest = true;
                if (TryGetBuildingAnchor(profile.PrimaryBuildingType, false, actorIndex, out destination)) return true;
                return roadNetwork != null && roadNetwork.TryGetDeterministicRoadPoint(actorIndex + localTime.DayOfYear, out destination);
            }

            if (isBadWeather && profile.SeekShelterInBadWeather &&
                TryGetBuildingAnchor(profile.PrimaryBuildingType, true, actorIndex, out destination)) return true;

            var targetType = !string.IsNullOrWhiteSpace(schedule.targetBuildingType)
                ? schedule.targetBuildingType : profile.PrimaryBuildingType;
            if (string.Equals(targetType, "$BUILD_QUEUE", StringComparison.OrdinalIgnoreCase))
                targetType = ResolveBuildQueueTarget();
            if (TryGetBuildingAnchor(targetType, true, actorIndex, out destination)) return true;
            if (schedule.activity == VillageNpcActivity.Patrol || schedule.activity == VillageNpcActivity.Guard)
                return roadNetwork != null && roadNetwork.TryGetDeterministicRoadPoint(actorIndex + localTime.DayOfYear * 17, out destination);
            return roadNetwork != null && roadNetwork.TryGetDeterministicRoadPoint(actorIndex + localTime.DayOfYear, out destination);
        }

        private string ResolveBuildQueueTarget()
        {
            if (_city?.buildQueues == null) return null;
            foreach (var queue in _city.buildQueues)
            {
                if (queue == null || queue.isComplete) continue;
                if (!string.IsNullOrWhiteSpace(queue.buildingType)) return queue.buildingType;
                foreach (var building in _city.buildings)
                    if (building != null && building.id == queue.buildingId) return building.type;
            }
            return null;
        }

        private bool TryGetBuildingAnchor(string type, bool work, int actorIndex, out Vector3 position)
        {
            position = default;
            if (string.IsNullOrWhiteSpace(type)) return false;
            foreach (var slot in buildingSlots)
            {
                if (slot == null || !slot.IsBound || !string.Equals(slot.BuildingType, type, StringComparison.OrdinalIgnoreCase)) continue;
                var anchor = work ? slot.WorkPoint : slot.EntrancePoint;
                if (anchor == null) continue;
                var angle = actorIndex * 2.39996323f;
                var radius = 0.28f + (actorIndex % 3) * 0.18f;
                position = anchor.position + new Vector3(Mathf.Cos(angle), 0f, Mathf.Sin(angle)) * radius;
                return true;
            }
            return false;
        }

        private static List<QueueSnapshotDto> Active(QueueSnapshotDto[] queues)
        {
            var result = new List<QueueSnapshotDto>();
            if (queues != null) foreach (var queue in queues) if (queue != null && !queue.isComplete) result.Add(queue);
            return result;
        }
    }
}
