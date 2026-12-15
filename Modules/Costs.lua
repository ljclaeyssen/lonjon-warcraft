-- Costs.lua : le coût de fabrication, à côté de chaque recette de la fenêtre de métier.
--
-- Coût = somme, sur les composants obligatoires d'une recette, de quantité × prix d'achat, pour UNE
-- fabrication. Le prix d'achat est le prix PNJ dès qu'un PNJ vend l'objet, sinon celui de l'hôtel
-- des ventes (Market.BuyPrice, qui fait exception pour les récoltes rares vendues à prix plafond par un
-- PNJ : hôtel des ventes d'abord). Un composant sans aucun prix connu donne « + ? ».
-- Sa couleur dit si l'objet fabriqué se revend plus cher que ce coût : vert à l'hôtel des ventes
-- (commission déduite), sinon bleu à un PNJ, sinon rouge ; gris quand on ne peut pas juger.
--
-- Le coût est posé dans la fenêtre de métier du jeu (ProfessionsFrame) : un texte au bord droit de
-- chaque ligne de recette, par un crochet posé à la première ouverture d'un métier. Chaque accès à la
-- fenêtre est contrôlé avant usage. L'affichage dans la fenêtre de NaowhForever, fait au début, a été
-- retiré le 2026-11-29 : LJ supprime cet addon.
local _, ns = ...

local Style, Market = ns.Style, ns.Market

local M = ns:NewModule("Costs", {})

local REFRESH_DELAY = 0.1
local SELL_PRICE = 11 -- rang du prix de vente à un PNJ dans les retours de C_Item.GetItemInfo
-- La couleur du coût dit si la fabrication se revend avec bénéfice (demande de LJ, 2026-11-28) :
local GREEN = { 0.3, 0.95, 0.45 }   -- rentable à l'hôtel des ventes, commission déduite
local BLUE = { 0.35, 0.65, 1 }      -- sinon, rentable en revendant à un PNJ
local RED = { 1, 0.33, 0.33 }       -- ni l'un ni l'autre
local UNSURE = { 0.8, 0.8, 0.8 }    -- on ne peut pas juger : coût incomplet, ou la recette ne produit pas d'objet

-- Composants ----------------------------------------------------------------------------

local reagentCache = {} -- [recette] = { { id, need }, ... }, une fois lus

local function SchematicReagents(recipeID)
    if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return nil end
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    local slots = ok and type(schematic) == "table" and schematic.reagentSlotSchematics
    if type(slots) ~= "table" then return nil end
    local list = {}
    for _, slot in ipairs(slots) do
        local reagent = slot.reagents and slot.reagents[1]
        if slot.required ~= false and reagent and reagent.itemID then
            list[#list + 1] = { id = reagent.itemID, need = slot.quantityRequired or 1 }
        end
    end
    return list
end

-- Ancienne façon de lire une recette, si le schéma n'est pas disponible.
local function IndexedReagents(recipeID)
    local list = {}
    for index = 1, C_TradeSkillUI.GetRecipeNumReagents(recipeID) or 0 do
        local _, _, need = C_TradeSkillUI.GetRecipeReagentInfo(recipeID, index)
        local link = C_TradeSkillUI.GetRecipeReagentItemLink(recipeID, index)
        local id = link and C_Item.GetItemInfoInstant(link)
        if id then list[#list + 1] = { id = id, need = need or 1 } end
    end
    return list
end

local function Reagents(recipeID)
    local cached = reagentCache[recipeID]
    if cached then return cached end
    local list = SchematicReagents(recipeID)
    if not list and C_TradeSkillUI and C_TradeSkillUI.GetRecipeNumReagents then
        local ok, indexed = pcall(IndexedReagents, recipeID)
        list = ok and indexed or nil
    end
    if list and #list > 0 then reagentCache[recipeID] = list end
    return list
end

-- Coût d'une fabrication : somme connue en cuivre, nombre de composants sans prix, nombre de
-- composants. Rien si la recette est illisible.
function M:Cost(recipeID)
    local list = Reagents(recipeID)
    if not list or #list == 0 then return nil end
    local total, unknown = 0, 0
    for _, reagent in ipairs(list) do
        local price = Market.BuyPrice(reagent.id)
        if price then
            total = total + price * reagent.need
        else
            unknown = unknown + 1
        end
    end
    return total, unknown, #list
end

-- Ce que produit une recette : objet et quantité par fabrication. Rien pour un enchantement.
local outputCache = {} -- [recette] = { objet, quantité }, ou false si elle ne produit pas d'objet
local function Output(recipeID)
    local cached = outputCache[recipeID]
    if cached ~= nil then
        if cached then return cached[1], cached[2] end
        return nil
    end
    if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return nil end
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if not (ok and type(schematic) == "table") then return nil end -- pas encore lisible : on réessaiera
    local item = schematic.outputItemID
    if type(item) == "number" and item > 0 then
        outputCache[recipeID] = { item, math.max(1, schematic.quantityMin or 1) }
        return outputCache[recipeID][1], outputCache[recipeID][2]
    end
    outputCache[recipeID] = false
    return nil
end

-- La couleur d'un coût complet : vert si la revente à l'hôtel des ventes le dépasse (commission
-- déduite), sinon bleu si la revente à un PNJ le dépasse, sinon rouge. Un prix de revente inconnu
-- compte comme « pas rentable ».
local function Verdict(recipeID, cost)
    local item, made = Output(recipeID)
    if not item then return UNSURE end
    local auction = Market.Price(item)
    if auction and auction * made * (1 - Market.cut / 100) > cost then return GREEN end
    local vendor = select(SELL_PRICE, C_Item.GetItemInfo(item))
    if type(vendor) == "number" and vendor * made > cost then return BLUE end
    return RED
end

-- Pour les autres modules (le rhabillage de la fenêtre de métier détaille la recette sélectionnée).

-- Les composants obligatoires d'une recette : { { id, need }, ... }, ou rien si elle est illisible.
function M:Reagents(recipeID)
    return Reagents(recipeID)
end

-- La couleur d'un coût complet (voir Verdict).
function M:Color(recipeID, cost)
    return Verdict(recipeID, cost)
end

-- Les deux reventes possibles d'une fabrication, en cuivre : à l'hôtel des ventes, commission
-- déduite, et à un PNJ. L'une ou l'autre peut manquer (objet jamais vu à l'hôtel des ventes, objet
-- sans valeur chez un PNJ, recette qui ne produit pas d'objet).
function M:Resales(recipeID)
    local item, made = Output(recipeID)
    if not item then return nil, nil end
    local auction = Market.Price(item)
    local net = auction and auction * made * (1 - Market.cut / 100) or nil
    local vendor = select(SELL_PRICE, C_Item.GetItemInfo(item))
    vendor = type(vendor) == "number" and vendor > 0 and vendor * made or nil
    return net, vendor
end

-- La meilleure revente d'une fabrication : valeur en cuivre et origine, "hv" (commission déduite) ou
-- "pnj". Rien si la recette ne produit pas d'objet ou si aucun prix de revente n'est connu.
function M:Resale(recipeID)
    local net, vendor = self:Resales(recipeID)
    if net and (not vendor or net >= vendor) then return net, "hv" end
    if vendor then return vendor, "pnj" end
    return nil
end

-- Le texte d'une ligne et sa couleur : « 12 pa 40 », « 12 pa 40 + ? » s'il manque un prix, « ? »
-- s'il les manque tous.
local function CostText(recipeID)
    local total, unknown, count = M:Cost(recipeID)
    if not total then return nil end
    if unknown == count then return "?", UNSURE end
    if unknown > 0 then return Market.Coins(total) .. " + ?", UNSURE end
    return Market.Coins(total), Verdict(recipeID, total)
end

-- Fenêtre du jeu ---------------------------------------------------------------------------

-- La liste de recettes du jeu, ou rien et le nom du premier maillon qui manque.
local function BlizzardBox()
    local frame = _G.ProfessionsFrame
    if not frame then return nil, "ProfessionsFrame (ouvre un métier)" end
    local page = frame.CraftingPage
    if not page then return nil, "ProfessionsFrame.CraftingPage" end
    local list = page.RecipeList
    if not list then return nil, "CraftingPage.RecipeList" end
    local box = list.ScrollBox
    if not box then return nil, "RecipeList.ScrollBox" end
    if type(box.ForEachFrame) ~= "function" then return nil, "ScrollBox:ForEachFrame" end
    return box
end

function M:DecorateBlizzard()
    local box = BlizzardBox()
    if not box then return end
    local count = 0
    box:ForEachFrame(function(frame)
        local node = frame.GetElementData and frame:GetElementData()
        local data = node and node.GetData and node:GetData()
        local info = type(data) == "table" and data.recipeInfo
        local text, color
        if type(info) == "table" and info.recipeID then text, color = CostText(info.recipeID) end
        local label = frame.ljwCost
        if text then
            if not label then
                label = Style.Label(frame, false, 11, "RIGHT")
                label:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
                frame.ljwCost = label
            end
            label:SetText(text)
            label:SetTextColor(color[1], color[2], color[3])
            label:Show()
            count = count + 1
        elseif label then
            label:Hide() -- les lignes sont réutilisées : celle-ci porte maintenant un titre de catégorie
        end
    end)
    self.blizzardRows = count
end

function M:HookBlizzard()
    if self.blizzardHooked then return end
    local box = BlizzardBox()
    if box and type(box.Update) == "function" then
        self.blizzardHooked = true
        hooksecurefunc(box, "Update", function() M:Run("DecorateBlizzard") end)
    end
end

-- Déclenchement ---------------------------------------------------------------------------

-- Tout passe par ici : rien ne tourne si le module est coupé, et une erreur dans une fenêtre que
-- le code connaît mal est gardée pour /ljw couts au lieu de s'afficher à chaque rendu.
function M:Run(method)
    if not self.db.enabled then return end
    local ok, problem = pcall(self[method], self)
    if not ok then self.lastError = method .. " : " .. tostring(problem) end
end

function M:Decorate()
    self:Run("HookBlizzard")
    self:Run("DecorateBlizzard")
end

-- Ouverture d'un métier, liste modifiée : on laisse les fenêtres se dessiner, puis on garnit.
function M:OnEvent()
    if self.soon then return end
    self.soon = true
    C_Timer.After(REFRESH_DELAY, function()
        self.soon = false
        self:Decorate()
    end)
end

-- Commande --------------------------------------------------------------------------------

-- /ljw couts : où en est le crochet.
function M:Status()
    ns.Print("coûts de fabrication dans la fenêtre de métier")
    local box, missing = BlizzardBox()
    if not box then
        print("  fenêtre du jeu : introuvable, il manque " .. missing)
    else
        print(("  fenêtre du jeu : liste trouvée, crochet %s, %d lignes garnies au dernier rendu"):format(
            self.blizzardHooked and "posé" or "impossible (pas de ScrollBox:Update)", self.blizzardRows or 0))
    end
    print("  Auctionator : " .. (Market.Api() and "chargé" or "absent, seuls les composants PNJ ont un prix"))
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    couts = M.Status,
    costs = M.Status,
}

-- Cycle de vie ------------------------------------------------------------------------------

function M:OnEnable()
    self:RegisterEvent("TRADE_SKILL_SHOW")
    self:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
end

-- Les crochets ne se retirent pas : coupé, le module ne garnit simplement plus rien, et les coûts
-- déjà affichés partent au prochain rendu de la fenêtre.
function M:OnDisable()
    self:UnregisterAllEvents()
end
