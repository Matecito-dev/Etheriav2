using System;
using Unity.Behavior;
using UnityEngine;
using UnityEngine.AI;

namespace Etheria.Runtime.Features.Village
{
    /// <summary>Purely visual village resident. It never sends gameplay mutations to the API.</summary>
    [DisallowMultipleComponent]
    [RequireComponent(typeof(NavMeshAgent))]
    public sealed class VillageNpcAgent : MonoBehaviour
    {
        [SerializeField] private NavMeshAgent navigationAgent;
        [SerializeField] private Animation characterAnimation;
        [SerializeField] private BehaviorGraphAgent behaviorAgent;
        [SerializeField, Min(0.05f)] private float repathDistance = 0.75f;
        [SerializeField, Min(0.05f)] private float animationRefreshSeconds = 0.25f;

        private VillageNpcProfessionProfile _profile;
        private Vector3 _lastGoal;
        private float _nextAnimationUpdate;
        private string _activeClip;

        public VillageNpcProfessionProfile Profile => _profile;
        public NavMeshAgent NavigationAgent => navigationAgent;

        private void Awake()
        {
            if (navigationAgent == null) navigationAgent = GetComponent<NavMeshAgent>();
            if (characterAnimation == null) characterAnimation = GetComponentInChildren<Animation>(true);
            if (behaviorAgent == null) behaviorAgent = GetComponent<BehaviorGraphAgent>();
            navigationAgent.speed = 1.15f;
            navigationAgent.acceleration = 6f;
            navigationAgent.angularSpeed = 220f;
            navigationAgent.stoppingDistance = 0.18f;
            navigationAgent.autoBraking = true;
            navigationAgent.radius = 0.28f;
            navigationAgent.height = 1.7f;
            navigationAgent.obstacleAvoidanceType = ObstacleAvoidanceType.LowQualityObstacleAvoidance;
            var roadArea = NavMesh.GetAreaFromName("Village Road");
            if (roadArea >= 0) navigationAgent.SetAreaCost(roadArea, 0.72f);
        }

        public void Configure(VillageNpcProfessionProfile profile)
        {
            _profile = profile;
            if (_profile == null) return;
            if (navigationAgent != null) navigationAgent.speed = _profile.WalkingSpeed;
            if (behaviorAgent == null) behaviorAgent = GetComponent<BehaviorGraphAgent>();
            if (behaviorAgent != null) behaviorAgent.Graph = _profile.BehaviorGraph;
            Play(_profile.IdleClip);
        }

        public void GoTo(Vector3 target)
        {
            if (navigationAgent == null || !navigationAgent.enabled || !navigationAgent.isOnNavMesh) return;
            if ((target - _lastGoal).sqrMagnitude < repathDistance * repathDistance &&
                (navigationAgent.pathPending || navigationAgent.remainingDistance > navigationAgent.stoppingDistance + 0.1f)) return;
            if (!NavMesh.SamplePosition(target, out var hit, 3f, navigationAgent.areaMask)) return;
            _lastGoal = hit.position;
            navigationAgent.isStopped = false;
            navigationAgent.SetDestination(hit.position);
        }

        public void RestAt(Vector3 target)
        {
            if (navigationAgent != null && navigationAgent.enabled && navigationAgent.isOnNavMesh)
            {
                if (Vector3.Distance(transform.position, target) > 0.35f) GoTo(target);
                else navigationAgent.isStopped = true;
            }
            Play(_profile != null ? _profile.IdleClip : "Idle");
        }

        private void Update()
        {
            if (Time.unscaledTime < _nextAnimationUpdate) return;
            _nextAnimationUpdate = Time.unscaledTime + animationRefreshSeconds;
            var moving = navigationAgent != null && navigationAgent.enabled && navigationAgent.isOnNavMesh &&
                !navigationAgent.isStopped && (navigationAgent.pathPending || navigationAgent.remainingDistance > navigationAgent.stoppingDistance + 0.12f);
            Play(moving && _profile != null ? _profile.WalkingClip : _profile != null ? _profile.IdleClip : "Idle");
        }

        private void Play(string clipName)
        {
            if (characterAnimation == null || string.IsNullOrWhiteSpace(clipName) || _activeClip == clipName) return;
            var state = characterAnimation[clipName];
            if (state == null) return;
            state.wrapMode = WrapMode.Loop;
            characterAnimation.Stop();
            state.time = 0f;
            characterAnimation.Play(clipName);
            _activeClip = clipName;
        }
    }
}
