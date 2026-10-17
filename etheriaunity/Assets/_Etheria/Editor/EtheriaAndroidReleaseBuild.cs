using System;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.Build.Reporting;
using UnityEngine;

namespace Etheria.Editor
{
    /// <summary>
    /// Release-only Android build entry point. Signing credentials are read from the
    /// current process environment and restored in memory after the build, never saved
    /// into ProjectSettings or the repository.
    /// </summary>
    public static class EtheriaAndroidReleaseBuild
    {
        public static void Build()
        {
            var outputPath = RequiredEnvironment("ETHERIA_ANDROID_OUTPUT");
            var keystorePath = RequiredEnvironment("ETHERIA_ANDROID_KEYSTORE");
            var keystorePassword = RequiredEnvironment("ETHERIA_ANDROID_KEYSTORE_PASSWORD");
            var keyAlias = RequiredEnvironment("ETHERIA_ANDROID_KEY_ALIAS");
            var keyPassword = RequiredEnvironment("ETHERIA_ANDROID_KEY_PASSWORD");

            keystorePath = Path.GetFullPath(keystorePath);
            outputPath = Path.GetFullPath(outputPath);
            if (!File.Exists(keystorePath))
                throw new InvalidOperationException("Etheria release keystore was not found at the configured local path.");
            if (!outputPath.EndsWith(".apk", StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("ETHERIA_ANDROID_OUTPUT must be a .apk file path.");

            var scenes = EditorBuildSettings.scenes
                .Where(scene => scene.enabled)
                .Select(scene => scene.path)
                .ToArray();
            if (scenes.Length == 0)
                throw new InvalidOperationException("No enabled scenes are configured in Build Settings.");

            var previousUseCustomKeystore = PlayerSettings.Android.useCustomKeystore;
            var previousKeystoreName = PlayerSettings.Android.keystoreName;
            var previousKeystorePassword = PlayerSettings.Android.keystorePass;
            var previousAliasName = PlayerSettings.Android.keyaliasName;
            var previousAliasPassword = PlayerSettings.Android.keyaliasPass;
            var previousArchitectures = PlayerSettings.Android.targetArchitectures;
            var previousDevelopment = EditorUserBuildSettings.development;
            var previousAppBundle = EditorUserBuildSettings.buildAppBundle;

            try
            {
                PlayerSettings.Android.useCustomKeystore = true;
                PlayerSettings.Android.keystoreName = keystorePath;
                PlayerSettings.Android.keystorePass = keystorePassword;
                PlayerSettings.Android.keyaliasName = keyAlias;
                PlayerSettings.Android.keyaliasPass = keyPassword;
                PlayerSettings.Android.targetArchitectures = AndroidArchitecture.ARM64 | AndroidArchitecture.ARMv7;
                EditorUserBuildSettings.development = false;
                EditorUserBuildSettings.buildAppBundle = false;

                Directory.CreateDirectory(Path.GetDirectoryName(outputPath)!);
                var report = BuildPipeline.BuildPlayer(new BuildPlayerOptions
                {
                    scenes = scenes,
                    locationPathName = outputPath,
                    target = BuildTarget.Android,
                    options = BuildOptions.None,
                });

                if (report.summary.result != BuildResult.Succeeded)
                    throw new InvalidOperationException($"Android Release build ended with {report.summary.result}; see the Unity build log.");

                Debug.Log($"Etheria Android Release APK created: {outputPath} ({report.summary.totalSize} bytes)");
            }
            finally
            {
                PlayerSettings.Android.useCustomKeystore = previousUseCustomKeystore;
                PlayerSettings.Android.keystoreName = previousKeystoreName;
                PlayerSettings.Android.keystorePass = previousKeystorePassword;
                PlayerSettings.Android.keyaliasName = previousAliasName;
                PlayerSettings.Android.keyaliasPass = previousAliasPassword;
                PlayerSettings.Android.targetArchitectures = previousArchitectures;
                EditorUserBuildSettings.development = previousDevelopment;
                EditorUserBuildSettings.buildAppBundle = previousAppBundle;
            }
        }

        private static string RequiredEnvironment(string variableName)
        {
            var value = Environment.GetEnvironmentVariable(variableName);
            if (!string.IsNullOrWhiteSpace(value))
                return value.Trim();
            throw new InvalidOperationException($"Required build environment variable is not set: {variableName}");
        }
    }
}
