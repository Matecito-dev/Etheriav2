using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using Etheria.Runtime.Features.Village;
using Etheria.Runtime.Features.WorldMap;
using Etheria.Runtime.Features.Research;
using Etheria.Runtime.Features.Chat;
using Etheria.Runtime.Features.Communication;
using Etheria.Runtime.Features.Military;
using Etheria.Runtime.Features.Economy;
using Etheria.Runtime.Features.Alliance;
using Etheria.Runtime.Features.Progression;
using Etheria.Runtime.Features.Profile;
using Etheria.Runtime.Features.Hud;
using Etheria.Runtime.Audio;
using Etheria.Runtime.WorldPresentation;
using UnityEngine;
using UnityEngine.InputSystem;
using UnityEngine.UIElements;
using UnityEngine.SceneManagement;

namespace Etheria.Runtime.Bootstrap
{
    /// <summary>Coordinates the real auth → worlds/races → city bootstrap → initial snapshot flow.</summary>
    [RequireComponent(typeof(UIDocument))]
    public sealed class EtheriaAppController : MonoBehaviour
    {
        private EtheriaApiClient _api;
        private UIDocument _document;
        private VisualElement _root;
        private VisualElement _appRoot, _buildingPanel, _modalHost, _queueModal, _trainingModal, _trainingUnitList, _researchModal, _researchTechList, _buildModal, _buildOptionList, _worldMapTools;
        private VisualElement _buildQueueProgress, _trainingQueueProgress, _researchQueueProgress;
        private VisualElement _buildQueueList, _trainingQueueList, _researchQueueList;
        private VisualElement _welcomeScreen, _preGameBackdrop, _welcomeBackdrop, _loginBackdrop, _registerBackdrop, _worldBackdrop, _authScreen, _worldScreen, _raceForm, _cityScreen;
        private string _activeScreen = "";
        private VisualElement _welcomeLogo;
        private Label _status, _authFormTitle, _authFormEyebrow, _authSwitchCopy, _playerLabel, _cityLabel, _worldLabel, _raceLabel;
        private Label _goldValue, _woodValue, _stoneValue, _foodValue, _gemsValue;
        private Label _goldProduction, _woodProduction, _stoneProduction, _foodProduction;
        private Label _buildQueueValue, _trainingQueueValue, _researchQueueValue, _buildingTitle, _buildingLevel;
        private Label _buildQueueSlots, _trainingQueueSlots, _researchQueueSlots;
        private Label _trainingModalQueueState, _trainingSelectedTitle, _trainingOwnedCount, _trainingUnitStats, _trainingCountValue, _trainingCostPreview;
        private Label _researchModalQueueState, _researchSelectedTitle, _researchSelectedLevel, _researchSelectedDescription, _researchPrerequisites, _researchCostPreview;
        private Label _buildModalState, _buildSelectedTitle, _buildSelectedStatus, _buildPositionPreview, _buildCostPreview;
        private TextField _email, _password, _playerName, _registerCityName, _cityName;
        private Toggle _remember;
        private DropdownField _racePicker;
        private Button _submitAuth, _toggleAuth, _submitBootstrap;
        private Button _worldZoomIn, _worldZoomOut, _worldCenterHome, _trainingCountMinus, _trainingCountPlus, _startTraining, _startResearch, _startBuilding;
        private VisualTreeAsset _trainingUnitOptionTemplate, _researchTechOptionTemplate, _buildOptionTemplate, _worldCardTemplate, _worldCityOptionTemplate;
        private ScrollView _worldCards;
        private VisualElement _worldEmptyState, _worldMapContext;
        private Label _worldMapContextWorld;
        private bool _registerMode;
        private bool _queueModalOpen;
        private bool _trainingModalOpen;
        private bool _researchModalOpen;
        private bool _buildModalOpen;
        private bool _buildRequestPending;
        private string _activeCityId;
        private string _selectedTrainingUnit;
        private string _selectedTechId;
        private string _selectedBuildType;
        private TechsResponseDto _currentTechCatalog;
        private int _trainingCount = 1;
        private static readonly string[] TrainingUnitTypes = { "WARRIOR", "ARCHER", "PIKEMAN", "CROSSBOWMAN", "CAVALRY", "SPY", "SIEGE", "CATAPULT" };
        private float _nextQueueRefreshAt, _nextCityHudRefreshAt;
        private VillageBuildingSlot _selectedBuilding;
        private CitySnapshotDto _currentCitySnapshot;
        private readonly HashSet<string> _completionRefreshRequested = new HashSet<string>();
        private List<WorldDto> _worlds = new List<WorldDto>();
        private List<RaceDto> _races = new List<RaceDto>();
        private WorldDto _selectedWorld;
        private UserDto _player;
        private bool _sessionCheckInProgress;
        private bool _openLoginOnMissingSession;
        private VillageRuntimePresenter _villagePresenter;
        private CitySnapshotDto _pendingVillageCity;
        private bool _villageSceneLoading;
        private bool _worldMapSceneLoading;
        private string _activeGameView = "village";
        private WorldMapSceneController _worldMapController;
        private WorldMapSearchController _worldMapSearch;
        private CitySnapshotDto _pendingWorldMapCity;
        private bool _hasPendingChatCoordinate;
        private string _pendingChatCoordinateWorldId;
        private Vector2 _pendingChatCoordinate;
        private ChatDrawerController _chatDrawer;
        private MailReportsController _communications;
        private MilitaryOperationsController _military;
        private MarketController _market;
        private AllianceController _alliance;
        private ProgressionController _progression;
        private ProfileSettingsController _profileSettings;
        private HudWorldSystemsController _hudWorldSystems;
        private VisualElement _playerBanner;
        private VisualElement _playerBannerArt;
        private TextField _cityRenameField;
        private VisualElement _moreMenu;
        private VisualElement _goldCapacityFill, _woodCapacityFill, _stoneCapacityFill, _foodCapacityFill;
        private bool _cityRenamePending;
        private bool _citySnapshotRefreshPending;
        private ResourceSnapshotDto _resourceBaseline;
        private ProductionSnapshotDto _productionBaseline;
        private StorageSnapshotDto _storageBaseline;
        private DateTimeOffset _resourceBaselineAt;
        private IVisualElementScheduledItem _welcomeLogoFloatSchedule;
        private float _welcomeLogoFloatStartedAt;
        [Header("Welcome presentation")]
        [SerializeField, Range(0f, 16f)] private float _welcomeLogoFloatAmplitude = 6f;
        [SerializeField, Range(1.5f, 8f)] private float _welcomeLogoFloatPeriod = 3.6f;

        private void Awake()
        {
            _api = GetComponent<EtheriaApiClient>();
            _document = GetComponent<UIDocument>();
            _trainingUnitOptionTemplate = Resources.Load<VisualTreeAsset>("TrainingUnitOption");
            _researchTechOptionTemplate = Resources.Load<VisualTreeAsset>("ResearchTechOption");
            _buildOptionTemplate = Resources.Load<VisualTreeAsset>("BuildOption");
            _worldCardTemplate = Resources.Load<VisualTreeAsset>("WorldSelectionCard");
            _worldCityOptionTemplate = Resources.Load<VisualTreeAsset>("WorldCityOption");
        }

        private void OnEnable()
        {
            if (_document == null || _document.rootVisualElement == null) return;
            _welcomeLogoFloatSchedule?.Pause();
            _root = _document.rootVisualElement;
            _root.UnregisterCallback<GeometryChangedEvent>(OnUiGeometryChanged);
            _root.RegisterCallback<GeometryChangedEvent>(OnUiGeometryChanged);
            _root.UnregisterCallback<ClickEvent>(OnAnyUiClick, TrickleDown.TrickleDown);
            _root.RegisterCallback<ClickEvent>(OnAnyUiClick, TrickleDown.TrickleDown);
            BindElements();
            ApplyHudOrientationClass();
            if (_chatDrawer == null) _chatDrawer = GetComponent<ChatDrawerController>() ?? gameObject.AddComponent<ChatDrawerController>();
            _chatDrawer.Initialize(_api, _root);
            _chatDrawer.RealtimeMessageReceived -= OnRealtimeMessageReceived;
            _chatDrawer.RealtimeMessageReceived += OnRealtimeMessageReceived;
            _chatDrawer.SetCoordinateProvider(GetVisibleMapCenter);
            _chatDrawer.SharedCoordinateSelected -= OnSharedChatCoordinateSelected;
            _chatDrawer.SharedCoordinateSelected += OnSharedChatCoordinateSelected;
            if (_worldMapSearch == null) _worldMapSearch = GetComponent<WorldMapSearchController>() ?? gameObject.AddComponent<WorldMapSearchController>();
            _worldMapSearch.Initialize(_api, _root, SetStatus,
                (x, y) => _worldMapController?.CenterOnStrategic(x, y), GetVisibleMapCenter);
            if (_communications == null) _communications = GetComponent<MailReportsController>() ?? gameObject.AddComponent<MailReportsController>();
            _communications.Initialize(_api, _root, SetStatus, RefreshModalHost);
            if (_military == null) _military = GetComponent<MilitaryOperationsController>() ?? gameObject.AddComponent<MilitaryOperationsController>();
            _military.Initialize(_api, _root, SetStatus, RefreshModalHost, () => { if (!string.IsNullOrWhiteSpace(_activeCityId)) LoadCity(_activeCityId); }, OpenTrainingModal);
            if (_market == null) _market = GetComponent<MarketController>() ?? gameObject.AddComponent<MarketController>();
            _market.Initialize(_api, _root, SetStatus, RefreshModalHost, () => { if (!string.IsNullOrWhiteSpace(_activeCityId)) LoadCity(_activeCityId); });
            if (_alliance == null) _alliance = GetComponent<AllianceController>() ?? gameObject.AddComponent<AllianceController>();
            _alliance.Initialize(_api, _root, SetStatus, RefreshModalHost, () => { if (!string.IsNullOrWhiteSpace(_activeCityId)) LoadCity(_activeCityId); });
            if (_progression == null) _progression = GetComponent<ProgressionController>() ?? gameObject.AddComponent<ProgressionController>();
            _progression.Initialize(_api, _root, SetStatus, RefreshModalHost, () => { if (!string.IsNullOrWhiteSpace(_activeCityId)) LoadCity(_activeCityId); });
            if (_profileSettings == null) _profileSettings = GetComponent<ProfileSettingsController>() ?? gameObject.AddComponent<ProfileSettingsController>();
            _profileSettings.Initialize(_api, _root, SetStatus, RefreshModalHost, Logout, OnPlayerProfileUpdated);
            if (_hudWorldSystems == null) _hudWorldSystems = GetComponent<HudWorldSystemsController>() ?? gameObject.AddComponent<HudWorldSystemsController>();
            _hudWorldSystems.Initialize(_api, _root, SetStatus, RefreshModalHost, () => RefreshCurrentCitySnapshot(false), OnHudActivitySelected);
            BindEvents();
            SetAuthMode(false);
            ShowScreen("welcome");
            _api.Get("/health", response =>
            {
                if (!response.IsSuccess)
                {
                    SetStatus("No pudimos conectar. Revisá tu conexión e intentá de nuevo.", true);
                    return;
                }
                SetStatus("", false);
            });
        }

        private void OnDisable()
        {
            _welcomeLogoFloatSchedule?.Pause();
            if (_root != null) _root.UnregisterCallback<GeometryChangedEvent>(OnUiGeometryChanged);
            if (_root != null) _root.UnregisterCallback<ClickEvent>(OnAnyUiClick, TrickleDown.TrickleDown);
        }

        private void OnUiGeometryChanged(GeometryChangedEvent evt) => ApplyHudOrientationClass();

        private void ApplyHudOrientationClass()
        {
            if (_root == null || _appRoot == null) return;
            var width = _root.resolvedStyle.width;
            var height = _root.resolvedStyle.height;
            if (width <= 0f || height <= 0f) return;
            _appRoot.EnableInClassList("hud-portrait", height > width);
        }

        private static void OnAnyUiClick(ClickEvent evt)
        {
            var target = evt.target as VisualElement;
            var button = target as Button ?? target?.GetFirstAncestorOfType<Button>();
            if (button == null || !button.enabledSelf) return;
            EtheriaAudioManager.Instance?.PlayUiClick();
        }

