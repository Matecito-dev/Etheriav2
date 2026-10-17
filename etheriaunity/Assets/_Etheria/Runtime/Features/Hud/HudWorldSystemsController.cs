using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Hud
{
    /// <summary>Connects the Unity HUD's world status, operations, public feed, notifications and Wonder to existing API routes.</summary>
    public sealed class HudWorldSystemsController : MonoBehaviour
    {
        private const float ActivityRefreshSeconds = 15f;
        private const float NotificationRefreshSeconds = 30f;
        private const float WorldStatusRefreshSeconds = 60f;
        private const float OpenPanelRefreshSeconds = 30f;
        private static readonly string[] UnitOrder = { "WARRIOR", "ARCHER", "PIKEMAN", "CROSSBOWMAN", "CAVALRY", "SIEGE", "CATAPULT", "SPY" };

        private EtheriaApiClient _api;
        private Action<string, bool> _globalStatus;
        private Action _modalChanged, _refreshCity;
        private Action<string> _openActivityTarget;
        private VisualElement _root;
        private VisualElement _activityRail, _notificationsModal, _activityFeedModal, _wonderModal, _seasonModal, _winterPressureCard;
        private VisualElement _notificationList, _activityFeedList, _activityList, _wonderUnitList;
        private Label _notificationStatus, _activityFeedStatus, _wonderStatus, _seasonStatus;
        private Label _notificationBadge, _activityCount, _worldStatusSeason, _worldStatusEvent;
        private Label _seasonCurrentName, _seasonPhaseCopy, _seasonNextCopy, _seasonEventName, _seasonEventEffect, _seasonNextEvent, _seasonEffectsSummary, _winterPressureSummary;
        private Label _wonderHolder, _wonderHolderDetail, _wonderProgressLabel;
        private VisualElement _wonderProgressFill;
        private Button _wonderAttackButton;
        private readonly List<ActivityDto> _activities = new List<ActivityDto>();
        private readonly List<VisualElement> _activityRows = new List<VisualElement>();
        private readonly List<Label> _activityEtaLabels = new List<Label>();
        private readonly List<ActivityDto> _activityRowItems = new List<ActivityDto>();
        private readonly Dictionary<string, IntegerField> _wonderUnitFields = new Dictionary<string, IntegerField>(StringComparer.Ordinal);
        private CitySnapshotDto _city;
        private string _playerId = "";
        private string _openPanel = "";
        private WonderDto _wonder;
        private double _serverClockOffsetSeconds;
        private float _nextActivityRefreshAt, _nextNotificationRefreshAt, _nextWorldStatusRefreshAt, _nextOpenPanelRefreshAt, _nextCountdownPaintAt;
        private int _generation;
        private bool _initialized, _requestPending;

        public bool IsOpen => !string.IsNullOrEmpty(_openPanel);

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> globalStatus,
            Action modalChanged, Action refreshCity, Action<string> openActivityTarget)
        {
            _api = api;
            _root = root;
            _globalStatus = globalStatus;
            _modalChanged = modalChanged;
            _refreshCity = refreshCity;
            _openActivityTarget = openActivityTarget;
            if (_initialized) return;
            _initialized = true;

            _activityRail = root?.Q<VisualElement>("hud-activity-rail");
            _activityList = root?.Q<VisualElement>("hud-activity-list");
            _activityCount = root?.Q<Label>("hud-activity-count");
            _notificationBadge = root?.Q<Label>("notifications-unread-badge");
            _worldStatusSeason = root?.Q<Label>("world-status-season");
            _worldStatusEvent = root?.Q<Label>("world-status-event");

            _notificationsModal = root?.Q<VisualElement>("notifications-modal");
            _notificationList = root?.Q<ScrollView>("notifications-list");
            _notificationStatus = root?.Q<Label>("notifications-status");
            _activityFeedModal = root?.Q<VisualElement>("activity-feed-modal");
            _activityFeedList = root?.Q<ScrollView>("activity-feed-list");
            _activityFeedStatus = root?.Q<Label>("activity-feed-status");
            _wonderModal = root?.Q<VisualElement>("wonder-modal");
            _wonderStatus = root?.Q<Label>("wonder-status");
            _wonderHolder = root?.Q<Label>("wonder-holder");
            _wonderHolderDetail = root?.Q<Label>("wonder-holder-detail");
            _wonderProgressLabel = root?.Q<Label>("wonder-progress-label");
            _wonderProgressFill = root?.Q<VisualElement>("wonder-progress-fill");
            _wonderUnitList = root?.Q<ScrollView>("wonder-unit-list");
            _wonderAttackButton = root?.Q<Button>("wonder-attack");
            _seasonModal = root?.Q<VisualElement>("season-effects-modal");
            _seasonStatus = root?.Q<Label>("season-effects-status");
            _seasonCurrentName = root?.Q<Label>("season-current-name");
            _seasonPhaseCopy = root?.Q<Label>("season-phase-copy");
            _seasonNextCopy = root?.Q<Label>("season-next-copy");
            _seasonEventName = root?.Q<Label>("season-event-name");
            _seasonEventEffect = root?.Q<Label>("season-event-effect");
            _seasonNextEvent = root?.Q<Label>("season-next-event");
            _seasonEffectsSummary = root?.Q<Label>("season-effects-summary");
            _winterPressureCard = root?.Q<VisualElement>("winter-pressure-card");
            _winterPressureSummary = root?.Q<Label>("winter-pressure-summary");

            root?.Q<Button>("notifications-refresh")?.RegisterCallback<ClickEvent>(_ => RefreshNotifications(false));
            root?.Q<Button>("notifications-read-all")?.RegisterCallback<ClickEvent>(_ => MarkAllNotificationsRead());
            root?.Q<Button>("close-notifications-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("activity-feed-refresh")?.RegisterCallback<ClickEvent>(_ => RefreshActivityFeed(false));
            root?.Q<Button>("close-activity-feed-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("wonder-refresh")?.RegisterCallback<ClickEvent>(_ => RefreshWonder(false));
            root?.Q<Button>("close-wonder-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("season-effects-refresh")?.RegisterCallback<ClickEvent>(_ => RefreshWorldStatus(false));
            root?.Q<Button>("close-season-effects-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("hud-activity-open")?.RegisterCallback<ClickEvent>(_ => OpenActivityFeed());
            _wonderAttackButton?.RegisterCallback<ClickEvent>(_ => AttackWonder());
            HideAllPanels();
            SetBadge(_notificationBadge, 0);
        }

        public void Configure(CitySnapshotDto city, string playerId)
        {
            var changed = _city?.id != (city?.id ?? "") || _city?.worldId != (city?.worldId ?? "") || _playerId != (playerId ?? "");
            _city = city;
            _playerId = playerId ?? "";
            if (!changed)
            {
                if (_openPanel == "wonder") BuildWonderUnits();
                return;
            }
            _generation++;
            _requestPending = false;
            _activities.Clear();
            _activityRows.Clear();
            _activityEtaLabels.Clear();
            _activityRowItems.Clear();
            _activityList?.Clear();
            _notificationList?.Clear();
            _activityFeedList?.Clear();
            _wonderUnitFields.Clear();
            _wonderUnitList?.Clear();
            _wonder = null;
            SetBadge(_notificationBadge, 0);
            Hide(_activityRail);
            var now = Time.unscaledTime;
            _nextActivityRefreshAt = Mathf.Min(_nextActivityRefreshAt, now);
            _nextNotificationRefreshAt = Mathf.Min(_nextNotificationRefreshAt, now);
            _nextWorldStatusRefreshAt = Mathf.Min(_nextWorldStatusRefreshAt, now);
            if (IsConfigured)
            {
                RefreshActivity(true);
                RefreshNotifications(true);
                RefreshWorldStatus(true);
                if (_openPanel == "wonder") RefreshWonder(true);
            }
            else Close();
        }

        public void ResetSession()
        {
            _generation++;
            _requestPending = false;
            _city = null;
            _playerId = "";
            _wonder = null;
            _serverClockOffsetSeconds = 0d;
            _activities.Clear();
            _activityRows.Clear();
            _activityEtaLabels.Clear();
            _activityRowItems.Clear();
            _wonderUnitFields.Clear();
            _activityList?.Clear();
            _notificationList?.Clear();
            _activityFeedList?.Clear();
            _wonderUnitList?.Clear();
            SetBadge(_notificationBadge, 0);
            SetText(_worldStatusSeason, "Estación");
            SetText(_worldStatusEvent, "Sin evento activo");
            Hide(_activityRail);
            Close();
        }

        public void HandleRealtimeMessage(RealtimeGatewayMessageDto message)
        {
            if (!IsConfigured || message == null) return;
            if (message.type == "SNAPSHOT_REQUIRED")
            {
                RefreshActivity(true);
                RefreshNotifications(true);
                if (IsOpen) RefreshOpenPanel(true);
                return;
            }
            if (message.type != "EVENT" || string.IsNullOrWhiteSpace(message.eventType)) return;
            if (!string.IsNullOrWhiteSpace(message.worldId) && message.worldId != _city.worldId) return;
            var type = message.eventType.ToUpperInvariant();
            if (type == "NOTIFICATION_CREATED" || type.Contains("NOTIFICATION")) RefreshNotifications(true);
            if (type.Contains("MOVEMENT") || type.Contains("BATTLE") || type.Contains("RALLY") || type.Contains("CARAVAN") || type.Contains("BARBARIAN"))
                RefreshActivity(true);
            if (type.Contains("WONDER") && _openPanel == "wonder") RefreshWonder(true);
            if ((type.Contains("SEASON") || type.Contains("EVENT")) && IsOpen && _openPanel == "season") RefreshWorldStatus(true);
        }

        public void OpenNotifications()
        {
            OpenPanel("notifications");
            RefreshNotifications(false);
        }

        public void OpenActivityFeed()
        {
            OpenPanel("activity");
            RefreshActivityFeed(false);
        }

        public void OpenWonder()
        {
            OpenPanel("wonder");
            BuildWonderUnits();
            RefreshWonder(false);
        }

        public void OpenSeasonStatus()
        {
            OpenPanel("season");
            RefreshWorldStatus(false);
        }

        public void Close()
        {
            _openPanel = "";
            HideAllPanels();
            _modalChanged?.Invoke();
        }

        private bool IsConfigured => _city != null && !string.IsNullOrWhiteSpace(_city.id) && !string.IsNullOrWhiteSpace(_city.worldId);

        private void OpenPanel(string panel)
        {
            if (!IsConfigured)
            {
                _globalStatus?.Invoke("Primero hay que cargar una ciudad para abrir esta sección.", true);
                return;
            }
            _openPanel = panel;
            HideAllPanels();
            Show(panel == "notifications" ? _notificationsModal : panel == "activity" ? _activityFeedModal : panel == "wonder" ? _wonderModal : _seasonModal);
            _nextOpenPanelRefreshAt = Time.unscaledTime + OpenPanelRefreshSeconds;
            _modalChanged?.Invoke();
        }

        private void HideAllPanels()
        {
            Hide(_notificationsModal);
            Hide(_activityFeedModal);
            Hide(_wonderModal);
            Hide(_seasonModal);
        }

        private void RefreshOpenPanel(bool quiet)
        {
            if (_openPanel == "notifications") RefreshNotifications(quiet);
            else if (_openPanel == "activity") RefreshActivityFeed(quiet);
            else if (_openPanel == "wonder") RefreshWonder(quiet);
            else if (_openPanel == "season") RefreshWorldStatus(quiet);
        }

        private void Update()
        {
            if (!IsConfigured) return;
            var now = Time.unscaledTime;
            if (now >= _nextActivityRefreshAt) RefreshActivity(true);
            if (now >= _nextNotificationRefreshAt) RefreshNotifications(true);
            if (now >= _nextWorldStatusRefreshAt) RefreshWorldStatus(true);
            if (IsOpen && now >= _nextOpenPanelRefreshAt)
            {
                _nextOpenPanelRefreshAt = now + OpenPanelRefreshSeconds;
                RefreshOpenPanel(true);
            }
            if (now >= _nextCountdownPaintAt)
            {
                _nextCountdownPaintAt = now + 1f;
                for (var i = 0; i < _activityEtaLabels.Count && i < _activityRowItems.Count; i++)
                    _activityEtaLabels[i].text = ActivityEta(_activityRowItems[i]);
            }
        }

        private void RefreshActivity(bool quiet)
        {
            if (!IsConfigured) return;
            _nextActivityRefreshAt = Time.unscaledTime + ActivityRefreshSeconds;
            var generation = _generation;
            _api.Get("/city/" + Uri.EscapeDataString(_city.id) + "/activity", response =>
            {
                if (generation != _generation || !IsConfigured) return;
                if (!response.IsSuccess)
                {
                    if (!quiet) _globalStatus?.Invoke("No se pudo actualizar la actividad de la ciudad. " + ErrorText(response), true);
                    return;
                }
                try
                {
                    var data = JsonUtility.FromJson<ActivityResponse>(response.Body);
                    if (DateTimeOffset.TryParse(data?.serverTime, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var serverTime))
                        _serverClockOffsetSeconds = (serverTime - DateTimeOffset.UtcNow).TotalSeconds;
                    _activities.Clear();
                    if (data?.activities != null)
                        foreach (var activity in data.activities) if (activity != null) _activities.Add(activity);
                    RenderActivityRail();
                }
                catch (Exception exception)
                {
                    if (!quiet) { Debug.LogException(exception); _globalStatus?.Invoke("No se pudo mostrar la actividad. Volvé a intentarlo.", true); }
                }
            });
        }

        private void RenderActivityRail()
        {
            if (_activityList == null) return;
            _activityList.Clear();
            _activityRows.Clear();
            _activityEtaLabels.Clear();
            _activityRowItems.Clear();
            if (_activities.Count == 0)
            {
                Hide(_activityRail);
                SetText(_activityCount, "0");
                return;
            }
            Show(_activityRail);
            SetText(_activityCount, _activities.Count > 99 ? "99+" : _activities.Count.ToString(CultureInfo.InvariantCulture));
            var limit = Math.Min(4, _activities.Count);
            for (var i = 0; i < limit; i++)
            {
                var item = _activities[i];
                var row = new Button { name = "hud-activity-entry", userData = item };
                row.AddToClassList("hud-activity-row");
                if (IsThreat(item)) row.AddToClassList("hud-activity-row-threat");
                var title = new Label(item.title ?? ActivityTypeName(item.type)) { name = "hud-activity-row-title", enableRichText = false };
                title.AddToClassList("hud-activity-row-copy");
                var eta = new Label(ActivityEta(item)) { name = "hud-activity-row-eta" };
                eta.AddToClassList("hud-activity-row-eta");
                row.Add(title);
                row.Add(eta);
                row.clicked += () => _openActivityTarget?.Invoke(item.type ?? "");
                _activityList.Add(row);
                _activityRows.Add(row);
                _activityEtaLabels.Add(eta);
                _activityRowItems.Add(item);
            }
        }

        private void RefreshNotifications(bool quiet)
        {
            if (!IsConfigured) return;
            _nextNotificationRefreshAt = Time.unscaledTime + NotificationRefreshSeconds;
            var generation = _generation;
            _api.Get("/notifications", response =>
            {
                if (generation != _generation || !IsConfigured) return;
                if (!response.IsSuccess)
                {
                    if (!quiet && _notificationStatus != null) _notificationStatus.text = "No se pudieron cargar las notificaciones. " + ErrorText(response);
                    return;
                }
                try
                {
                    var data = JsonUtility.FromJson<NotificationsResponse>(response.Body);
                    RenderNotifications(data?.notifications ?? Array.Empty<NotificationDto>());
                    if (_openPanel == "notifications") SetText(_notificationStatus, UnreadCount(data?.notifications) + " sin leer · se sincronizan con la cuenta.");
                }
                catch (Exception exception)
                {
                    if (!quiet && _notificationStatus != null) { Debug.LogException(exception); _notificationStatus.text = "No se pudieron mostrar las notificaciones. Volvé a intentarlo."; }
                }
            });
        }

        private void RenderNotifications(NotificationDto[] items)
        {
            var unread = UnreadCount(items);
            SetBadge(_notificationBadge, unread);
            if (_openPanel != "notifications" || _notificationList == null) return;
            _notificationList.Clear();
            if (items == null || items.Length == 0)
            {
                AddEmpty(_notificationList, "No hay notificaciones nuevas.");
                return;
            }
            foreach (var item in items)
            {
                if (item == null) continue;
                var row = CreateFeedRow(NotificationIcon(item.type), item.title, item.body, TimeAgo(item.createdAt));
                if (!item.read) row.AddToClassList("hud-feed-unread");
                if (!item.read && !string.IsNullOrWhiteSpace(item.id))
                {
                    var mark = new Button { text = "Leído" };
                    mark.AddToClassList("hud-feed-action");
                    var id = item.id;
                    mark.clicked += () => MarkNotificationRead(id);
                    row.Add(mark);
                }
                _notificationList.Add(row);
            }
        }

        private void MarkNotificationRead(string id)
        {
            if (string.IsNullOrWhiteSpace(id)) return;
            _api.PostJson("/notifications/" + Uri.EscapeDataString(id) + "/read", "{}", response =>
            {
                if (!response.IsSuccess) { SetText(_notificationStatus, "No se pudo marcar como leída. " + ErrorText(response)); return; }
                RefreshNotifications(false);
            });
        }

        private void MarkAllNotificationsRead()
        {
            if (_notificationBadge == null || _notificationBadge.ClassListContains("hidden")) return;
            _api.PostJson("/notifications/read-all", "{}", response =>
            {
                if (!response.IsSuccess) { SetText(_notificationStatus, "No se pudieron marcar como leídas. " + ErrorText(response)); return; }
                RefreshNotifications(false);
            });
        }

        private void RefreshActivityFeed(bool quiet)
        {
            if (!IsConfigured) return;
            var generation = _generation;
            _api.Get("/activity?limit=50", response =>
            {
                if (generation != _generation || !IsConfigured || _openPanel != "activity") return;
                if (!response.IsSuccess)
                {
                    if (!quiet) SetText(_activityFeedStatus, "No se pudo consultar la crónica. " + ErrorText(response));
                    return;
                }
                try
                {
                    var data = JsonUtility.FromJson<ActivityFeedResponse>(response.Body);
                    RenderActivityFeed(data?.feed ?? Array.Empty<ActivityFeedItemDto>());
                    SetText(_activityFeedStatus, "Actividad pública del mundo activo · últimos acontecimientos.");
                }
                catch (Exception exception)
                {
                    if (!quiet) { Debug.LogException(exception); SetText(_activityFeedStatus, "No se pudo mostrar la crónica. Volvé a intentarlo."); }
                }
            });
        }

        private void RenderActivityFeed(ActivityFeedItemDto[] items)
        {
            if (_activityFeedList == null) return;
            _activityFeedList.Clear();
            if (items == null || items.Length == 0)
            {
                AddEmpty(_activityFeedList, "Todavía no hay acontecimientos públicos.");
                return;
            }
            foreach (var item in items)
            {
                if (item == null) continue;
                var title = string.IsNullOrWhiteSpace(item.actorName) ? ActivityTypeName(item.type) : item.actorName + " · " + ActivityTypeName(item.type);
                var body = ActivityPayloadSummary(item);
                _activityFeedList.Add(CreateFeedRow(ActivityFeedIcon(item.type), title, body, TimeAgo(item.createdAt)));
            }
        }

        private void RefreshWorldStatus(bool quiet)
        {
            if (!IsConfigured) return;
            _nextWorldStatusRefreshAt = Time.unscaledTime + WorldStatusRefreshSeconds;
            var generation = _generation;
            var worldId = Uri.EscapeDataString(_city.worldId);
            var seasonReady = false;
            var eventReady = false;
            var winterReady = false;
            SeasonDto season = null;
            EventsResponse eventData = null;
            WinterPressureDto winter = null;

            Action finish = () =>
            {
                if (generation != _generation || !IsConfigured || !seasonReady || !eventReady || !winterReady) return;
                RenderWorldStatus(season, eventData, winter);
                if (_openPanel == "season") SetText(_seasonStatus, "Estación y calendario de eventos actualizados.");
            };

            _api.Get("/world/season?worldId=" + worldId, response =>
            {
                seasonReady = true;
                if (response.IsSuccess)
                {
                    try { season = JsonUtility.FromJson<SeasonResponse>(response.Body)?.season; }
                    catch (Exception exception) { if (!quiet) { Debug.LogException(exception); SetText(_seasonStatus, "No se pudo mostrar la estación. Volvé a intentarlo."); } }
                }
                else if (!quiet) SetText(_seasonStatus, "No se pudo cargar la estación. " + ErrorText(response));
                finish();
            });
            _api.Get("/events/current", response =>
            {
                eventReady = true;
                if (response.IsSuccess)
                {
                    try { eventData = JsonUtility.FromJson<EventsResponse>(response.Body); }
                    catch (Exception exception) { if (!quiet) { Debug.LogException(exception); SetText(_seasonStatus, "No se pudo mostrar el calendario. Volvé a intentarlo."); } }
                }
                else if (!quiet) SetText(_seasonStatus, "No se pudo cargar el calendario de eventos. " + ErrorText(response));
                finish();
            });
            _api.Get("/world/winter-pressure/" + Uri.EscapeDataString(_city.id), response =>
            {
                winterReady = true;
                if (response.IsSuccess)
                {
                    try { winter = JsonUtility.FromJson<WinterPressureDto>(response.Body); }
                    catch (Exception exception) { if (!quiet) { Debug.LogException(exception); SetText(_seasonStatus, "No se pudo mostrar el efecto del invierno. Volvé a intentarlo."); } }
                }
                else if (!quiet) SetText(_seasonStatus, "No se pudo consultar el efecto del invierno. " + ErrorText(response));
                finish();
            });
        }

        private void RenderWorldStatus(SeasonDto season, EventsResponse events, WinterPressureDto winter)
        {
            var seasonName = SeasonName(season?.currentSeason);
            SetText(_worldStatusSeason, seasonName);
            var currentEvent = events?.current;
            var todayEvent = events?.today;
            var eventName = !string.IsNullOrWhiteSpace(currentEvent?.name) ? currentEvent.name
                : !string.IsNullOrWhiteSpace(todayEvent?.name) ? "Hoy · " + todayEvent.name : "Sin evento activo";
            SetText(_worldStatusEvent, eventName);

            SetText(_seasonCurrentName, seasonName);
            var phase = !string.IsNullOrWhiteSpace(season?.phase) ? season.phase : "—";
            var intensity = season != null ? Mathf.Clamp01(season.intensity) * 100f : 0f;
            SetText(_seasonPhaseCopy, "Fase " + PhaseName(phase) + (season != null ? " · intensidad " + intensity.ToString("0", CultureInfo.CurrentCulture) + "%" : ""));
            SetText(_seasonNextCopy, "Próxima transición · " + (!string.IsNullOrWhiteSpace(season?.endsAt) ? "en " + Remaining(season.endsAt) + " · " + SeasonName(season.nextSeason) : "sin fecha recibida"));

            if (currentEvent != null)
            {
                SetText(_seasonEventName, currentEvent.name ?? "Evento activo");
                SetText(_seasonEventEffect, (currentEvent.summary ?? "Efecto activo") + (currentEvent.effect != null ? " · " + EffectName(currentEvent.effect.type, currentEvent.effect.value) : ""));
                SetText(_seasonNextEvent, "Finaliza " + (!string.IsNullOrWhiteSpace(currentEvent.endsAt) ? "en " + Remaining(currentEvent.endsAt) : "según el calendario UTC"));
            }
            else if (todayEvent != null)
            {
                SetText(_seasonEventName, "Hoy · " + (todayEvent.name ?? "sin evento"));
                SetText(_seasonEventEffect, todayEvent.summary ?? "El horario está expresado en UTC.");
                SetText(_seasonNextEvent, "Empieza " + (!string.IsNullOrWhiteSpace(todayEvent.startsAt) ? "en " + Remaining(todayEvent.startsAt) : "a las 20:00 UTC"));
            }
            else
            {
                SetText(_seasonEventName, "No hay un evento activo");
                SetText(_seasonEventEffect, "El calendario semanal se consulta al abrir Eventos.");
                SetText(_seasonNextEvent, "Próximo evento · " + (events?.next?.name ?? "sin datos"));
            }

            var pressureVisible = winter != null && (winter.isWinter || winter.winterState != null && winter.winterState.isStarving);
            SetVisible(_winterPressureCard, pressureVisible);
            if (pressureVisible)
            {
                var risk = winter.winterState != null && winter.winterState.isStarving ? " · ¡hambruna activa!" : "";
                var hours = winter.hoursUntilStarvation >= 999999 ? "sin riesgo por alimento" : "reserva en " + Math.Max(0, winter.hoursUntilStarvation).ToString(CultureInfo.InvariantCulture) + " h";
                SetText(_winterPressureSummary, (winter.zone?.name ?? "Zona de la ciudad") + " · alimento " + FormatNumber(winter.currentFood) + " · neto " + FormatSigned(winter.netFoodPerHour) + "/h · " + hours + risk);
            }

            SetText(_seasonEffectsSummary, SeasonEffectSummary(season, currentEvent, winter));
        }

        private void RefreshWonder(bool quiet)
        {
            if (!IsConfigured) return;
            var generation = _generation;
            _api.Get("/wonder", response =>
            {
                if (generation != _generation || !IsConfigured || _openPanel != "wonder") return;
                if (!response.IsSuccess)
                {
                    if (!quiet) SetText(_wonderStatus, "No se pudo consultar La Maravilla. " + ErrorText(response));
                    return;
                }
                try
                {
                    _wonder = JsonUtility.FromJson<WonderResponse>(response.Body)?.wonder;
                    RenderWonder();
                }
                catch (Exception exception)
                {
                    if (!quiet) { Debug.LogException(exception); SetText(_wonderStatus, "No se pudo mostrar La Maravilla. Volvé a intentarlo."); }
                }
            });
        }

        private void RenderWonder()
        {
            if (_wonder == null) { SetText(_wonderStatus, "Aún no hay una Maravilla activa."); return; }
            var daysToWin = Mathf.Max(1, _wonder.daysToWin);
            var days = Mathf.Max(0f, _wonder.daysControlled);
            var percent = Mathf.Clamp01(days / daysToWin);
            SetText(_wonderHolder, string.IsNullOrWhiteSpace(_wonder.holderAllianceName) ? "La Maravilla no tiene dueño" : _wonder.holderAllianceName);
            SetText(_wonderHolderDetail, string.IsNullOrWhiteSpace(_wonder.holderCityName)
                ? "La alianza que la controle durante " + daysToWin + " días ganará la temporada."
                : "Control desde " + _wonder.holderCityName + " · se requieren " + daysToWin + " días.");
            SetText(_wonderProgressLabel, days.ToString("0.#", CultureInfo.CurrentCulture) + " / " + daysToWin + " días");
            if (_wonderProgressFill != null) _wonderProgressFill.style.width = Length.Percent(percent * 100f);
            SetText(_wonderStatus, "Prepara tu alianza y tropas antes de iniciar un asedio.");
            BuildWonderUnits();
        }

        private void BuildWonderUnits()
        {
            if (_wonderUnitList == null || _city == null) return;
            _wonderUnitList.Clear();
            _wonderUnitFields.Clear();
            var byType = new Dictionary<string, int>(StringComparer.Ordinal);
            if (_city.units != null)
                foreach (var unit in _city.units)
                    if (unit != null && !string.IsNullOrWhiteSpace(unit.type)) byType[unit.type] = Math.Max(0, unit.count);
            var hasAny = false;
            foreach (var type in UnitOrder)
            {
                if (!byType.TryGetValue(type, out var owned) || owned <= 0) continue;
                hasAny = true;
                var row = new VisualElement();
                row.AddToClassList("hud-wonder-unit-row");
                var name = new Label(UnitName(type));
                name.AddToClassList("hud-wonder-unit-name");
                row.Add(name);
                var amount = new IntegerField { value = 0, tooltip = "Disponibles: " + owned.ToString("N0", CultureInfo.CurrentCulture) };
                amount.AddToClassList("hud-wonder-unit-count");
                amount.RegisterValueChangedCallback(evt =>
                {
                    var clamped = Mathf.Clamp(evt.newValue, 0, owned);
                    if (clamped != evt.newValue) amount.SetValueWithoutNotify(clamped);
                });
                row.Add(amount);
                _wonderUnitFields[type] = amount;
                _wonderUnitList.Add(row);
            }
            if (!hasAny) AddEmpty(_wonderUnitList, "No hay tropas disponibles para seleccionar.");
        }

        private void AttackWonder()
        {
            if (_requestPending || !IsConfigured) return;
            var units = new List<AttackUnitRequestDto>();
            foreach (var pair in _wonderUnitFields)
            {
                var count = Mathf.Max(0, pair.Value?.value ?? 0);
                if (count > 0) units.Add(new AttackUnitRequestDto { type = pair.Key, count = count });
            }
            if (units.Count == 0) { SetText(_wonderStatus, "Elegí al menos una unidad para iniciar el asedio."); return; }
            _requestPending = true;
            _wonderAttackButton?.SetEnabled(false);
            SetText(_wonderStatus, "Resolviendo el asedio…");
            var request = new WonderAttackRequest { cityId = _city.id, units = units.ToArray() };
            _api.PostJson("/wonder/attack", JsonUtility.ToJson(request), response =>
            {
                _requestPending = false;
                _wonderAttackButton?.SetEnabled(true);
                if (!response.IsSuccess)
                {
                    SetText(_wonderStatus, "No se pudo iniciar el asedio. " + ErrorText(response));
                    return;
                }
                try
                {
                    var result = JsonUtility.FromJson<WonderAttackResponse>(response.Body);
                    SetText(_wonderStatus, result?.message ?? "Asedio resuelto.");
                    _refreshCity?.Invoke();
                    RefreshWonder(false);
                }
                catch (Exception exception) { Debug.LogException(exception); SetText(_wonderStatus, "No se pudo mostrar el resultado del asedio."); }
            });
        }

        private static VisualElement CreateFeedRow(string iconClass, string title, string body, string meta)
        {
            var row = new VisualElement();
            row.AddToClassList("hud-feed-row");
            var icon = new VisualElement();
            icon.AddToClassList("hud-feed-icon");
            icon.AddToClassList(iconClass);
            row.Add(icon);
            var copy = new VisualElement();
            copy.AddToClassList("hud-feed-copy");
            var heading = new Label(title ?? "Aviso") { enableRichText = false };
            heading.AddToClassList("hud-feed-title");
            copy.Add(heading);
            if (!string.IsNullOrWhiteSpace(body))
            {
                var text = new Label(body) { enableRichText = false };
                text.AddToClassList("hud-feed-body");
                copy.Add(text);
            }
            if (!string.IsNullOrWhiteSpace(meta))
            {
                var timestamp = new Label(meta);
                timestamp.AddToClassList("hud-feed-meta");
                copy.Add(timestamp);
            }
            row.Add(copy);
            return row;
        }

        private static void AddEmpty(VisualElement list, string message)
        {
            if (list == null) return;
            var empty = new Label(message) { enableRichText = false };
            empty.AddToClassList("hud-feed-empty");
            list.Add(empty);
        }

        private string ActivityEta(ActivityDto item)
        {
            if (item == null) return "—";
            var isReturning = string.Equals(item.status, "RETURNING", StringComparison.OrdinalIgnoreCase);
            var end = isReturning && !string.IsNullOrWhiteSpace(item.returnsAt) ? item.returnsAt
                : !string.IsNullOrWhiteSpace(item.arrivesAt) ? item.arrivesAt : item.launchAt;
            if (!DateTimeOffset.TryParse(end, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var deadline)) return "—";
            var remaining = Math.Max(0, (long)Math.Ceiling((deadline - ServerNow).TotalSeconds));
            var prefix = isReturning ? "Vuelve " : string.Equals(item.type, "RALLY", StringComparison.OrdinalIgnoreCase) ? "Sale " : "Llega ";
            return prefix + FormatDuration(remaining);
        }

        private static bool IsThreat(ActivityDto item)
        {
            return item != null && ((item.type ?? "").IndexOf("BARBARIAN_RAID", StringComparison.OrdinalIgnoreCase) >= 0 ||
                (item.type ?? "").IndexOf("ATTACK", StringComparison.OrdinalIgnoreCase) >= 0 && (item.title ?? "").StartsWith("Defensa", StringComparison.OrdinalIgnoreCase));
        }

        private static int UnreadCount(NotificationDto[] items)
        {
            var count = 0;
            if (items != null) foreach (var item in items) if (item != null && !item.read) count++;
            return count;
        }

        private static string NotificationIcon(string type)
        {
            var value = (type ?? "").ToUpperInvariant();
            if (value.Contains("ATTACK") || value.Contains("BATTLE")) return "hud-feed-icon-threat";
            if (value.Contains("RALLY") || value.Contains("ALLIANCE")) return "hud-feed-icon-alliance";
            if (value.Contains("SEASON") || value.Contains("EVENT")) return "hud-feed-icon-season";
            return "hud-feed-icon-notification";
        }

        private static string ActivityFeedIcon(string type)
        {
            var value = (type ?? "").ToUpperInvariant();
            if (value.Contains("BATTLE") || value.Contains("CONQUER") || value.Contains("BARBARIAN")) return "hud-feed-icon-threat";
            if (value.Contains("ALLIANCE") || value.Contains("PLAYER_JOINED") || value.Contains("RALLY")) return "hud-feed-icon-alliance";
            if (value.Contains("WONDER")) return "hud-feed-icon-season";
            return "hud-feed-icon-notification";
        }

        private static string ActivityTypeName(string type)
        {
            switch ((type ?? "").ToUpperInvariant())
            {
                case "CITY_CONQUERED": return "Ciudad conquistada";
                case "WONDER_CAPTURED": return "La Maravilla fue tomada";
                case "WONDER_SIEGE_STARTED": return "Asedio a La Maravilla";
                case "WONDER_VICTORY": return "Victoria de temporada";
                case "BATTLE_MAJOR_VICTORY": return "Victoria importante";
                case "BARBARIAN_CAMP_CLEARED": return "Campamento despejado";
                case "ALLIANCE_FORMED": return "Alianza fundada";
                case "PLAYER_JOINED": return "Nuevo miembro";
                case "FIRST_VICTORY": return "Primera victoria";
                case "RALLY_LAUNCHED": return "Rally lanzado";
                case "ACHIEVEMENT_UNLOCKED": return "Logro desbloqueado";
                case "WORLD_BARBARIAN_CLASH": return "Choque bárbaro";
                case "WORLD_BARBARIAN_WARLORD": return "Señor de guerra bárbaro";
                case "ATTACK": return "Ataque o defensa";
                case "BARBARIAN_ATTACK": return "Expedición bárbara";
                case "BARBARIAN_RAID": return "Incursión bárbara";
                case "TRADE": return "Caravana";
                case "ESPIONAGE": return "Espionaje";
                case "RALLY": return "Rally de alianza";
                default: return string.IsNullOrWhiteSpace(type) ? "Actividad del mundo" : type.Replace('_', ' ');
            }
        }

        private static string ActivityPayloadSummary(ActivityFeedItemDto item)
        {
            if (item?.payload == null) return "Acontecimiento reciente en el mundo.";
            if (!string.IsNullOrWhiteSpace(item.payload.defenderName)) return "Objetivo · " + item.payload.defenderName;
            if (!string.IsNullOrWhiteSpace(item.payload.capturedBy)) return "Tomada por · " + item.payload.capturedBy;
            if (!string.IsNullOrWhiteSpace(item.payload.cityName)) return "Ciudad · " + item.payload.cityName;
            if (!string.IsNullOrWhiteSpace(item.payload.loser)) return "Resultado · " + item.payload.loser;
            return "Acontecimiento reciente en el mundo.";
        }

        private static string SeasonName(string value)
        {
            switch ((value ?? "").ToUpperInvariant())
            {
                case "SPRING": return "Primavera";
                case "SUMMER": return "Verano";
                case "AUTUMN": return "Otoño";
                case "WINTER": return "Invierno";
                default: return string.IsNullOrWhiteSpace(value) ? "Estación no disponible" : value;
            }
        }

        private static string PhaseName(string value)
        {
            switch ((value ?? "").ToUpperInvariant())
            {
                case "START": return "inicial";
                case "PEAK": return "máxima";
                case "TRANSITION": return "transición";
                default: return string.IsNullOrWhiteSpace(value) ? "no disponible" : value;
            }
        }

        private static string EffectName(string type, float value)
        {
            var percent = ((value - 1f) * 100f).ToString("+0;-0;0", CultureInfo.CurrentCulture) + "%";
            switch ((type ?? "").ToUpperInvariant())
            {
                case "BARBARIAN_LOOT_MULTIPLIER": return "Botín bárbaro " + (value == 2f ? "x2" : "x" + value.ToString("0.#", CultureInfo.CurrentCulture));
                case "MARKET_FEE_MULTIPLIER": return value <= 0f ? "sin comisión" : "comisión x" + value.ToString("0.#", CultureInfo.CurrentCulture);
                case "PVP_LOOT_MULTIPLIER": return "saqueo PvP " + percent;
                case "RESEARCH_SPEED_MULTIPLIER": return "investigación x" + value.ToString("0.#", CultureInfo.CurrentCulture);
                case "PRODUCTION_MULTIPLIER": return "producción " + percent;
                case "WONDER_ACTIVE": return "asedio de temporada activo";
                case "TRAINING_SPEED_MULTIPLIER": return "entrenamiento x" + value.ToString("0.#", CultureInfo.CurrentCulture);
                default: return string.IsNullOrWhiteSpace(type) ? "Efecto activo" : type.Replace('_', ' ') + " · " + value.ToString("0.##", CultureInfo.CurrentCulture);
            }
        }

        private static string SeasonEffectSummary(SeasonDto season, EventItemDto activeEvent, WinterPressureDto winter)
        {
            var lines = new List<string>();
            if (season != null) lines.Add(SeasonName(season.currentSeason) + " · fase " + PhaseName(season.phase) + " · intensidad " + (Mathf.Clamp01(season.intensity) * 100f).ToString("0", CultureInfo.CurrentCulture) + "%.");
            if (activeEvent?.effect != null) lines.Add("Evento · " + EffectName(activeEvent.effect.type, activeEvent.effect.value) + ". " + (activeEvent.summary ?? ""));
            if (winter != null && winter.isWinter)
                lines.Add("Invierno · " + (winter.zone?.name ?? "zona") + " · alimento neto " + FormatSigned(winter.netFoodPerHour) + "/h · consumo, reservas y penalizaciones.");
            if (lines.Count == 0) lines.Add("No hay efectos especiales activos ahora.");
            return string.Join("\n", lines);
        }

        private static string UnitName(string type)
        {
            switch (type)
            {
                case "WARRIOR": return "Guerreros";
                case "ARCHER": return "Arqueros";
                case "PIKEMAN": return "Piqueros";
                case "CROSSBOWMAN": return "Ballesteros";
                case "CAVALRY": return "Caballería";
                case "SIEGE": return "Asedio";
                case "CATAPULT": return "Catapultas";
                case "SPY": return "Espías";
                default: return type;
            }
        }

        private string TimeAgo(string raw)
        {
            if (!DateTimeOffset.TryParse(raw, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var created)) return "";
            var minutes = Math.Max(0, (long)(ServerNow - created).TotalMinutes);
            if (minutes < 1) return "Ahora";
            if (minutes < 60) return "Hace " + minutes + " min";
            var hours = minutes / 60;
            if (hours < 24) return "Hace " + hours + " h";
            return "Hace " + (hours / 24) + " d";
        }

        private string Remaining(string raw)
        {
            if (!DateTimeOffset.TryParse(raw, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var date)) return "sin fecha";
            var seconds = Math.Max(0, (long)Math.Ceiling((date - ServerNow).TotalSeconds));
            return FormatDuration(seconds);
        }

        private DateTimeOffset ServerNow => DateTimeOffset.UtcNow.AddSeconds(_serverClockOffsetSeconds);

        private static string FormatDuration(long seconds)
        {
            seconds = Math.Max(0, seconds);
            var span = TimeSpan.FromSeconds(seconds);
            if (span.TotalDays >= 1) return ((int)span.TotalDays).ToString(CultureInfo.InvariantCulture) + "d " + span.Hours.ToString("00", CultureInfo.InvariantCulture) + "h";
            if (span.TotalHours >= 1) return ((int)span.TotalHours).ToString(CultureInfo.InvariantCulture) + "h " + span.Minutes.ToString("00", CultureInfo.InvariantCulture) + "m";
            return span.Minutes.ToString("00", CultureInfo.InvariantCulture) + ":" + span.Seconds.ToString("00", CultureInfo.InvariantCulture);
        }

        private static string FormatNumber(long value) => value.ToString("N0", CultureInfo.CurrentCulture);
        private static string FormatSigned(float value) => (value >= 0 ? "+" : "") + value.ToString("0.#", CultureInfo.CurrentCulture);
        private static void SetText(Label label, string text) { if (label != null) label.text = text ?? ""; }
        private static void Show(VisualElement element) { if (element == null) return; element.RemoveFromClassList("hidden"); element.style.display = DisplayStyle.Flex; }
        private static void Hide(VisualElement element) { if (element == null) return; element.AddToClassList("hidden"); element.style.display = DisplayStyle.None; }
        private static void SetVisible(VisualElement element, bool visible) { if (element == null) return; element.EnableInClassList("hidden", !visible); element.style.display = visible ? DisplayStyle.Flex : DisplayStyle.None; }
        private static void SetBadge(Label badge, int count)
        {
            if (badge == null) return;
            if (count <= 0) { badge.text = ""; badge.AddToClassList("hidden"); return; }
            badge.RemoveFromClassList("hidden");
            badge.text = count > 99 ? "99+" : count.ToString(CultureInfo.InvariantCulture);
        }

        private static string ErrorText(ApiResponse response)
        {
            return "Revisá tu conexión e intentá de nuevo.";
        }

        [Serializable] private sealed class ActivityResponse { public ActivityDto[] activities; public string serverTime; }
        [Serializable] private sealed class ActivityDto { public string id; public string type; public string status; public string title; public string startedAt; public string arrivesAt; public string returnsAt; public string launchAt; }
        [Serializable] private sealed class NotificationsResponse { public NotificationDto[] notifications; }
        [Serializable] private sealed class NotificationDto { public string id; public string type; public string title; public string body; public bool read; public string createdAt; }
        [Serializable] private sealed class ActivityFeedResponse { public ActivityFeedItemDto[] feed; }
        [Serializable] private sealed class ActivityFeedItemDto { public string id; public string type; public string actorName; public ActivityPayloadDto payload; public string createdAt; }
        [Serializable] private sealed class ActivityPayloadDto { public string defenderName; public string capturedBy; public string cityName; public string loser; }
        [Serializable] private sealed class SeasonResponse { public SeasonDto season; }
        [Serializable] private sealed class SeasonDto { public string currentSeason; public string nextSeason; public string phase; public float intensity; public string startedAt; public string endsAt; public string peakAt; public string transitionAt; }
        [Serializable] private sealed class EventsResponse { public EventItemDto current; public EventItemDto today; public EventItemDto next; }
        [Serializable] private sealed class EventItemDto { public string name; public string summary; public string startsAt; public string endsAt; public EventEffectDto effect; }
        [Serializable] private sealed class EventEffectDto { public string type; public float value; }
        [Serializable] private sealed class WinterPressureDto { public bool isWinter; public string currentSeason; public WinterZoneDto zone; public float netFoodPerHour; public int hoursUntilStarvation; public long currentFood; public WinterStateDto winterState; }
        [Serializable] private sealed class WinterZoneDto { public string name; public float intensity; }
        [Serializable] private sealed class WinterStateDto { public bool isStarving; public float combatPenalty; }
        [Serializable] private sealed class WonderResponse { public WonderDto wonder; }
        [Serializable] private sealed class WonderDto { public string id; public string holderAllianceId; public string holderAllianceName; public string holderCityId; public string holderCityName; public float daysControlled; public int daysToWin; public string controlStartedAt; }
        [Serializable] private sealed class WonderAttackRequest { public string cityId; public AttackUnitRequestDto[] units; }
        [Serializable] private sealed class WonderAttackResponse { public bool success; public bool attackerWins; public string message; public string error; }
        [Serializable] private sealed class ApiErrorDto { public string error; }
    }
}
