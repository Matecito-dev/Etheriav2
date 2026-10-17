using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.WorldPresentation;
using UnityEngine.Rendering;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap
{
    [Serializable] public sealed class WorldSeasonResponseDto { public WorldSeasonDto season; }
    [Serializable] public sealed class WorldSeasonDto
    {
        public string id;
        public string worldId;
        public string currentSeason;
        public string nextSeason;
        public string phase;
        public float intensity;
        public string startedAt;
        public string peakAt;
        public string transitionAt;
        public string endsAt;
        public string updatedAt;
    }

    /// <summary>
    /// World-anchored, cosmetic weather for the strategic map. Climate snapshots are deterministic
    /// by world, EWC1 climate, 2 km region and 15-minute server-time bucket. It does not affect gameplay.
    /// </summary>
    [DisallowMultipleComponent]
    public sealed class WorldMapWeatherController : MonoBehaviour
    {
        private const float MinPrecipitationTileSize = 320f;
        private const float MaxPrecipitationTileSize = 4200f;
        private const float RefreshSeasonSeconds = 300f;

        [SerializeField] private WorldMapCameraController cameraController;
        [SerializeField] private WorldMapChunkStreamer terrainStreamer;
        [SerializeField] private Light sun;
        [SerializeField] private Renderer moonVisual;
        [SerializeField] private ParticleSystem starEmitter;
        [SerializeField] private EtheriaSkyElementRig skyElementRig;
        [SerializeField] private EtheriaEnvironmentProfile dayNightProfile;
        [SerializeField, Range(4, 48)] private int cloudModelCount = 48;
        [SerializeField, Range(80, 1800)] private int rainParticleBudget = 700;
        [SerializeField, Range(80, 1000)] private int snowParticleBudget = 420;
        [SerializeField] private bool animateWeather = true;
        [Header("Scene-authored weather objects")]
        [SerializeField] private Transform cloudRoot;
        [SerializeField] private ParticleSystem rainEmitter;
        [SerializeField] private ParticleSystem snowEmitter;
        [SerializeField] private ParticleSystem dustEmitter;
        [SerializeField] private Material cloudMaterial;
        [SerializeField] private Material rainParticleMaterial;
        [SerializeField] private Material snowParticleMaterial;
        [SerializeField] private Material dustParticleMaterial;
        [SerializeField] private EtheriaWeatherPreset[] weatherPresets = Array.Empty<EtheriaWeatherPreset>();
        [SerializeField] private Volume postProcessingVolume;
        [SerializeField] private GameObject volumetricEffectsRoot;

        private EtheriaApiClient _api;
        private WorldTerrainManifestDto _manifest;
        private string _worldId;
        private string _season = "SPRING";
        private string _activeKey = "";
        private int _configureEpoch;
        private float _nextSampleAt;
        private float _nextSeasonRefreshAt;
        private float _transitionStartedAt;
        private bool _hasSample;
        private WorldWeatherSample _current;
        private WorldWeatherSample _from;
        private WorldWeatherSample _target;
        private Vector2Int _precipitationTile = new Vector2Int(int.MinValue, int.MinValue);
        private float _lastPrecipitationTileSize = -1f;
        private float _lastPrecipitationVisualScale = -1f;
        private readonly List<CloudInstance> _clouds = new List<CloudInstance>();
        private ParticleSystem _rain;
        private ParticleSystem _snow;
        private ParticleSystem _dust;
        private Transform _cloudRoot;
        private Material _cloudMaterial;
        private Material _rainMaterial;
        private Material _snowMaterial;
        private Material _dustMaterial;
        private float _baseSunIntensity;
        private Color _baseSunColor;
        private bool _hasSun;
        private bool _hasCapturedEnvironment;
        private int _qualityLevel = -1;
        private int _qualityRevision = -1;
        private MaterialPropertyBlock _cloudPropertyBlock;
        private bool _originalFog;
        private FogMode _originalFogMode;
        private float _originalFogDensity;
        private Color _originalFogColor;
        private float _originalAmbientIntensity;
        private Color _originalAmbientSky;
        private Material _originalSkybox;
        private int _cloudRegionX = int.MinValue;
        private int _cloudRegionZ = int.MinValue;
        private float _cloudCenterX;
        private float _cloudCenterZ;
        private float _cloudTerrainElevation;
        private float _cloudHalfWidth = WorldMapWeatherModel.RegionSize * 0.55f;
        private float _cloudHalfDepth = WorldMapWeatherModel.RegionSize * 0.55f;
        private float _lastCloudFootprint = -1f;
        private float _cloudOpacity;

        public WorldWeatherSample Current => _current;
        public string CurrentSeason => _season;

        private void Awake()
        {
            if (_cloudPropertyBlock == null) _cloudPropertyBlock = new MaterialPropertyBlock();
        }

        public void Configure(EtheriaApiClient api, string worldId, WorldTerrainManifestDto manifest,
            WorldMapCameraController camera, WorldMapChunkStreamer terrain, Light directionalLight)
        {
            if (_cloudPropertyBlock == null) _cloudPropertyBlock = new MaterialPropertyBlock();
            _configureEpoch++;
            _api = api;
            _worldId = string.IsNullOrWhiteSpace(worldId) ? "default" : worldId;
            _manifest = manifest;
            cameraController = camera != null ? camera : cameraController;
            terrainStreamer = terrain != null ? terrain : terrainStreamer;
            sun = directionalLight != null ? directionalLight : sun;
            _season = "SPRING";
            _activeKey = "";
            _cloudRegionX = int.MinValue;
            _cloudRegionZ = int.MinValue;
            _cloudTerrainElevation = 0f;
            _lastCloudFootprint = -1f;
            _precipitationTile = new Vector2Int(int.MinValue, int.MinValue);
            _lastPrecipitationTileSize = -1f;
            _lastPrecipitationVisualScale = -1f;
            _hasSample = false;
            _nextSampleAt = 0f;
            _nextSeasonRefreshAt = Time.unscaledTime + RefreshSeasonSeconds;
            if (dayNightProfile == null)
                dayNightProfile = Resources.Load<EtheriaEnvironmentProfile>("EtheriaEnvironment/Profiles/DefaultDayNight");
            RestoreEnvironment();
            CaptureEnvironment();
            EnsureEffects();
            if (weatherPresets == null || weatherPresets.Length == 0)
                weatherPresets = Resources.LoadAll<EtheriaWeatherPreset>("EtheriaEnvironment/Weather");
            foreach (var cloud in _clouds)
                if (cloud.Transform != null) cloud.Transform.gameObject.SetActive(false);
            FetchSeason(_configureEpoch);
        }

        public void SetAuthoritativeServerTime(string isoTimestamp)
        {
            EtheriaServerClock.SynchronizeUtc(isoTimestamp);
        }

        private void Update()
        {
            if (_manifest == null || cameraController == null) return;
            if (QualitySettings.GetQualityLevel() != _qualityLevel || EtheriaGraphicsQuality.Revision != _qualityRevision) ApplyQualityBudget();
            if (_hasSample && _cloudRegionX != int.MinValue)
            {
                var footprint = CurrentCloudFootprint();
                if (_lastCloudFootprint <= 0f || Mathf.Abs(footprint / _lastCloudFootprint - 1f) >= 0.25f)
                    PlaceClouds(_cloudCenterX, _cloudCenterZ, _cloudRegionX, _cloudRegionZ, _cloudTerrainElevation);
            }
            var daylight = EtheriaEnvironmentCycle.Apply(sun, dayNightProfile);
            if (skyElementRig != null) skyElementRig.Apply(daylight);
            else EtheriaEnvironmentCycle.ApplyCelestials(moonVisual, null, starEmitter, daylight);
            if (!animateWeather) return;
            if (Time.unscaledTime >= _nextSeasonRefreshAt)
            {
                _nextSeasonRefreshAt = Time.unscaledTime + RefreshSeasonSeconds;
                FetchSeason(_configureEpoch);
            }
            if (Time.unscaledTime >= _nextSampleAt)
            {
                _nextSampleAt = Time.unscaledTime + 1f;
                SampleWeather();
            }
            if (!_hasSample) return;

            var now = ServerNowMs();
            var amount = Mathf.Clamp01((now - _transitionStartedAt) / (float)WorldMapWeatherModel.TransitionMs);
            _current = WorldMapWeatherModel.Blend(_from, _target, amount);
            daylight = EtheriaEnvironmentCycle.Apply(sun, dayNightProfile);
            if (skyElementRig != null) skyElementRig.Apply(daylight);
            else EtheriaEnvironmentCycle.ApplyCelestials(moonVisual, null, starEmitter, daylight);
            ApplyEffects(_current);
        }

        private void SampleWeather()
        {
            if (_manifest == null || terrainStreamer == null || cameraController == null) return;
            var target = cameraController.Target;
            var regionX = Mathf.FloorToInt((target.x + _manifest.width * 0.5f) / WorldMapWeatherModel.RegionSize);
            var regionZ = Mathf.FloorToInt((target.y + _manifest.height * 0.5f) / WorldMapWeatherModel.RegionSize);
            var sampleX = -_manifest.width * 0.5f + (regionX + 0.5f) * WorldMapWeatherModel.RegionSize;
            var sampleZ = -_manifest.height * 0.5f + (regionZ + 0.5f) * WorldMapWeatherModel.RegionSize;
            if (!terrainStreamer.TrySampleClimate(sampleX, sampleZ, out var biome, out var moisture, out var elevation, out var hydrology) &&
                !terrainStreamer.TrySampleClimate(target.x, target.y, out biome, out moisture, out elevation, out hydrology))
            {
                biome = 0;
                moisture = 0.5f;
                elevation = 0f;
                hydrology = 0f;
            }

            var now = ServerNowMs();
            var desired = WorldMapWeatherModel.Sample(_worldId, _manifest.seed, target.x, target.y,
                _manifest.width, _manifest.height, biome, moisture, elevation, hydrology, _season, now);
            var key = desired.RegionX + ":" + desired.RegionZ + ":" + desired.ValidFromMs + ":" + desired.Kind + ":" + _season;
            if (key != _activeKey)
            {
                _from = _hasSample ? _current : desired;
                _target = desired;
                _transitionStartedAt = now;
                _activeKey = key;
                PlaceClouds(-_manifest.width * 0.5f + (desired.RegionX + 0.5f) * WorldMapWeatherModel.RegionSize,
                    -_manifest.height * 0.5f + (desired.RegionZ + 0.5f) * WorldMapWeatherModel.RegionSize,
                    desired.RegionX, desired.RegionZ, elevation);
                _hasSample = true;
            }
            else
            {
                _target = desired;
                if (!_hasSample)
                {
                    _from = desired;
                    _current = desired;
                    _hasSample = true;
                }
            }

            var tileSize = CurrentPrecipitationTileSize();
            var tile = new Vector2Int(Mathf.FloorToInt(target.x / tileSize),
                Mathf.FloorToInt(target.y / tileSize));
            if (tile != _precipitationTile || Mathf.Abs(tileSize - _lastPrecipitationTileSize) > 1f)
            {
                _precipitationTile = tile;
                _lastPrecipitationTileSize = tileSize;
                var tileCenterX = (tile.x + 0.5f) * tileSize;
                var tileCenterZ = (tile.y + 0.5f) * tileSize;
                var altitude = Mathf.Max(2800f, elevation + 1200f);
                if (_rain != null) _rain.transform.position = new Vector3(tileCenterX, altitude, tileCenterZ);
                if (_snow != null) _snow.transform.position = new Vector3(tileCenterX, altitude + 250f, tileCenterZ);
                if (_dust != null) _dust.transform.position = new Vector3(tileCenterX, Mathf.Max(60f, elevation + 40f), tileCenterZ);
                SetEmitterArea(_rain, tileSize);
                SetEmitterArea(_snow, tileSize);
            }
        }

        private void FetchSeason(int epoch)
        {
            if (_api == null || string.IsNullOrWhiteSpace(_worldId)) return;
            _api.Get("/world/season?worldId=" + Uri.EscapeDataString(_worldId), response =>
            {
                if (this == null || epoch != _configureEpoch || response == null || !response.IsSuccess) return;
                try
                {
                    var payload = JsonUtility.FromJson<WorldSeasonResponseDto>(response.Body);
                    if (payload?.season == null || payload.season.worldId != _worldId || string.IsNullOrWhiteSpace(payload.season.currentSeason)) return;
                    var next = payload.season.currentSeason.ToUpperInvariant();
                    if (_season == next) return;
                    _season = next;
                    _activeKey = "";
                    _nextSampleAt = 0f;
                }
                catch (Exception) { /* Visual weather may continue with its deterministic spring fallback. */ }
            });
        }

        private void EnsureEffects()
        {
            if (_rain == rainEmitter && _snow == snowEmitter && _dust == dustEmitter && _cloudRoot == cloudRoot && _clouds.Count > 0) return;
            _rain = rainEmitter;
            _snow = snowEmitter;
            _dust = dustEmitter;
            _cloudRoot = cloudRoot;
            _cloudMaterial = cloudMaterial;
            _rainMaterial = rainParticleMaterial;
            _snowMaterial = snowParticleMaterial;
            _dustMaterial = dustParticleMaterial;
            CreateCloudModels();
            _qualityLevel = QualitySettings.GetQualityLevel();
            _qualityRevision = EtheriaGraphicsQuality.Revision;
            ConfigureAuthoredEmitter(_rain, _rainMaterial, ParticleSystemRenderMode.Stretch, rainParticleBudget, 2.2f);
            ConfigureAuthoredEmitter(_snow, _snowMaterial, ParticleSystemRenderMode.Billboard, snowParticleBudget, 1f);
            ConfigureAuthoredEmitter(_dust, _dustMaterial, ParticleSystemRenderMode.Billboard, 380, 1f);
            ApplyQualityBudget();
        }

        private static void ConfigureAuthoredEmitter(ParticleSystem system, Material material,
            ParticleSystemRenderMode mode, int maxParticles, float lengthScale)
        {
            if (system == null) return;
            var main = system.main;
            main.loop = true;
            main.playOnAwake = false;
            main.simulationSpace = ParticleSystemSimulationSpace.World;
            main.cullingMode = ParticleSystemCullingMode.AlwaysSimulate;
            main.maxParticles = maxParticles;
            main.useUnscaledTime = true;
            var emission = system.emission;
            emission.enabled = true;
            var shape = system.shape;
            shape.enabled = true;
            shape.shapeType = ParticleSystemShapeType.Box;
            shape.scale = new Vector3(MinPrecipitationTileSize * 1.25f, 1f, MinPrecipitationTileSize * 1.25f);
            var velocity = system.velocityOverLifetime;
            velocity.enabled = true;
            velocity.space = ParticleSystemSimulationSpace.World;
            var renderer = system.GetComponent<ParticleSystemRenderer>();
            if (renderer == null) return;
            renderer.renderMode = mode;
            if (material != null) renderer.sharedMaterial = material;
            renderer.sortMode = ParticleSystemSortMode.Distance;
            renderer.lengthScale = Mathf.Max(1f, lengthScale);
        }

        private void CreateCloudModels()
        {
            if (_cloudRoot == null) return;
            _clouds.Clear();
            for (var i = 0; i < _cloudRoot.childCount; i++)
            {
                var instance = _cloudRoot.GetChild(i);
                foreach (var renderer in instance.GetComponentsInChildren<Renderer>(true))
                {
                    renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;
                    renderer.receiveShadows = false;
                    if (_cloudMaterial != null) renderer.sharedMaterial = _cloudMaterial;
                }
                instance.gameObject.SetActive(false);
                _clouds.Add(new CloudInstance(instance, 0.72f + WorldMapWeatherModel.Random01("cloud-speed:" + i) * 0.56f,
                    WorldMapWeatherModel.Random01("cloud-phase:" + i) * 100f, instance.localScale));
            }
        }

        private void PlaceClouds(float centerX, float centerZ, int regionX, int regionZ, float terrainElevation)
        {
            var footprint = CurrentCloudFootprint();
            if (_cloudRegionX == regionX && _cloudRegionZ == regionZ && _lastCloudFootprint > 0f &&
                Mathf.Abs(footprint / _lastCloudFootprint - 1f) < 0.25f) return;
            _cloudRegionX = regionX;
            _cloudRegionZ = regionZ;
            _cloudCenterX = centerX;
            _cloudCenterZ = centerZ;
            _cloudTerrainElevation = terrainElevation;
            _lastCloudFootprint = footprint;
            var viewWidth = WorldMapWeatherModel.RegionSize;
            var viewDepth = WorldMapWeatherModel.RegionSize;
            if (cameraController != null && cameraController.TryGetViewport(out var bounds))
            {
                viewWidth = Mathf.Max(viewWidth, bounds.MaxX - bounds.MinX);
                viewDepth = Mathf.Max(viewDepth, bounds.MaxY - bounds.MinY);
            }
            else if (cameraController != null)
            {
                var halfSize = cameraController.OrthographicSize;
                var aspect = Mathf.Max(0.35f, (float)Screen.width / Mathf.Max(1, Screen.height));
                viewWidth = Mathf.Max(viewWidth, halfSize * aspect * 2f);
                viewDepth = Mathf.Max(viewDepth, halfSize * 2.8f);
            }
            _cloudHalfWidth = Mathf.Min(_manifest.width * 0.5f, Mathf.Max(WorldMapWeatherModel.RegionSize * 0.52f, viewWidth * 0.54f));
            _cloudHalfDepth = Mathf.Min(_manifest.height * 0.5f, Mathf.Max(WorldMapWeatherModel.RegionSize * 0.52f, viewDepth * 0.54f));
            _cloudCenterX = Mathf.Clamp(centerX, -_manifest.width * 0.5f + _cloudHalfWidth, _manifest.width * 0.5f - _cloudHalfWidth);
            _cloudCenterZ = Mathf.Clamp(centerZ, -_manifest.height * 0.5f + _cloudHalfDepth, _manifest.height * 0.5f - _cloudHalfDepth);
            var columns = Mathf.Max(1, Mathf.CeilToInt(Mathf.Sqrt(Mathf.Max(1, _clouds.Count) * _cloudHalfWidth / Mathf.Max(1f, _cloudHalfDepth))));
            var rows = Mathf.Max(1, Mathf.CeilToInt(_clouds.Count / (float)columns));
            var cellWidth = _cloudHalfWidth * 2f / columns;
            var cellDepth = _cloudHalfDepth * 2f / rows;
            var zoomScale = CloudZoomScale();
            var activeClouds = CurrentCloudLimit();
            for (var i = 0; i < _clouds.Count; i++)
            {
                var cloud = _clouds[i];
                var prefix = _worldId + ":" + _manifest.seed + ":cloud:" + regionX + ":" + regionZ + ":" + i;
                // Stratified, hash-jittered cells cover the visible map without following the camera each frame.
                var column = i % columns;
                var row = i / columns;
                var jitterX = (WorldMapWeatherModel.Random01(prefix + ":x") - 0.5f) * 0.7f;
                var jitterZ = (WorldMapWeatherModel.Random01(prefix + ":z") - 0.5f) * 0.7f;
                var x = -_cloudHalfWidth + (column + 0.5f + jitterX) * cellWidth;
                var z = -_cloudHalfDepth + (row + 0.5f + jitterZ) * cellDepth;
                var y = Mathf.Max(850f, terrainElevation + 700f) + WorldMapWeatherModel.Random01(prefix + ":y") * 500f;
                cloud.Transform.position = new Vector3(_cloudCenterX + x, y, _cloudCenterZ + z);
                cloud.Transform.rotation = Quaternion.Euler(0f, WorldMapWeatherModel.Random01(prefix + ":rotation") * 360f, 0f);
                cloud.Transform.localScale = cloud.BaseScale * zoomScale;
                cloud.Transform.gameObject.SetActive(i < activeClouds);
            }
        }

        private float CurrentCloudFootprint()
        {
            if (cameraController != null && cameraController.TryGetViewport(out var bounds))
                return Mathf.Max(1f, Mathf.Max(bounds.MaxX - bounds.MinX, bounds.MaxY - bounds.MinY));
            return cameraController != null ? Mathf.Max(1f, cameraController.OrthographicSize * 2f) : WorldMapWeatherModel.RegionSize;
        }

        private float CloudZoomScale()
        {
            var viewSize = cameraController != null ? cameraController.OrthographicSize : 4500f;
            return Mathf.Clamp(viewSize / 4500f, 0.75f, 8f);
        }

        private int CurrentCloudLimit()
        {
            var profile = EtheriaGraphicsQuality.Current;
            var scale = profile != null ? Mathf.Clamp01(profile.CloudScale) : QualityScale(_qualityLevel);
            var available = Mathf.Min(cloudModelCount, _clouds.Count);
            return Mathf.Clamp(Mathf.RoundToInt(available * scale), available > 0 ? 1 : 0, available);
        }

        private void ApplyEffects(WorldWeatherSample weather)
        {
            var preset = ResolvePreset(weather.Kind);
            var profile = EtheriaGraphicsQuality.Current;
            var particleScale = profile != null ? profile.ParticleScale : QualityScale(_qualityLevel);
            var fogScale = profile != null ? profile.FogScale : 0.45f;
            var windScale = preset != null ? preset.WindSpeed : 1f;
            var rainBase = preset != null ? preset.RainEmission : 145f;
            var snowBase = preset != null ? preset.SnowEmission : 42f;
            var precipitationScale = preset != null ? Mathf.Lerp(0.7f, 1.3f, preset.Precipitation) : 1f;
            var fog = weather.FogIntensity * (preset != null ? Mathf.Max(0.25f, preset.FogDensity) : 1f) * fogScale;
            var adjusted = weather;
            adjusted.FogIntensity = fog;
            if (preset != null) adjusted.CloudCover = Mathf.Lerp(weather.CloudCover, preset.CloudCoverage, 0.22f);
            SetEmission(_rain, rainBase * weather.RainIntensity * particleScale * precipitationScale, weather.RainIntensity);
            SetEmission(_snow, snowBase * weather.SnowIntensity * particleScale * precipitationScale, weather.SnowIntensity);
            SetEmission(_dust, 55f * weather.DustIntensity * particleScale * precipitationScale, weather.DustIntensity);
            SetVelocity(_rain, weather.WindX * 52f * windScale, -260f, weather.WindZ * 52f * windScale);
            SetVelocity(_snow, weather.WindX * 18f * windScale, -35f, weather.WindZ * 18f * windScale);
            SetVelocity(_dust, weather.WindX * 28f * windScale, 1.5f, weather.WindZ * 28f * windScale);
            // Small realistic streaks disappear at strategic zoom. Scale their
            // apparent size with the orthographic view while keeping particle
            // count bounded for mobile GPUs.
            var precipitationVisualScale = Mathf.Clamp(cameraController != null
                ? cameraController.OrthographicSize / 1000f : 2f, 2f, 10f);
            if (Mathf.Abs(precipitationVisualScale - _lastPrecipitationVisualScale) > 0.1f)
            {
                _lastPrecipitationVisualScale = precipitationVisualScale;
                SetParticleVisualScale(_rain, 0.22f, 2.2f, precipitationVisualScale);
                SetParticleVisualScale(_snow, 0.75f, 1f, precipitationVisualScale);
            }
            UpdateClouds(adjusted, Time.unscaledDeltaTime);

            var daylight = dayNightProfile != null ? dayNightProfile.EvaluateDaylight(EtheriaServerClock.LocalNow) : 1f;
            if (sun != null)
            {
                var shade = weather.CloudCover * (dayNightProfile != null ? dayNightProfile.CloudShadowStrength : 0.18f) + fog * 0.06f;
                var baseIntensity = dayNightProfile != null ? dayNightProfile.EvaluateSunIntensity(daylight) : _baseSunIntensity;
                var baseColor = dayNightProfile != null ? dayNightProfile.EvaluateSunColor(daylight, EtheriaServerClock.LocalNow) : _baseSunColor;
                sun.intensity = Mathf.Lerp(baseIntensity, Mathf.Max(baseIntensity * 0.78f, 0.2f), shade);
                sun.color = Color.Lerp(baseColor, new Color(0.79f, 0.84f, 0.91f), shade * 0.42f);
                var flash = EtheriaStormLightning.Sample(weather, ServerNowMs());
                sun.intensity += flash * 0.65f;
            }
            var ambientBase = dayNightProfile != null ? dayNightProfile.EvaluateAmbientIntensity(daylight) : _originalAmbientIntensity;
            RenderSettings.ambientIntensity = Mathf.Lerp(ambientBase, ambientBase * 0.9f, weather.CloudCover * 0.18f);
            RenderSettings.ambientSkyColor = Color.Lerp(_originalAmbientSky, new Color(0.59f, 0.68f, 0.77f), weather.CloudCover * 0.16f);
            RenderSettings.fog = fog > 0.03f || _originalFog;
            RenderSettings.fogMode = FogMode.ExponentialSquared;
            RenderSettings.fogDensity = Mathf.Lerp(_originalFogDensity, 0.00016f, fog);
            RenderSettings.fogColor = Color.Lerp(_originalFogColor, new Color(0.62f, 0.7f, 0.75f), fog);
        }

        private static void SetEmission(ParticleSystem system, float rate, float intensity)
        {
            if (system == null) return;
            var emission = system.emission;
            emission.rateOverTime = Mathf.Max(0f, rate);
            if (intensity > 0.01f)
            {
                if (!system.isPlaying) system.Play(true);
            }
            else if (system.isPlaying) system.Stop(true, ParticleSystemStopBehavior.StopEmitting);
        }

        private static void SetVelocity(ParticleSystem system, float x, float y, float z)
        {
            if (system == null) return;
            var velocity = system.velocityOverLifetime;
            velocity.x = x;
            velocity.y = y;
            velocity.z = z;
        }

        private float CurrentPrecipitationTileSize()
        {
            var viewSize = cameraController != null ? cameraController.OrthographicSize : MinPrecipitationTileSize;
            return Mathf.Clamp(viewSize * 0.35f, MinPrecipitationTileSize, MaxPrecipitationTileSize);
        }

        private static void SetEmitterArea(ParticleSystem system, float tileSize)
        {
            if (system == null) return;
            var shape = system.shape;
            shape.scale = new Vector3(tileSize * 1.25f, 1f, tileSize * 1.25f);
        }

        private static void SetParticleVisualScale(ParticleSystem system, float baseSize,
            float baseLengthScale, float scale)
        {
            if (system == null) return;
            var main = system.main;
            main.startSize = baseSize * scale;
            var renderer = system.GetComponent<ParticleSystemRenderer>();
            if (renderer != null) renderer.lengthScale = baseLengthScale * scale;
        }

        private void UpdateClouds(WorldWeatherSample weather, float deltaTime)
        {
            // The old 0.08 + coverage*0.43 alpha made clear-weather clouds
            // almost invisible at strategic zoom. Keep clear skies readable,
            // but make the weather layer perceptible across the normal map view.
            _cloudOpacity = Mathf.Lerp(_cloudOpacity, 0.20f + weather.CloudCover * 0.58f,
                1f - Mathf.Exp(-deltaTime * 1.8f));
            var cloudViewScale = CloudZoomScale();
            if (_cloudMaterial != null)
            {
                foreach (var cloud in _clouds)
                {
                    if (cloud.Transform == null || !cloud.Transform.gameObject.activeSelf) continue;
                    cloud.Transform.localScale = cloud.BaseScale * cloudViewScale;
                    foreach (var renderer in cloud.Transform.GetComponentsInChildren<Renderer>(true))
                    {
                        _cloudPropertyBlock.Clear();
                        renderer.GetPropertyBlock(_cloudPropertyBlock);
                        if (_cloudMaterial.HasProperty("_BaseColor"))
                        {
                            var color = _cloudMaterial.GetColor("_BaseColor");
                            color.a = _cloudOpacity;
                            _cloudPropertyBlock.SetColor("_BaseColor", color);
                        }
                        if (_cloudMaterial.HasProperty("_Color"))
                        {
                            var color = _cloudMaterial.GetColor("_Color");
                            color.a = _cloudOpacity;
                            _cloudPropertyBlock.SetColor("_Color", color);
                        }
                        renderer.SetPropertyBlock(_cloudPropertyBlock);
                    }
                }
            }
            var speed = 32f;
            foreach (var cloud in _clouds)
            {
                if (cloud.Transform == null || !cloud.Transform.gameObject.activeSelf) continue;
                var position = cloud.Transform.position;
                position.x += weather.WindX * speed * cloud.SpeedScale * deltaTime;
                position.z += weather.WindZ * speed * cloud.SpeedScale * deltaTime;
                position.x = Wrap(position.x, _cloudCenterX - _cloudHalfWidth, _cloudCenterX + _cloudHalfWidth);
                position.z = Wrap(position.z, _cloudCenterZ - _cloudHalfDepth, _cloudCenterZ + _cloudHalfDepth);
                cloud.Transform.position = position;
                cloud.Phase += deltaTime;
                cloud.Transform.rotation = Quaternion.Euler(0f, (cloud.Phase * 1.2f) % 360f, 0f);
            }
        }

        private static float Wrap(float value, float min, float max)
        {
            var width = Mathf.Max(1f, max - min);
            return (value - min + width) % width + min;
        }

        private EtheriaWeatherPreset ResolvePreset(WorldWeatherKind kind)
        {
            var target = kind == WorldWeatherKind.Rain ? EtheriaWeatherType.Rain
                : kind == WorldWeatherKind.Storm ? EtheriaWeatherType.Storm
                : kind == WorldWeatherKind.Snow ? EtheriaWeatherType.Snow
                : kind == WorldWeatherKind.Fog ? EtheriaWeatherType.Fog
                : kind == WorldWeatherKind.Sandstorm ? EtheriaWeatherType.Dust
                : kind == WorldWeatherKind.Cloudy ? EtheriaWeatherType.Cloudy : EtheriaWeatherType.Clear;
            foreach (var preset in weatherPresets)
                if (preset != null && preset.WeatherType == target) return preset;
            return null;
        }

        private void CaptureEnvironment()
        {
            _hasCapturedEnvironment = true;
            if (sun != null)
            {
                _hasSun = true;
                _baseSunIntensity = sun.intensity;
                _baseSunColor = sun.color;
            }
            _originalFog = RenderSettings.fog;
            _originalFogMode = RenderSettings.fogMode;
            _originalFogDensity = RenderSettings.fogDensity;
            _originalFogColor = RenderSettings.fogColor;
            _originalAmbientIntensity = RenderSettings.ambientIntensity;
            _originalAmbientSky = RenderSettings.ambientSkyColor;
            _originalSkybox = RenderSettings.skybox;
        }

        private long ServerNowMs() => EtheriaServerClock.UtcNowMilliseconds;

        private void ApplyQualityBudget()
        {
            _qualityLevel = QualitySettings.GetQualityLevel();
            var profile = EtheriaGraphicsQuality.Current;
            var cloudLimit = CurrentCloudLimit();
            for (var i = 0; i < _clouds.Count; i++)
                if (_clouds[i].Transform != null) _clouds[i].Transform.gameObject.SetActive(i < cloudLimit);
            var particleScale = profile != null ? profile.ParticleScale : QualityScale(_qualityLevel);
            SetMaxParticles(_rain, Mathf.Max(24, Mathf.RoundToInt(rainParticleBudget * particleScale)));
            SetMaxParticles(_snow, Mathf.Max(24, Mathf.RoundToInt(snowParticleBudget * particleScale)));
            SetMaxParticles(_dust, Mathf.Max(16, Mathf.RoundToInt(380 * particleScale)));
            if (postProcessingVolume != null) postProcessingVolume.weight = profile != null ? profile.PostProcessingScale : 0f;
            var allowVolumetric = profile != null && profile.AllowVolumetricLight && Application.platform != RuntimePlatform.WebGLPlayer;
            if (volumetricEffectsRoot != null) volumetricEffectsRoot.SetActive(allowVolumetric);
            if (sun != null && profile != null)
                sun.shadows = profile.ShadowScale < 0.25f ? LightShadows.None : profile.ShadowScale < 0.65f ? LightShadows.Hard : LightShadows.Soft;
        }

        private static float QualityScale(int quality) => quality <= 0 ? 0.45f : quality == 1 ? 0.72f : 1f;

        private static void SetMaxParticles(ParticleSystem system, int count)
        {
            if (system == null) return;
            var main = system.main;
            main.maxParticles = count;
        }

        private void RestoreEnvironment()
        {
            if (!_hasCapturedEnvironment) return;
            if (_hasSun && sun != null)
            {
                sun.intensity = _baseSunIntensity;
                sun.color = _baseSunColor;
            }
            RenderSettings.fog = _originalFog;
            RenderSettings.fogMode = _originalFogMode;
            RenderSettings.fogDensity = _originalFogDensity;
            RenderSettings.fogColor = _originalFogColor;
            RenderSettings.ambientIntensity = _originalAmbientIntensity;
            RenderSettings.ambientSkyColor = _originalAmbientSky;
            RenderSettings.skybox = _originalSkybox;
            _hasCapturedEnvironment = false;
        }

        private void OnDestroy()
        {
            _configureEpoch++;
            RestoreEnvironment();
        }

        private sealed class CloudInstance
        {
            public readonly Transform Transform;
            public readonly float SpeedScale;
            public readonly Vector3 BaseScale;
            public float Phase;
            public CloudInstance(Transform transform, float speedScale, float phase, Vector3 baseScale)
            {
                Transform = transform;
                SpeedScale = speedScale;
                Phase = phase;
                BaseScale = baseScale;
            }
        }
    }
}