        private void BindElements()
        {
            // UIDocument.rootVisualElement is only the panel host. The authored UXML
            // app-root owns the opaque screen background and must receive game-mode
            // so its background becomes transparent over the 3D game camera.
            _appRoot = _root.Q<VisualElement>(className: "app-root");
            if (_appRoot == null)
            {
                _appRoot = _root;
                _appRoot.AddToClassList("app-root");
            }
            _welcomeScreen = _root.Q<VisualElement>("welcome-screen");
            _welcomeLogo = _root.Q<VisualElement>(className: "welcome-logo");
            if (_welcomeLogo != null)
            {
                _welcomeLogoFloatStartedAt = Time.unscaledTime;
                _welcomeLogoFloatSchedule = _welcomeLogo.schedule.Execute(AnimateWelcomeLogo).Every(16);
                _welcomeLogoFloatSchedule.Pause();
            }
            _preGameBackdrop = _root.Q<VisualElement>("pre-game-backdrop");
            _welcomeBackdrop = _root.Q<VisualElement>("welcome-backdrop");
            _loginBackdrop = _root.Q<VisualElement>("login-backdrop");
            _registerBackdrop = _root.Q<VisualElement>("register-backdrop");
            _worldBackdrop = _root.Q<VisualElement>("world-selection-backdrop");
            _authScreen = _root.Q<VisualElement>("auth-screen");
            _worldScreen = _root.Q<VisualElement>("world-screen");
            _raceForm = _root.Q<VisualElement>("race-form");
            _cityScreen = _root.Q<VisualElement>("city-screen");
            _status = _root.Q<Label>("status-label");
            _email = _root.Q<TextField>("email-field");
            _password = _root.Q<TextField>("password-field");
            if (_password != null)
            {
                _password.maskChar = '*';
                _password.isPasswordField = true;
            }
            _playerName = _root.Q<TextField>("player-name-field");
            _registerCityName = _root.Q<TextField>("city-name-register");
            _cityName = _root.Q<TextField>("city-name-bootstrap");
            _remember = _root.Q<Toggle>("remember-toggle");
            _submitAuth = _root.Q<Button>("submit-auth");
            _toggleAuth = _root.Q<Button>("toggle-auth-mode");
            _authFormTitle = _root.Q<Label>("auth-form-title");
            _authFormEyebrow = _root.Q<Label>("auth-form-eyebrow");
            _authSwitchCopy = _root.Q<Label>("auth-switch-copy");
            _worldCards = _root.Q<ScrollView>("world-cards");
            _worldEmptyState = _root.Q<VisualElement>("world-empty-state");
            _worldMapContext = _root.Q<VisualElement>("world-map-context");
            _worldMapContextWorld = _root.Q<Label>("world-map-context-world");
            _racePicker = _root.Q<DropdownField>("race-picker");
            _submitBootstrap = _root.Q<Button>("submit-bootstrap");
            _playerLabel = _root.Q<Label>("player-value");
            _playerBanner = _root.Q<VisualElement>("player-banner");
            _playerBannerArt = _root.Q<VisualElement>("player-banner-art");
            _cityLabel = _root.Q<Label>("city-value");
            _cityRenameField = _root.Q<TextField>("city-rename-field");
            _moreMenu = _root.Q<VisualElement>("more-menu");
            _worldLabel = _root.Q<Label>("world-value");
            _raceLabel = _root.Q<Label>("race-value");
            _goldValue = _root.Q<Label>("gold-value");
            _woodValue = _root.Q<Label>("wood-value");
            _stoneValue = _root.Q<Label>("stone-value");
            _foodValue = _root.Q<Label>("food-value");
            _gemsValue = _root.Q<Label>("gems-value");
            _goldProduction = _root.Q<Label>("gold-production");
            _woodProduction = _root.Q<Label>("wood-production");
            _stoneProduction = _root.Q<Label>("stone-production");
            _foodProduction = _root.Q<Label>("food-production");
            _goldCapacityFill = _root.Q<VisualElement>("gold-capacity-fill");
            _woodCapacityFill = _root.Q<VisualElement>("wood-capacity-fill");
            _stoneCapacityFill = _root.Q<VisualElement>("stone-capacity-fill");
            _foodCapacityFill = _root.Q<VisualElement>("food-capacity-fill");
            _buildQueueValue = _root.Q<Label>("build-queue-value");
            _trainingQueueValue = _root.Q<Label>("training-queue-value");
            _researchQueueValue = _root.Q<Label>("research-queue-value");
            _buildQueueProgress = _root.Q<VisualElement>("build-queue-progress");
            _trainingQueueProgress = _root.Q<VisualElement>("training-queue-progress");
            _researchQueueProgress = _root.Q<VisualElement>("research-queue-progress");
            _buildingPanel = _root.Q<VisualElement>("building-panel");
            _modalHost = _root.Q<VisualElement>("modal-host");
            _queueModal = _root.Q<VisualElement>("queue-modal");
            _trainingModal = _root.Q<VisualElement>("training-modal");
            _researchModal = _root.Q<VisualElement>("research-modal");
            _buildModal = _root.Q<VisualElement>("build-modal");
            _trainingUnitList = _root.Q<ScrollView>("training-unit-list");
            _researchTechList = _root.Q<ScrollView>("research-tech-list");
            _buildOptionList = _root.Q<ScrollView>("build-option-list");
            _trainingModalQueueState = _root.Q<Label>("training-modal-queue-state");
            _trainingSelectedTitle = _root.Q<Label>("training-selected-title");
            _trainingOwnedCount = _root.Q<Label>("training-owned-count");
            _trainingUnitStats = _root.Q<Label>("training-unit-stats");
            _trainingCountValue = _root.Q<Label>("training-count-value");
            _trainingCostPreview = _root.Q<Label>("training-cost-preview");
            _trainingCountMinus = _root.Q<Button>("training-count-minus");
            _trainingCountPlus = _root.Q<Button>("training-count-plus");
            _startTraining = _root.Q<Button>("start-training");
            _researchModalQueueState = _root.Q<Label>("research-modal-queue-state");
            _researchSelectedTitle = _root.Q<Label>("research-selected-title");
            _researchSelectedLevel = _root.Q<Label>("research-selected-level");
            _researchSelectedDescription = _root.Q<Label>("research-selected-description");
            _researchPrerequisites = _root.Q<Label>("research-prerequisites");
            _researchCostPreview = _root.Q<Label>("research-cost-preview");
            _startResearch = _root.Q<Button>("start-research");
            _buildModalState = _root.Q<Label>("build-modal-state");
            _buildSelectedTitle = _root.Q<Label>("build-selected-title");
            _buildSelectedStatus = _root.Q<Label>("build-selected-status");
            _buildPositionPreview = _root.Q<Label>("build-position-preview");
            _buildCostPreview = _root.Q<Label>("build-cost-preview");
            _startBuilding = _root.Q<Button>("start-building");
            _worldMapTools = _root.Q<VisualElement>("world-map-tools");
            _worldZoomIn = _root.Q<Button>("world-zoom-in");
            _worldZoomOut = _root.Q<Button>("world-zoom-out");
            _worldCenterHome = _root.Q<Button>("world-center-home");
            _buildQueueList = _root.Q<VisualElement>("build-queue-list");
            _trainingQueueList = _root.Q<VisualElement>("training-queue-list");
            _researchQueueList = _root.Q<VisualElement>("research-queue-list");
            _buildQueueSlots = _root.Q<Label>("build-queue-slots");
            _trainingQueueSlots = _root.Q<Label>("training-queue-slots");
            _researchQueueSlots = _root.Q<Label>("research-queue-slots");
            _buildingTitle = _root.Q<Label>("building-title");
            _buildingLevel = _root.Q<Label>("building-level");
        }

        private void BindEvents()
        {
            _root.Q<Button>("welcome-play").clicked += StartPlaying;
            _root.Q<Button>("auth-back-welcome").clicked += ShowWelcome;
            _submitAuth.clicked += SubmitAuth;
            _toggleAuth.clicked += ToggleAuthMode;
            _submitBootstrap.clicked += SubmitBootstrap;
            _root.Q<Button>("logout-world").clicked += Logout;
            _root.Q<Button>("refresh-worlds").clicked += LoadWorlds;
            _root.Q<Button>("world-empty-refresh").clicked += LoadWorlds;
            _root.Q<Button>("logout-city").clicked += Logout;
            _root.Q<Button>("cancel-bootstrap").clicked += () => _raceForm.style.display = DisplayStyle.None;
            _root.Q<Button>("close-building-panel").clicked += CloseBuildingPanel;
            _root.Q<Button>("upgrade-building").clicked += UpgradeSelectedBuilding;
            _root.Q<VisualElement>("queue-strip").RegisterCallback<ClickEvent>(_ => OpenQueueModal());
            _root.Q<Button>("close-queue-modal").clicked += CloseQueueModal;
            _root.Q<Button>("nav-village").clicked += ShowVillageView;
            _root.Q<Button>("nav-world").clicked += ShowWorldMapView;
            _root.Q<Button>("nav-alliance").clicked += OpenAlliance;
            _root.Q<Button>("close-training-modal").clicked += CloseTrainingModal;
            _root.Q<Button>("close-military-modal").clicked += () => _military?.Close();
            _root.Q<Button>("close-research-modal").clicked += CloseResearchModal;
            _root.Q<Button>("open-research-modal").clicked += OpenResearchModal;
            _root.Q<Button>("close-build-modal").clicked += CloseBuildModal;
            _root.Q<Button>("open-build-modal").clicked += OpenBuildModal;
            _root.Q<Button>("open-build-modal-from-building").clicked += OpenBuildModal;
            _trainingCountMinus.clicked += () => ChangeTrainingCount(-1);
            _trainingCountPlus.clicked += () => ChangeTrainingCount(1);
            _startTraining.clicked += SubmitTraining;
            _startResearch.clicked += SubmitResearch;
            _startBuilding.clicked += SubmitBuilding;
            _worldZoomIn.clicked += () => _worldMapController?.ZoomIn();
            _worldZoomOut.clicked += () => _worldMapController?.ZoomOut();
            _worldCenterHome.clicked += () => _worldMapController?.CenterOnHome();
            _root.Q<Button>("nav-troops").clicked += () => { CloseMoreMenu(); OpenMilitaryOperations(); };
            _root.Q<Button>("market-button").clicked += () => { CloseMoreMenu(); OpenMarket(); };
            _root.Q<Button>("nav-mail").clicked += () => OpenCommunications(false);
            _root.Q<Button>("nav-more").clicked += ToggleMoreMenu;
            _root.Q<Button>("close-more-menu").clicked += CloseMoreMenu;
            _root.Q<Button>("more-achievements").clicked += () => { CloseMoreMenu(); OpenProgression("achievements"); };
            _root.Q<Button>("notifications-button").clicked += OpenHudNotifications;
            _root.Q<Button>("season-button").clicked += OpenHudSeasonStatus;
            _root.Q<Button>("world-status-button").clicked += OpenHudSeasonStatus;
            _root.Q<Button>("more-activity-feed").clicked += () => { CloseMoreMenu(); OpenHudActivityFeed(); };
            _root.Q<Button>("more-wonder").clicked += () => { CloseMoreMenu(); OpenHudWonder(); };
            _root.Q<Button>("events-button").clicked += () => OpenProgression("events");
            _root.Q<Button>("missions-button").clicked += () => OpenProgression("missions");
            _root.Q<Button>("ranking-button").clicked += () => OpenProgression("rankings");
            _root.Q<Button>("settings-button").clicked += () => OpenProfileSettings("settings");
            _playerLabel?.RegisterCallback<ClickEvent>(_ => OpenProfileSettings("profile"));
            _root.Q<Button>("reports-button").clicked += () => OpenCommunications(true);
            _cityLabel?.RegisterCallback<ClickEvent>(evt =>
            {
                if (evt.clickCount >= 2) BeginCityRename();
            });
            _cityRenameField?.RegisterCallback<KeyDownEvent>(evt =>
            {
                if (evt.keyCode == KeyCode.Return || evt.keyCode == KeyCode.KeypadEnter)
                {
                    evt.StopPropagation();
                    CommitCityRename();
                }
                else if (evt.keyCode == KeyCode.Escape)
                {
                    evt.StopPropagation();
                    CancelCityRename();
                }
            });
            _cityRenameField?.RegisterCallback<FocusOutEvent>(_ => CommitCityRename());

            _modalHost?.Query<VisualElement>(className: "game-modal-overlay").ForEach(overlay =>
            {
                overlay.RegisterCallback<ClickEvent>(evt =>
                {
                    if (evt.target != overlay) return;
                    evt.StopPropagation();
                    DismissOverlay(overlay.name);
                });
            });
        }

        private void DismissOverlay(string overlayName)
        {
            switch (overlayName)
            {
                case "profile-settings-modal": _profileSettings?.Close(); break;
                case "progression-modal": _progression?.Close(); break;
                case "market-modal": _market?.Close(); break;
                case "military-modal": _military?.Close(); break;
                case "queue-modal": CloseQueueModal(); break;
                case "training-modal": CloseTrainingModal(); break;
                case "research-modal": CloseResearchModal(); break;
                case "build-modal": CloseBuildModal(); break;
                case "communications-modal": _communications?.Close(); break;
                case "alliance-modal": _alliance?.Close(); break;
                case "notifications-modal":
                case "activity-feed-modal":
                case "wonder-modal":
                case "season-effects-modal": _hudWorldSystems?.Close(); break;
                default: DismissTopmostOverlay(); break;
            }
            RefreshModalHost();
        }

        private void DismissTopmostOverlay()
        {
            if (_profileSettings != null && _profileSettings.IsOpen) { _profileSettings.Close(); return; }
            if (_progression != null && _progression.IsOpen) { _progression.Close(); return; }
            if (_hudWorldSystems != null && _hudWorldSystems.IsOpen) { _hudWorldSystems.Close(); return; }
            if (_communications != null && _communications.IsOpen) { _communications.Close(); return; }
            if (_military != null && _military.IsOpen) { _military.Close(); return; }
            if (_market != null && _market.IsOpen) { _market.Close(); return; }
            if (_alliance != null && _alliance.IsOpen) { _alliance.Close(); return; }
            if (_buildModalOpen) { CloseBuildModal(); return; }
            if (_researchModalOpen) { CloseResearchModal(); return; }
            if (_trainingModalOpen) { CloseTrainingModal(); return; }
            if (_queueModalOpen) { CloseQueueModal(); return; }
            if (_buildingPanel != null && !_buildingPanel.ClassListContains("hidden"))
            {
                CloseBuildingPanel();
                return;
            }
            CloseMoreMenu();
        }

        private void CloseBuildingPanel()
        {
            _selectedBuilding = null;
            HideBuildingPage();
        }

        private void HideBuildingPage()
        {
            _appRoot?.RemoveFromClassList("building-page-open");
            if (_buildingPanel == null) return;
            _buildingPanel.AddToClassList("hidden");
            _buildingPanel.style.display = DisplayStyle.None;
        }

        private void TryRestoreSession(bool openLoginIfMissing = false)
        {
            _openLoginOnMissingSession |= openLoginIfMissing;
            if (_sessionCheckInProgress) return;
            _sessionCheckInProgress = true;
            _api.Get("/auth/me", response =>
            {
                _sessionCheckInProgress = false;
                var shouldOpenLogin = _openLoginOnMissingSession;
                _openLoginOnMissingSession = false;
                _root.Q<Button>("welcome-play")?.SetEnabled(true);
                if (!response.IsSuccess)
                {
                    if (response.StatusCode == 401)
                    {
                        if (shouldOpenLogin)
                        {
                            OpenAuth(false);
                            SetStatus("Iniciá sesión para entrar a tu reino.", false);
                        }
                        else
                        {
                            ShowScreen("welcome");
                            SetStatus("", false);
                        }
                    }
                    else
                    {
                        ShowScreen("welcome");
                        SetStatus("No se pudo comprobar la sesión. " + DescribeError(response), true);
                    }
                    return;
                }
                var me = JsonUtility.FromJson<MeResponse>(response.Body);
                _player = me != null ? me.user : null;
                LoadWorlds();
            });
        }

        private void ToggleAuthMode()
        {
            SetAuthMode(!_registerMode);
            SetStatus("", false);
        }

