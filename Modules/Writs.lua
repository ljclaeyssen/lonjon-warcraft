-- Writs.lua : ce que coûte chaque commission d'artisan, de la moins chère à la plus chère.
--
-- Une commission d'artisan (« Craftsman's Writ ») est un objet qui tombe dans le monde, se vend à l'hôtel des
-- ventes et lance une quête faisable une seule fois : apporter l'objet fabriqué qu'elle demande à un PNJ,
-- contre de la réputation auprès de la Logistique de Durotar (Horde) ou de l'autorité de commerce d'Azeroth
-- (Alliance), et une bourse de pièces.
--
-- Demande de LJ (2026-12-10) : « faire pareil qu'avec les caisses » pour ce second livrable de l'artisanat
-- de Forever. Même fenêtre que Modules/Crates.lua : pour chaque commission, ce qu'elle coûte à faire ;
-- filtres par métier, tri par prix, infobulle de la commission. Pas de coût par point de réputation :
-- « l'idée ça va juste être de toutes les faire » (LJ, après la première version), donc l'ordre utile est
-- du moins cher au plus cher.
-- En plus des caisses : où la livrer (un clic pose un point de passage), et celles déjà faites sur ce
-- personnage, que le jeu ne montre nulle part.
--
-- Ce que coûte une commission (règle fixée par LJ, 2026-12-10) : le prix de l'objet demandé à l'hôtel des
-- ventes, plus le prix de la commission elle-même à l'hôtel des ventes ; le total est la somme des deux, et
-- c'est lui qui classe la liste. Pas de coût de fabrication : deux versions l'ont affiché (comme prix le
-- moins cher, puis dans sa colonne), LJ l'a fait retirer. Les prix sont ceux du dernier scan d'Auctionator.
-- La bourse de pièces rendue avec la quête n'est pas déduite, comme pour les caisses.
--
-- D'où viennent les chiffres : Data/Writs.lua, et son en-tête pour le détail. La réputation par rang est
-- celle du guide de Wowhead après les correctifs du 8 décembre 2026, pas vérifiée en jeu.
local _, ns = ...

local Style, Market, Places = ns.Style, ns.Market, ns.Places

local M = ns:NewModule("Writs", {
    filters = { alch = true, bs = true, eng = true, lw = true, tail = true }, -- métiers cochés
    owned = false,     -- seulement les commissions que l'on a en sac
    done = false,      -- montrer aussi celles déjà faites
    sort = "total",    -- colonne de tri : il n'y en a plus qu'une, le total
})

local REPUTATION = { 175, 225, 300 }             -- par rang : compagnon, expert, artisan
local TIERS = { "compagnon", "expert", "artisan" }
local JOBS = {
    { key = "alch", label = "Alchimie" },
    { key = "bs", label = "Forge" },
    { key = "eng", label = "Ingénierie" },
    { key = "lw", label = "Travail du cuir" },
    { key = "tail", label = "Couture" },
}
local GREY = "|cff808080"

local Api, Price = Market.Api, Market.Price
local Coins, ItemName = Market.Coins, Market.ItemName

-- Estimation ---------------------------------------------------------------------------------

local function Done(quest)
    if not (quest and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then return false end
    local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, quest)
    return ok and done == true
end

