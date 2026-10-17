using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Etheria.Runtime.Models;
using UnityEngine;
#if UNITY_WEBGL && !UNITY_EDITOR
using System.Runtime.InteropServices;
#endif
#if !UNITY_WEBGL || UNITY_EDITOR
using System.Net.WebSockets;
using System.Threading;
using System.Threading.Tasks;
#endif

namespace Etheria.Runtime.Networking
{
    /// <summary>
    /// Owns one ticket-authenticated connection to the existing Etheria gateway. It stays on the
    /// persistent HUD object so scene changes do not interrupt chat or personal notifications.
    /// </summary>
    public sealed class AuthenticatedRealtimeClient : MonoBehaviour
    {
        private const int MaxMessageBytes = 128 * 1024;
        private const string CursorPreferencePrefix = "etheria.realtime.cursor.";

        private EtheriaApiClient _api;
        private Action<RealtimeGatewayMessageDto> _messageReceived;
        private Action<bool, string> _connectionStateChanged;
        private string _worldId = "";
        private string _cityId = "";
        private string _userId = "";
        private string _cursorPreferenceKey = "";
        private string _lastEventId = "";
        private int _generation;
        private Coroutine _connectionLoop;
        private readonly HashSet<string> _recentEventIds = new HashSet<string>(StringComparer.Ordinal);
        private readonly Queue<string> _recentEventOrder = new Queue<string>();

        private bool IsCurrent(int generation) => this != null && isActiveAndEnabled && generation == _generation;

#if !UNITY_WEBGL || UNITY_EDITOR
        private ClientWebSocket _socket;
        private CancellationTokenSource _socketCancellation;
#elif UNITY_WEBGL && !UNITY_EDITOR
        private bool _webGlSocketOpen;
        private bool _webGlSocketClosed = true;
        private int _webGlSocketGeneration;

        [DllImport("__Internal")] private static extern void EtheriaRealtimeConnect(string url, string gameObjectName, string authJson);
        [DllImport("__Internal")] private static extern int EtheriaRealtimeSend(string text);
        [DllImport("__Internal")] private static extern void EtheriaRealtimeClose();
#endif

        public bool IsSupported
        {
            get => true;
        }

        public void Initialize(EtheriaApiClient api, Action<RealtimeGatewayMessageDto> messageReceived,
            Action<bool, string> connectionStateChanged = null)
        {
            _api = api;
            _messageReceived = messageReceived;
            _connectionStateChanged = connectionStateChanged;
        }

        public void Configure(string worldId, string cityId, string userId)
        {
            worldId ??= "";
            cityId ??= "";
            userId ??= "";
            if (_worldId == worldId && _cityId == cityId && _userId == userId) return;

            var sameAccountAndWorld = _worldId == worldId && _userId == userId;
            StopConnectionLoop();
            _generation++;
            _worldId = worldId;
            _cityId = cityId;
            _userId = userId;
            _cursorPreferenceKey = string.IsNullOrEmpty(worldId) || string.IsNullOrEmpty(userId)
                ? ""
                : CursorPreferencePrefix + worldId + "." + userId;

            if (!sameAccountAndWorld)
            {
                _lastEventId = string.IsNullOrEmpty(_cursorPreferenceKey)
                    ? ""
                    : PlayerPrefs.GetString(_cursorPreferenceKey, "");
                _recentEventIds.Clear();
                _recentEventOrder.Clear();
            }

            if (_api != null && !string.IsNullOrEmpty(_worldId) && !string.IsNullOrEmpty(_cityId) && !string.IsNullOrEmpty(_userId))
                _connectionLoop = StartCoroutine(ConnectionLoop(_generation));
        }

        public void ResetSession()
        {
            var oldPreferenceKey = _cursorPreferenceKey;
            StopConnectionLoop();
            _generation++;
            _worldId = _cityId = _userId = _cursorPreferenceKey = _lastEventId = "";
            _recentEventIds.Clear();
            _recentEventOrder.Clear();
            if (!string.IsNullOrEmpty(oldPreferenceKey))
            {
                PlayerPrefs.DeleteKey(oldPreferenceKey);
                PlayerPrefs.Save();
            }
            _connectionStateChanged?.Invoke(false, "");
        }

