using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Features.Village;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Alliance
{
    /// <summary>World-scoped alliance presentation and mutations. Permissions and game rules remain server-authoritative.</summary>
    public sealed class AllianceController : MonoBehaviour
    {
        private static readonly string[] ResourceCodes = { "gold", "wood", "stone", "food", "gems" };
        private static readonly string[] ResourceNames = { "Oro", "Madera", "Piedra", "Alimento", "Gemas" };
        private static readonly string[] Roles = { "MEMBER", "OFFICER", "DIPLOMAT" };
        private static readonly string[] HeraldryShapes = { "heater", "round", "kite", "banner" };
        private static readonly string[] HeraldryPatterns = { "solid", "diagonal", "perPale", "perFess", "quartered", "chevron" };
        private static readonly string[] HeraldrySymbols = { "wolf", "eagle", "dragon", "castle", "sword", "crown", "axe", "tree", "star" };

        private EtheriaApiClient _api;
        private VisualElement _root, _modal, _gatePanel, _browser, _memberView, _editSection, _peaceControls;
        private VisualElement _allianceList, _memberList, _treatyList, _objectiveList, _effectList, _eventList;
        private TextField _createName, _createTag, _editIntro, _editForum, _heraldryPrimary, _heraldrySecondary;
        private DropdownField _heraldryShape, _heraldryPattern, _heraldrySymbol, _peaceTarget;
        private IntegerField _peaceHours;
        private Label _status, _gateCopy, _identity, _meta, _publicIntro, _heraldrySummary, _memberCount;
        private Button _createButton, _savePresentationButton, _saveHeraldryButton, _proposePeaceButton, _leaveButton, _disbandButton;
        private Action<string, bool> _globalStatus;
        private Action _modalChanged, _actionCompleted;
        private CitySnapshotDto _city;
        private string _userId = "";
        private bool _isOpen, _mutationPending, _confirmDisband;
        private int _identityGeneration, _refreshGeneration;
        private AllianceDashboardDto _dashboard;
        private readonly List<AllianceDto> _alliances = new List<AllianceDto>();
        private readonly List<string> _peaceTargetIds = new List<string>();

        public bool IsOpen => _isOpen;

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> globalStatus, Action modalChanged, Action actionCompleted)
        {
            _api = api;
            _root = root;
            _globalStatus = globalStatus;
            _modalChanged = modalChanged;
            _actionCompleted = actionCompleted;
            _modal = root?.Q<VisualElement>("alliance-modal");
            _gatePanel = root?.Q<VisualElement>("alliance-gate-panel");
            _browser = root?.Q<VisualElement>("alliance-browser");
            _memberView = root?.Q<VisualElement>("alliance-member-view");
            _editSection = root?.Q<VisualElement>("alliance-edit-section");
            _peaceControls = root?.Q<VisualElement>("alliance-peace-controls");
            _allianceList = root?.Q<VisualElement>("alliance-list");
            _memberList = root?.Q<VisualElement>("alliance-member-list");
            _treatyList = root?.Q<VisualElement>("alliance-treaty-list");
            _objectiveList = root?.Q<VisualElement>("alliance-objective-list");
            _effectList = root?.Q<VisualElement>("alliance-effect-list");
            _eventList = root?.Q<VisualElement>("alliance-event-list");
            _createName = root?.Q<TextField>("alliance-create-name");
            _createTag = root?.Q<TextField>("alliance-create-tag");
            _editIntro = root?.Q<TextField>("alliance-edit-intro");
            _editForum = root?.Q<TextField>("alliance-edit-forum");
            _heraldryPrimary = root?.Q<TextField>("alliance-heraldry-primary");
            _heraldrySecondary = root?.Q<TextField>("alliance-heraldry-secondary");
            _heraldryShape = root?.Q<DropdownField>("alliance-heraldry-shape");
            _heraldryPattern = root?.Q<DropdownField>("alliance-heraldry-pattern");
            _heraldrySymbol = root?.Q<DropdownField>("alliance-heraldry-symbol");
            _peaceTarget = root?.Q<DropdownField>("alliance-peace-target");
            _peaceHours = root?.Q<IntegerField>("alliance-peace-hours");
            _status = root?.Q<Label>("alliance-status");
            _gateCopy = root?.Q<Label>("alliance-gate-copy");
            _identity = root?.Q<Label>("alliance-identity");
            _meta = root?.Q<Label>("alliance-meta");
            _publicIntro = root?.Q<Label>("alliance-public-intro");
            _heraldrySummary = root?.Q<Label>("alliance-heraldry");
            _memberCount = root?.Q<Label>("alliance-member-count");
            _createButton = root?.Q<Button>("alliance-create");
            _savePresentationButton = root?.Q<Button>("alliance-save-presentation");
            _saveHeraldryButton = root?.Q<Button>("alliance-save-heraldry");
            _proposePeaceButton = root?.Q<Button>("alliance-propose-peace");
            _leaveButton = root?.Q<Button>("alliance-leave");
            _disbandButton = root?.Q<Button>("alliance-disband");

            SetChoices(_heraldryShape, HeraldryShapes);
            SetChoices(_heraldryPattern, HeraldryPatterns);
            SetChoices(_heraldrySymbol, HeraldrySymbols);
            root?.Q<Button>("alliance-refresh")?.RegisterCallback<ClickEvent>(_ => Refresh());
            root?.Q<Button>("close-alliance-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            _createButton?.RegisterCallback<ClickEvent>(_ => CreateAlliance());
            _savePresentationButton?.RegisterCallback<ClickEvent>(_ => SavePresentation());
            _saveHeraldryButton?.RegisterCallback<ClickEvent>(_ => SaveHeraldry());
            _proposePeaceButton?.RegisterCallback<ClickEvent>(_ => ProposePeace());
            _leaveButton?.RegisterCallback<ClickEvent>(_ => Submit("/alliances/me/leave?worldId=" + WorldQuery(), "POST", "{}", "Abandonaste la alianza."));
            _disbandButton?.RegisterCallback<ClickEvent>(_ => Disband());
            Hide(_modal);
        }

        public void Configure(CitySnapshotDto city, string userId)
        {
            var changed = _city?.id != (city?.id ?? "") || _city?.worldId != (city?.worldId ?? "") || _userId != (userId ?? "");
            if (changed)
            {
                _identityGeneration++;
                _refreshGeneration++;
                _mutationPending = false;
                _confirmDisband = false;
                _dashboard = null;
                _alliances.Clear();
            }
            _city = city;
            _userId = userId ?? "";
            if (_isOpen && changed) Refresh();
        }

        public void Open()
        {
            if (_city == null || string.IsNullOrWhiteSpace(_city.id) || string.IsNullOrWhiteSpace(_city.worldId))
            {
                _globalStatus?.Invoke("Primero hay que cargar una ciudad y un mundo para abrir la alianza.", true);
                return;
            }
            _isOpen = true;
            Show(_modal);
            _modalChanged?.Invoke();
            Refresh();
        }

        public void Close()
        {
            _isOpen = false;
            _confirmDisband = false;
            Hide(_modal);
            _modalChanged?.Invoke();
        }

        public void ResetSession()
        {
            _identityGeneration++;
            _refreshGeneration++;
            _city = null;
            _userId = "";
            _dashboard = null;
            _mutationPending = false;
            _confirmDisband = false;
            _alliances.Clear();
            _peaceTargetIds.Clear();
            _allianceList?.Clear(); _memberList?.Clear(); _treatyList?.Clear(); _objectiveList?.Clear(); _effectList?.Clear(); _eventList?.Clear();
            Close();
        }

        private void Refresh()
        {
            if (!_isOpen || _city == null || _api == null) return;
            SetStatus("Consultando las alianzas del mundo activo…", false);
            var cityId = _city.id;
            var identity = _identityGeneration;
            var refresh = ++_refreshGeneration;
            _api.Get("/alliances/me?worldId=" + Uri.EscapeDataString(_city.worldId), response =>
            {
                if (!IsCurrent(identity, refresh, cityId)) return;
                if (!response.IsSuccess)
                {
                    SetStatus(ErrorText(response, "No se pudo cargar la alianza."), true);
                    return;
                }
                try
                {
                    _dashboard = JsonUtility.FromJson<AllianceDashboardDto>(response.Body);
                    if (_dashboard == null) throw new FormatException("Respuesta vacía.");
                    _alliances.Clear();
                    if (_dashboard.alliances != null) foreach (var item in _dashboard.alliances) if (item != null) _alliances.Add(item);
                    RenderDashboard();
                }
                catch (Exception exception)
                {
                    Debug.LogException(exception);
                    SetStatus("No se pudo mostrar la alianza. Volvé a intentarlo.", true);
                }
            });
        }

        private void RenderDashboard()
        {
            var gate = _dashboard?.gate;
            var allowed = gate != null && gate.allowed;
            var membership = _dashboard?.membership;
            Show(_gatePanel);
            SetLabel(_gateCopy, allowed ? "Centro de Alianzas habilitado en este mundo." : (gate?.reason ?? "Necesitás un Centro de Alianzas de nivel 5."));
            _createButton?.SetEnabled(allowed && !_mutationPending);
            if (membership == null)
            {
                Hide(_memberView);
                Show(_browser);
                SetStatus(allowed ? "No pertenecés a una alianza. Podés fundar una o unirte a una de este mundo." : "Las acciones de alianza todavía no están disponibles para tu ciudad.", !allowed);
                RenderAllianceBrowser(allowed);
                return;
            }

            Hide(_browser);
            Show(_memberView);
            RenderMembership(membership, allowed);
            SetStatus("Mundo " + (_city?.worldId ?? "—") + " · " + RoleName(membership.role), false);
        }

        private void RenderAllianceBrowser(bool allowed)
        {
            if (_allianceList == null) return;
            _allianceList.Clear();
            foreach (var alliance in _alliances)
            {
                var row = NewRow("alliance-browser-row");
                var copy = NewColumn("alliance-row-copy");
                copy.Add(new Label("[" + Safe(alliance.tag, "—") + "] " + Safe(alliance.name, "Alianza")) { name = "alliance-row-title" });
                copy.Add(new Label("Honor " + alliance.honorScore.ToString("N0", CultureInfo.CurrentCulture) + " · tratados " + alliance.treatiesSigned.ToString(CultureInfo.CurrentCulture)) { name = "alliance-row-meta" });
                row.Add(copy);
                var join = new Button { text = "Unirse" };
                join.AddToClassList("alliance-row-button");
                join.SetEnabled(allowed && !_mutationPending);
                var id = alliance.id;
                join.clicked += () => Submit("/alliances/" + Uri.EscapeDataString(id) + "/join?worldId=" + WorldQuery(), "POST", "{}", "Te uniste a la alianza.");
                row.Add(join);
                _allianceList.Add(row);
            }
            if (_alliances.Count == 0) AddEmpty(_allianceList, "Todavía no hay alianzas fundadas en este mundo.");
        }

        private void RenderMembership(AllianceMembershipDto membership, bool allowed)
        {
            var alliance = membership?.alliance;
            if (alliance == null)
            {
                SetStatus("Tu membresía no incluye los datos de la alianza. Actualizá para volver a consultar.", true);
                return;
            }
            var role = membership.role ?? "MEMBER";
            SetLabel(_identity, "[" + Safe(alliance.tag, "—") + "] " + Safe(alliance.name, "Alianza"));
            SetLabel(_meta, RoleName(role) + " · Honor " + alliance.honorScore.ToString("N0", CultureInfo.CurrentCulture) + " · Tratados firmados " + alliance.treatiesSigned + " · rotos " + alliance.treatiesBroken);
            SetLabel(_publicIntro, string.IsNullOrWhiteSpace(alliance.publicIntro) ? "La alianza aún no publicó una presentación." : alliance.publicIntro);
            SetLabel(_heraldrySummary, FormatHeraldry(alliance.heraldry));

            var canEdit = role == "LEADER" || role == "OFFICER";
            var canManage = role == "LEADER" || role == "OFFICER" || role == "DIPLOMAT";
            ShowIf(_editSection, canEdit);
            if (canEdit)
            {
                SetField(_editIntro, alliance.publicIntro ?? "");
                SetField(_editForum, alliance.forumText ?? "");
                FillHeraldry(alliance.heraldry);
            }
            RenderMembers(membership, role);
            RenderDiplomacy(membership, canManage);
            RenderObjectives(allowed);
            RenderEffects();
            RenderEvents();
            _leaveButton?.SetEnabled(!_mutationPending);
            ShowIf(_disbandButton, role == "LEADER");
            if (_disbandButton != null) _disbandButton.text = _confirmDisband ? "Confirmar disolución" : "Disolver alianza";
        }

        private void RenderMembers(AllianceMembershipDto membership, string role)
        {
            if (_memberList == null) return;
            _memberList.Clear();
            var members = _dashboard?.members ?? Array.Empty<AllianceMemberDto>();
            SetLabel(_memberCount, members.Length.ToString(CultureInfo.CurrentCulture));
            foreach (var member in members)
            {
                if (member == null) continue;
                var isSelf = member.id == membership.id;
                var row = NewColumn("alliance-member-row");
                row.Add(new Label("Jugador " + ShortId(member.userId) + " · " + RoleName(member.role)) { name = "alliance-row-title" });
                if (!isSelf && member.role != "LEADER" && role == "LEADER")
                {
                    var controls = NewRow("alliance-member-controls");
                    var rolePicker = new DropdownField { choices = new List<string> { "Miembro", "Oficial", "Diplomático" } };
                    rolePicker.index = Array.IndexOf(Roles, member.role);
                    if (rolePicker.index < 0) rolePicker.index = 0;
                    rolePicker.AddToClassList("alliance-field");
                    controls.Add(rolePicker);
                    var memberId = member.id;
                    var roleButton = new Button(() =>
                    {
                        var index = rolePicker.index;
                        if (index >= 0 && index < Roles.Length) Submit("/alliances/members/" + Uri.EscapeDataString(memberId) + "/role?worldId=" + WorldQuery(), "PATCH", JsonUtility.ToJson(new AllianceRoleRequestDto { role = Roles[index] }), "Rol de miembro actualizado.");
                    }) { text = "Aplicar" };
                    roleButton.AddToClassList("alliance-row-button");
                    controls.Add(roleButton);
                    var transfer = new Button(() => Submit("/alliances/members/" + Uri.EscapeDataString(memberId) + "/transfer?worldId=" + WorldQuery(), "POST", "{}", "Liderazgo transferido.")) { text = "Transferir" };
                    transfer.AddToClassList("alliance-row-button");
                    controls.Add(transfer);
                    row.Add(controls);
                }
                var mayKick = !isSelf && member.role != "LEADER" && (role == "LEADER" || (role == "OFFICER" && member.role == "MEMBER"));
                if (mayKick)
                {
                    var memberId = member.id;
                    var kick = new Button(() => Submit("/alliances/members/" + Uri.EscapeDataString(memberId) + "/kick?worldId=" + WorldQuery(), "POST", "{}", "Integrante expulsado.")) { text = "Expulsar" };
                    kick.AddToClassList("alliance-row-button");
                    row.Add(kick);
                }
                _memberList.Add(row);
            }
            if (members.Length == 0) AddEmpty(_memberList, "No hay datos de miembros para mostrar.");
        }

        private void RenderDiplomacy(AllianceMembershipDto membership, bool canManage)
        {
            ShowIf(_peaceControls, canManage);
            if (canManage)
            {
                _peaceTargetIds.Clear();
                var names = new List<string> { "Elegir alianza" };
                _peaceTargetIds.Add("");
                foreach (var alliance in _alliances)
                {
                    if (alliance == null || string.IsNullOrWhiteSpace(alliance.id) || alliance.id == membership.allianceId) continue;
                    names.Add("[" + Safe(alliance.tag, "—") + "] " + Safe(alliance.name, "Alianza"));
                    _peaceTargetIds.Add(alliance.id);
                }
                if (_peaceTarget != null) { _peaceTarget.choices = names; _peaceTarget.index = 0; }
                if (_peaceHours != null) _peaceHours.value = Mathf.Clamp(_peaceHours.value, 1, 168);
            }
            if (_treatyList == null) return;
            _treatyList.Clear();
            var diplomacy = _dashboard?.diplomacy ?? Array.Empty<AllianceDiplomacyDto>();
            foreach (var treaty in diplomacy)
            {
                if (treaty == null) continue;
                var otherId = treaty.allianceAId == membership.allianceId ? treaty.allianceBId : treaty.allianceAId;
                var other = FindAlliance(otherId);
                var name = other != null ? "[" + Safe(other.tag, "—") + "] " + Safe(other.name, "Alianza") : "Alianza " + ShortId(otherId);
                var status = TreatyName(treaty.status);
                var expires = string.IsNullOrWhiteSpace(treaty.expiresAt) ? "" : " · vence " + FormatDate(treaty.expiresAt);
                var row = NewRow("alliance-treaty-row");
                var label = new Label(name + " · " + status + expires) { name = "alliance-row-title" };
                label.AddToClassList("alliance-row-copy");
                row.Add(label);
                if (canManage && treaty.status == "PEACE")
                {
                    var treatyId = treaty.id;
                    var breakButton = new Button(() => Submit("/alliances/diplomacy/" + Uri.EscapeDataString(treatyId) + "/break?worldId=" + WorldQuery(), "POST", "{}", "Tratado cancelado.")) { text = "Romper" };
                    breakButton.AddToClassList("alliance-row-button");
                    row.Add(breakButton);
                }
                _treatyList.Add(row);
            }
            if (diplomacy.Length == 0) AddEmpty(_treatyList, "No hay tratados ni propuestas diplomáticas.");
        }

        private void RenderObjectives(bool allowed)
        {
            if (_objectiveList == null) return;
            _objectiveList.Clear();
            var objectives = _dashboard?.objectives ?? Array.Empty<AllianceObjectiveDto>();
            foreach (var objective in objectives)
            {
                if (objective == null) continue;
                var row = NewColumn("alliance-objective-row");
                row.Add(new Label(Safe(objective.title, "Objetivo")) { name = "alliance-row-title" });
                row.Add(new Label(Safe(objective.summary, "")) { name = "alliance-row-meta" });
                row.Add(new Label(FormatResourceProgress(objective.progress, objective.target) + " · " + Safe(objective.status, "ACTIVE")) { name = "alliance-row-meta" });
                if (objective.status == "ACTIVE")
                {
                    var amountRow = NewRow("alliance-contribution-row");
                    var fields = new LongField[ResourceCodes.Length];
                    for (var i = 0; i < fields.Length; i++)
                    {
                        fields[i] = new LongField(ResourceNames[i]) { value = 0 };
                        fields[i].AddToClassList("alliance-contribution-field");
                        amountRow.Add(fields[i]);
                    }
                    row.Add(amountRow);
                    var objectiveId = objective.id;
                    var contribute = new Button(() => Contribute(objectiveId, fields, allowed)) { text = "Aportar recursos" };
                    contribute.AddToClassList("alliance-row-button");
                    row.Add(contribute);
                }
                _objectiveList.Add(row);
            }
            if (objectives.Length == 0) AddEmpty(_objectiveList, "No hay objetivos compartidos activos.");
        }

        private void RenderEffects()
        {
            if (_effectList == null) return;
            _effectList.Clear();
            var effects = _dashboard?.effects ?? Array.Empty<AllianceEffectDto>();
            foreach (var effect in effects)
                if (effect != null) _effectList.Add(new Label(Safe(effect.reason, Safe(effect.type, "Efecto")) + " · " + (effect.value * 100f).ToString("+0.#;-0.#;0", CultureInfo.CurrentCulture) + "% · vence " + FormatDate(effect.expiresAt)) { name = "alliance-row-meta" });
            if (effects.Length == 0) AddEmpty(_effectList, "No hay efectos de alianza activos.");
        }

        private void RenderEvents()
        {
            if (_eventList == null) return;
            _eventList.Clear();
            var events = _dashboard?.events ?? Array.Empty<AllianceEventDto>();
            foreach (var item in events)
                if (item != null) _eventList.Add(new Label(FormatDate(item.createdAt) + " · " + Safe(item.message, "Evento de alianza")) { name = "alliance-row-meta" });
            if (events.Length == 0) AddEmpty(_eventList, "Todavía no hay eventos de alianza.");
        }

        private void CreateAlliance()
        {
            var name = (_createName?.value ?? "").Trim();
            var tag = (_createTag?.value ?? "").Trim().ToUpperInvariant();
            if (name.Length < 2 || name.Length > 32 || tag.Length < 2 || tag.Length > 6)
            {
                SetStatus("El nombre debe tener 2–32 caracteres y la etiqueta 2–6.", true);
                return;
            }
            Submit("/alliances?worldId=" + WorldQuery(), "POST", JsonUtility.ToJson(new AllianceCreateRequestDto { name = name, tag = tag }), "Alianza creada.");
        }

        private void SavePresentation()
        {
            var request = new AlliancePresentationRequestDto
            {
                publicIntro = Clip(_editIntro?.value, 600),
                forumText = Clip(_editForum?.value, 2400),
            };
            Submit("/alliances/me?worldId=" + WorldQuery(), "PATCH", JsonUtility.ToJson(request), "Presentación y foro guardados.");
        }

        private void SaveHeraldry()
        {
            var heraldry = new AllianceHeraldryDto
            {
                shape = ChoiceValue(_heraldryShape, HeraldryShapes, "heater"),
                pattern = ChoiceValue(_heraldryPattern, HeraldryPatterns, "solid"),
                symbol = ChoiceValue(_heraldrySymbol, HeraldrySymbols, "wolf"),
                primaryColor = NormalizeColor(_heraldryPrimary?.value, "#24472e"),
                secondaryColor = NormalizeColor(_heraldrySecondary?.value, "#be9a42"),
            };
            Submit("/alliances/me?worldId=" + WorldQuery(), "PATCH", JsonUtility.ToJson(new AllianceHeraldryRequestDto { heraldry = heraldry }), "Estandarte guardado.");
        }

        private void ProposePeace()
        {
            var index = _peaceTarget?.index ?? -1;
            if (index <= 0 || index >= _peaceTargetIds.Count)
            {
                SetStatus("Elegí otra alianza para proponer la paz.", true);
                return;
            }
            var hours = Mathf.Clamp(_peaceHours?.value ?? 24, 1, 168);
            Submit("/alliances/diplomacy/peace?worldId=" + WorldQuery(), "POST", JsonUtility.ToJson(new AlliancePeaceRequestDto { targetAllianceId = _peaceTargetIds[index], durationHours = hours }), "Propuesta o tratado de paz actualizado.");
        }

        private void Contribute(string objectiveId, LongField[] fields, bool allowed)
        {
            if (!allowed)
            {
                SetStatus("Tu ciudad todavía no puede realizar contribuciones de alianza.", true);
                return;
            }
            var resources = new AllianceResourcesDto();
            var total = 0L;
            for (var i = 0; i < ResourceCodes.Length; i++)
            {
                var amount = Math.Max(0L, fields != null && i < fields.Length && fields[i] != null ? fields[i].value : 0L);
                var available = CityResource(ResourceCodes[i]);
                if (amount > available)
                {
                    SetStatus("No tenés suficiente " + ResourceNames[i].ToLowerInvariant() + " para esa contribución.", true);
                    return;
                }
                SetResource(resources, ResourceCodes[i], amount);
                total += amount;
            }
            if (total < 1) { SetStatus("Elegí al menos un recurso para aportar.", true); return; }
            var payload = new AllianceContributionRequestDto { cityId = _city.id, resources = resources };
            Submit("/alliances/objectives/" + Uri.EscapeDataString(objectiveId) + "/contribute?worldId=" + WorldQuery(), "POST", JsonUtility.ToJson(payload), "Contribución enviada al objetivo.", true);
        }

        private void Disband()
        {
            if (!_confirmDisband)
            {
                _confirmDisband = true;
                if (_disbandButton != null) _disbandButton.text = "Confirmar disolución";
                SetStatus("La disolución elimina la membresía de todos. Pulsá de nuevo para confirmar.", true);
                return;
            }
            _confirmDisband = false;
            Submit("/alliances/me/disband?worldId=" + WorldQuery(), "POST", "{}", "Alianza disuelta.");
        }

        private void Submit(string path, string method, string body, string success, bool updateCity = false)
        {
            if (_mutationPending || !_isOpen || _city == null) return;
            _mutationPending = true;
            SetMutationControls(false);
            SetStatus("Procesando operación de alianza…", false);
            var identity = _identityGeneration;
            var cityId = _city.id;
            Action<ApiResponse> complete = response =>
            {
                if (identity != _identityGeneration || _city == null || _city.id != cityId) return;
                _mutationPending = false;
                SetMutationControls(true);
                if (!response.IsSuccess)
                {
                    var error = ErrorText(response, "No se pudo completar la operación. Intentá de nuevo.");
                    SetStatus(error, true);
                    _globalStatus?.Invoke(error, true);
                    return;
                }
                SetStatus(success, false);
                _globalStatus?.Invoke(success, false);
                if (updateCity) _actionCompleted?.Invoke();
                Refresh();
            };
            if (method == "PATCH") _api.PatchJson(path, body, complete);
            else _api.PostJson(path, body, complete);
        }

        private void SetMutationControls(bool enabled)
        {
            _createButton?.SetEnabled(enabled && _dashboard?.gate != null && _dashboard.gate.allowed);
            _savePresentationButton?.SetEnabled(enabled);
            _saveHeraldryButton?.SetEnabled(enabled);
            _proposePeaceButton?.SetEnabled(enabled);
            _leaveButton?.SetEnabled(enabled);
            if (_disbandButton != null) _disbandButton.SetEnabled(enabled);
        }

        private void FillHeraldry(AllianceHeraldryDto heraldry)
        {
            if (heraldry == null) heraldry = new AllianceHeraldryDto { shape = "heater", pattern = "solid", symbol = "wolf", primaryColor = "#24472e", secondaryColor = "#be9a42" };
            SelectChoice(_heraldryShape, HeraldryShapes, heraldry.shape);
            SelectChoice(_heraldryPattern, HeraldryPatterns, heraldry.pattern);
            SelectChoice(_heraldrySymbol, HeraldrySymbols, heraldry.symbol);
            SetField(_heraldryPrimary, heraldry.primaryColor ?? "#24472e");
            SetField(_heraldrySecondary, heraldry.secondaryColor ?? "#be9a42");
        }

        private AllianceDto FindAlliance(string id)
        {
            foreach (var alliance in _alliances) if (alliance != null && alliance.id == id) return alliance;
            return null;
        }

        private string WorldQuery() => Uri.EscapeDataString(_city?.worldId ?? "");
        private long CityResource(string name)
        {
            var balance = _city?.resources;
            if (balance == null) return 0L;
            switch (name) { case "gold": return balance.gold; case "wood": return balance.wood; case "stone": return balance.stone; case "food": return balance.food; case "gems": return balance.gems; default: return 0L; }
        }
        private bool IsCurrent(int identity, int refresh, string cityId) => _isOpen && identity == _identityGeneration && refresh == _refreshGeneration && _city != null && _city.id == cityId;
        private void SetStatus(string message, bool error) { SetLabel(_status, message); if (_status != null) _status.EnableInClassList("status-error", error); }
        private static void SetLabel(Label label, string value) { if (label != null) label.text = value ?? ""; }
        private static void SetField(TextField field, string value) { if (field != null) field.SetValueWithoutNotify(value ?? ""); }
        private static void SetResource(AllianceResourcesDto resources, string name, long value)
        {
            switch (name) { case "gold": resources.gold = value; break; case "wood": resources.wood = value; break; case "stone": resources.stone = value; break; case "food": resources.food = value; break; case "gems": resources.gems = value; break; }
        }
        private static VisualElement NewRow(string className) { var element = new VisualElement(); element.AddToClassList(className); return element; }
        private static VisualElement NewColumn(string className) { var element = new VisualElement(); element.AddToClassList(className); return element; }
        private static void AddEmpty(VisualElement list, string message) { if (list == null) return; var label = new Label(message); label.AddToClassList("alliance-empty"); list.Add(label); }
        private static void Show(VisualElement element) { if (element == null) return; element.RemoveFromClassList("hidden"); element.style.display = DisplayStyle.Flex; }
        private static void Hide(VisualElement element) { if (element == null) return; element.AddToClassList("hidden"); element.style.display = DisplayStyle.None; }
        private static void ShowIf(VisualElement element, bool show) { if (show) Show(element); else Hide(element); }
        private static void SetChoices(DropdownField field, string[] values) { if (field != null) field.choices = new List<string>(values); }
        private static void SelectChoice(DropdownField field, string[] values, string value) { if (field != null) { var index = Array.IndexOf(values, value); field.index = index < 0 ? 0 : index; } }
        private static string ChoiceValue(DropdownField field, string[] values, string fallback) { var index = field?.index ?? -1; return index >= 0 && index < values.Length ? values[index] : fallback; }
        private static string NormalizeColor(string value, string fallback)
        {
            var text = (value ?? "").Trim();
            if (!text.StartsWith("#", StringComparison.Ordinal)) text = "#" + text;
            if (text.Length != 7) return fallback;
            for (var i = 1; i < text.Length; i++) if (!Uri.IsHexDigit(text[i])) return fallback;
            return text;
        }
        private static string FormatHeraldry(AllianceHeraldryDto value) => value == null ? "Estandarte · forma heater · símbolo wolf" : "Estandarte · " + Safe(value.shape, "heater") + " · " + Safe(value.pattern, "solid") + " · " + Safe(value.symbol, "wolf") + " · " + Safe(value.primaryColor, "#24472e") + " / " + Safe(value.secondaryColor, "#be9a42");
        private static string FormatResourceProgress(AllianceResourcesDto progress, AllianceResourcesDto target)
        {
            progress = progress ?? new AllianceResourcesDto(); target = target ?? new AllianceResourcesDto();
            return "Oro " + progress.gold + "/" + target.gold + " · Madera " + progress.wood + "/" + target.wood + " · Piedra " + progress.stone + "/" + target.stone + " · Alimento " + progress.food + "/" + target.food;
        }
        private static string RoleName(string role) { switch (role) { case "LEADER": return "Líder"; case "OFFICER": return "Oficial"; case "DIPLOMAT": return "Diplomático"; case "RECRUIT": return "Recluta"; default: return "Miembro"; } }
        private static string TreatyName(string status) { switch (status) { case "PEACE": return "Paz"; case "PROPOSED": return "Propuesta"; case "BROKEN": return "Roto"; default: return status ?? "Estado desconocido"; } }
        private static string Safe(string value, string fallback) => string.IsNullOrWhiteSpace(value) ? fallback : value;
        private static string ShortId(string value) => string.IsNullOrWhiteSpace(value) ? "—" : value.Substring(0, Math.Min(8, value.Length));
        private static string Clip(string value, int length) { value = value ?? ""; return value.Length > length ? value.Substring(0, length) : value; }
        private static string FormatDate(string value)
        {
            if (DateTimeOffset.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var parsed)) return parsed.ToLocalTime().ToString("dd/MM HH:mm", CultureInfo.CurrentCulture);
            return "—";
        }
        private static string ErrorText(ApiResponse response, string fallback)
        {
            return fallback;
        }

        [Serializable] private sealed class AllianceErrorDto { public string error; }
    }
}