-- Estimation d'une commission : { id, job, tier, rep, item, count, owned, done } et, selon ce que l'on
-- connaît : auction (l'objet demandé à l'hôtel des ventes, quantité comprise), writ (la commission à l'hôtel
-- des ventes), total = auction + writ (auction seul si la commission n'a pas de prix connu), age (du prix
-- de l'objet).
function M:Estimate(id)
    local data = ns.WritData[id]
    local estimate = { id = id, data = data, job = data.job, tier = data.tier, rep = REPUTATION[data.tier] or 0,
        item = data.item, count = data.count or 1, writ = Price(id), done = Done(data.quest),
        owned = C_Item.GetItemCount(id) or 0 }
    if data.item then
        local unit = Price(data.item)
        estimate.auction = unit and unit * estimate.count or nil
        estimate.age = unit and Market.PriceAge(data.item) or nil
    end
    if estimate.auction then estimate.total = estimate.auction + (estimate.writ or 0) end
    return estimate
end

-- Textes ----------------------------------------------------------------------------------

-- « Commission d'artisan : élixir de défense » -> « élixir de défense ».
local function WritName(id)
    local name = ItemName(id)
    if not name then return "commission " .. id end
    return name:match(":%s*(.+)$") or name
end

-- Où livrer : « Mille pointes · Rizzle Brassbolts », ou rien si ce n'est pas encore relevé.
local function PlaceText(data)
    local zone = data.map and Places.ZoneName(data.map) or data.zone
    local who = (data.npc and ns.WritNpcNames[data.npc]) or (data.object and ns.WritNpcNames["o" .. data.object])
    if zone and who then return zone .. " · " .. who end
    return zone or who
end

-- Infobulle --------------------------------------------------------------------------------

local function OnItemTooltip(tooltip, data)
    local id = data and data.id
    if not id or (issecretvalue and issecretvalue(id)) then return end
    if not (ns.WritData[id] and M.db and M.db.enabled and tooltip.AddDoubleLine) then return end
    local estimate = M:Estimate(id)
    local r, g, b = unpack(Style.GOOD)
    tooltip:AddDoubleLine("LJW : réputation", ("%d (%s)"):format(estimate.rep, TIERS[estimate.tier] or "?"), r, g, b, 1, 1, 1)
    if estimate.done then
        local bad = Style.BAD
        tooltip:AddLine("  déjà faite sur ce personnage", bad[1], bad[2], bad[3])
    end
    if estimate.auction then
        local stale = Market.Stale(estimate.age)
        local what = estimate.count > 1 and ("%d objets demandés"):format(estimate.count) or "objet demandé"
        tooltip:AddDoubleLine(("  %s, à l'hôtel des ventes%s"):format(what, stale and (" (prix de " .. stale .. ")") or ""),
            Coins(estimate.auction), 1, 1, 1, 1, 1, 1)
        if estimate.writ then
            tooltip:AddDoubleLine("  commission, à l'hôtel des ventes", Coins(estimate.writ), 1, 1, 1, 1, 1, 1)
        end
        tooltip:AddDoubleLine("  total", Coins(estimate.total), 1, 1, 1, r, g, b)
    elseif not estimate.item then
        tooltip:AddLine("  objet demandé pas encore relevé", 0.5, 0.5, 0.5)
    else
        tooltip:AddLine(Api() and "  aucun prix connu pour l'objet demandé" or "  Auctionator absent : pas de prix", 0.5, 0.5, 0.5)
    end
    local place = PlaceText(estimate.data)
    if place then
        local spot = estimate.data.x and ("  %.1f, %.1f"):format(estimate.data.x, estimate.data.y) or ""
        tooltip:AddLine("  à livrer : " .. place .. spot, 1, 1, 1)
    end
end

-- Fenêtre -----------------------------------------------------------------------------------
-- /ljw commissions ouvre ou ferme un tableau bâti comme celui des caisses : une ligne par commission, de
-- la moins chère à la plus chère, celles sans prix à la fin. Cases à cocher par métier,
-- « en sac seulement » et « déjà faites » ; défilement à la molette ou à la barre ; survoler une ligne montre
-- l'infobulle de la commission, cliquer pose un point de passage chez le PNJ à qui la livrer.

local WINDOW_NAME = "LJWWritsWindow"
local PAD = Style.WINDOW_PAD
local FILTERS_TOP = -62
local HEADER = 112
local FOOTER = 12
local ROW_HEIGHT = 22
local VISIBLE = 14
local WHEEL_ROWS = 2
local COLUMN_GAP = 10
local BOX = 14
local BAR = 6
local REFRESH_DELAY = 0.3
local PANEL = Style.PANEL
local SUBTITLE = "ce que coûte chaque commission"
local COLUMNS = {
    { key = "rank", label = "", width = 22, justify = "RIGHT" },
    { key = "writ", label = "commission", width = 200, justify = "LEFT" },
    { key = "owned", label = "sac", width = 40, justify = "CENTER" },
    { key = "place", label = "à livrer", width = 190, justify = "LEFT" },
    { key = "rep", label = "réput.", width = 52, justify = "RIGHT" },
    { key = "item", label = "objet hv", width = 96, justify = "RIGHT" },     -- l'objet demandé, à l'hôtel des ventes
    { key = "buy", label = "commission hv", width = 104, justify = "RIGHT" }, -- la commission, à l'hôtel des ventes
    -- La colonne qui classe la liste : la somme des deux précédentes.
    { key = "total", label = "total", width = 100, justify = "RIGHT", bold = true, sort = true },
}
-- Les cases à cocher : les métiers, puis deux réglages de la liste.
local CHECKS = {}
for _, job in ipairs(JOBS) do
    CHECKS[#CHECKS + 1] = { label = job.label,
        get = function() return M.db.filters[job.key] == true end,
        flip = function() M.db.filters[job.key] = not M.db.filters[job.key] end }
end
CHECKS[#CHECKS + 1] = { label = "En sac seulement", get = function() return M.db.owned == true end,
    flip = function() M.db.owned = not M.db.owned end }
CHECKS[#CHECKS + 1] = { label = "Déjà faites", get = function() return M.db.done == true end,
    flip = function() M.db.done = not M.db.done end }

local Text, Fill = Style.Label, Style.Fill

local function ShowTip(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. row.id)
    GameTooltip:Show()
end

-- Une case à cocher, à `x` du bord gauche. Rend sa largeur, libellé compris.
function M:Checkbox(check, x)
    local r, g, b = unpack(Style.ACCENT)
    local n1, n2, n3 = unpack(Style.NEUTRAL)
    local button = CreateFrame("Button", nil, self.window)
    button:SetPoint("TOPLEFT", self.window, "TOPLEFT", x, FILTERS_TOP)
    local box = Fill(button, "BORDER", r, g, b, 1)
    box:SetSize(BOX, BOX)
    box:SetPoint("LEFT", button, "LEFT", 0, 0)
    local hole = Fill(button, "ARTWORK", PANEL[1], PANEL[2], PANEL[3], 1)
    hole:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
    hole:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
    local tick = Fill(button, "OVERLAY", r, g, b, 1)
    tick:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
    tick:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
    local label = Text(button, false, 12)
    label:SetPoint("LEFT", box, "RIGHT", 7, 0)
    label:SetText(check.label)
    local width = BOX + 7 + math.max(label:GetStringWidth(), 30)
    button:SetSize(width, BOX + 4)

    local function Show()
        local on = check.get()
        tick:SetShown(on)
        label:SetTextColor(n1, n2, n3, on and 1 or 0.45)
    end
    button:SetScript("OnClick", function()
        check.flip()
        Show()
        M.offset = 0
        M:Refresh()
    end)
    Show()
    return width
end

function M:BuildWindow()
    local r, g, b = unpack(Style.ACCENT)
    local n1, n2, n3 = unpack(Style.NEUTRAL)
    local width = 2 * PAD - COLUMN_GAP
    for _, column in ipairs(COLUMNS) do
        column.x = width - PAD + COLUMN_GAP
        width = width + column.width + COLUMN_GAP
    end

    -- Le sous-titre sert aussi à dire ce qui ne va pas (Auctionator absent, aucun prix).
    local window, subtitle = Style.Window(WINDOW_NAME, "Commissions d'artisan", width, HEADER + VISIBLE * ROW_HEIGHT + FOOTER)
    window:SetScript("OnShow", function() M:Watch(true) end)
    window:SetScript("OnHide", function() M:Watch(false) end)
    self.window, self.subtitle, self.rows, self.list, self.offset = window, subtitle, {}, {}, 0

    local x = PAD
    for _, check in ipairs(CHECKS) do x = x + self:Checkbox(check, x) + 20 end

    self.sortHeads = {} -- en-têtes cliquables, par clé de colonne : { text, mark }
    for _, column in ipairs(COLUMNS) do
        local head = Text(window, false, 10, column.justify)
        head:SetPoint("BOTTOMLEFT", window, "TOPLEFT", column.x, -(HEADER - 8))
        head:SetWidth(column.width)
        head:SetText(Style.Spaced(column.label))
        head:SetTextColor(n1, n2, n3, 0.6)
        if column.sort then
            local mark = Fill(window, "ARTWORK", r, g, b, 1)
            mark:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
            mark:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, -4)
            mark:SetHeight(2)
            local button = CreateFrame("Button", nil, window)
            button:SetPoint("TOPLEFT", head, "TOPLEFT", 0, 6)
            button:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", 0, -6)
            button:SetScript("OnClick", function()
                M.db.sort = column.key
                M.offset = 0
                M:Refresh()
            end)
            self.sortHeads[column.key] = { text = head, mark = mark }
        end
    end
    local rule = Fill(window, "BORDER", 1, 1, 1, 0.14)
    rule:SetPoint("TOPLEFT", PAD, -(HEADER - 3))
    rule:SetPoint("TOPRIGHT", -PAD, -(HEADER - 3))
    rule:SetHeight(1)

    -- Barre de défilement : la valeur du Slider est le décalage, en lignes.
    local bar = CreateFrame("Slider", nil, window)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(BAR)
    bar:SetPoint("TOPRIGHT", window, "TOPRIGHT", -5, -HEADER)
    bar:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -5, FOOTER)
    Fill(bar, "BACKGROUND", 1, 1, 1, 0.06):SetAllPoints()
    self.thumb = Fill(bar, "ARTWORK", r, g, b, 1)
    self.thumb:SetSize(BAR, 40)
    bar:SetThumbTexture(self.thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    if bar.SetObeyStepOnDrag then bar:SetObeyStepOnDrag(true) end
    bar:SetValue(0)
    bar:SetScript("OnValueChanged", function(_, value)
        local offset = math.floor(value + 0.5)
        if offset ~= M.offset then
            M.offset = offset
            M:Draw()
        end
    end)
    self.bar = bar
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * WHEEL_ROWS) end)

    window:Hide()
