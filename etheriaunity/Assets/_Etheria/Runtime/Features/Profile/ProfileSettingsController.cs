using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Audio;
using Etheria.Runtime.WorldPresentation;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Profile
{
    /// <summary>Own profile and local client preferences, backed by the existing account endpoints.</summary>
    public sealed class ProfileSettingsController : MonoBehaviour
    {
        private static readonly string[] Shapes = { "heater", "round", "kite", "banner" };
        private static readonly string[] Patterns = { "solid", "diagonal", "perPale", "perFess", "quartered", "chevron" };
        private static readonly string[] Symbols = { "wolf", "eagle", "dragon", "castle", "sword", "crown", "axe", "tree", "star" };
        private const string MasterVolumeKey = "etheria.audio.master";
        private const string MutedKey = "etheria.audio.muted";
        private const string QualityKey = "etheria.graphics.quality";
        private static readonly EtheriaAudioBus[] AudioBuses =
        {
            EtheriaAudioBus.Music, EtheriaAudioBus.Ambience, EtheriaAudioBus.Buildings,
            EtheriaAudioBus.Units, EtheriaAudioBus.Interface, EtheriaAudioBus.Combat
        };

        private EtheriaApiClient _api;
        private VisualElement _modal, _profilePage, _settingsPage, _heraldryPreview;
        private Label _status, _identity, _email, _city, _profileMeta, _profileStats, _heraldrySymbol, _heraldryDescription, _masterValue;
        private DropdownField _shape, _pattern, _symbol, _quality;
        private TextField _primaryColor, _secondaryColor;
        private Slider _masterVolume;
        private Toggle _mute;
        private readonly Dictionary<EtheriaAudioBus, Slider> _audioBusSliders = new Dictionary<EtheriaAudioBus, Slider>();
        private readonly Dictionary<EtheriaAudioBus, Label> _audioBusValues = new Dictionary<EtheriaAudioBus, Label>();
        private Button _saveHeraldry;
        private CitySnapshotDto _citySnapshot;
        private UserDto _user;
        private Action<string, bool> _globalStatus;
        private Action _modalChanged, _logout;
        private Action<UserDto> _playerUpdated;
        private string _page = "profile";
        private bool _isOpen, _mutationPending;
        private int _generation;

        public bool IsOpen => _isOpen;

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> globalStatus, Action modalChanged, Action logout, Action<UserDto> playerUpdated)
        {
            _api = api;
            _globalStatus = globalStatus;
            _modalChanged = modalChanged;
            _logout = logout;
            _playerUpdated = playerUpdated;
            _modal = root?.Q<VisualElement>("profile-settings-modal");
            _profilePage = root?.Q<VisualElement>("profile-settings-profile-page");
            _settingsPage = root?.Q<VisualElement>("profile-settings-settings-page");
            _heraldryPreview = root?.Q<VisualElement>("player-heraldry-preview");
            _status = root?.Q<Label>("profile-settings-status");
            _identity = root?.Q<Label>("player-profile-identity");
            _email = root?.Q<Label>("player-profile-email");
            _city = root?.Q<Label>("player-profile-city");
            _profileMeta = root?.Q<Label>("player-profile-meta");
            _profileStats = root?.Q<Label>("player-profile-stats");
            _heraldrySymbol = root?.Q<Label>("player-heraldry-symbol");
            _heraldryDescription = root?.Q<Label>("player-heraldry-description");
            _shape = root?.Q<DropdownField>("player-heraldry-shape");
            _pattern = root?.Q<DropdownField>("player-heraldry-pattern");
            _symbol = root?.Q<DropdownField>("player-heraldry-symbol-choice");
            _primaryColor = root?.Q<TextField>("player-heraldry-primary");
            _secondaryColor = root?.Q<TextField>("player-heraldry-secondary");
            _saveHeraldry = root?.Q<Button>("player-heraldry-save");
            _shape?.RegisterValueChangedCallback(_ => PreviewHeraldryFromFields());
            _pattern?.RegisterValueChangedCallback(_ => PreviewHeraldryFromFields());
            _symbol?.RegisterValueChangedCallback(_ => PreviewHeraldryFromFields());
            _primaryColor?.RegisterValueChangedCallback(_ => PreviewHeraldryFromFields());
            _secondaryColor?.RegisterValueChangedCallback(_ => PreviewHeraldryFromFields());
            _masterVolume = root?.Q<Slider>("settings-master-volume");
            _masterValue = root?.Q<Label>("settings-master-value");
            _mute = root?.Q<Toggle>("settings-mute-toggle");
            BindAudioBus(root, EtheriaAudioBus.Music, "settings-audio-music", "settings-audio-music-value");
            BindAudioBus(root, EtheriaAudioBus.Ambience, "settings-audio-ambience", "settings-audio-ambience-value");
            BindAudioBus(root, EtheriaAudioBus.Buildings, "settings-audio-buildings", "settings-audio-buildings-value");
            BindAudioBus(root, EtheriaAudioBus.Units, "settings-audio-units", "settings-audio-units-value");
            BindAudioBus(root, EtheriaAudioBus.Interface, "settings-audio-interface", "settings-audio-interface-value");
            BindAudioBus(root, EtheriaAudioBus.Combat, "settings-audio-combat", "settings-audio-combat-value");
            _quality = root?.Q<DropdownField>("settings-quality");

            SetChoices(_shape, Shapes);
            SetChoices(_pattern, Patterns);
            SetChoices(_symbol, Symbols);
            var qualityNames = new[] { "Performance", "Balanced", "Quality" };
            if (_quality != null)
            {
                _quality.choices = new List<string>(qualityNames);
                var saved = PlayerPrefs.GetInt(QualityKey, EtheriaGraphicsQuality.DefaultIndex);
                _quality.index = Mathf.Clamp(saved, 0, Math.Max(0, qualityNames.Length - 1));
                _quality.RegisterValueChangedCallback(evt => ApplyQuality(_quality.choices.IndexOf(evt.newValue)));
            }

            _masterVolume?.RegisterValueChangedCallback(evt => ApplyMasterVolume(evt.newValue));
            _mute?.RegisterValueChangedCallback(evt => ApplyMute(evt.newValue));
            _saveHeraldry?.RegisterCallback<ClickEvent>(_ => SaveHeraldry());
            root?.Q<Button>("close-profile-settings")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("profile-settings-tab-profile")?.RegisterCallback<ClickEvent>(_ => SelectPage("profile"));
            root?.Q<Button>("profile-settings-tab-settings")?.RegisterCallback<ClickEvent>(_ => SelectPage("settings"));
            root?.Q<Button>("profile-settings-refresh")?.RegisterCallback<ClickEvent>(_ => LoadProfile());
            root?.Q<Button>("profile-settings-logout")?.RegisterCallback<ClickEvent>(_ => _logout?.Invoke());
            LoadPreferences();
            Hide(_modal);
            SelectPage(_page);
        }

        public void Configure(CitySnapshotDto city, UserDto user)
        {
            var changed = _citySnapshot?.id != (city?.id ?? "") || _user?.id != (user?.id ?? "");
            _citySnapshot = city;
            _user = user;
            FillHeraldry(user?.heraldry);
            if (changed)
            {
                _generation++;
                if (_isOpen && _page == "profile") LoadProfile();
            }
        }

        public void Open(string page)
        {
            if (_citySnapshot == null || string.IsNullOrWhiteSpace(_citySnapshot.id))
            {
                _globalStatus?.Invoke("Primero hay que cargar una ciudad para abrir el perfil.", true);
                return;
            }
            _isOpen = true;
            Show(_modal);
            _modalChanged?.Invoke();
            SelectPage(page);
        }

        public void Close()
        {
            _isOpen = false;
            _generation++;
            Hide(_modal);
            _modalChanged?.Invoke();
        }

        public void ResetSession()
        {
            _generation++;
            _citySnapshot = null;
            _user = null;
            _mutationPending = false;
            Close();
        }

        private void SelectPage(string page)
        {
            _page = page == "settings" ? "settings" : "profile";
            SetVisible(_profilePage, _page == "profile");
            SetVisible(_settingsPage, _page == "settings");
            _modal?.Q<Button>("profile-settings-tab-profile")?.EnableInClassList("progression-tab-selected", _page == "profile");
            _modal?.Q<Button>("profile-settings-tab-settings")?.EnableInClassList("progression-tab-selected", _page == "settings");
            if (_isOpen && _page == "profile") LoadProfile();
        }

        private void LoadProfile()
        {
            if (!_isOpen || _citySnapshot == null || _api == null) return;
            var generation = ++_generation;
            SetStatus("Preparando tu perfil…", false);
            var cityId = Uri.EscapeDataString(_citySnapshot.id);
            _api.Get("/city/" + cityId + "/public", response =>
            {
                if (!_isOpen || generation != _generation) return;
                if (!response.IsSuccess)
                {
                    SetStatus("No se pudo cargar el perfil. " + Describe(response), true);
                    return;
                }
                try { RenderProfile(JsonUtility.FromJson<PublicPlayerProfileDto>(response.Body)); }
                catch (Exception exception) { Debug.LogException(exception); SetStatus("No pudimos cargar tu perfil. Volvé a intentarlo.", true); }
            });
        }

        private void RenderProfile(PublicPlayerProfileDto profile)
        {
            if (profile == null) { SetStatus("No encontramos el perfil de esta ciudad.", true); return; }
            SetText(_identity, Safe(profile.playerName, Safe(_user?.name, "Comandante")));
            SetText(_email, Safe(_user?.email, "Correo no disponible"));
            SetText(_city, Safe(profile.cityName, Safe(profile.name, "Ciudad")) + " · " + RaceName(profile.race));
            var alliance = string.IsNullOrWhiteSpace(profile.allianceName) ? "Sin alianza" : "[" + Safe(profile.allianceTag, "—") + "] " + Safe(profile.allianceName);
            SetText(_profileMeta, "Poder " + profile.power.ToString("N0", CultureInfo.CurrentCulture) + " · puesto " + (profile.rank > 0 ? "#" + profile.rank : "—") + " · " + alliance);
            var stats = profile.worldStats;
            SetText(_profileStats, stats == null
                ? "Estadísticas del mundo no disponibles para esta sesión."
                : "PvP " + stats.pvpWins + " victorias / " + stats.pvpLosses + " derrotas\n" +
                  "Defensa " + stats.defenseWins + " / " + stats.defenseLosses + " · PvE " + stats.pveWins + " victorias\n" +
                  "Comercio " + stats.caravansDelivered + " caravanas / " + stats.marketOffersAccepted + " ofertas\n" +
                  "Desarrollo " + stats.citiesFounded + " ciudades · " + stats.buildingLevelsGained + " niveles · " + stats.technologiesCompleted + " tecnologías");
            if (profile.heraldry != null && _user != null)
            {
                _user.heraldry = new PlayerHeraldryDto
                {
                    shape = profile.heraldry.shape, pattern = profile.heraldry.pattern, symbol = profile.heraldry.symbol,
                    primaryColor = profile.heraldry.primaryColor, secondaryColor = profile.heraldry.secondaryColor
                };
                FillHeraldry(_user.heraldry);
                _playerUpdated?.Invoke(_user);
            }
            SetStatus("Perfil y estadísticas de tu mundo.", false);
        }

        private void SaveHeraldry()
        {
            if (_mutationPending || _api == null || _user == null) return;
            var heraldry = new PlayerHeraldryDto
            {
                shape = ChoiceValue(_shape, Shapes, "heater"),
                pattern = ChoiceValue(_pattern, Patterns, "solid"),
                symbol = ChoiceValue(_symbol, Symbols, "wolf"),
                primaryColor = NormalizeColor(_primaryColor?.value, "#24472e"),
                secondaryColor = NormalizeColor(_secondaryColor?.value, "#be9a42")
            };
            _mutationPending = true;
            _saveHeraldry?.SetEnabled(false);
            SetStatus("Guardando el estandarte de la cuenta…", false);
            _api.PatchJson("/auth/heraldry", JsonUtility.ToJson(new PlayerHeraldryRequestDto { heraldry = heraldry }), response =>
            {
                _mutationPending = false;
                _saveHeraldry?.SetEnabled(true);
                if (!response.IsSuccess) { SetStatus("No se pudo guardar el estandarte. " + Describe(response), true); return; }
                try
                {
                    var data = JsonUtility.FromJson<PlayerHeraldryResponseDto>(response.Body);
                    _user.heraldry = heraldry;
                    if (data?.user != null)
                    {
                        _user.name = data.user.name;
                        _user.email = data.user.email;
                        _user.avatar = data.user.avatar;
                    }
                    FillHeraldry(heraldry);
                    _playerUpdated?.Invoke(_user);
                    SetStatus("Estandarte actualizado en la cuenta.", false);
                }
                catch (Exception exception) { Debug.LogException(exception); SetStatus("No pudimos actualizar el estandarte. Volvé a intentarlo.", true); }
            });
        }

        private void FillHeraldry(PlayerHeraldryDto heraldry)
        {
            if (heraldry == null) heraldry = new PlayerHeraldryDto { shape = "heater", pattern = "solid", symbol = "wolf", primaryColor = "#24472e", secondaryColor = "#be9a42" };
            SelectChoice(_shape, Shapes, heraldry.shape);
            SelectChoice(_pattern, Patterns, heraldry.pattern);
            SelectChoice(_symbol, Symbols, heraldry.symbol);
            SetText(_primaryColor, heraldry.primaryColor ?? "#24472e");
            SetText(_secondaryColor, heraldry.secondaryColor ?? "#be9a42");
            ApplyHeraldryPreview(heraldry);
        }

        private void ApplyHeraldryPreview(PlayerHeraldryDto heraldry)
        {
            if (_heraldryPreview == null) return;
            if (ColorUtility.TryParseHtmlString(heraldry.primaryColor, out var primary)) _heraldryPreview.style.backgroundColor = primary;
            if (ColorUtility.TryParseHtmlString(heraldry.secondaryColor, out var secondary)) _heraldryPreview.style.borderBottomColor = secondary;
            SetText(_heraldrySymbol, SymbolGlyph(heraldry.symbol));
            SetText(_heraldryDescription, ShapeName(heraldry.shape) + " · " + PatternName(heraldry.pattern) + " · " + SymbolName(heraldry.symbol));
        }

        private void PreviewHeraldryFromFields()
        {
            ApplyHeraldryPreview(new PlayerHeraldryDto
            {
                shape = ChoiceValue(_shape, Shapes, "heater"),
                pattern = ChoiceValue(_pattern, Patterns, "solid"),
                symbol = ChoiceValue(_symbol, Symbols, "wolf"),
                primaryColor = NormalizeColor(_primaryColor?.value, "#24472e"),
                secondaryColor = NormalizeColor(_secondaryColor?.value, "#be9a42")
            });
        }

        private void LoadPreferences()
        {
            var audio = EtheriaAudioManager.Instance;
            var master = audio != null ? audio.MasterVolume : PlayerPrefs.GetFloat(MasterVolumeKey, 0.8f);
            var muted = audio != null ? audio.IsMuted : PlayerPrefs.GetInt(MutedKey, 0) != 0;
            _masterVolume?.SetValueWithoutNotify(master);
            _mute?.SetValueWithoutNotify(muted);
            SetText(_masterValue, Mathf.RoundToInt(master * 100f) + "%");
            foreach (var bus in AudioBuses)
            {
                var value = audio != null ? audio.GetBusVolume(bus) : PlayerPrefs.GetFloat(BusPreferenceKey(bus), DefaultBusVolume(bus));
                if (_audioBusSliders.TryGetValue(bus, out var slider)) slider?.SetValueWithoutNotify(value);
                UpdateBusLabel(bus, value);
            }
            if (audio == null) AudioListener.volume = muted ? 0f : master;
        }

        private void ApplyMasterVolume(float value)
        {
            value = Mathf.Clamp01(value);
            var audio = EtheriaAudioManager.Instance;
            if (audio != null) audio.SetMasterVolume(value);
            else
            {
                PlayerPrefs.SetFloat(MasterVolumeKey, value);
                PlayerPrefs.Save();
            }
            SetText(_masterValue, Mathf.RoundToInt(value * 100f) + "%");
            if (audio == null) AudioListener.volume = _mute?.value == true ? 0f : value;
        }

        private void ApplyMute(bool muted)
        {
            var audio = EtheriaAudioManager.Instance;
            if (audio != null) audio.SetMuted(muted);
            else
            {
                PlayerPrefs.SetInt(MutedKey, muted ? 1 : 0);
                PlayerPrefs.Save();
                AudioListener.volume = muted ? 0f : PlayerPrefs.GetFloat(MasterVolumeKey, 0.8f);
            }
        }

        private void BindAudioBus(VisualElement root, EtheriaAudioBus bus, string sliderName, string valueName)
        {
            var slider = root?.Q<Slider>(sliderName);
            var value = root?.Q<Label>(valueName);
            _audioBusSliders[bus] = slider;
            _audioBusValues[bus] = value;
            slider?.RegisterValueChangedCallback(evt =>
            {
                var amount = Mathf.Clamp01(evt.newValue);
                var audio = EtheriaAudioManager.Instance;
                if (audio != null) audio.SetBusVolume(bus, amount);
                else
                {
                    PlayerPrefs.SetFloat(BusPreferenceKey(bus), amount);
                    PlayerPrefs.Save();
                }
                UpdateBusLabel(bus, amount);
            });
        }

        private void UpdateBusLabel(EtheriaAudioBus bus, float amount)
        {
            if (_audioBusValues.TryGetValue(bus, out var label)) SetText(label, Mathf.RoundToInt(amount * 100f) + "%");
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
                case EtheriaAudioBus.Music: return "etheria.audio.music";
                case EtheriaAudioBus.Ambience: return "etheria.audio.ambient";
                case EtheriaAudioBus.Buildings: return "etheria.audio.building";
                case EtheriaAudioBus.Units: return "etheria.audio.units";
                case EtheriaAudioBus.Interface: return "etheria.audio.ui";
                case EtheriaAudioBus.Combat: return "etheria.audio.combat";
                default: return "etheria.audio.unknown";
            }
        }

        private static void ApplyQuality(int index)
        {
            var count = QualitySettings.names?.Length ?? 0;
            if (count <= 0) return;
            EtheriaGraphicsQuality.ApplyIndex(Mathf.Clamp(index, 0, count - 1));
        }

        private static string SymbolGlyph(string symbol)
        {
            switch ((symbol ?? "").ToLowerInvariant())
            {
                case "wolf": return "🐺"; case "eagle": return "🦅"; case "dragon": return "🐉"; case "castle": return "♜";
                case "sword": return "⚔"; case "crown": return "♛"; case "axe": return "⚒"; case "tree": return "♣"; case "star": return "✦";
                default: return "E";
            }
        }

        private static string ShapeName(string value)
        {
            switch ((value ?? "").ToLowerInvariant())
            {
                case "heater": return "Escudo heater"; case "round": return "Escudo redondo"; case "kite": return "Escudo kite"; case "banner": return "Estandarte";
                default: return "Escudo";
            }
        }

        private static string PatternName(string value)
        {
            switch ((value ?? "").ToLowerInvariant())
            {
                case "solid": return "color liso"; case "diagonal": return "banda diagonal"; case "perpale": return "partido vertical";
                case "perfess": return "partido horizontal"; case "quartered": return "cuartelado"; case "chevron": return "chevron";
                default: return "patrón";
            }
        }

        private static string SymbolName(string value)
        {
            switch ((value ?? "").ToLowerInvariant())
            {
                case "wolf": return "lobo"; case "eagle": return "águila"; case "dragon": return "dragón"; case "castle": return "castillo";
                case "sword": return "espada"; case "crown": return "corona"; case "axe": return "hacha"; case "tree": return "árbol"; case "star": return "estrella";
                default: return "símbolo";
            }
        }

        private static string RaceName(string race)
        {
            switch ((race ?? "").ToUpperInvariant())
            {
                case "HUMAN": case "HUMANS": return "Humanos";
                case "ORC": case "ORCS": return "Orcos";
                case "ELF": case "ELVES": return "Elfos";
                case "UNDEAD": return "No muertos";
                default: return Safe(race, "Raza no disponible");
            }
        }

        private static string ChoiceValue(DropdownField field, string[] values, string fallback)
        {
            var index = field?.index ?? -1;
            return index >= 0 && index < values.Length ? values[index] : fallback;
        }

        private static void SelectChoice(DropdownField field, string[] values, string value)
        {
            if (field == null) return;
            var index = Array.IndexOf(values, value);
            field.index = index < 0 ? 0 : index;
        }

        private static void SetChoices(DropdownField field, string[] choices) { if (field != null) { field.choices = new List<string>(choices); field.index = 0; } }
        private void SetStatus(string text, bool error)
        {
            if (_status != null) _status.text = text ?? "";
            _globalStatus?.Invoke(text, error);
        }
        private static string NormalizeColor(string value, string fallback)
        {
            value = (value ?? "").Trim();
            if (!value.StartsWith("#", StringComparison.Ordinal)) value = "#" + value;
            return value.Length == 7 && ColorUtility.TryParseHtmlString(value, out _) ? value.ToLowerInvariant() : fallback;
        }
        private static string Safe(string value, string fallback = "—") => string.IsNullOrWhiteSpace(value) ? fallback : value.Trim();
        private static string Describe(ApiResponse response) => "No pudimos cargar el perfil. Revisá tu conexión e intentá de nuevo.";
        private static void SetText(Label label, string text) { if (label != null) label.text = text ?? ""; }
        private static void SetText(TextField field, string text) { if (field != null) field.value = text ?? ""; }
        private static void SetVisible(VisualElement element, bool visible) { if (element != null) element.style.display = visible ? DisplayStyle.Flex : DisplayStyle.None; }
        private static void Show(VisualElement element) { if (element != null) { element.RemoveFromClassList("hidden"); element.style.display = DisplayStyle.Flex; } }
        private static void Hide(VisualElement element) { if (element != null) { element.AddToClassList("hidden"); element.style.display = DisplayStyle.None; } }

    }
}
