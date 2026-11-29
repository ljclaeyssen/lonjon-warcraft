-- Market.lua : les prix de l'hôtel des ventes, pour les modules qui en ont besoin (caisses, rouleaux).
--
-- lonjon-warcraft ne scanne rien et ne garde aucun prix : tout est lu chez Auctionator au moment de
-- l'affichage, par son API publique (Auctionator.API.v1). Ce sont donc les prix de son dernier scan.
-- Sans Auctionator, chaque fonction rend simplement « pas de prix ».
local _, ns = ...

local Market = {}
ns.Market = Market

-- Commission de l'hôtel des ventes sur une vente, en pour cent. Le réglage appartient au module des
-- rouleaux (/ljw rouleaux commission), qui le recopie ici pour les autres modules.
Market.cut = 5

local CALLER = "lonjon-warcraft" -- nom donné à Auctionator
local STALE_DAYS = 2    -- au-delà, l'âge d'un prix mérite d'être signalé

function Market.Api()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    return api and api.GetAuctionPriceByItemID and api or nil
end

-- Prix d'un objet en cuivre, ou nil si Auctionator ne l'a jamais vu.
function Market.Price(id)
    local api = Market.Api()
    if not api then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, CALLER, id)
    return ok and type(price) == "number" and price > 0 and price or nil
end

-- Âge de ce prix en jours ; nil s'il est inconnu (Auctionator ne le donne plus au-delà de 21 jours).
function Market.PriceAge(id)
    local api = Market.Api()
    if not (api and api.GetAuctionAgeByItemID) then return nil end
    local ok, days = pcall(api.GetAuctionAgeByItemID, CALLER, id)
    return ok and type(days) == "number" and days or nil
end

-- L'âge d'un prix quand il mérite d'être signalé (« 5 j », « +21 j »), sinon nil.
function Market.Stale(days)
    if not days then return "+21 j" end
    if days >= STALE_DAYS then return ("%d j"):format(days) end
    return nil
end

-- Appelle `callback` chaque fois qu'Auctionator met ses prix à jour (scan complet, recherche).
-- Rend vrai si l'abonnement est pris.
function Market.OnScan(callback)
    local api = Market.Api()
    if not (api and api.RegisterForDBUpdate) then return false end
    return (pcall(api.RegisterForDBUpdate, CALLER, callback))
end

-- Prix PNJ ------------------------------------------------------------------------------

-- Composants de métier vendus sans limite par les PNJ, en cuivre l'unité (fil, fioles, teintures,
-- flux, sel...). Recopiés le 2026-11-28 de NaowhForever_Professions/Data/VendorPrices.lua, lui-même
-- tiré du client : lonjon-warcraft doit continuer de marcher sans Naowh.
local VENDOR = {
    [159] = 5, [1179] = 25, [2320] = 10, [2321] = 100, [2324] = 25, [2325] = 1000, [2604] = 50,
    [2678] = 2, [2692] = 40, [2880] = 100, [3371] = 4, [3372] = 40, [3466] = 2000, [3713] = 160,
    [3857] = 500, [4289] = 50, [4291] = 500, [4340] = 350, [4341] = 500, [4342] = 2500, [4399] = 200,
    [4400] = 2000, [4470] = 38, [6217] = 124, [6260] = 50, [6261] = 1000, [8343] = 2000, [8925] = 500,
    [10290] = 2500, [14341] = 5000, [18256] = 6000,
}

-- Tout ce que vendent les marchands sans limite de stock (Data/Vendors.lua, 975 objets), moins ce que
-- notre faction ne peut pas acheter. Cette table était lue chez NaowhForever quand il était installé ;
-- elle est chez nous depuis le 2026-11-29, LJ supprimant cet addon.
local function ListedVendorPrice(id)
    local price = ns.VendorPrices and ns.VendorPrices[id]
    if type(price) ~= "number" or price <= 0 then return nil end
    local side = ns.VendorSide and ns.VendorSide[id]
    if side and side ~= UnitFactionGroup("player") then return nil end
    return price
end

-- Les marchands déjà visités, d'après Auctionator.
local function SeenVendorPrice(id)
    local api = Market.Api()
    if not (api and api.GetVendorPriceByItemID) then return nil end
    local ok, price = pcall(api.GetVendorPriceByItemID, CALLER, id)
    return ok and type(price) == "number" and price > 0 and price or nil
end

-- Prix d'un objet chez un PNJ, en cuivre, ou nil s'il n'est pas connu comme vendu par un PNJ.
function Market.VendorPrice(id)
    return VENDOR[id] or ListedVendorPrice(id) or SeenVendorPrice(id)
end

-- Ce que coûte un objet à l'achat : le prix PNJ dès qu'un PNJ le vend (même si l'hôtel des ventes
-- est moins cher : règle fixée par LJ), sinon le prix de l'hôtel des ventes. Second retour : vrai
-- si c'est un prix PNJ.
function Market.BuyPrice(id)
    local vendor = Market.VendorPrice(id)
    if vendor then return vendor, true end
    return Market.Price(id), false
end

-- Une somme en cuivre, avec les icônes de pièces du jeu.
function Market.Coins(copper)
    return C_CurrencyInfo.GetCoinTextureString(math.floor(copper + 0.5))
end

-- Le client ne connaît le nom d'un objet qu'après l'avoir chargé : on le lui demande, une seule fois
-- par objet ; l'événement GET_ITEM_INFO_RECEIVED dit quand il est arrivé.
local requested = {}
function Market.ItemName(id)
    local name = C_Item.GetItemNameByID(id)
    if name then return name end
    if not requested[id] and C_Item.RequestLoadItemDataByID then
        requested[id] = true
        C_Item.RequestLoadItemDataByID(id)
    end
    return nil
end
