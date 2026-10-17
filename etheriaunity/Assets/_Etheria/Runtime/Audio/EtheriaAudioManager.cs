using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace Etheria.Runtime.Audio
{
    /// <summary>
    /// Persistent game audio service. It owns the music/ambience loops and a small pooled set of
    /// one-shot sources, while the clip catalog and all channel levels remain editable in Unity.
    /// AudioMixer assets are optional; direct AudioSource channels work on every current target.
    /// </summary>
    [DisallowMultipleComponent]
    public sealed class EtheriaAudioManager : MonoBehaviour
    {
        private const string MasterVolumeKey = "etheria.audio.master";
        private const string MutedKey = "etheria.audio.muted";
        private const string BusPreferencePrefix = "etheria.audio.";

        [Header("Editable catalog")]
        [SerializeField] private EtheriaAudioLibrary library;
        [Header("Playback")]
        [SerializeField, Min(4)] private int oneShotVoiceCount = 12;
        [SerializeField, Min(0f)] private float musicGapMinSeconds = 30f;
        [SerializeField, Min(0f)] private float musicGapMaxSeconds = 90f;
        [SerializeField, Range(0f, 1f)] private float constructionLoopGain = 0.11f;

        private sealed class Voice
        {
            public AudioSource Source;
            public EtheriaAudioBus Bus;
            public float Gain;
            public int Sequence;
        }

        public static EtheriaAudioManager Instance { get; private set; }
        public bool IsUnlocked => _unlocked;

        private readonly List<Voice> _voices = new List<Voice>();
        private AudioSource _musicSource;
        private AudioSource _ambienceSource;
        private AudioSource _constructionLoopSource;
        private AudioListener _fallbackListener;
        private float _masterVolume = 0.8f;
        private bool _muted;
        private bool _unlocked;
        private bool _constructionActive;
        private bool _villageAmbienceActive;
        private float _nextMusicAt;
        private int _lastMusicTrack = -1;
        private int _voiceSequence;
        private bool _applicationPaused;

        public bool IsMuted => _muted;
        public float MasterVolume => _masterVolume;
        public EtheriaAudioLibrary Library => library;

        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.BeforeSceneLoad)]
        private static void EnsureAudioService()
        {
            if (Instance != null) return;
            var service = new GameObject("Etheria Audio");
            service.AddComponent<EtheriaAudioManager>();
        }

        private void Awake()
        {
            if (Instance != null && Instance != this)
            {
                Destroy(gameObject);
                return;
            }

            Instance = this;
            DontDestroyOnLoad(gameObject);
            if (library == null) library = Resources.Load<EtheriaAudioLibrary>("EtheriaAudioLibrary");
            if (library == null)
            {
                library = ScriptableObject.CreateInstance<EtheriaAudioLibrary>();
                library.hideFlags = HideFlags.HideAndDontSave;
                library.LoadFromResources();
            }
            LoadPreferences();
            CreateLoopSources();
            CreateOneShotPool();
            _fallbackListener = GetComponent<AudioListener>();
            if (_fallbackListener == null) _fallbackListener = gameObject.AddComponent<AudioListener>();
            ApplyVolumes();
            SyncListenerFallback();
        }

        private void OnEnable()
        {
            SceneManager.sceneLoaded += OnSceneLoaded;
            SceneManager.sceneUnloaded += OnSceneUnloaded;
        }

        private void Start()
        {
#if UNITY_WEBGL && !UNITY_EDITOR
            // Browsers require a user gesture before audio playback; the first UI click calls Unlock().
            return;
#else
            Unlock();
#endif
        }

        private void OnDisable()
        {
            SceneManager.sceneLoaded -= OnSceneLoaded;
            SceneManager.sceneUnloaded -= OnSceneUnloaded;
        }

        private void OnDestroy()
        {
            if (Instance == this) Instance = null;
        }

        private void Update()
        {
            if (!_unlocked || _musicSource == null || _musicSource.isPlaying) return;
            if (Time.realtimeSinceStartup >= _nextMusicAt) PlayNextTrack();
        }

        private void OnApplicationPause(bool paused)
        {
            _applicationPaused = paused;
            AudioListener.pause = _applicationPaused;
        }

        private void OnApplicationFocus(bool focused)
        {
            AudioListener.pause = _applicationPaused || !focused;
        }

        private void OnSceneLoaded(Scene scene, LoadSceneMode mode)
        {
            SyncListenerFallback();
            if (scene.name == "WorldMap") SetVillageAmbience(true);
            else if (scene.name == "Village") SetVillageAmbience(false);
        }

        private void OnSceneUnloaded(Scene scene)
        {
            SyncListenerFallback();
            if (scene.name == "WorldMap") SetVillageAmbience(false);
        }

        private void LoadPreferences()
        {
            _masterVolume = Mathf.Clamp01(PlayerPrefs.GetFloat(MasterVolumeKey, 0.8f));
            _muted = PlayerPrefs.GetInt(MutedKey, 0) != 0;
        }

        private void CreateLoopSources()
        {
            _musicSource = CreateSource("Music", loop: false, spatial: false);
            _ambienceSource = CreateSource("Village Ambience", loop: true, spatial: false);
            _constructionLoopSource = CreateSource("Construction Site", loop: true, spatial: true);
        }

        private void CreateOneShotPool()
        {
            _voices.Clear();
            var count = Mathf.Max(4, oneShotVoiceCount);
            for (var i = 0; i < count; i++)
            {
                var source = CreateSource("SFX Voice " + (i + 1), loop: false, spatial: false);
                _voices.Add(new Voice { Source = source });
            }
        }

        private AudioSource CreateSource(string sourceName, bool loop, bool spatial)
        {
            var sourceObject = new GameObject(sourceName);
            sourceObject.transform.SetParent(transform, false);
            var source = sourceObject.AddComponent<AudioSource>();
            source.playOnAwake = false;
            source.loop = loop;
            source.spatialBlend = spatial ? 1f : 0f;
            source.dopplerLevel = 0f;
            source.rolloffMode = AudioRolloffMode.Logarithmic;
            source.minDistance = 2f;
            source.maxDistance = 32f;
            source.volume = 0f;
            return source;
        }

        private void SyncListenerFallback()
        {
            if (_fallbackListener == null) return;
            var listeners = FindObjectsByType<AudioListener>(FindObjectsInactive.Exclude, FindObjectsSortMode.None);
            var anotherActiveListener = false;
            foreach (var listener in listeners)
            {
                if (listener != null && listener != _fallbackListener && listener.enabled && listener.gameObject.activeInHierarchy)
                {
                    anotherActiveListener = true;
                    break;
                }
            }
            _fallbackListener.enabled = !anotherActiveListener;
        }

        public void Unlock()
        {
            if (_unlocked) return;
            _unlocked = true;
            _nextMusicAt = Time.realtimeSinceStartup;
            if (_constructionActive) StartConstructionLoop();
            if (_villageAmbienceActive) StartVillageAmbience();
            PlayNextTrack();
        }

        public void PlayUiClick()
        {
            Unlock();
            PlayOneShot(EtheriaAudioBus.Interface, library != null ? library.InterfaceClick : null, 1f, Vector3.zero, false, false);
        }

        public void PlayGenericEffect(Vector3 worldPosition, bool spatial = true)
        {
            PlayOneShot(EtheriaAudioBus.Units, library != null ? library.GenericEffect : null, 0.7f, worldPosition, spatial, true);
        }

        public void PlayConstructionCue()
        {
            PlayOneShot(EtheriaAudioBus.Buildings, library != null ? library.ConstructionStarted : null, 1f, Vector3.zero, false, true);
        }

        public void PlayCombatCue()
        {
            PlayOneShot(EtheriaAudioBus.Combat, library != null ? library.BattleStarted : null, 1f, Vector3.zero, false, true);
        }

        public void PlayBuildingAccent(string buildingType, Vector3 worldPosition)
        {
            if (library == null) return;
            var clip = library.PickBuildingCue(buildingType);
            PlayOneShot(EtheriaAudioBus.Buildings, clip, 0.28f, worldPosition, true, true);
        }

        public void PlayConstructionAccent(string buildingType)
        {
            if (library == null) return;
            var clip = library.PickConstructionCue(buildingType);
            PlayOneShot(EtheriaAudioBus.Buildings, clip, 0.55f, Vector3.zero, false, true);
        }

        public void PlayUnitCue(AudioClip clip, Vector3 worldPosition, float gain = 1f)
        {
            PlayOneShot(EtheriaAudioBus.Units, clip, gain, worldPosition, true, true);
        }

        /// <summary>Enable the local stream ambience only for scenes that actually contain water.</summary>
        public void SetVillageAmbience(bool active)
        {
            _villageAmbienceActive = active;
            if (!active || library == null || library.VillageWaterLoop == null)
            {
                if (_ambienceSource != null) _ambienceSource.Stop();
                return;
            }
            if (_unlocked) StartVillageAmbience();
        }

        /// <summary>Call while a construction site is visible; the loop is quiet and positional.</summary>
        public void SetConstructionSite(bool active, Vector3 worldPosition)
        {
            _constructionActive = active;
            if (!active || library == null || library.ConstructionSiteLoop == null)
            {
                if (_constructionLoopSource != null) _constructionLoopSource.Stop();
                return;
            }
            _constructionLoopSource.transform.position = worldPosition;
            _constructionLoopSource.clip = library.ConstructionSiteLoop;
            _constructionLoopSource.volume = GetBusVolume(EtheriaAudioBus.Buildings) * constructionLoopGain;
            if (_unlocked && !_constructionLoopSource.isPlaying) _constructionLoopSource.Play();
        }

        public float GetBusVolume(EtheriaAudioBus bus)
        {
            var fallback = DefaultBusVolume(bus);
            return Mathf.Clamp01(PlayerPrefs.GetFloat(BusPreferenceKey(bus), fallback));
        }

        public void SetBusVolume(EtheriaAudioBus bus, float value)
        {
            value = Mathf.Clamp01(value);
            PlayerPrefs.SetFloat(BusPreferenceKey(bus), value);
            PlayerPrefs.Save();
            ApplyVolumes();
            if (bus == EtheriaAudioBus.Music && value > 0f && _unlocked && _musicSource != null && !_musicSource.isPlaying)
            {
                _nextMusicAt = Time.realtimeSinceStartup;
                PlayNextTrack();
            }
        }

        public void SetMasterVolume(float value)
        {
            _masterVolume = Mathf.Clamp01(value);
            PlayerPrefs.SetFloat(MasterVolumeKey, _masterVolume);
            PlayerPrefs.Save();
            ApplyVolumes();
        }

        public void SetMuted(bool muted)
        {
            _muted = muted;
            PlayerPrefs.SetInt(MutedKey, muted ? 1 : 0);
            PlayerPrefs.Save();
            ApplyVolumes();
        }

        private void StartVillageAmbience()
        {
            if (_ambienceSource == null || library == null || library.VillageWaterLoop == null) return;
            _ambienceSource.clip = library.VillageWaterLoop;
            _ambienceSource.loop = true;
            _ambienceSource.volume = GetBusVolume(EtheriaAudioBus.Ambience);
            if (!_ambienceSource.isPlaying && _ambienceSource.volume > 0f) _ambienceSource.Play();
        }

        private void StartConstructionLoop()
        {
            if (!_constructionActive || _constructionLoopSource == null || library == null || library.ConstructionSiteLoop == null) return;
            _constructionLoopSource.clip = library.ConstructionSiteLoop;
            _constructionLoopSource.volume = GetBusVolume(EtheriaAudioBus.Buildings) * constructionLoopGain;
            if (!_constructionLoopSource.isPlaying && _constructionLoopSource.volume > 0f) _constructionLoopSource.Play();
        }

        private void PlayNextTrack()
        {
            var tracks = library != null ? library.MusicTracks : Array.Empty<AudioClip>();
            if (_musicSource == null || tracks.Length == 0 || GetBusVolume(EtheriaAudioBus.Music) <= 0f)
            {
                _nextMusicAt = Time.realtimeSinceStartup + 5f;
                return;
            }

            var validCount = 0;
            foreach (var track in tracks)
                if (track != null) validCount++;
            if (validCount == 0)
            {
                _nextMusicAt = Time.realtimeSinceStartup + 10f;
                return;
            }

            var selectedIndex = UnityEngine.Random.Range(0, validCount);
            if (validCount > 1 && selectedIndex >= _lastMusicTrack) selectedIndex++;
            var selectedTrack = -1;
            for (var i = 0; i < tracks.Length; i++)
            {
                if (tracks[i] == null) continue;
                if (selectedIndex-- == 0)
                {
                    selectedTrack = i;
                    break;
                }
            }
            if (selectedTrack < 0) return;

            _lastMusicTrack = selectedTrack;
            var clip = tracks[selectedTrack];
            _musicSource.Stop();
            _musicSource.clip = clip;
            _musicSource.loop = false;
            _musicSource.volume = GetBusVolume(EtheriaAudioBus.Music);
            _musicSource.Play();
            var minGap = Mathf.Max(0f, musicGapMinSeconds);
            var maxGap = Mathf.Max(minGap, musicGapMaxSeconds);
            _nextMusicAt = Time.realtimeSinceStartup + clip.length + UnityEngine.Random.Range(minGap, maxGap);
        }

        private void PlayOneShot(EtheriaAudioBus bus, AudioClip clip, float gain, Vector3 position, bool spatial, bool randomizePitch)
        {
            if (clip == null || _muted || _masterVolume <= 0f || GetBusVolume(bus) <= 0f) return;
            var voice = FindAvailableVoice();
            if (voice == null) return;

            var source = voice.Source;
            source.Stop();
            source.clip = clip;
            source.loop = false;
            source.spatialBlend = spatial ? 1f : 0f;
            source.transform.position = spatial ? position : transform.position;
            source.volume = GetBusVolume(bus) * Mathf.Clamp01(gain);
            source.pitch = randomizePitch ? UnityEngine.Random.Range(0.94f, 1.06f) : 1f;
            voice.Bus = bus;
            voice.Gain = Mathf.Clamp01(gain);
            voice.Sequence = ++_voiceSequence;
            source.Play();
        }

        private Voice FindAvailableVoice()
        {
            Voice oldest = null;
            foreach (var voice in _voices)
            {
                if (voice.Source == null) continue;
                if (!voice.Source.isPlaying) return voice;
                if (oldest == null || voice.Sequence < oldest.Sequence) oldest = voice;
            }
            return oldest;
        }

        private void ApplyVolumes()
        {
            AudioListener.volume = _muted ? 0f : _masterVolume;
            if (_musicSource != null) _musicSource.volume = GetBusVolume(EtheriaAudioBus.Music);
            if (_ambienceSource != null) _ambienceSource.volume = GetBusVolume(EtheriaAudioBus.Ambience);
            if (_constructionLoopSource != null)
                _constructionLoopSource.volume = GetBusVolume(EtheriaAudioBus.Buildings) * constructionLoopGain;
            foreach (var voice in _voices)
                if (voice.Source != null && voice.Source.isPlaying)
                    voice.Source.volume = GetBusVolume(voice.Bus) * voice.Gain;
        }

        private static float DefaultBusVolume(EtheriaAudioBus bus)
        {
            switch (bus)
            {
                case EtheriaAudioBus.Music: return 0.5f;
                case EtheriaAudioBus.Ambience: return 0.3f;
                case EtheriaAudioBus.Buildings: return 0.45f;
                case EtheriaAudioBus.Units: return 0.45f;
                case EtheriaAudioBus.Interface: return 0.35f;
                case EtheriaAudioBus.Combat: return 0.45f;
                default: return 0.4f;
            }
        }

        private static string BusPreferenceKey(EtheriaAudioBus bus)
        {
            switch (bus)
            {
                case EtheriaAudioBus.Music: return BusPreferencePrefix + "music";
                case EtheriaAudioBus.Ambience: return BusPreferencePrefix + "ambient";
                case EtheriaAudioBus.Buildings: return BusPreferencePrefix + "building";
                case EtheriaAudioBus.Units: return BusPreferencePrefix + "units";
                case EtheriaAudioBus.Interface: return BusPreferencePrefix + "ui";
                case EtheriaAudioBus.Combat: return BusPreferencePrefix + "combat";
                default: return BusPreferencePrefix + "unknown";
            }
        }
    }
}
