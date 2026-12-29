-- Junk.lua : vend la camelote dès qu'un marchand s'ouvre.
--
-- Demande de LJ (2026-11-30) : « faudrait vendre automatiquement les scraps ». Compris comme la camelote :
-- les objets de qualité médiocre (gris) qui ont un prix de vente. Rien d'autre ne part, quelle que soit sa
-- valeur.
--
-- À l'ouverture d'un marchand, les sacs sont relus toutes les PACE secondes et la camelote vendue par petits
-- lots (le serveur refuse les ventes trop rapprochées), jusqu'à ce qu'il n'en reste plus ou que le marchand
-- se ferme. Le bilan compare ce qu'il y avait au début à ce qu'il reste à la fin : il ne compte donc que ce
-- qui est vraiment parti.
--
-- La vente passe par C_Container.UseContainerItem, fenêtre du marchand ouverte, comme DeleteCheapestItem
-- (installé sur ce client, DCI.SellBagItem).
local _, ns = ...

local Market = ns.Market

local M = ns:NewModule("Junk", {
    report = true, -- dit dans le chat ce qui a été vendu
})

local POOR = Enum and Enum.ItemQuality and Enum.ItemQuality.Poor or 0
local LAST_BAG = NUM_BAG_SLOTS or 4      -- du sac à dos (0) au dernier sac
local BATCH, PACE, MAX_PASSES = 6, 0.3, 40 -- objets par lot, secondes entre deux lots, lots au plus
local CLOSE_DELAY = 0.5                  -- après la fermeture du marchand, le temps que les dernières ventes arrivent
local SELL_PRICE = 11                    -- rang du prix de vente dans les retours de GetItemInfo

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function SellPrice(item)
    local read = C_Item and C_Item.GetItemInfo or GetItemInfo
    local price = item and select(SELL_PRICE, read(item))
    return type(price) == "number" and not Secret(price) and price or 0
end

-- La camelote des sacs : ses emplacements { bag, slot, locked }, le nombre d'objets, leur valeur en cuivre.
local function Scan()
    local slots, count, value = {}, 0, 0
    for bag = 0, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            -- Un favori (Modules/Favorites.lua) ne part jamais, même gris.
            local kept = ns.Favorites and ns.Favorites.Has(info and info.itemID)
            if info and not kept and not Secret(info.quality) and info.quality == POOR and not info.hasNoValue then
                local price = SellPrice(info.hyperlink or info.itemID)
                if price > 0 then
                    local stack = info.stackCount or 1
                    slots[#slots + 1] = { bag = bag, slot = slot, locked = info.isLocked }
                    count, value = count + stack, value + price * stack
                end
            end
        end
    end
    return slots, count, value
end

local function AtMerchant()
    local merchant = _G.MerchantFrame
    return merchant ~= nil and merchant:IsShown()
end

local function Objects(count)
    return count == 1 and "1 objet" or (count .. " objets")
end

-- Vente ------------------------------------------------------------------------------------

function M:Stop()
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
end

-- Le bilan de la visite : ce qu'il y avait au début moins ce qu'il reste.
function M:Report()
    local run = self.run
    self.run = nil
    if not run then return end
    local _, left, leftValue = Scan()
    local count, value = run.count - left, run.value - leftValue
    if count <= 0 then
        self.last = ("rien de vendu sur %s"):format(Objects(run.count))
        return
    end
    self.last = ("%s pour %s%s"):format(Objects(count), Market.Coins(value),
        left > 0 and (" ; %s pas vendu(s)"):format(Objects(left)) or "")
    if self.db.report then ns.Print("camelote vendue : " .. self.last .. ".") end
end

-- Un lot : au plus BATCH objets qui ne sont pas déjà en cours de vente.
function M:Pass()
    local run = self.run
    if not (run and AtMerchant()) then return end
    local slots = Scan()
    run.passes = run.passes + 1
    if #slots == 0 or run.passes > MAX_PASSES then
        self:Stop()
        return self:Report()
    end
    local sent = 0
    for _, item in ipairs(slots) do
        if not item.locked then
            C_Container.UseContainerItem(item.bag, item.slot)
            sent = sent + 1
            if sent >= BATCH then break end
        end
    end
end

function M:Begin()
    self:Stop()
    local slots, count, value = Scan()
    if #slots == 0 then return end
    self.run = { count = count, value = value, passes = 0 }
    self.ticker = ns.Ticker("Junk : battement PACE", PACE, function() M:Pass() end)
    self:Pass()
end

function M:OnEvent(event)
    if event == "MERCHANT_SHOW" then
        local ok, problem = pcall(self.Begin, self)
        if not ok then
            self:Stop()
            self.run, self.lastError = nil, tostring(problem)
        end
    elseif event == "MERCHANT_CLOSED" and self.run then
        self:Stop()
        C_Timer.After(CLOSE_DELAY, function()
            if not M.ticker then M:Report() end -- sauf si un autre marchand s'est ouvert entre-temps
        end)
    end
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw camelote       : ce qu'il y a de camelote dans les sacs, et la dernière vente.
-- /ljw camelote bilan : dit ou non dans le chat ce qui a été vendu.
function M:Command(arg)
    if arg == "bilan" then
        self.db.report = not self.db.report
        return ns.Print("camelote : le bilan de chaque vente est " .. (self.db.report and "dit dans le chat." or "passé sous silence."))
    elseif arg ~= "" then
        return ns.Print("camelote : /ljw camelote, ou /ljw camelote bilan.")
    end
    local ok, _, count, value = pcall(Scan)
    if not ok then return ns.Print("camelote : sacs illisibles pour l'instant.") end
    ns.Print(("camelote : vente automatique chez les marchands %s."):format(self.db.enabled and "en place" or "coupée"))
    print(count > 0 and ("  dans les sacs : %s, %s"):format(Objects(count), Market.Coins(value)) or "  dans les sacs : aucune")
    print("  dernière vente : " .. (self.last or "aucune depuis le chargement"))
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = { camelote = M.Command }

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    self:RegisterEvent("MERCHANT_SHOW")
    self:RegisterEvent("MERCHANT_CLOSED")
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self:Stop()
    self.run = nil
end
