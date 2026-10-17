using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Chat
{
    /// <summary>
    /// Binds the scene-authored chat drawer to the existing authenticated chat API.
    /// The drawer lives on the persistent boot UIDocument and survives village/map scene switches.
    /// </summary>
    public sealed class ChatDrawerController : MonoBehaviour
    {
        private const int PageSize = 50;
        private const int MaxMountedMessages = 200;
        private const int MaxMessageLength = 280;

        private enum ChatChannel { Global, Alliance, Private }

        private EtheriaApiClient _api;
        private AuthenticatedRealtimeClient _realtime;
        private VisualElement _root;
        private Button _handle, _closeButton, _refreshButton, _globalTab, _allianceTab, _privateTab;
        private Button _newPrivateButton, _backConversationsButton, _loadOlderButton, _sendButton;
        private Button _showPinsButton, _backPinsButton, _shareCoordinateButton, _shareReportButton, _reportPickerCloseButton;
        private Button _manageBlocksButton, _backFromBlocksButton;
        private VisualElement _drawer, _privateListView, _playerPicker, _messageView, _reportPicker, _blockListView;
        private Label _title, _context, _localStatus, _channelLabel, _unreadBadge;
        private ScrollView _conversationList, _playerList, _messageList, _reportList, _blockList;
        private TextField _composer;
        private string _worldId, _cityId, _playerId, _conversationId, _conversationName;
        private string _nextCursor, _retryMessageText, _retryClientMessageId;
        private string _retryShareKind, _retryShareReportId;
        private ChatCoordinateDto _retryShareCoordinate;
        private ChatChannel _channel = ChatChannel.Global;
        private bool _isOpen, _isConfigured, _requestPending, _olderRequestPending;
        private bool _realtimeRefreshQueued, _showingPins, _showingBlockedUsers, _returnToPinsAfterBlocks;
        private Coroutine _realtimeRefreshRoutine;
        private int _requestGeneration, _globalUnread, _allianceUnread, _privateUnread, _totalUnread;
        private readonly List<ChatMessageDto> _messages = new List<ChatMessageDto>();
        private readonly HashSet<string> _mountedMessageIds = new HashSet<string>(StringComparer.Ordinal);
        private readonly HashSet<string> _blockedUserIds = new HashSet<string>(StringComparer.Ordinal);
        private Func<Vector2?> _coordinateProvider;

        public event Action<string, float, float> SharedCoordinateSelected;
        public event Action<RealtimeGatewayMessageDto> RealtimeMessageReceived;

        public void Initialize(EtheriaApiClient api, VisualElement root)
        {
            _api = api;
            _root = root;
            _realtime = GetComponent<AuthenticatedRealtimeClient>() ?? gameObject.AddComponent<AuthenticatedRealtimeClient>();
            _realtime.Initialize(_api, OnRealtimeMessage, OnRealtimeConnectionStateChanged);
            BindElements();
            BindEvents();
        }

        public void SetCoordinateProvider(Func<Vector2?> coordinateProvider) => _coordinateProvider = coordinateProvider;

        public void Configure(string worldId, string cityId, string playerId)
        {
            var changedIdentity = _worldId != worldId || _cityId != cityId || _playerId != playerId;
            var reloadOpenDrawer = changedIdentity && _isOpen;
            if (changedIdentity) ResetConversationState();

            _worldId = worldId ?? "";
            _cityId = cityId ?? "";
            _playerId = playerId ?? "";
            _isConfigured = !string.IsNullOrWhiteSpace(_worldId) &&
                            !string.IsNullOrWhiteSpace(_cityId) &&
                            !string.IsNullOrWhiteSpace(_playerId);

            if (_isConfigured) _realtime?.Configure(_worldId, _cityId, _playerId);
            else _realtime?.ResetSession();
            if (_handle != null) _handle.SetEnabled(_isConfigured);
            SetUnread(0, 0, 0);
            if (_isConfigured)
            {
                if (changedIdentity) RefreshBlockedUsers();
                RefreshUnread();
                if (reloadOpenDrawer)
                {
                    SetChannelVisuals(ChatChannel.Global);
                    LoadCurrentChannel(false);
                }
            }
            else CloseDrawer();
        }

        public void ResetSession()
        {
            _realtime?.ResetSession();
            if (_realtimeRefreshRoutine != null)
            {
                StopCoroutine(_realtimeRefreshRoutine);
                _realtimeRefreshRoutine = null;
            }
            _realtimeRefreshQueued = false;
            _isConfigured = false;
            _worldId = _cityId = _playerId = _conversationId = _conversationName = "";
            _nextCursor = _retryMessageText = _retryClientMessageId = null;
            _retryShareKind = _retryShareReportId = null;
            _retryShareCoordinate = null;
            _showingPins = false;
            _showingBlockedUsers = false;
            _returnToPinsAfterBlocks = false;
            _blockedUserIds.Clear();
            _messages.Clear();
            _mountedMessageIds.Clear();
            _requestGeneration++;
            _requestPending = false;
            _olderRequestPending = false;
            _conversationList?.Clear();
            _playerList?.Clear();
            _messageList?.Clear();
            _reportList?.Clear();
            _blockList?.Clear();
            _reportPicker?.AddToClassList("hidden");
            _blockListView?.AddToClassList("hidden");
            if (_composer != null) _composer.value = "";
            SetUnread(0, 0, 0);
            CloseDrawer();
        }

        private void BindElements()
        {
            if (_root == null) return;
            _handle = _root.Q<Button>("chat-handle");
            _drawer = _root.Q<VisualElement>("chat-drawer");
            _closeButton = _root.Q<Button>("chat-close");
            _refreshButton = _root.Q<Button>("chat-refresh");
            _globalTab = _root.Q<Button>("chat-tab-global");
            _allianceTab = _root.Q<Button>("chat-tab-alliance");
            _privateTab = _root.Q<Button>("chat-tab-private");
            _newPrivateButton = _root.Q<Button>("chat-new-private");
            _backConversationsButton = _root.Q<Button>("chat-back-conversations");
            _loadOlderButton = _root.Q<Button>("chat-load-older");
            _sendButton = _root.Q<Button>("chat-send");
            _showPinsButton = _root.Q<Button>("chat-show-pins");
            _backPinsButton = _root.Q<Button>("chat-back-pins");
            _shareCoordinateButton = _root.Q<Button>("chat-share-coordinate");
            _shareReportButton = _root.Q<Button>("chat-share-report");
            _reportPickerCloseButton = _root.Q<Button>("chat-report-picker-close");
            _manageBlocksButton = _root.Q<Button>("chat-manage-blocks");
            _backFromBlocksButton = _root.Q<Button>("chat-back-from-blocks");
            _reportPicker = _root.Q<VisualElement>("chat-report-picker");
            _blockListView = _root.Q<VisualElement>("chat-block-list-view");
            _privateListView = _root.Q<VisualElement>("chat-private-list-view");
            _playerPicker = _root.Q<VisualElement>("chat-player-picker");
            _messageView = _root.Q<VisualElement>("chat-message-view");
            _title = _root.Q<Label>("chat-title");
            _context = _root.Q<Label>("chat-context");
            _localStatus = _root.Q<Label>("chat-local-status");
            _channelLabel = _root.Q<Label>("chat-channel-label");
            _unreadBadge = _root.Q<Label>("chat-unread-badge");
            _conversationList = _root.Q<ScrollView>("chat-conversation-list");
            _playerList = _root.Q<ScrollView>("chat-player-list");
            _messageList = _root.Q<ScrollView>("chat-message-list");
            _reportList = _root.Q<ScrollView>("chat-report-list");
            _blockList = _root.Q<ScrollView>("chat-block-list");
            _composer = _root.Q<TextField>("chat-composer-field");
            if (_composer != null) _composer.maxLength = MaxMessageLength;
        }

        private void BindEvents()
        {
            if (_handle == null) return;
            _handle.clicked -= ToggleDrawer;
            _handle.clicked += ToggleDrawer;
            _closeButton.clicked -= CloseDrawer;
            _closeButton.clicked += CloseDrawer;
            _refreshButton.clicked -= RefreshCurrentView;
            _refreshButton.clicked += RefreshCurrentView;
            _globalTab.clicked -= ShowGlobal;
            _globalTab.clicked += ShowGlobal;
            _allianceTab.clicked -= ShowAlliance;
            _allianceTab.clicked += ShowAlliance;
            _privateTab.clicked -= ShowPrivate;
            _privateTab.clicked += ShowPrivate;
            _newPrivateButton.clicked -= TogglePlayerPicker;
            _newPrivateButton.clicked += TogglePlayerPicker;
            _backConversationsButton.clicked -= ReturnToConversationList;
            _backConversationsButton.clicked += ReturnToConversationList;
            _loadOlderButton.clicked -= LoadOlderMessages;
            _loadOlderButton.clicked += LoadOlderMessages;
            _sendButton.clicked -= SendMessage;
            _sendButton.clicked += SendMessage;
            _showPinsButton.clicked -= ShowPinnedMessages;
            _showPinsButton.clicked += ShowPinnedMessages;
            _backPinsButton.clicked -= ReturnToMessages;
            _backPinsButton.clicked += ReturnToMessages;
            _shareCoordinateButton.clicked -= ShareCurrentCoordinate;
            _shareCoordinateButton.clicked += ShareCurrentCoordinate;
            _shareReportButton.clicked -= ToggleReportPicker;
            _shareReportButton.clicked += ToggleReportPicker;
            _reportPickerCloseButton.clicked -= CloseReportPicker;
            _reportPickerCloseButton.clicked += CloseReportPicker;
            _manageBlocksButton.clicked -= ShowBlockedUsers;
            _manageBlocksButton.clicked += ShowBlockedUsers;
            _backFromBlocksButton.clicked -= ReturnFromBlockedUsers;
            _backFromBlocksButton.clicked += ReturnFromBlockedUsers;
            if (_composer != null)
            {
                _composer.UnregisterCallback<KeyDownEvent>(OnComposerKeyDown);
                _composer.RegisterCallback<KeyDownEvent>(OnComposerKeyDown);
            }
        }

        private void ToggleDrawer()
        {
            if (!_isConfigured)
            {
                SetLocalStatus("Iniciá sesión y cargá una ciudad para usar el chat.", true);
                return;
            }
            if (_isOpen) CloseDrawer();
            else OpenDrawer();
        }

        private void OpenDrawer()
        {
            if (!_isConfigured || _drawer == null) return;
            _isOpen = true;
            _drawer.RemoveFromClassList("hidden");
            _handleArrow("›");
            RefreshBlockedUsers();
            RefreshUnread();
            if (_channel == ChatChannel.Private)
            {
                ShowPrivateList();
                LoadConversations();
            }
            else LoadCurrentChannel(false);
        }

        private void CloseDrawer()
        {
            _isOpen = false;
            _drawer?.AddToClassList("hidden");
            _handleArrow("‹");
        }

        private void _handleArrow(string arrow)
        {
            var label = _root?.Q<Label>("chat-handle-arrow");
            if (label != null) label.text = arrow;
        }

        private void ShowGlobal() => SetChannel(ChatChannel.Global);
        private void ShowAlliance() => SetChannel(ChatChannel.Alliance);
        private void ShowPrivate() => SetChannel(ChatChannel.Private);

        private void SetChannel(ChatChannel channel)
        {
            if (!_isConfigured) return;
            ClearRetryState();
            _showingBlockedUsers = false;
            _returnToPinsAfterBlocks = false;
            _channel = channel;
            _showingPins = false;
            _conversationId = "";
            _conversationName = "";
            _nextCursor = null;
            _messages.Clear();
            _mountedMessageIds.Clear();
            _messageList?.Clear();
            _requestGeneration++;
            _requestPending = false;
            _olderRequestPending = false;
            _globalTab?.EnableInClassList("chat-tab-selected", channel == ChatChannel.Global);
            _allianceTab?.EnableInClassList("chat-tab-selected", channel == ChatChannel.Alliance);
            _privateTab?.EnableInClassList("chat-tab-selected", channel == ChatChannel.Private);
            SetChannelVisuals(channel);
            _backPinsButton?.AddToClassList("hidden");
            _showPinsButton?.EnableInClassList("hidden", channel != ChatChannel.Alliance);
            _reportPicker?.AddToClassList("hidden");
            _blockListView?.AddToClassList("hidden");
            if (channel == ChatChannel.Private)
            {
                ShowPrivateList();
                LoadConversations();
            }
            else
            {
                _privateListView?.AddToClassList("hidden");
                _messageView?.RemoveFromClassList("hidden");
                _backConversationsButton?.AddToClassList("hidden");
                if (_isOpen) LoadCurrentChannel(false);
            }
        }

        private void SetChannelVisuals(ChatChannel channel)
        {
            _showPinsButton?.EnableInClassList("hidden", channel != ChatChannel.Alliance);
            _shareReportButton?.EnableInClassList("hidden", channel != ChatChannel.Private || string.IsNullOrWhiteSpace(_conversationId));
            if (channel == ChatChannel.Global)
            {
                if (_title != null) _title.text = "Chat del mundo";
                if (_context != null) _context.text = "Mensajes globales del mundo activo";
                if (_channelLabel != null) _channelLabel.text = "Canal global";
            }
            else if (channel == ChatChannel.Alliance)
            {
                if (_title != null) _title.text = "Chat de alianza";
                if (_context != null) _context.text = "Solo para miembros actuales de tu alianza";
                if (_channelLabel != null) _channelLabel.text = "Canal de alianza";
            }
            else if (_context != null) _context.text = "Conversaciones privadas de este mundo";
        }

        private void ShowPrivateList()
        {
            _privateListView?.RemoveFromClassList("hidden");
            _messageView?.AddToClassList("hidden");
            _playerPicker?.AddToClassList("hidden");
            _backConversationsButton?.AddToClassList("hidden");
            _shareReportButton?.AddToClassList("hidden");
            _reportPicker?.AddToClassList("hidden");
            if (_title != null) _title.text = "Mensajes privados";
        }

        private void ReturnToConversationList()
        {
            ClearRetryState();
            _conversationId = "";
            _conversationName = "";
            _messages.Clear();
            _mountedMessageIds.Clear();
            _messageList?.Clear();
            _nextCursor = null;
            ShowPrivateList();
            LoadConversations();
            RefreshUnread();
        }

        private void LoadCurrentChannel(bool older)
        {
            if (!_isConfigured || _channel == ChatChannel.Private || _requestPending || (older && _olderRequestPending)) return;
            LoadMessages(older);
        }

        private void LoadMessages(bool older)
        {
            var generation = _requestGeneration;
            var requestedChannel = ChannelName(_channel);
            var requestedConversation = _conversationId;
            var cursor = older ? _nextCursor : "";
            var path = "/chat/messages?worldId=" + Escape(_worldId) + "&channel=" + requestedChannel +
                       "&limit=" + PageSize + "&ack=false";
            if (!string.IsNullOrEmpty(requestedConversation)) path += "&conversationId=" + Escape(requestedConversation);
            if (!string.IsNullOrEmpty(cursor)) path += "&before=" + Escape(cursor);

            if (older) _olderRequestPending = true;
            else _requestPending = true;
            SetLocalStatus(older ? "Cargando mensajes anteriores…" : "Cargando mensajes…", false);
            var previousOffset = _messageList != null ? _messageList.scrollOffset.y : 0f;
            var previousHeight = _messageList != null ? _messageList.contentContainer.layout.height : 0f;

            _api.Get(path, response =>
            {
                if (generation != _requestGeneration || requestedChannel != ChannelName(_channel) || requestedConversation != _conversationId) return;
                if (older) _olderRequestPending = false;
                else _requestPending = false;
                if (!_isOpen) return;
                if (!response.IsSuccess)
                {
                    SetLocalStatus(DescribeError(response), true);
                    FlushRealtimeRefresh();
                    return;
                }

                ChatMessagesResponseDto page;
                try { page = JsonUtility.FromJson<ChatMessagesResponseDto>(response.Body); }
                catch (Exception exception)
                {
                    SetLocalStatus("No se pudo leer la respuesta del chat: " + exception.Message, true);
                    FlushRealtimeRefresh();
                    return;
                }
                if (page == null)
                {
                    SetLocalStatus("No pudimos actualizar el chat. Volvé a intentarlo.", true);
                    FlushRealtimeRefresh();
                    return;
                }

                var rows = page.messages ?? Array.Empty<ChatMessageDto>();
                if (older)
                {
                    for (var i = rows.Length - 1; i >= 0; i--) InsertMessage(rows[i], 0);
                }
                else
                {
                    if (_messageList != null) _messageList.Clear();
                    _messages.Clear();
                    _mountedMessageIds.Clear();
                    foreach (var row in rows) AppendMessage(row);
                }

                _nextCursor = page.hasMore ? page.nextCursor : null;
                _loadOlderButton?.EnableInClassList("hidden", string.IsNullOrEmpty(_nextCursor));
                _showPinsButton?.EnableInClassList("hidden", _channel != ChatChannel.Alliance);
                _backPinsButton?.AddToClassList("hidden");
                if (_channelLabel != null && _channel != ChatChannel.Private)
                    _channelLabel.text = _channel == ChatChannel.Alliance ? "Canal de alianza" : "Canal global";
                if (rows.Length == 0 && _messages.Count == 0) ShowEmptyMessages();
                SetLocalStatus("Mostrando " + _messages.Count + " mensajes recientes.", false);
                if (rows.Length > 0 && !older)
                {
                    ScrollToBottom();
                    MarkRead(rows[rows.Length - 1].id, requestedConversation);
                }
                else if (older && _messageList != null)
                {
                    _messageList.schedule.Execute(() =>
                    {
                        if (_messageList == null) return;
                        var addedHeight = Mathf.Max(0f, _messageList.contentContainer.layout.height - previousHeight);
                        _messageList.scrollOffset = new Vector2(_messageList.scrollOffset.x, previousOffset + addedHeight);
                    }).ExecuteLater(0);
                }
                FlushRealtimeRefresh();
            });
        }

        private void LoadConversations()
        {
            if (!_isConfigured || !_isOpen || _channel != ChatChannel.Private) return;
            var generation = _requestGeneration;
            var requestedWorld = _worldId;
            SetLocalStatus("Cargando conversaciones…", false);
            _api.Get("/chat/conversations?worldId=" + Escape(requestedWorld) + "&limit=50", response =>
            {
                if (!_isOpen || _channel != ChatChannel.Private || generation != _requestGeneration || requestedWorld != _worldId) return;
                if (!response.IsSuccess)
                {
                    SetLocalStatus(DescribeError(response), true);
                    return;
                }
                ChatConversationsResponseDto result;
                try { result = JsonUtility.FromJson<ChatConversationsResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudieron leer las conversaciones: " + exception.Message, true); return; }
                _conversationList?.Clear();
                var conversations = result != null ? result.conversations : null;
                if (conversations == null || conversations.Length == 0)
                {
                    AddEmptyRow(_conversationList, "Todavía no tenés conversaciones privadas.");
                    SetLocalStatus("Elegí «Nuevo» para buscar jugadores de este mundo.", false);
                    return;
                }
                foreach (var conversation in conversations)
                {
                    if (conversation == null || string.IsNullOrWhiteSpace(conversation.id)) continue;
                    _conversationList.Add(CreateConversationOption(conversation));
                }
                SetLocalStatus("Conversaciones privadas de este mundo.", false);
            });
        }

        private VisualElement CreateConversationOption(ChatConversationDto conversation)
        {
            var button = new Button { name = "chat-conversation-option" };
            button.AddToClassList("chat-conversation-option");
            var copy = new VisualElement();
            copy.AddToClassList("chat-conversation-copy");
            var name = new Label(conversation.participantName ?? "Comandante") { enableRichText = false };
            name.AddToClassList("chat-conversation-name");
            copy.Add(name);
            var last = conversation.lastMessage != null ? conversation.lastMessage.message : "Sin mensajes todavía";
            if (last != null && last.Length > 78) last = last.Substring(0, 75) + "…";
            var preview = new Label(last ?? "") { enableRichText = false };
            preview.AddToClassList("chat-conversation-last");
            copy.Add(preview);
            button.Add(copy);
            if (conversation.unreadCount > 0)
            {
                var count = new Label(conversation.unreadCount > 99 ? "99+" : conversation.unreadCount.ToString(CultureInfo.InvariantCulture));
                count.AddToClassList("chat-conversation-unread");
                button.Add(count);
            }
            button.clicked += () => OpenConversation(conversation);
            return button;
        }

        private void OpenConversation(ChatConversationDto conversation)
        {
            if (conversation == null || string.IsNullOrWhiteSpace(conversation.id)) return;
            ClearRetryState();
            _conversationId = conversation.id;
            _conversationName = conversation.participantName ?? "Comandante";
            _nextCursor = null;
            _messages.Clear();
            _mountedMessageIds.Clear();
            _messageList?.Clear();
            _privateListView?.AddToClassList("hidden");
            _messageView?.RemoveFromClassList("hidden");
            _backConversationsButton?.RemoveFromClassList("hidden");
            SetChannelVisuals(ChatChannel.Private);
            _channelLabel.text = _conversationName;
            _requestGeneration++;
            _requestPending = false;
            LoadMessages(false);
        }

        private void TogglePlayerPicker()
        {
            if (_playerPicker == null || !_isConfigured) return;
            if (!_playerPicker.ClassListContains("hidden"))
            {
                _playerPicker.AddToClassList("hidden");
                return;
            }
            _playerPicker.RemoveFromClassList("hidden");
            _playerList?.Clear();
            var generation = _requestGeneration;
            var requestedWorld = _worldId;
            SetLocalStatus("Buscando jugadores de este mundo…", false);
            _api.Get("/chat/players?worldId=" + Escape(requestedWorld), response =>
            {
                if (!_isOpen || _channel != ChatChannel.Private || _playerPicker.ClassListContains("hidden") ||
                    generation != _requestGeneration || requestedWorld != _worldId) return;
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                ChatPlayersResponseDto result;
                try { result = JsonUtility.FromJson<ChatPlayersResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudo leer la lista de jugadores: " + exception.Message, true); return; }
                var players = result != null ? result.players : null;
                if (players == null || players.Length == 0)
                {
                    AddEmptyRow(_playerList, "No hay otros jugadores disponibles en este mundo.");
                    return;
                }
                foreach (var player in players)
                {
                    if (player == null || string.IsNullOrWhiteSpace(player.id)) continue;
                    var button = new Button { name = "chat-player-option" };
                    button.AddToClassList("chat-player-option");
                    var label = new Label(player.name ?? "Comandante") { enableRichText = false };
                    label.AddToClassList("chat-player-name");
                    button.Add(label);
                    button.clicked += () => CreateConversation(player);
                    _playerList.Add(button);
                }
                SetLocalStatus("Solo aparecen jugadores disponibles en este mundo.", false);
            });
        }

        private void CreateConversation(ChatPlayerDto player)
        {
            if (player == null || string.IsNullOrWhiteSpace(player.id)) return;
            var generation = _requestGeneration;
            var requestedWorld = _worldId;
            var requestedPlayer = _playerId;
            SetLocalStatus("Abriendo conversación con " + (player.name ?? "Comandante") + "…", false);
            _newPrivateButton?.SetEnabled(false);
            _api.PostJson("/chat/conversations?worldId=" + Escape(requestedWorld), JsonUtility.ToJson(new CreateConversationRequest { recipientUserId = player.id }), response =>
            {
                _newPrivateButton?.SetEnabled(true);
                if (!_isOpen || _channel != ChatChannel.Private || generation != _requestGeneration ||
                    requestedWorld != _worldId || requestedPlayer != _playerId) return;
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                ChatConversationCreateResponseDto result;
                try { result = JsonUtility.FromJson<ChatConversationCreateResponseDto>(response.Body); }
                catch (Exception exception) { Debug.LogException(exception); SetLocalStatus("No pudimos abrir la conversación. Volvé a intentarlo.", true); return; }
                if (result?.conversation == null) { SetLocalStatus("No pudimos abrir la conversación. Volvé a intentarlo.", true); return; }
                _playerPicker?.AddToClassList("hidden");
                OpenConversation(new ChatConversationDto
                {
                    id = result.conversation.id,
                    participantName = player.name,
                    participantUserId = player.id,
                    worldId = result.worldId,
                });
            });
        }

        private void SendMessage()
        {
            if (!_isConfigured || !_isOpen || _composer == null || _sendButton == null) return;
            var message = (_composer.value ?? "").Trim();
            if (message.Length == 0) return;
            if (message.Length > MaxMessageLength)
            {
                SetLocalStatus("El mensaje supera el límite de 280 caracteres.", true);
                return;
            }
            if (_channel == ChatChannel.Private && string.IsNullOrWhiteSpace(_conversationId))
            {
                SetLocalStatus("Abrí una conversación privada antes de enviar.", true);
                return;
            }

            var retry = string.IsNullOrEmpty(_retryShareKind) && string.Equals(_retryMessageText, message, StringComparison.Ordinal) && !string.IsNullOrEmpty(_retryClientMessageId);
            var clientMessageId = retry ? _retryClientMessageId : Guid.NewGuid().ToString("N");
            var body = _channel == ChatChannel.Private
                ? JsonUtility.ToJson(new ChatSendPrivateMessageRequestDto
                {
                    channel = ChannelName(_channel), message = message, conversationId = _conversationId,
                    clientMessageId = clientMessageId,
                })
                : JsonUtility.ToJson(new ChatSendMessageRequestDto
                {
                    channel = ChannelName(_channel), message = message, clientMessageId = clientMessageId,
                });
            
            var requestId = clientMessageId;
            var generation = _requestGeneration;
            _sendButton.SetEnabled(false);
            SetLocalStatus("Enviando mensaje…", false);
            _api.PostJson("/chat/messages?worldId=" + Escape(_worldId), body, response =>
            {
                _sendButton.SetEnabled(true);
                if (generation != _requestGeneration || !_isOpen) return;
                if (!response.IsSuccess)
                {
                    _retryMessageText = message;
                    _retryClientMessageId = requestId;
                    SetLocalStatus(DescribeError(response) + " Podés reintentar sin duplicar el mensaje.", true);
                    return;
                }
                ChatSendMessageResponseDto result;
                try { result = JsonUtility.FromJson<ChatSendMessageResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudo leer el mensaje enviado: " + exception.Message, true); return; }
                if (result?.message == null) { SetLocalStatus("No se pudo enviar el mensaje. Intentá de nuevo.", true); return; }
                _retryMessageText = _retryClientMessageId = null;
                _retryShareKind = _retryShareReportId = null;
                _retryShareCoordinate = null;
                _composer.value = "";
                AppendMessage(result.message);
                ScrollToBottom();
                MarkRead(result.message.id, _conversationId);
                SetLocalStatus("Mensaje enviado.", false);
                if (_channel == ChatChannel.Private) LoadConversations();
            });
        }

        private void OnComposerKeyDown(KeyDownEvent evt)
        {
            if (evt.keyCode == KeyCode.Return && !evt.shiftKey)
            {
                evt.StopPropagation();
                SendMessage();
            }
        }

        private void LoadOlderMessages()
        {
            if (string.IsNullOrEmpty(_nextCursor) || _olderRequestPending || _requestPending) return;
            LoadMessages(true);
        }

        private void ShowPinnedMessages()
        {
            if (!_isConfigured || !_isOpen || _channel != ChatChannel.Alliance || _api == null) return;
            var generation = _requestGeneration;
            _api.Get("/chat/pins?worldId=" + Escape(_worldId), response =>
            {
                if (!_isOpen || generation != _requestGeneration || _channel != ChatChannel.Alliance) return;
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                ChatPinsResponseDto result;
                try { result = JsonUtility.FromJson<ChatPinsResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudieron leer los mensajes fijados: " + exception.Message, true); return; }

                _showingPins = true;
                _messages.Clear();
                _mountedMessageIds.Clear();
                _messageList?.Clear();
                _nextCursor = null;
                _showPinsButton?.AddToClassList("hidden");
                _backPinsButton?.RemoveFromClassList("hidden");
                _loadOlderButton?.AddToClassList("hidden");
                if (_channelLabel != null) _channelLabel.text = "Mensajes fijados";
                var pins = result != null ? result.pins : null;
                if (pins == null || pins.Length == 0)
                {
                    ShowEmptyMessages();
                    SetLocalStatus("La alianza no tiene mensajes fijados.", false);
                    return;
                }
                foreach (var pin in pins)
                {
                    if (pin?.message == null) continue;
                    pin.message.pinned = true;
                    AppendMessage(pin.message);
                }
                    SetLocalStatus("Mensajes fijados por tu alianza. Líderes y oficiales pueden administrarlos.", false);
            });
        }

        private void ReturnToMessages()
        {
            _showingPins = false;
            _backPinsButton?.AddToClassList("hidden");
            _showPinsButton?.EnableInClassList("hidden", _channel != ChatChannel.Alliance);
            SetChannelVisuals(_channel);
            LoadCurrentChannel(false);
        }

        private void ToggleReaction(ChatMessageDto message, string reaction)
        {
            if (!_isConfigured || message == null || string.IsNullOrWhiteSpace(message.id)) return;
            var path = "/chat/messages/" + Escape(message.id) + "/reaction?worldId=" + Escape(_worldId);
            _api.PutJson(path, JsonUtility.ToJson(new ChatReactionRequestDto { reaction = reaction }), response =>
            {
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                SetLocalStatus("Reacción actualizada.", false);
                RefreshCurrentView();
            });
        }

        private void TogglePin(ChatMessageDto message)
        {
            if (!_isConfigured || message == null || string.IsNullOrWhiteSpace(message.id) || _channel != ChatChannel.Alliance) return;
            var path = "/chat/pins/" + Escape(message.id) + "?worldId=" + Escape(_worldId);
            Action<ApiResponse> completed = response =>
            {
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                SetLocalStatus(message.pinned ? "Mensaje quitado de fijados." : "Mensaje fijado para la alianza.", false);
                if (_showingPins) ShowPinnedMessages();
                else RefreshCurrentView();
            };
            if (message.pinned) _api.Delete(path, completed);
            else _api.PostJson(path, "{}", completed);
        }

        private void ReportMessage(ChatMessageDto message, string reason)
        {
            if (!_isConfigured || message == null || string.IsNullOrWhiteSpace(message.id) ||
                string.IsNullOrWhiteSpace(message.senderUserId) || message.senderUserId == _playerId) return;
            _api.PostJson("/chat/messages/" + Escape(message.id) + "/report?worldId=" + Escape(_worldId),
                JsonUtility.ToJson(new ChatReportRequestDto { reason = string.IsNullOrWhiteSpace(reason) ? "OTHER" : reason }), response =>
                {
                    if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                    SetLocalStatus("Denuncia enviada al equipo de moderación.", false);
                });
        }

        private void RefreshBlockedUsers()
        {
            if (!_isConfigured || _api == null) return;
            var requestedPlayer = _playerId;
            _api.Get("/blocks", response =>
            {
                if (!_isConfigured || requestedPlayer != _playerId || !response.IsSuccess) return;
                ChatBlocksResponseDto result;
                try { result = JsonUtility.FromJson<ChatBlocksResponseDto>(response.Body); }
                catch (Exception exception) { Debug.LogWarning("No se pudo leer la lista de bloqueos: " + exception.Message); return; }
                _blockedUserIds.Clear();
                if (result?.blocks != null)
                    foreach (var block in result.blocks)
                        if (block != null && !string.IsNullOrWhiteSpace(block.blockedUserId))
                            _blockedUserIds.Add(block.blockedUserId);
                if (_isOpen)
                {
                    if (_showingBlockedUsers) LoadBlockedUsers();
                    else RefreshCurrentView();
                }
            });
        }

        private void ShowBlockedUsers()
        {
            if (!_isConfigured || !_isOpen || _blockListView == null) return;
            _requestGeneration++;
            _requestPending = _olderRequestPending = false;
            _returnToPinsAfterBlocks = _showingPins;
            _showingPins = false;
            _showingBlockedUsers = true;
            _privateListView?.AddToClassList("hidden");
            _messageView?.AddToClassList("hidden");
            _blockListView.RemoveFromClassList("hidden");
            if (_title != null) _title.text = "Jugadores bloqueados";
            if (_context != null) _context.text = "Administrá a quién ocultás o desbloqueás en tus canales.";
            _reportPicker?.AddToClassList("hidden");
            _showPinsButton?.AddToClassList("hidden");
            _backPinsButton?.AddToClassList("hidden");
            LoadBlockedUsers();
        }

        private void LoadBlockedUsers()
        {
            if (!_isConfigured || !_showingBlockedUsers || _blockList == null) return;
            _blockList.Clear();
            AddEmptyRow(_blockList, "Cargando bloqueos…");
            var requestedPlayer = _playerId;
            _api.Get("/blocks", response =>
            {
                if (!_isConfigured || !_showingBlockedUsers || requestedPlayer != _playerId) return;
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                ChatBlocksResponseDto result;
                try { result = JsonUtility.FromJson<ChatBlocksResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudo leer la lista de bloqueos: " + exception.Message, true); return; }

                _blockedUserIds.Clear();
                _blockList.Clear();
                var blocks = result != null ? result.blocks : null;
                if (blocks == null || blocks.Length == 0)
                {
                    AddEmptyRow(_blockList, "No bloqueaste a ningún jugador.");
                    SetLocalStatus("La lista de bloqueos está vacía.", false);
                    return;
                }
                foreach (var item in blocks)
                {
                    if (item == null || string.IsNullOrWhiteSpace(item.blockedUserId)) continue;
                    _blockedUserIds.Add(item.blockedUserId);
                    var row = new VisualElement();
                    row.AddToClassList("chat-blocked-row");
                    var name = new Label(string.IsNullOrWhiteSpace(item.blockedName) ? "Jugador" : item.blockedName) { enableRichText = false };
                    name.AddToClassList("chat-blocked-name");
                    row.Add(name);
                    var unblock = new Button { text = "Desbloquear" };
                    unblock.AddToClassList("chat-message-action-button");
                    unblock.clicked += () => UnblockUser(item.blockedUserId, unblock);
                    row.Add(unblock);
                    _blockList.Add(row);
                }
                SetLocalStatus("Los bloqueos también se aplican a mensajes privados y correo.", false);
            });
        }

        private void ReturnFromBlockedUsers()
        {
            _requestGeneration++;
            _requestPending = _olderRequestPending = false;
            _showingBlockedUsers = false;
            _blockListView?.AddToClassList("hidden");
            if (_returnToPinsAfterBlocks)
            {
                _returnToPinsAfterBlocks = false;
                _showingPins = true;
                ShowPinnedMessages();
                return;
            }
            _showingPins = false;
            SetChannelVisuals(_channel);
            if (_channel == ChatChannel.Private && string.IsNullOrWhiteSpace(_conversationId))
            {
                ShowPrivateList();
                LoadConversations();
            }
            else
            {
                if (_channel == ChatChannel.Private && _title != null) _title.text = "Mensajes privados";
                _privateListView?.AddToClassList("hidden");
                _messageView?.RemoveFromClassList("hidden");
                if (_channel == ChatChannel.Private) LoadMessages(false);
                else LoadCurrentChannel(false);
            }
        }

        private void UnblockUser(string userId, Button button)
        {
            if (!_isConfigured || string.IsNullOrWhiteSpace(userId)) return;
            button?.SetEnabled(false);
            _api.Delete("/blocks/" + Escape(userId), response =>
            {
                if (!response.IsSuccess)
                {
                    button?.SetEnabled(true);
                    SetLocalStatus(DescribeError(response), true);
                    return;
                }
                _blockedUserIds.Remove(userId);
                SetLocalStatus("Jugador desbloqueado.", false);
                LoadBlockedUsers();
            });
        }

        private void ToggleBlock(ChatMessageDto message, Button button)
        {
            if (!_isConfigured || message == null || string.IsNullOrWhiteSpace(message.senderUserId) || message.senderUserId == _playerId) return;
            var targetId = message.senderUserId;
            var wasBlocked = _blockedUserIds.Contains(targetId);
            button?.SetEnabled(false);
            Action<ApiResponse> completed = response =>
            {
                button?.SetEnabled(true);
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                if (wasBlocked) _blockedUserIds.Remove(targetId);
                else _blockedUserIds.Add(targetId);
                SetLocalStatus(wasBlocked ? "Jugador desbloqueado." : "Jugador bloqueado. No recibirás nuevos mensajes de esta cuenta.", false);
                RefreshCurrentView();
            };
            if (wasBlocked) _api.Delete("/blocks/" + Escape(targetId), completed);
            else _api.PostJson("/blocks", JsonUtility.ToJson(new ChatBlockRequestDto { userId = targetId }), completed);
        }

        private void ShareCurrentCoordinate()
        {
            if (!_isConfigured || !_isOpen) return;
            var coordinate = _coordinateProvider != null ? _coordinateProvider() : null;
            if (!coordinate.HasValue)
            {
                SetLocalStatus("Abrí el World Map para compartir el centro visible del mapa.", true);
                return;
            }
            SendSharedMessage("COORDINATE", "Ubicación compartida", "", new ChatCoordinateDto
            {
                worldId = _worldId,
                x = coordinate.Value.x,
                y = coordinate.Value.y,
            });
        }

        private void ToggleReportPicker()
        {
            if (!_isConfigured || !_isOpen || _channel != ChatChannel.Private || string.IsNullOrWhiteSpace(_conversationId) || _reportPicker == null) return;
            if (!_reportPicker.ClassListContains("hidden")) { CloseReportPicker(); return; }
            _reportPicker.RemoveFromClassList("hidden");
            LoadOwnReports();
        }

        private void CloseReportPicker() => _reportPicker?.AddToClassList("hidden");

        private void LoadOwnReports()
        {
            if (_reportList == null) return;
            _reportList.Clear();
            SetLocalStatus("Cargando informes propios…", false);
            var requestedWorld = _worldId;
            var requestedConversation = _conversationId;
            _api.Get("/reports", response =>
            {
                if (!_isOpen || _reportPicker == null || _reportPicker.ClassListContains("hidden") ||
                    requestedWorld != _worldId || requestedConversation != _conversationId) return;
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                ChatGameReportsResponseDto result;
                try { result = JsonUtility.FromJson<ChatGameReportsResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudieron leer tus informes: " + exception.Message, true); return; }
                var reports = result != null ? result.reports : null;
                if (reports == null || reports.Length == 0)
                {
                    AddEmptyRow(_reportList, "No tenés informes para compartir.");
                    return;
                }
                foreach (var report in reports)
                {
                    if (report == null || string.IsNullOrWhiteSpace(report.id)) continue;
                    var title = string.IsNullOrWhiteSpace(report.title) ? report.type ?? "Informe" : report.title;
                    var option = new Button { text = title, name = "chat-report-option" };
                    option.AddToClassList("chat-report-option");
                    option.clicked += () => SendSharedMessage("REPORT", "Informe compartido", report.id, null);
                    _reportList.Add(option);
                }
                SetLocalStatus("El informe se comparte con permiso privado para este destinatario.", false);
            });
        }

        private void SendSharedMessage(string kind, string text, string reportId, ChatCoordinateDto coordinate)
        {
            if (!_isConfigured || !_isOpen || string.IsNullOrWhiteSpace(kind)) return;
            if (_channel == ChatChannel.Private && string.IsNullOrWhiteSpace(_conversationId))
            {
                SetLocalStatus("Abrí una conversación privada antes de compartir.", true);
                return;
            }
            if (kind == "REPORT" && _channel != ChatChannel.Private)
            {
                SetLocalStatus("Los informes solo se pueden compartir en conversaciones privadas.", true);
                return;
            }

            var retry = _retryShareKind == kind && _retryShareReportId == reportId &&
                        (!string.IsNullOrWhiteSpace(reportId) || CoordinatesEqual(_retryShareCoordinate, coordinate)) &&
                        !string.IsNullOrWhiteSpace(_retryClientMessageId);
            var clientMessageId = retry ? _retryClientMessageId : Guid.NewGuid().ToString("N");
            var body = _channel == ChatChannel.Private
                ? JsonUtility.ToJson(new ChatSendPrivateMessageRequestDto
                {
                    channel = ChannelName(_channel), message = text, conversationId = _conversationId,
                    clientMessageId = clientMessageId, messageKind = kind, reportId = reportId, coordinate = coordinate,
                })
                : JsonUtility.ToJson(new ChatSendMessageRequestDto
                {
                    channel = ChannelName(_channel), message = text, clientMessageId = clientMessageId,
                    messageKind = kind, reportId = reportId, coordinate = coordinate,
                });
            var generation = _requestGeneration;
            _sendButton?.SetEnabled(false);
            SetLocalStatus(kind == "REPORT" ? "Compartiendo informe…" : "Compartiendo ubicación…", false);
            _api.PostJson("/chat/messages?worldId=" + Escape(_worldId), body, response =>
            {
                _sendButton?.SetEnabled(true);
                if (generation != _requestGeneration || !_isOpen) return;
                if (!response.IsSuccess)
                {
                    _retryMessageText = text;
                    _retryClientMessageId = clientMessageId;
                    _retryShareKind = kind;
                    _retryShareReportId = reportId;
                    _retryShareCoordinate = coordinate;
                    SetLocalStatus(DescribeError(response) + " Podés volver a compartir sin duplicar el mensaje.", true);
                    return;
                }
                ChatSendMessageResponseDto result;
                try { result = JsonUtility.FromJson<ChatSendMessageResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudo leer la referencia compartida: " + exception.Message, true); return; }
                if (result?.message == null) { SetLocalStatus("No se pudo compartir el enlace. Intentá de nuevo.", true); return; }
                _retryMessageText = _retryClientMessageId = _retryShareKind = _retryShareReportId = null;
                _retryShareCoordinate = null;
                CloseReportPicker();
                AppendMessage(result.message);
                ScrollToBottom();
                MarkRead(result.message.id, _conversationId);
                SetLocalStatus(kind == "REPORT" ? "Informe compartido." : "Ubicación compartida.", false);
                if (_channel == ChatChannel.Private) LoadConversations();
            });
        }

        private static bool CoordinatesEqual(ChatCoordinateDto left, ChatCoordinateDto right)
        {
            if (left == null || right == null) return left == right;
            return left.worldId == right.worldId && Mathf.Approximately(left.x, right.x) && Mathf.Approximately(left.y, right.y);
        }

        private void OpenSharedCoordinate(ChatMessageDto message)
        {
            var point = message?.sharedReference;
            if (point == null || point.kind != "COORDINATE") return;
            SharedCoordinateSelected?.Invoke(point.worldId, point.x, point.y);
        }

        private void LoadSharedReport(ChatMessageDto message)
        {
            var grantId = message?.sharedReference?.grantId;
            if (string.IsNullOrWhiteSpace(grantId)) { SetLocalStatus("El mensaje no contiene una referencia de informe válida.", true); return; }
            var generation = _requestGeneration;
            _api.Get("/chat/shared-reports/" + Escape(grantId) + "?worldId=" + Escape(_worldId), response =>
            {
                if (generation != _requestGeneration || !_isOpen) return;
                if (!response.IsSuccess) { SetLocalStatus(DescribeError(response), true); return; }
                ChatSharedReportResponseDto result;
                try { result = JsonUtility.FromJson<ChatSharedReportResponseDto>(response.Body); }
                catch (Exception exception) { SetLocalStatus("No se pudo abrir el informe compartido: " + exception.Message, true); return; }
                var report = result != null ? result.report : null;
                if (report == null) { SetLocalStatus("El informe ya no está disponible para esta cuenta.", true); return; }
                var title = report.title ?? report.type ?? "Informe";
                var summary = string.IsNullOrWhiteSpace(report.summary) ? "Sin resumen adicional." : report.summary;
                SetLocalStatus(title + " · " + summary, false);
            });
        }

        private void MarkRead(string messageId, string conversationId)
        {
            if (!_isConfigured || string.IsNullOrWhiteSpace(messageId)) return;
            var body = _channel == ChatChannel.Private
                ? JsonUtility.ToJson(new ChatPrivateReadRequestDto
                {
                    channel = ChannelName(_channel), messageId = messageId, conversationId = conversationId,
                })
                : JsonUtility.ToJson(new ChatReadRequestDto
                {
                    channel = ChannelName(_channel), messageId = messageId,
                });
            _api.PostJson("/chat/read?worldId=" + Escape(_worldId), body, response =>
            {
                if (response.IsSuccess) RefreshUnread();
                else if (_isOpen) SetLocalStatus("No se pudo marcar como leído. Intentá de nuevo.", true);
            });
        }

        private void RefreshUnread()
        {
            if (!_isConfigured || _api == null) return;
            var generation = _requestGeneration;
            var requestedWorld = _worldId;
            var requestedCity = _cityId;
            var requestedPlayer = _playerId;
            var path = "/auth/hud-summary?worldId=" + Escape(requestedWorld) + "&cityId=" + Escape(requestedCity);
            _api.Get(path, response =>
            {
                if (!_isConfigured || !response.IsSuccess || generation != _requestGeneration ||
                    requestedWorld != _worldId || requestedCity != _cityId || requestedPlayer != _playerId) return;
                try
                {
                    var summary = JsonUtility.FromJson<ChatUnreadSummaryDto>(response.Body);
                    if (summary?.unread != null && summary.worldId == _worldId)
                        SetUnread(summary.unread.globalChat, summary.unread.allianceChat, summary.unread.privateChat);
                }
                catch (Exception exception) { Debug.LogWarning("No se pudieron leer los contadores del chat: " + exception.Message); }
            });
        }

        private void RefreshCurrentView()
        {
            if (!_isOpen) return;
            RefreshUnread();
            if (_showingPins)
            {
                ShowPinnedMessages();
                return;
            }
            if (_channel == ChatChannel.Private)
            {
                if (string.IsNullOrWhiteSpace(_conversationId)) LoadConversations();
                else LoadCurrentChannel(false);
            }
            else LoadCurrentChannel(false);
        }

        private void OnRealtimeMessage(RealtimeGatewayMessageDto message)
        {
            if (!_isConfigured || message == null) return;
            RealtimeMessageReceived?.Invoke(message);
            if (message.type == "SNAPSHOT_REQUIRED")
            {
                QueueRealtimeRefresh();
                return;
            }
            if (message.type != "EVENT" || string.IsNullOrEmpty(message.eventType) ||
                !message.eventType.StartsWith("CHAT_", StringComparison.Ordinal)) return;
            if (!string.IsNullOrEmpty(message.worldId) && message.worldId != _worldId) return;
            QueueRealtimeRefresh();
        }

        private void OnRealtimeConnectionStateChanged(bool connected, string detail)
        {
            if (!_isOpen || connected || string.IsNullOrWhiteSpace(detail)) return;
            SetLocalStatus(detail, false);
        }

        private void QueueRealtimeRefresh()
        {
            if (!_isConfigured) return;
            if (_requestPending || _olderRequestPending)
            {
                _realtimeRefreshQueued = true;
                return;
            }
            if (_realtimeRefreshRoutine == null) _realtimeRefreshRoutine = StartCoroutine(RefreshAfterRealtimeBurst());
        }

        private IEnumerator RefreshAfterRealtimeBurst()
        {
            yield return new WaitForSecondsRealtime(0.2f);
            _realtimeRefreshRoutine = null;
            if (!_isConfigured) yield break;
            RefreshUnread();
            if (!_isOpen) yield break;
            if (_channel == ChatChannel.Private && string.IsNullOrWhiteSpace(_conversationId)) LoadConversations();
            else RefreshCurrentView();
        }

        private void FlushRealtimeRefresh()
        {
            if (!_realtimeRefreshQueued || _requestPending || _olderRequestPending) return;
            _realtimeRefreshQueued = false;
            QueueRealtimeRefresh();
        }

        private void SetUnread(int global, int alliance, int privateCount)
        {
            _globalUnread = Mathf.Max(0, global);
            _allianceUnread = Mathf.Max(0, alliance);
            _privateUnread = Mathf.Max(0, privateCount);
            _totalUnread = _globalUnread + _allianceUnread + _privateUnread;
            if (_globalTab != null) _globalTab.text = TabText("Global", _globalUnread);
            if (_allianceTab != null) _allianceTab.text = TabText("Alianza", _allianceUnread);
            if (_privateTab != null) _privateTab.text = TabText("Privados", _privateUnread);
            if (_unreadBadge == null) return;
            _unreadBadge.text = _totalUnread > 99 ? "99+" : _totalUnread.ToString(CultureInfo.InvariantCulture);
            _unreadBadge.EnableInClassList("hidden", _totalUnread == 0);
        }

        private static string TabText(string title, int unread) => unread <= 0
            ? title
            : title + " · " + (unread > 99 ? "99+" : unread.ToString(CultureInfo.InvariantCulture));

        private void SetLocalStatus(string message, bool isError)
        {
            if (_localStatus == null) return;
            _localStatus.text = message ?? "";
            _localStatus.EnableInClassList("chat-status-error", isError);
            _localStatus.EnableInClassList("chat-status-ok", !isError);
        }

        private void AppendMessage(ChatMessageDto message)
        {
            if (message == null || string.IsNullOrWhiteSpace(message.id) || _mountedMessageIds.Contains(message.id)) return;
            if (_messages.Count == 0 && _messageList != null)
            {
                for (var i = _messageList.childCount - 1; i >= 0; i--)
                    if (_messageList[i].ClassListContains("chat-empty-state")) _messageList.RemoveAt(i);
            }
            _messages.Add(message);
            _mountedMessageIds.Add(message.id);
            _messageList?.Add(CreateMessageRow(message));
            TrimMessageWindow(false);
        }

        private void InsertMessage(ChatMessageDto message, int index)
        {
            if (message == null || string.IsNullOrWhiteSpace(message.id) || _mountedMessageIds.Contains(message.id)) return;
            _messages.Insert(Mathf.Clamp(index, 0, _messages.Count), message);
            _mountedMessageIds.Add(message.id);
            if (_messageList != null) _messageList.Insert(Mathf.Clamp(index, 0, _messageList.childCount), CreateMessageRow(message));
            TrimMessageWindow(true);
        }

        private VisualElement CreateMessageRow(ChatMessageDto message)
        {
            var row = new VisualElement { name = "chat-message-row" };
            row.AddToClassList("chat-message-row");
            var mine = !string.IsNullOrEmpty(_playerId) && message.senderUserId == _playerId;
            row.EnableInClassList("chat-message-mine", mine);
            var meta = new VisualElement();
            meta.AddToClassList("chat-message-meta");
            var author = new Label(mine ? "Vos" : (message.senderName ?? "Comandante")) { enableRichText = false };
            author.AddToClassList("chat-message-author");
            meta.Add(author);
            var time = new Label(FormatTimestamp(message.createdAt));
            time.AddToClassList("chat-message-time");
            var trailing = new VisualElement();
            trailing.AddToClassList("chat-message-meta-trailing");
            trailing.Add(time);
            var options = new Button { text = "⋯", tooltip = "Acciones del mensaje" };
            options.AddToClassList("chat-message-options-button");
            trailing.Add(options);
            meta.Add(trailing);
            row.Add(meta);
            if (message.pinned)
            {
                var pinnedLabel = new Label("⚑ Fijado por la alianza");
                pinnedLabel.AddToClassList("chat-pin-indicator");
                row.Add(pinnedLabel);
            }
            var body = new Label(FormatMessageContent(message)) { enableRichText = false };
            body.AddToClassList("chat-message-copy");
            row.Add(body);
            var actions = new VisualElement();
            actions.AddToClassList("chat-message-actions");
            actions.AddToClassList("hidden");
            options.clicked += () => actions.EnableInClassList("hidden", !actions.ClassListContains("hidden"));

            foreach (var reaction in ChatReactions)
            {
                var reactionState = FindReaction(message.reactions, reaction);
                var reactionButton = new Button { text = reaction + (reactionState.count > 0 ? " " + reactionState.count.ToString(CultureInfo.InvariantCulture) : ""), tooltip = "Reaccionar" };
                reactionButton.AddToClassList("chat-reaction-button");
                reactionButton.EnableInClassList("chat-reaction-mine", reactionState.mine);
                reactionButton.clicked += () => ToggleReaction(message, reaction);
                actions.Add(reactionButton);
            }

            if (message.channel == "ALLIANCE")
            {
                var pinButton = new Button { text = message.pinned ? "Quitar fijado" : "Fijar", tooltip = "Requiere rol de líder u oficial" };
                pinButton.AddToClassList("chat-message-action-button");
                pinButton.clicked += () => TogglePin(message);
                actions.Add(pinButton);
            }
            if (message.messageKind == "COORDINATE" && message.sharedReference != null)
            {
                var openMap = new Button { text = "Abrir en mapa" };
                openMap.AddToClassList("chat-message-action-button");
                openMap.clicked += () => OpenSharedCoordinate(message);
                actions.Add(openMap);
            }
            if (message.messageKind == "REPORT" && message.sharedReference != null)
            {
                var openReport = new Button { text = "Ver informe" };
                openReport.AddToClassList("chat-message-action-button");
                openReport.clicked += () => LoadSharedReport(message);
                actions.Add(openReport);
            }
            if (!mine && !string.IsNullOrWhiteSpace(message.senderUserId) && message.messageKind != "SYSTEM")
            {
                var reason = new DropdownField
                {
                    choices = new List<string> { "SPAM", "HARASSMENT", "HATE", "EXPLOIT", "OTHER" },
                    index = 4,
                    tooltip = "Motivo de la denuncia",
                };
                reason.AddToClassList("chat-message-action-reason");
                var report = new Button { text = "Denunciar" };
                report.AddToClassList("chat-message-action-button");
                report.clicked += () => ReportMessage(message, reason.value);
                actions.Add(reason);
                actions.Add(report);

                var blocked = _blockedUserIds.Contains(message.senderUserId);
                var block = new Button { text = blocked ? "Desbloquear" : "Bloquear" };
                block.AddToClassList("chat-message-action-button");
                block.clicked += () => ToggleBlock(message, block);
                actions.Add(block);
            }
            row.Add(actions);
            return row;
        }

        private static readonly string[] ChatReactions = { "👍", "❤️", "⚔️", "🛡️" };

        private static ChatReactionSummary FindReaction(ChatReactionDto[] reactions, string type)
        {
            if (reactions != null)
                foreach (var reaction in reactions)
                    if (reaction != null && reaction.reaction == type)
                        return new ChatReactionSummary { count = reaction.count, mine = reaction.mine };
            return default;
        }

        private struct ChatReactionSummary
        {
            public int count;
            public bool mine;
        }

        private void TrimMessageWindow(bool removeNewest)
        {
            while (_messages.Count > MaxMountedMessages)
            {
                var removeIndex = removeNewest ? _messages.Count - 1 : 0;
                var removed = _messages[removeIndex];
                _messages.RemoveAt(removeIndex);
                _mountedMessageIds.Remove(removed.id);
                if (_messageList != null && _messageList.childCount > 0) _messageList.RemoveAt(removeIndex);
            }
            if (_messages.Count == 1 && _messageList != null) _messageList.schedule.Execute(() => _messageList?.ScrollTo(_messageList.contentContainer)).ExecuteLater(0);
        }

        private void ShowEmptyMessages()
        {
            if (_messageList == null) return;
            var empty = new Label("No hay mensajes todavía. Podés iniciar la conversación con un saludo.") { enableRichText = false };
            empty.AddToClassList("chat-empty-state");
            _messageList.Add(empty);
        }

        private static void AddEmptyRow(VisualElement parent, string message)
        {
            if (parent == null) return;
            parent.Clear();
            var label = new Label(message) { enableRichText = false };
            label.AddToClassList("chat-empty-state");
            parent.Add(label);
        }

        private void ScrollToBottom()
        {
            if (_messageList == null) return;
            _messageList.schedule.Execute(() => _messageList?.ScrollTo(_messageList.contentContainer)).ExecuteLater(0);
        }

        private void ResetConversationState()
        {
            _requestGeneration++;
            _requestPending = _olderRequestPending = false;
            _showingBlockedUsers = false;
            _returnToPinsAfterBlocks = false;
            _blockListView?.AddToClassList("hidden");
            _conversationId = _conversationName = "";
            _nextCursor = null;
            ClearRetryState();
            _messages.Clear();
            _mountedMessageIds.Clear();
            _conversationList?.Clear();
            _playerList?.Clear();
            _messageList?.Clear();
            if (_composer != null) _composer.value = "";
            _channel = ChatChannel.Global;
            _globalTab?.EnableInClassList("chat-tab-selected", true);
            _allianceTab?.EnableInClassList("chat-tab-selected", false);
            _privateTab?.EnableInClassList("chat-tab-selected", false);
            _privateListView?.AddToClassList("hidden");
            _messageView?.RemoveFromClassList("hidden");
            _playerPicker?.AddToClassList("hidden");
        }

        private void ClearRetryState()
        {
            _retryMessageText = _retryClientMessageId = null;
            _retryShareKind = _retryShareReportId = null;
            _retryShareCoordinate = null;
        }

        private static string FormatMessageContent(ChatMessageDto message)
        {
            if (message == null) return "";
            if (message.messageKind == "COORDINATE")
            {
                var point = message.sharedReference;
                return point != null
                    ? "⌖ Ubicación compartida · " + Mathf.RoundToInt(point.x).ToString(CultureInfo.InvariantCulture) + ", " + Mathf.RoundToInt(point.y).ToString(CultureInfo.InvariantCulture)
                    : "⌖ " + (message.message ?? "Ubicación compartida");
            }
            if (message.messageKind == "REPORT") return "▤ " + (message.message ?? "Informe compartido");
            return message.message ?? "";
        }

        private static string FormatTimestamp(string raw)
        {
            if (DateTimeOffset.TryParse(raw, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var value))
                return value.ToLocalTime().ToString("HH:mm", CultureInfo.CurrentCulture);
            return "";
        }

        private static string ChannelName(ChatChannel channel)
        {
            switch (channel)
            {
                case ChatChannel.Alliance: return "ALLIANCE";
                case ChatChannel.Private: return "PRIVATE";
                default: return "GLOBAL";
            }
        }

        private static string Escape(string value) => Uri.EscapeDataString(value ?? "");

        private static string DescribeError(ApiResponse response)
        {
            if (response == null) return "No pudimos conectar. Revisá tu conexión e intentá de nuevo.";
            try
            {
                if (!string.IsNullOrWhiteSpace(response.Body))
                {
                    var dto = JsonUtility.FromJson<ChatErrorDto>(response.Body);
                    if (dto != null && !string.IsNullOrWhiteSpace(dto.error))
                    {
                        if (dto.error.IndexOf("Alliance membership", StringComparison.OrdinalIgnoreCase) >= 0)
                            return "Tu cuenta no pertenece a una alianza de este mundo.";
                        if (dto.error.IndexOf("muted", StringComparison.OrdinalIgnoreCase) >= 0)
                            return "No podés escribir en este momento." + (string.IsNullOrWhiteSpace(dto.reason) ? "" : " " + dto.reason);
                        return "No se pudo completar la acción. Volvé a intentarlo.";
                    }
                }
            }
            catch { }
            return "No se pudo completar la acción. Intentá de nuevo en un momento.";
        }

        [Serializable] private sealed class CreateConversationRequest { public string recipientUserId; }
        [Serializable] private sealed class ChatBlockRequestDto { public string userId; }
    }
}