end

function M:Row(index)
    local row = self.rows[index]
    if row then return row end
    local window = self.window
    local r, g, b = unpack(Style.ACCENT)
    row = CreateFrame("Frame", nil, window)
    row:SetHeight(ROW_HEIGHT)
    local top = -(HEADER + (index - 1) * ROW_HEIGHT)
    row:SetPoint("TOPLEFT", window, "TOPLEFT", 0, top)
    row:SetPoint("TOPRIGHT", window, "TOPRIGHT", -(BAR + 8), top)
    if index % 2 == 0 then Fill(row, "BACKGROUND", 1, 1, 1, 0.035):SetAllPoints() end
    row.hover = Fill(row, "BORDER", r, g, b, 0.12)
    row.hover:SetAllPoints()
    row.hover:Hide()
    row.mark = Fill(row, "ARTWORK", r, g, b, 1) -- commission présente dans les sacs
    row.mark:SetPoint("TOPLEFT", 6, -3)
    row.mark:SetPoint("BOTTOMLEFT", 6, 3)
    row.mark:SetWidth(2)

    row.cells = {}
    for _, column in ipairs(COLUMNS) do
        local cell = Text(row, column.bold, column.bold and 13 or 12, column.justify)
        cell:SetPoint("LEFT", row, "LEFT", column.x, 0)
        cell:SetWidth(column.width)
        cell:SetWordWrap(false)
        row.cells[column.key] = cell
    end

    -- La ligne capte la souris pour son infobulle et son clic : elle relaie le glisser et la molette.
    row:EnableMouse(true)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta) window:GetScript("OnMouseWheel")(window, delta) end)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() window:StartMoving() end)
    row:SetScript("OnDragStop", function() window:StopMovingOrSizing() end)
    row:SetScript("OnEnter", function()
        row.hover:Show()
        if row.id then ShowTip(row) end
    end)
    row:SetScript("OnLeave", function()
        row.hover:Hide()
        GameTooltip:Hide()
    end)
    -- Clic : un point de passage chez le PNJ à qui livrer, quand son lieu est relevé.
    row:SetScript("OnMouseUp", function(_, button)
        local data = row.id and ns.WritData[row.id]
        if button == "LeftButton" and data and data.map and data.x then
            Places.Waypoint(PlaceText(data) or WritName(row.id), data.map, data.x, data.y)
        end
    end)
    self.rows[index] = row
    return row
