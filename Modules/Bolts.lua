-- Bolts.lua : rouleau d'étoffe acheté, ou étoffes achetées puis tissées ?
--
-- Pour chaque rouleau, d'après les prix d'Auctionator (voir Market.lua) :
--   * coût   = nombre d'étoffes de la recette × prix d'une étoffe ;
--   * écart  = prix du rouleau − coût : positif, tisser revient moins cher ; négatif, mieux vaut
--              acheter le rouleau ;
--   * gain   = prix du rouleau × (1 − commission) − coût : ce que rapporte d'acheter les étoffes,
--              de les tisser et de revendre le rouleau à l'hôtel des ventes.
-- La commission est un réglage (5 % par défaut, celle des hôtels des ventes de faction en Classic ;
-- pas vérifiée sur Forever). Le dépôt n'est pas compté : il est rendu quand l'objet se vend.
--
-- Recettes lues dans NaowhForever_Professions/Data/RecipeReagents.lua (tirées du client) le 2026-11-28.
-- Affichage : une fenêtre (/ljw rouleaux) et trois lignes dans l'infobulle de chaque rouleau.
local _, ns = ...

local Style, Market = ns.Style, ns.Market
local Price, PriceAge, Coins, ItemName = Market.Price, Market.PriceAge, Market.Coins, Market.ItemName
local Text, Fill = Style.Label, Style.Fill

local M = ns:NewModule("Bolts", {
    cut = 5, -- commission de l'hôtel des ventes sur une vente, en pour cent
})

-- Rouleau, étoffe, nombre d'étoffes par rouleau.
local BOLTS = {
    { bolt = 2996, cloth = 2589, count = 2 },   -- lin
    { bolt = 2997, cloth = 2592, count = 3 },   -- laine
    { bolt = 4305, cloth = 4306, count = 4 },   -- soie
    { bolt = 4339, cloth = 4338, count = 5 },   -- tisse-mage
    { bolt = 14048, cloth = 14047, count = 5 }, -- étoffe runique
}
local BY_BOLT = {}
for _, entry in ipairs(BOLTS) do BY_BOLT[entry.bolt] = entry end

local GREY = "|cff808080"

-- Comparaison d'un rouleau : { entry, bolt = prix du rouleau, cost = coût des étoffes, diff, gain }
-- en cuivre ; les champs dont le prix manque sont absents.
function M:Compare(entry)
    local result = { entry = entry, bolt = Price(entry.bolt) }
    local cloth = Price(entry.cloth)
    result.cost = cloth and cloth * entry.count
    -- La commission se prend sur le prix de vente, pas sur la marge : c'est `net` qui arrive au courrier.
    if result.bolt then result.net = result.bolt * (1 - self.db.cut / 100) end
    if result.bolt and result.cost then
        result.diff = result.bolt - result.cost
        result.gain = result.net - result.cost
    end
    return result
end

-- Textes ----------------------------------------------------------------------------------

local function Name(id)
    return ItemName(id) or ("objet " .. id)
end

-- Somme qui peut être négative.
local function Signed(copper)
    if copper < 0 then return "- " .. Coins(-copper) end
    return Coins(copper)
end

-- Âge d'un prix, en gris, quand il mérite d'être signalé ; sinon rien.
local function Age(id)
    local stale = Market.Stale(PriceAge(id))
    return stale and (GREY .. "  " .. stale .. "|r") or ""
end

-- Lequel revient le moins cher, et de combien : « tisser », « rouleau » ou « égal ».
local function Verdict(diff)
    if diff > 0 then return "tisser", diff end
    if diff < 0 then return "rouleau", -diff end
    return "égal", 0
end

-- Infobulle --------------------------------------------------------------------------------

local function OnItemTooltip(tooltip, data)
    local id = data and data.id
    if not id or (issecretvalue and issecretvalue(id)) then return end
    local entry = BY_BOLT[id]
    if not (entry and M.db and M.db.enabled and tooltip.AddDoubleLine) then return end
    local result = M:Compare(entry)
    local r, g, b = unpack(Style.GOOD)
    local bad = Style.BAD
    tooltip:AddDoubleLine("LJW : rouleau ou étoffes", result.bolt and Coins(result.bolt) or "", r, g, b, 1, 1, 1)
    if not result.cost then
        tooltip:AddLine(Market.Api() and "  aucun prix connu pour l'étoffe" or "  Auctionator absent : pas de prix", 0.5, 0.5, 0.5)
        return
    end
    tooltip:AddDoubleLine(("  %d × %s"):format(entry.count, Name(entry.cloth)), Coins(result.cost), 1, 1, 1, 1, 1, 1)
    if not result.diff then return end
    local cheaper, saving = Verdict(result.diff)
    tooltip:AddDoubleLine("  le moins cher : " .. cheaper, saving > 0 and Coins(saving) or "", 1, 1, 1, r, g, b)
    -- La vente nette a sa ligne, pour que le gain se recompte : vente nette − étoffes.
    local color = result.gain >= 0 and Style.GOOD or bad
    tooltip:AddDoubleLine(("  vendu à l'HV, %s %% de commission déduits"):format(tostring(M.db.cut)), Coins(result.net),
        1, 1, 1, 1, 1, 1)
    tooltip:AddDoubleLine("  gain (vente nette - étoffes)", Signed(result.gain), 1, 1, 1, color[1], color[2], color[3])
