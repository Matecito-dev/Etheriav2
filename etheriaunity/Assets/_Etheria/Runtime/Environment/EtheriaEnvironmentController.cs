using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Features.WorldMap;
using Etheria.Runtime.Features.WorldMap.Terrain;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using Etheria.Runtime.Audio;
using UnityEngine;
using UnityEngine.Rendering;

namespace Etheria.Runtime.WorldPresentation
{
    /// <summary>
    /// Village presentation controller. All visual objects are authored in the Village scene;
    /// this component only updates their lighting, material properties, particles and audio.
    /// </summary>
    [DisallowMultipleComponent]
    public sealed class EtheriaEnvironmentController : MonoBehaviour
    {
        [SerializeField] private Light sun;
        [SerializeField] private Light moonFill;
        [SerializeField] private Renderer moonVisual;
        [SerializeField] private ParticleSystem starEmitter;
        [SerializeField] private EtheriaSkyElementRig skyElementRig;
        [SerializeField] private Light stormFlashLight;
        [SerializeField] private Light[] torchLights = Array.Empty<Light>();
        [SerializeField] private ParticleSystem rainEmitter;
        [SerializeField] private ParticleSystem snowEmitter;
        [SerializeField] private ParticleSystem mistEmitter;
        [SerializeField] private AudioSource weatherAudioSource;
        [SerializeField] private AudioSource thunderAudioSource;
        [SerializeField] private Transform weatherAnchor;
        [SerializeField] private WorldTerrainApi terrainApi;
        [SerializeField] private EtheriaEnvironmentProfile dayNightProfile;
        [SerializeField] private EtheriaWeatherPreset[] weatherPresets = Array.Empty<EtheriaWeatherPreset>();
        [SerializeField] private Volume postProcessingVolume;
        [SerializeField] private GameObject volumetricEffectsRoot;
        [SerializeField, Min(0.1f)] private float weatherRefreshSeconds = 2f;

        private readonly List<WetMaterial> _wetMaterials = new List<WetMaterial>();
        private readonly List<Renderer> _windowRenderers = new List<Renderer>();
        private MaterialPropertyBlock _windowPropertyBlock;
        private MaterialPropertyBlock _wetPropertyBlock;
        private EtheriaApiClient _api;
        private CitySnapshotDto _city;
        private WorldTerrainManifestDto _manifest;
        private WorldWeatherSample _targetWeather;
        private WorldWeatherSample _currentWeather;
        private bool _hasWeather;
        private string _season = "SPRING";
        private float _nextWeatherSample;
        private float _transitionStarted;
        private float _stormFlashStrength;
        private bool _stormWasFlashing;
        private int _configureEpoch;
        private int _qualityLevel = -1;
        private int _qualityRevision = -1;
        private GameObject _weatherAudioOwner;
        private AudioClip _rainClip;
        private AudioClip _windClip;
        private AudioClip _thunderClip;
        private EtheriaWeatherPreset _activePreset;
        private float _daylight = 1f;
        private bool _originalFog;
        private FogMode _originalFogMode;
        private float _originalFogDensity;
        private Color _originalFogColor;
        private float _originalAmbientIntensity;
        private Color _originalAmbientSky;
        private Material _originalSkybox;

        public float Daylight => _daylight;
        public WorldWeatherSample CurrentWeather => _currentWeather;
        public string CurrentSeason => _season;