        private void SetAuthMode(bool registerMode)
        {
            _registerMode = registerMode;
            _authScreen?.EnableInClassList("auth-register-mode", _registerMode);
            RefreshLandingBackgrounds();
            var registerFields = _root?.Q<VisualElement>("register-fields");
            if (registerFields != null) registerFields.style.display = _registerMode ? DisplayStyle.Flex : DisplayStyle.None;
            if (_submitAuth != null)
            {
                _submitAuth.text = "";
                _submitAuth.tooltip = _registerMode ? "Crear cuenta" : "Iniciar sesión";
                _submitAuth.EnableInClassList("auth-submit-login", !_registerMode);
                _submitAuth.EnableInClassList("auth-submit-register", _registerMode);
            }
            if (_toggleAuth != null)
            {
                _toggleAuth.text = "";
                _toggleAuth.tooltip = _registerMode ? "Iniciar sesión" : "Registrarse";
                _toggleAuth.EnableInClassList("auth-switch-register", !_registerMode);
                _toggleAuth.EnableInClassList("auth-switch-login", _registerMode);
            }
            var authTitle = _root?.Q<Label>("auth-title");
            var authSubtitle = _root?.Q<Label>("auth-subtitle");
            if (authTitle != null) authTitle.text = _registerMode ? "Comenzá tu legado" : "Volvé a tu reino";
            if (authSubtitle != null) authSubtitle.text = _registerMode
                ? "Creá tu cuenta y elegí el nombre de tu primera aldea."
                : "Entrá para continuar donde dejaste tu ciudad.";
            if (_authFormTitle != null) _authFormTitle.text = _registerMode ? "Crear una cuenta" : "Iniciar sesión";
            if (_authFormEyebrow != null) _authFormEyebrow.text = _registerMode ? "UN NUEVO REINO TE ESPERA" : "ACCESO AL REINO";
            if (_authSwitchCopy != null) _authSwitchCopy.text = _registerMode ? "¿Ya tenés una cuenta?" : "¿Todavía no tenés cuenta?";
            if (_remember != null && _registerMode) _remember.value = true;
        }

        private void OpenAuth(bool registerMode)
        {
            SetAuthMode(registerMode);
            ShowScreen("auth");
            SetStatus("", false);
        }

        private void ShowWelcome()
        {
            SetAuthMode(false);
            ShowScreen("welcome");
            SetStatus("", false);
        }

        private void StartPlaying()
        {
            var playButton = _root.Q<Button>("welcome-play");
            playButton?.SetEnabled(false);
            SetStatus("Comprobando tu sesión…", false);
            TryRestoreSession(true);
        }

        private void SubmitAuth()
        {
            var email = _email.value.Trim();
            var password = _password.value;
            if (email.Length < 5 || !email.Contains("@")) { SetStatus("Escribí un correo válido.", true); return; }
            if (password.Length < (_registerMode ? 6 : 1)) { SetStatus(_registerMode ? "La contraseña debe tener al menos 6 caracteres." : "Escribí tu contraseña.", true); return; }
            if (_registerMode && _playerName.value.Trim().Length < 2) { SetStatus("El nombre del jugador debe tener al menos 2 caracteres.", true); return; }
            if (_registerMode && _registerCityName.value.Trim().Length < 2) { SetStatus("El nombre de la aldea debe tener al menos 2 caracteres.", true); return; }

            SetBusy(true);
            SetStatus(_registerMode ? "Creando la cuenta…" : "Iniciando sesión…", false);
            if (_registerMode)
            {
                var body = new RegisterRequest
                {
                    email = email, password = password, name = _playerName.value.Trim(),
                    cityName = _registerCityName.value.Trim(), remember = _remember.value
                };
                _api.PostJson("/auth/register", JsonUtility.ToJson(body), OnAuthResponse);
            }
            else
            {
                var body = new LoginRequest { email = email, password = password, remember = _remember.value };
                _api.PostJson("/auth/login", JsonUtility.ToJson(body), OnAuthResponse);
            }
        }

        private void OnAuthResponse(ApiResponse response)
        {
            SetBusy(false);
            if (!response.IsSuccess)
            {
                SetStatus(DescribeError(response), true);
                return;
            }
            var auth = JsonUtility.FromJson<AuthResponse>(response.Body);
            _player = auth != null ? auth.user : null;
            SetStatus("Sesión iniciada. Cargando mundos…", false);
            LoadWorlds();
        }

        private void LoadWorlds()
        {
            ShowScreen("worlds");
            SetStatus("Consultando los mundos habilitados para tu cuenta…", false);
            _api.Get("/auth/worlds", response =>
            {
                if (!response.IsSuccess)
                {
                    if (response.StatusCode == 401) _api.ClearLocalSession();
                    OpenAuth(false);
                    SetStatus(DescribeError(response), true);
                    return;
                }

                var result = JsonUtility.FromJson<WorldsResponse>(response.Body);
                _worlds = result != null && result.worlds != null ? new List<WorldDto>(result.worlds) : new List<WorldDto>();
                _races = result != null && result.races != null ? new List<RaceDto>(result.races) : new List<RaceDto>();
                RenderWorlds();
                SetStatus(_worlds.Count == 0 ? "No hay mundos activos disponibles." : "Elegí un mundo y una ciudad.", _worlds.Count == 0);
            });
        }

        private void RenderWorlds()
        {
            _worldCards.Clear();
            var hasWorlds = false;
            foreach (var world in _worlds)
            {
                if (world == null || string.IsNullOrWhiteSpace(world.id)) continue;
                var card = _worldCardTemplate != null ? _worldCardTemplate.Instantiate() : null;
                if (card == null)
                {
                    SetStatus("No se pudo preparar la lista de mundos. Actualizá e intentá otra vez.", true);
                    return;
                }
                hasWorlds = true;
                card.Q<Label>("world-title").text = string.IsNullOrWhiteSpace(world.name) ? world.slug : world.name;
                var season = string.IsNullOrWhiteSpace(world.currentSeason) ? "MUNDO" : world.currentSeason;
                card.Q<Label>("world-season").text = season.ToUpperInvariant();
                var playerCount = world.playerCount > 0 ? world.playerCount.ToString("N0") + " jugadores" : "Un mundo por descubrir";
                var status = string.IsNullOrWhiteSpace(world.status) ? "Disponible" : world.status;
                card.Q<Label>("world-meta").text = playerCount + " · " + status;
                var cityList = card.Q<VisualElement>("world-city-list");
                var found = card.Q<Button>("world-found");

                var cities = world.cities ?? Array.Empty<OwnedCityDto>();
                if (cities.Length > 0)
                {
                    foreach (var city in cities)
                    {
                        if (city == null || string.IsNullOrWhiteSpace(city.id)) continue;
                        var cityOption = _worldCityOptionTemplate != null ? _worldCityOptionTemplate.Instantiate() : null;
                        if (cityOption == null)
                        {
                            SetStatus("No se pudo preparar la lista de ciudades. Volvé a intentarlo.", true);
                            return;
                        }
                        var enter = cityOption.Q<Button>("world-city-select");
                        cityOption.Q<Label>("world-city-name").text = string.IsNullOrWhiteSpace(city.name) ? "Aldea sin nombre" : city.name;
                        cityOption.Q<Label>("world-city-race").text = DisplayRaceName(city.race);
                        enter.clicked += () => EnterCity(world, city);
                        cityList.Add(cityOption);
                    }
                    found.AddToClassList("hidden");
                }
                else
                {
                    found.clicked += () => ChooseWorldForFounding(world);
                    found.RemoveFromClassList("hidden");
                }
                _worldCards.Add(card);
            }
            if (_worldEmptyState != null) _worldEmptyState.EnableInClassList("hidden", hasWorlds);
            if (_worldCards != null) _worldCards.EnableInClassList("hidden", !hasWorlds);
            if (_player != null)
            {
                var playerName = string.IsNullOrWhiteSpace(_player.name) ? "TU CUENTA" : _player.name;
                _root.Q<Label>("world-player-greeting").text = "MUNDOS DE " + playerName.ToUpperInvariant();
            }
        }

        private static string DisplayRaceName(string race)
        {
            if (string.IsNullOrWhiteSpace(race)) return "Ciudad";
            switch (race.Trim().ToUpperInvariant())
            {
                case "HUMAN":
                case "HUMANS":
                case "HUMANO":
                case "HUMANOS": return "Humanos";
                case "ORC":
                case "ORCS":
                case "ORCO":
                case "ORCOS": return "Orcos";
                case "ELF":
                case "ELVES":
                case "ELFO":
                case "ELFOS": return "Elfos";
                case "UNDEAD":
                case "MUERTO":
                case "MUERTOS": return "No muertos";
                default: return race;
            }
        }

        private void EnterCity(WorldDto world, OwnedCityDto city)
        {
            _selectedWorld = world;
            SetStatus("Preparando tu ciudad…", false);
            var request = new BootstrapRequest { worldId = world.id, cityId = city.id };
            _api.PostJson("/city/bootstrap", JsonUtility.ToJson(request), response =>
            {
                if (!response.IsSuccess) { SetStatus(DescribeError(response), true); return; }
                var bootstrap = JsonUtility.FromJson<BootstrapResponse>(response.Body);
                LoadCity(bootstrap != null && !string.IsNullOrEmpty(bootstrap.cityId) ? bootstrap.cityId : city.id);
            });
        }

        private void ChooseWorldForFounding(WorldDto world)
        {
            _selectedWorld = world;
            var choices = new List<string>();
            foreach (var race in _races) choices.Add(race != null ? race.name + " · " + race.id : "Raza");
            if (choices.Count == 0)
            {
                SetStatus("No encontramos culturas disponibles para este mundo.", true);
                return;
            }
            _racePicker.choices = choices;
            _racePicker.index = 0;
            if (string.IsNullOrWhiteSpace(_cityName.value) && !string.IsNullOrWhiteSpace(_registerCityName.value))
                _cityName.value = _registerCityName.value;
            _raceForm.style.display = DisplayStyle.Flex;
            SetStatus("Elegí una raza y un nombre para fundar tu ciudad.", false);
        }

        private void SubmitBootstrap()
        {
            if (_selectedWorld == null) { SetStatus("Elegí un mundo primero.", true); return; }
            if (_racePicker.index < 0 || _racePicker.index >= _races.Count) { SetStatus("Elegí una raza válida.", true); return; }
            if (_cityName.value.Trim().Length < 2) { SetStatus("El nombre de la aldea debe tener al menos 2 caracteres.", true); return; }
            var request = new BootstrapRequest
            {
                worldId = _selectedWorld.id,
                race = _races[_racePicker.index].id,
                cityName = _cityName.value.Trim()
            };
            _submitBootstrap.SetEnabled(false);
            SetStatus("Fundando la aldea en el mundo seleccionado…", false);
            _api.PostJson("/city/bootstrap", JsonUtility.ToJson(request), response =>
            {
                _submitBootstrap.SetEnabled(true);
                if (!response.IsSuccess) { SetStatus(DescribeError(response), true); return; }
                var bootstrap = JsonUtility.FromJson<BootstrapResponse>(response.Body);
                var cityId = bootstrap != null && !string.IsNullOrEmpty(bootstrap.cityId) ? bootstrap.cityId : bootstrap?.city?.id;
                if (string.IsNullOrEmpty(cityId)) { SetStatus("No pudimos fundar la ciudad. Volvé a intentarlo.", true); return; }
                LoadCity(cityId);
            });
        }

        private void LoadCity(string cityId)
        {
            if (string.IsNullOrWhiteSpace(cityId)) { SetStatus("No encontramos una ciudad para abrir en este mundo.", true); return; }
            _activeCityId = cityId;
            SetStatus("Preparando tu ciudad…", false);
            _api.Get("/city/" + Uri.EscapeDataString(cityId) + "/play-initial", response =>
            {
                if (!response.IsSuccess)
                {
                    if (response.StatusCode == 401) { _api.ClearLocalSession(); OpenAuth(false); }
                    SetStatus(DescribeError(response), true);
                    return;
                }
                var snapshot = JsonUtility.FromJson<PlayInitialResponse>(response.Body);
                if (snapshot == null || snapshot.city == null)
                {
                    SetStatus("No encontramos los datos de tu ciudad. Volvé a intentarlo.", true);
                    return;
                }
                SyncServerClock(snapshot);
                ShowSnapshot(snapshot);
            });
        }

        private void ShowSnapshot(PlayInitialResponse response)
        {
            var city = response.city;
            _currentCitySnapshot = city;
            PruneCompletedQueueRefreshes(city);
            ShowScreen("city");
            _chatDrawer?.Configure(city.worldId, city.id, _player != null ? _player.id : "");
            _communications?.Configure(city.id, city.worldId, _player != null ? _player.id : "", response.unreadCounts);
            _military?.Configure(city, _player != null ? _player.id : "");
            _market?.Configure(city, _player != null ? _player.id : "");
            _alliance?.Configure(city, _player != null ? _player.id : "");
            _progression?.Configure(city);
            _profileSettings?.Configure(city, _player);
            _hudWorldSystems?.Configure(city, _player != null ? _player.id : "");
            _playerLabel.text = _player != null ? _player.name : "Jugador";
            RenderPlayerBanner();
            _cityLabel.text = string.IsNullOrWhiteSpace(city.name) ? "Aldea" : city.name;
            _worldLabel.text = _selectedWorld != null ? _selectedWorld.name : city.worldId;
            _raceLabel.text = string.IsNullOrWhiteSpace(city.race) ? "—" : city.race;
            SetResourceBaseline(city);
            UpdateResourceForecast();
            _nextCityHudRefreshAt = Time.unscaledTime + 30f;
            UpdateQueueStrip(city);
            if (_queueModalOpen) PopulateQueueModal(city);
            if (_trainingModalOpen) PopulateTrainingModal(city);
            if (_buildModalOpen) PopulateBuildModal(city);
            if (_activeGameView == "world")
                BindWorldMapController(city);
            else
                LoadVillageScene(city);
        }

        private static string FormatProduction(float perHour)
        {
            return (perHour >= 0f ? "+" : "") + perHour.ToString("0.#", CultureInfo.CurrentCulture) + "/h";
        }