end

-- Ordre de deux valeurs : la plus petite d'abord, une valeur absente après ; nil si elles se valent.
local function Order(x, y)
    if (x ~= nil) ~= (y ~= nil) then return x ~= nil end
    if x and x ~= y then return x < y end
    return nil
end

-- Classement : les commissions déjà faites à la fin ; sinon d'après la colonne `key`, de la moins chère à
-- la plus chère ; à égalité (ou sans valeur), d'après le prix de l'objet, puis le numéro.
local function Sorter(key)
    return function(a, b)
        if a.done ~= b.done then return not a.done end
        local first = Order(a[key], b[key])
        if first ~= nil then return first end
        local second = Order(a.auction, b.auction)
        if second ~= nil then return second end
        return a.id < b.id
    end
end

-- Remplit les lignes visibles à partir du décalage courant.
function M:Draw()
    local r, g, b = unpack(Style.ACCENT)
    local n1, n2, n3 = unpack(Style.NEUTRAL)
    local sort = self.db.sort
    for index = 1, VISIBLE do
        local row = self:Row(index)
        local position = self.offset + index
        local estimate = self.list[position]
        row:SetShown(estimate ~= nil)
        if estimate then
            local cells = row.cells
            row.id = estimate.id
            row.mark:SetShown(estimate.owned > 0)
            local name = WritName(estimate.id)
            if estimate.count > 1 then name = ("%s × %d"):format(name, estimate.count) end
            if estimate.done then name = name .. GREY .. "  faite|r" end
            cells.writ:SetText(name)
            cells.owned:SetText(estimate.owned > 0 and ("× " .. estimate.owned) or "")
            cells.place:SetText(PlaceText(estimate.data) or (GREY .. "pas encore relevé|r"))
            cells.rep:SetText(tostring(estimate.rep))
            -- Le rang ne vaut que pour les commissions qui ont une valeur dans la colonne de tri.
            cells.rank:SetText((estimate[sort] and not estimate.done) and tostring(position) or "")
            cells.buy:SetText(estimate.writ and Coins(estimate.writ) or "-")
            local stale = estimate.auction and Market.Stale(estimate.age)
            cells.item:SetText(estimate.auction and (Coins(estimate.auction) .. (stale and (GREY .. " " .. stale .. "|r") or "")) or "-")
            cells.total:SetText(estimate.total and Coins(estimate.total) or "-")

            cells.owned:SetTextColor(r, g, b)
            for _, key in ipairs({ "rank", "writ", "place", "item", "buy", "rep", "total" }) do
                cells[key]:SetTextColor(n1, n2, n3)
            end
            cells[sort]:SetTextColor(r, g, b) -- la colonne qui classe ressort en cyan
            row:SetAlpha((estimate.total and not estimate.done) and 1 or 0.45)
            if GameTooltip:IsOwned(row) then ShowTip(row) end -- la ligne survolée vient de changer de commission
        end
    end
