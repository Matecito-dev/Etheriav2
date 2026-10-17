using System.Collections.Generic;
using System.Text;
using UnityEditor;
using UnityEditor.TestTools.TestRunner.Api;
using UnityEngine;

namespace Etheria.EditorTools
{
    /// <summary>Forces glTFast to reimport the map marker assets and checks the runtime prefabs and loops.</summary>
    internal static class WorldMapEntityAssetValidation
    {
        private const string KnightPath = "Assets/_Etheria/Art/Resources/WorldMapEntities/KayKitAdventurers/Knight.glb";
        private const string BarbarianPath = "Assets/_Etheria/Art/Resources/WorldMapEntities/KayKitAdventurers/Barbarian.glb";
        private const string TentPath = "Assets/_Etheria/Art/Resources/WorldMapEntities/KayKitMedievalHex/tent.gltf";

        [MenuItem("Etheria/World Map/Reimport and run 3D marker tests %#&F11", priority = 30)]
        private static void ReimportAndRunTests()
        {
            var paths = new[] { KnightPath, BarbarianPath, TentPath };
            foreach (var path in paths)
                AssetDatabase.ImportAsset(path, ImportAssetOptions.ForceUpdate | ImportAssetOptions.ForceSynchronousImport);

            var results = new List<string>();
            var errors = 0;
            errors += ValidateCharacter(KnightPath, "Walking_A", results);
            errors += ValidateCharacter(BarbarianPath, "Idle", results);
            errors += ValidateModel(TentPath, "Barbarian camp tent", results);

            var report = new StringBuilder();
            report.AppendLine(errors == 0 ? "All World Map marker assets are ready." : errors + " World Map marker asset check(s) failed.");
            foreach (var result in results) report.AppendLine("• " + result);
            if (errors > 0)
            {
                Debug.LogError("[Etheria] " + report);
                EditorUtility.DisplayDialog("Etheria · World Map assets", report.ToString(), "OK");
                return;
            }

            Debug.Log("[Etheria] " + report + " Running the focused EditMode import tests.");
            ExecuteTestGroup("^Etheria\\.Tests\\.WorldMap\\.WorldMapEntityAssetsTests$", "World Map marker import tests");
        }

        [MenuItem("Etheria/World Map/Run all World Map EditMode tests %#&F10", priority = 31)]
        private static void RunAllWorldMapTests()
        {
            ExecuteTestGroup("^Etheria\\.Tests\\.WorldMap\\.", "World Map EditMode tests");
        }

        private static void ExecuteTestGroup(string groupPattern, string displayName)
        {
            var runner = ScriptableObject.CreateInstance<TestRunnerApi>();
            var callbacks = new MarkerAssetTestCallbacks(runner, displayName);
            runner.RegisterCallbacks(callbacks);
            runner.Execute(new ExecutionSettings(new Filter
            {
                testMode = TestMode.EditMode,
                assemblyNames = new[] { "Etheria.Tests" },
                groupNames = new[] { groupPattern }
            }));
        }

        private static int ValidateCharacter(string path, string clipName, List<string> results)
        {
            var model = AssetDatabase.LoadAssetAtPath<GameObject>(path);
            if (model == null)
            {
                results.Add("ERROR — No imported GameObject at " + path);
                return 1;
            }

            var animation = model.GetComponentInChildren<Animation>(true);
            if (animation == null)
            {
                results.Add("ERROR — " + model.name + " has no Legacy Animation component. Confirm its glTFast Animation setting is Legacy.");
                return 1;
            }

            var clip = animation.GetClip(clipName);
            if (clip == null)
            {
                results.Add("ERROR — " + model.name + " is missing the " + clipName + " clip.");
                return 1;
            }
            if (!clip.legacy || clip.length <= 0f)
            {
                results.Add("ERROR — " + model.name + " has an unusable " + clipName + " clip (Legacy=" + clip.legacy + ", duration=" + clip.length + ").");
                return 1;
            }

            results.Add("OK — " + model.name + " exposes the " + clipName + " loop.");
            return 0;
        }

        private static int ValidateModel(string path, string label, List<string> results)
        {
            var model = AssetDatabase.LoadAssetAtPath<GameObject>(path);
            if (model == null)
            {
                results.Add("ERROR — No imported GameObject for " + label + " at " + path);
                return 1;
            }

            results.Add("OK — " + label + " imported as " + model.name + ".");
            return 0;
        }

        private sealed class MarkerAssetTestCallbacks : ICallbacks
        {
            private readonly TestRunnerApi _runner;
            private readonly string _displayName;

            public MarkerAssetTestCallbacks(TestRunnerApi runner, string displayName)
            {
                _runner = runner;
                _displayName = displayName;
            }

            public void RunStarted(ITestAdaptor testsToRun)
            {
                Debug.Log("[Etheria] Started " + _displayName + ".");
            }

            public void TestStarted(ITestAdaptor test) { }

            public void TestFinished(ITestResultAdaptor result)
            {
                if (result.TestStatus.ToString() == "Failed" && result.FailCount > 0)
                    Debug.LogError("[Etheria] Test failed: " + result.FullName + " — " + result.Message);
            }

            public void RunFinished(ITestResultAdaptor result)
            {
                var summary = result.PassCount + " passed, " + result.FailCount + " failed, " + result.SkipCount + " skipped.";
                if (result.FailCount == 0)
                    Debug.Log("[Etheria] " + _displayName + " passed: " + summary);
                else
                    Debug.LogError("[Etheria] " + _displayName + " failed: " + summary);
                EditorUtility.DisplayDialog("Etheria · World Map tests", _displayName + ": " + summary, "OK");
                if (_runner != null) ScriptableObject.DestroyImmediate(_runner);
            }
        }
    }
}