end

-- Fenêtre -----------------------------------------------------------------------------------
-- /ljw rouleaux ouvre ou ferme un petit tableau, une ligne par rouleau. Survoler une ligne montre
-- l'infobulle du rouleau.

local WINDOW_NAME = "LJWBoltsWindow"
local PAD = Style.WINDOW_PAD
local HEADER = 78 -- titre, sous-titre et en-têtes de colonnes
local FOOTER = 14
local ROW_HEIGHT = 24
local COLUMN_GAP = 10
local REFRESH_DELAY = 0.3
local COLUMNS = {
    { key = "bolt", label = "rouleau", width = 190, justify = "LEFT" },
    { key = "price", label = "prix", width = 80, justify = "RIGHT" },         -- du rouleau
    { key = "cloth", label = "étoffes", width = 180, justify = "LEFT" },      -- nombre × nom
    { key = "cost", label = "coût", width = 80, justify = "RIGHT" },          -- des étoffes
    { key = "cheaper", label = "moins cher", width = 100, justify = "LEFT" }, -- tisser, rouleau ou égal
    { key = "saving", label = "écart", width = 80, justify = "RIGHT" },       -- prix − coût, sans signe
    { key = "net", label = "net hv", width = 80, justify = "RIGHT" },         -- prix du rouleau, commission déduite
    { key = "gain", label = "gain", width = 90, justify = "RIGHT", bold = true }, -- net hv − coût
}

function M:BuildWindow()
    local n1, n2, n3 = unpack(Style.NEUTRAL)
    local width = 2 * PAD - COLUMN_GAP
    for _, column in ipairs(COLUMNS) do
        column.x = width - PAD + COLUMN_GAP
        width = width + column.width + COLUMN_GAP
    end

    local window, subtitle = Style.Window(WINDOW_NAME, "Rouleaux d'étoffe", width, HEADER + #BOLTS * ROW_HEIGHT + FOOTER)
    window:SetScript("OnShow", function() M:Watch(true) end)
    window:SetScript("OnHide", function() M:Watch(false) end)
    self.window, self.subtitle, self.rows = window, subtitle, {}

    for _, column in ipairs(COLUMNS) do
        local head = Text(window, false, 10, column.justify)
        head:SetPoint("BOTTOMLEFT", window, "TOPLEFT", column.x, -(HEADER - 8))
        head:SetWidth(column.width)
        head:SetText(Style.Spaced(column.label))
        head:SetTextColor(n1, n2, n3, 0.6)
    end
    local rule = Fill(window, "BORDER", 1, 1, 1, 0.14)
    rule:SetPoint("TOPLEFT", PAD, -(HEADER - 3))
    rule:SetPoint("TOPRIGHT", -PAD, -(HEADER - 3))
    rule:SetHeight(1)

    for index, entry in ipairs(BOLTS) do self.rows[index] = self:NewRow(index, entry) end
    window:Hide()
end

function M:NewRow(index, entry)
    local window = self.window
    local r, g, b = unpack(Style.ACCENT)
    local row = CreateFrame("Frame", nil, window)
    row.entry = entry
    row:SetHeight(ROW_HEIGHT)
    local top = -(HEADER + (index - 1) * ROW_HEIGHT)
    row:SetPoint("TOPLEFT", window, "TOPLEFT", 0, top)
    row:SetPoint("TOPRIGHT", window, "TOPRIGHT", 0, top)
    if index % 2 == 0 then Fill(row, "BACKGROUND", 1, 1, 1, 0.035):SetAllPoints() end
    local hover = Fill(row, "BORDER", r, g, b, 0.12)
    hover:SetAllPoints()
    hover:Hide()

    row.cells = {}
    for _, column in ipairs(COLUMNS) do
        local cell = Text(row, column.bold, column.bold and 13 or 12, column.justify)
        cell:SetPoint("LEFT", row, "LEFT", column.x, 0)
        cell:SetWidth(column.width)
        row.cells[column.key] = cell
    end

    -- La ligne capte la souris pour son infobulle : elle relaie le glisser à la fenêtre.
    row:EnableMouse(true)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() window:StartMoving() end)
    row:SetScript("OnDragStop", function() window:StopMovingOrSizing() end)
    row:SetScript("OnEnter", function()
        hover:Show()
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. entry.bolt)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        hover:Hide()
        GameTooltip:Hide()
    end)
    return row