end

-- Recalcule la liste (cases cochées, prix du moment), règle la barre, puis redessine.
function M:Refresh()
    local db, list, priced = self.db, {}, 0
    for id, data in pairs(ns.WritData) do
        if db.filters[data.job] then
            local estimate = self:Estimate(id)
            if (not db.owned or estimate.owned > 0) and (db.done or not estimate.done) then
                if estimate.total then priced = priced + 1 end
                list[#list + 1] = estimate
            end
        end
    end
    if not self.sortHeads[db.sort] then db.sort = "total" end -- réglage d'une version d'avant, quand il y avait deux colonnes de tri
    table.sort(list, Sorter(db.sort))
    self.list = list
    local good, neutral = Style.ACCENT, Style.NEUTRAL
    for key, head in pairs(self.sortHeads) do
        local active = key == db.sort
        local color = active and good or neutral
        head.text:SetTextColor(color[1], color[2], color[3], active and 1 or 0.6)
        head.mark:SetShown(active)
    end

    local last = math.max(#list - VISIBLE, 0)
    self.offset = math.min(self.offset, last)
    self.bar:SetMinMaxValues(0, last)
    self.bar:SetValue(self.offset)
    self.bar:SetShown(last > 0)
    if last > 0 then self.thumb:SetHeight(math.max(24, VISIBLE * ROW_HEIGHT * VISIBLE / #list)) end

    local problem = (#list == 0 and "Aucune commission avec ces cases cochées.")
        or (not Api() and "Auctionator n'est pas chargé : aucun prix.")
        or (priced == 0 and "Aucun prix connu : il faut un scan de l'hôtel des ventes avec Auctionator.")
    local color = problem and Style.BAD or Style.ACCENT
    self.subtitle:SetText(problem or Style.Spaced(SUBTITLE))
    self.subtitle:SetTextColor(color[1], color[2], color[3])
    self:Draw()
end

-- Tant que la fenêtre est ouverte, elle suit les noms d'objets qui arrivent, les sacs, les quêtes rendues
-- et les scans.
function M:Watch(on)
    if not on then return self:UnregisterAllEvents() end
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    self:RegisterEvent("QUEST_TURNED_IN")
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

function M:Toggle()
    if not self.window then self:BuildWindow() end
    if self.window:IsShown() then return self.window:Hide() end
    self:Refresh()
    self.window:Show()
end

M.commands = {
    commissions = M.Toggle,
    commission = M.Toggle,
    writs = M.Toggle,
}

-- Cycle de vie ------------------------------------------------------------------------------

function M:OnDisable()
    if self.window then self.window:Hide() end
end

-- Le crochet d'infobulle ne se retire pas : coupé, le module n'y ajoute simplement plus rien.
function M:OnEnable()
    if self.hooked then return end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
        self.hooked = true
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
    else
        ns.Print("commissions : ce client n'offre pas le crochet d'infobulle, seule /ljw commissions fonctionne.")
    end
end
