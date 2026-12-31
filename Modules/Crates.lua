-- Crates.lua : ce que coûte la faveur marchande, caisse détournée par caisse détournée.
--
-- Une caisse détournée se remplit avec UN lot de ressources au choix, devient une caisse scellée, et
-- se rend contre de la faveur marchande (Dokimi à la Croisée, Marcy Baker aux Trois chemins).
-- Le module prend le prix de chaque lot chez Auctionator, garde le moins cher, et le rapporte aux
-- faveurs obtenues : dans l'infobulle de la caisse, et en liste avec /ljw caisses.
--
-- D'où viennent les chiffres (relevés le 2026-11-28, voir tasks/todo.md) :
--   * contenu des caisses : NaowhForever_QoL/Loot/WaylaidCratesData.lua (tiré du client 1.60.1),
--     recoupé avec method.gg ; recopié ici pour ne pas dépendre d'une table interne de Naowh ;
--   * faveurs : guide Wowhead « Durotar Supply and Logistics » pour apprenti et compagnon (5 et 10 en
--     caisse blanche, le double en verte) ; expert et artisan prolongent la règle d'après
--     wow-professions.com et un commentaire Wowhead, pas vérifiés en jeu.
-- Le coût par faveur est le prix du lot divisé par les faveurs, rien d'autre. Les quelques pièces
-- rendues avec la caisse (2 pa 50 pour 5 faveurs d'après le web) n'en sont pas déduites : une
-- première version le faisait, et affichait « 0 » pour un lot à 2 pa 36 (retour de LJ, 2026-11-28).
-- Les prix sont ceux du dernier scan d'Auctionator, pas ceux du moment.
local _, ns = ...

local Style, Market = ns.Style, ns.Market

local M = ns:NewModule("Crates", {
    filters = { min = true, herb = true, cc = true, inge = true, ench = true }, -- métiers cochés dans la fenêtre
    sort = "perFavor", -- colonne de tri de la fenêtre : "perFavor" ou "withCrate"
})

local FAVOR_PER_TIER = 5  -- faveurs d'une caisse blanche, par rang ; une verte en rapporte le double
local GREEN_FROM = 248702 -- à partir de ce numéro : étoffes, lingots, composants, des caisses vertes
local GREY = "|cff808080"

-- [caisse] = { tier = rang (1 apprenti, 2 compagnon, 3 expert, 4 artisan), { objet, quantité }, ... }
local CRATES = {
    [248682] = { tier = 1, { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } }, -- plantes
    [248683] = { tier = 1, { 2770, 20 }, { 2771, 20 } },                                         -- minerai
    [248684] = { tier = 1, { 2589, 40 }, { 2318, 20 } },                                         -- textiles
    [248685] = { tier = 1, { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } },            -- curiosités
    [248686] = { tier = 2, { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } },
    [248687] = { tier = 2, { 2775, 10 }, { 2772, 20 } },
    [248688] = { tier = 2, { 2592, 20 }, { 4306, 40 }, { 2319, 20 } },
    [248689] = { tier = 2, { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } },
    [248690] = { tier = 3, { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } },             -- plantes terreuses
    [248691] = { tier = 3, { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } },             -- plantes à fleurs
    [248692] = { tier = 3, { 2776, 10 }, { 3858, 20 } },
    [248693] = { tier = 3, { 4338, 40 }, { 4234, 20 } },
    [248694] = { tier = 3, { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } },
    [248695] = { tier = 4, { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } },
    [248696] = { tier = 4, { 13463, 20 }, { 13465, 20 }, { 13466, 20 }, { 13467, 20 } },
    [248697] = { tier = 4, { 7911, 10 }, { 10620, 20 }, { 11370, 20 } },
    [248698] = { tier = 4, { 14047, 40 }, { 4304, 20 }, { 8170, 20 } },
    [248699] = { tier = 4, { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } },
    [248702] = { tier = 1, { 4231, 2 }, { 2996, 20 } },                                          -- étoffes
    [248703] = { tier = 1, { 2840, 20 }, { 3576, 20 }, { 2841, 10 } },                           -- lingots
    [248704] = { tier = 1, { 4359, 16 }, { 4361, 16 }, { 4363, 4 } },                            -- composants
    [248705] = { tier = 2, { 2997, 6 }, { 4305, 10 }, { 4233, 2 } },
    [248706] = { tier = 2, { 2842, 10 }, { 3575, 20 } },
    [248707] = { tier = 2, { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } },
    [248708] = { tier = 3, { 4339, 8 }, { 4236, 2 } },
    [248709] = { tier = 3, { 3860, 20 }, { 3859, 15 }, { 3577, 10 } },
    [248710] = { tier = 3, { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } },
    [248711] = { tier = 4, { 14048, 8 }, { 8172, 2 } },
    [248712] = { tier = 4, { 11371, 2 }, { 6037, 10 }, { 12359, 20 } },
    [248713] = { tier = 4, { 15994, 5 }, { 18631, 5 }, { 16000, 2 } },
}

-- Métiers, pour les filtres de la fenêtre. Textiles et étoffes acceptent au choix un lot de tissu ou
-- un lot de cuir : ils vont ensemble. Les lingots sont rangés avec le minerai (regroupement validé
-- par LJ le 2026-11-28).
local JOBS = {
    { key = "min", label = "Minage", crates = { 248683, 248687, 248692, 248697, 248703, 248706, 248709, 248712 } },
    { key = "herb", label = "Herboristerie", crates = { 248682, 248686, 248690, 248691, 248695, 248696 } },
    { key = "cc", label = "Couture et cuir", crates = { 248684, 248688, 248693, 248698, 248702, 248705, 248708, 248711 } },
    { key = "inge", label = "Ingénierie", crates = { 248704, 248707, 248710, 248713 } },
    { key = "ench", label = "Enchantement", crates = { 248685, 248689, 248694, 248699 } },
}
local JOB_OF = {}
for _, job in ipairs(JOBS) do
    for _, id in ipairs(job.crates) do JOB_OF[id] = job.key end
end

local function Favor(id)
    return FAVOR_PER_TIER * CRATES[id].tier * (id >= GREEN_FROM and 2 or 1)
end

-- Prix ------------------------------------------------------------------------------------

-- Lus chez Auctionator : voir Market.lua.
local Api, Price, PriceAge = Market.Api, Market.Price, Market.PriceAge

-- Estimation d'une caisse : { id, favor } et, si au moins un lot a un prix,
-- { item, count, total = prix du lot le moins cher, perFavor = total / faveurs, age } en cuivre.
-- `crate` est le prix de la caisse vide à l'hôtel des ventes, s'il est connu ; avec les deux,
-- withCrate = (crate + total) / faveurs : ce que coûte la faveur quand il faut aussi acheter la caisse.
function M:Estimate(id)
    local estimate = { id = id, favor = Favor(id), crate = Price(id) }
    for _, fill in ipairs(CRATES[id]) do
        local price = Price(fill[1])
        local total = price and price * fill[2]
        if total and (not estimate.total or total < estimate.total) then
            estimate.item, estimate.count, estimate.total = fill[1], fill[2], total
        end
    end
    if estimate.total then
        estimate.perFavor = estimate.total / estimate.favor
        if estimate.crate then estimate.withCrate = (estimate.crate + estimate.total) / estimate.favor end
        estimate.age = PriceAge(estimate.item)
    end
    return estimate
end

-- Textes ----------------------------------------------------------------------------------

-- Un nom d'objet peut manquer le temps que le client le charge : la fenêtre se redessine quand il
-- arrive (GET_ITEM_INFO_RECEIVED).
local Coins, ItemName = Market.Coins, Market.ItemName

-- « Caisse détournée : lingots d'apprenti » -> « lingots d'apprenti ».
local function CrateName(id)
    local name = ItemName(id)
    if not name then return "caisse " .. id end
    return name:match(":%s*(.+)$") or name
end

local function FillText(estimate)
    return ("%d × %s"):format(estimate.count, ItemName(estimate.item) or ("objet " .. estimate.item))
end

-- Âge du prix quand il mérite d'être signalé (« 5 j », « +21 j »), sinon nil.
local function Stale(estimate)
    return Market.Stale(estimate.age)
end

-- Infobulle --------------------------------------------------------------------------------

local function OnItemTooltip(tooltip, data)
    local id = data and data.id
    if not id or (issecretvalue and issecretvalue(id)) then return end
    if not (CRATES[id] and M.db and M.db.enabled and tooltip.AddDoubleLine) then return end
    local estimate = M:Estimate(id)
    local r, g, b = unpack(Style.GOOD)
    tooltip:AddDoubleLine("LJW : faveur marchande", tostring(estimate.favor), r, g, b, 1, 1, 1)
    if estimate.perFavor then
        local stale = Stale(estimate)
        tooltip:AddDoubleLine("  " .. FillText(estimate), Coins(estimate.total), 1, 1, 1, 1, 1, 1)
        tooltip:AddDoubleLine("  par faveur" .. (stale and (" (prix de " .. stale .. ")") or ""), Coins(estimate.perFavor),
            1, 1, 1, r, g, b)
        if estimate.withCrate then
            tooltip:AddDoubleLine("  par faveur, caisse achetée " .. Coins(estimate.crate), Coins(estimate.withCrate),
                1, 1, 1, r, g, b)
        end
    else
        tooltip:AddLine(Api() and "  aucun prix connu pour ses lots" or "  Auctionator absent : pas de prix", 0.5, 0.5, 0.5)
    end
end

-- Fenêtre -----------------------------------------------------------------------------------
-- /ljw caisses ouvre ou ferme un tableau : une ligne par caisse, de la faveur la moins chère à la
-- plus chère, les caisses sans prix connu à la fin. Des cases à cocher filtrent par métier, la liste
-- défile à la molette ou à la barre, et survoler une ligne montre l'infobulle de la caisse.
--
-- Défilement « virtuel » : VISIBLE lignes fixes, que l'on remplit à partir d'un décalage dans la
-- liste triée. La barre est un Slider du client, qui gère lui-même le glisser.

local WINDOW_NAME = "LJWCratesWindow"
local PAD = Style.WINDOW_PAD -- marge intérieure
local FILTERS_TOP = -62 -- haut de la rangée de cases à cocher
local HEADER = 112      -- titre, sous-titre, filtres et en-têtes de colonnes
local FOOTER = 12
local ROW_HEIGHT = 22
local VISIBLE = 12      -- lignes affichées à la fois
local WHEEL_ROWS = 2    -- lignes par cran de molette
local COLUMN_GAP = 10
local BOX = 14          -- côté d'une case à cocher
local BAR = 6           -- largeur de la barre de défilement
local REFRESH_DELAY = 0.3
local PANEL = Style.PANEL
local UNCOMMON = { 0.12, 1, 0 } -- le vert des objets inhabituels : caisses qui rapportent double
local SUBTITLE = "ce que coûte la faveur marchande"
local COLUMNS = {
    { key = "rank", label = "", width = 22, justify = "RIGHT" },
    { key = "crate", label = "caisse", width = 170, justify = "LEFT" },
    { key = "owned", label = "sac", width = 40, justify = "CENTER" },
    { key = "fill", label = "lot le moins cher", width = 200, justify = "LEFT" },
    { key = "total", label = "prix", width = 76, justify = "RIGHT" },       -- du lot
    { key = "buy", label = "achat", width = 76, justify = "RIGHT" },        -- de la caisse vide, à l'hôtel des ventes
    { key = "favor", label = "faveurs", width = 66, justify = "RIGHT" },
    -- Les deux colonnes de tri : un clic sur l'en-tête classe la liste d'après elle.
    { key = "perFavor", label = "par faveur", width = 100, justify = "RIGHT", bold = true, sort = true },   -- prix / faveurs
    { key = "withCrate", label = "avec achat", width = 100, justify = "RIGHT", bold = true, sort = true },  -- (achat + prix) / faveurs
}

-- Habillage commun des fenêtres : voir Style.lua.
local Text, Fill = Style.Label, Style.Fill

local function ShowTip(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. row.id)
    GameTooltip:Show()
end

-- Une case à cocher de métier, à `x` du bord gauche. Rend sa largeur, libellé compris.
function M:Checkbox(job, x)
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
    label:SetText(job.label)
    local width = BOX + 7 + math.max(label:GetStringWidth(), 30)
    button:SetSize(width, BOX + 4)

    local function Show()
        local on = M.db.filters[job.key] == true
        tick:SetShown(on)
        label:SetTextColor(n1, n2, n3, on and 1 or 0.45)
    end
    button:SetScript("OnClick", function()
        M.db.filters[job.key] = not M.db.filters[job.key]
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
    local window, subtitle = Style.Window(WINDOW_NAME, "Caisses détournées", width, HEADER + VISIBLE * ROW_HEIGHT + FOOTER)
    window:SetScript("OnShow", function() M:Watch(true) end)
    window:SetScript("OnHide", function() M:Watch(false) end)
    self.window, self.subtitle, self.rows, self.list, self.offset = window, subtitle, {}, {}, 0

    local x = PAD
    for _, job in ipairs(JOBS) do x = x + self:Checkbox(job, x) + 22 end

    self.sortHeads = {} -- en-têtes cliquables, par clé de colonne : { text, mark }
    for _, column in ipairs(COLUMNS) do
        local head = Text(window, false, 10, column.justify)
        head:SetPoint("BOTTOMLEFT", window, "TOPLEFT", column.x, -(HEADER - 8))
        head:SetWidth(column.width)
        head:SetText(Style.Spaced(column.label))
        head:SetTextColor(n1, n2, n3, 0.6)
        if column.sort then
            -- Un trait cyan sous l'en-tête de la colonne qui classe la liste.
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
    row.mark = Fill(row, "ARTWORK", r, g, b, 1) -- caisse présente dans les sacs
    row.mark:SetPoint("TOPLEFT", 6, -3)
    row.mark:SetPoint("BOTTOMLEFT", 6, 3)
    row.mark:SetWidth(2)

    row.cells = {}
    for _, column in ipairs(COLUMNS) do
        local cell = Text(row, column.bold, column.bold and 13 or 12, column.justify)
        cell:SetPoint("LEFT", row, "LEFT", column.x, 0)
        cell:SetWidth(column.width)
        row.cells[column.key] = cell
    end

    -- La ligne capte la souris pour son infobulle : elle relaie le glisser et la molette à la fenêtre.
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
    self.rows[index] = row
    return row
end

-- Ordre de deux valeurs : la plus petite d'abord, une valeur absente après ; nil si elles se valent.
local function Order(x, y)
    if (x ~= nil) ~= (y ~= nil) then return x ~= nil end
    if x and x ~= y then return x < y end
    return nil
end

-- Classement d'après la colonne `key`, de la faveur la moins chère à la plus chère ; à égalité (ou
-- sans valeur dans cette colonne), d'après le coût par faveur du lot seul, puis le numéro de caisse.
local function Sorter(key)
    return function(a, b)
        local first = Order(a[key], b[key])
        if first ~= nil then return first end
        local second = Order(a.perFavor, b.perFavor)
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
            local owned = C_Item.GetItemCount(estimate.id)
            row.id = estimate.id
            row.mark:SetShown(owned > 0)
            cells.crate:SetText(CrateName(estimate.id))
            cells.owned:SetText(owned > 0 and ("× " .. owned) or "")
            cells.favor:SetText(tostring(estimate.favor))
            -- Le rang ne vaut que pour les caisses qui ont une valeur dans la colonne de tri.
            cells.rank:SetText(estimate[sort] and tostring(position) or "")
            cells.buy:SetText(estimate.crate and Coins(estimate.crate) or "-")
            cells.withCrate:SetText(estimate.withCrate and Coins(estimate.withCrate) or "-")
            if estimate.perFavor then
                local stale = Stale(estimate)
                cells.fill:SetText(FillText(estimate) .. (stale and (GREY .. "  " .. stale .. "|r") or ""))
                cells.total:SetText(Coins(estimate.total))
                cells.perFavor:SetText(Coins(estimate.perFavor))
            else
                cells.fill:SetText("aucun prix connu")
                cells.total:SetText("")
                cells.perFavor:SetText("-")
            end

            local crate = estimate.id >= GREEN_FROM and UNCOMMON or Style.NEUTRAL
            cells.crate:SetTextColor(crate[1], crate[2], crate[3])
            cells.owned:SetTextColor(r, g, b)
            for _, key in ipairs({ "rank", "fill", "total", "buy", "favor", "perFavor", "withCrate" }) do
                cells[key]:SetTextColor(n1, n2, n3)
            end
            cells[sort]:SetTextColor(r, g, b) -- la colonne qui classe ressort en cyan
            row:SetAlpha(estimate.perFavor and 1 or 0.45)
            if GameTooltip:IsOwned(row) then ShowTip(row) end -- la ligne survolée vient de changer de caisse
        end
    end
end

-- Recalcule la liste (métiers cochés, prix du moment), règle la barre, puis redessine.
function M:Refresh()
    local filters, list, priced = self.db.filters, {}, 0
    for id in pairs(CRATES) do
        if filters[JOB_OF[id]] then
            local estimate = self:Estimate(id)
            if estimate.perFavor then priced = priced + 1 end
            list[#list + 1] = estimate
        end
    end
    if not self.sortHeads[self.db.sort] then self.db.sort = "perFavor" end -- réglage inconnu ou abîmé
    table.sort(list, Sorter(self.db.sort))
    self.list = list
    local good, neutral = Style.ACCENT, Style.NEUTRAL
    for key, head in pairs(self.sortHeads) do
        local active = key == self.db.sort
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

    local problem = (not Api() and "Auctionator n'est pas chargé : aucun prix.")
        or (#list > 0 and priced == 0 and "Aucun prix connu : il faut un scan de l'hôtel des ventes avec Auctionator.")
    local color = problem and Style.BAD or Style.ACCENT
    self.subtitle:SetText(problem or Style.Spaced(SUBTITLE))
    self.subtitle:SetTextColor(color[1], color[2], color[3])
    self:Draw()
end

-- Tant que la fenêtre est ouverte, elle suit les noms d'objets qui arrivent, les sacs et les scans.
function M:Watch(on)
    if not on then return self:UnregisterAllEvents() end
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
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
    caisses = M.Toggle,
    crates = M.Toggle,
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
        ns.Print("caisses : ce client n'offre pas le crochet d'infobulle, seule /ljw caisses fonctionne.")
    end
end