        private static void UpdateResourceCapacity(Label amountLabel, Label rateLabel, VisualElement fill, long amount, long capacity, float production, string resourceName)
        {
            if (fill == null || rateLabel == null) return;
            var hasCapacity = capacity > 0;
            var full = hasCapacity && amount >= capacity;
            var ratio = hasCapacity ? Mathf.Clamp01((float)amount / capacity) : 0f;
            fill.style.width = Length.Percent(ratio * 100f);
            var cell = fill.parent?.parent?.parent;
            cell?.EnableInClassList("resource-cell-full", full);
            cell?.EnableInClassList("resource-cell-no-capacity", !hasCapacity);
            rateLabel.EnableInClassList("resource-rate-full", full);
            rateLabel.text = full ? "LLENO" : FormatProduction(production);
            rateLabel.tooltip = hasCapacity
                ? $"{resourceName}: {amountLabel?.text ?? amount.ToString("N0")} / {capacity.ToString("N0")} · {rateLabel.text}"
                : $"{resourceName}: {rateLabel.text}";
        }

        private void SetResourceBaseline(CitySnapshotDto city)
        {
            _resourceBaseline = city?.resources;
            _productionBaseline = city?.production;
            _storageBaseline = city?.storage;
            _resourceBaselineAt = ServerNow();
        }

        private void UpdateResourceForecast()
        {
            if (_resourceBaseline == null)
            {
                SetLabel(_goldValue, "—"); SetLabel(_woodValue, "—"); SetLabel(_stoneValue, "—"); SetLabel(_foodValue, "—"); SetLabel(_gemsValue, "—");
                return;
            }

            var elapsedHours = Math.Max(0d, (ServerNow() - _resourceBaselineAt).TotalHours);
            var production = _productionBaseline;
            var storage = _storageBaseline;
            var gold = ForecastResource(_resourceBaseline.gold, production?.goldPerHour ?? 0f, storage?.maxGold ?? 0, elapsedHours);
            var wood = ForecastResource(_resourceBaseline.wood, production?.woodPerHour ?? 0f, storage?.maxWood ?? 0, elapsedHours);
            var stone = ForecastResource(_resourceBaseline.stone, production?.stonePerHour ?? 0f, storage?.maxStone ?? 0, elapsedHours);
            var food = ForecastResource(_resourceBaseline.food, production?.foodPerHour ?? 0f, storage?.maxFood ?? 0, elapsedHours);
            SetLabel(_gemsValue, _resourceBaseline.gems.ToString("N0", CultureInfo.CurrentCulture));
            UpdateResourceCapacity(_goldValue, _goldProduction, _goldCapacityFill, gold, storage?.maxGold ?? 0, production?.goldPerHour ?? 0f, "Oro");
            UpdateResourceCapacity(_woodValue, _woodProduction, _woodCapacityFill, wood, storage?.maxWood ?? 0, production?.woodPerHour ?? 0f, "Madera");
            UpdateResourceCapacity(_stoneValue, _stoneProduction, _stoneCapacityFill, stone, storage?.maxStone ?? 0, production?.stonePerHour ?? 0f, "Piedra");
            UpdateResourceCapacity(_foodValue, _foodProduction, _foodCapacityFill, food, storage?.maxFood ?? 0, production?.foodPerHour ?? 0f, "Alimento");
        }

        private static long ForecastResource(long amount, float perHour, long capacity, double elapsedHours)
        {
            var forecast = amount + perHour * elapsedHours;
            if (capacity > 0) forecast = Math.Min(capacity, forecast);
            return (long)Math.Max(0d, Math.Floor(forecast));
        }

        private void BeginCityRename()
        {
            if (_cityLabel == null || _cityRenameField == null || _currentCitySnapshot == null ||
                string.IsNullOrWhiteSpace(_currentCitySnapshot.id) || _cityRenamePending) return;
            _cityRenameField.value = _cityLabel.text;
            _cityLabel.AddToClassList("hidden");
            _cityRenameField.RemoveFromClassList("hidden");
            _cityRenameField.Focus();
        }

        private void CommitCityRename()
        {
            if (_cityRenamePending || _cityRenameField == null || _cityLabel == null || _currentCitySnapshot == null) return;
            var requestedName = (_cityRenameField.value ?? "").Trim();
            if (requestedName.Length < 2 || requestedName.Length > 30)
            {
                SetStatus("El nombre de la aldea debe tener entre 2 y 30 caracteres.", true);
                _cityRenameField.Focus();
                return;
            }
            if (string.Equals(requestedName, _cityLabel.text, StringComparison.Ordinal))
            {
                CancelCityRename();
                return;
            }
            if (string.IsNullOrWhiteSpace(_currentCitySnapshot.id)) { CancelCityRename(); return; }

            _cityRenamePending = true;
            _cityRenameField.SetEnabled(false);
            _api.PatchJson("/city/" + Uri.EscapeDataString(_currentCitySnapshot.id) + "/name",
                JsonUtility.ToJson(new RenameCityRequestDto { name = requestedName }), response =>
                {
                    _cityRenamePending = false;
                    _cityRenameField?.SetEnabled(true);
                    if (response.IsSuccess)
                    {
                        _currentCitySnapshot.name = requestedName;
                        _cityLabel.text = requestedName;
                        SetStatus("Nombre de aldea actualizado.", false);
                    }
                    else
                    {
                        SetStatus("No se pudo cambiar el nombre: " + DescribeError(response), true);
                    }
                    CancelCityRename();
                });
        }

        private void CancelCityRename()
        {
            if (_cityRenameField != null)
            {
                _cityRenameField.AddToClassList("hidden");
                _cityRenameField.SetEnabled(true);
            }
            _cityLabel?.RemoveFromClassList("hidden");
        }

        private void ToggleMoreMenu()
        {
            if (_moreMenu == null) return;
            var open = _moreMenu.ClassListContains("hidden");
            _moreMenu.EnableInClassList("hidden", !open);
            SetSelectedNavigation(open ? "nav-more" : _activeGameView == "world" ? "nav-world" : "nav-village");
        }

        private void CloseMoreMenu()
        {
            _moreMenu?.AddToClassList("hidden");
            if (_root != null && _cityScreen != null && _cityScreen.style.display != DisplayStyle.None)
                SetSelectedNavigation(_activeGameView == "world" ? "nav-world" : "nav-village");
        }

        private void UpdateQueueStrip(CitySnapshotDto city)
        {
            UpdateQueueStripItem(city.buildQueues, _buildQueueValue, _buildQueueProgress, QueueKind.Build);
            UpdateQueueStripItem(city.trainingQueues, _trainingQueueValue, _trainingQueueProgress, QueueKind.Training);
            UpdateQueueStripItem(city.researchQueue, _researchQueueValue, _researchQueueProgress, QueueKind.Research);
        }

        private void UpdateQueueStripItem(QueueSnapshotDto[] queues, Label label, VisualElement progress, QueueKind kind)
        {
            var queue = FirstActiveQueue(queues);
            if (queue == null)
            {
                SetLabel(label, "Sin actividad");
                SetProgress(progress, 0f);
                return;
            }

            var text = QueueDisplayName(queue, kind);
            var seconds = RemainingSeconds(queue);
            SetLabel(label, queue.isComplete ? text + " · lista" : text + " · " + FormatDuration(seconds));
            SetProgress(progress, QueueProgress(queue));
        }

        private void SyncServerClock(PlayInitialResponse snapshot)
        {
            if (snapshot == null) return;
            EtheriaServerClock.Synchronize(snapshot.serverTime, snapshot.serverLocalTime,
                snapshot.serverTimeZone, snapshot.serverUtcOffsetMinutes);
        }

        private DateTimeOffset ServerNow()
        {
            return EtheriaServerClock.UtcNow;
        }

        private int RemainingSeconds(QueueSnapshotDto queue)
        {
            if (queue == null || !DateTimeOffset.TryParse(queue.completesAt, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var end)) return 0;
            return Mathf.Max(0, (int)Math.Ceiling((end - ServerNow()).TotalSeconds));
        }

        private float QueueProgress(QueueSnapshotDto queue)
        {
            if (queue == null) return 0f;
            if (queue.isComplete) return 1f;
            if (!DateTimeOffset.TryParse(queue.startedAt, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var start) ||
                !DateTimeOffset.TryParse(queue.completesAt, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var end)) return 0f;
            var duration = (end - start).TotalSeconds;
            if (duration <= 0.001) return 0f;
            return Mathf.Clamp01((float)((ServerNow() - start).TotalSeconds / duration));
        }

        private static QueueSnapshotDto FirstActiveQueue(QueueSnapshotDto[] queues)
        {
            if (queues == null) return null;
            foreach (var queue in queues) if (queue != null && !queue.isComplete) return queue;
            return null;
        }

        private static void SetProgress(VisualElement fill, float progress)
        {
            if (fill != null) fill.style.width = Length.Percent(Mathf.Clamp01(progress) * 100f);
        }

        private static string FormatDuration(int seconds)
        {
            if (seconds <= 0) return "completando";
            var span = TimeSpan.FromSeconds(seconds);
            if (span.TotalDays >= 1) return $"{(int)span.TotalDays}d {span.Hours:00}h";
            if (span.TotalHours >= 1) return $"{(int)span.TotalHours}h {span.Minutes:00}m";
            if (span.TotalMinutes >= 1) return $"{(int)span.TotalMinutes}m {span.Seconds:00}s";
            return $"{span.Seconds}s";
        }

        private static string QueueDisplayName(QueueSnapshotDto queue, QueueKind kind)
        {
            if (queue == null) return "Sin actividad";
            switch (kind)
            {
                case QueueKind.Build:
                    var building = Humanize(queue.buildingType);
                    return string.IsNullOrEmpty(building) ? "Mejora de edificio" : building + " → Nv " + queue.targetLevel;
                case QueueKind.Training:
                    var unit = Humanize(queue.unitType);
                    return (string.IsNullOrEmpty(unit) ? "Entrenamiento" : unit) + " × " + queue.count;
                default:
                    var tech = Humanize(queue.techId);
                    return (string.IsNullOrEmpty(tech) ? "Investigación" : tech) + " → Nv " + queue.targetLevel;
            }
        }

        private static string Humanize(string value)
        {
            if (string.IsNullOrWhiteSpace(value)) return "";
            var words = value.Replace('_', ' ').Replace('-', ' ').ToLowerInvariant().Split(' ');
            for (var index = 0; index < words.Length; index++)
                if (words[index].Length > 0) words[index] = char.ToUpperInvariant(words[index][0]) + words[index].Substring(1);
            return string.Join(" ", words);
        }

        private enum QueueKind { Build, Training, Research }

        private sealed class QueueEntryView
        {
            public QueueSnapshotDto Queue;
            public Label RemainingLabel;
            public VisualElement ProgressFill;
        }

        private void OpenQueueModal()
        {
            if (_queueModal == null) return;
            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();
            _communications?.Close();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            _queueModalOpen = true;
            _queueModal.RemoveFromClassList("hidden");
            _queueModal.style.display = DisplayStyle.Flex;
            RefreshModalHost();
            _nextQueueRefreshAt = 0f;
            if (_currentCitySnapshot != null) PopulateQueueModal(_currentCitySnapshot);
        }

        private void CloseQueueModal()
        {
            _queueModalOpen = false;
            if (_queueModal != null) _queueModal.AddToClassList("hidden");
            RefreshModalHost();
        }

        private void OpenTrainingModal()
        {
            if (_trainingModal == null) return;
            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(_activeCityId))
            {
                SetStatus("Primero hay que cargar una ciudad para consultar sus tropas.", true);
                return;
            }
            _communications?.Close();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            CloseQueueModal();
            CloseResearchModal();
            CloseBuildModal();
            HideBuildingPage();
            _trainingModalOpen = true;
            _trainingModal.RemoveFromClassList("hidden");
            _trainingModal.style.display = DisplayStyle.Flex;
            RefreshModalHost();
            _trainingCount = 1;
            PopulateTrainingModal(_currentCitySnapshot);
        }

        private void CloseTrainingModal()
        {
            _trainingModalOpen = false;
            if (_trainingModal != null) _trainingModal.AddToClassList("hidden");
            RefreshModalHost();
        }

        private void OpenResearchModal()
        {
            if (_researchModal == null) return;
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(_activeCityId))
            {
                SetStatus("Primero hay que cargar una ciudad para consultar sus tecnologías.", true);
                return;
            }

            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();

            _communications?.Close();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseBuildModal();
            HideBuildingPage();
            _researchModalOpen = true;
            _researchModal.RemoveFromClassList("hidden");
            _researchModal.style.display = DisplayStyle.Flex;
            RefreshModalHost();
            _researchTechList?.Clear();
            SetLabel(_researchModalQueueState, "Consultando tecnologías de la ciudad…");
            _startResearch?.SetEnabled(false);

