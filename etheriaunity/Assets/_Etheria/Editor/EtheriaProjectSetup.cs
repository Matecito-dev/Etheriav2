#if UNITY_EDITOR
using System.IO;
using Etheria.Runtime.Bootstrap;
using Etheria.Runtime.Networking;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.UIElements;
using UnityEngine.SceneManagement;

namespace Etheria.EditorTools
{
    public static class EtheriaProjectSetup
    {
        private const string ScenePath = "Assets/_Etheria/Scenes/EtheriaBoot.unity";
        private const string UiPath = "Assets/_Etheria/UI/Screens/AppShell.uxml";
        private const string PanelPath = "Assets/_Etheria/UI/EtheriaPanelSettings.asset";

        [MenuItem("Etheria/Setup/Create or repair canonical boot scene", priority = 1)]
        public static void CreateCanonicalBootScene()
        {
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return;

            EnsureFolder("Assets/_Etheria/UI");
            EnsureFolder("Assets/_Etheria/Scenes");

            var panel = AssetDatabase.LoadAssetAtPath<PanelSettings>(PanelPath);
            if (panel == null)
            {
                panel = ScriptableObject.CreateInstance<PanelSettings>();
                panel.scaleMode = PanelScaleMode.ScaleWithScreenSize;
                panel.referenceResolution = new Vector2Int(390, 844);
                panel.screenMatchMode = PanelScreenMatchMode.MatchWidthOrHeight;
                panel.match = 0.5f;
                AssetDatabase.CreateAsset(panel, PanelPath);
                EditorUtility.SetDirty(panel);
            }

            var tree = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>(UiPath);
            if (tree == null)
            {
                Debug.LogError("No se encontró el UXML canónico: " + UiPath);
                return;
            }

            var sceneExisted = AssetDatabase.LoadAssetAtPath<SceneAsset>(ScenePath) != null;
            var scene = sceneExisted
                ? EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single)
                : EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);

            var app = GameObject.Find("Etheria App");
            if (app == null) app = new GameObject("Etheria App");
            var api = app.GetComponent<EtheriaApiClient>() ?? app.AddComponent<EtheriaApiClient>();
            var document = app.GetComponent<UIDocument>() ?? app.AddComponent<UIDocument>();
            if (app.GetComponent<EtheriaAppController>() == null) app.AddComponent<EtheriaAppController>();

            document.panelSettings = panel;
            document.visualTreeAsset = tree;
            document.sortingOrder = 10;

            var apiSettings = new SerializedObject(api);
            SetDefaultString(apiSettings, "editorApiBaseUrl", "http://127.0.0.1:4000");
            SetDefaultString(apiSettings, "androidApiBaseUrl", EtheriaApiDefaults.ProductionApiBaseUrl);
            SetDefaultString(apiSettings, "standaloneApiBaseUrl", EtheriaApiDefaults.ProductionApiBaseUrl);
            SetDefaultString(apiSettings, "webRealtimeGatewayUrl", EtheriaApiDefaults.ProductionRealtimeGatewayUrl);
            apiSettings.ApplyModifiedPropertiesWithoutUndo();

