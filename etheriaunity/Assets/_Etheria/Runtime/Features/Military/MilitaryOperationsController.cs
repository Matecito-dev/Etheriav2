using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Audio;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Military
{
    /// <summary>Unity military UI. The API remains authoritative for targets, protection, costs and outcomes.</summary>
    public sealed class MilitaryOperationsController : MonoBehaviour
    {
        private static readonly string[] UnitTypes = { "WARRIOR", "ARCHER", "PIKEMAN", "CROSSBOWMAN", "CAVALRY", "SIEGE", "CATAPULT", "SPY" };
        private readonly Dictionary<string, int> _ownedByType = new Dictionary<string, int>(StringComparer.Ordinal);
        private readonly Dictionary<string, IntegerField> _attackFields = new Dictionary<string, IntegerField>(StringComparer.Ordinal);
        private readonly List<PublicCityDto> _targets = new List<PublicCityDto>();
        private readonly List<string> _targetLabels = new List<string>();
        private readonly List<RallySnapshotDto> _rallies = new List<RallySnapshotDto>();
        private readonly List<string> _rallyLabels = new List<string>();

        private EtheriaApiClient _api;
        private VisualElement _root, _modal, _unitList, _battleList, _spyList, _campSection;
        private DropdownField _targetPicker, _rallyPicker;
        private IntegerField _rallyMinutes;
        private Label _status, _targetMeta, _battleCount, _spyCount, _campName, _campMeta, _campArmy, _campReward, _rallySummary;
        private Button _attackButton, _scoutButton, _spyButton, _campAttackButton, _campScoutButton, _rallyCreateButton, _rallyJoinButton, _rallyCancelButton;
        private VisualTreeAsset _unitTemplate, _operationTemplate;
        private CitySnapshotDto _city;
        private WorldMapCampDto _selectedCamp;
        private string _playerId = "";
        private Action<string, bool> _globalStatus;
        private Action _modalChanged, _actionCompleted, _openTraining;
        private int _identityGeneration, _refreshGeneration;
        private bool _isOpen, _requestPending;

        public bool IsOpen => _isOpen;

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> globalStatus, Action modalChanged, Action actionCompleted, Action openTraining)
        {
            _api = api;
            _root = root;
            _globalStatus = globalStatus;
            _modalChanged = modalChanged;
            _actionCompleted = actionCompleted;
            _openTraining = openTraining;
            _unitTemplate = Resources.Load<VisualTreeAsset>("MilitaryUnitOption");
            _operationTemplate = Resources.Load<VisualTreeAsset>("MilitaryOperationOption");

            _modal = root?.Q<VisualElement>("military-modal");
            _unitList = root?.Q<ScrollView>("military-unit-list");
            _battleList = root?.Q<ScrollView>("military-battle-list");
            _spyList = root?.Q<ScrollView>("military-spy-list");
            _campSection = root?.Q<VisualElement>("military-camp-section");
            _campName = root?.Q<Label>("military-camp-name");
            _campMeta = root?.Q<Label>("military-camp-meta");
            _campArmy = root?.Q<Label>("military-camp-army");
            _campReward = root?.Q<Label>("military-camp-reward");
            _targetPicker = root?.Q<DropdownField>("military-target");
            _rallyPicker = root?.Q<DropdownField>("military-rally-picker");
            _rallyMinutes = root?.Q<IntegerField>("military-rally-minutes");
            _status = root?.Q<Label>("military-status");
            _targetMeta = root?.Q<Label>("military-target-meta");
            _battleCount = root?.Q<Label>("military-battle-count");
            _spyCount = root?.Q<Label>("military-spy-count");
            _attackButton = root?.Q<Button>("military-attack");
            _scoutButton = root?.Q<Button>("military-scout");
            _spyButton = root?.Q<Button>("military-spy");
            _campAttackButton = root?.Q<Button>("military-camp-attack");
            _campScoutButton = root?.Q<Button>("military-camp-scout");
            _rallySummary = root?.Q<Label>("military-rally-summary");
            _rallyCreateButton = root?.Q<Button>("military-rally-create");
            _rallyJoinButton = root?.Q<Button>("military-rally-join");
            _rallyCancelButton = root?.Q<Button>("military-rally-cancel");
            root?.Q<Button>("military-refresh")?.RegisterCallback<ClickEvent>(_ => Refresh());
            root?.Q<Button>("close-military-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("military-open-training")?.RegisterCallback<ClickEvent>(_ => { Close(); _openTraining?.Invoke(); });
            _attackButton?.RegisterCallback<ClickEvent>(_ => SendAttack());
            _scoutButton?.RegisterCallback<ClickEvent>(_ => Scout());
            _spyButton?.RegisterCallback<ClickEvent>(_ => SendSpy());
            _campAttackButton?.RegisterCallback<ClickEvent>(_ => AttackSelectedCamp());
            _campScoutButton?.RegisterCallback<ClickEvent>(_ => ScoutSelectedCamp());
            _rallyCreateButton?.RegisterCallback<ClickEvent>(_ => CreateRally());
            _rallyJoinButton?.RegisterCallback<ClickEvent>(_ => JoinSelectedRally());
            _rallyCancelButton?.RegisterCallback<ClickEvent>(_ => CancelSelectedRally());
            _targetPicker?.RegisterValueChangedCallback(_ => UpdateTargetMeta());
            _rallyPicker?.RegisterValueChangedCallback(_ => UpdateRallySummary());
            _rallyMinutes?.RegisterValueChangedCallback(evt =>
            {
                var clamped = Mathf.Clamp(evt.newValue, 5, 120);
                if (clamped != evt.newValue) _rallyMinutes.SetValueWithoutNotify(clamped);
            });
            if (_modal != null) Hide(_modal);
            UpdateRallyActions();
        }

        public void Configure(CitySnapshotDto city, string playerId)
        {
            var nextCityId = city?.id ?? "";
            if (_city?.id != nextCityId || _playerId != (playerId ?? ""))
            {
                _identityGeneration++;
                _refreshGeneration++;
                _targets.Clear();
                _targetLabels.Clear();
                _rallies.Clear();
                _rallyLabels.Clear();
                _requestPending = false;
                if (_city?.worldId != city?.worldId) _selectedCamp = null;
            }
            _city = city;
            _playerId = playerId ?? "";
            RebuildUnitRoster();
            if (_isOpen) Refresh();
        }

        public void Open()
        {
            OpenInternal(null);
        }

        public void OpenCamp(WorldMapCampDto camp)
        {
            if (camp == null || string.IsNullOrWhiteSpace(camp.id)) return;
            if (_city == null || !string.Equals(_city.worldId, camp.worldId, StringComparison.Ordinal))
            {
                _globalStatus?.Invoke("El campamento no pertenece al mundo de la ciudad activa.", true);
                return;
            }
            OpenInternal(camp);
        }

        private void OpenInternal(WorldMapCampDto camp)
        {
            if (_city == null || string.IsNullOrWhiteSpace(_city.id))
            {
                _globalStatus?.Invoke("Primero hay que cargar una ciudad para consultar operaciones militares.", true);
                return;
            }
            _selectedCamp = camp;
            _isOpen = true;
            UpdateRallyActions();
            Show(_modal);
            _modalChanged?.Invoke();
            RebuildUnitRoster();
            Refresh();
        }

        public void Close()
        {
            _isOpen = false;
            Hide(_modal);
            _modalChanged?.Invoke();
        }

        public void ResetSession()
        {
            _identityGeneration++;
            _refreshGeneration++;
            _city = null;
            _playerId = "";
            _targets.Clear();
            _targetLabels.Clear();
            _rallies.Clear();
            _rallyLabels.Clear();
            _ownedByType.Clear();
            _attackFields.Clear();
            _requestPending = false;
            _unitList?.Clear();
            _battleList?.Clear();
            _spyList?.Clear();
            _rallyPicker?.SetValueWithoutNotify("");
            SetLabel(_rallySummary, "Iniciá sesión para consultar rallies.");
            _selectedCamp = null;
            Hide(_campSection);
            Close();
        }

        private void Refresh()
        {
            if (!_isOpen || _city == null || _api == null) return;
            SetStatus("Actualizando objetivos y marchas…", false);
            var cityId = _city.id;
            var worldId = _city.worldId ?? "default";
            var generation = _identityGeneration;
            var refreshGeneration = ++_refreshGeneration;
            var query = "?cityId=" + Uri.EscapeDataString(cityId) + "&worldId=" + Uri.EscapeDataString(worldId);
            _api.Get("/city/list/all" + query, response =>
            {
                if (!IsCurrent(generation, cityId) || refreshGeneration != _refreshGeneration) return;
                if (!response.IsSuccess)
                {
                    SetStatus("No se pudieron consultar las ciudades del mundo. " + ErrorText(response), true);
                    return;
                }
                var data = JsonUtility.FromJson<PublicCityListResponseDto>(response.Body);
                _targets.Clear();
                _targetLabels.Clear();
                if (data?.cities != null)
                {
                    foreach (var target in data.cities)
                    {
                        if (target == null || string.IsNullOrWhiteSpace(target.id) || target.userId == _playerId) continue;
                        _targets.Add(target);
                        _targetLabels.Add(string.Format(CultureInfo.InvariantCulture, "{0} · poder {1:N0} · {2:0},{3:0}",
                            string.IsNullOrWhiteSpace(target.name) ? "Ciudad" : target.name, target.power, target.posX, target.posY));
                    }
                }
                if (_targetPicker != null) _targetPicker.choices = new List<string>(_targetLabels);
                if (_targetLabels.Count > 0)
                {
                    if (_targetPicker != null && (_targetPicker.index < 0 || _targetPicker.index >= _targetLabels.Count)) _targetPicker.index = 0;
                    SetStatus("Objetivos del mismo mundo · la protección se valida al enviar la orden.", false);
                }
                else
                {
                    _targetPicker?.SetValueWithoutNotify("");
                    SetStatus("No hay ciudades enemigas disponibles en este mundo.", false);
                }
                UpdateTargetMeta();
            });

            _api.Get("/city/" + Uri.EscapeDataString(cityId) + "/battles/active", response =>
            {
                if (!IsCurrent(generation, cityId) || refreshGeneration != _refreshGeneration) return;
                if (!response.IsSuccess) { SetListMessage(_battleList, "No se pudieron cargar las marchas."); return; }
                var data = JsonUtility.FromJson<ActiveBattlesResponseDto>(response.Body);
                RenderBattles(data?.battles ?? Array.Empty<ActiveBattleDto>());
            });

            _api.Get("/espionage/missions?cityId=" + Uri.EscapeDataString(cityId), response =>
            {
                if (!IsCurrent(generation, cityId) || refreshGeneration != _refreshGeneration) return;
                if (!response.IsSuccess) { SetListMessage(_spyList, "No se pudieron cargar las misiones de espionaje."); return; }
                var data = JsonUtility.FromJson<EspionageMissionsResponseDto>(response.Body);
                RenderSpyMissions(data?.missions ?? Array.Empty<EspionageMissionDto>());
            });

            _api.Get("/rally/active?cityId=" + Uri.EscapeDataString(cityId), response =>
            {
                if (!IsCurrent(generation, cityId) || refreshGeneration != _refreshGeneration) return;
                if (!response.IsSuccess)
                {
                    SetLabel(_rallySummary, "No se pudieron consultar los rallies. " + ErrorText(response));
                    _rallyPicker?.SetValueWithoutNotify("");
                    _rallies.Clear();
                    _rallyLabels.Clear();
                    UpdateRallyActions();
                    return;
                }
                var data = JsonUtility.FromJson<ActiveRalliesResponseDto>(response.Body);
                RenderRallies(data?.rallies ?? Array.Empty<RallySnapshotDto>());
            });

            var selectedCampId = _selectedCamp?.id;
            if (string.IsNullOrWhiteSpace(selectedCampId))
            {
                Hide(_campSection);
                return;
            }
            Show(_campSection);
            SetLabel(_campName, _selectedCamp.name + " · nivel " + _selectedCamp.level);
            SetLabel(_campMeta, "Consultando defensas en " + _selectedCamp.posX.ToString("0", CultureInfo.InvariantCulture) + ", " + _selectedCamp.posY.ToString("0", CultureInfo.InvariantCulture) + "…");
            _api.Get("/world/barbarians/" + Uri.EscapeDataString(selectedCampId), response =>
            {
                if (!IsCurrent(generation, cityId) || refreshGeneration != _refreshGeneration || _selectedCamp?.id != selectedCampId) return;
                if (!response.IsSuccess)
                {
                    SetLabel(_campMeta, "No se pudieron leer sus defensas. " + ErrorText(response));
                    SetLabel(_campArmy, "");
                    SetLabel(_campReward, "");
                    return;
                }
                try { RenderCampDetail(JsonUtility.FromJson<BarbarianCampDetailResponseDto>(response.Body)); }
                catch (Exception exception) { Debug.LogException(exception); SetLabel(_campMeta, "No se pudo mostrar el campamento. Volvé a intentarlo."); }
            });
        }

        private void RenderCampDetail(BarbarianCampDetailResponseDto detail)
        {
            if (detail?.camp == null)
            {
                SetLabel(_campMeta, "El detalle del campamento no está disponible.");
                return;
            }
            var camp = detail.camp;
            SetLabel(_campName, (camp.name ?? "Campamento bárbaro") + " · nivel " + camp.level);
            SetLabel(_campMeta, "" + (camp.archetype ?? "Neutral") + " · estado " + (camp.status ?? "desconocido") + " · coordenadas " + camp.posX.ToString("0", CultureInfo.InvariantCulture) + ", " + camp.posY.ToString("0", CultureInfo.InvariantCulture));
            var units = detail.army?.units;
            SetLabel(_campArmy, units == null ? "Defensas no disponibles." : "Defensas · Guerreros " + units.WARRIOR + " · Arqueros " + units.ARCHER + " · Caballería " + units.CAVALRY + " · Asedio " + units.SIEGE + " · poder " + (detail.army?.power ?? 0).ToString("N0", CultureInfo.InvariantCulture));
            var reward = detail.estimatedReward;
            SetLabel(_campReward, reward == null ? "Recompensa no disponible." : "Recompensa estimada · Oro " + reward.gold.ToString("N0", CultureInfo.InvariantCulture) + " · Madera " + reward.wood.ToString("N0", CultureInfo.InvariantCulture) + " · Piedra " + reward.stone.ToString("N0", CultureInfo.InvariantCulture) + " · Alimento " + reward.food.ToString("N0", CultureInfo.InvariantCulture));
            var active = string.Equals(camp.status, "ACTIVE", StringComparison.OrdinalIgnoreCase);
            _campAttackButton?.SetEnabled(active && !_requestPending);
            _campScoutButton?.SetEnabled(active && !_requestPending);
        }

        private void RenderRallies(RallySnapshotDto[] rallies)
        {
            var selectedId = SelectedRally()?.id;
            _rallies.Clear();
            _rallyLabels.Clear();
            foreach (var rally in rallies ?? Array.Empty<RallySnapshotDto>())
            {
                if (rally == null || string.IsNullOrWhiteSpace(rally.id) || !string.Equals(rally.status, "OPEN", StringComparison.OrdinalIgnoreCase)) continue;
                _rallies.Add(rally);
                var target = RallyTargetName(rally);
                var participants = rally.participants?.Length ?? 0;
                _rallyLabels.Add(target + " · " + participants + " participantes · sale " + FormatTime(rally.launchAt));
            }
            if (_rallyPicker != null)
            {
                _rallyPicker.choices = new List<string>(_rallyLabels);
                if (_rallies.Count == 0) _rallyPicker.SetValueWithoutNotify("");
                else
                {
                    var index = _rallies.FindIndex(item => item.id == selectedId);
                    _rallyPicker.index = index >= 0 ? index : 0;
                }
            }
            UpdateRallySummary();
        }

        private void UpdateRallySummary()
        {
            var rally = SelectedRally();
            if (rally == null)
            {
                SetLabel(_rallySummary, _rallies.Count == 0
                    ? "No hay rallies abiertos de tu alianza. Podés crear uno para el objetivo seleccionado."
                    : "Seleccioná un rally abierto.");
                UpdateRallyActions();
                return;
            }
            var joined = HasJoinedRally(rally);
            SetLabel(_rallySummary, (rally.targetCampId != null ? "Campamento" : "Ciudad") + " · " + RallyTargetName(rally) +
                " · " + (rally.participants?.Length ?? 0) + " participantes · lanzamiento " + FormatTime(rally.launchAt) +
                (joined ? " · tu ciudad ya participa" : ""));
            UpdateRallyActions();
        }

        private void UpdateRallyActions()
        {
            UpdateRallyActions(true);
        }

        private void UpdateRallyActions(bool enabled)
        {
            enabled = enabled && !_requestPending;
            var hasTarget = _selectedCamp != null || SelectedTarget() != null;
            var rally = SelectedRally();
            _rallyCreateButton?.SetEnabled(enabled && hasTarget);
            _rallyJoinButton?.SetEnabled(enabled && rally != null && !HasJoinedRally(rally));
            _rallyCancelButton?.SetEnabled(enabled && rally != null && rally.createdByCityId == _city?.id);
        }

        private bool HasJoinedRally(RallySnapshotDto rally)
        {
            if (rally?.participants == null || string.IsNullOrWhiteSpace(_city?.id)) return false;
            foreach (var participant in rally.participants)
                if (participant != null && participant.cityId == _city.id) return true;
            return false;
        }

        private RallySnapshotDto SelectedRally()
        {
            if (_rallyPicker == null || _rallyPicker.index < 0 || _rallyPicker.index >= _rallies.Count) return null;
            return _rallies[_rallyPicker.index];
        }

        private string RallyTargetName(RallySnapshotDto rally)
        {
            if (rally == null) return "objetivo";
            if (!string.IsNullOrWhiteSpace(rally.targetCityId))
            {
                var city = _targets.Find(item => item.id == rally.targetCityId);
                return city != null ? city.name : "Ciudad " + ShortId(rally.targetCityId);
            }
            if (!string.IsNullOrWhiteSpace(rally.targetCampId))
                return _selectedCamp != null && _selectedCamp.id == rally.targetCampId ? _selectedCamp.name : "Campamento " + ShortId(rally.targetCampId);
            return "objetivo desconocido";
        }

        private static string ShortId(string value) => string.IsNullOrWhiteSpace(value) ? "—" : value.Substring(Math.Max(0, value.Length - 6));

        private void CreateRally()
        {
            if (_requestPending || _city == null) return;
            var minutes = Mathf.Clamp(_rallyMinutes?.value ?? 30, 5, 120);
            if (_rallyMinutes != null) _rallyMinutes.SetValueWithoutNotify(minutes);
            if (_selectedCamp != null)
            {
                var request = new CreateCampRallyRequestDto { cityId = _city.id, targetCampId = _selectedCamp.id, minutesUntilLaunch = minutes };
                Submit("/rally", JsonUtility.ToJson(request), "Rally de alianza creado para el campamento; esperará su hora de lanzamiento.");
                return;
            }
            var target = SelectedTarget();
            if (target == null) { SetStatus("Seleccioná una ciudad del mismo mundo para el rally.", true); return; }
            var cityRequest = new CreateCityRallyRequestDto { cityId = _city.id, targetCityId = target.id, minutesUntilLaunch = minutes };
            Submit("/rally", JsonUtility.ToJson(cityRequest), "Rally de alianza creado para la ciudad; esperará su hora de lanzamiento.");
        }

        private void JoinSelectedRally()
        {
            if (_requestPending || _city == null) return;
            var rally = SelectedRally();
            if (rally == null) { SetStatus("Seleccioná un rally abierto de tu alianza.", true); return; }
            if (HasJoinedRally(rally)) { SetStatus("Tu ciudad ya participa en este rally.", true); return; }
            var units = new List<AttackUnitRequestDto>();
            foreach (var pair in _attackFields)
            {
                var count = pair.Value != null ? pair.Value.value : 0;
                if (count <= 0) continue;
                if (!_ownedByType.TryGetValue(pair.Key, out var available) || count > available)
                {
                    SetStatus("La cantidad supera las tropas disponibles.", true);
                    return;
                }
                units.Add(new AttackUnitRequestDto { type = pair.Key, count = count });
            }
            if (units.Count == 0) { SetStatus("Elegí al menos una unidad en Fuerza de ataque para unirte.", true); return; }
            var request = new JoinRallyRequestDto { cityId = _city.id, units = units.ToArray() };
            Submit("/rally/" + Uri.EscapeDataString(rally.id) + "/join", JsonUtility.ToJson(request), "Tu ciudad se unió al rally; el envío se resolverá al lanzamiento.");
        }

        private void CancelSelectedRally()
        {
            var rally = SelectedRally();
            if (rally == null || rally.createdByCityId != _city?.id)
            {
                SetStatus("Solo la ciudad creadora puede cancelar este rally.", true);
                return;
            }
            var path = "/rally/" + Uri.EscapeDataString(rally.id) + "/cancel?worldId=" + Uri.EscapeDataString(_city.worldId ?? "");
            Submit(path, "{}", "Rally cancelado.");
        }

        private void RebuildUnitRoster()
        {
            _ownedByType.Clear();
            _attackFields.Clear();
            _unitList?.Clear();
            if (_city?.units == null || _unitList == null || _unitTemplate == null) return;
            foreach (var type in UnitTypes)
            {
                var owned = 0;
                foreach (var unit in _city.units) if (unit != null && unit.type == type) owned += Mathf.Max(0, unit.count);
                if (owned <= 0) continue;
                _ownedByType[type] = owned;
                var tree = _unitTemplate.Instantiate();
                var option = tree.Q<VisualElement>(className: "military-unit-option");
                var name = option?.Q<Label>("unit-name");
                var available = option?.Q<Label>("unit-available");
                var field = option?.Q<IntegerField>("unit-count");
                if (name != null) name.text = UnitName(type);
                if (available != null) available.text = "Disponibles · " + owned.ToString("N0", CultureInfo.InvariantCulture);
                if (field != null)
                {
                    field.value = 0;
                    field.RegisterValueChangedCallback(evt =>
                    {
                        var maximum = _ownedByType.TryGetValue(type, out var current) ? current : 0;
                        var clamped = Mathf.Clamp(evt.newValue, 0, maximum);
                        if (clamped != evt.newValue) field.SetValueWithoutNotify(clamped);
                    });
                    _attackFields[type] = field;
                }
                _unitList.Add(tree);
            }
            if (_ownedByType.Count == 0) SetListMessage(_unitList, "No hay tropas disponibles para enviar.");
        }

        private void SendAttack()
        {
            if (_requestPending) return;
            var target = SelectedTarget();
            if (target == null) { SetStatus("Seleccioná una ciudad enemiga del mundo activo.", true); return; }
            var units = new List<AttackUnitRequestDto>();
            foreach (var pair in _attackFields)
            {
                var count = pair.Value != null ? pair.Value.value : 0;
                if (count < 0 || count > _ownedByType[pair.Key]) { SetStatus("La cantidad supera las tropas disponibles.", true); return; }
                if (count > 0) units.Add(new AttackUnitRequestDto { type = pair.Key, count = count });
            }
            if (units.Count == 0) { SetStatus("Elegí al menos una unidad para enviar.", true); return; }
            var request = new AttackRequestDto { targetCityId = target.id, units = units.ToArray() };
            Submit("/city/" + Uri.EscapeDataString(_city.id) + "/attack", JsonUtility.ToJson(request), "Ataque enviado. Las tropas y la marcha ya figuran como operación activa.");
        }

        private void Scout()
        {
            var target = SelectedTarget();
            if (target == null) { SetStatus("Seleccioná una ciudad para reconocer.", true); return; }
            var request = new ScoutRequestDto { cityId = _city.id, targetType = "CITY", targetId = target.id };
            Submit("/world/scout", JsonUtility.ToJson(request), "Reconocimiento completado. El informe se consulta en Informes.");
        }

        private void AttackSelectedCamp()
        {
            if (_requestPending || _selectedCamp == null || _city == null) return;
            var units = new List<AttackUnitRequestDto>();
            foreach (var type in new[] { "WARRIOR", "ARCHER", "CAVALRY", "SIEGE", "SPY" })
            {
                if (!_attackFields.TryGetValue(type, out var field) || field == null || field.value <= 0) continue;
                var available = _ownedByType.TryGetValue(type, out var count) ? count : 0;
                if (field.value > available) { SetStatus("La cantidad de " + UnitName(type) + " supera las tropas disponibles.", true); return; }
                units.Add(new AttackUnitRequestDto { type = type, count = field.value });
            }
            if (units.Count == 0)
            {
                SetStatus("Para atacar un campamento, elegí guerreros, arqueros, caballería, asedio o espías.", true);
                return;
            }
            var campId = _selectedCamp.id;
            var request = new BarbarianAttackRequestDto { cityId = _city.id, units = units.ToArray() };
            Submit("/world/barbarians/" + Uri.EscapeDataString(campId) + "/attack", JsonUtility.ToJson(request), "Marcha enviada al campamento. El resultado se conocerá al regresar.");
        }

        private void ScoutSelectedCamp()
        {
            if (_selectedCamp == null || _city == null) return;
            var request = new ScoutRequestDto { cityId = _city.id, targetType = "BARBARIAN_CAMP", targetId = _selectedCamp.id };
            Submit("/world/scout", JsonUtility.ToJson(request), "Reconocimiento del campamento solicitado. El informe se consulta en Informes.");
        }

        private void SendSpy()
        {
            var target = SelectedTarget();
            if (target == null) { SetStatus("Seleccioná una ciudad para enviar un espía.", true); return; }
            var request = new SendSpyRequestDto { spyCityId = _city.id, targetCityId = target.id };
            Submit("/espionage/send", JsonUtility.ToJson(request), "Espía en camino. La misión se resolverá al llegar al objetivo.");
        }

        private void Submit(string path, string body, string successMessage)
        {
            if (_requestPending || _city == null) return;
            _requestPending = true;
            SetButtonsEnabled(false);
            SetStatus("Preparando la marcha…", false);
            var cityId = _city.id;
            var generation = _identityGeneration;
            _api.PostJson(path, body, response =>
            {
                if (!IsCurrent(generation, cityId)) return;
                _requestPending = false;
                SetButtonsEnabled(true);
                if (!response.IsSuccess)
                {
                    var message = ErrorText(response);
                    SetStatus(message, true);
                    _globalStatus?.Invoke(message, true);
                    return;
                }
                if (path.IndexOf("/attack", StringComparison.OrdinalIgnoreCase) >= 0 || path.IndexOf("/barbarians/", StringComparison.OrdinalIgnoreCase) >= 0)
                    EtheriaAudioManager.Instance?.PlayCombatCue();
                SetStatus(successMessage, false);
                _globalStatus?.Invoke(successMessage, false);
                _actionCompleted?.Invoke();
            });
        }

        private PublicCityDto SelectedTarget()
        {
            if (_targetPicker == null || _targetPicker.index < 0 || _targetPicker.index >= _targets.Count) return null;
            return _targets[_targetPicker.index];
        }

        private void UpdateTargetMeta()
        {
            var target = SelectedTarget();
            if (_targetMeta != null)
                _targetMeta.text = target == null
                    ? "No hay una ciudad enemiga seleccionada."
                    : string.Format(CultureInfo.InvariantCulture, "Coordenadas {0:0}, {1:0} · poder {2:N0} · mundo activo.", target.posX, target.posY, target.power);
            UpdateRallyActions();
        }

        private void RenderBattles(ActiveBattleDto[] battles)
        {
            _battleList?.Clear();
            var count = 0;
            foreach (var battle in battles)
            {
                if (battle == null) continue;
                count++;
                var outgoing = battle.attackerCityId == _city?.id;
                var isBarbarian = battle.isBarbarian || !string.IsNullOrWhiteSpace(battle.targetCampId);
                var otherCityId = outgoing ? battle.defenderCityId : battle.attackerCityId;
                var otherCity = _targets.Find(item => item.id == otherCityId);
                var target = isBarbarian ? "campamento bárbaro" : (outgoing ? "hacia " : "desde ") + (otherCity?.name ?? "otra ciudad");
                AddOperation(_battleList, (outgoing ? "Marcha saliente" : "Marcha entrante") + " · " + target,
                    StatusName(battle.status) + " · llegada " + FormatTime(battle.arrivesAt));
            }
            if (count == 0) SetListMessage(_battleList, "No hay ataques ni regresos activos.");
            SetLabel(_battleCount, count.ToString(CultureInfo.InvariantCulture));
        }

        private void RenderSpyMissions(EspionageMissionDto[] missions)
        {
            _spyList?.Clear();
            var count = 0;
            foreach (var mission in missions)
            {
                if (mission == null) continue;
                count++;
                var target = _targets.Find(item => item.id == mission.targetCityId);
                AddOperation(_spyList, "Espía · " + (target?.name ?? "ciudad objetivo"),
                    StatusName(mission.status) + " · llegada " + FormatTime(mission.arrivesAt));
            }
            if (count == 0) SetListMessage(_spyList, "No hay misiones de espionaje recientes.");
            SetLabel(_spyCount, count.ToString(CultureInfo.InvariantCulture));
        }

        private void AddOperation(VisualElement list, string title, string meta)
        {
            if (list == null || _operationTemplate == null) return;
            var tree = _operationTemplate.Instantiate();
            var option = tree.Q<VisualElement>(className: "military-operation-option");
            SetLabel(option?.Q<Label>("operation-title"), title);
            SetLabel(option?.Q<Label>("operation-meta"), meta);
            list.Add(tree);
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

        private static string StatusName(string status)
        {
            switch ((status ?? "").ToUpperInvariant())
            {
                case "MARCHING":
                case "TRAVELING": return "En camino";
                case "RETURNING": return "Regresando";
                case "CAUGHT": return "Espía capturado";
                case "RESOLVED":
                case "DONE": return "Completado";
                default: return string.IsNullOrWhiteSpace(status) ? "Estado desconocido" : status;
            }
        }

        private static string FormatTime(string value)
        {
            if (DateTime.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var time))
                return time.ToLocalTime().ToString("HH:mm", CultureInfo.CurrentCulture);
            return "—";
        }

        private static string ErrorText(ApiResponse response)
        {
            if (response == null) return "No pudimos conectar. Revisá tu conexión e intentá de nuevo.";
            return "No se pudo completar la operación. Revisá los datos e intentá de nuevo.";
        }

        private bool IsCurrent(int generation, string cityId) => generation == _identityGeneration && _city != null && _city.id == cityId;
        private void SetButtonsEnabled(bool enabled)
        {
            var cityTarget = SelectedTarget() != null;
            _attackButton?.SetEnabled(enabled && cityTarget);
            _scoutButton?.SetEnabled(enabled && cityTarget);
            _spyButton?.SetEnabled(enabled && cityTarget);
            _campAttackButton?.SetEnabled(enabled && _selectedCamp != null);
            _campScoutButton?.SetEnabled(enabled && _selectedCamp != null);
            UpdateRallyActions(enabled);
        }
        private void SetStatus(string message, bool error) { if (_status != null) _status.text = message; if (error) _status?.AddToClassList("status-error"); else _status?.RemoveFromClassList("status-error"); }
        private static void SetLabel(Label label, string value) { if (label != null) label.text = value ?? ""; }
        private static void SetListMessage(VisualElement list, string message)
        {
            if (list == null) return;
            list.Clear();
            var label = new Label(message); label.AddToClassList("military-empty"); list.Add(label);
        }
        private static void Show(VisualElement element) { if (element == null) return; element.RemoveFromClassList("hidden"); element.style.display = DisplayStyle.Flex; }
        private static void Hide(VisualElement element) { if (element == null) return; element.AddToClassList("hidden"); element.style.display = DisplayStyle.None; }

        [Serializable] private sealed class MilitaryErrorDto { public string error; public string code; }
    }
}