end

function M:Refresh()
    local good, bad, neutral = Style.ACCENT, Style.BAD, Style.NEUTRAL
    local compared = 0
    for _, row in ipairs(self.rows) do
        local entry, cells = row.entry, row.cells
        local result = self:Compare(entry)
        cells.bolt:SetText(Name(entry.bolt) .. (result.bolt and Age(entry.bolt) or ""))
        cells.price:SetText(result.bolt and Coins(result.bolt) or "-")
        cells.cloth:SetText(("%d × %s"):format(entry.count, Name(entry.cloth)) .. (result.cost and Age(entry.cloth) or ""))
        cells.cost:SetText(result.cost and Coins(result.cost) or "-")
        cells.net:SetText(result.net and Coins(result.net) or "-")
        for _, key in ipairs({ "bolt", "price", "cloth", "cost", "saving", "net" }) do
            cells[key]:SetTextColor(neutral[1], neutral[2], neutral[3])
        end
        if result.diff then
            compared = compared + 1
            local cheaper, saving = Verdict(result.diff)
            local color = result.gain >= 0 and good or bad
            cells.cheaper:SetText(cheaper)
            cells.cheaper:SetTextColor(good[1], good[2], good[3])
            cells.saving:SetText(saving > 0 and Coins(saving) or "-")
            cells.gain:SetText(Signed(result.gain))
            cells.gain:SetTextColor(color[1], color[2], color[3])
        else
            cells.cheaper:SetText("")
            cells.saving:SetText("-")
            cells.gain:SetText("-")
            cells.gain:SetTextColor(neutral[1], neutral[2], neutral[3])
        end
        row:SetAlpha(result.diff and 1 or 0.45)
    end

    -- Le sous-titre rappelle la commission comptée dans le gain, ou dit ce qui ne va pas.
    local problem = (not Market.Api() and "Auctionator n'est pas chargé : aucun prix.")
        or (compared == 0 and "Aucun prix connu : il faut un scan de l'hôtel des ventes avec Auctionator.")
    local color = problem and bad or good
    self.subtitle:SetText(problem or Style.Spaced(("net hv = prix moins %s %% de commission, gain = net hv moins coût"):format(tostring(self.db.cut))))
    self.subtitle:SetTextColor(color[1], color[2], color[3])
end

-- Tant que la fenêtre est ouverte, elle suit les noms d'objets qui arrivent et les scans.
function M:Watch(on)
    if not on then return self:UnregisterAllEvents() end
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    if not self.scanHooked and Market.OnScan(function() M:OnEvent() end) then self.scanHooked = true end
end

-- Plusieurs signaux d'affilée ne valent qu'un seul redessin.
function M:OnEvent()
    if self.refreshSoon then return end
    self.refreshSoon = true
    C_Timer.After(REFRESH_DELAY, function()
        self.refreshSoon = false
        if self.window and self.window:IsShown() then self:Refresh() end
    end)
end

-- Commandes -----------------------------------------------------------------------------

-- /ljw rouleaux                      : ouvre ou ferme la fenêtre
-- /ljw rouleaux commission <pourcent> : commission de l'hôtel des ventes comptée dans le gain
function M:Command(arg)
    local word, rest = (arg or ""):match("^(%S*)%s*(.-)$")
    if word == "commission" then
        local cut = tonumber((rest:gsub("%%", "")))
        if cut and cut >= 0 and cut < 100 then
            self.db.cut = cut
            Market.cut = cut
            if self.window and self.window:IsShown() then self:Refresh() end
        end
        return ns.Print(("rouleaux : commission de l'hôtel des ventes %s %%."):format(tostring(self.db.cut)))
    elseif word ~= "" then
        return ns.Print("rouleaux : /ljw rouleaux [commission <pourcent>]")
    end
    if not self.window then self:BuildWindow() end
    if self.window:IsShown() then return self.window:Hide() end
    self:Refresh()
    self.window:Show()
end

M.commands = {
    rouleaux = M.Command,
    bolts = M.Command,
}

-- Cycle de vie ------------------------------------------------------------------------------

function M:OnDisable()
    if self.window then self.window:Hide() end
end

-- Le crochet d'infobulle ne se retire pas : coupé, le module n'y ajoute simplement plus rien.
function M:OnEnable()
    Market.cut = self.db.cut -- la commission sert aussi aux autres modules (voir Market.lua)
    if self.hooked then return end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
        self.hooked = true
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
    end
end