        private void OnApplicationPause(bool paused)
        {
            if (paused) SaveCursor();
        }

        private void OnApplicationQuit() => SaveCursor();

        private void OnDestroy() => ResetSession();

        private void StopConnectionLoop()
        {
            if (_connectionLoop != null)
            {
                StopCoroutine(_connectionLoop);
                _connectionLoop = null;
            }
#if !UNITY_WEBGL || UNITY_EDITOR
            CloseSocket();
#elif UNITY_WEBGL && !UNITY_EDITOR
            CloseWebGlSocket();
#endif
        }

#if !UNITY_WEBGL || UNITY_EDITOR
        private IEnumerator ConnectionLoop(int generation)
        {
            var retryDelay = 1.5f;
            while (IsCurrent(generation))
            {
                ApiResponse ticketResponse = null;
                var ticketFinished = false;
                _api.PostJson("/auth/realtime/ticket", JsonUtility.ToJson(new RealtimeTicketRequestDto
                {
                    worldId = _worldId,
                    cityId = _cityId,
                }), response =>
                {
                    ticketResponse = response;
                    ticketFinished = true;
                });

                while (!ticketFinished && IsCurrent(generation)) yield return null;
                if (!IsCurrent(generation)) yield break;
                if (ticketResponse == null || !ticketResponse.IsSuccess)
                {
                    NotifyConnection(false, ticketResponse?.Error ?? "No se pudo renovar el acceso en vivo.");
                    yield return new WaitForSecondsRealtime(retryDelay);
                    retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    continue;
                }

                RealtimeTicketResponseDto ticket = null;
                string ticketParseError = "";
                try { ticket = JsonUtility.FromJson<RealtimeTicketResponseDto>(ticketResponse.Body); }
                catch (Exception exception)
                {
                    ticketParseError = exception.Message;
                }
                if (!string.IsNullOrEmpty(ticketParseError))
                {
                    NotifyConnection(false, "No se pudo leer el ticket del chat: " + ticketParseError);
                    yield return new WaitForSecondsRealtime(retryDelay);
                    retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    continue;
                }
                if (ticket == null || string.IsNullOrWhiteSpace(ticket.ticket))
                {
                    NotifyConnection(false, "No se pudo conectar al chat. Volvé a intentarlo.");
                    yield return new WaitForSecondsRealtime(retryDelay);
                    retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    continue;
                }

                var socket = new ClientWebSocket();
                var cancellation = new CancellationTokenSource();
                _socket = socket;
                _socketCancellation = cancellation;
                socket.Options.KeepAliveInterval = TimeSpan.FromSeconds(25);
                Task connectTask;
                Exception connectStartError = null;
                try { connectTask = socket.ConnectAsync(BuildGatewayUri(_api.ResolvedBaseUrl), cancellation.Token); }
                catch (Exception exception)
                {
                    connectTask = null;
                    connectStartError = exception;
                }
                if (connectTask == null)
                {
                    CloseSocket();
                    NotifyConnection(false, "No se pudo iniciar el chat en vivo: " + connectStartError?.Message);
                    yield return new WaitForSecondsRealtime(retryDelay);
                    retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    continue;
                }
                while (!connectTask.IsCompleted && IsCurrent(generation)) yield return null;
                if (!IsCurrent(generation))
                {
                    cancellation.Cancel();
                    socket.Abort();
                    socket.Dispose();
                    cancellation.Dispose();
                    yield break;
                }
                if (connectTask.IsFaulted || connectTask.IsCanceled)
                {
                    var error = connectTask.Exception?.GetBaseException().Message ?? "conexión cancelada";
                    socket.Dispose();
                    cancellation.Dispose();
                    NotifyConnection(false, "No se pudo conectar al chat en vivo: " + error);
                    yield return new WaitForSecondsRealtime(retryDelay);
                    retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    continue;
                }

                var authJson = JsonUtility.ToJson(new RealtimeAuthRequestDto
                {
                    type = "AUTH",
                    ticket = ticket.ticket,
                    lastEventId = _lastEventId,
                });
                var authTask = SendText(socket, authJson, cancellation.Token);
                while (!authTask.IsCompleted && IsCurrent(generation)) yield return null;
                if (authTask.IsFaulted || authTask.IsCanceled || !IsCurrent(generation))
                {
                    var error = authTask.Exception?.GetBaseException().Message ?? "autenticación interrumpida";
                    CloseSocket();
                    if (IsCurrent(generation))
                    {
                        NotifyConnection(false, "No se pudo autenticar el chat en vivo: " + error);
                        yield return new WaitForSecondsRealtime(retryDelay);
                        retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    }
                    continue;
                }

                retryDelay = 1.5f;
                NotifyConnection(true, "");
                var buffer = new byte[8192];
                using (var message = new MemoryStream())
                {
                var lastPingAt = Time.realtimeSinceStartup;
                var disconnected = false;
                while (IsCurrent(generation) && socket.State == WebSocketState.Open && !disconnected)
                {
                    var receiveTask = socket.ReceiveAsync(new ArraySegment<byte>(buffer), cancellation.Token);
                    while (!receiveTask.IsCompleted && IsCurrent(generation))
                    {
                        if (Time.realtimeSinceStartup - lastPingAt >= 20f)
                        {
                            var pingTask = SendText(socket, "{\"type\":\"PING\"}", cancellation.Token);
                            while (!pingTask.IsCompleted && IsCurrent(generation)) yield return null;
                            if (pingTask.IsFaulted || pingTask.IsCanceled) { disconnected = true; break; }
                            lastPingAt = Time.realtimeSinceStartup;
                        }
                        yield return null;
                    }
                    if (!IsCurrent(generation) || disconnected) break;
                    if (receiveTask.IsFaulted || receiveTask.IsCanceled) { disconnected = true; break; }

                    var received = receiveTask.Result;
                    if (received.MessageType == WebSocketMessageType.Close) { disconnected = true; break; }
                    if (received.MessageType != WebSocketMessageType.Text) { disconnected = true; break; }
                    if (message.Length + received.Count > MaxMessageBytes) { disconnected = true; break; }
                    message.Write(buffer, 0, received.Count);
                    if (!received.EndOfMessage) continue;

                    HandleGatewayMessage(Encoding.UTF8.GetString(message.GetBuffer(), 0, (int)message.Length));
                    message.SetLength(0);
                    lastPingAt = Time.realtimeSinceStartup;
                }
                }

                SaveCursor();
                CloseSocket();
                if (!IsCurrent(generation)) yield break;
                NotifyConnection(false, "Chat reconectando; podés seguir leyendo y enviando mensajes.");
                yield return new WaitForSecondsRealtime(retryDelay + UnityEngine.Random.Range(0f, 0.4f));
                retryDelay = Mathf.Min(30f, retryDelay * 2f);
            }
        }

