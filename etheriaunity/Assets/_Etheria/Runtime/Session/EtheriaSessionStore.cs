using System;
using System.Runtime.InteropServices;
using System.Text;
using UnityEngine;

namespace Etheria.Runtime.Session
{
    /// <summary>
    /// Persists only the server-issued session cookie using the platform's protected storage.
    /// WebGL uses the browser's same-origin cookie jar and does not call this store.
    /// On platforms without a secure adapter, the cookie remains memory-only.
    /// </summary>
    public static class EtheriaSessionStore
    {
        private const string LegacyPlaintextCookieKey = "etheria.session.cookie.v1";
        private const string ProtectedCookieKey = "etheria.session.cookie.secure.v2";
        private const string WindowsPayloadPrefix = "dpapi:v1:";
        private const int CryptProtectUiForbidden = 0x1;

#if UNITY_EDITOR_WIN || UNITY_STANDALONE_WIN
        [StructLayout(LayoutKind.Sequential)]
        private struct DataBlob
        {
            public int Size;
            public IntPtr Data;
        }

        [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CryptProtectData(
            ref DataBlob input,
            string description,
            IntPtr optionalEntropy,
            IntPtr reserved,
            IntPtr prompt,
            int flags,
            out DataBlob output);

        [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CryptUnprotectData(
            ref DataBlob input,
            out IntPtr description,
            IntPtr optionalEntropy,
            IntPtr reserved,
            IntPtr prompt,
            int flags,
            out DataBlob output);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr LocalFree(IntPtr memory);
#endif

        public static string LoadCookie()
        {
            if (TryLoadProtectedCookie(out var cookie))
                return cookie;

            // One-time migration from the old plaintext PlayerPrefs entry. Read it into memory,
            // attempt to move it to OS-protected storage, then always erase the plaintext copy.
            var legacyCookie = PlayerPrefs.GetString(LegacyPlaintextCookieKey, "");
            if (string.IsNullOrWhiteSpace(legacyCookie))
                return "";

            SaveProtectedCookie(legacyCookie);
            PlayerPrefs.DeleteKey(LegacyPlaintextCookieKey);
            PlayerPrefs.Save();
            return legacyCookie;
        }

        public static void SaveCookie(string cookie)
        {
            if (string.IsNullOrWhiteSpace(cookie))
            {
                Clear();
                return;
            }

            SaveProtectedCookie(cookie);
            PlayerPrefs.DeleteKey(LegacyPlaintextCookieKey);
            PlayerPrefs.Save();
        }

        public static void Clear()
        {
            PlayerPrefs.DeleteKey(LegacyPlaintextCookieKey);
            PlayerPrefs.DeleteKey(ProtectedCookieKey);
            PlayerPrefs.Save();

#if UNITY_ANDROID && !UNITY_EDITOR
            try
            {
                using (var unityPlayer = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                using (var activity = unityPlayer.GetStatic<AndroidJavaObject>("currentActivity"))
                using (var secureStore = new AndroidJavaClass("com.etheria.session.EtheriaSecureSessionStore"))
                    secureStore.CallStatic("clear", activity);
            }
            catch (Exception exception)
            {
                Debug.LogWarning("No se pudo limpiar la cookie del Android Keystore: " + exception.Message);
            }
#endif
        }

        private static bool TryLoadProtectedCookie(out string cookie)
        {
            cookie = "";

#if UNITY_ANDROID && !UNITY_EDITOR
            try
            {
                using (var unityPlayer = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                using (var activity = unityPlayer.GetStatic<AndroidJavaObject>("currentActivity"))
                using (var secureStore = new AndroidJavaClass("com.etheria.session.EtheriaSecureSessionStore"))
                    cookie = secureStore.CallStatic<string>("load", activity) ?? "";
                return !string.IsNullOrWhiteSpace(cookie);
            }
            catch (Exception exception)
            {
                Debug.LogWarning("No se pudo leer la cookie del Android Keystore; la sesión será temporal: " + exception.Message);
                return false;
            }
#elif UNITY_EDITOR_WIN || UNITY_STANDALONE_WIN
            var protectedValue = PlayerPrefs.GetString(ProtectedCookieKey, "");
            if (string.IsNullOrWhiteSpace(protectedValue))
                return false;

            if (protectedValue.StartsWith(WindowsPayloadPrefix, StringComparison.Ordinal) &&
                TryUnprotectWindows(protectedValue.Substring(WindowsPayloadPrefix.Length), out cookie))
                return true;

            Debug.LogWarning("La cookie protegida de Windows no se pudo descifrar; se eliminará y se solicitará una nueva sesión.");
            PlayerPrefs.DeleteKey(ProtectedCookieKey);
            PlayerPrefs.Save();
            return false;
#else
            return false;
#endif
        }

        private static void SaveProtectedCookie(string cookie)
        {
            var saved = false;

#if UNITY_ANDROID && !UNITY_EDITOR
            try
            {
                using (var unityPlayer = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
                using (var activity = unityPlayer.GetStatic<AndroidJavaObject>("currentActivity"))
                using (var secureStore = new AndroidJavaClass("com.etheria.session.EtheriaSecureSessionStore"))
                    saved = secureStore.CallStatic<bool>("save", activity, cookie);
            }
            catch (Exception exception)
            {
                Debug.LogWarning("No se pudo proteger la cookie con Android Keystore; la sesión será temporal: " + exception.Message);
            }
#elif UNITY_EDITOR_WIN || UNITY_STANDALONE_WIN
            if (TryProtectWindows(cookie, out var protectedValue))
            {
                PlayerPrefs.SetString(ProtectedCookieKey, WindowsPayloadPrefix + protectedValue);
                saved = true;
            }
#endif

            if (!saved)
            {
                // Never silently fall back to writing an authentication cookie in plaintext.
                PlayerPrefs.DeleteKey(ProtectedCookieKey);
                Debug.Log("Etheria: esta plataforma no tiene almacenamiento seguro configurado; la sesión actual seguirá activa solo en memoria.");
            }
            PlayerPrefs.Save();
        }

#if UNITY_EDITOR_WIN || UNITY_STANDALONE_WIN
        private static bool TryProtectWindows(string value, out string protectedValue)
        {
            protectedValue = "";
            var inputBytes = Encoding.UTF8.GetBytes(value);
            var input = default(DataBlob);
            var output = default(DataBlob);

            try
            {
                input.Data = Marshal.AllocHGlobal(inputBytes.Length);
                input.Size = inputBytes.Length;
                Marshal.Copy(inputBytes, 0, input.Data, inputBytes.Length);

                if (!CryptProtectData(ref input, "Etheria session cookie", IntPtr.Zero, IntPtr.Zero, IntPtr.Zero,
                        CryptProtectUiForbidden, out output))
                    return false;

                var encryptedBytes = new byte[output.Size];
                Marshal.Copy(output.Data, encryptedBytes, 0, output.Size);
                protectedValue = Convert.ToBase64String(encryptedBytes);
                return true;
            }
            catch (Exception exception)
            {
                Debug.LogWarning("DPAPI no está disponible para proteger la sesión: " + exception.Message);
                return false;
            }
            finally
            {
                if (input.Data != IntPtr.Zero) Marshal.FreeHGlobal(input.Data);
                if (output.Data != IntPtr.Zero) LocalFree(output.Data);
            }
        }

        private static bool TryUnprotectWindows(string protectedValue, out string value)
        {
            value = "";
            byte[] inputBytes;
            try
            {
                inputBytes = Convert.FromBase64String(protectedValue);
            }
            catch (FormatException)
            {
                return false;
            }

            var input = default(DataBlob);
            var output = default(DataBlob);
            var description = IntPtr.Zero;

            try
            {
                input.Data = Marshal.AllocHGlobal(inputBytes.Length);
                input.Size = inputBytes.Length;
                Marshal.Copy(inputBytes, 0, input.Data, inputBytes.Length);

                if (!CryptUnprotectData(ref input, out description, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero,
                        CryptProtectUiForbidden, out output))
                    return false;

                var clearBytes = new byte[output.Size];
                Marshal.Copy(output.Data, clearBytes, 0, output.Size);
                value = Encoding.UTF8.GetString(clearBytes);
                return !string.IsNullOrWhiteSpace(value);
            }
            catch (Exception exception)
            {
                Debug.LogWarning("No se pudo descifrar la sesión de Windows: " + exception.Message);
                return false;
            }
            finally
            {
                if (input.Data != IntPtr.Zero) Marshal.FreeHGlobal(input.Data);
                if (output.Data != IntPtr.Zero) LocalFree(output.Data);
                if (description != IntPtr.Zero) LocalFree(description);
            }
        }
#endif
    }
}
