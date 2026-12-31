-- Training.lua : le planificateur d'entraînement. Quels sorts de classe le personnage peut apprendre, à
-- quel niveau, et pour combien.
--
-- Repris de NaowhForever_Training (Plan.lua, Trainer.lua, TrainerPanel.lua, et le contrôle des rangs de
-- NaowhForever_QoL/Questing/Trainer.lua) le 2026-11-29, à la demande de LJ, qui supprime cet addon. Sans
-- les builds de talents : seulement les sorts du personnage courant.
--   * un sort est connu si lui-même ou un rang supérieur est dans le grimoire (C_SpellBook.IsSpellKnown) ;
--   * sinon il est, dans cet ordre : passé (écarté par le joueur), lié à un talent non pris, plus tard
--     (plus de SOON niveaux au-dessus), bientôt, bloqué par un rang précédent, ou disponible maintenant ;
--   * le prix est celui relevé chez l'entraîneur avec ce personnage (remise de réputation comprise), à
--     défaut celui des données.
-- Quatre affichages : la fenêtre (/ljw sorts), la carte d'alerte au passage de niveau, le panneau chez
-- l'entraîneur, et la mise des rangs les plus hauts dans les barres d'action (/ljw sorts rangs).
local _, ns = ...

local Style, Market = ns.Style, ns.Market

local M = ns:NewModule("Training", {
    alert = true, -- carte d'alerte au passage de niveau
    panel = true, -- panneau à côté de la fenêtre de l'entraîneur
    prices = {},  -- [personnage][sort] = prix réellement demandé par l'entraîneur, en cuivre
    skips = {},   -- [personnage][sort] = vrai : sort que le joueur ne compte pas apprendre
})

local CYAN, NEUTRAL, PANEL = Style.GOOD, Style.NEUTRAL, Style.PANEL
local ACCENT = Style.ACCENT -- dans la fenêtre : l'or avec les cadres peints, sinon le cyan
local GREY, GOLD, RED, GREEN = { 0.56, 0.6, 0.63 }, { 1, 0.82, 0.29 }, { 1, 0.44, 0.44 }, { 0.3, 0.95, 0.45 }
local LEVEL, SPELL, COST = 1, 2, 3 -- rangs dans une entrée des données
local SOON = 2                     -- « bientôt » : dans les deux niveaux
local MAX_LEVEL = 60
local ACTION_SLOTS = 180           -- emplacements des barres d'action au clavier
local ALERT_HOLD, CONFIRM_FOR = 20, 5
local SERVICE_KINDS = { available = true, unavailable = true, used = true, header = true }

-- Personnage et données ---------------------------------------------------------------------------

-- La table du personnage courant dans `M.db[name]` ; une table jetable tant que son identifiant manque.
local function Store(name)
    local guid = UnitGUID("player")
    if not guid then return {} end
    local root = M.db[name]
    root[guid] = root[guid] or {}
    return root[guid]
end

local function ClassSpells()
    local _, _, classID = UnitClass("player")
    return ns.TrainingData[classID] or {}
end

local function Price(entry)
    return Store("prices")[entry[SPELL]] or entry[COST] or 0
end

local function Coins(copper)
    return Market.Coins(copper)
end

