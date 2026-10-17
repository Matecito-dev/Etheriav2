using System;
using System.Collections;
using System.Collections.Generic;
using System.Text;
using Etheria.Runtime.Session;
using UnityEngine;
using UnityEngine.Networking;

namespace Etheria.Runtime.Networking
{
    public sealed class ApiResponse
    {
        public long StatusCode;
        public string Body;
        public string Error;
        public byte[] Bytes;
        public bool IsSuccess => StatusCode >= 200 && StatusCode < 300 && string.IsNullOrEmpty(Error);
    }

    public static class EtheriaApiDefaults
    {
        public const string ProductionApiBaseUrl = "https://api.conquestofetheria.com";
        public const string ProductionRealtimeGatewayUrl = "wss://api.conquestofetheria.com/realtime";
    }

    /// <summary>
    /// Small cookie-authenticated API transport. It deliberately does not invent a token/bearer
    /// auth layer: the Hono API's HTTP-only etheria_session cookie remains authoritative.
    /// </summary>
    public sealed class EtheriaApiClient : MonoBehaviour
    {
        private const string SessionCookieName = "etheria_session";
        private const int RequestTimeoutSeconds = 25;

        [Header("API origins (set for the target deployment in the Inspector)")]
        [SerializeField] private string editorApiBaseUrl = "http://127.0.0.1:4000";
        [SerializeField] private string androidApiBaseUrl = EtheriaApiDefaults.ProductionApiBaseUrl;
        [SerializeField] private string standaloneApiBaseUrl = EtheriaApiDefaults.ProductionApiBaseUrl;
        [SerializeField] private bool webUsesSameOriginApiProxy = true;
        [SerializeField] private string webRealtimeGatewayUrl = EtheriaApiDefaults.ProductionRealtimeGatewayUrl;

        private string _nativeSessionCookie = "";

        private void Awake()
        {
#if !UNITY_WEBGL || UNITY_EDITOR
            _nativeSessionCookie = EtheriaSessionStore.LoadCookie();
#endif
        }

        public bool HasSessionCookie => !string.IsNullOrWhiteSpace(_nativeSessionCookie);
        public string ResolvedBaseUrl => ResolveBaseUrl();
        public string WebRealtimeGatewayUrl => webRealtimeGatewayUrl.Trim();

        public void Get(string path, Action<ApiResponse> completed)
        {
            StartCoroutine(Send("GET", path, null, completed, false));
        }

        public void GetBytes(string path, Action<ApiResponse> completed)
        {
            StartCoroutine(Send("GET", path, null, completed, true));
        }

        public void PostJson(string path, string jsonBody, Action<ApiResponse> completed)
        {
            StartCoroutine(Send("POST", path, jsonBody ?? "{}", completed, false));
        }

        public void PutJson(string path, string jsonBody, Action<ApiResponse> completed)
        {
            StartCoroutine(Send("PUT", path, jsonBody ?? "{}", completed, false));
        }

        public void PatchJson(string path, string jsonBody, Action<ApiResponse> completed)
        {
            StartCoroutine(Send("PATCH", path, jsonBody ?? "{}", completed, false));
        }

        public void Delete(string path, Action<ApiResponse> completed)
        {
            StartCoroutine(Send("DELETE", path, null, completed, false));
        }

        public void Logout(Action<ApiResponse> completed)
        {
            PostJson("/auth/logout", "{}", response =>
            {
                _nativeSessionCookie = "";
                completed?.Invoke(response);
            });
        }

        public void ClearLocalSession()
        {
            _nativeSessionCookie = "";
            EtheriaSessionStore.Clear();
        }

        private IEnumerator Send(string method, string path, string jsonBody, Action<ApiResponse> completed, bool binaryResponse)
        {
            if (!TryBuildUrl(path, out var url, out var urlError))
            {
                completed?.Invoke(new ApiResponse { Error = urlError, Body = "", StatusCode = 0 });
                yield break;
            }

            var safeRead = string.Equals(method, "GET", StringComparison.OrdinalIgnoreCase);
            var maxAttempts = safeRead ? 2 : 1;
            ApiResponse finalResponse = null;

            for (var attempt = 0; attempt < maxAttempts; attempt++)
            {
                using (var request = new UnityWebRequest(url, method))
                {
                    request.downloadHandler = new DownloadHandlerBuffer();
                    request.timeout = RequestTimeoutSeconds;
                    request.SetRequestHeader("Accept", binaryResponse
                        ? "application/vnd.etheria.world-terrain-chunk, application/octet-stream, application/json"
                        : "application/json");

                    if (!string.IsNullOrEmpty(jsonBody))
                    {
                        request.uploadHandler = new UploadHandlerRaw(Encoding.UTF8.GetBytes(jsonBody));
                        request.SetRequestHeader("Content-Type", "application/json; charset=utf-8");
                    }

                    AttachNativeCookie(request);
                    yield return request.SendWebRequest();

                    CaptureNativeCookie(request);
                    finalResponse = new ApiResponse
                    {
                        StatusCode = request.responseCode,
                        Body = request.downloadHandler != null && (!binaryResponse || request.responseCode < 200 || request.responseCode >= 300)
                            ? request.downloadHandler.text : "",
                        Bytes = request.downloadHandler != null ? request.downloadHandler.data : Array.Empty<byte>(),
                        Error = request.result == UnityWebRequest.Result.Success ? "" : request.error
                    };

                    if (request.responseCode == 401 &&
                        !path.StartsWith("/auth/login", StringComparison.Ordinal) &&
                        !path.StartsWith("/auth/register", StringComparison.Ordinal))
                        ClearLocalSession();

                    if (safeRead && attempt + 1 < maxAttempts && ShouldRetryRead(request))
                    {
                        yield return new WaitForSecondsRealtime(GetRetryDelay(request, attempt));
                        continue;
                    }
                }
                break;
            }

            completed?.Invoke(finalResponse ?? new ApiResponse { Error = "No se recibió respuesta de la API.", Body = "" });
        }