        private void Awake()
        {
            _windowPropertyBlock = new MaterialPropertyBlock();
            _wetPropertyBlock = new MaterialPropertyBlock();
            if (dayNightProfile == null)
                dayNightProfile = Resources.Load<EtheriaEnvironmentProfile>("EtheriaEnvironment/Profiles/DefaultDayNight");
            CacheWetMaterials();
            CacheWindowMaterials();
            CaptureTorchLights();
            _originalFog = RenderSettings.fog;
            _originalFogMode = RenderSettings.fogMode;
            _originalFogDensity = RenderSettings.fogDensity;
            _originalFogColor = RenderSettings.fogColor;
            _originalAmbientIntensity = RenderSettings.ambientIntensity;
            _originalAmbientSky = RenderSettings.ambientSkyColor;
            _originalSkybox = RenderSettings.skybox;
            var audioLibrary = EtheriaAudioManager.Instance != null ? EtheriaAudioManager.Instance.Library : null;
            if (audioLibrary == null) audioLibrary = Resources.Load<EtheriaAudioLibrary>("EtheriaAudioLibrary");
            _rainClip = audioLibrary != null ? audioLibrary.RainLoop : Resources.Load<AudioClip>("EtheriaAudio/ambience/rain-loop");
            _windClip = audioLibrary != null ? audioLibrary.WindLoop : Resources.Load<AudioClip>("EtheriaAudio/ambience/gentle-wind");
            _thunderClip = audioLibrary != null ? audioLibrary.ThunderAccent : Resources.Load<AudioClip>("EtheriaAudio/ambience/thunder-clap");
            SetEmitterActive(rainEmitter, false);
            SetEmitterActive(snowEmitter, false);
            SetEmitterActive(mistEmitter, false);
        }

        public void Configure(EtheriaApiClient api, CitySnapshotDto city)
        {
            _configureEpoch++;
            _api = api;
            _city = city;
            CacheWetMaterials();
            CacheWindowMaterials();
            _season = "SPRING";
            _hasWeather = false;
            _manifest = null;
            _activePreset = null;
            if (_api == null || city == null || string.IsNullOrWhiteSpace(city.worldId)) return;

            var epoch = _configureEpoch;
            _api.Get("/world/season?worldId=" + Uri.EscapeDataString(city.worldId), response =>
            {
                if (epoch != _configureEpoch || this == null || response == null || !response.IsSuccess) return;
                try
                {
                    var wrapper = JsonUtility.FromJson<WorldSeasonResponseDto>(response.Body);
                    if (wrapper?.season != null && string.Equals(wrapper.season.worldId, city.worldId, StringComparison.Ordinal))
                    {
                        var nextSeason = string.IsNullOrWhiteSpace(wrapper.season.currentSeason) ? "SPRING" : wrapper.season.currentSeason.ToUpperInvariant();
                        if (_season != nextSeason) { _season = nextSeason; _nextWeatherSample = 0f; }
                    }
                }
                catch (Exception) { }
            });

            if (terrainApi == null) terrainApi = GetComponent<WorldTerrainApi>();
            if (terrainApi == null)
            {
                Debug.LogWarning("La escena Village necesita un WorldTerrainApi de autoría para resolver el clima regional.", this);
                return;
            }
            terrainApi.Configure(api);
            terrainApi.LoadManifest(city.worldId, (manifest, error) =>
            {
                if (epoch != _configureEpoch || this == null || manifest == null) return;
                _manifest = manifest;
                LoadCityClimate(terrainApi, manifest, city, epoch);
            });
        }