-- Une somme en toutes lettres, pour les textes que l'on espace (les cartes d'alerte).
local function Gold(copper)
    copper = math.floor(copper + 0.5)
    local parts = {}
    if copper >= 10000 then parts[#parts + 1] = math.floor(copper / 10000) .. " po" end
    if copper % 10000 >= 100 then parts[#parts + 1] = math.floor(copper % 10000 / 100) .. " pa" end
    if copper % 100 > 0 or #parts == 0 then parts[#parts + 1] = (copper % 100) .. " pc" end
    return table.concat(parts, " ")
end

local function SpellName(spell)
    return C_Spell.GetSpellName(spell) or ("sort " .. spell)
end

local function Rank(spell)
    local text = C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(spell)
    return text ~= "" and text or nil
end

local function CountText(count)
    return count == 1 and "1 sort" or (count .. " sorts")
end

-- Plan --------------------------------------------------------------------------------------------

local function ForMyRace(entry, race)
    if not entry.races then return true end
    for _, id in ipairs(entry.races) do
        if id == race then return true end
    end
    return false
end

-- Mes sorts, et pour chaque sort celui qui lui succède (le rang suivant).
local function MySpells()
    local _, _, race = UnitRace("player")
    local mine, after = {}, {}
    for _, entry in ipairs(ClassSpells()) do
        if ForMyRace(entry, race) then
            mine[#mine + 1] = entry
            if entry.needs then after[entry.needs] = entry[SPELL] end
        end
    end
    return mine, after
end

-- Parcouru depuis la fin : un rang compte comme connu dès qu'un rang supérieur l'est, car certains
-- remplacent le précédent dans le grimoire.
local function Known(mine, after)
    local known = {}
    for index = #mine, 1, -1 do
        local entry = mine[index]
        local spell = entry[SPELL]
        known[spell] = C_SpellBook.IsSpellKnown(spell) or known[after[spell]]
            or (entry.replacedBy and C_SpellBook.IsSpellKnown(entry.replacedBy)) or false
    end
    return known
end

local function StateOf(entry, level, known, skipped)
    if skipped[entry[SPELL]] then return "skipped" end
    if entry.talent and not C_SpellBook.IsSpellKnown(entry.talent) then return "talent" end
    if entry[LEVEL] > level + SOON then return "later" end
    if entry[LEVEL] > level then return "soon" end
    -- Rang précédent : absent des données (un rang 1 donné au niveau 1), on demande au grimoire.
    local before = entry.needs
    if before and not (known[before] or (known[before] == nil and C_SpellBook.IsSpellKnown(before))) then
        return "rank"
    end
    return "now"
end

-- { now, rank, soon, later, talent, skipped, learned } : des listes d'entrées, dans l'ordre des données.
function M:Plan(level)
    level = level or UnitLevel("player")
    local skipped = Store("skips")
    local mine, after = MySpells()
    local known = Known(mine, after)
    local plan = { now = {}, rank = {}, soon = {}, later = {}, talent = {}, skipped = {}, learned = {}, level = level }
    for _, entry in ipairs(mine) do
        local list = known[entry[SPELL]] and plan.learned or plan[StateOf(entry, level, known, skipped)]
        list[#list + 1] = entry
    end
    return plan
end

local function Total(list)
    local total = 0
    for _, entry in ipairs(list) do total = total + Price(entry) end
    return total
end

-- Ce qu'il reste à payer jusqu'au niveau maximal : sans les sorts passés ni ceux liés à un talent.
local function ToMax(plan)
    return Total(plan.now) + Total(plan.rank) + Total(plan.soon) + Total(plan.later)
end

-- Les sorts de la prochaine visite : ceux disponibles maintenant, sinon ceux du prochain niveau qui en
-- apporte (second retour : ce niveau).
local function NextVisit(plan)
    if #plan.now > 0 then return plan.now, nil end
    local first = plan.soon[1] or plan.later[1]
    if not first then return {}, nil end
    local list = {}
    for _, source in ipairs({ plan.soon, plan.later }) do
        for _, entry in ipairs(source) do
            if entry[LEVEL] == first[LEVEL] then list[#list + 1] = entry end
        end
    end
    return list, first[LEVEL]
end

-- Passe un sort, ou le remet. `allRanks` : tous les sorts de la classe qui portent le même nom.
function M:SetSkipped(spell, allRanks, on)
    local skipped = Store("skips")
    local name = SpellName(spell)
    for _, entry in ipairs(ClassSpells()) do
        if entry[SPELL] == spell or (allRanks and SpellName(entry[SPELL]) == name) then
            skipped[entry[SPELL]] = on or nil
        end
    end
    self:RefreshSoon()
end

-- Entraîneur : prix réels ---------------------------------------------------------------------------
-- La liste de l'entraîneur ne donne pas de numéro de sort : on rapproche par nom et niveau requis.

local function SpellsByService()
    local byKey = {}
    for _, entry in ipairs(ClassSpells()) do
        local name = C_Spell.GetSpellName(entry[SPELL])
        if name then
            local key = name .. "|" .. entry[LEVEL]
            byKey[key] = byKey[key] or entry[SPELL]
        end
    end
    return byKey
end

-- Nom, état et icône d'une ligne de l'entraîneur. L'ordre des valeurs rendues n'est pas sûr sur ce
-- client : l'état et l'icône sont cherchés parmi elles (méthode de Naowh).
local function ServiceInfo(index)
    local values = { GetTrainerServiceInfo(index) }
    local kind, icon
    for position = 2, #values do
        local value = values[position]
        if not kind and type(value) == "string" and SERVICE_KINDS[value] then kind = value end
        if not icon and type(value) == "number" and value > 1000 then icon = value end
    end
    return values[1], kind, icon, tonumber(values[4]) or 0
end

local function ScanTrainer()
    if IsTradeskillTrainer and IsTradeskillTrainer() then return false end
    local byKey, prices, changed = SpellsByService(), Store("prices"), false
    for index = 1, GetNumTrainerServices() do
        local name, _, _, level = ServiceInfo(index)
        local spell = name and byKey[name .. "|" .. level]
        local cost = spell and GetTrainerServiceCost(index)
        if cost and prices[spell] ~= cost then
            prices[spell] = cost
            changed = true
        end
    end
    return changed
end

-- Les sorts que l'entraîneur ouvert peut m'apprendre maintenant.
local function Offers()
    local byKey, offers, mine = SpellsByService(), {}, UnitLevel("player")
    for index = 1, GetNumTrainerServices() do
        local name, kind, icon, level = ServiceInfo(index)
        local spell = name and byKey[name .. "|" .. level]
        local open = kind == "available" or (kind == nil and level <= mine and not (spell and C_SpellBook.IsSpellKnown(spell)))
        if name and level > 0 and open then
            offers[#offers + 1] = { index = index, name = name, level = level, icon = icon, spell = spell,
                cost = GetTrainerServiceCost(index) or 0 }
        end
    end
    return offers
end

local function IsClassTrainer()
    if IsTradeskillTrainer and IsTradeskillTrainer() then return false end
    local byKey = SpellsByService()
    for index = 1, GetNumTrainerServices() do
        local name, _, _, level = ServiceInfo(index)
        if name and byKey[name .. "|" .. level] then return true end
    end
    return false
end

-- Rangs dans les barres -----------------------------------------------------------------------------
-- Remplace dans les barres d'action le rang le plus haut qui s'y trouve par le rang le plus haut connu.
-- Un rang inférieur posé exprès à côté du plus haut n'est pas touché.

local function RankNumber(text)
    return tonumber(text and text:match("%d+")) or 0
end

local function HighestRanks()
    local best = {}
    local bank = Enum.SpellBookSpellBank.Player
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if info and not info.isGuild then
            for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = C_SpellBook.GetSpellBookItemInfo(slot, bank)
                if item and item.itemType == Enum.SpellBookItemType.Spell and not item.isPassive and item.name then
                    local rank = RankNumber(item.subName)
                    if not best[item.name] or rank > best[item.name].rank then
                        best[item.name] = { rank = rank, spell = item.actionID }
                    end
                end
            end
        end
    end
    return best
end

local function RankUpgrades()
    local best, found, onBars, upgrades = HighestRanks(), {}, {}, {}
    for slot = 1, ACTION_SLOTS do
        local kind, id = GetActionInfo(slot)
        if kind == "spell" and id and not (issecretvalue and issecretvalue(id)) then
            local name, rank = C_Spell.GetSpellName(id), Rank(id)
            if name and best[name] and rank then
                found[#found + 1] = { slot = slot, name = name, id = id, rank = RankNumber(rank) }
            end
        end
    end
    for _, action in ipairs(found) do onBars[action.name] = math.max(onBars[action.name] or 0, action.rank) end
    for _, action in ipairs(found) do
        local top = best[action.name]
        if top.spell ~= action.id and top.rank > action.rank and action.rank == onBars[action.name] then
            upgrades[#upgrades + 1] = { slot = action.slot, name = action.name, spell = top.spell }
        end
    end
    return upgrades
end

function M:PutRanks()
    if InCombatLockdown() then return ns.Print("sorts : impossible de toucher aux barres en combat.") end
    local ok, upgrades = pcall(RankUpgrades)
    if not ok then return ns.Print("sorts : lecture des barres impossible (" .. tostring(upgrades) .. ").") end
    if #upgrades == 0 then return ns.Print("sorts : tes barres ont déjà les rangs les plus hauts.") end
    local names, seen = {}, {}
    ClearCursor()
    for _, upgrade in ipairs(upgrades) do
        C_Spell.PickupSpell(upgrade.spell)
        PlaceAction(upgrade.slot)
        ClearCursor()
        if not seen[upgrade.name] then
            seen[upgrade.name] = true
            names[#names + 1] = upgrade.name
        end
    end
    ns.Print(("sorts : %d emplacement(s) passé(s) au rang le plus haut (%s)."):format(#upgrades, table.concat(names, ", ")))
end

-- Fenêtre -----------------------------------------------------------------------------------------

local WINDOW_NAME = "LJWTrainingWindow"
local WIDTH, HEIGHT, PAD = 600, 600, Style.WINDOW_PAD
local LIST_TOP, LINE = 134, 22
local VISIBLE = math.floor((HEIGHT - LIST_TOP - PAD) / LINE)
local SECTIONS = {
    { key = "now", title = "disponible maintenant" },
    { key = "rank", title = "demande un rang précédent" },
    { key = "soon", title = "bientôt" },
    { key = "later", title = "plus tard", byLevel = true },
    { key = "talent", title = "demande un talent" },
    { key = "skipped", title = "passés" },
}

local function Reason(entry, state)
    if state == "rank" then
        return ("d'abord %s%s"):format(SpellName(entry.needs), Rank(entry.needs) and (" (" .. Rank(entry.needs) .. ")") or "")
    elseif state == "talent" then
        return "talent : " .. SpellName(entry.talent)
    elseif state == "soon" or state == "later" then
        return "niveau " .. entry[LEVEL]
    elseif state == "skipped" then
        return "passé · clic droit pour le remettre"
    end
    return Rank(entry[SPELL]) or ""
end

local function PriceText(entry)
    if entry.quest then return "quête" end
    local price = Price(entry)
    return price > 0 and Coins(price) or "chez l'entraîneur"
end

function M:BuildWindow()
    local window, subtitle = Style.Window(WINDOW_NAME, "Entraînement", WIDTH, HEIGHT)
    self.subtitle = subtitle
    local function Text(bold, size, color, justify)
        local text = Style.Label(window, bold, size, justify)
        text:SetTextColor(color[1], color[2], color[3])
        return text
    end
    self.kicker = Text(false, 10, ACCENT)
    self.kicker:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -58)
    self.cost = Text(true, 22, ACCENT)
    self.cost:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -72)
    self.note = Text(false, 12, GREY)
    self.note:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -102)
    local right = Text(false, 10, ACCENT, "RIGHT")
    right:SetPoint("TOPRIGHT", window, "TOPRIGHT", -PAD, -58)
    right:SetText(Style.Spaced("reste jusqu'au " .. MAX_LEVEL))
    self.rest = Text(true, 15, NEUTRAL, "RIGHT")
    self.rest:SetPoint("TOPRIGHT", window, "TOPRIGHT", -PAD, -74)
    self.money = Text(false, 12, GREY, "RIGHT")
    self.money:SetPoint("TOPRIGHT", window, "TOPRIGHT", -PAD, -102)
    local rule = Style.Fill(window, "ARTWORK", 1, 1, 1, 0.1)
    rule:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -(LIST_TOP - 8))
    rule:SetPoint("TOPRIGHT", window, "TOPRIGHT", -PAD, -(LIST_TOP - 8))
    rule:SetHeight(1)

    self.lines = {}
    for index = 1, VISIBLE do
        local row = CreateFrame("Button", nil, window)
        row:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -(LIST_TOP + (index - 1) * LINE))
        row:SetSize(WIDTH - 2 * PAD - 12, LINE)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        Style.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.05):SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.name = Style.Label(row, false, 12)
        row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
        row.name:SetWidth(230)
        row.sub = Style.Label(row, false, 11)
        row.sub:SetPoint("LEFT", row, "LEFT", 258, 0)
        row.sub:SetWidth(190)
        row.sub:SetTextColor(GREY[1], GREY[2], GREY[3])
        row.price = Style.Label(row, true, 12, "RIGHT")
        row.price:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        row.price:SetWidth(110)
        row:SetScript("OnClick", function(self, button)
            local item = self.item
            if not item then return end
            if item.entry and button == "RightButton" then
                M:SetSkipped(item.entry[SPELL], IsShiftKeyDown(), item.state ~= "skipped")
            elseif item.level then
                M.expanded[item.level] = not M.expanded[item.level] or nil
                M:RefreshWindow()
            end
        end)
        row:SetScript("OnEnter", function(self)
            local item = self.item
            if not (item and item.entry) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(item.entry[SPELL])
            if item.state == "rank" or item.state == "talent" then
                GameTooltip:AddLine(Reason(item.entry, item.state), RED[1], RED[2], RED[3], true)
            elseif item.entry.quest then
                GameTooltip:AddLine("Donné par une quête, pas par un entraîneur.", GOLD[1], GOLD[2], GOLD[3], true)
            end
            GameTooltip:AddLine("Clic droit : le passer (Maj : tous ses rangs).", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.lines[index] = row
    end

    local bar = CreateFrame("Slider", nil, window)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(4)
    bar:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -LIST_TOP)
    bar:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -6, PAD)
    Style.Fill(bar, "BACKGROUND", 1, 1, 1, 0.06):SetAllPoints()
    local thumb = Style.Fill(bar, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    thumb:SetSize(4, 40)
    bar:SetThumbTexture(thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    if bar.SetObeyStepOnDrag then bar:SetObeyStepOnDrag(true) end
    bar:SetValue(0)
    bar:SetScript("OnValueChanged", function(_, value)
        local offset = math.floor(value + 0.5)
        if offset ~= M.offset then
            M.offset = offset
            M:DrawList()
        end
    end)
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * 3) end)
    window:Hide()
    self.window, self.bar, self.offset, self.expanded, self.items = window, bar, 0, {}, {}
end

function M:DrawList()
    for index, row in ipairs(self.lines) do
        local item = self.items[index + self.offset]
        row.item = item
        row:SetShown(item ~= nil)
        if item then
            row.icon:SetShown(item.entry ~= nil)
            if item.header then
                row.name:SetText(Style.Spaced(item.header))
                row.name:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
                row.sub:SetText(item.note or "")
                row.price:SetText("")
            elseif item.level then
                row.name:SetText(("%s niveau %d"):format(M.expanded[item.level] and "-" or "+", item.level))
                row.name:SetTextColor(NEUTRAL[1], NEUTRAL[2], NEUTRAL[3])
                row.sub:SetText(CountText(item.count))
                row.price:SetText(Coins(item.cost))
                row.price:SetTextColor(GREY[1], GREY[2], GREY[3])
            else
                local entry, dim = item.entry, item.state ~= "now"
                row.icon:SetTexture(C_Spell.GetSpellTexture(entry[SPELL]) or 134400)
                row.icon:SetDesaturated(dim)
                row.name:SetText(SpellName(entry[SPELL]))
                row.name:SetTextColor(unpack(dim and GREY or NEUTRAL))
                row.sub:SetText(Reason(entry, item.state))
                row.price:SetText(PriceText(entry))
                row.price:SetTextColor(unpack(dim and GREY or NEUTRAL))
            end
        end
    end
end

function M:RefreshWindow()
    if not (self.window and self.window:IsShown()) then return end
    local plan = self:Plan()
    local money = GetMoney()
    local className = UnitClass("player")
    self.subtitle:SetText(("%s, niveau %d · clic droit sur un sort pour le passer · prix de ton entraîneur une fois visité"):format(
        className or "?", plan.level))

    local visit, level = NextVisit(plan)
    local cost = Total(visit)
    self.kicker:SetText(Style.Spaced(level and ("prochaine visite, niveau " .. level) or "prochaine visite"))
    if #visit == 0 then
        self.cost:SetText("Plus rien à apprendre")
        self.note:SetText("")
    else
        self.cost:SetText(cost > 0 and Coins(cost) or CountText(#visit))
        local left = money - cost
        self.note:SetText(("%s %s · %s"):format(CountText(#visit), level and "à ce niveau" or "prêts",
            left >= 0 and ("il te restera " .. Coins(left)) or ("il te manque " .. Coins(-left))))
        self.note:SetTextColor(unpack(left >= 0 and GREY or RED))
    end
    self.rest:SetText(Coins(ToMax(plan)))
    self.money:SetText("ton or : " .. Coins(money))

    local items = {}
    for _, section in ipairs(SECTIONS) do
        local list = plan[section.key]
        if #list > 0 then
            local note = ("%s · %s"):format(CountText(#list), Coins(Total(list)))
            if section.key == "skipped" then note = ("%s · %s économisés"):format(CountText(#list), Coins(Total(list))) end
            items[#items + 1] = { header = section.title, note = note }
            if section.byLevel then
                local groups, order = {}, {}
                for _, entry in ipairs(list) do
                    local group = groups[entry[LEVEL]]
                    if not group then
                        group = { level = entry[LEVEL], count = 0, cost = 0, entries = {} }
                        groups[entry[LEVEL]] = group
                        order[#order + 1] = group
                    end
                    group.count, group.cost = group.count + 1, group.cost + Price(entry)
                    group.entries[#group.entries + 1] = entry
                end
                for _, group in ipairs(order) do
                    items[#items + 1] = group
                    if self.expanded[group.level] then
                        for _, entry in ipairs(group.entries) do items[#items + 1] = { entry = entry, state = "later" } end
                    end
                end
            else
                for _, entry in ipairs(list) do items[#items + 1] = { entry = entry, state = section.key } end
            end
        end
    end
    if #plan.learned > 0 then
        items[#items + 1] = { header = "appris", note = ("%s · environ %s dépensés"):format(CountText(#plan.learned), Coins(Total(plan.learned))) }
    end
    self.items = items
    local last = math.max(0, #items - VISIBLE)
    self.bar:SetMinMaxValues(0, last)
    self.bar:SetShown(last > 0)
    self.offset = math.min(self.offset, last)
    self:DrawList()
end

function M:ToggleWindow()
    if not self.window then self:BuildWindow() end
    if self.window:IsShown() then
        self.window:Hide()
    else
        self.window:Show()
        self:RefreshWindow()
    end
end

-- Alerte au passage de niveau -------------------------------------------------------------------------

function M:LevelAlert(level)
    if not (self.db.alert and ns.Alerts) then return end
    local plan = self:Plan(level)
    if #plan.now == 0 then return end
    local budget, affordable = GetMoney(), 0
    for _, entry in ipairs(plan.now) do
        local price = Price(entry)
        if price <= budget then
            budget, affordable = budget - price, affordable + 1
        end
    end
    local label = Gold(Total(plan.now)) .. (affordable == #plan.now and " · tu peux tout payer" or (" · tu peux en payer " .. affordable))
    ns.Alerts.Show("training", { { size = "big", color = Style.GOOD, top = "niveau " .. level,
        main = CountText(#plan.now) .. " à apprendre", label = label } }, ALERT_HOLD)
end

-- Panneau chez l'entraîneur -----------------------------------------------------------------------------

local PANEL_WIDTH, PANEL_ROWS, PANEL_LINE = 300, 14, 20

local function PanelButton(parent, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(22)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local edge = Style.Fill(button, "BORDER", CYAN[1], CYAN[2], CYAN[3], 0.45)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
    end
    Style.Fill(button, "HIGHLIGHT", CYAN[1], CYAN[2], CYAN[3], 0.14):SetAllPoints()
    button.text = Style.Label(button, false, 12, "CENTER")
    button.text:SetPoint("CENTER", 0, 0)
    button.text:SetTextColor(CYAN[1], CYAN[2], CYAN[3])
    button:SetScript("OnClick", onClick)
    return button
end

function M:BuildPanel()
    local panel = CreateFrame("Frame", nil, UIParent)
    panel:SetSize(PANEL_WIDTH, 120)
    panel:SetFrameStrata("HIGH")
    panel:EnableMouse(true)
    panel:Hide()
    Style.Fill(panel, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.94):SetAllPoints()
    local accent = Style.Fill(panel, "BORDER", CYAN[1], CYAN[2], CYAN[3], 1)
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)
    panel.title = Style.Label(panel, false, 10)
    panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -10)
    panel.title:SetTextColor(CYAN[1], CYAN[2], CYAN[3])
    panel.rows = {}
    for index = 1, PANEL_ROWS do
        local row = CreateFrame("Button", nil, panel)
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -(28 + (index - 1) * PANEL_LINE))
        row:SetSize(PANEL_WIDTH - 20, PANEL_LINE)
        Style.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.05):SetAllPoints()
        row.box = Style.Fill(row, "ARTWORK", CYAN[1], CYAN[2], CYAN[3], 1)
        row.box:SetSize(8, 8)
        row.box:SetPoint("LEFT", row, "LEFT", 3, 0)
        local frame = Style.Fill(row, "BORDER", CYAN[1], CYAN[2], CYAN[3], 0.35)
        frame:SetSize(14, 14)
        frame:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.name = Style.Label(row, false, 12)
        row.name:SetPoint("LEFT", row, "LEFT", 20, 0)
        row.name:SetWidth(170)
        row.cost = Style.Label(row, true, 11, "RIGHT")
        row.cost:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        row.cost:SetWidth(90)
        row:SetScript("OnClick", function(self)
            if not self.offer then return end
            M.unpicked[self.offer.name .. "|" .. self.offer.level] = not M.unpicked[self.offer.name .. "|" .. self.offer.level] or nil
            M.confirmUntil = nil
            M:RenderPanel()
        end)
        panel.rows[index] = row
    end
    panel.total = Style.Label(panel, false, 12)
    panel.total:SetWidth(PANEL_WIDTH - 20)
    panel.learn = PanelButton(panel, function() M:LearnPicked() end)
    panel.ranks = PanelButton(panel, function() M:PutRanks() end)
    panel.ranks.text:SetText("rangs les plus hauts dans mes barres")
    self.panel, self.unpicked = panel, {}
end

local function Picked(offer)
    return not M.unpicked[offer.name .. "|" .. offer.level]
end

-- Les sorts cochés que l'or permet, dans l'ordre de la liste.
local function Affordable(offers)
    local list, budget, cost = {}, GetMoney(), 0
    for _, offer in ipairs(offers) do
        if Picked(offer) and offer.cost <= budget then
            list[#list + 1] = offer
            budget, cost = budget - offer.cost, cost + offer.cost
        end
    end
    return list, cost
end

function M:RenderPanel()
    local panel = self.panel
    local offers = Offers()
    self.offers = offers
    local shown = math.min(#offers, PANEL_ROWS)
    for index, row in ipairs(panel.rows) do
        local offer = offers[index]
        row.offer = offer
        row:SetShown(offer ~= nil)
        if offer then
            local picked = Picked(offer)
            row.box:SetShown(picked)
            row.name:SetText(offer.name)
            row.name:SetTextColor(unpack(picked and NEUTRAL or GREY))
            row.cost:SetText(offer.cost > 0 and Coins(offer.cost) or "")
        end
    end
    local buy, cost = Affordable(offers)
    local left = GetMoney() - cost
    panel.title:SetText(Style.Spaced(#offers > 0 and "à apprendre maintenant" or "rien à apprendre ici"))
    panel.total:ClearAllPoints()
    panel.total:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -(34 + shown * PANEL_LINE))
    panel.total:SetText(#offers > PANEL_ROWS and ("%d autres plus bas dans la liste de l'entraîneur"):format(#offers - PANEL_ROWS)
        or (#buy > 0 and ("il te restera " .. Coins(left)) or ""))
    panel.total:SetTextColor(GREY[1], GREY[2], GREY[3])
    panel.learn:ClearAllPoints()
    panel.learn:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -(54 + shown * PANEL_LINE))
    panel.learn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -(54 + shown * PANEL_LINE))
    local confirming = self.confirmUntil and GetTime() < self.confirmUntil
    if #buy == 0 then
        panel.learn.text:SetText(#offers > 0 and "rien d'abordable dans la sélection" or "")
    elseif confirming then
        panel.learn.text:SetText(("confirmer : %s pour %s"):format(CountText(#buy), Coins(cost)))
    else
        panel.learn.text:SetText(("apprendre la sélection (%d) · %s"):format(#buy, Coins(cost)))
    end
    panel.learn:SetShown(#offers > 0)
    panel.ranks:ClearAllPoints()
    panel.ranks:SetPoint("TOPLEFT", panel.learn, "BOTTOMLEFT", 0, -6)
    panel.ranks:SetPoint("TOPRIGHT", panel.learn, "BOTTOMRIGHT", 0, -6)
    panel:SetHeight(54 + shown * PANEL_LINE + 22 + 6 + 22 + 12)
end

-- Achat en deux clics : le premier annonce le nombre de sorts et le coût, le second achète. Du dernier au
-- premier, pour que les numéros de ligne restent valables d'un achat au suivant.
function M:LearnPicked()
    local buy = Affordable(self.offers or {})
    if #buy == 0 then return end
    if not (self.confirmUntil and GetTime() < self.confirmUntil) then
        self.confirmUntil = GetTime() + CONFIRM_FOR
        C_Timer.After(CONFIRM_FOR + 0.1, function()
            if M.panel and M.panel:IsShown() then M:RenderPanel() end
        end)
        return self:RenderPanel()
    end
    self.confirmUntil = nil
    table.sort(buy, function(a, b) return a.index > b.index end)
    local learned = 0
    for _, offer in ipairs(buy) do
        if ServiceInfo(offer.index) == offer.name then
            BuyTrainerService(offer.index)
            learned = learned + 1
        end
    end
    ns.Print(("sorts : %s demandé(s) à l'entraîneur."):format(CountText(learned)))
end

function M:ShowPanel()
    if not self.db.panel then return end
    local ok, class = pcall(IsClassTrainer)
    if not (ok and class) then return end
    if not self.panel then self:BuildPanel() end
    wipe(self.unpicked)
    -- Les sorts que le joueur a passés partent décochés.
    local skipped = Store("skips")
    for _, offer in ipairs(Offers()) do
        if offer.spell and skipped[offer.spell] then self.unpicked[offer.name .. "|" .. offer.level] = true end
    end
    self.confirmUntil = nil
    local anchor = _G.ClassTrainerFrame
    self.panel:ClearAllPoints()
    if anchor and anchor:IsShown() then
        self.panel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
    else
        self.panel:SetPoint("LEFT", UIParent, "CENTER", 200, 60)
    end
    self:RenderPanel()
    self.panel:Show()
end

-- Rafraîchissement ------------------------------------------------------------------------------------

function M:Refresh()
    if not self.db.enabled then return end
    local ok, problem = pcall(function()
        self:RefreshWindow()
        if self.panel and self.panel:IsShown() then self:RenderPanel() end
    end)
    if not ok then self.lastError = tostring(problem) end
end

function M:RefreshSoon()
    if self.soon then return end
    self.soon = true
    C_Timer.After(0.1, function()
        self.soon = false
        self:Refresh()
    end)
end

function M:OnEvent(event, arg)
    if event == "PLAYER_LEVEL_UP" then
        -- Le jeu annonce le nouveau niveau avant de le rendre par UnitLevel : on prend celui de l'événement.
        local level = tonumber(arg)
        C_Timer.After(1, function()
            if M.db.enabled and level then
                local ok, problem = pcall(M.LevelAlert, M, level)
                if not ok then M.lastError = tostring(problem) end
            end
        end)
    elseif event == "TRAINER_SHOW" then
        local ok, problem = pcall(function()
            ScanTrainer()
            M:ShowPanel()
        end)
        if not ok then self.lastError = tostring(problem) end
    elseif event == "TRAINER_UPDATE" then
        pcall(ScanTrainer)
    elseif event == "TRAINER_CLOSED" then
        if self.panel then self.panel:Hide() end
    end
    self:RefreshSoon()
end

-- Commandes -----------------------------------------------------------------------------

local TOGGLES = { alerte = { "alert", "la carte d'alerte au passage de niveau" }, panneau = { "panel", "le panneau chez l'entraîneur" } }

-- /ljw sorts                  : la fenêtre du planificateur.
-- /ljw sorts rangs            : met les rangs les plus hauts dans les barres d'action.
-- /ljw sorts alerte | panneau : montre ou cache chacun.
-- /ljw sorts etat             : où en est le plan, dans le chat.
function M:Command(arg)
    local toggle = TOGGLES[arg]
    if toggle then
        self.db[toggle[1]] = not self.db[toggle[1]]
        return ns.Print(("sorts : %s, %s."):format(toggle[2], self.db[toggle[1]] and "oui" or "non"))
    elseif arg == "rangs" then
        return self:PutRanks()
    elseif arg == "etat" then
        local ok, plan = pcall(self.Plan, self)
        if not ok then return ns.Print("sorts : plan impossible (" .. tostring(plan) .. ").") end
        local known = 0
        for _ in pairs(Store("prices")) do known = known + 1 end
        ns.Print(("planificateur d'entraînement, niveau %d"):format(plan.level))
        print(("  maintenant %d, rang précédent %d, bientôt %d, plus tard %d, talent %d, passés %d, appris %d"):format(
            #plan.now, #plan.rank, #plan.soon, #plan.later, #plan.talent, #plan.skipped, #plan.learned))
        print(("  à payer maintenant %s, jusqu'au %d %s ; %d prix relevés chez l'entraîneur"):format(Coins(Total(plan.now)),
            MAX_LEVEL, Coins(ToMax(plan)), known))
        print(("  alerte de niveau %s, panneau chez l'entraîneur %s"):format(self.db.alert and "oui" or "non",
            self.db.panel and "oui" or "non"))
        if #ClassSpells() == 0 then print("  aucune donnée pour cette classe.") end
        if self.lastError then print("  dernière erreur : " .. self.lastError) end
        return
    elseif arg ~= "" then
        return ns.Print("sorts : /ljw sorts [rangs | alerte | panneau | etat]")
    end
    self:ToggleWindow()
end

M.commands = {
    sorts = M.Command,
}

-- Cycle de vie ----------------------------------------------------------------------------

local EVENTS = { "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_SKILL_LINE", "TRAINER_SHOW", "TRAINER_UPDATE", "TRAINER_CLOSED",
    "PLAYER_MONEY" }

function M:OnEnable()
    for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.window then self.window:Hide() end
    if self.panel then self.panel:Hide() end
end
