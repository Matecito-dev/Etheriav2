using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;
using UnityEngine.UIElements;

namespace Etheria.Runtime.Features.Economy
{
    /// <summary>World market and resource caravans; costs, access, fees and movement remain server-authoritative.</summary>
    public sealed class MarketController : MonoBehaviour
    {
        private static readonly string[] OfferResources = { "gold", "wood", "stone", "food" };
        private EtheriaApiClient _api;
        private VisualElement _root, _modal, _offerList, _caravanList;
        private DropdownField _giveResource, _wantResource, _caravanTarget;
        private LongField _giveAmount, _wantAmount, _caravanGold, _caravanWood, _caravanStone, _caravanFood, _caravanGems;
        private Label _status, _balance, _access, _offerCount, _caravanStatus, _caravanCount;
        private Button _createOfferButton, _sendCaravanButton;
        private VisualTreeAsset _offerTemplate, _caravanTemplate;
        private Action<string, bool> _globalStatus;
        private Action _modalChanged, _actionCompleted;
        private CitySnapshotDto _city;
        private string _userId = "";
        private readonly List<MarketOfferDto> _offers = new List<MarketOfferDto>();
        private readonly List<PublicCityDto> _cities = new List<PublicCityDto>();
        private readonly List<string> _cityLabels = new List<string>();
        private readonly List<WorldMovementDto> _caravans = new List<WorldMovementDto>();
        private bool _isOpen, _hasMarket, _mutationPending;
        private int _identityGeneration, _refreshGeneration;

        public bool IsOpen => _isOpen;

        public void Initialize(EtheriaApiClient api, VisualElement root, Action<string, bool> globalStatus, Action modalChanged, Action actionCompleted)
        {
            _api = api;
            _root = root;
            _globalStatus = globalStatus;
            _modalChanged = modalChanged;
            _actionCompleted = actionCompleted;
            _offerTemplate = ResourcesLoad("MarketOfferOption");
            _caravanTemplate = ResourcesLoad("CaravanOption");

            _modal = root?.Q<VisualElement>("market-modal");
            _offerList = root?.Q<ScrollView>("market-offer-list");
            _caravanList = root?.Q<ScrollView>("caravan-list");
            _giveResource = root?.Q<DropdownField>("market-give-resource");
            _wantResource = root?.Q<DropdownField>("market-want-resource");
            _caravanTarget = root?.Q<DropdownField>("caravan-target");
            _giveAmount = root?.Q<LongField>("market-give-amount");
            _wantAmount = root?.Q<LongField>("market-want-amount");
            _caravanGold = root?.Q<LongField>("caravan-gold");
            _caravanWood = root?.Q<LongField>("caravan-wood");
            _caravanStone = root?.Q<LongField>("caravan-stone");
            _caravanFood = root?.Q<LongField>("caravan-food");
            _caravanGems = root?.Q<LongField>("caravan-gems");
            _status = root?.Q<Label>("market-status");
            _balance = root?.Q<Label>("market-balance");
            _access = root?.Q<Label>("market-access");
            _offerCount = root?.Q<Label>("market-offer-count");
            _caravanStatus = root?.Q<Label>("caravan-status");
            _caravanCount = root?.Q<Label>("caravan-count");
            _createOfferButton = root?.Q<Button>("market-create-offer");
            _sendCaravanButton = root?.Q<Button>("caravan-send");

            if (_giveResource != null) _giveResource.choices = new List<string> { "Oro", "Madera", "Piedra", "Alimento" };
            if (_wantResource != null) _wantResource.choices = new List<string> { "Oro", "Madera", "Piedra", "Alimento" };
            if (_giveResource != null) _giveResource.index = 0;
            if (_wantResource != null) _wantResource.index = 1;
            root?.Q<Button>("market-refresh")?.RegisterCallback<ClickEvent>(_ => Refresh());
            root?.Q<Button>("close-market-modal")?.RegisterCallback<ClickEvent>(_ => Close());
            _createOfferButton?.RegisterCallback<ClickEvent>(_ => CreateOffer());
            _sendCaravanButton?.RegisterCallback<ClickEvent>(_ => SendCaravan());
            if (_modal != null) Hide(_modal);
        }