        private void LoadCityClimate(WorldTerrainApi terrainApi, WorldTerrainManifestDto manifest,
            CitySnapshotDto city, int epoch)
        {
            var cell = WorldMapCoordinateMapper.StrategicToCell(city.posX, city.posY,
                manifest.cols, manifest.rows, manifest.width, manifest.height);
            var chunkX = cell.x / manifest.chunkCells;
            var chunkY = cell.y / manifest.chunkCells;
            terrainApi.LoadChunk(manifest, chunkX, chunkY, 1, (data, error) =>
            {
                if (epoch != _configureEpoch || this == null || data == null) return;
                var column = ClosestSample(data.SampleColumnCoordinates, cell.x);
                var row = ClosestSample(data.SampleRowCoordinates, cell.y);
                var index = data.SampleIndex(column, row);
                if (index < 0 || index >= data.SampleCount) return;
                var river = data.RiverFlow != null && index < data.RiverFlow.Length ? data.RiverFlow[index] / 255f : 0f;
                var lake = data.LakeMask != null && index < data.LakeMask.Length && data.LakeMask[index] > 0 ? 1f : 0f;
                _cachedBiome = data.BiomeCodes[index];
                _cachedMoisture = data.Moisture[index] / 255f;
                _cachedElevation = Ewc1TerrainMeshBuilder.QuantizeHeight(data.Heights[index]);
                _cachedHydrology = Mathf.Max(river, lake);
                _targetWeather = WorldMapWeatherModel.Sample(city.worldId, manifest.seed, city.posX, city.posY,
                    manifest.width, manifest.height, _cachedBiome, _cachedMoisture,
                    _cachedElevation, _cachedHydrology, _season,
                    EtheriaServerClock.UtcNowMilliseconds);
                _currentWeather = _targetWeather;
                _hasWeather = true;
                _transitionStarted = Time.unscaledTime;
                _nextWeatherSample = Time.unscaledTime + weatherRefreshSeconds;
                ApplyWeather(_currentWeather);
            });
        }

        private void Update()
        {
            _daylight = EtheriaEnvironmentCycle.Apply(sun, dayNightProfile);
            if (skyElementRig != null) skyElementRig.Apply(_daylight);
            else EtheriaEnvironmentCycle.ApplyCelestials(moonVisual, moonFill, starEmitter, _daylight);
            ApplyMoonAndTorches();
            if (QualitySettings.GetQualityLevel() != _qualityLevel || EtheriaGraphicsQuality.Revision != _qualityRevision) ApplyQuality();
            if (_api != null && _city != null && _manifest != null && Time.unscaledTime >= _nextWeatherSample)
            {
                _nextWeatherSample = Time.unscaledTime + weatherRefreshSeconds;
                RefreshWeather();
            }
            if (!_hasWeather) return;

            var amount = Mathf.Clamp01((Time.unscaledTime - _transitionStarted) / 7.5f);
            _currentWeather = WorldMapWeatherModel.Blend(_currentWeather, _targetWeather, amount);
            ApplyWeather(_currentWeather);
            UpdateStormFlash();
        }

        private void RefreshWeather()
        {
            if (_manifest == null || _city == null) return;
            var time = EtheriaServerClock.UtcNowMilliseconds;
            if (time >= _targetWeather.ValidUntilMs || !_hasWeather)
            {
                // EWC1 climate was loaded once from the exact city cell; resampling keeps the same
                // world/seed/region/time bucket as the World Map without another terrain request.
                _targetWeather = WorldMapWeatherModel.Sample(_city.worldId, _manifest.seed, _city.posX, _city.posY,
                    _manifest.width, _manifest.height, _cachedBiome, _cachedMoisture, _cachedElevation,
                    _cachedHydrology, _season, time);
                _transitionStarted = Time.unscaledTime;
            }
        }

        private byte _cachedBiome;
        private float _cachedMoisture = 0.5f;
        private float _cachedElevation;
        private float _cachedHydrology;

        private void ApplyMoonAndTorches()
        {
            if (moonFill != null) moonFill.intensity = Mathf.Lerp(0.16f, 0f, _daylight);
            var night = 1f - _daylight;
            var profile = EtheriaGraphicsQuality.Current;
            var lightLimit = profile == null ? torchLights.Length
                : profile.DynamicLightScale < 0.3f ? 1
                : profile.DynamicLightScale < 0.65f ? Mathf.Min(4, torchLights.Length) : torchLights.Length;
            for (var i = 0; i < torchLights.Length; i++)
            {
                var light = torchLights[i];
                if (light != null) light.intensity = i < lightLimit && light.enabled ? Mathf.Lerp(0f, 1.05f, night) : 0f;
            }
            ApplyWindowEmission(night);
        }