            var requestedCityId = _activeCityId;
            _api.Get("/city/" + Uri.EscapeDataString(requestedCityId) + "/techs", response =>
            {
                if (!_researchModalOpen || !string.Equals(requestedCityId, _activeCityId, StringComparison.Ordinal)) return;
                if (!response.IsSuccess)
                {
                    _currentTechCatalog = null;
                    SetLabel(_researchModalQueueState, "No se pudo cargar el catálogo de investigación.");
                    SetStatus(DescribeError(response), true);
                    return;
                }

                _currentTechCatalog = JsonUtility.FromJson<TechsResponseDto>(response.Body);
                PopulateResearchModal();
            });
        }

        private void CloseResearchModal()
        {
            _researchModalOpen = false;
            if (_researchModal != null) _researchModal.AddToClassList("hidden");
            RefreshModalHost();
        }

        private void PopulateResearchModal()
        {
            if (_researchTechList == null) return;
            _researchTechList.Clear();
            var technologies = _currentTechCatalog?.techs;
            if (technologies == null || technologies.Length == 0)
            {
                SetLabel(_researchModalQueueState, "No hay investigaciones disponibles para esta ciudad.");
                SetLabel(_researchSelectedTitle, "Investigación no disponible");
                SetLabel(_researchSelectedDescription, "Volvé a abrir el panel para consultar el catálogo actualizado.");
                _startResearch?.SetEnabled(false);
                return;
            }
            if (_researchTechOptionTemplate == null)
            {
                SetLabel(_researchModalQueueState, "No se pudo preparar la lista de investigaciones.");
                _startResearch?.SetEnabled(false);
                return;
            }

            var activeQueues = CountActiveResearchQueues(_currentTechCatalog);
            SetLabel(_researchModalQueueState, activeQueues >= 3
                ? $"Cola completa · {activeQueues}/3 espacios ocupados"
                : $"Investigaciones en cola · {activeQueues}/3 espacios ocupados");

            var selectedExists = false;
            foreach (var technology in technologies)
                if (technology != null && string.Equals(technology.techId, _selectedTechId, StringComparison.Ordinal)) selectedExists = true;
            if (!selectedExists) _selectedTechId = technologies[0]?.techId;

            foreach (var technology in technologies)
            {
                if (technology == null || string.IsNullOrWhiteSpace(technology.techId)) continue;
                var techId = technology.techId;
                var optionTree = _researchTechOptionTemplate.Instantiate();
                var option = optionTree.Q<Button>("research-tech-option");
                if (option == null) continue;
                option.clicked += () => SelectTechnology(techId);
                option.AddToClassList("research-tech-option");
                if (!technology.canResearch) option.AddToClassList("research-tech-option-locked");
                if (string.Equals(techId, _selectedTechId, StringComparison.Ordinal)) option.AddToClassList("research-tech-option-selected");
                SetLabel(option.Q<Label>("research-tech-name"), ResearchLocalization.Name(techId, string.IsNullOrWhiteSpace(technology.name) ? Humanize(techId) : technology.name));
                var state = technology.currentLevel >= technology.maxLevel
                    ? "Nivel máximo · " + technology.currentLevel + "/" + technology.maxLevel
                    : technology.canResearch ? "Disponible · " + ResearchCategoryName(technology.category)
                    : ResearchBlockedLabel(technology.researchBlockedReason);
                SetLabel(option.Q<Label>("research-tech-state"), state);
                _researchTechList.Add(optionTree);
            }
            UpdateResearchSelection();
        }

        private void SelectTechnology(string techId)
        {
            _selectedTechId = techId;
            PopulateResearchModal();
        }

        private void UpdateResearchSelection()
        {
            TechnologyOptionDto technology = null;
            var technologies = _currentTechCatalog?.techs;
            if (technologies != null)
                foreach (var item in technologies)
                    if (item != null && string.Equals(item.techId, _selectedTechId, StringComparison.Ordinal)) { technology = item; break; }

            if (technology == null)
            {
                SetLabel(_researchSelectedTitle, "Elegí una tecnología");
                SetLabel(_researchSelectedLevel, "Nivel —");
                SetLabel(_researchSelectedDescription, "Seleccioná una tecnología para ver sus detalles.");
                SetLabel(_researchPrerequisites, "");
                SetLabel(_researchCostPreview, "Costo y duración no disponibles.");
                _startResearch?.SetEnabled(false);
                return;
            }

            var cost = technology.nextLevelCost;
            var activeQueues = CountActiveResearchQueues(_currentTechCatalog);
            var canStart = technology.canResearch && activeQueues < 3;
            SetLabel(_researchSelectedTitle, ResearchLocalization.Name(technology.techId, string.IsNullOrWhiteSpace(technology.name) ? Humanize(technology.techId) : technology.name));
            SetLabel(_researchSelectedLevel, technology.currentLevel >= technology.maxLevel
                ? $"Nivel máximo · {technology.currentLevel}/{technology.maxLevel}"
                : $"Próximo nivel · {technology.currentLevel + 1}/{technology.maxLevel}");
            SetLabel(_researchSelectedDescription, ResearchLocalization.Description(technology.techId, technology.description ?? ""));
            var prerequisites = technology.prerequisites == null || technology.prerequisites.Length == 0
                ? "Sin requisitos previos"
                : "Requisitos: " + string.Join(", ", Array.ConvertAll(technology.prerequisites, id => ResearchLocalization.Name(id, Humanize(id))));
            SetLabel(_researchPrerequisites, prerequisites);
            SetLabel(_researchCostPreview, cost == null
                ? "Costo no disponible por ahora."
                : $"Costo · Oro {cost.gold:N0} · Madera {cost.wood:N0} · Piedra {cost.stone:N0} · Alimento {cost.food:N0} · Tiempo base {FormatDuration(Math.Max(0, technology.nextLevelTime))}");
            _startResearch?.SetEnabled(canStart);
        }

        private void SubmitResearch()
        {
            if (string.IsNullOrWhiteSpace(_activeCityId) || string.IsNullOrWhiteSpace(_selectedTechId)) return;
            var request = new StartResearchRequestDto { techId = _selectedTechId };
            _startResearch?.SetEnabled(false);
            SetStatus("Iniciando la investigación…", false);
            _api.PostJson("/city/" + Uri.EscapeDataString(_activeCityId) + "/research", JsonUtility.ToJson(request), response =>
            {
                if (!response.IsSuccess)
                {
                    if (_researchModalOpen) PopulateResearchModal();
                    SetStatus(DescribeError(response), true);
                    return;
                }

                var researchName = _researchSelectedTitle?.text ?? Humanize(_selectedTechId);
                CloseResearchModal();
                SetStatus("Investigación iniciada · " + researchName + ".", false);
                LoadCity(_activeCityId);
            });
        }

        private static int CountActiveResearchQueues(TechsResponseDto catalog)
        {
            var count = 0;
            if (catalog?.researchQueue != null)
                foreach (var queue in catalog.researchQueue)
                    if (queue != null && !queue.isComplete) count++;
            return count;
        }

        private static string ResearchCategoryName(string category)
        {
            switch (category)
            {
                case "ECONOMY": return "Economía";
                case "MILITARY": return "Militar";
                case "DEFENSE": return "Defensa";
                default: return Humanize(category);
            }
        }

        private static string ResearchBlockedLabel(string reason)
        {
            if (string.IsNullOrWhiteSpace(reason)) return "No disponible · revisá los requisitos";
            if (reason.StartsWith("Missing prerequisite:", StringComparison.Ordinal))
            {
                var requiredTech = reason.Substring("Missing prerequisite:".Length).Trim();
                return "Requiere " + ResearchLocalization.Name(requiredTech, Humanize(requiredTech));
            }
            if (reason.StartsWith("Mutually exclusive with:", StringComparison.Ordinal))
            {
                var exclusiveTech = reason.Substring("Mutually exclusive with:".Length).Trim();
                return "Incompatible con " + ResearchLocalization.Name(exclusiveTech, Humanize(exclusiveTech));
            }
            if (reason.IndexOf("queue", StringComparison.OrdinalIgnoreCase) >= 0) return "Cola de investigación completa";
            if (reason.IndexOf("max level", StringComparison.OrdinalIgnoreCase) >= 0) return "Nivel máximo alcanzado";
            return reason;
        }

        private void OpenBuildModal()
        {
            if (_buildModal == null) return;
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(_activeCityId))
            {
                SetStatus("Primero hay que cargar una ciudad para consultar sus edificios.", true);
                return;
            }

            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();
            _communications?.Close();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseResearchModal();
            HideBuildingPage();
            _buildModalOpen = true;
            _buildModal.RemoveFromClassList("hidden");
            _buildModal.style.display = DisplayStyle.Flex;
            RefreshModalHost();
            PopulateBuildModal(_currentCitySnapshot);
        }

        private void CloseBuildModal()
        {
            _buildModalOpen = false;
            if (_buildModal != null) _buildModal.AddToClassList("hidden");
            RefreshModalHost();
        }

        private void RefreshModalHost()
        {
            if (_modalHost == null) return;
            var anyModalOpen = _queueModalOpen || _trainingModalOpen || _researchModalOpen || _buildModalOpen || (_communications != null && _communications.IsOpen) || (_military != null && _military.IsOpen) || (_market != null && _market.IsOpen) || (_alliance != null && _alliance.IsOpen) || (_progression != null && _progression.IsOpen) || (_profileSettings != null && _profileSettings.IsOpen) || (_hudWorldSystems != null && _hudWorldSystems.IsOpen);
            _modalHost.EnableInClassList("hidden", !anyModalOpen);
            _modalHost.style.display = anyModalOpen ? DisplayStyle.Flex : DisplayStyle.None;
        }

        private void OpenCommunications(bool reports)
        {
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(_activeCityId))
            {
                SetStatus("Primero hay que cargar una ciudad para consultar el correo.", true);
                return;
            }
            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            CloseResearchModal();
            CloseBuildModal();
            HideBuildingPage();
            CloseMoreMenu();
            SetSelectedNavigation("nav-mail");
            _communications?.Open(reports);
            RefreshModalHost();
        }

        private void OpenMarket()
        {
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(_activeCityId))
            {
                SetStatus("Primero hay que cargar una ciudad para abrir el mercado.", true);
                return;
            }
            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();
            _communications?.Close();
            _military?.Close();
            _alliance?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            HideBuildingPage();
            _market?.Open();
            RefreshModalHost();
        }

        private void OpenAlliance()
        {
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(_activeCityId))
            {
                SetStatus("Primero hay que cargar una ciudad para consultar las alianzas.", true);
                return;
            }
            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();
            _communications?.Close();
            _military?.Close();
            _market?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            HideBuildingPage();
            CloseMoreMenu();
            SetSelectedNavigation("nav-alliance");
            _alliance?.Open();
            RefreshModalHost();
        }

        private void OpenMilitaryOperations() => OpenMilitaryOperations(null);

        private void OpenMilitaryOperations(WorldMapCampDto camp)
        {
            _profileSettings?.Close();
            _progression?.Close();
            _hudWorldSystems?.Close();
            _communications?.Close();
            _market?.Close();
            _alliance?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            HideBuildingPage();
            if (camp == null) _military?.Open();
            else _military?.OpenCamp(camp);
            RefreshModalHost();
        }

        private void OnWorldCampSelected(WorldMapCampDto camp)
        {
            if (camp == null) return;
            OpenMilitaryOperations(camp);
        }

        private void OpenProgression(string page)
        {
            _profileSettings?.Close();
            _hudWorldSystems?.Close();
            _communications?.Close();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            HideBuildingPage();
            _progression?.Open(page);
            RefreshModalHost();
        }

        private void OpenProfileSettings(string page)
        {
            _hudWorldSystems?.Close();
            _communications?.Close();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            _progression?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            HideBuildingPage();
            _profileSettings?.Open(page);
            RefreshModalHost();
        }

        private void PopulateBuildModal(CitySnapshotDto city)
        {
            if (_buildOptionList == null) return;
            _buildOptionList.Clear();
            var availability = city?.buildingAvailability;
            if (availability == null || availability.Length == 0)
            {
                SetLabel(_buildModalState, "No pudimos consultar la disponibilidad. Volvé a intentarlo.");
                SetLabel(_buildSelectedTitle, "Catálogo no disponible");
                SetLabel(_buildSelectedStatus, "");
                SetLabel(_buildPositionPreview, "");
                SetLabel(_buildCostPreview, "");
                _startBuilding?.SetEnabled(false);
                return;
            }
            if (_buildOptionTemplate == null)
            {
                SetLabel(_buildModalState, "No se pudo preparar el catálogo de edificios.");
                _startBuilding?.SetEnabled(false);
                return;
            }

            SetLabel(_buildModalState, "Consulta los requisitos, el costo y la ubicación sugerida.");
            var selectedExists = false;
            foreach (var item in availability)
                if (item != null && string.Equals(item.type, _selectedBuildType, StringComparison.OrdinalIgnoreCase)) selectedExists = true;
            if (!selectedExists)
            {
                var firstAvailable = Array.Find(availability, item => item != null && string.Equals(item.status, "AVAILABLE", StringComparison.OrdinalIgnoreCase));
                _selectedBuildType = firstAvailable?.type ?? Array.Find(availability, item => item != null)?.type;
            }

            foreach (var item in availability)
            {
                if (item == null || string.IsNullOrWhiteSpace(item.type)) continue;
                var buildingType = item.type;
                var optionTree = _buildOptionTemplate.Instantiate();
                var option = optionTree.Q<Button>("build-option");
                if (option == null) continue;
                option.clicked += () => SelectBuildType(buildingType);
                option.AddToClassList("build-option");
                if (string.Equals(item.status, "AVAILABLE", StringComparison.OrdinalIgnoreCase))
                    option.AddToClassList("build-option-available");
                else
                    option.AddToClassList("build-option-blocked");
                if (string.Equals(buildingType, _selectedBuildType, StringComparison.OrdinalIgnoreCase)) option.AddToClassList("build-option-selected");
                SetLabel(option.Q<Label>("build-option-name"), BuildingDisplayName(buildingType));
                SetLabel(option.Q<Label>("build-option-state"), BuildingAvailabilityLabel(item));
                SetLabel(option.Q<Label>("build-option-cost"), item.cost != null ? FormatBuildingCost(item.cost) : "");
                _buildOptionList.Add(optionTree);
            }
            UpdateBuildSelection(city);
        }

        private void SelectBuildType(string buildingType)
        {
            _selectedBuildType = buildingType;
            PopulateBuildModal(_currentCitySnapshot);
        }

        private void UpdateBuildSelection(CitySnapshotDto city)
        {
            var item = FindBuildAvailability(city, _selectedBuildType);
            if (item == null)
            {
                SetLabel(_buildSelectedTitle, "Elegí un edificio");
                SetLabel(_buildSelectedStatus, "");
                SetLabel(_buildPositionPreview, "");
                SetLabel(_buildCostPreview, "");
                _startBuilding?.SetEnabled(false);
                return;
            }

            SetLabel(_buildSelectedTitle, BuildingDisplayName(item.type));
            SetLabel(_buildSelectedStatus, BuildingAvailabilityLabel(item));
            SetLabel(_buildPositionPreview, item.suggestedPosition != null
                ? $"Ubicación sugerida · ({item.suggestedPosition.x}, {item.suggestedPosition.y})"
                : "No encontramos una ubicación libre.");
            SetLabel(_buildCostPreview, item.cost != null
                ? "Costo inicial · " + FormatBuildingCost(item.cost)
                : "No hay costo inicial para este estado.");
            _startBuilding?.SetEnabled(!_buildRequestPending &&
                string.Equals(item.status, "AVAILABLE", StringComparison.OrdinalIgnoreCase) &&
                item.suggestedPosition != null);
        }

        private void SubmitBuilding()
        {
            if (_buildRequestPending || string.IsNullOrWhiteSpace(_activeCityId)) return;
            var item = FindBuildAvailability(_currentCitySnapshot, _selectedBuildType);
            if (item == null || !string.Equals(item.status, "AVAILABLE", StringComparison.OrdinalIgnoreCase) || item.suggestedPosition == null)
            {
                SetStatus("Este edificio todavía no está disponible.", true);
                PopulateBuildModal(_currentCitySnapshot);
                return;
            }

            _buildRequestPending = true;
            _startBuilding?.SetEnabled(false);
            SetStatus("Iniciando la mejora…", false);
            var request = new CreateBuildingRequestDto
            {
                type = item.type,
                positionX = item.suggestedPosition.x,
                positionY = item.suggestedPosition.y
            };
            var cityId = _activeCityId;
            _api.PostJson("/city/" + Uri.EscapeDataString(cityId) + "/build", JsonUtility.ToJson(request), response =>
            {
                _buildRequestPending = false;
                if (!response.IsSuccess)
                {
                    if (_buildModalOpen) PopulateBuildModal(_currentCitySnapshot);
                    SetStatus(DescribeError(response), true);
                    return;
                }

                var buildingName = BuildingDisplayName(item.type);
                EtheriaAudioManager.Instance?.PlayConstructionCue();
                EtheriaAudioManager.Instance?.PlayConstructionAccent(item.type);
                CloseBuildModal();
                SetStatus("Mejora iniciada · " + buildingName + ".", false);
                LoadCity(cityId);
            });
        }

        private static BuildingAvailabilityDto FindBuildAvailability(CitySnapshotDto city, string buildingType)
        {
            if (city?.buildingAvailability == null || string.IsNullOrWhiteSpace(buildingType)) return null;
            foreach (var item in city.buildingAvailability)
                if (item != null && string.Equals(item.type, buildingType, StringComparison.OrdinalIgnoreCase)) return item;
            return null;
        }

        private static string BuildingAvailabilityLabel(BuildingAvailabilityDto item)
        {
            if (item == null) return "Estado desconocido";
            if (string.Equals(item.status, "AVAILABLE", StringComparison.OrdinalIgnoreCase)) return "Disponible para construir";
            if (string.Equals(item.status, "BUILT", StringComparison.OrdinalIgnoreCase))
                return $"Construido · nivel {Math.Max(1, item.level)}";
            if (string.Equals(item.state, "UNDER_CONSTRUCTION", StringComparison.OrdinalIgnoreCase)) return "Construcción en curso";
            if (string.Equals(item.state, "UPGRADING", StringComparison.OrdinalIgnoreCase)) return "Mejora en curso";
            switch ((item.reason ?? string.Empty).ToUpperInvariant())
            {
                case "NO_SPACE": return "Bloqueado · no hay espacio libre";
                case "NOT_ENOUGH_RESOURCES": return "Bloqueado · faltan recursos";
                default: return string.Equals(item.status, "BLOCKED", StringComparison.OrdinalIgnoreCase)
                    ? "Bloqueado · " + Humanize(item.reason)
                    : Humanize(item.state ?? item.status);
            }
        }

        private static string FormatBuildingCost(BuildingCostDto cost)
        {
            if (cost == null) return "Costo no disponible";
            var formatted = $"Oro {cost.gold:N0} · Madera {cost.wood:N0} · Piedra {cost.stone:N0} · Alimento {cost.food:N0}";
            if (cost.gems > 0) formatted += $" · Gemas {cost.gems:N0}";
            return formatted;
        }

        private static string BuildingDisplayName(string type)
        {
            switch ((type ?? string.Empty).ToUpperInvariant())
            {
                case "TOWN_HALL": return "Ayuntamiento";
                case "GOLD_MINE": return "Mina de oro";
                case "LUMBER_MILL": return "Aserradero";
                case "QUARRY": return "Cantera";
                case "FARM": return "Granja";
                case "BARRACKS": return "Cuartel";
                case "STABLE": return "Establo";
                case "ALLIANCE_CENTER": return "Centro de alianzas";
                case "LIBRARY": return "Biblioteca";
                case "STORAGE": return "Almacén";
                case "TOWER": return "Torre";
                case "MARKET": return "Mercado";
                default: return Humanize(type);
            }
        }

        private void PopulateTrainingModal(CitySnapshotDto city)
        {
            if (_trainingUnitList == null || city == null) return;
            _trainingUnitList.Clear();
            if (_trainingUnitOptionTemplate == null)
            {
                SetLabel(_trainingModalQueueState, "No se pudo preparar la lista de unidades.");
                _startTraining?.SetEnabled(false);
                return;
            }
            var activeQueues = CountActiveTrainingQueues(city);
            SetLabel(_trainingModalQueueState, activeQueues >= 3
                ? $"Cola completa · {activeQueues}/3 espacios ocupados"
                : $"Entrenamientos en cola · {activeQueues}/3 espacios ocupados");

            var catalog = city.unitCatalog;
            var selectedDefinition = catalog?.ForType(_selectedTrainingUnit);
            if (selectedDefinition == null || !selectedDefinition.unlocked)
            {
                _selectedTrainingUnit = null;
                foreach (var type in TrainingUnitTypes)
                {
                    var definition = catalog?.ForType(type);
                    if (definition == null || !definition.unlocked) continue;
                    _selectedTrainingUnit = type;
                    break;
                }
            }

            foreach (var type in TrainingUnitTypes)
            {
                var definition = catalog?.ForType(type);
                var unlocked = definition != null && definition.unlocked;
                var optionTree = _trainingUnitOptionTemplate.Instantiate();
                var option = optionTree.Q<Button>("training-unit-option");
                if (option == null) continue;
                option.clicked += () => SelectTrainingUnit(type);
                option.AddToClassList("training-unit-option");
                if (!unlocked) option.AddToClassList("training-unit-option-locked");
                if (string.Equals(type, _selectedTrainingUnit, StringComparison.Ordinal)) option.AddToClassList("training-unit-option-selected");
                option.SetEnabled(unlocked);

                var iconTexture = Resources.Load<Texture2D>("Units/" + UnitAssetName(type));
                var icon = option.Q<Image>("training-unit-icon");
                if (icon != null)
                {
                    icon.image = iconTexture;
                    icon.scaleMode = ScaleMode.ScaleToFit;
                    icon.style.display = iconTexture != null ? DisplayStyle.Flex : DisplayStyle.None;
                }
                var fallbackSymbol = option.Q<Label>("training-unit-symbol");
                SetLabel(fallbackSymbol, UnitSymbol(type));
                if (fallbackSymbol != null) fallbackSymbol.style.display = iconTexture == null ? DisplayStyle.Flex : DisplayStyle.None;
                SetLabel(option.Q<Label>("training-unit-option-name"), UnitDisplayName(type));
                SetLabel(option.Q<Label>("training-unit-option-status"), unlocked
                    ? $"Disponible · ATQ {definition.stats?.attack ?? 0} · DEF {definition.stats?.defense ?? 0}"
                    : definition == null
                        ? "Esta unidad todavía no está disponible"
                        : "Requiere investigación · " + Humanize(definition.requiredTechId));
                SetLabel(option.Q<Label>("training-unit-option-count"), "×" + OwnedUnitCount(city, type));
                _trainingUnitList.Add(optionTree);
            }

            UpdateTrainingSelection(city, activeQueues);
        }

        private void SelectTrainingUnit(string type)
        {
            var definition = _currentCitySnapshot?.unitCatalog?.ForType(type);
            if (definition == null || !definition.unlocked) return;
            _selectedTrainingUnit = type;
            _trainingCount = 1;
            PopulateTrainingModal(_currentCitySnapshot);
        }

        private void ChangeTrainingCount(int delta)
        {
            _trainingCount = Mathf.Clamp(_trainingCount + delta, 1, 1000);
            UpdateTrainingSelection(_currentCitySnapshot, CountActiveTrainingQueues(_currentCitySnapshot));
        }

        private void UpdateTrainingSelection(CitySnapshotDto city, int activeQueues)
        {
            var definition = city?.unitCatalog?.ForType(_selectedTrainingUnit);
            var enabled = definition != null && definition.unlocked && activeQueues < 3;
            if (definition == null || !definition.unlocked)
            {
                SetLabel(_trainingSelectedTitle, city?.unitCatalog == null ? "Catálogo de tropas no disponible" : "No hay unidades disponibles");
                SetLabel(_trainingOwnedCount, "En la ciudad: —");
                SetLabel(_trainingUnitStats, "Las estadísticas aparecerán al elegir una unidad.");
                SetLabel(_trainingCountValue, "—");
                SetLabel(_trainingCostPreview, "Costos no disponibles.");
                _startTraining?.SetEnabled(false);
                return;
            }

            var stats = definition.stats;
            var cost = definition.costPerUnit;
            SetLabel(_trainingSelectedTitle, UnitDisplayName(_selectedTrainingUnit));
            SetLabel(_trainingOwnedCount, "En la ciudad: " + OwnedUnitCount(city, _selectedTrainingUnit).ToString("N0"));
            SetLabel(_trainingUnitStats, stats == null
                ? "Tiempo base estimado · " + FormatDuration(Math.Max(0, definition.baseTrainingTimeSeconds) * _trainingCount)
                : $"ATQ {stats.attack} · DEF {stats.defense} · VIDA {stats.hp} · tiempo base estimado {FormatDuration(Math.Max(0, definition.baseTrainingTimeSeconds) * _trainingCount)}");
            SetLabel(_trainingCountValue, _trainingCount.ToString("N0"));
            SetLabel(_trainingCostPreview, cost == null
                ? "Costo estimado no disponible por ahora."
                : $"Costo estimado · Oro {cost.gold * _trainingCount:N0} · Madera {cost.wood * _trainingCount:N0} · Piedra {cost.stone * _trainingCount:N0} · Alimento {cost.food * _trainingCount:N0}");
            _startTraining?.SetEnabled(enabled);
            if (activeQueues >= 3) SetLabel(_trainingModalQueueState, "Cola completa · 3/3 espacios ocupados");
        }

        private void SubmitTraining()
        {
            if (string.IsNullOrWhiteSpace(_activeCityId) || _currentCitySnapshot == null) return;
            var definition = _currentCitySnapshot.unitCatalog?.ForType(_selectedTrainingUnit);
            if (definition == null || !definition.unlocked)
            {
                SetStatus("Esta unidad todavía no está disponible para tu ciudad.", true);
                return;
            }
            if (_trainingCount < 1 || _trainingCount > 1000)
            {
                SetStatus("La cantidad debe estar entre 1 y 1000.", true);
                return;
            }

            _startTraining?.SetEnabled(false);
            SetStatus("Preparando el entrenamiento…", false);
            var request = new TrainUnitsRequestDto { unitType = _selectedTrainingUnit, count = _trainingCount };
            var path = "/city/" + Uri.EscapeDataString(_activeCityId) + "/train";
            _api.PostJson(path, JsonUtility.ToJson(request), response =>
            {
                if (!response.IsSuccess)
                {
                    if (_trainingModalOpen) PopulateTrainingModal(_currentCitySnapshot);
                    SetStatus(DescribeError(response), true);
                    return;
                }
                var trainedName = UnitDisplayName(_selectedTrainingUnit);
                var trainedCount = _trainingCount;
                CloseTrainingModal();
                SetStatus($"Entrenamiento iniciado · {trainedName} × {trainedCount}.", false);
                LoadCity(_activeCityId);
            });
        }

        private static int CountActiveTrainingQueues(CitySnapshotDto city)
        {
            var count = 0;
            if (city?.trainingQueues != null)
                foreach (var queue in city.trainingQueues)
                    if (queue != null && !queue.isComplete) count++;
            return count;
        }

        private static int OwnedUnitCount(CitySnapshotDto city, string type)
        {
            var count = 0;
            if (city?.units == null) return count;
            foreach (var unit in city.units)
                if (unit != null && string.Equals(unit.type, type, StringComparison.OrdinalIgnoreCase)) count += Math.Max(0, unit.count);
            return count;
        }

        private static string UnitDisplayName(string type)
        {
            switch (type)
            {
                case "WARRIOR": return "Guerrero";
                case "ARCHER": return "Arquero";
                case "CAVALRY": return "Caballería";
                case "SIEGE": return "Ariete";
                case "SPY": return "Espía";
                case "PIKEMAN": return "Lancero";
                case "CROSSBOWMAN": return "Ballestero";
                case "CATAPULT": return "Catapulta";
                default: return Humanize(type);
            }
        }

        private static string UnitSymbol(string type)
        {
            switch (type)
            {
                case "WARRIOR": return "⚔";
                case "ARCHER": return "➶";
                case "CAVALRY": return "♞";
                case "SIEGE": return "⚒";
                case "SPY": return "◉";
                case "PIKEMAN": return "†";
                case "CROSSBOWMAN": return "⌖";
                case "CATAPULT": return "⛨";
                default: return "•";
            }
        }

        private static string UnitAssetName(string type)
        {
            switch (type)
            {
                case "WARRIOR": return "warrior";
                case "ARCHER": return "archer";
                case "CAVALRY": return "cavalry";
                case "SIEGE": return "catapult";
                case "SPY": return "spy";
                case "PIKEMAN": return "pikeman";
                case "CROSSBOWMAN": return "crossbowman";
                case "CATAPULT": return "catapult";
                default: return type != null ? type.ToLowerInvariant() : "";
            }
        }

        private void Update()
        {
            if (Keyboard.current != null && Keyboard.current.escapeKey.wasPressedThisFrame)
                DismissTopmostOverlay();
            if (_currentCitySnapshot == null) return;
            if (Time.unscaledTime >= _nextQueueRefreshAt)
            {
                _nextQueueRefreshAt = Time.unscaledTime + 1f;
                UpdateQueueStrip(_currentCitySnapshot);
                UpdateResourceForecast();
                if (_queueModalOpen) RefreshQueueModalProgress();
                RequestFinishedQueueRefresh(_currentCitySnapshot);
            }
            if (_activeCityId != null && _cityScreen != null && _cityScreen.style.display != DisplayStyle.None &&
                Time.unscaledTime >= _nextCityHudRefreshAt && !_citySnapshotRefreshPending)
                RefreshCurrentCitySnapshot(false);
        }

        private void RefreshQueueModalProgress()
        {
            _queueModal.Query<VisualElement>(className: "queue-entry").ForEach(entry =>
            {
                var view = entry.userData as QueueEntryView;
                if (view == null) return;
                view.RemainingLabel.text = view.Queue.isComplete ? "Lista" : "Termina en " + FormatDuration(RemainingSeconds(view.Queue));
                SetProgress(view.ProgressFill, QueueProgress(view.Queue));
            });
        }

        private void RequestFinishedQueueRefresh(CitySnapshotDto city)
        {
            var allQueues = new[] { city.buildQueues, city.trainingQueues, city.researchQueue };
            foreach (var group in allQueues)
            {
                if (group == null) continue;
                foreach (var queue in group)
                {
                    if (queue == null || string.IsNullOrWhiteSpace(queue.id) || queue.isComplete ||
                        !DateTimeOffset.TryParse(queue.completesAt, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var completesAt)) continue;
                    if (ServerNow() < completesAt.AddSeconds(5) || !_completionRefreshRequested.Add(queue.id)) continue;
                    RefreshCurrentCitySnapshot(false);
                    return;
                }
            }
        }

        private void PruneCompletedQueueRefreshes(CitySnapshotDto city)
        {
            var activeIds = new HashSet<string>();
            if (city != null)
            {
                var groups = new[] { city.buildQueues, city.trainingQueues, city.researchQueue };
                foreach (var group in groups)
                    if (group != null)
                        foreach (var queue in group)
                            if (queue != null && !queue.isComplete && !string.IsNullOrWhiteSpace(queue.id)) activeIds.Add(queue.id);
            }
            _completionRefreshRequested.RemoveWhere(id => !activeIds.Contains(id));
        }

        private void RefreshCurrentCitySnapshot(bool showLoading)
        {
            if (string.IsNullOrWhiteSpace(_activeCityId) || _citySnapshotRefreshPending) return;
            if (showLoading) SetStatus("Actualizando el estado de la ciudad…", false);
            var requestedCityId = _activeCityId;
            _citySnapshotRefreshPending = true;
            _api.Get("/city/" + Uri.EscapeDataString(requestedCityId) + "/play-initial", response =>
            {
                _citySnapshotRefreshPending = false;
                if (_activeCityId != requestedCityId) return;
                _nextCityHudRefreshAt = Time.unscaledTime + 30f;
                if (!response.IsSuccess)
                {
                    if (showLoading) SetStatus(DescribeError(response), true);
                    return;
                }
                var snapshot = JsonUtility.FromJson<PlayInitialResponse>(response.Body);
                if (snapshot == null || snapshot.city == null) return;
                SyncServerClock(snapshot);
                _currentCitySnapshot = snapshot.city;
                SetResourceBaseline(snapshot.city);
                UpdateResourceForecast();
                PruneCompletedQueueRefreshes(snapshot.city);
                if (_queueModalOpen) PopulateQueueModal(snapshot.city);
                if (_trainingModalOpen) PopulateTrainingModal(snapshot.city);
                UpdateQueueStrip(snapshot.city);
                _hudWorldSystems?.Configure(snapshot.city, _player != null ? _player.id : "");
            });
        }

        private void PopulateQueueModal(CitySnapshotDto city)
        {
            PopulateQueueGroup(_buildQueueList, _buildQueueSlots, city.buildQueues, QueueKind.Build);
            PopulateQueueGroup(_trainingQueueList, _trainingQueueSlots, city.trainingQueues, QueueKind.Training);
            PopulateQueueGroup(_researchQueueList, _researchQueueSlots, city.researchQueue, QueueKind.Research);
        }

        private void PopulateQueueGroup(VisualElement list, Label slotCount, QueueSnapshotDto[] queues, QueueKind kind)
        {
            if (list == null) return;
            list.Clear();
            var active = new List<QueueSnapshotDto>();
            if (queues != null)
                foreach (var queue in queues) if (queue != null && !queue.isComplete) active.Add(queue);
            slotCount.text = active.Count + "/3 en uso";

            for (var index = 0; index < 3; index++)
            {
                if (index >= active.Count)
                {
                    var empty = new Label("Espacio disponible") { name = "queue-empty-slot" };
                    empty.AddToClassList("queue-empty-slot");
                    list.Add(empty);
                    continue;
                }
                list.Add(CreateQueueEntry(active[index], kind));
            }
        }

        private VisualElement CreateQueueEntry(QueueSnapshotDto queue, QueueKind kind)
        {
            var entry = new VisualElement();
            entry.AddToClassList("queue-entry");
            var copy = new VisualElement();
            copy.AddToClassList("queue-entry-copy");
            var title = new Label(QueueDisplayName(queue, kind));
            title.AddToClassList("queue-entry-title");
            copy.Add(title);
            var remaining = new Label(queue.isComplete ? "Lista" : "Termina en " + FormatDuration(RemainingSeconds(queue)));
            remaining.AddToClassList("queue-entry-time");
            copy.Add(remaining);
            var track = new VisualElement();
            track.AddToClassList("queue-progress");
            var fill = new VisualElement();
            fill.AddToClassList("queue-progress-fill");
            if (kind == QueueKind.Training) fill.AddToClassList("training-progress-fill");
            if (kind == QueueKind.Research) fill.AddToClassList("research-progress-fill");
            SetProgress(fill, QueueProgress(queue));
            track.Add(fill);
            copy.Add(track);
            entry.Add(copy);
            entry.userData = new QueueEntryView { Queue = queue, RemainingLabel = remaining, ProgressFill = fill };

            var actions = new VisualElement();
            actions.AddToClassList("queue-entry-actions");
            Button cancel = null;
            cancel = new Button(() => CancelQueue(queue, kind, cancel)) { text = "Cancelar" };
            cancel.AddToClassList("queue-cancel-button");
            actions.Add(cancel);
            var speedup = new Button { text = "Gemas · luego" };
            speedup.AddToClassList("queue-speed-button");
            speedup.SetEnabled(false);
            actions.Add(speedup);
            entry.Add(actions);
            return entry;
        }

        private void CancelQueue(QueueSnapshotDto queue, QueueKind kind, Button button)
        {
            if (queue == null || string.IsNullOrWhiteSpace(queue.id) || string.IsNullOrWhiteSpace(_activeCityId)) return;
            var collection = kind == QueueKind.Build ? "build-queues" : kind == QueueKind.Training ? "training-queues" : "research-queues";
            button?.SetEnabled(false);
            SetStatus("Cancelando la mejora…", false);
            _api.PostJson("/city/" + Uri.EscapeDataString(_activeCityId) + "/" + collection + "/" + Uri.EscapeDataString(queue.id) + "/cancel", "{}", response =>
            {
                if (!response.IsSuccess) { button?.SetEnabled(true); SetStatus(DescribeError(response), true); return; }
                SetStatus("Cola cancelada. Se devolvieron los recursos correspondientes.", false);
                LoadCity(_activeCityId);
            });
        }

        private void UpgradeSelectedBuilding()
        {
            if (_selectedBuilding == null || string.IsNullOrWhiteSpace(_selectedBuilding.BuildingId) || string.IsNullOrWhiteSpace(_activeCityId))
            {
                SetStatus("Este edificio no se puede modificar ahora.", true);
                return;
            }
            var button = _root.Q<Button>("upgrade-building");
            button.SetEnabled(false);
            SetStatus("Iniciando la mejora…", false);
            var path = "/city/" + Uri.EscapeDataString(_activeCityId) + "/buildings/" + Uri.EscapeDataString(_selectedBuilding.BuildingId) + "/upgrade";
            _api.PostJson(path, "{}", response =>
            {
                button.SetEnabled(true);
                if (!response.IsSuccess) { SetStatus(DescribeError(response), true); return; }
                EtheriaAudioManager.Instance?.PlayConstructionCue();
                EtheriaAudioManager.Instance?.PlayConstructionAccent(_selectedBuilding.BuildingType);
                CloseBuildingPanel();
                LoadCity(_activeCityId);
            });
        }

        private static void SetLabel(Label label, string value)
        {
            if (label != null) label.text = value ?? "—";
        }

        private void LoadVillageScene(CitySnapshotDto city)
        {
            if (city == null) return;
            _pendingVillageCity = city;
            var villageScene = SceneManager.GetSceneByName("Village");
            if (villageScene.IsValid() && villageScene.isLoaded)
            {
                SceneManager.SetActiveScene(villageScene);
                BindVillagePresenter(city);
                return;
            }
            if (_villageSceneLoading) return;
            _villageSceneLoading = true;
            var operation = SceneManager.LoadSceneAsync("Village", LoadSceneMode.Additive);
            if (operation == null)
            {
                _villageSceneLoading = false;
                SetStatus("No pudimos abrir la aldea. Volvé a intentarlo.", true);
                return;
            }
            operation.completed += _ =>
            {
                _villageSceneLoading = false;
                var loadedScene = SceneManager.GetSceneByName("Village");
                if (loadedScene.IsValid() && loadedScene.isLoaded) SceneManager.SetActiveScene(loadedScene);
                BindVillagePresenter(_pendingVillageCity);
            };
        }

        private void ShowVillageView()
        {
            if (_currentCitySnapshot == null) return;
            CloseMoreMenu();
            _activeGameView = "village";
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            _worldMapTools?.AddToClassList("hidden");
            _worldMapContext?.AddToClassList("hidden");
            _worldMapSearch?.HidePanel();
            SetSelectedNavigation("nav-village");
            HideBuildingPage();
            CloseQueueModal();
            UnloadWorldMapScene(() => LoadVillageScene(_currentCitySnapshot));
        }

        private void ShowWorldMapView()
        {
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(_currentCitySnapshot.worldId) ||
                string.IsNullOrWhiteSpace(_currentCitySnapshot.id))
            {
                SetStatus("El mapa necesita una ciudad activa y su mundo.", true);
                return;
            }
            CloseMoreMenu();
            EtheriaAudioManager.Instance?.SetConstructionSite(false, Vector3.zero);
            _activeGameView = "world";
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            _worldMapTools?.RemoveFromClassList("hidden");
            _worldMapContext?.RemoveFromClassList("hidden");
            if (_worldMapContextWorld != null)
                _worldMapContextWorld.text = !string.IsNullOrWhiteSpace(_selectedWorld?.name)
                    ? _selectedWorld.name
                    : _currentCitySnapshot.worldId;
            SetSelectedNavigation("nav-world");
            HideBuildingPage();
            CloseQueueModal();
            _pendingWorldMapCity = _currentCitySnapshot;
            UnloadVillageScene(() => LoadWorldMapScene(_pendingWorldMapCity));
        }

        private void LoadWorldMapScene(CitySnapshotDto city)
        {
            if (city == null) return;
            _pendingWorldMapCity = city;
            var worldScene = SceneManager.GetSceneByName("WorldMap");
            if (worldScene.IsValid() && worldScene.isLoaded)
            {
                SceneManager.SetActiveScene(worldScene);
                BindWorldMapController(city);
                return;
            }
            if (_worldMapSceneLoading) return;
            _worldMapSceneLoading = true;
            SetStatus("Explorando el mundo…", false);
            var operation = SceneManager.LoadSceneAsync("WorldMap", LoadSceneMode.Additive);
            if (operation == null)
            {
                _worldMapSceneLoading = false;
                SetStatus("No pudimos abrir el mapa. Volvé a intentarlo.", true);
                return;
            }
            operation.completed += _ =>
            {
                _worldMapSceneLoading = false;
                var loaded = SceneManager.GetSceneByName("WorldMap");
                if (loaded.IsValid() && loaded.isLoaded) SceneManager.SetActiveScene(loaded);
                BindWorldMapController(_pendingWorldMapCity);
            };
        }

        private void BindWorldMapController(CitySnapshotDto city)
        {
            if (city == null) return;
            EtheriaAudioManager.Instance?.SetConstructionSite(false, Vector3.zero);
            _worldMapController = FindFirstObjectByType<WorldMapSceneController>();
            if (_worldMapController == null)
            {
                SetStatus("No pudimos preparar el mapa. Volvé a intentarlo.", true);
                return;
            }
            _worldMapController.CampSelected -= OnWorldCampSelected;
            _worldMapController.CampSelected += OnWorldCampSelected;
            _worldMapController.Configure(_api, city.worldId, city.id, city.posX, city.posY, SetStatus);
            _worldMapSearch?.Configure(city.worldId);
            if (_hasPendingChatCoordinate && _pendingChatCoordinateWorldId == city.worldId)
            {
                _worldMapController.CenterOnStrategic(_pendingChatCoordinate.x, _pendingChatCoordinate.y);
                _hasPendingChatCoordinate = false;
                _pendingChatCoordinateWorldId = null;
            }
        }

        private Vector2? GetVisibleMapCenter()
        {
            if (_activeGameView != "world" || _worldMapController == null || !_worldMapController.IsReady ||
                _worldMapController.CameraController == null) return null;
            return _worldMapController.CameraController.Target;
        }

        private void OnSharedChatCoordinateSelected(string worldId, float x, float y)
        {
            if (_currentCitySnapshot == null || string.IsNullOrWhiteSpace(worldId) || worldId != _currentCitySnapshot.worldId)
            {
                SetStatus("Esa ubicación pertenece a otro mundo.", true);
                return;
            }
            _pendingChatCoordinate = new Vector2(x, y);
            _pendingChatCoordinateWorldId = worldId;
            _hasPendingChatCoordinate = true;
            if (_activeGameView != "world")
            {
                ShowWorldMapView();
                return;
            }
            if (_worldMapController != null)
            {
                _worldMapController.CenterOnStrategic(x, y);
                _hasPendingChatCoordinate = false;
                _pendingChatCoordinateWorldId = null;
            }
        }

        private void SetSelectedNavigation(string selectedName)
        {
            _root?.Q<Button>("nav-village")?.EnableInClassList("nav-selected", selectedName == "nav-village");
            _root?.Q<Button>("nav-world")?.EnableInClassList("nav-selected", selectedName == "nav-world");
            _root?.Q<Button>("nav-alliance")?.EnableInClassList("nav-selected", selectedName == "nav-alliance");
            _root?.Q<Button>("nav-mail")?.EnableInClassList("nav-selected", selectedName == "nav-mail");
            _root?.Q<Button>("nav-more")?.EnableInClassList("nav-selected", selectedName == "nav-more");
        }

        private void UnloadWorldMapScene(Action completed = null)
        {
            _worldMapController = null;
            var worldScene = SceneManager.GetSceneByName("WorldMap");
            if (!worldScene.IsValid() || !worldScene.isLoaded)
            {
                completed?.Invoke();
                return;
            }
            var operation = SceneManager.UnloadSceneAsync(worldScene);
            if (operation == null) { completed?.Invoke(); return; }
            operation.completed += _ => completed?.Invoke();
        }

        private void BindVillagePresenter(CitySnapshotDto city)
        {
            _villagePresenter = FindFirstObjectByType<VillageRuntimePresenter>();
            if (_villagePresenter == null)
            {
                SetStatus("No pudimos preparar la aldea. Volvé a intentarlo.", true);
                return;
            }
            _villagePresenter.BuildingSelected -= OnBuildingSelected;
            _villagePresenter.BuildingDeselected -= OnBuildingDeselected;
            _villagePresenter.BuildingSelected += OnBuildingSelected;
            _villagePresenter.BuildingDeselected += OnBuildingDeselected;
            try
            {
                _villagePresenter.BindSnapshot(city);
                var environment = FindFirstObjectByType<EtheriaEnvironmentController>();
                environment?.Configure(_api, city);
                UpdateConstructionAmbience(city);
                SetStatus("", false);
            }
            catch (Exception exception)
            {
                Debug.LogException(exception);
                SetStatus("No se pudo actualizar la aldea. Volvé a intentarlo.", true);
            }
        }

        private void UpdateConstructionAmbience(CitySnapshotDto city)
        {
            var audio = EtheriaAudioManager.Instance;
            if (audio == null) return;
            QueueSnapshotDto activeQueue = null;
            if (city?.buildQueues != null)
            {
                foreach (var queue in city.buildQueues)
                {
                    if (queue != null && !queue.isComplete)
                    {
                        activeQueue = queue;
                        break;
                    }
                }
            }

            if (activeQueue == null || _activeGameView != "village")
            {
                audio.SetConstructionSite(false, Vector3.zero);
                return;
            }

            var slots = FindObjectsByType<VillageBuildingSlot>(FindObjectsInactive.Exclude, FindObjectsSortMode.None);
            foreach (var slot in slots)
            {
                if (slot == null) continue;
                var matchesId = !string.IsNullOrWhiteSpace(activeQueue.buildingId) && slot.BuildingId == activeQueue.buildingId;
                var matchesType = !string.IsNullOrWhiteSpace(activeQueue.buildingType) &&
                                  string.Equals(slot.BuildingType, activeQueue.buildingType, StringComparison.OrdinalIgnoreCase);
                if (matchesId || matchesType)
                {
                    audio.SetConstructionSite(true, slot.transform.position);
                    return;
                }
            }
            audio.SetConstructionSite(false, Vector3.zero);
        }

        private void OnBuildingSelected(VillageBuildingSlot slot)
        {
            if (slot == null) return;
            EtheriaAudioManager.Instance?.PlayBuildingAccent(slot.BuildingType, slot.transform.position);
            _selectedBuilding = slot;
            _buildingTitle.text = slot.DisplayName;
            _buildingLevel.text = "Nivel " + slot.Level;
            _root.Q<Button>("upgrade-building").SetEnabled(!string.IsNullOrWhiteSpace(slot.BuildingId));
            _appRoot?.AddToClassList("building-page-open");
            _buildingPanel.RemoveFromClassList("hidden");
            _buildingPanel.style.display = DisplayStyle.Flex;
        }

        private void OnBuildingDeselected()
        {
            CloseBuildingPanel();
        }

        private void OnPlayerProfileUpdated(UserDto player)
        {
            if (player == null) return;
            _player = player;
            if (_playerLabel != null) _playerLabel.text = string.IsNullOrWhiteSpace(player.name) ? "Jugador" : player.name;
            RenderPlayerBanner();
        }

        private void RenderPlayerBanner()
        {
            if (_playerBanner == null || _playerBannerArt == null) return;
            HeraldryPainter.Bind(_playerBannerArt, _player?.heraldry);
            var secondary = _player?.heraldry?.secondaryColor ?? "#be9a42";
            if (ColorUtility.TryParseHtmlString(secondary, out var trimColor))
            {
                _playerBanner.style.borderTopColor = trimColor;
                _playerBanner.style.borderBottomColor = trimColor;
                _playerBanner.style.borderLeftColor = trimColor;
                _playerBanner.style.borderRightColor = trimColor;
            }
        }

        private void PrepareHudSystemModal()
        {
            _profileSettings?.Close();
            _progression?.Close();
            _communications?.Close();
            _military?.Close();
            _market?.Close();
            _alliance?.Close();
            _hudWorldSystems?.Close();
            CloseQueueModal();
            CloseTrainingModal();
            CloseResearchModal();
            CloseBuildModal();
            CloseMoreMenu();
            HideBuildingPage();
        }

        private void OpenHudNotifications()
        {
            PrepareHudSystemModal();
            _hudWorldSystems?.OpenNotifications();
            RefreshModalHost();
        }

        private void OpenHudActivityFeed()
        {
            PrepareHudSystemModal();
            _hudWorldSystems?.OpenActivityFeed();
            RefreshModalHost();
        }

        private void OpenHudWonder()
        {
            PrepareHudSystemModal();
            _hudWorldSystems?.OpenWonder();
            RefreshModalHost();
        }

        private void OpenHudSeasonStatus()
        {
            PrepareHudSystemModal();
            _hudWorldSystems?.OpenSeasonStatus();
            RefreshModalHost();
        }

        private void OnHudActivitySelected(string type)
        {
            if (string.Equals(type, "TRADE", StringComparison.OrdinalIgnoreCase)) OpenMarket();
            else OpenMilitaryOperations();
        }

        private void OnRealtimeMessageReceived(RealtimeGatewayMessageDto message)
        {
            if (message == null) return;
            _hudWorldSystems?.HandleRealtimeMessage(message);
            if (message.type != "EVENT" || string.IsNullOrWhiteSpace(message.eventType)) return;
            if (!string.IsNullOrWhiteSpace(message.cityId) && !string.Equals(message.cityId, _activeCityId, StringComparison.Ordinal)) return;
            var type = message.eventType.ToUpperInvariant();
            if (type.Contains("CITY") || type.Contains("RESOURCE") || type.Contains("BUILD") || type.Contains("TRAIN") || type.Contains("RESEARCH"))
                RefreshCurrentCitySnapshot(false);
        }

        private void Logout()
        {
            SetStatus("Cerrando sesión…", false);
            _hasPendingChatCoordinate = false;
            _pendingChatCoordinateWorldId = null;
            _pendingChatCoordinate = default;
            _chatDrawer?.ResetSession();
            _hudWorldSystems?.ResetSession();
            _worldMapSearch?.Configure(null);
            _communications?.ResetSession();
            _military?.ResetSession();
            _market?.ResetSession();
            _alliance?.ResetSession();
            _progression?.ResetSession();
            _profileSettings?.ResetSession();
            _api.Logout(response =>
            {
                _player = null;
                _activeCityId = null;
                _currentCitySnapshot = null;
                _selectedBuilding = null;
                _completionRefreshRequested.Clear();
                CloseQueueModal();
                CloseTrainingModal();
                CloseResearchModal();
                CloseBuildModal();
                _selectedTrainingUnit = null;
                _selectedTechId = null;
                _currentTechCatalog = null;
                _selectedBuildType = null;
                _buildRequestPending = false;
                _trainingCount = 1;
                _worlds.Clear();
                _races.Clear();
                _api.ClearLocalSession();
                _activeGameView = "village";
                _worldMapTools?.AddToClassList("hidden");
                _email.value = "";
                _password.value = "";
                UnloadVillageScene();
                UnloadWorldMapScene();
                ShowScreen("welcome");
                SetAuthMode(false);
                SetStatus(response.IsSuccess ? "Sesión cerrada." : DescribeError(response), !response.IsSuccess);
            });
        }

        private void SetBusy(bool busy)
        {
            _submitAuth.SetEnabled(!busy);
            _toggleAuth.SetEnabled(!busy);
        }

        private void ShowScreen(string screen)
        {
            _activeScreen = screen;
            var playing = screen == "city";
            var showWelcome = screen == "welcome";
            _appRoot?.EnableInClassList("game-mode", playing);
            RefreshLandingBackgrounds();
            if (_welcomeLogo != null)
            {
                if (showWelcome)
                {
                    _welcomeLogoFloatStartedAt = Time.unscaledTime;
                    _welcomeLogoFloatSchedule?.Resume();
                }
                else
                {
                    _welcomeLogoFloatSchedule?.Pause();
                    _welcomeLogo.style.translate = new Translate(0, 0, 0);
                }
            }
            if (_preGameBackdrop != null) _preGameBackdrop.style.display = playing || screen == "worlds" ? DisplayStyle.None : DisplayStyle.Flex;
            if (_welcomeScreen != null) _welcomeScreen.style.display = screen == "welcome" ? DisplayStyle.Flex : DisplayStyle.None;
            var welcomeBottomAction = _root?.Q<VisualElement>("welcome-bottom-action");
            if (welcomeBottomAction != null) welcomeBottomAction.style.display = showWelcome ? DisplayStyle.Flex : DisplayStyle.None;
            if (_authScreen != null) _authScreen.style.display = screen == "auth" ? DisplayStyle.Flex : DisplayStyle.None;
            if (_worldScreen != null) _worldScreen.style.display = screen == "worlds" ? DisplayStyle.Flex : DisplayStyle.None;
            if (_cityScreen != null) _cityScreen.style.display = playing ? DisplayStyle.Flex : DisplayStyle.None;
            if (screen == "worlds" && _raceForm != null) _raceForm.style.display = DisplayStyle.None;
        }

        private void RefreshLandingBackgrounds()
        {
            var showWelcome = _activeScreen == "welcome";
            var showLogin = _activeScreen == "auth" && !_registerMode;
            var showRegister = _activeScreen == "auth" && _registerMode;
            var showWorldSelection = _activeScreen == "worlds";
            if (_welcomeBackdrop != null) _welcomeBackdrop.style.display = showWelcome ? DisplayStyle.Flex : DisplayStyle.None;
            if (_loginBackdrop != null) _loginBackdrop.style.display = showLogin ? DisplayStyle.Flex : DisplayStyle.None;
            if (_registerBackdrop != null) _registerBackdrop.style.display = showRegister ? DisplayStyle.Flex : DisplayStyle.None;
            if (_worldBackdrop != null) _worldBackdrop.style.display = showWorldSelection ? DisplayStyle.Flex : DisplayStyle.None;
        }

        private void AnimateWelcomeLogo()
        {
            if (_welcomeLogo == null) return;
            var period = Mathf.Max(0.1f, _welcomeLogoFloatPeriod);
            var phase = (Time.unscaledTime - _welcomeLogoFloatStartedAt) * (Mathf.PI * 2f / period);
            var offset = Mathf.Sin(phase) * _welcomeLogoFloatAmplitude;
            _welcomeLogo.style.translate = new Translate(0, offset, 0);
        }

        private void SetStatus(string message, bool isError)
        {
            if (_status == null) return;
            var inGame = _cityScreen != null && _cityScreen.style.display != DisplayStyle.None;
            if (inGame && !isError && IsRoutineGameProgress(message)) message = "";
            else if (inGame && isError && ContainsTechnicalDiagnostics(message))
                message = "No se pudo completar la acción. Intentá de nuevo.";
            _status.text = message ?? "";
            _status.style.display = string.IsNullOrEmpty(message) ? DisplayStyle.None : DisplayStyle.Flex;
            _status.EnableInClassList("status-error", isError);
            _status.EnableInClassList("status-ok", !isError && !string.IsNullOrEmpty(message));
        }

        private bool IsRoutineGameProgress(string message)
        {
            if (string.IsNullOrWhiteSpace(message) || _cityScreen == null || _cityScreen.style.display == DisplayStyle.None)
                return false;

            string[] internalProgress =
            {
                "Consultando ", "Validando ", "Enviando ", "Solicitando ", "Actualizando el estado", "Cancelando cola",
                "Preparando tu ciudad", "Explorando el mundo", "Iniciando la investigación", "Iniciando la mejora", "Preparando el entrenamiento", "Cancelando la mejora",
                "manifiesto", "chunk ", "EWC1", "EWH1", "LOD", "revisión del terreno", "revision actual", "revisiones distintas", "viewport"
            };
            foreach (var prefix in internalProgress)
            {
                if (message.StartsWith(prefix, StringComparison.OrdinalIgnoreCase) ||
                    message.IndexOf(prefix, StringComparison.OrdinalIgnoreCase) >= 0)
                    return true;
            }
            return false;
        }

        private static bool ContainsTechnicalDiagnostics(string message)
        {
            if (string.IsNullOrWhiteSpace(message)) return false;
            string[] technicalTerms = { "API", "servidor", "snapshot", "UXML", "HTTP", "Build Settings", "Resources/", "Assets/_Etheria/", "3D cargada", "respuesta inicial", "manifiesto", "chunk", "EWC1", "EWH1", "LOD", "viewport", "revisión", "revision", "JSON" };
            foreach (var term in technicalTerms)
                if (message.IndexOf(term, StringComparison.OrdinalIgnoreCase) >= 0) return true;
            return false;
        }

        private void UnloadVillageScene(Action completed = null)
        {
            if (_villagePresenter != null)
            {
                _villagePresenter.BuildingSelected -= OnBuildingSelected;
                _villagePresenter.BuildingDeselected -= OnBuildingDeselected;
            }
            _villagePresenter = null;
            var villageScene = SceneManager.GetSceneByName("Village");
            if (!villageScene.IsValid() || !villageScene.isLoaded)
            {
                completed?.Invoke();
                return;
            }
            var operation = SceneManager.UnloadSceneAsync(villageScene);
            if (operation == null) { completed?.Invoke(); return; }
            operation.completed += _ => completed?.Invoke();
        }

        private static string DescribeError(ApiResponse response)
        {
            if (response == null) return "No pudimos conectar. Revisá tu conexión e intentá de nuevo.";
            var dto = string.IsNullOrWhiteSpace(response.Body) ? null : JsonUtility.FromJson<ApiErrorDto>(response.Body);
            if (dto != null && !string.IsNullOrWhiteSpace(dto.reason) && dto.error == "banned")
                return "Cuenta suspendida: " + dto.reason + (string.IsNullOrWhiteSpace(dto.bannedUntil) ? "" : " · hasta " + dto.bannedUntil);
            if (dto != null && string.Equals(dto.error, "invalid_credentials", StringComparison.OrdinalIgnoreCase))
                return "El correo o la contraseña no coinciden.";
            return "No se pudo completar la acción. Revisá los datos e intentá de nuevo.";
        }

        [Serializable] private sealed class ApiErrorDto { public string error; public string code; public string reason; public string bannedUntil; }
    }
}