        private string ResolveBaseUrl()
        {
#if !UNITY_WEBGL || UNITY_EDITOR
            var environmentOverride = Environment.GetEnvironmentVariable("ETHERIA_API_URL");
            if (!string.IsNullOrWhiteSpace(environmentOverride))
                return environmentOverride.Trim().TrimEnd('/');
#endif

#if UNITY_WEBGL && !UNITY_EDITOR
            if (webUsesSameOriginApiProxy)
            {
                var appUri = new Uri(Application.absoluteURL);
                return appUri.GetLeftPart(UriPartial.Authority) + "/api";
            }
            return standaloneApiBaseUrl.Trim().TrimEnd('/');
#elif UNITY_ANDROID && !UNITY_EDITOR
            return androidApiBaseUrl.Trim().TrimEnd('/');
#elif UNITY_EDITOR
            return editorApiBaseUrl.Trim().TrimEnd('/');
#else
            return standaloneApiBaseUrl.Trim().TrimEnd('/');
#endif
        }

        private bool TryBuildUrl(string path, out string url, out string error)
        {
            var baseUrl = ResolveBaseUrl();
            if (string.IsNullOrWhiteSpace(baseUrl))
            {
                url = "";
                error = "Falta configurar la URL HTTPS de la API para esta plataforma.";
                return false;
            }

            if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var baseUri) ||
                (baseUri.Scheme != Uri.UriSchemeHttp && baseUri.Scheme != Uri.UriSchemeHttps))
            {
                url = "";
                error = "La URL de la API no es válida. Revisá EtheriaApiClient en el Inspector.";
                return false;
            }

#if UNITY_ANDROID && !UNITY_EDITOR
            if (baseUri.Scheme != Uri.UriSchemeHttps)
            {
                url = "";
                error = "Android Release requiere una API pública con HTTPS.";
                return false;
            }
#endif
            url = baseUrl.TrimEnd('/') + "/" + path.TrimStart('/');
            error = "";
            return true;
        }

        private void AttachNativeCookie(UnityWebRequest request)
        {
#if !UNITY_WEBGL || UNITY_EDITOR
            if (string.IsNullOrEmpty(_nativeSessionCookie)) return;
            try { request.SetRequestHeader("Cookie", _nativeSessionCookie); }
            catch (Exception exception) { Debug.LogWarning("No se pudo adjuntar la cookie de sesión: " + exception.Message); }
#endif
        }

        private void CaptureNativeCookie(UnityWebRequest request)
        {
#if !UNITY_WEBGL || UNITY_EDITOR
            var headers = request.GetResponseHeaders();
            if (headers == null) return;

            foreach (var header in headers)
            {
                if (!string.Equals(header.Key, "Set-Cookie", StringComparison.OrdinalIgnoreCase)) continue;
                var cookiePair = header.Value.Split(';')[0].Trim();
                if (cookiePair.StartsWith(SessionCookieName + "=", StringComparison.Ordinal))
                {
                    _nativeSessionCookie = cookiePair;
                    EtheriaSessionStore.SaveCookie(cookiePair);
                    break;
                }
            }
#endif
        }

        private static bool ShouldRetryRead(UnityWebRequest request)
        {
            if (request.result == UnityWebRequest.Result.ConnectionError || request.result == UnityWebRequest.Result.DataProcessingError)
                return true;
            if (request.responseCode == 429)
                return TryGetRetryAfter(request, out _);
            return request.responseCode == 408 || request.responseCode >= 500;
        }

        private static float GetRetryDelay(UnityWebRequest request, int attempt)
        {
            if (request.responseCode == 429 && TryGetRetryAfter(request, out var retryAfter))
                return Mathf.Clamp(retryAfter, 0.1f, 3f);
            return 0.35f * (attempt + 1);
        }

        private static bool TryGetRetryAfter(UnityWebRequest request, out float seconds)
        {
            seconds = 0f;
            var value = request.GetResponseHeader("Retry-After");
            return float.TryParse(value, System.Globalization.NumberStyles.Float,
                System.Globalization.CultureInfo.InvariantCulture, out seconds) && seconds > 0f;
        }
    }
}