        private void ApplyWeather(WorldWeatherSample weather)
        {
            var roadNetwork = GetComponentInChildren<Etheria.Runtime.Features.Village.VillageRoadNetwork>(true);
            if (roadNetwork != null) roadNetwork.ApplyWeatherPresentation(Mathf.Max(weather.RainIntensity, weather.SnowIntensity), weather.Intensity);
            var preset = ResolvePreset(weather.Kind);
            _activePreset = preset;
            var quality = EtheriaGraphicsQuality.Current;
            var qualityParticles = quality != null ? quality.ParticleScale : 1f;
            var wetnessScale = quality != null ? quality.WetnessScale : 1f;
            var cloudScale = quality != null ? quality.CloudScale : 1f;
            var rain = preset != null ? preset.RainEmission * weather.RainIntensity * qualityParticles : 540f * weather.RainIntensity * qualityParticles;
            var snow = preset != null ? preset.SnowEmission * weather.SnowIntensity * qualityParticles : 220f * weather.SnowIntensity * qualityParticles;
            SetEmission(rainEmitter, rain, weather.RainIntensity);
            SetEmission(snowEmitter, snow, weather.SnowIntensity);
            SetEmission(mistEmitter, 40f * weather.FogIntensity * (quality != null ? quality.FogScale : 1f), weather.FogIntensity);
            SetWind(rainEmitter, weather.WindX, weather.WindZ, preset != null ? preset.WindSpeed : 1f);
            SetWind(snowEmitter, weather.WindX, weather.WindZ, preset != null ? preset.WindSpeed : 1f);
            SetWind(mistEmitter, weather.WindX, weather.WindZ, preset != null ? preset.WindSpeed : 1f);

            var wetness = Mathf.Clamp01(Mathf.Max(weather.RainIntensity, weather.SnowIntensity * 0.18f) * wetnessScale *
                                        (dayNightProfile != null ? dayNightProfile.WetnessResponse : 1f));
            ApplyWetness(wetness);
            var tint = preset != null ? preset.AmbientTint : Color.white;
            var ambient = dayNightProfile != null ? dayNightProfile.EvaluateAmbientColor(_daylight) : RenderSettings.ambientSkyColor;
            RenderSettings.ambientSkyColor = Color.Lerp(ambient, ambient * tint, Mathf.Clamp01(weather.CloudCover * 0.3f + weather.FogIntensity * 0.35f));
            var fogScale = EtheriaGraphicsQuality.Current != null ? EtheriaGraphicsQuality.Current.FogScale : 0.45f;
            RenderSettings.fog = weather.FogIntensity * fogScale > 0.03f;
            RenderSettings.fogMode = FogMode.ExponentialSquared;
            RenderSettings.fogDensity = Mathf.Lerp(0.00002f, 0.0011f, weather.FogIntensity * fogScale);
            RenderSettings.fogColor = Color.Lerp(ambient, tint, weather.FogIntensity * 0.5f);

            if (weatherAnchor != null)
            {
                var camera = Camera.main;
                if (camera != null) weatherAnchor.position = new Vector3(camera.transform.position.x, camera.transform.position.y + 25f, camera.transform.position.z);
                if (rainEmitter != null) rainEmitter.transform.position = weatherAnchor.position;
                if (snowEmitter != null) snowEmitter.transform.position = weatherAnchor.position;
                if (mistEmitter != null) mistEmitter.transform.position = weatherAnchor.position;
            }
            UpdateWeatherAudio(weather, cloudScale);
        }

        private void UpdateStormFlash()
        {
            if (stormFlashLight == null) return;
            _stormFlashStrength = EtheriaStormLightning.Sample(_currentWeather, EtheriaServerClock.UtcNowMilliseconds);
            var flashing = _stormFlashStrength > 0.12f;
            if (flashing && !_stormWasFlashing)
            {
                var audioManager = EtheriaAudioManager.Instance;
                if (thunderAudioSource != null && _thunderClip != null && (audioManager == null || audioManager.IsUnlocked))
                {
                    thunderAudioSource.clip = _thunderClip;
                    thunderAudioSource.volume = audioManager == null ? 0.65f : audioManager.GetBusVolume(EtheriaAudioBus.Ambience) * audioManager.MasterVolume * (audioManager.IsMuted ? 0f : 1f);
                    thunderAudioSource.Play();
                }
            }
            _stormWasFlashing = flashing;
            stormFlashLight.intensity = _stormFlashStrength;
            stormFlashLight.enabled = _stormFlashStrength > 0.02f;
        }

