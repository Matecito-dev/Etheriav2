using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Communication
{
    /// <summary>REST-backed mailbox and game/battle reports. All data and read state stay server-owned.</summary>
    public sealed class MailReportsController : MonoBehaviour
    {
        private EtheriaApiClient _api;
        private VisualElement _root, _modal, _messageList, _messageDetail, _reportList, _reportDetail, _compose;
        private Label _status, _unread, _mailTitle, _mailMeta, _mailBody, _reportTitle, _reportMeta, _reportBody;
        private Button _mailReadButton, _reportReadButton, _sendButton;
        private DropdownField _recipient;
        private TextField _subject, _body;
        private VisualTreeAsset _mailTemplate, _gameReportTemplate, _battleReportTemplate;
        private Action<string, bool> _globalStatus;
        private Action _modalChanged;
        private string _cityId = "", _worldId = "", _playerId = "", _activeTab = "inbox";
        private string _selectedMailId = "", _selectedReportId = "";
        private bool _selectedReportIsBattle, _mailPending, _reportPending, _sendPending, _citiesPending;
        private int _identityGeneration;
        private MailMessagesResponseDto _mailData;
        private GameReportsResponseDto _gameReports;
        private BattleReportsResponseDto _battleReports;
        private readonly List<PublicCityDto> _recipientCities = new List<PublicCityDto>();
        private readonly List<string> _recipientLabels = new List<string>();
        private readonly Dictionary<string, string> _recipientIdByLabel = new Dictionary<string, string>(StringComparer.Ordinal);
        private int _initialMailUnread, _initialGameUnread, _initialBattleUnread;

        public bool IsOpen { get; private set; }

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> globalStatus, Action modalChanged)
        {
            _api = api;
            _root = root;
            _globalStatus = globalStatus;
            _modalChanged = modalChanged;
            _mailTemplate = Resources.Load<VisualTreeAsset>("MailMessageOption");
            _gameReportTemplate = Resources.Load<VisualTreeAsset>("GameReportOption");
            _battleReportTemplate = Resources.Load<VisualTreeAsset>("BattleReportOption");

            _modal = root?.Q<VisualElement>("communications-modal");
            _messageList = root?.Q<VisualElement>("communications-message-list");
            _messageDetail = root?.Q<VisualElement>("communications-message-detail");
            _reportList = root?.Q<VisualElement>("communications-report-list");
            _reportDetail = root?.Q<VisualElement>("communications-report-detail");
            _compose = root?.Q<VisualElement>("communications-compose");
            _status = root?.Q<Label>("communications-status");
            _unread = root?.Q<Label>("communications-unread");
            _mailTitle = root?.Q<Label>("communications-detail-title");
            _mailMeta = root?.Q<Label>("communications-detail-meta");
            _mailBody = root?.Q<Label>("communications-detail-body");
            _reportTitle = root?.Q<Label>("communications-report-title");
            _reportMeta = root?.Q<Label>("communications-report-meta");
            _reportBody = root?.Q<Label>("communications-report-body");
            _mailReadButton = root?.Q<Button>("communications-toggle-read");
            _reportReadButton = root?.Q<Button>("communications-report-read");
            _recipient = root?.Q<DropdownField>("communications-recipient");
            _subject = root?.Q<TextField>("communications-subject");
            _body = root?.Q<TextField>("communications-body");
            _sendButton = root?.Q<Button>("communications-send");

            root?.Q<Button>("communications-refresh")?.RegisterCallback<ClickEvent>(_ => RefreshActiveTab());
            root?.Q<Button>("close-communications")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("communications-tab-inbox")?.RegisterCallback<ClickEvent>(_ => SetTab("inbox"));
            root?.Q<Button>("communications-tab-sent")?.RegisterCallback<ClickEvent>(_ => SetTab("sent"));
            root?.Q<Button>("communications-tab-reports")?.RegisterCallback<ClickEvent>(_ => SetTab("reports"));
            root?.Q<Button>("communications-tab-compose")?.RegisterCallback<ClickEvent>(_ => SetTab("compose"));
            _mailReadButton?.RegisterCallback<ClickEvent>(_ => ToggleSelectedMailRead());
            _reportReadButton?.RegisterCallback<ClickEvent>(_ => MarkSelectedReportRead());
            _sendButton?.RegisterCallback<ClickEvent>(_ => SendMail());
            if (_modal != null) _modal.AddToClassList("hidden");
        }

        public void Configure(string cityId, string worldId, string playerId, UnreadCountsDto initialUnread)
        {
            var changed = _cityId != cityId || _worldId != worldId || _playerId != playerId;
            if (changed)
            {
                _identityGeneration++;
                _mailData = null;
                _gameReports = null;
                _battleReports = null;
                _mailPending = _reportPending = _sendPending = _citiesPending = false;
                _recipientCities.Clear();
                _recipientLabels.Clear();
                _recipientIdByLabel.Clear();
                _selectedMailId = _selectedReportId = "";
            }
            _cityId = cityId ?? "";
            _worldId = worldId ?? "";
            _playerId = playerId ?? "";
            _initialMailUnread = Math.Max(0, initialUnread?.mail ?? 0);
            _initialGameUnread = Math.Max(0, initialUnread?.gameReports ?? 0);
            _initialBattleUnread = Math.Max(0, initialUnread?.battleReports ?? 0);
            UpdateUnreadBadges();
            if (changed && IsOpen) RefreshActiveTab();
        }

        public void Open(bool showReports)
        {
            if (string.IsNullOrWhiteSpace(_cityId) || string.IsNullOrWhiteSpace(_playerId))
            {
                _globalStatus?.Invoke("Primero hay que cargar una ciudad para consultar el correo.", true);
                return;
            }
            IsOpen = true;
            if (_modal != null)
            {
                _modal.RemoveFromClassList("hidden");
                _modal.style.display = DisplayStyle.Flex;
            }
            _modalChanged?.Invoke();
            SetTab(showReports ? "reports" : "inbox");
            RefreshActiveTab();
        }

        public void Close()
        {
            IsOpen = false;
            if (_modal != null) _modal.AddToClassList("hidden");
            _modalChanged?.Invoke();
        }

        public void ResetSession()
        {
            _identityGeneration++;
            _cityId = _worldId = _playerId = _selectedMailId = _selectedReportId = "";
            _mailData = null;
            _gameReports = null;
            _battleReports = null;
            _recipientCities.Clear();
            _recipientLabels.Clear();
            _recipientIdByLabel.Clear();
            _mailPending = _reportPending = _sendPending = _citiesPending = false;
            _initialMailUnread = _initialGameUnread = _initialBattleUnread = 0;
            _subject?.SetValueWithoutNotify("");
            _body?.SetValueWithoutNotify("");
            _messageList?.Clear();
            _reportList?.Clear();
            SetLocalStatus("");
            UpdateUnreadBadges();
            Close();
        }

        private void SetTab(string tab)
        {
            _activeTab = tab;
            _selectedMailId = _selectedReportId = "";
            SetTabSelected("inbox", tab == "inbox");
            SetTabSelected("sent", tab == "sent");
            SetTabSelected("reports", tab == "reports");
            SetTabSelected("compose", tab == "compose");
            SetVisible(_messageList, tab == "inbox" || tab == "sent");
            SetVisible(_messageDetail, tab == "inbox" || tab == "sent");
            SetVisible(_reportList, tab == "reports");
            SetVisible(_reportDetail, tab == "reports");
            SetVisible(_compose, tab == "compose");

            if (tab == "inbox" || tab == "sent")
            {
                RenderMessages();
                if (_mailData == null || !IsOpen) LoadMail();
                else SetLocalStatus("");
            }
            else if (tab == "reports")
            {
                RenderReports();
                if (_gameReports == null || _battleReports == null || !IsOpen) LoadReports();
                else SetLocalStatus("");
            }
            else
            {
                SetLocalStatus("");
                RenderComposeRecipients();
                if (_recipientCities.Count == 0 && !_citiesPending) LoadRecipientCities();
            }
        }

        private void SetTabSelected(string tab, bool selected)
        {
            var button = _root?.Q<Button>("communications-tab-" + tab);
            button?.EnableInClassList("tab-selected", selected);
        }

        private void RefreshActiveTab()
        {
            if (!IsOpen) return;
            if (_activeTab == "inbox" || _activeTab == "sent") LoadMail();
            else if (_activeTab == "reports") LoadReports();
            else LoadRecipientCities();
        }

        private void LoadMail()
        {
            if (_mailPending || string.IsNullOrEmpty(_playerId)) return;
            _mailPending = true;
            var generation = _identityGeneration;
            SetLocalStatus("Consultando entrada y enviados…");
            _api.Get("/mail/messages", response =>
            {
                if (generation != _identityGeneration) return;
                _mailPending = false;
                if (!response.IsSuccess)
                {
                    SetLocalStatus("No se pudo cargar el correo: " + ErrorText(response), true);
                    return;
                }
                try { _mailData = JsonUtility.FromJson<MailMessagesResponseDto>(response.Body); }
                catch (Exception exception) { _mailData = null; SetLocalStatus("Respuesta de correo inválida: " + exception.Message, true); return; }
                _mailData ??= new MailMessagesResponseDto();
                _mailData.inbox ??= Array.Empty<MailMessageDto>();
                _mailData.sent ??= Array.Empty<MailMessageDto>();
                _initialMailUnread = Math.Max(0, _mailData.unreadCount);
                RenderMessages();
                SetLocalStatus((_mailData.inbox.Length + _mailData.sent.Length) == 0 ? "No hay mensajes en estas carpetas." : "Correo actualizado.");
                UpdateUnreadBadges();
            });
        }

        private void LoadReports()
        {
            if (_reportPending || string.IsNullOrEmpty(_cityId)) return;
            _reportPending = true;
            var generation = _identityGeneration;
            var remaining = 2;
            var failed = false;
            SetLocalStatus("Cargando informes de juego y batalla…");
            Action finish = () =>
            {
                remaining--;
                if (remaining > 0 || generation != _identityGeneration) return;
                _reportPending = false;
                RenderReports();
                SetLocalStatus(failed ? "Algunos informes no pudieron cargarse." : "Informes actualizados.", failed);
                UpdateUnreadBadges();
            };

            _api.Get("/reports", response =>
            {
                if (generation != _identityGeneration) return;
                if (!response.IsSuccess) failed = true;
                else
                {
                    try
                    {
                        _gameReports = JsonUtility.FromJson<GameReportsResponseDto>(response.Body) ?? new GameReportsResponseDto();
                        _gameReports.reports ??= Array.Empty<GameReportDto>();
                        _initialGameUnread = Math.Max(0, _gameReports.unreadCount);
                    }
                    catch (Exception) { failed = true; }
                }
                finish();
            });

            _api.Get("/city/" + Uri.EscapeDataString(_cityId) + "/battles/reports", response =>
            {
                if (generation != _identityGeneration) return;
                if (!response.IsSuccess) failed = true;
                else
                {
                    try
                    {
                        _battleReports = JsonUtility.FromJson<BattleReportsResponseDto>(response.Body) ?? new BattleReportsResponseDto();
                        _battleReports.reports ??= Array.Empty<BattleReportDto>();
                    }
                    catch (Exception) { failed = true; }
                }
                finish();
            });
        }

        private void LoadRecipientCities()
        {
            if (_citiesPending || string.IsNullOrWhiteSpace(_cityId)) return;
            _citiesPending = true;
            var generation = _identityGeneration;
            var path = "/city/list/all?cityId=" + Uri.EscapeDataString(_cityId) + "&worldId=" + Uri.EscapeDataString(_worldId);
            _api.Get(path, response =>
            {
                if (generation != _identityGeneration) return;
                _citiesPending = false;
                if (!response.IsSuccess)
                {
                    SetLocalStatus("No se pudieron buscar ciudades del mundo: " + ErrorText(response), true);
                    return;
                }
                try
                {
                    var result = JsonUtility.FromJson<PublicCityListResponseDto>(response.Body);
                    _recipientCities.Clear();
                    if (result?.cities != null)
                        foreach (var city in result.cities)
                            if (city != null && !string.IsNullOrWhiteSpace(city.id) && city.id != _cityId && city.userId != _playerId)
                                _recipientCities.Add(city);
                }
                catch (Exception) { SetLocalStatus("La lista de ciudades recibida no es válida.", true); return; }
                RenderComposeRecipients();
                SetLocalStatus(_recipientCities.Count == 0 ? "No hay otras ciudades disponibles en este mundo." : "Destinatarios del mundo activo.");
            });
        }

        private void RenderComposeRecipients()
        {
            if (_recipient == null) return;
            _recipientIdByLabel.Clear();
            _recipientLabels.Clear();
            foreach (var city in _recipientCities)
            {
                var idSuffix = city.id.Length > 6 ? city.id.Substring(0, 6) : city.id;
                var label = (string.IsNullOrWhiteSpace(city.name) ? "Aldea" : city.name) + " · " + idSuffix;
                _recipientLabels.Add(label);
                _recipientIdByLabel[label] = city.id;
            }
            _recipient.choices = _recipientLabels;
            if (_recipientLabels.Count > 0) _recipient.SetValueWithoutNotify(_recipientLabels[0]);
            else _recipient.SetValueWithoutNotify("");
            _sendButton?.SetEnabled(_recipientLabels.Count > 0 && !_sendPending);
        }

        private void RenderMessages()
        {
            if (_messageList == null) return;
            _messageList.Clear();
            var messages = _activeTab == "inbox" ? _mailData?.inbox : _mailData?.sent;
            if (messages == null || messages.Length == 0)
            {
                _messageList.Add(new Label(_mailData == null ? "Los mensajes aparecerán aquí al cargar el correo." : "No hay mensajes en esta carpeta.") { name = "communications-empty" });
                ClearMailDetail();
                return;
            }
            if (_mailTemplate == null)
            {
                _messageList.Add(new Label("Falta la plantilla MailMessageOption en Resources."));
                return;
            }
            foreach (var message in messages)
            {
                if (message == null || string.IsNullOrWhiteSpace(message.id)) continue;
                var current = message;
                var tree = _mailTemplate.Instantiate();
                var button = tree.Q<Button>("mail-message-option");
                if (button == null) continue;
                var unread = _activeTab == "inbox" && string.IsNullOrEmpty(current.readAt);
                button.EnableInClassList("communications-option-unread", unread);
                SetLabel(button.Q<Label>("mail-option-title"), string.IsNullOrWhiteSpace(current.subject) ? "(sin asunto)" : current.subject);
                var counterpart = _activeTab == "inbox" ? current.senderName : current.recipientName;
                SetLabel(button.Q<Label>("mail-option-meta"), (_activeTab == "inbox" ? "De " : "Para ") + (counterpart ?? "Jugador") + " · " + FormatDate(current.createdAt));
                SetLabel(button.Q<Label>("mail-option-summary"), Clip(current.body, 120));
                button.clicked += () => SelectMail(current.id);
                _messageList.Add(tree);
            }
            var selected = FindMessage(_selectedMailId);
            if (selected != null) PopulateMailDetail(selected);
            else ClearMailDetail();
        }

        private void SelectMail(string id)
        {
            _selectedMailId = id;
            var message = FindMessage(id);
            if (message == null) return;
            PopulateMailDetail(message);
            if (_activeTab == "inbox" && string.IsNullOrEmpty(message.readAt)) SetMailRead(message.id, true);
        }

        private void PopulateMailDetail(MailMessageDto message)
        {
            SetVisible(_messageDetail, true);
            SetLabel(_mailTitle, message.subject ?? "(sin asunto)");
            var inbox = _activeTab == "inbox";
            var counterpart = inbox ? message.senderName : message.recipientName;
            SetLabel(_mailMeta, (inbox ? "De: " : "Para: ") + (counterpart ?? "Jugador") + " · " + FormatDate(message.createdAt));
            SetLabel(_mailBody, message.body ?? "");
            var canToggle = inbox && !string.IsNullOrWhiteSpace(message.id);
            SetVisible(_mailReadButton, canToggle);
            if (canToggle) _mailReadButton.text = string.IsNullOrEmpty(message.readAt) ? "Marcar como leído" : "Marcar como no leído";
        }

        private void ClearMailDetail()
        {
            SetVisible(_messageDetail, false);
            SetLabel(_mailTitle, "Seleccioná un mensaje");
            SetLabel(_mailMeta, "");
            SetLabel(_mailBody, "");
            SetVisible(_mailReadButton, false);
        }

        private void ToggleSelectedMailRead()
        {
            var message = FindMessage(_selectedMailId);
            if (message == null || _activeTab != "inbox") return;
            SetMailRead(message.id, string.IsNullOrEmpty(message.readAt));
        }

        private void SetMailRead(string id, bool read)
        {
            if (_mailPending || string.IsNullOrWhiteSpace(id)) return;
            _mailPending = true;
            var generation = _identityGeneration;
            _api.PostJson("/mail/messages/" + Uri.EscapeDataString(id) + "/read", "{\"read\":" + (read ? "true" : "false") + "}", response =>
            {
                if (generation != _identityGeneration) return;
                _mailPending = false;
                if (!response.IsSuccess)
                {
                    SetLocalStatus("No se pudo actualizar el mensaje: " + ErrorText(response), true);
                    return;
                }
                MailReadResponseDto result = null;
                try { result = JsonUtility.FromJson<MailReadResponseDto>(response.Body); } catch (Exception) { }
                var message = FindMessage(id);
                if (message != null)
                {
                    var wasUnread = string.IsNullOrEmpty(message.readAt);
                    message.readAt = read ? (result != null && !string.IsNullOrWhiteSpace(result.readAt) ? result.readAt : DateTime.UtcNow.ToString("o")) : null;
                    if (wasUnread && read) _initialMailUnread = Math.Max(0, _initialMailUnread - 1);
                    else if (!wasUnread && !read) _initialMailUnread++;
                }
                RenderMessages();
                UpdateUnreadBadges();
            });
        }

        private MailMessageDto FindMessage(string id)
        {
            if (string.IsNullOrWhiteSpace(id)) return null;
            var messages = _activeTab == "inbox" ? _mailData?.inbox : _mailData?.sent;
            if (messages == null) return null;
            foreach (var message in messages) if (message != null && message.id == id) return message;
            return null;
        }

        private void RenderReports()
        {
            if (_reportList == null) return;
            _reportList.Clear();
            var total = (_gameReports?.reports?.Length ?? 0) + (_battleReports?.reports?.Length ?? 0);
            if (total == 0)
            {
                _reportList.Add(new Label(_gameReports == null && _battleReports == null ? "Los informes aparecerán aquí al cargar." : "Todavía no hay informes.") { name = "communications-empty" });
                ClearReportDetail();
                return;
            }
            if (_gameReportTemplate == null || _battleReportTemplate == null)
            {
                _reportList.Add(new Label("Faltan las plantillas de informes en Resources."));
                return;
            }
            if (_gameReports?.reports != null)
            {
                foreach (var report in _gameReports.reports)
                {
                    if (report == null || string.IsNullOrWhiteSpace(report.id)) continue;
                    var current = report;
                    var tree = _gameReportTemplate.Instantiate();
                    var button = tree.Q<Button>("game-report-option");
                    if (button == null) continue;
                    button.EnableInClassList("communications-option-unread", string.IsNullOrEmpty(current.readAt));
                    SetLabel(button.Q<Label>("game-report-title"), current.title ?? "Informe");
                    SetLabel(button.Q<Label>("game-report-meta"), LocalizeReportType(current.type) + " · " + FormatDate(current.createdAt));
                    SetLabel(button.Q<Label>("game-report-summary"), Clip(current.summary, 140));
                    button.clicked += () => SelectGameReport(current.id);
                    _reportList.Add(tree);
                }
            }
            if (_battleReports?.reports != null)
            {
                foreach (var report in _battleReports.reports)
                {
                    if (report == null || string.IsNullOrWhiteSpace(report.id)) continue;
                    var current = report;
                    var tree = _battleReportTemplate.Instantiate();
                    var button = tree.Q<Button>("battle-report-option");
                    if (button == null) continue;
                    button.EnableInClassList("communications-option-unread", !current.read);
                    var result = current.status == "VICTORY" ? "Victoria" : "Derrota";
                    var opponent = !string.IsNullOrWhiteSpace(current.defenderName) ? current.defenderName : current.attackerName;
                    SetLabel(button.Q<Label>("battle-report-title"), result + (string.IsNullOrWhiteSpace(opponent) ? "" : " · " + opponent));
                    SetLabel(button.Q<Label>("battle-report-meta"), (current.isBarbarian || current.isBarbarianAttack ? "Campamento bárbaro" : "Batalla") + " · " + FormatDate(current.createdAt));
                    button.clicked += () => SelectBattleReport(current.id);
                    _reportList.Add(tree);
                }
            }
            PopulateSelectedReport();
        }

        private void SelectGameReport(string id)
        {
            _selectedReportId = id;
            _selectedReportIsBattle = false;
            PopulateSelectedReport();
            var report = FindGameReport(id);
            if (report != null && string.IsNullOrEmpty(report.readAt)) MarkSelectedReportRead();
        }

        private void SelectBattleReport(string id)
        {
            _selectedReportId = id;
            _selectedReportIsBattle = true;
            PopulateSelectedReport();
            var report = FindBattleReport(id);
            if (report != null && !report.read && !report.isBarbarian && !report.isBarbarianAttack) MarkSelectedReportRead();
        }

        private void PopulateSelectedReport()
        {
            SetVisible(_reportDetail, true);
            var game = _selectedReportIsBattle ? null : FindGameReport(_selectedReportId);
            var battle = _selectedReportIsBattle ? FindBattleReport(_selectedReportId) : null;
            if (game != null)
            {
                SetLabel(_reportTitle, game.title ?? "Informe");
                SetLabel(_reportMeta, LocalizeReportType(game.type) + " · " + FormatDate(game.createdAt));
                SetLabel(_reportBody, game.summary ?? "");
                SetVisible(_reportReadButton, !string.IsNullOrEmpty(game.id));
                _reportReadButton.text = string.IsNullOrEmpty(game.readAt) ? "Marcar como leído" : "Leído";
            }
            else if (battle != null)
            {
                SetLabel(_reportTitle, battle.status == "VICTORY" ? "Victoria" : "Derrota");
                var opponent = !string.IsNullOrWhiteSpace(battle.defenderName) ? battle.defenderName : battle.attackerName;
                SetLabel(_reportMeta, (battle.isBarbarian || battle.isBarbarianAttack ? "Campamento bárbaro" : "Batalla") +
                    (string.IsNullOrWhiteSpace(opponent) ? "" : " · " + opponent) + " · " + FormatDate(battle.createdAt));
                var loot = battle.loot;
                var lootText = loot == null ? "" : $"\nBotín · oro {loot.gold:N0} · madera {loot.wood:N0} · piedra {loot.stone:N0} · alimento {loot.food:N0}";
                SetLabel(_reportBody, "Pérdidas atacantes: " + FormatLosses(battle.attackerLosses) +
                    "\nPérdidas defensoras: " + FormatLosses(battle.defenderLosses) + lootText);
                var canRead = !battle.isBarbarian && !battle.isBarbarianAttack && !battle.read;
                SetVisible(_reportReadButton, canRead);
                _reportReadButton.text = "Marcar como leído";
            }
            else ClearReportDetail();
        }

        private void ClearReportDetail()
        {
            SetVisible(_reportDetail, false);
            SetLabel(_reportTitle, "Seleccioná un informe");
            SetLabel(_reportMeta, "");
            SetLabel(_reportBody, "");
            SetVisible(_reportReadButton, false);
        }

        private GameReportDto FindGameReport(string id)
        {
            if (_gameReports?.reports == null) return null;
            foreach (var report in _gameReports.reports) if (report != null && report.id == id) return report;
            return null;
        }

        private BattleReportDto FindBattleReport(string id)
        {
            if (_battleReports?.reports == null) return null;
            foreach (var report in _battleReports.reports) if (report != null && report.id == id) return report;
            return null;
        }

        private void MarkSelectedReportRead()
        {
            if (_reportPending || string.IsNullOrWhiteSpace(_selectedReportId)) return;
            var generation = _identityGeneration;
            _reportPending = true;
            if (_selectedReportIsBattle)
            {
                var battle = FindBattleReport(_selectedReportId);
                if (battle == null || battle.isBarbarian || battle.isBarbarianAttack) { _reportPending = false; return; }
                var path = "/city/" + Uri.EscapeDataString(_cityId) + "/battles/reports/" + Uri.EscapeDataString(battle.id) + "/read";
                _api.PostJson(path, "{}", response =>
                {
                    if (generation != _identityGeneration) return;
                    _reportPending = false;
                    if (!response.IsSuccess) { SetLocalStatus("No se pudo marcar el informe: " + ErrorText(response), true); return; }
                    battle.read = true;
                    _initialBattleUnread = Math.Max(0, _initialBattleUnread - 1);
                    RenderReports();
                    UpdateUnreadBadges();
                });
            }
            else
            {
                var report = FindGameReport(_selectedReportId);
                if (report == null || !string.IsNullOrEmpty(report.readAt)) { _reportPending = false; return; }
                _api.PostJson("/reports/" + Uri.EscapeDataString(report.id) + "/read", "{}", response =>
                {
                    if (generation != _identityGeneration) return;
                    _reportPending = false;
                    if (!response.IsSuccess) { SetLocalStatus("No se pudo marcar el informe: " + ErrorText(response), true); return; }
                    report.readAt = DateTime.UtcNow.ToString("o");
                    _initialGameUnread = Math.Max(0, _initialGameUnread - 1);
                    RenderReports();
                    UpdateUnreadBadges();
                });
            }
        }

        private void SendMail()
        {
            if (_sendPending) return;
            var recipient = _recipient != null && _recipientIdByLabel.TryGetValue(_recipient.value, out var id) ? id : "";
            var subject = _subject?.value?.Trim() ?? "";
            var body = _body?.value?.Trim() ?? "";
            if (string.IsNullOrWhiteSpace(recipient) || string.IsNullOrWhiteSpace(subject) || string.IsNullOrWhiteSpace(body))
            {
                SetLocalStatus("Elegí una ciudad y completá el asunto y el mensaje.", true);
                return;
            }
            if (subject.Length > 80 || body.Length > 1200)
            {
                SetLocalStatus("El asunto admite 80 caracteres y el mensaje 1200.", true);
                return;
            }
            var stillValid = false;
            foreach (var city in _recipientCities)
                if (city != null && city.id == recipient && city.userId != _playerId) { stillValid = true; break; }
            if (!stillValid)
            {
                SetLocalStatus("El destinatario ya no pertenece a la lista del mundo activo. Actualizá y volvé a elegir.", true);
                return;
            }
            var generation = _identityGeneration;
            _sendPending = true;
            _sendButton?.SetEnabled(false);
            SetLocalStatus("Enviando mensaje…");
            var request = new MailSendRequestDto { recipientCityId = recipient, subject = subject, body = body };
            _api.PostJson("/mail/messages", JsonUtility.ToJson(request), response =>
            {
                if (generation != _identityGeneration) return;
                _sendPending = false;
                _sendButton?.SetEnabled(true);
                if (!response.IsSuccess)
                {
                    SetLocalStatus("No se pudo enviar el mensaje: " + ErrorText(response), true);
                    _globalStatus?.Invoke("Error al enviar correo.", true);
                    return;
                }
                _subject?.SetValueWithoutNotify("");
                _body?.SetValueWithoutNotify("");
                _mailData = null;
                _globalStatus?.Invoke("Mensaje enviado.", false);
                SetTab("sent");
            });
        }

        private void UpdateUnreadBadges()
        {
            var mail = _initialMailUnread;
            var game = _initialGameUnread;
            var battle = _initialBattleUnread;
            SetBadge(_root?.Q<Label>("nav-mail-badge"), mail);
            SetBadge(_root?.Q<Label>("reports-unread-badge"), game + battle);
            SetLabel(_unread, "Sin leer · " + (mail + game + battle).ToString(CultureInfo.InvariantCulture));
        }

        private static void SetBadge(Label badge, int count)
        {
            if (badge == null) return;
            badge.text = count > 99 ? "99+" : count.ToString(CultureInfo.InvariantCulture);
            SetVisible(badge, count > 0);
        }

        private void SetLocalStatus(string value, bool error = false)
        {
            if (_status == null) return;
            _status.text = value ?? "";
            _status.EnableInClassList("communications-error", error);
            _status.style.display = string.IsNullOrEmpty(value) ? DisplayStyle.None : DisplayStyle.Flex;
        }

        private static void SetVisible(VisualElement element, bool visible)
        {
            if (element == null) return;
            element.EnableInClassList("hidden", !visible);
            element.style.display = visible ? DisplayStyle.Flex : DisplayStyle.None;
        }

        private static void SetLabel(Label label, string text) { if (label != null) label.text = text ?? ""; }
        private static string Clip(string value, int limit) => string.IsNullOrEmpty(value) || value.Length <= limit ? value ?? "" : value.Substring(0, limit).TrimEnd() + "…";
        private static string FormatDate(string value) => DateTime.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var date) ? date.ToLocalTime().ToString("dd/MM HH:mm") : "fecha no disponible";

        private static string LocalizeReportType(string value)
        {
            switch (value)
            {
                case "BATTLE": return "Batalla";
                case "TRADE": return "Comercio";
                case "BARBARIAN": return "Bárbaros";
                case "SYSTEM": return "Sistema";
                case "ALLIANCE": return "Alianza";
                case "MARKET": return "Mercado";
                case "QUEST": return "Misión";
                case "SPY_INTEL": return "Espionaje";
                case "INCOMING_ATTACK": return "Ataque entrante";
                case "SPY_DETECTED": return "Espía detectado";
                default: return string.IsNullOrWhiteSpace(value) ? "Informe" : value;
            }
        }

        private static string FormatLosses(UnitLossMapDto losses)
        {
            if (losses == null) return "Sin bajas";
            var entries = new List<string>();
            AddLoss(entries, "Guerreros", losses.WARRIOR);
            AddLoss(entries, "Arqueros", losses.ARCHER);
            AddLoss(entries, "Jinetes", losses.CAVALRY);
            AddLoss(entries, "Asedio", losses.SIEGE);
            AddLoss(entries, "Espías", losses.SPY);
            AddLoss(entries, "Piqueros", losses.PIKEMAN);
            AddLoss(entries, "Ballesteros", losses.CROSSBOWMAN);
            AddLoss(entries, "Catapultas", losses.CATAPULT);
            return entries.Count == 0 ? "Sin bajas" : string.Join(" · ", entries);
        }

        private static void AddLoss(List<string> entries, string label, int count)
        {
            if (count > 0) entries.Add(label + " " + count.ToString("N0", CultureInfo.InvariantCulture));
        }

        private static string ErrorText(ApiResponse response)
        {
            return "No se pudo completar la acción. Revisá tu conexión e intentá de nuevo.";
        }

        [Serializable] private sealed class CommunicationApiErrorDto { public string error; }
    }
}