        private static async Task SendText(ClientWebSocket socket, string text, CancellationToken cancellationToken)
        {
            var bytes = Encoding.UTF8.GetBytes(text ?? "{}");
            await socket.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, cancellationToken).ConfigureAwait(false);
        }

        private void CloseSocket()
        {
            var socket = _socket;
            var cancellation = _socketCancellation;
            _socket = null;
            _socketCancellation = null;
            if (cancellation != null)
            {
                try { cancellation.Cancel(); } catch { }
            }
            if (socket != null)
            {
                try { socket.Abort(); } catch { }
                socket.Dispose();
            }
            cancellation?.Dispose();
        }
#endif

#if UNITY_WEBGL && !UNITY_EDITOR
        private IEnumerator ConnectionLoop(int generation)
        {
            var retryDelay = 1.5f;
            while (IsCurrent(generation))
            {
                ApiResponse ticketResponse = null;
                var ticketFinished = false;
                _api.PostJson("/auth/realtime/ticket", JsonUtility.ToJson(new RealtimeTicketRequestDto
                {
                    worldId = _worldId,
                    cityId = _cityId,
                }), response =>
                {
                    ticketResponse = response;
                    ticketFinished = true;
                });

                while (!ticketFinished && IsCurrent(generation)) yield return null;
                if (!IsCurrent(generation)) yield break;
                if (ticketResponse == null || !ticketResponse.IsSuccess)
                {
                    NotifyConnection(false, ticketResponse?.Error ?? "No se pudo renovar el acceso en vivo.");
                    yield return new WaitForSecondsRealtime(retryDelay);
                    retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    continue;
                }

                RealtimeTicketResponseDto ticket = null;
                try { ticket = JsonUtility.FromJson<RealtimeTicketResponseDto>(ticketResponse.Body); }
                catch (Exception exception)
                {
                    NotifyConnection(false, "No se pudo leer el ticket del chat: " + exception.Message);
                }
                if (ticket == null || string.IsNullOrWhiteSpace(ticket.ticket))
                {
                    NotifyConnection(false, "No se pudo conectar al chat. Volvé a intentarlo.");
                    yield return new WaitForSecondsRealtime(retryDelay);
                    retryDelay = Mathf.Min(30f, retryDelay * 2f);
                    continue;
                }

                var authJson = JsonUtility.ToJson(new RealtimeAuthRequestDto
                {
                    type = "AUTH",
                    ticket = ticket.ticket,
                    lastEventId = _lastEventId,
                });
                _webGlSocketGeneration = generation;
                _webGlSocketOpen = false;
                _webGlSocketClosed = false;
                try { EtheriaRealtimeConnect(BuildGatewayUri(_api.ResolvedBaseUrl, _api.WebRealtimeGatewayUrl).ToString(), gameObject.name, authJson); }
                catch (Exception exception)
                {
                    _webGlSocketClosed = true;
                    NotifyConnection(false, "No se pudo iniciar el chat del navegador: " + exception.Message);
                }

                var startedAt = Time.realtimeSinceStartup;
                var lastPingAt = startedAt;
                while (IsCurrent(generation) && !_webGlSocketClosed)
                {
                    if (_webGlSocketOpen) retryDelay = 1.5f;
                    if (!_webGlSocketOpen && Time.realtimeSinceStartup - startedAt >= 15f)
                    {
                        NotifyConnection(false, "El navegador tardó demasiado en conectar el chat.");
                        CloseWebGlSocket();
                        break;
                    }
                    if (_webGlSocketOpen && Time.realtimeSinceStartup - lastPingAt >= 20f)
                    {
                        if (EtheriaRealtimeSend("{\"type\":\"PING\"}") == 0)
                        {
                            CloseWebGlSocket();
                            break;
                        }
                        lastPingAt = Time.realtimeSinceStartup;
                    }
                    yield return null;
                }

                SaveCursor();
                CloseWebGlSocket();
                if (!IsCurrent(generation)) yield break;
                NotifyConnection(false, "Chat reconectando; podés seguir leyendo y enviando mensajes.");
                yield return new WaitForSecondsRealtime(retryDelay + UnityEngine.Random.Range(0f, 0.4f));
                retryDelay = Mathf.Min(30f, retryDelay * 2f);
            }
        }