        public void Configure(CitySnapshotDto city, string userId)
        {
            var changed = _city?.id != (city?.id ?? "") || _city?.worldId != (city?.worldId ?? "") || _userId != (userId ?? "");
            if (changed)
            {
                _identityGeneration++;
                _refreshGeneration++;
                _mutationPending = false;
                _offers.Clear();
                _cities.Clear();
                _cityLabels.Clear();
                _caravans.Clear();
            }
            _city = city;
            _userId = userId ?? "";
            _hasMarket = HasMarketBuilding(city);
            RenderBalances();
            UpdateAccess();
            if (_isOpen) Refresh();
        }

        public void Open()
        {
            if (_city == null || string.IsNullOrWhiteSpace(_city.id))
            {
                _globalStatus?.Invoke("Primero hay que cargar una ciudad para abrir el mercado.", true);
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
            Hide(_modal);
            _modalChanged?.Invoke();
        }

        public void ResetSession()
        {
            _identityGeneration++;
            _refreshGeneration++;
            _city = null;
            _userId = "";
            _mutationPending = false;
            _offers.Clear();
            _cities.Clear();
            _cityLabels.Clear();
            _caravans.Clear();
            _offerList?.Clear();
            _caravanList?.Clear();
            Close();
        }

        private void Refresh()
        {
            if (!_isOpen || _city == null || _api == null) return;
            SetStatus("Consultando ofertas, ciudades y caravanas del mundo…", false);
            var cityId = _city.id;
            var worldId = _city.worldId ?? "default";
            var identity = _identityGeneration;
            var refresh = ++_refreshGeneration;
            var query = "?worldId=" + Uri.EscapeDataString(worldId) + "&cityId=" + Uri.EscapeDataString(cityId);

            _api.Get("/market/offers" + query, response =>
            {
                if (!IsCurrent(identity, refresh, cityId)) return;
                if (!response.IsSuccess)
                {
                    SetStatus(ErrorText(response, "No se pudieron cargar las ofertas."), true);
                    SetEmpty(_offerList, "No se pudieron cargar las ofertas.");
                    return;
                }
                var data = JsonUtility.FromJson<MarketOffersResponseDto>(response.Body);
                _offers.Clear();
                if (data?.offers != null) _offers.AddRange(data.offers);
                RenderOffers();
                SetStatus(_offers.Count.ToString(CultureInfo.InvariantCulture) + " ofertas abiertas en este mundo.", false);
            });

            _api.Get("/city/list/all" + query, response =>
            {
                if (!IsCurrent(identity, refresh, cityId)) return;
                if (!response.IsSuccess)
                {
                    SetCaravanStatus(ErrorText(response, "No se pudieron cargar las ciudades destino."), true);
                    _caravanTarget?.SetEnabled(false);
                    return;
                }
                var data = JsonUtility.FromJson<PublicCityListResponseDto>(response.Body);
                _cities.Clear();
                _cityLabels.Clear();
                if (data?.cities != null)
                {
                    foreach (var item in data.cities)
                    {
                        if (item == null || string.IsNullOrWhiteSpace(item.id) || item.id == cityId) continue;
                        _cities.Add(item);
                        _cityLabels.Add((string.IsNullOrWhiteSpace(item.name) ? "Ciudad" : item.name) + " · " + item.posX.ToString("0", CultureInfo.InvariantCulture) + ", " + item.posY.ToString("0", CultureInfo.InvariantCulture));
                    }
                }
                if (_caravanTarget != null)
                {
                    _caravanTarget.choices = new List<string>(_cityLabels);
                    if (_cityLabels.Count > 0) _caravanTarget.index = 0;
                    else _caravanTarget.SetValueWithoutNotify("");
                    _caravanTarget.SetEnabled(_cityLabels.Count > 0);
                }
                SetCaravanStatus(_cities.Count > 0 ? "Confirmá que el destino y los recursos estén disponibles." : "No hay otras ciudades en este mundo.", false);
                RenderOffers();
            });

            _api.Get("/city/world/movements" + query, response =>
            {
                if (!IsCurrent(identity, refresh, cityId)) return;
                if (!response.IsSuccess)
                {
                    SetEmpty(_caravanList, "No se pudieron cargar las caravanas activas.");
                    return;
                }
                var data = JsonUtility.FromJson<WorldMovementsResponseDto>(response.Body);
                _caravans.Clear();
                if (data?.movements != null)
                    foreach (var movement in data.movements)
                        if (movement != null && string.Equals(movement.type, "TRADE", StringComparison.OrdinalIgnoreCase)) _caravans.Add(movement);
                RenderCaravans();
            });
        }

        private void CreateOffer()
        {
            if (_mutationPending) return;
            var give = ResourceCode(_giveResource?.index ?? -1);
            var want = ResourceCode(_wantResource?.index ?? -1);
            var giveAmount = _giveAmount?.value ?? 0;
            var wantAmount = _wantAmount?.value ?? 0;
            if (string.IsNullOrWhiteSpace(give) || string.IsNullOrWhiteSpace(want) || give == want)
            {
                SetStatus("Los recursos ofrecido y solicitado deben ser distintos.", true);
                return;
            }
            if (giveAmount < 1 || wantAmount < 1)
            {
                SetStatus("Cada cantidad de la oferta debe ser al menos 1.", true);
                return;
            }
            if (!_hasMarket)
            {
                SetStatus("Necesitás construir un Mercado en esta ciudad para publicar ofertas.", true);
                return;
            }
            var request = new CreateMarketOfferRequestDto
            {
                cityId = _city.id, giveResource = give, giveAmount = giveAmount,
                wantResource = want, wantAmount = wantAmount,
            };
            Submit("/market/offers", JsonUtility.ToJson(request), "Oferta publicada. La comisión se descontó de tus recursos.");
        }

        private void AcceptOffer(string offerId)
        {
            if (_mutationPending || string.IsNullOrWhiteSpace(offerId)) return;
            if (!_hasMarket)
            {
                SetStatus("Necesitás construir un Mercado en esta ciudad para aceptar ofertas.", true);
                return;
            }
            var request = new AcceptMarketOfferRequestDto { cityId = _city.id };
            Submit("/market/offers/" + Uri.EscapeDataString(offerId) + "/accept", JsonUtility.ToJson(request), "Intercambio completado.");
        }

        private void SendCaravan()
        {
            if (_mutationPending) return;
            if (_caravanTarget == null || _caravanTarget.index < 0 || _caravanTarget.index >= _cities.Count)
            {
                SetCaravanStatus("Elegí una ciudad destino del mundo activo.", true);
                return;
            }
            if (!_hasMarket)
            {
                SetCaravanStatus("Necesitás construir un Mercado en tu ciudad para enviar caravanas.", true);
                return;
            }
            var resources = new TradeResourcesDto
            {
                gold = Math.Max(0, _caravanGold?.value ?? 0),
                wood = Math.Max(0, _caravanWood?.value ?? 0),
                stone = Math.Max(0, _caravanStone?.value ?? 0),
                food = Math.Max(0, _caravanFood?.value ?? 0),
                gems = Math.Max(0, _caravanGems?.value ?? 0),
            };
            if (resources.gold < 1 && resources.wood < 1 && resources.stone < 1 && resources.food < 1 && resources.gems < 1)
            {
                SetCaravanStatus("Elegí al menos un recurso para enviar.", true);
                return;
            }
            var request = new SendResourcesRequestDto { recipientCityId = _cities[_caravanTarget.index].id, resources = resources };
            Submit("/city/" + Uri.EscapeDataString(_city.id) + "/trade", JsonUtility.ToJson(request), "Caravana enviada.", true);
        }

        private void Submit(string path, string body, string successMessage, bool caravan = false)
        {
            if (_mutationPending || _city == null) return;
            _mutationPending = true;
            SetMutationButtons(false);
            if (caravan) SetCaravanStatus("Preparando la caravana…", false);
            else SetStatus("Procesando la oferta…", false);
            var cityId = _city.id;
            var identity = _identityGeneration;
            _api.PostJson(path, body, response =>
            {
                if (identity != _identityGeneration || _city == null || _city.id != cityId) return;
                _mutationPending = false;
                SetMutationButtons(true);
                if (!response.IsSuccess)
                {
                    var message = ErrorText(response, "La operación de mercado fue rechazada.");
                    if (caravan) SetCaravanStatus(message, true); else SetStatus(message, true);
                    _globalStatus?.Invoke(message, true);
                    return;
                }
                var finalMessage = successMessage;
                if (caravan)
                {
                    try
                    {
                        var result = JsonUtility.FromJson<TradeMutationResponseDto>(response.Body);
                        if (result != null && result.travelTimeSeconds > 0) finalMessage += " Viaje estimado: " + FormatDuration(result.travelTimeSeconds) + ".";
                    }
                    catch { }
                    SetCaravanStatus(finalMessage, false);
                }
                else SetStatus(finalMessage, false);
                _globalStatus?.Invoke(finalMessage, false);
                _actionCompleted?.Invoke();
            });
        }

        private void RenderOffers()
        {
            if (_offerList == null) return;
            _offerList.Clear();
            var count = 0;
            foreach (var offer in _offers)
            {
                if (offer == null || offer.status != "OPEN") continue;
                var tree = _offerTemplate?.Instantiate();
                if (tree == null) continue;
                var row = tree.Q<VisualElement>(className: "market-offer-option");
                var city = _cities.Find(item => item.id == offer.creatorCityId);
                var creator = city?.name ?? ("Ciudad " + ShortId(offer.creatorCityId));
                SetLabel(row?.Q<Label>("market-offer-title"), creator + " ofrece " + Amount(offer.giveAmount) + " " + ResourceName(offer.giveResource) + " · pide " + Amount(offer.wantAmount) + " " + ResourceName(offer.wantResource));
                SetLabel(row?.Q<Label>("market-offer-meta"), "Vence " + FormatLocalTime(offer.expiresAt) + " · comisión al aceptar " + (offer.feeRate * 100f).ToString("0.#", CultureInfo.InvariantCulture) + "%");
                var accept = row?.Q<Button>("market-offer-accept");
                var isOwn = offer.creatorUserId == _userId;
                if (accept != null)
                {
                    accept.SetEnabled(_hasMarket && !isOwn);
                    if (isOwn) accept.text = "Tu oferta";
                    var offerId = offer.id;
                    accept.RegisterCallback<ClickEvent>(_ => AcceptOffer(offerId));
                }
                _offerList.Add(tree);
                count++;
            }
            if (count == 0) SetEmpty(_offerList, "No hay ofertas abiertas ahora.");
            SetLabel(_offerCount, count.ToString(CultureInfo.InvariantCulture));
        }

        private void RenderCaravans()
        {
            _caravanList?.Clear();
            var count = 0;
            foreach (var caravan in _caravans)
            {
                var tree = _caravanTemplate?.Instantiate();
                if (tree == null) continue;
                var row = tree.Q<VisualElement>(className: "caravan-option");
                SetLabel(row?.Q<Label>("caravan-title"), (caravan.from?.name ?? "Origen") + " → " + (caravan.to?.name ?? "Destino"));
                SetLabel(row?.Q<Label>("caravan-meta"), CaravanStatus(caravan.status) + " · llegada " + FormatLocalTime(caravan.arrivesAt));
                _caravanList?.Add(tree);
                count++;
            }
            if (count == 0) SetEmpty(_caravanList, "No hay caravanas activas en este mundo.");
            SetLabel(_caravanCount, count.ToString(CultureInfo.InvariantCulture));
        }

        private void RenderBalances()
        {
            var r = _city?.resources;
            if (r == null) { SetLabel(_balance, "Recursos —"); return; }
            SetLabel(_balance, "Oro " + Amount(r.gold) + " · Madera " + Amount(r.wood) + " · Piedra " + Amount(r.stone) + " · Alimento " + Amount(r.food) + " · Gemas " + Amount(r.gems));
        }

        private void UpdateAccess()
        {
            SetLabel(_access, _hasMarket
                ? "Mercado activo. Revisá recursos, comisión, mundo y destino antes de publicar."
                : "Podés consultar ofertas; para publicar, aceptar o enviar caravanas necesitás un Mercado en tu ciudad.");
            _createOfferButton?.SetEnabled(_hasMarket);
            _sendCaravanButton?.SetEnabled(_hasMarket);
            RenderOffers();
        }

        private bool IsCurrent(int identity, int refresh, string cityId) => identity == _identityGeneration && refresh == _refreshGeneration && _city != null && _city.id == cityId;
        private static bool HasMarketBuilding(CitySnapshotDto city)
        {
            if (city?.buildings == null) return false;
            foreach (var building in city.buildings) if (building != null && string.Equals(building.type, "MARKET", StringComparison.OrdinalIgnoreCase) && building.level > 0) return true;
            return false;
        }
        private static VisualTreeAsset ResourcesLoad(string name) => UnityEngine.Resources.Load<VisualTreeAsset>(name);
        private void SetMutationButtons(bool enabled)
        {
            _createOfferButton?.SetEnabled(enabled && _hasMarket);
            _sendCaravanButton?.SetEnabled(enabled && _hasMarket);
            if (_offerList == null) return;
            foreach (var button in _offerList.Query<Button>(className: "market-accept-button").ToList())
                button.SetEnabled(enabled && _hasMarket && button.text != "Tu oferta");
        }
        private void SetStatus(string message, bool error) { SetLabel(_status, message); if (error) _status?.AddToClassList("status-error"); else _status?.RemoveFromClassList("status-error"); }
        private void SetCaravanStatus(string message, bool error) { SetLabel(_caravanStatus, message); if (error) _caravanStatus?.AddToClassList("status-error"); else _caravanStatus?.RemoveFromClassList("status-error"); }
        private static void SetLabel(Label label, string value) { if (label != null) label.text = value ?? ""; }
        private static void SetEmpty(VisualElement list, string text) { if (list == null) return; list.Clear(); var label = new Label(text); label.AddToClassList("market-empty"); list.Add(label); }
        private static void Show(VisualElement element) { if (element == null) return; element.RemoveFromClassList("hidden"); element.style.display = DisplayStyle.Flex; }
        private static void Hide(VisualElement element) { if (element == null) return; element.AddToClassList("hidden"); element.style.display = DisplayStyle.None; }

        private static string ResourceCode(int index) => index >= 0 && index < OfferResources.Length ? OfferResources[index] : "";
        private static string ShortId(string value) => string.IsNullOrWhiteSpace(value) ? "?" : value.Substring(0, Math.Min(7, value.Length));
        private static string ResourceName(string code)
        {
            switch (code) { case "gold": return "Oro"; case "wood": return "Madera"; case "stone": return "Piedra"; case "food": return "Alimento"; case "gems": return "Gemas"; default: return code ?? "—"; }
        }
        private static string Amount(long value) => Math.Max(0, value).ToString("N0", CultureInfo.CurrentCulture);
        private static string FormatLocalTime(string value)
        {
            if (DateTime.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var time)) return time.ToLocalTime().ToString("dd/MM HH:mm", CultureInfo.CurrentCulture);
            return "—";
        }
        private static string CaravanStatus(string status) => status == "RETURNING" ? "Entregada · caravana de regreso" : status == "MARCHING" ? "En tránsito" : status ?? "Estado desconocido";
        private static string FormatDuration(int seconds)
        {
            var duration = TimeSpan.FromSeconds(Math.Max(0, seconds));
            return duration.TotalHours >= 1 ? ((int)duration.TotalHours).ToString(CultureInfo.InvariantCulture) + " h " + duration.Minutes.ToString("00", CultureInfo.InvariantCulture) + " min" : Math.Max(1, duration.Minutes).ToString(CultureInfo.InvariantCulture) + " min";
        }
        private static string ErrorText(ApiResponse response, string fallback)
        {
            return fallback;
        }

        [Serializable] private sealed class MarketErrorDto { public string error; }
        [Serializable] private sealed class TradeMutationResponseDto { public bool success; public int travelTimeSeconds; }
    }

}
