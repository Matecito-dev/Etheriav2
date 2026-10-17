using System;
using System.Collections.Generic;
using System.Globalization;
using Etheria.Runtime.Features.Village;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Progression
{
    /// <summary>Progression UI backed by the existing authenticated API; quest state and rewards stay server authoritative.</summary>
    public sealed class ProgressionController : MonoBehaviour
    {
        private static readonly string[] RankingCategories = { "power", "military", "defense", "commerce", "pve", "development" };
        private static readonly string[] RankingNames = { "Poder", "Militar", "Defensa", "Comercio", "PvE", "Desarrollo" };

        private EtheriaApiClient _api;
        private VisualElement _modal, _missionsPage, _eventsPage, _rankingsPage, _achievementsPage;
        private VisualElement _questsList, _dailyQuestsList, _eventSchedule, _rankingList, _achievementList;
        private Label _status, _eventCurrent, _eventNext, _rankingSummary, _myRank;
        private DropdownField _rankingCategory;
        private CitySnapshotDto _city;
        private Action<string, bool> _globalStatus;
        private Action _modalChanged, _actionCompleted;
        private string _page = "missions";
        private bool _isOpen, _mutationPending;
        private int _generation;

        public bool IsOpen => _isOpen;

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> globalStatus, Action modalChanged, Action actionCompleted)
        {
            _api = api;
            _globalStatus = globalStatus;
            _modalChanged = modalChanged;
            _actionCompleted = actionCompleted;
            _modal = root?.Q<VisualElement>("progression-modal");
            _missionsPage = root?.Q<VisualElement>("progression-missions-page");
            _eventsPage = root?.Q<VisualElement>("progression-events-page");
            _rankingsPage = root?.Q<VisualElement>("progression-rankings-page");
            _achievementsPage = root?.Q<VisualElement>("progression-achievements-page");
            _questsList = root?.Q<VisualElement>("progression-quests-list");
            _dailyQuestsList = root?.Q<VisualElement>("progression-daily-list");
            _eventSchedule = root?.Q<VisualElement>("progression-event-schedule");
            _rankingList = root?.Q<VisualElement>("progression-ranking-list");
            _achievementList = root?.Q<VisualElement>("progression-achievement-list");
            _status = root?.Q<Label>("progression-status");
            _eventCurrent = root?.Q<Label>("progression-current-event");
            _eventNext = root?.Q<Label>("progression-next-event");
            _rankingSummary = root?.Q<Label>("progression-ranking-summary");
            _myRank = root?.Q<Label>("progression-my-rank");
            _rankingCategory = root?.Q<DropdownField>("progression-ranking-category");

            if (_rankingCategory != null)
            {
                _rankingCategory.choices = new List<string>(RankingNames);
                _rankingCategory.index = 0;
                _rankingCategory.RegisterValueChangedCallback(_ =>
                {
                    if (_isOpen && _page == "rankings") LoadRankings();
                });
            }

            root?.Q<Button>("close-progression-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            root?.Q<Button>("progression-refresh")?.RegisterCallback<ClickEvent>(_ => Refresh());
            root?.Q<Button>("progression-tab-missions")?.RegisterCallback<ClickEvent>(_ => SelectPage("missions"));
            root?.Q<Button>("progression-tab-events")?.RegisterCallback<ClickEvent>(_ => SelectPage("events"));
            root?.Q<Button>("progression-tab-rankings")?.RegisterCallback<ClickEvent>(_ => SelectPage("rankings"));
            root?.Q<Button>("progression-tab-achievements")?.RegisterCallback<ClickEvent>(_ => SelectPage("achievements"));
            Hide(_modal);
            SelectPage(_page);
        }

        public void Configure(CitySnapshotDto city)
        {
            var changed = _city?.id != (city?.id ?? "") || _city?.worldId != (city?.worldId ?? "");
            _city = city;
            if (changed)
            {
                _generation++;
                _mutationPending = false;
                ClearLists();
                if (_isOpen) Refresh();
            }
        }

        public void Open(string page)
        {
            if (_city == null || string.IsNullOrWhiteSpace(_city.id))
            {
                _globalStatus?.Invoke("Primero hay que cargar una ciudad para consultar el progreso.", true);
                return;
            }
            _isOpen = true;
            Show(_modal);
            _modalChanged?.Invoke();
            SelectPage(page);
        }

        public void Close()
        {
            _isOpen = false;
            _generation++;
            Hide(_modal);
            _modalChanged?.Invoke();
        }

        public void ResetSession()
        {
            _generation++;
            _city = null;
            _mutationPending = false;
            ClearLists();
            Close();
        }

        private void SelectPage(string page)
        {
            if (page != "events" && page != "rankings" && page != "achievements") page = "missions";
            _page = page;
            SetVisible(_missionsPage, page == "missions");
            SetVisible(_eventsPage, page == "events");
            SetVisible(_rankingsPage, page == "rankings");
            SetVisible(_achievementsPage, page == "achievements");
            SetTab("progression-tab-missions", page == "missions");
            SetTab("progression-tab-events", page == "events");
            SetTab("progression-tab-rankings", page == "rankings");
            SetTab("progression-tab-achievements", page == "achievements");
            if (_isOpen) Refresh();
        }

        private void Refresh()
        {
            if (!_isOpen) return;
            if (_page == "missions") LoadMissions();
            else if (_page == "events") LoadEvents();
            else if (_page == "rankings") LoadRankings();
            else LoadAchievements();
        }

        private void LoadMissions()
        {
            if (_city == null) return;
            var generation = ++_generation;
            SetStatus("Preparando tus misiones…", false);
            Clear(_questsList); Clear(_dailyQuestsList);
            var cityId = Uri.EscapeDataString(_city.id);
            _api.Get("/quests?cityId=" + cityId, response =>
            {
                if (!IsCurrent(generation)) return;
                if (!response.IsSuccess) { SetStatus("No se pudieron cargar las misiones. " + Describe(response), true); return; }
                try
                {
                    var data = JsonUtility.FromJson<QuestsResponseDto>(response.Body);
                    RenderQuests(_questsList, data?.quests, false);
                    SetStatus("Misiones del jugador · reclamar una recompensa actualiza el estado de la ciudad.", false);
                }
                catch (Exception exception) { Debug.LogException(exception); SetStatus("No se pudieron mostrar tus misiones. Volvé a intentarlo.", true); }
            });
            _api.Get("/daily-quests?cityId=" + cityId, response =>
            {
                if (!IsCurrent(generation)) return;
                if (!response.IsSuccess) { AddEmpty(_dailyQuestsList, "No se pudieron cargar las misiones diarias. " + Describe(response)); return; }
                try
                {
                    var data = JsonUtility.FromJson<DailyQuestsResponseDto>(response.Body);
                    RenderQuests(_dailyQuestsList, data?.quests, true);
                }
                catch (Exception exception) { AddEmpty(_dailyQuestsList, "Respuesta diaria inválida: " + exception.Message); }
            });
        }

        private void RenderQuests(VisualElement list, ProgressQuestDto[] quests, bool daily)
        {
            if (list == null) return;
            Clear(list);
            if (quests == null || quests.Length == 0) { AddEmpty(list, "No hay misiones disponibles."); return; }
            foreach (var quest in quests)
            {
                if (quest == null) continue;
                var card = NewColumn("progression-card");
                card.Add(new Label(QuestTitle(quest)) { name = "progression-card-title" });
                card.Add(new Label(QuestDescription(quest) + " · " + QuestStatus(quest.status)) { name = "progression-card-copy" });
                var target = Math.Max(1, quest.target);
                var progress = Mathf.Clamp(quest.progress, 0, target);
                card.Add(new Label("Progreso · " + progress.ToString("N0", CultureInfo.CurrentCulture) + "/" + target.ToString("N0", CultureInfo.CurrentCulture) + "   ·   Recompensa · " + FormatReward(quest.reward)) { name = "progression-card-meta" });
                if (string.Equals(quest.status, "CLAIMABLE", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrWhiteSpace(quest.id))
                {
                    var questId = quest.id;
                    var endpoint = daily ? "/daily-quests/" : "/quests/";
                    var claim = new Button(() => Claim(endpoint + Uri.EscapeDataString(questId) + "/claim")) { text = "Reclamar recompensa" };
                    claim.AddToClassList("progression-claim");
                    claim.SetEnabled(!_mutationPending);
                    card.Add(claim);
                }
                list.Add(card);
            }
        }

        private void Claim(string path)
        {
            if (_mutationPending || !_isOpen) return;
            _mutationPending = true;
            SetStatus("Aplicando la recompensa…", false);
            _api.PostJson(path, "{}", response =>
            {
                _mutationPending = false;
                if (!response.IsSuccess) { SetStatus("No se pudo reclamar la recompensa. " + Describe(response), true); return; }
                SetStatus("Recompensa reclamada. Actualizando la ciudad…", false);
                _actionCompleted?.Invoke();
                LoadMissions();
            });
        }

        private void LoadEvents()
        {
            var generation = ++_generation;
            SetStatus("Abriendo el calendario del reino…", false);
            Clear(_eventSchedule);
            _api.Get("/events/current", response =>
            {
                if (!IsCurrent(generation)) return;
                if (!response.IsSuccess) { SetStatus("No se pudo cargar el calendario. " + Describe(response), true); return; }
                try { RenderEvents(JsonUtility.FromJson<CurrentEventResponseDto>(response.Body)); }
                catch (Exception exception) { Debug.LogException(exception); SetStatus("No se pudo mostrar el calendario. Volvé a intentarlo.", true); }
            });
        }

        private void RenderEvents(CurrentEventResponseDto data)
        {
            if (data == null) { SetStatus("El calendario no está disponible en este momento.", true); return; }
            var current = data.current;
            var today = data.today;
            var next = data.next;
            SetText(_eventCurrent, current != null
                ? "ACTIVO AHORA · " + current.icon + " " + Safe(current.name) + "\n" + Safe(current.summary) + "\nFinaliza " + FormatDate(current.endsAt)
                : today != null
                    ? "PRÓXIMO HOY · " + today.icon + " " + Safe(today.name) + "\n" + Safe(today.summary) + "\nInicio " + FormatDate(today.startsAt) + " · UTC"
                    : "No hay un evento activo ahora mismo.");
            SetText(_eventNext, next != null
                ? "SIGUIENTE EVENTO · " + next.icon + " " + Safe(next.name) + "\n" + Safe(next.summary) + "\nInicio " + FormatDate(next.startsAt) + " · UTC"
                : "Todavía no hay un próximo evento anunciado.");
            Clear(_eventSchedule);
            foreach (var item in data.schedule ?? Array.Empty<ProgressEventScheduleDto>())
            {
                if (item == null) continue;
                var row = NewRow("progression-event-row");
                row.Add(new Label(item.icon ?? "✦") { name = "progression-event-icon" });
                var copy = NewColumn("progression-event-copy");
                copy.Add(new Label(Safe(item.name)) { name = "progression-card-title" });
                copy.Add(new Label(DayName(item.dayOfWeek) + " · 20:00–22:00 UTC · " + Safe(item.summary)) { name = "progression-card-copy" });
                row.Add(copy);
                _eventSchedule.Add(row);
            }
            SetStatus("Calendario y efectos de la temporada actual.", false);
        }

        private void LoadRankings()
        {
            if (_city == null || string.IsNullOrWhiteSpace(_city.worldId))
            {
                SetStatus("El ranking requiere una ciudad asociada al mundo activo.", true);
                return;
            }
            var generation = ++_generation;
            Clear(_rankingList);
            var category = RankingCategories[Mathf.Clamp(_rankingCategory?.index ?? 0, 0, RankingCategories.Length - 1)];
            SetStatus("Abriendo el ranking de " + RankingName(category) + "…", false);
            var query = "?category=" + Uri.EscapeDataString(category) + "&worldId=" + Uri.EscapeDataString(_city.worldId) + "&page=1&limit=25";
            _api.Get("/rankings" + query, response =>
            {
                if (!IsCurrent(generation)) return;
                if (!response.IsSuccess) { SetStatus("No se pudo cargar el ranking. " + Describe(response), true); return; }
                try { RenderRankings(JsonUtility.FromJson<RankingsResponseDto>(response.Body), category); }
                catch (Exception exception) { Debug.LogException(exception); SetStatus("No se pudo mostrar el ranking. Volvé a intentarlo.", true); }
            });
            _api.Get("/rankings/my-rank" + query, response =>
            {
                if (!IsCurrent(generation) || !response.IsSuccess) return;
                try
                {
                    var mine = JsonUtility.FromJson<MyRankDto>(response.Body);
                    SetText(_myRank, mine == null ? "Tu posición no está disponible." : "Tu posición · #" + mine.rank + " de " + mine.total + " · " + mine.value.ToString("N0", CultureInfo.CurrentCulture));
                }
                catch { SetText(_myRank, "Tu posición no está disponible."); }
            });
        }

        private void RenderRankings(RankingsResponseDto data, string category)
        {
            Clear(_rankingList);
            if (data == null) { SetStatus("El ranking no está disponible en este momento.", true); return; }
            SetText(_rankingSummary, "MUNDO " + Safe(_city?.worldId) + " · " + data.total.ToString("N0", CultureInfo.CurrentCulture) + " jugadores · Top " + (data.rankings?.Length ?? 0));
            var rows = data.rankings ?? Array.Empty<ProgressRankingDto>();
            foreach (var player in rows)
            {
                if (player == null) continue;
                var row = NewColumn("progression-ranking-row");
                var title = "#" + player.rank.ToString(CultureInfo.CurrentCulture) + "  " + Safe(player.playerName, "Comandante");
                if (player.isMe) title += "  ·  VOS";
                row.Add(new Label(title) { name = "progression-card-title" });
                var alliance = player.alliance == null ? "Sin alianza" : "[" + Safe(player.alliance.tag, "—") + "] " + Safe(player.alliance.name, "Alianza");
                var city = string.IsNullOrWhiteSpace(player.cityName) ? "Sin ciudad visible" : player.cityName;
                row.Add(new Label(city + " · " + alliance + " · " + player.cityCount.ToString(CultureInfo.CurrentCulture) + " ciudades") { name = "progression-card-copy" });
                row.Add(new Label(RankingName(category) + " · " + player.primaryValue.ToString("N0", CultureInfo.CurrentCulture) + "   ·   Poder " + player.power.ToString("N0", CultureInfo.CurrentCulture) + "   ·   " + RankingContext(player.stats, category)) { name = "progression-card-meta" });
                _rankingList.Add(row);
            }
            if (rows.Length == 0) AddEmpty(_rankingList, "Todavía no hay jugadores en esta categoría.");
            SetStatus("Estadísticas públicas agregadas del mundo activo.", false);
        }

        private void LoadAchievements()
        {
            var generation = ++_generation;
            SetStatus("Consultando logros de la cuenta…", false);
            Clear(_achievementList);
            _api.Get("/achievements", response =>
            {
                if (!IsCurrent(generation)) return;
                if (!response.IsSuccess) { SetStatus("No se pudieron cargar los logros. " + Describe(response), true); return; }
                try { RenderAchievements(JsonUtility.FromJson<AchievementsResponseDto>(response.Body)); }
                catch (Exception exception) { Debug.LogException(exception); SetStatus("No se pudieron mostrar tus logros. Volvé a intentarlo.", true); }
            });
        }

        private void RenderAchievements(AchievementsResponseDto data)
        {
            Clear(_achievementList);
            var achievements = data?.achievements ?? Array.Empty<ProgressAchievementDto>();
            foreach (var item in achievements)
            {
                if (item == null) continue;
                var row = NewRow("progression-event-row");
                row.Add(new Label(item.icon ?? "✦") { name = "progression-event-icon" });
                var copy = NewColumn("progression-event-copy");
                copy.Add(new Label(Safe(item.title) + " · " + (item.unlocked ? "DESBLOQUEADO" : "PENDIENTE")) { name = "progression-card-title" });
                copy.Add(new Label(Safe(item.summary) + " · " + item.points.ToString(CultureInfo.CurrentCulture) + " puntos" + (item.unlocked ? " · " + FormatDate(item.unlockedAt) : "")) { name = "progression-card-copy" });
                row.Add(copy);
                _achievementList.Add(row);
            }
            if (achievements.Length == 0) AddEmpty(_achievementList, "No hay logros disponibles.");
            SetStatus("Los logros y su estado provienen de la cuenta autenticada.", false);
        }

        private bool IsCurrent(int generation) => _isOpen && generation == _generation;

        private void ClearLists()
        {
            Clear(_questsList); Clear(_dailyQuestsList); Clear(_eventSchedule); Clear(_rankingList); Clear(_achievementList);
        }

        private void SetStatus(string text, bool error)
        {
            SetText(_status, text);
            _status?.EnableInClassList("progression-status-error", error);
            _globalStatus?.Invoke(text, error);
        }

        private static string QuestTitle(ProgressQuestDto quest)
        {
            var id = (quest.questId ?? "").ToLowerInvariant();
            if (id.Contains("upgrade")) return "Mejorar un edificio";
            if (id.Contains("train")) return "Entrenar tropas";
            if (id.Contains("research")) return "Completar investigación";
            if (id.Contains("open_map")) return "Explorar el mapa";
            if (id.Contains("trade")) return "Comerciar";
            if (id.Contains("alliance")) return "Participar con la alianza";
            if (id.Contains("barbarian")) return "Derrotar bárbaros";
            if (id.Contains("attack")) return "Atacar un objetivo";
            return Humanize(id.Length > 0 ? id : quest.type);
        }

        private static string QuestDescription(ProgressQuestDto quest)
        {
            return Humanize(quest.type);
        }

        private static string QuestStatus(string status)
        {
            switch ((status ?? "").ToUpperInvariant())
            {
                case "CLAIMABLE": return "Recompensa disponible";
                case "CLAIMED": return "Reclamada";
                case "ACTIVE": return "En progreso";
                default: return Humanize(status);
            }
        }

        private static string FormatReward(ProgressRewardDto reward)
        {
            if (reward == null) return "Sin recompensa";
            var parts = new List<string>();
            if (reward.gold != 0) parts.Add("Oro " + reward.gold.ToString("N0", CultureInfo.CurrentCulture));
            if (reward.wood != 0) parts.Add("Madera " + reward.wood.ToString("N0", CultureInfo.CurrentCulture));
            if (reward.stone != 0) parts.Add("Piedra " + reward.stone.ToString("N0", CultureInfo.CurrentCulture));
            if (reward.food != 0) parts.Add("Alimento " + reward.food.ToString("N0", CultureInfo.CurrentCulture));
            if (reward.gems != 0) parts.Add("Gemas " + reward.gems.ToString("N0", CultureInfo.CurrentCulture));
            return parts.Count == 0 ? "Sin recompensa" : string.Join(" · ", parts);
        }

        private static string RankingContext(ProgressRankingStatsDto stats, string category)
        {
            if (stats == null) return "Estadísticas resumidas";
            switch (category)
            {
                case "military": return "Victorias " + stats.pvpWins + " · derrotas " + stats.pvpLosses + " · unidades derrotadas " + stats.pvpUnitsKilled;
                case "defense": return "Defensas ganadas " + stats.defenseWins + " · perdidas " + stats.defenseLosses + " · unidades derrotadas " + stats.defenseUnitsKilled;
                case "commerce": return "Caravanas " + stats.caravansDelivered + " · ofertas " + stats.marketOffersAccepted;
                case "pve": return "Victorias " + stats.pveWins + " · derrotas " + stats.pveLosses + " · campamentos " + stats.pveCampWins;
                case "development": return "Edificios " + stats.buildingLevelsGained + " · tecnologías " + stats.technologiesCompleted + " · ciudades " + stats.citiesFounded;
                default: return "Ciudades " + stats.citiesFounded + " · desarrollo " + stats.buildingLevelsGained;
            }
        }

        private static string RankingName(string category)
        {
            for (var i = 0; i < RankingCategories.Length; i++) if (RankingCategories[i] == category) return RankingNames[i];
            return "Poder";
        }

        private static string Humanize(string value)
        {
            if (string.IsNullOrWhiteSpace(value)) return "Objetivo";
            var words = value.Replace('_', ' ').Replace('-', ' ').ToLowerInvariant().Split(' ');
            for (var i = 0; i < words.Length; i++) if (words[i].Length > 0) words[i] = char.ToUpperInvariant(words[i][0]) + words[i].Substring(1);
            return string.Join(" ", words);
        }

        private static string DayName(int day)
        {
            var names = new[] { "Domingo", "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado" };
            return day >= 0 && day < names.Length ? names[day] : "Día";
        }

        private static string FormatDate(string value)
        {
            if (!DateTime.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var date)) return "horario UTC";
            return date.ToString("dd/MM HH:mm 'UTC'", CultureInfo.InvariantCulture);
        }

        private static string Safe(string value, string fallback = "—") => string.IsNullOrWhiteSpace(value) ? fallback : value.Trim();
        private static string Describe(ApiResponse response) => "Revisá tu conexión e intentá de nuevo.";
        private static void SetVisible(VisualElement element, bool visible) { if (element != null) element.style.display = visible ? DisplayStyle.Flex : DisplayStyle.None; }
        private static void Show(VisualElement element) { if (element != null) { element.RemoveFromClassList("hidden"); element.style.display = DisplayStyle.Flex; } }
        private static void Hide(VisualElement element) { if (element != null) { element.AddToClassList("hidden"); element.style.display = DisplayStyle.None; } }
        private static void Clear(VisualElement element) => element?.Clear();
        private static void SetText(Label label, string text) { if (label != null) label.text = text ?? ""; }
        private static VisualElement NewColumn(string className) { var element = new VisualElement(); element.AddToClassList(className); return element; }
        private static VisualElement NewRow(string className) { var element = new VisualElement(); element.AddToClassList(className); return element; }
        private static void AddEmpty(VisualElement list, string message)
        {
            if (list == null) return;
            list.Add(new Label(message) { name = "progression-empty" });
        }
        private void SetTab(string name, bool selected)
        {
            var button = _modal?.Q<Button>(name);
            button?.EnableInClassList("progression-tab-selected", selected);
        }

        [Serializable] private sealed class MyRankDto { public string worldId; public string category; public int rank; public long value; public string primaryMetric; public long power; public int total; }
    }
}