        // Unity WebGL's .NET networking API cannot own browser WebSockets. These callbacks are
        // invoked by the small .jslib transport and feed the same gateway/event pipeline as native.
        [UnityEngine.Scripting.Preserve]
        public void OnRealtimeSocketOpened(string _)
        {
            if (!IsCurrent(_webGlSocketGeneration)) return;
            _webGlSocketOpen = true;
        }

        [UnityEngine.Scripting.Preserve]
        public void OnRealtimeSocketMessage(string message)
        {
            if (!IsCurrent(_webGlSocketGeneration) || !_webGlSocketOpen) return;
            HandleGatewayMessage(message);
        }

        [UnityEngine.Scripting.Preserve]
        public void OnRealtimeSocketClosed(string _)
        {
            if (!IsCurrent(_webGlSocketGeneration)) return;
            _webGlSocketOpen = false;
            _webGlSocketClosed = true;
        }

        [UnityEngine.Scripting.Preserve]
        public void OnRealtimeSocketError(string detail)
        {
            if (!IsCurrent(_webGlSocketGeneration)) return;
            _webGlSocketOpen = false;
            _webGlSocketClosed = true;
            NotifyConnection(false, string.IsNullOrWhiteSpace(detail) ? "Falló la conexión en vivo del navegador." : detail);
        }