        private void UpdateWeatherAudio(WorldWeatherSample weather, float cloudScale)
        {
            if (weatherAudioSource == null) return;
            var audioManager = EtheriaAudioManager.Instance;
            var audioReady = audioManager == null || audioManager.IsUnlocked;
            var clip = weather.RainIntensity > 0.08f ? _rainClip : weather.CloudCover > 0.58f ? _windClip : null;
            if (clip != weatherAudioSource.clip || (audioReady && clip != null && !weatherAudioSource.isPlaying))
            {
                weatherAudioSource.Stop();
                weatherAudioSource.clip = clip;
                weatherAudioSource.loop = true;
                if (clip != null && audioReady) weatherAudioSource.Play();
            }
            var busGain = audioManager == null ? 1f : audioManager.GetBusVolume(EtheriaAudioBus.Ambience) * audioManager.MasterVolume;
            if (audioManager != null && audioManager.IsMuted) busGain = 0f;
            weatherAudioSource.volume = Mathf.Clamp01((weather.RainIntensity * 0.5f + weather.CloudCover * 0.12f) * cloudScale * busGain);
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

        private void ApplyQuality()
        {
            _qualityLevel = QualitySettings.GetQualityLevel();
            _qualityRevision = EtheriaGraphicsQuality.Revision;
            var profile = EtheriaGraphicsQuality.Current;
            var maxParticles = profile != null ? Mathf.RoundToInt(900f * profile.ParticleScale) : 260;
            SetParticleBudget(rainEmitter, maxParticles);
            SetParticleBudget(snowEmitter, Mathf.RoundToInt(maxParticles * 0.52f));
            SetParticleBudget(mistEmitter, Mathf.RoundToInt(maxParticles * 0.3f));
            if (profile == null || profile.DynamicLightScale < 0.5f)
            {
                if (moonFill != null) moonFill.shadows = LightShadows.None;
                if (stormFlashLight != null) stormFlashLight.shadows = LightShadows.None;
            }
            if (postProcessingVolume != null) postProcessingVolume.weight = profile != null ? profile.PostProcessingScale : 0f;
            var allowVolumetric = profile != null && profile.AllowVolumetricLight && Application.platform != RuntimePlatform.WebGLPlayer;
            if (volumetricEffectsRoot != null) volumetricEffectsRoot.SetActive(allowVolumetric);
        }

        private void CacheWetMaterials()
        {
            _wetMaterials.Clear();
            foreach (var renderer in GetComponentsInChildren<Renderer>(true))
            {
                if (renderer == null) continue;
                var materials = renderer.sharedMaterials;
                for (var i = 0; i < materials.Length; i++)
                {
                    var material = materials[i];
                    if (material == null || !material.HasProperty("_Smoothness")) continue;
                    _wetMaterials.Add(new WetMaterial(renderer, i, material.GetFloat("_Smoothness")));
                }
            }
        }

        private void CacheWindowMaterials()
        {
            _windowRenderers.Clear();
            foreach (var renderer in GetComponentsInChildren<Renderer>(true))
            {
                if (renderer == null) continue;
                foreach (var material in renderer.sharedMaterials)
                {
                    if (material != null && material.name.IndexOf("Etheria Warm Window", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        _windowRenderers.Add(renderer);
                        break;
                    }
                }
            }
        }

        private void ApplyWindowEmission(float night)
        {
            if (_windowRenderers.Count == 0) return;
            var propertyId = Shader.PropertyToID("_EmissionColor");
            if (_windowPropertyBlock == null) _windowPropertyBlock = new MaterialPropertyBlock();
            var block = _windowPropertyBlock;
            var glow = Color.Lerp(Color.black, new Color(1f, 0.42f, 0.09f) * 2.2f, Mathf.Clamp01(night));
            foreach (var renderer in _windowRenderers)
            {
                if (renderer == null) continue;
                renderer.GetPropertyBlock(block);
                block.SetColor(propertyId, glow);
                renderer.SetPropertyBlock(block);
                block.Clear();
            }
        }

        private void ApplyWetness(float wetness)
        {
            if (_wetPropertyBlock == null) _wetPropertyBlock = new MaterialPropertyBlock();
            var block = _wetPropertyBlock;
            foreach (var item in _wetMaterials)
            {
                if (item.Renderer == null) continue;
                item.Renderer.GetPropertyBlock(block, item.MaterialIndex);
                block.SetFloat("_Smoothness", Mathf.Lerp(item.BaseSmoothness, Mathf.Max(item.BaseSmoothness, 0.78f), wetness));
                block.SetFloat("_EtheriaWetness", wetness);
                item.Renderer.SetPropertyBlock(block, item.MaterialIndex);
                block.Clear();
            }
        }

        private void CaptureTorchLights()
        {
            foreach (var light in torchLights)
                if (light != null) light.enabled = true;
        }

        private static int ClosestSample(int[] coordinates, int value)
        {
            if (coordinates == null || coordinates.Length == 0) return 0;
            var index = Array.BinarySearch(coordinates, value);
            if (index >= 0) return index;
            index = ~index;
            if (index <= 0) return 0;
            if (index >= coordinates.Length) return coordinates.Length - 1;
            return value - coordinates[index - 1] <= coordinates[index] - value ? index - 1 : index;
        }

        private static void SetEmitterActive(ParticleSystem system, bool active)
        {
            if (system == null) return;
            if (active && !system.isPlaying) system.Play(true);
            else if (!active && system.isPlaying) system.Stop(true, ParticleSystemStopBehavior.StopEmittingAndClear);
        }

        private static void SetEmission(ParticleSystem system, float rate, float intensity)
        {
            if (system == null) return;
            var emission = system.emission;
            emission.rateOverTime = Mathf.Max(0f, rate);
            SetEmitterActive(system, intensity > 0.015f && rate > 0.1f);
        }

        private static void SetParticleBudget(ParticleSystem system, int maximum)
        {
            if (system == null) return;
            var main = system.main;
            main.maxParticles = Mathf.Clamp(maximum, 0, 1500);
        }

        private static void SetWind(ParticleSystem system, float windX, float windZ, float windSpeed)
        {
            if (system == null) return;
            var velocity = system.velocityOverLifetime;
            velocity.enabled = true;
            velocity.space = ParticleSystemSimulationSpace.World;
            velocity.x = windX * 2.8f * windSpeed;
            velocity.y = system == null ? 0f : -14f;
            velocity.z = windZ * 2.8f * windSpeed;
        }

        private sealed class WetMaterial
        {
            public readonly Renderer Renderer;
            public readonly int MaterialIndex;
            public readonly float BaseSmoothness;
            public WetMaterial(Renderer renderer, int index, float smoothness)
            { Renderer = renderer; MaterialIndex = index; BaseSmoothness = smoothness; }
        }

        private void OnDestroy()
        {
            RenderSettings.fog = _originalFog;
            RenderSettings.fogMode = _originalFogMode;
            RenderSettings.fogDensity = _originalFogDensity;
            RenderSettings.fogColor = _originalFogColor;
            RenderSettings.ambientIntensity = _originalAmbientIntensity;
            RenderSettings.ambientSkyColor = _originalAmbientSky;
            RenderSettings.skybox = _originalSkybox;
        }
    }
}