            EditorSceneManager.MarkSceneDirty(scene);
            EditorSceneManager.SaveScene(scene, ScenePath);
            EnsureBootSceneFirst();
            AssetDatabase.SaveAssets();
            AssetDatabase.Refresh();
            Debug.Log(sceneExisted
                ? "Escena de inicio reparada sin reconstruir su composición. Se conservaron sus objetos y configuración manual."
                : "Escena de inicio creada. Editá la composición en AppShell.uxml y AppShell.uss.");
        }
        private static void SetDefaultString(SerializedObject serializedObject, string propertyName, string value)
        {
            var property = serializedObject.FindProperty(propertyName);
            if (property != null && string.IsNullOrWhiteSpace(property.stringValue))
                property.stringValue = value;
        }
        private static void EnsureBootSceneFirst()
        {
            var ordered = new System.Collections.Generic.List<EditorBuildSettingsScene>
            {
                new EditorBuildSettingsScene(ScenePath, true)
            };
            foreach (var existing in EditorBuildSettings.scenes)
            {
                if (existing == null || string.IsNullOrWhiteSpace(existing.path) || existing.path == ScenePath) continue;
                ordered.Add(existing);
            }
            EditorBuildSettings.scenes = ordered.ToArray();
        }

        private static void EnsureFolder(string path)
        {
            if (AssetDatabase.IsValidFolder(path)) return;
            var parent = Path.GetDirectoryName(path)?.Replace('\\', '/');
            var leaf = Path.GetFileName(path);
            if (!string.IsNullOrEmpty(parent) && !AssetDatabase.IsValidFolder(parent)) EnsureFolder(parent);
            if (!string.IsNullOrEmpty(parent)) AssetDatabase.CreateFolder(parent, leaf);
        }
    }

    public sealed class EtheriaStudioWindow : EditorWindow
    {
        [MenuItem("Etheria/Etheria Studio", priority = 10)]
        private static void Open()
        {
            var window = GetWindow<EtheriaStudioWindow>();
            window.titleContent = new GUIContent("Etheria Studio");
            window.minSize = new Vector2(300, 240);
        }

        private void OnGUI()
        {
            EditorGUILayout.Space(8);
            EditorGUILayout.LabelField("Etheria Studio", EditorStyles.boldLabel);
            EditorGUILayout.HelpBox("Unity es la fuente de presentación. Editá los recursos canónicos y previsualizá el HUD con fixtures que existen solo en el Editor.", MessageType.Info);

            if (GUILayout.Button("Abrir escena principal"))
            {
                if (File.Exists(EtheriaProjectSetupScenePath)) EditorSceneManager.OpenScene(EtheriaProjectSetupScenePath);
                else EditorUtility.DisplayDialog("Escena pendiente", "Primero ejecutá Etheria > Setup > Create or repair canonical boot scene.", "OK");
            }
            if (GUILayout.Button("Abrir aldea 3D canónica"))
            {
                EtheriaVillageSceneAuthoring.OpenCanonicalVillageScene();
            }
            if (GUILayout.Button("Preparar aldea: nombres, cámara y exportación"))
                EtheriaVillageSceneAuthoring.PrepareCanonicalVillage();
            if (GUILayout.Button("Previsualizar HUD · fixtures de Editor")) EtheriaHudPreviewWindow.Open();
            if (GUILayout.Button("Editar UXML del HUD / onboarding"))
                AssetDatabase.OpenAsset(AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Screens/AppShell.uxml"));
            if (GUILayout.Button("Editar tarjeta de selección de mundo"))
                AssetDatabase.OpenAsset(AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/WorldSelectionCard.uxml"));
            if (GUILayout.Button("Editar fila de ciudad"))
                AssetDatabase.OpenAsset(AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/WorldCityOption.uxml"));
            if (GUILayout.Button("Editar estilos USS"))
                AssetDatabase.OpenAsset(AssetDatabase.LoadAssetAtPath<StyleSheet>("Assets/_Etheria/UI/Styles/AppShell.uss"));
            if (GUILayout.Button("Validar referencias canónicas")) ValidateCanonicalAssets();

            EditorGUILayout.Space(8);
            EditorGUILayout.LabelField("Fixtures", EditorStyles.boldLabel);
            EditorGUILayout.HelpBox("Elegí HUD, login, registro, selección de mundo o un modal y una resolución en la previsualización. Los fixtures son locales al Editor: no llaman a la API, no se guardan en escenas y no entran en builds.", MessageType.None);
        }

        private const string EtheriaProjectSetupScenePath = "Assets/_Etheria/Scenes/EtheriaBoot.unity";

        private static void ValidateCanonicalAssets()
        {
            var problems = 0;
            if (AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Screens/AppShell.uxml") == null)
            {
                Debug.LogError("Falta AppShell.uxml.");
                problems++;
            }
            if (AssetDatabase.LoadAssetAtPath<StyleSheet>("Assets/_Etheria/UI/Styles/AppShell.uss") == null)
            {
                Debug.LogError("Falta AppShell.uss.");
                problems++;
            }
            foreach (var template in new[] { "MailMessageOption", "GameReportOption", "BattleReportOption", "MilitaryOperationOption", "MilitaryUnitOption", "MarketOfferOption", "CaravanOption", "WorldSelectionCard", "WorldCityOption" })
            {
                if (AssetDatabase.LoadAssetAtPath<VisualTreeAsset>($"Assets/_Etheria/UI/Resources/{template}.uxml") != null) continue;
                Debug.LogError("Falta la plantilla UXML " + template + ".uxml.");
                problems++;
            }
            if (problems == 0) Debug.Log("Etheria Studio: referencias UXML/USS canónicas válidas.");
        }
    }

    /// <summary>Renders the canonical AppShell with editor-only sample values; never added to a game scene.</summary>
    public sealed class EtheriaHudPreviewWindow : EditorWindow
    {
        private static readonly string[] FixtureNames =
        {
            "HUD · Aldea", "Login", "Modal · Colas", "Modal · Edificios", "Modal · Tropas", "Modal · Investigación", "Chat · social", "Modal · Correo", "Modal · Informes", "Modal · Operaciones militares", "Modal · Mercado y caravanas", "Alianza · gestión", "Progreso · misiones", "Progreso · eventos", "Progreso · ranking", "Progreso · logros", "Perfil · jugador", "Ajustes · cliente", "World Map · búsqueda", "Registro", "Selección de mundos"
        };
        private static readonly Vector2Int[] PreviewSizes =
        {
            new Vector2Int(390, 844), new Vector2Int(844, 390), new Vector2Int(1280, 720)
        };
        private static readonly string[] PreviewSizeNames =
        {
            "390 × 844 · Vertical", "844 × 390 · Horizontal", "1280 × 720 · Escritorio"
        };

        private VisualElement _stage;
        private VisualElement _canvas;
        private VisualTreeAsset _appShell;
        private int _fixtureIndex;
        private int _sizeIndex;

        public static void Open()
        {
            var window = GetWindow<EtheriaHudPreviewWindow>();
            window.titleContent = new GUIContent("Etheria · HUD Preview");
            window.minSize = new Vector2(460f, 540f);
            window.Show();
        }

        public void CreateGUI()
        {
            _appShell = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Screens/AppShell.uxml");
            rootVisualElement.Clear();
            rootVisualElement.style.flexDirection = FlexDirection.Column;
            rootVisualElement.style.backgroundColor = new Color(0.055f, 0.07f, 0.07f);

            var toolbar = new VisualElement();
            toolbar.style.flexDirection = FlexDirection.Row;
            toolbar.style.alignItems = Align.Center;
            toolbar.style.flexWrap = Wrap.Wrap;
            toolbar.style.paddingLeft = 8f;
            toolbar.style.paddingRight = 8f;
            toolbar.style.paddingTop = 7f;
            toolbar.style.paddingBottom = 7f;
            toolbar.style.backgroundColor = new Color(0.09f, 0.11f, 0.10f);
            rootVisualElement.Add(toolbar);

            var fixture = new DropdownField("Fixture", new System.Collections.Generic.List<string>(FixtureNames), _fixtureIndex);
            fixture.style.minWidth = 205f;
            fixture.style.flexGrow = 1f;
            fixture.RegisterValueChangedCallback(evt =>
            {
                _fixtureIndex = System.Array.IndexOf(FixtureNames, evt.newValue);
                RenderFixture();
            });
            toolbar.Add(fixture);

            var size = new DropdownField("Resolución", new System.Collections.Generic.List<string>(PreviewSizeNames), _sizeIndex);
            size.style.minWidth = 195f;
            size.RegisterValueChangedCallback(evt =>
            {
                _sizeIndex = System.Array.IndexOf(PreviewSizeNames, evt.newValue);
                RenderFixture();
            });
            toolbar.Add(size);

            var editButton = new Button(() => AssetDatabase.OpenAsset(_appShell)) { text = "Editar UXML" };
            toolbar.Add(editButton);
            var styleButton = new Button(() => AssetDatabase.OpenAsset(AssetDatabase.LoadAssetAtPath<StyleSheet>("Assets/_Etheria/UI/Styles/AppShell.uss"))) { text = "Editar USS" };
            toolbar.Add(styleButton);

            _stage = new VisualElement();
            _stage.style.flexGrow = 1f;
            _stage.style.overflow = Overflow.Hidden;
            _stage.style.alignItems = Align.Center;
            _stage.style.justifyContent = Justify.Center;
            _stage.style.paddingTop = 8f;
            _stage.style.paddingBottom = 8f;
            _stage.style.backgroundColor = new Color(0.025f, 0.035f, 0.035f);
            _stage.RegisterCallback<GeometryChangedEvent>(_ => FitCanvas());
            rootVisualElement.Add(_stage);

            if (_appShell == null)
            {
                var missing = new Label("No se encontró AppShell.uxml.");
                missing.style.color = new Color(1f, 0.55f, 0.4f);
                _stage.Add(missing);
                return;
            }

            RenderFixture();
        }

        private void RenderFixture()
        {
            if (_stage == null || _appShell == null) return;
            _stage.Clear();
            _canvas = new VisualElement();
            _canvas.name = "etheria-hud-fixture-canvas";
            var size = PreviewSizes[Mathf.Clamp(_sizeIndex, 0, PreviewSizes.Length - 1)];
            _canvas.style.width = size.x;
            _canvas.style.height = size.y;
            _canvas.style.flexShrink = 0f;
            _canvas.style.overflow = Overflow.Hidden;
            _stage.Add(_canvas);
            _appShell.CloneTree(_canvas);
            FitCanvas();
            ApplyFixture(_canvas, _fixtureIndex);
        }

        private void FitCanvas()
        {
            if (_stage == null || _canvas == null) return;
            var target = PreviewSizes[Mathf.Clamp(_sizeIndex, 0, PreviewSizes.Length - 1)];
            var availableWidth = Mathf.Max(1f, _stage.resolvedStyle.width - 24f);
            var availableHeight = Mathf.Max(1f, _stage.resolvedStyle.height - 24f);
            var scale = Mathf.Min(availableWidth / target.x, availableHeight / target.y);
            _canvas.style.scale = new Scale(Vector2.one * Mathf.Clamp(scale, 0.1f, 1f));
        }

        private static void ApplyFixture(VisualElement root, int fixtureIndex)
        {
            var auth = root.Q<VisualElement>("auth-screen");
            var world = root.Q<VisualElement>("world-screen");
            var city = root.Q<VisualElement>("city-screen");
            var appRoot = root.Q<VisualElement>(className: "app-root");
            var isAuth = fixtureIndex == 1 || fixtureIndex == 19;
            var isWorldSelection = fixtureIndex == 20;
            var isCity = !isAuth && !isWorldSelection;
            if (isWorldSelection)
            {
                SetVisible(root.Q<VisualElement>("pre-game-backdrop"), false);
                SetVisible(root.Q<VisualElement>("welcome-backdrop"), false);
                SetVisible(root.Q<VisualElement>("login-backdrop"), false);
                SetVisible(root.Q<VisualElement>("register-backdrop"), false);
                SetVisible(root.Q<VisualElement>("world-selection-backdrop"), true);
            }
            SetVisible(auth, isAuth);
            SetVisible(world, isWorldSelection);
            SetVisible(city, isCity);
            if (appRoot != null) appRoot.EnableInClassList("game-mode", isCity);
            if (fixtureIndex == 19)
            {
                auth?.AddToClassList("auth-register-mode");
                SetVisible(root.Q<VisualElement>("register-fields"), true);
                SetText(root, "auth-title", "Comenzá tu legado");
                SetText(root, "auth-subtitle", "Creá tu cuenta y fundá tu primera ciudad.");
                SetButtonText(root, "submit-auth", "Crear cuenta");
                SetButtonText(root, "toggle-auth-mode", "Ya tengo una cuenta");
            }

            SetText(root, "player-value", "Lord Kaelthor");
            SetText(root, "city-value", "Aldea de Etheria");
            SetText(root, "world-value", "Mundo Éter");
            SetText(root, "race-value", "Humanos");
            SetText(root, "gold-value", "4.82K"); SetText(root, "gold-production", "+2.4K/h");
            SetText(root, "wood-value", "3.15K"); SetText(root, "wood-production", "+1.8K/h");
            SetText(root, "stone-value", "2.60K"); SetText(root, "stone-production", "+80/h");
            SetText(root, "food-value", "2.60K"); SetText(root, "food-production", "+87/h");
            SetText(root, "gems-value", "185");
            SetText(root, "build-queue-value", "Ayuntamiento · Nv 3");
            SetText(root, "training-queue-value", "Caballeros ×24");
            SetText(root, "research-queue-value", "Agricultura · Nv 3");
            SetProgress(root, "build-queue-progress", 0.44f);
            SetProgress(root, "training-queue-progress", 0.72f);
            SetProgress(root, "research-queue-progress", 0.18f);

            var modalNames = new[] { "queue-modal", "training-modal", "research-modal", "build-modal", "communications-modal", "military-modal", "market-modal", "alliance-modal", "progression-modal", "profile-settings-modal" };
            foreach (var name in modalNames) SetVisible(root.Q<VisualElement>(name), false);
            SetVisible(root.Q<VisualElement>("modal-host"), false);
            SetVisible(root.Q<VisualElement>("building-panel"), false);
            SetVisible(root.Q<VisualElement>("chat-drawer"), false);
            SetVisible(root.Q<VisualElement>("chat-handle"), !isAuth && !isWorldSelection);
            SetVisible(root.Q<VisualElement>("world-map-context"), fixtureIndex == 18);

            if (isWorldSelection) PopulateWorldSelectionPreview(root);

            if (fixtureIndex == 18)
            {
                SetVisible(root.Q<VisualElement>("world-map-tools"), true);
                SetText(root, "world-map-context-world", "Mundo Éter");
                SetVisible(root.Q<VisualElement>("world-map-search-panel"), true);
                SetVisible(root.Q<VisualElement>("world-search-results"), true);
                SetVisible(root.Q<VisualElement>("world-favorites-results"), false);
                SetFieldText(root, "world-search-query", "Puerto");
                SetText(root, "world-search-state", "3 resultados · tocá uno para centrar el mapa.");
                PopulateWorldMapSearchPreview(root.Q<VisualElement>("world-search-results"),
                    ("Puerto de Éter", "Punto de interés · 124, 318"),
                    ("Puerto Norte", "Ciudad · Alianza del Alba · 132, 304"),
                    ("Coordenada 120, 320", "Coordenada · 120, 320"));
            }

            if (fixtureIndex == 2)
            {
                PopulatePreviewRows(root.Q<VisualElement>("build-queue-list"), "Ayuntamiento · Nv 3 · 04:32", "Cantera · Nv 2 · 01:16");
                PopulatePreviewRows(root.Q<VisualElement>("training-queue-list"), "Caballeros ×24 · 01:17", "Arqueros ×12 · 00:38");
                PopulatePreviewRows(root.Q<VisualElement>("research-queue-list"), "Agricultura · Nv 3 · 06:24");
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("queue-modal"), true);
            }
            else if (fixtureIndex == 3)
            {
                PopulateBuildPreview(root.Q<VisualElement>("build-option-list"));
                SetText(root, "build-selected-title", "Cantera");
                SetText(root, "build-selected-status", "Disponible para construir");
                SetText(root, "build-position-preview", "Coordenada estratégica sugerida por el servidor · (7, 12)");
                SetText(root, "build-cost-preview", "Costo inicial · Oro 120 · Madera 180 · Piedra 80");
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("build-modal"), true);
            }
            else if (fixtureIndex == 4)
            {
                PopulateTrainingPreview(root.Q<VisualElement>("training-unit-list"));
                SetText(root, "training-modal-queue-state", "Entrenamiento · 2/3 espacios ocupados");
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("training-modal"), true);
            }
            else if (fixtureIndex == 5)
            {
                PopulateResearchPreview(root.Q<VisualElement>("research-tech-list"));
                SetText(root, "research-modal-queue-state", "Investigación · 1/3 espacios ocupados");
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("research-modal"), true);
            }
            else if (fixtureIndex == 6)
            {
                PopulateChatPreview(root);
                SetVisible(root.Q<VisualElement>("chat-drawer"), true);
            }
            else if (fixtureIndex == 7)
            {
                PopulateCommunicationPreview(root, false);
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("communications-modal"), true);
            }
            else if (fixtureIndex == 8)
            {
                PopulateCommunicationPreview(root, true);
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("communications-modal"), true);
            }
            else if (fixtureIndex == 9)
            {
                SetText(root, "military-status", "Órdenes validadas por el servidor · muestra local");
                SetText(root, "military-target-meta", "Coordenadas 128, 445 · poder 3.240 · objetivo de ejemplo");
                PopulateMilitaryPreview(root.Q<VisualElement>("military-unit-list"), new[] { new[] { "Guerreros · Disponibles 84", "Enviar 40" }, new[] { "Arqueros · Disponibles 52", "Enviar 20" }, new[] { "Caballería · Disponibles 18", "Enviar 8" } });
                PopulateMilitaryPreview(root.Q<VisualElement>("military-battle-list"), new[] { "Marcha saliente · ciudad objetivo", "En camino · llegada 18:42" }, new[] { "Marcha entrante · tu ciudad", "En camino · llegada 19:06" });
                PopulateMilitaryPreview(root.Q<VisualElement>("military-spy-list"), new[] { "Espía · Puerto de Bruma", "En camino · llegada 18:55" });
                SetText(root, "military-battle-count", "2");
                SetText(root, "military-spy-count", "1");
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("military-modal"), true);
            }
            else if (fixtureIndex == 10)
            {
                PopulateMarketPreview(root);
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("market-modal"), true);
            }
            else if (fixtureIndex == 11)
            {
                PopulateAlliancePreview(root);
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("alliance-modal"), true);
            }
            else if (fixtureIndex >= 12 && fixtureIndex <= 15)
            {
                PopulateProgressionPreview(root, fixtureIndex - 12);
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("progression-modal"), true);
            }
            else if (fixtureIndex == 16 || fixtureIndex == 17)
            {
                PopulateProfileSettingsPreview(root, fixtureIndex == 17);
                SetVisible(root.Q<VisualElement>("modal-host"), true);
                SetVisible(root.Q<VisualElement>("profile-settings-modal"), true);
            }

            SetText(root, "status-label", "VISTA PREVIA · datos de muestra locales del Editor");
        }

        private static void PopulateCommunicationPreview(VisualElement root, bool reports)
        {
            SetText(root, "communications-unread", reports ? "Sin leer · 4" : "Sin leer · 7");
            SetText(root, "communications-status", "VISTA PREVIA · datos de muestra locales del Editor");
            var messageList = root.Q<VisualElement>("communications-message-list");
            var messageDetail = root.Q<VisualElement>("communications-message-detail");
            var reportList = root.Q<VisualElement>("communications-report-list");
            var reportDetail = root.Q<VisualElement>("communications-report-detail");
            SetVisible(messageList, !reports);
            SetVisible(messageDetail, !reports);
            SetVisible(reportList, reports);
            SetVisible(reportDetail, reports);
            SetVisible(root.Q<VisualElement>("communications-compose"), false);
            root.Q<Button>("communications-tab-inbox")?.EnableInClassList("tab-selected", !reports);
            root.Q<Button>("communications-tab-reports")?.EnableInClassList("tab-selected", reports);
            if (!reports)
            {
                SetText(root, "communications-detail-title", "Refuerzos para el frente norte");
                SetText(root, "communications-detail-meta", "De: Valeria · hoy 11:03");
                SetText(root, "communications-detail-body", "La alianza puede enviar caballeros al paso del norte antes del anochecer. Avisame cuando salga la marcha.");
                var readAction = root.Q<Button>("communications-toggle-read");
                if (readAction != null) readAction.text = "Marcar como no leído";
                PopulateCommunicationRows(messageList, "MailMessageOption", new[]
                {
                    new[] { "Refuerzos para el frente norte", "De Valeria · hoy 11:03", "La alianza puede enviar caballeros…" },
                    new[] { "Comercio de madera", "De Thorgan · ayer 18:41", "¿Podemos intercambiar recursos…" },
                    new[] { "Bienvenido a Etheria", "De Consejo · 10/10 09:12", "Tu aventura acaba de comenzar…" }
                });
            }
            else
            {
                SetText(root, "communications-report-title", "Ataque repelido en la frontera");
                SetText(root, "communications-report-meta", "Ataque entrante · hoy 10:42");
                SetText(root, "communications-report-body", "La defensa de la ciudad se mantuvo. Consultá el panel de combate para ver pérdidas y unidades.");
                PopulateCommunicationRows(reportList, "GameReportOption", new[]
                {
                    new[] { "Ataque repelido en la frontera", "Ataque entrante · hoy 10:42", "La defensa de la ciudad se mantuvo…" },
                    new[] { "La cantera completó nivel 3", "Sistema · ayer 21:18", "La producción de piedra aumentó…" },
                    new[] { "Encuentro bárbaro resuelto", "Bárbaros · ayer 15:07", "El destacamento volvió al hogar…" }
                }, false);
                PopulateCommunicationRows(reportList, "BattleReportOption", new[]
                {
                    new[] { "Victoria · Campamento bárbaro", "Batalla · hoy 09:30", "" }
                }, true);
            }
        }

        private static void PopulateWorldSelectionPreview(VisualElement root)
        {
            SetText(root, "world-player-greeting", "MUNDOS DE LORD KAELTHOR");
            var list = root.Q<ScrollView>("world-cards");
            var template = Resources.Load<VisualTreeAsset>("WorldSelectionCard");
            var cityTemplate = Resources.Load<VisualTreeAsset>("WorldCityOption");
            if (list == null || template == null || cityTemplate == null) return;
            list.Clear();
            SetVisible(root.Q<VisualElement>("world-empty-state"), false);
            AddWorldSelectionPreviewCard(list, template, cityTemplate, "Mundo Éter", "PRIMAVERA", "2.481 jugadores", "Aldea de Etheria", "Humanos");
            AddWorldSelectionPreviewCard(list, template, cityTemplate, "Tierras del Norte", "INVIERNO", "1.206 jugadores", "", "");
        }

        private static void AddWorldSelectionPreviewCard(VisualElement list, VisualTreeAsset template, VisualTreeAsset cityTemplate, string title,
            string season, string meta, string city, string race)
        {
            var card = template.Instantiate();
            SetText(card, "world-title", title);
            SetText(card, "world-season", season);
            SetText(card, "world-meta", meta + " · Abierto");
            var cityList = card.Q<VisualElement>("world-city-list");
            var found = card.Q<Button>("world-found");
            if (!string.IsNullOrEmpty(city))
            {
                var row = cityTemplate.Instantiate();
                SetText(row, "world-city-name", city);
                SetText(row, "world-city-race", race);
                row.Q<Button>("world-city-select").pickingMode = PickingMode.Ignore;
                cityList?.Add(row);
                SetVisible(found, false);
            }
            else SetVisible(found, true);
            list.Add(card);
        }

        private static void PopulateMarketPreview(VisualElement root)
        {
            SetText(root, "market-status", "3 ofertas abiertas en este mundo · fixture local");
            SetText(root, "market-balance", "Oro 4.820 · Madera 3.150 · Piedra 2.600 · Alimento 2.100 · Gemas 185");
            SetText(root, "market-access", "Mercado activo · las comisiones y balances reales los calcula el servidor.");
            SetText(root, "market-offer-count", "3");
            SetText(root, "caravan-status", "El servidor comprueba el destino, el mercado y los recursos.");
            SetText(root, "caravan-count", "2");

            var offerList = root.Q<VisualElement>("market-offer-list");
            offerList?.Clear();
            var offerTemplate = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/MarketOfferOption.uxml");
            AddMarketOfferPreview(offerList, offerTemplate, "Puerto de Bruma ofrece 1.200 Madera · pide 850 Piedra", "Vence hoy 20:30 · comisión confirmada al aceptar");
            AddMarketOfferPreview(offerList, offerTemplate, "Valle Dorado ofrece 700 Alimento · pide 640 Oro", "Vence mañana 09:15 · comisión confirmada al aceptar");
            AddMarketOfferPreview(offerList, offerTemplate, "Torre del Norte ofrece 300 Piedra · pide 480 Madera", "Vence mañana 14:40 · comisión confirmada al aceptar");

            var caravanList = root.Q<VisualElement>("caravan-list");
            caravanList?.Clear();
            var caravanTemplate = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/CaravanOption.uxml");
            AddCaravanPreview(caravanList, caravanTemplate, "Aldea de Etheria → Puerto de Bruma", "En tránsito · llega hoy 18:42");
            AddCaravanPreview(caravanList, caravanTemplate, "Valle Dorado → Aldea de Etheria", "Caravana de regreso · llega hoy 19:06");
        }

        private static void PopulateAlliancePreview(VisualElement root)
        {
            SetText(root, "alliance-status", "Mundo Éter · Líder · fixture local del Editor");
            SetText(root, "alliance-identity", "[ETER] Guardia de Etheria");
            SetText(root, "alliance-meta", "Líder · Honor 1.240 · Tratados firmados 3 · rotos 0");
            SetText(root, "alliance-public-intro", "Protegemos las rutas del reino y apoyamos a quienes empiezan.");
            SetText(root, "alliance-heraldry", "Estandarte · heater · diagonal · eagle · #173f66 / #be9a42");
            SetText(root, "alliance-member-count", "4");
            SetText(root, "alliance-gate-copy", "Centro de Alianzas habilitado · muestra local.");
            SetFieldText(root, "alliance-edit-intro", "Protegemos las rutas del reino y apoyamos a quienes empiezan.");
            SetFieldText(root, "alliance-edit-forum", "Consejo de guerra: reforzar el paso norte antes del anochecer.");
            SetText(root, "alliance-heraldry-primary", "#173f66");
            SetText(root, "alliance-heraldry-secondary", "#be9a42");
            SetVisible(root.Q<VisualElement>("alliance-gate-panel"), true);
            SetVisible(root.Q<VisualElement>("alliance-browser"), false);
            SetVisible(root.Q<VisualElement>("alliance-member-view"), true);
            SetVisible(root.Q<VisualElement>("alliance-edit-section"), true);
            SetVisible(root.Q<VisualElement>("alliance-peace-controls"), true);
            var members = root.Q<VisualElement>("alliance-member-list");
            members?.Clear();
            AddAllianceFixtureMember(members, "Lord Kaelthor", "Líder", true);
            AddAllianceFixtureMember(members, "Valeria", "Oficial", false);
            AddAllianceFixtureMember(members, "Thorgan", "Diplomático", false);
            AddAllianceFixtureMember(members, "Lyrien", "Miembro", false);
            PopulatePreviewRows(root.Q<VisualElement>("alliance-treaty-list"), "[BRUMA] Guardianes del Norte · Paz · vence mañana 20:00", "[VAL] Valle Dorado · Propuesta · expira en 18 h");
            PopulatePreviewRows(root.Q<VisualElement>("alliance-objective-list"), "Reparar las rutas · entregar madera y piedra", "Madera 6.400/10.000 · Piedra 2.100/5.000 · ACTIVO");
            PopulatePreviewRows(root.Q<VisualElement>("alliance-effect-list"), "Tratado de paz · producción +5% · vence mañana 20:00");
            PopulatePreviewRows(root.Q<VisualElement>("alliance-event-list"), "Hoy 11:03 · Valeria se unió a la alianza.", "Ayer 19:20 · Tratado de paz firmado.");
        }

        private static void PopulateProgressionPreview(VisualElement root, int page)
        {
            var pages = new[] { "progression-missions-page", "progression-events-page", "progression-rankings-page", "progression-achievements-page" };
            for (var i = 0; i < pages.Length; i++) SetVisible(root.Q<VisualElement>(pages[i]), i == page);
            var tabs = new[] { "progression-tab-missions", "progression-tab-events", "progression-tab-rankings", "progression-tab-achievements" };
            for (var i = 0; i < tabs.Length; i++) root.Q<Button>(tabs[i])?.EnableInClassList("progression-tab-selected", i == page);
            SetText(root, "progression-status", "VISTA PREVIA · datos de muestra locales del Editor");

            if (page == 0)
            {
                PopulatePreviewRows(root.Q<VisualElement>("progression-quests-list"), "Mejorar un edificio · En progreso · 0/1", "Derrotar bárbaros · Recompensa disponible · 1/1", "Explorar el mapa · Reclamada · 1/1");
                PopulatePreviewRows(root.Q<VisualElement>("progression-daily-list"), "Entrenar tropas · En progreso · 12/20", "Comerciar · Recompensa disponible · 1/1");
            }
            else if (page == 1)
            {
                SetText(root, "progression-current-event", "ACTIVO AHORA · ⚔️ Día de Saqueo\nBotín doble en campamentos bárbaros\nFinaliza 22:00 UTC");
                SetText(root, "progression-next-event", "SIGUIENTE EVENTO · 🛒 Feria del Mercado\nSin comisión en el mercado\nInicio mañana 20:00 UTC");
                PopulatePreviewRows(root.Q<VisualElement>("progression-event-schedule"), "Lunes · 20:00–22:00 UTC · Día de Saqueo", "Martes · 20:00–22:00 UTC · Feria del Mercado", "Miércoles · 20:00–22:00 UTC · Día de Guerra", "Jueves · 20:00–22:00 UTC · Día del Conocimiento");
            }
            else if (page == 2)
            {
                SetText(root, "progression-my-rank", "Tu posición · #18 de 246 · 12.480");
                SetText(root, "progression-ranking-summary", "MUNDO ÉTER · 246 jugadores · Top 25 · muestra local");
                PopulatePreviewRows(root.Q<VisualElement>("progression-ranking-list"), "#1  Valeria · Guardia del Norte · Poder 28.420", "#2  Thorgan · [ETER] Custodios · Poder 27.100", "#3  Lyrien · [ETER] Custodios · Poder 25.840", "#18  Lord Kaelthor · VOS · Poder 12.480");
            }
            else
            {
                PopulatePreviewRows(root.Q<VisualElement>("progression-achievement-list"), "🏗️ Constructor · DESBLOQUEADO · 10 puntos", "⚔️ Primera Victoria · PENDIENTE · 20 puntos", "🤝 Aliado · DESBLOQUEADO · 10 puntos");
            }
        }

        private static void PopulateProfileSettingsPreview(VisualElement root, bool settings)
        {
            SetVisible(root.Q<VisualElement>("profile-settings-profile-page"), !settings);
            SetVisible(root.Q<VisualElement>("profile-settings-settings-page"), settings);
            root.Q<Button>("profile-settings-tab-profile")?.EnableInClassList("progression-tab-selected", !settings);
            root.Q<Button>("profile-settings-tab-settings")?.EnableInClassList("progression-tab-selected", settings);
            SetText(root, "profile-settings-status", "VISTA PREVIA · datos de muestra locales del Editor");
            SetText(root, "player-profile-identity", "Lord Kaelthor");
            SetText(root, "player-profile-email", "kaelthor@example.com");
            SetText(root, "player-profile-city", "Aldea de Etheria · Humanos");
            SetText(root, "player-profile-meta", "Poder 12.480 · puesto #18 · [ETER] Custodios");
            SetText(root, "player-profile-stats", "PvP 18 victorias / 5 derrotas\nDefensa 12 / 3 · PvE 24 victorias\nComercio 16 caravanas / 8 ofertas\nDesarrollo 2 ciudades · 43 niveles · 7 tecnologías");
            SetVisible(root.Q<VisualElement>("player-heraldry-preview"), true);
            SetText(root, "player-heraldry-symbol", "🦅");
            SetFieldText(root, "player-heraldry-primary", "#173f66");
            SetFieldText(root, "player-heraldry-secondary", "#be9a42");
            var quality = root.Q<DropdownField>("settings-quality");
            if (quality != null && quality.choices.Count > 0) quality.index = Mathf.Min(quality.choices.Count - 1, Mathf.Max(0, QualitySettings.GetQualityLevel()));
            var volume = root.Q<Slider>("settings-master-volume");
            if (volume != null) volume.value = 0.8f;
            SetText(root, "settings-master-value", "80%");
        }

        private static void AddAllianceFixtureMember(VisualElement list, string name, string role, bool leader)
        {
            if (list == null) return;
            var row = new VisualElement();
            row.AddToClassList("alliance-member-row");
            var title = new Label(name + " · " + role);
            title.AddToClassList("alliance-row-title");
            row.Add(title);
            if (!leader)
            {
                var actions = new VisualElement();
                actions.AddToClassList("alliance-member-controls");
                foreach (var label in new[] { "Miembro", "Aplicar", "Transferir", "Expulsar" })
                {
                    var button = new Button { text = label };
                    button.AddToClassList("alliance-row-button");
                    actions.Add(button);
                }
                row.Add(actions);
            }
            list.Add(row);
        }

        private static void AddMarketOfferPreview(VisualElement list, VisualTreeAsset template, string title, string meta)
        {
            if (list == null) return;
            if (template == null) { PopulatePreviewRows(list, title, meta); return; }
            var row = template.Instantiate();
            SetText(row, "market-offer-title", title);
            SetText(row, "market-offer-meta", meta);
            var accept = row.Q<Button>("market-offer-accept");
            if (accept != null) { accept.text = "Aceptar"; accept.SetEnabled(true); }
            list.Add(row);
        }

        private static void AddCaravanPreview(VisualElement list, VisualTreeAsset template, string title, string meta)
        {
            if (list == null) return;
            if (template == null) { PopulatePreviewRows(list, title, meta); return; }
            var row = template.Instantiate();
            SetText(row, "caravan-title", title);
            SetText(row, "caravan-meta", meta);
            list.Add(row);
        }

        private static void PopulateCommunicationRows(VisualElement list, string templateName, string[][] entries, bool append = false)
        {
            if (list == null) return;
            if (!append) list.Clear();
            var template = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/" + templateName + ".uxml");
            if (template == null) { PopulatePreviewRows(list, entries.Length > 0 ? entries[0][0] : "Sin mensajes"); return; }
            foreach (var entry in entries)
            {
                var tree = template.Instantiate();
                var button = tree.Q<Button>(templateName == "MailMessageOption" ? "mail-message-option" : templateName == "GameReportOption" ? "game-report-option" : "battle-report-option");
                if (button == null) continue;
                button.EnableInClassList("communications-option-unread", list.childCount == 0);
                if (templateName == "MailMessageOption")
                {
                    SetText(button, "mail-option-title", entry[0]);
                    SetText(button, "mail-option-meta", entry[1]);
                    SetText(button, "mail-option-summary", entry[2]);
                }
                else if (templateName == "GameReportOption")
                {
                    SetText(button, "game-report-title", entry[0]);
                    SetText(button, "game-report-meta", entry[1]);
                    SetText(button, "game-report-summary", entry[2]);
                }
                else
                {
                    SetText(button, "battle-report-title", entry[0]);
                    SetText(button, "battle-report-meta", entry[1]);
                }
                list.Add(tree);
            }
        }

        private static void PopulateMilitaryPreview(VisualElement list, params string[][] entries)
        {
            if (list == null) return;
            list.Clear();
            foreach (var entry in entries)
            {
                var row = new VisualElement();
                row.AddToClassList("military-operation-option");
                var title = new Label(entry != null && entry.Length > 0 ? entry[0] : "Operación");
                title.AddToClassList("military-operation-title");
                row.Add(title);
                if (entry != null && entry.Length > 1)
                {
                    var meta = new Label(entry[1]);
                    meta.AddToClassList("military-operation-meta");
                    row.Add(meta);
                }
                list.Add(row);
            }
        }

        private static void PopulatePreviewRows(VisualElement list, params string[] values)
        {
            if (list == null) return;
            list.Clear();
            foreach (var value in values)
            {
                var row = new Label(value);
                row.AddToClassList("queue-entry-title");
                row.style.paddingTop = 8f;
                row.style.paddingBottom = 8f;
                list.Add(row);
            }
        }

        private static void PopulateWorldMapSearchPreview(VisualElement list, params (string name, string detail)[] values)
        {
            if (list == null) return;
            list.Clear();
            foreach (var value in values)
            {
                var row = new VisualElement();
                row.AddToClassList("world-location-row");
                var focus = new Button { text = "" };
                focus.AddToClassList("world-location-focus");
                var name = new Label(value.name);
                name.AddToClassList("world-location-name");
                var detail = new Label(value.detail);
                detail.AddToClassList("world-location-detail");
                focus.Add(name);
                focus.Add(detail);
                row.Add(focus);
                var save = new Button { text = "☆" };
                save.AddToClassList("world-location-save");
                row.Add(save);
                list.Add(row);
            }
        }

        private static void PopulateBuildPreview(VisualElement list)
        {
            if (list == null) return;
            list.Clear();
            var template = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/BuildOption.uxml");
            if (template == null) { PopulatePreviewRows(list, "Cantera · Disponible", "Biblioteca · Bloqueada"); return; }
            AddPreviewOption(list, template, "Cantera", "Disponible para construir", "Oro 120 · Madera 180 · Piedra 80", true);
            AddPreviewOption(list, template, "Biblioteca", "Construido · nivel 2", "", false);
            AddPreviewOption(list, template, "Establo", "Bloqueado · faltan recursos", "Oro 300 · Madera 220 · Piedra 140", false);
        }

        private static void PopulateTrainingPreview(VisualElement list)
        {
            if (list == null) return;
            list.Clear();
            var template = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/TrainingUnitOption.uxml");
            if (template == null) { PopulatePreviewRows(list, "Caballero · Disponible", "Arquero · Disponible"); return; }
            AddPreviewOption(list, template, "Caballeros", "Disponible · infantería pesada", "×42");
            AddPreviewOption(list, template, "Arqueros", "Disponible · alcance 6", "×18");
            AddPreviewOption(list, template, "Catapulta", "Bloqueada · requiere tecnología", "×0");
        }

        private static void PopulateResearchPreview(VisualElement list)
        {
            if (list == null) return;
            list.Clear();
            var template = AssetDatabase.LoadAssetAtPath<VisualTreeAsset>("Assets/_Etheria/UI/Resources/ResearchTechOption.uxml");
            if (template == null) { PopulatePreviewRows(list, "Agricultura · nivel 2", "Metalurgia · disponible"); return; }
            AddPreviewOption(list, template, "Agricultura", "Nivel 2 · investigación activa");
            AddPreviewOption(list, template, "Metalurgia", "Disponible · economía");
            AddPreviewOption(list, template, "Tácticas", "Bloqueada · requisito pendiente");
        }

        private static void PopulateChatPreview(VisualElement root)
        {
            SetText(root, "chat-title", "Chat de alianza");
            SetText(root, "chat-context", "Solo para miembros actuales de tu alianza · fixture local");
            SetText(root, "chat-local-status", "VISTA PREVIA · mensajes de muestra del Editor");
            SetText(root, "chat-channel-label", "Alianza · 12 sin leer");
            SetText(root, "chat-unread-badge", "12");
            SetText(root, "chat-handle-arrow", "›");
            SetText(root, "chat-handle-copy", "CHAT");
            var composer = root.Q<TextField>("chat-composer-field");
            if (composer != null) composer.value = "¿Quién refuerza la frontera norte?";
            root.Q<Button>("chat-tab-global")?.EnableInClassList("chat-tab-selected", false);
            root.Q<Button>("chat-tab-alliance")?.EnableInClassList("chat-tab-selected", true);
            root.Q<Button>("chat-tab-private")?.EnableInClassList("chat-tab-selected", false);
            SetVisible(root.Q<VisualElement>("chat-private-list-view"), false);
            SetVisible(root.Q<VisualElement>("chat-message-view"), true);

            var list = root.Q<ScrollView>("chat-message-list");
            if (list == null) return;
            list.Clear();
            AddChatPreviewMessage(list, "Aviso de la alianza", "Hoy 10:24", "Mañana iniciamos la campaña contra los Señores de la Bruma. Conectados a las 20:00.", false);
            AddChatPreviewMessage(list, "Valeria", "Hoy 11:03", "Ya terminé la muralla al 16. ¿Alguien necesita refuerzos?", false);
            AddChatPreviewMessage(list, "Thorgar", "Hoy 11:12", "Necesito ayuda con los bárbaros del norte · K:132 X:445.", false);
            AddChatPreviewMessage(list, "Vos", "Hoy 11:16", "En camino, envío dos marchas.", true);
            AddChatPreviewMessage(list, "Lyrien", "Hoy 11:18", "Perfecto. Aviso cuando lleguen.", false);
        }

        private static void AddChatPreviewMessage(VisualElement list, string authorText, string timeText, string messageText, bool mine)
        {
            var row = new VisualElement();
            row.AddToClassList("chat-message-row");
            row.EnableInClassList("chat-message-mine", mine);
            var meta = new VisualElement();
            meta.AddToClassList("chat-message-meta");
            var author = new Label(authorText) { enableRichText = false };
            author.AddToClassList("chat-message-author");
            meta.Add(author);
            var time = new Label(timeText);
            time.AddToClassList("chat-message-time");
            meta.Add(time);
            row.Add(meta);
            var body = new Label(messageText) { enableRichText = false };
            body.AddToClassList("chat-message-copy");
            row.Add(body);
            list.Add(row);
        }

        private static void AddPreviewOption(VisualElement list, VisualTreeAsset template, string title, string state, string detail = "", bool available = true)
        {
            var row = template.Instantiate();
            SetText(row, "build-option-name", title); SetText(row, "build-option-state", state); SetText(row, "build-option-cost", detail);
            SetText(row, "training-unit-option-name", title); SetText(row, "training-unit-option-status", state); SetText(row, "training-unit-option-count", detail);
            SetText(row, "research-tech-name", title); SetText(row, "research-tech-state", state);
            if (!available) row.AddToClassList("build-option-blocked");
            list.Add(row);
        }

        private static void SetVisible(VisualElement element, bool visible)
        {
            if (element == null) return;
            element.EnableInClassList("hidden", !visible);
            element.style.display = visible ? DisplayStyle.Flex : DisplayStyle.None;
        }

        private static void SetText(VisualElement root, string name, string text)
        {
            var label = root?.Q<Label>(name);
            if (label != null) label.text = text;
        }

        private static void SetButtonText(VisualElement root, string name, string text)
        {
            var button = root?.Q<Button>(name);
            if (button != null) button.text = text;
        }

        private static void SetFieldText(VisualElement root, string name, string text)
        {
            var field = root?.Q<TextField>(name);
            if (field != null) field.SetValueWithoutNotify(text);
        }

        private static void SetProgress(VisualElement root, string name, float value)
        {
            var bar = root?.Q<VisualElement>(name);
            if (bar != null) bar.style.width = Length.Percent(Mathf.Clamp01(value) * 100f);
        }
    }
}
#endif