        private void CloseWebGlSocket()
        {
            _webGlSocketOpen = false;
            _webGlSocketClosed = true;
            try { EtheriaRealtimeClose(); } catch { }
        }
#endif

        private static Uri BuildGatewayUri(string apiBaseUrl, string webGatewayUrl = "")
        {
#if !UNITY_WEBGL || UNITY_EDITOR
            if (Uri.TryCreate(Environment.GetEnvironmentVariable("ETHERIA_REALTIME_URL"), UriKind.Absolute, out var overrideUri) &&
                (overrideUri.Scheme == "ws" || overrideUri.Scheme == "wss")) return overrideUri;
#else
            if (Uri.TryCreate(webGatewayUrl, UriKind.Absolute, out var webOverrideUri) &&
                (webOverrideUri.Scheme == "ws" || webOverrideUri.Scheme == "wss")) return webOverrideUri;
#endif
            if (!Uri.TryCreate(apiBaseUrl, UriKind.Absolute, out var apiUri) ||
                (apiUri.Scheme != Uri.UriSchemeHttp && apiUri.Scheme != Uri.UriSchemeHttps))
                throw new InvalidOperationException("La URL base de la API no permite abrir el WebSocket.");

            var path = apiUri.AbsolutePath.TrimEnd('/');
            if (path.EndsWith("/api", StringComparison.OrdinalIgnoreCase)) path = path.Substring(0, path.Length - 4);
            var builder = new UriBuilder(apiUri)
            {
                Scheme = apiUri.Scheme == Uri.UriSchemeHttps ? "wss" : "ws",
                Path = path + "/realtime",
                Query = "",
                Fragment = "",
            };
            return builder.Uri;
        }

        private void HandleGatewayMessage(string json)
        {
            RealtimeGatewayMessageDto message;
            try { message = JsonUtility.FromJson<RealtimeGatewayMessageDto>(json); }
            catch (Exception exception)
            {
                Debug.LogWarning("No se pudo leer un evento del gateway: " + exception.Message);
                return;
            }
            if (message == null || string.IsNullOrEmpty(message.type)) return;

            if (message.type == "EVENT")
            {
                if (string.IsNullOrEmpty(message.eventId)) return;
                if (!_recentEventIds.Add(message.eventId)) return;
                _recentEventOrder.Enqueue(message.eventId);
                while (_recentEventOrder.Count > 256) _recentEventIds.Remove(_recentEventOrder.Dequeue());
                _lastEventId = message.eventId;
                _messageReceived?.Invoke(message);
            }
            else if (message.type == "REPLAY_COMPLETE")
            {
                if (!string.IsNullOrEmpty(message.latestEventId)) _lastEventId = message.latestEventId;
                SaveCursor();
            }
            else if (message.type == "SNAPSHOT_REQUIRED")
            {
                if (!string.IsNullOrEmpty(message.latestEventId)) _lastEventId = message.latestEventId;
                SaveCursor();
                _messageReceived?.Invoke(message);
            }
            else if (message.type == "AUTH_OK")
            {
                NotifyConnection(true, "");
            }
            else if (message.type == "PROTOCOL_ERROR")
            {
                NotifyConnection(false, "El gateway pidió sincronizar el chat de nuevo.");
            }
        }

        private void SaveCursor()
        {
            if (string.IsNullOrEmpty(_cursorPreferenceKey) || string.IsNullOrEmpty(_lastEventId)) return;
            PlayerPrefs.SetString(_cursorPreferenceKey, _lastEventId);
            PlayerPrefs.Save();
        }

        private void NotifyConnection(bool connected, string detail)
        {
            _connectionStateChanged?.Invoke(connected, detail ?? "");
        }
    }
}
