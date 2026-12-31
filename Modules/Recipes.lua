-- Recipes.lua : les recettes d'un métier que le personnage n'a pas encore, et où les obtenir.
--
-- Demande de LJ (2026-11-29) : reprendre de NaowhForever « l'ensemble des patrons / recettes avec où les
-- récupérer ». Chez Naowh, c'est la liste « non apprises » de sa fenêtre de métier ; ici, comme le panneau
-- de l'entraîneur (Modules/Training.lua), c'est un panneau accolé à la fenêtre de métier du jeu. Choix sur
-- maquette : panneau accolé, noms de PNJ en français relevés sur Wowhead.
--
-- Le panneau lit le métier ouvert, écarte les recettes connues, et range les autres en trois groupes :
-- apprenables maintenant, celles qui demandent plus de compétence, celles qui demandent le rang suivant
-- du métier. Une recette choisie montre sa provenance : entraîneurs et marchands les plus proches (un clic
-- pose un point de passage), monstres, quête, butin mondial.
--
-- Sous le titre, une ligne toujours visible donne le rang suivant du métier (Compagnon, Expert, Artisan) et
-- le PNJ le plus proche chez qui le passer, avec ses coordonnées : remarque de LJ, ces entraîneurs-là ne
-- sont pas forcément en capitale.
--
-- Données : Data/Recipes.lua (table de NaowhForever, recopiée telle quelle) et Data/RecipeNames.lua (noms
-- français des PNJ). La logique est réécrite d'après son RecipeFinder.lua.
--
-- Pas repris de Naowh : les prix relevés chez les marchands et les entraîneurs visités, les favoris, les
-- filtres par source, le profit, l'achat groupé chez l'entraîneur.
local _, ns = ...

local Style = ns.Style
local Places = ns.Places
local Market = ns.Market

local M = ns:NewModule("Recipes", {
    panel = true,                                  -- le panneau accolé à la fenêtre de métier
    open = { ready = true, later = false, rank = false }, -- groupes dépliés
})

local CYAN, NEUTRAL, PANEL, ROSE = Style.GOOD, Style.NEUTRAL, Style.PANEL, Style.BAD
local GREY, GREEN = { 0.56, 0.6, 0.63 }, { 0.31, 0.77, 0.42 }
local GOLD, ORANGE, VIOLET = { 0.9, 0.76, 0.3 }, { 0.89, 0.6, 0.29 }, { 0.79, 0.63, 1 }
local ACCENT = Style.ACCENT -- dans le panneau : l'or avec les cadres peints, sinon le cyan
local WIDTH, PAD = 390, 10
local TABS_ROOM = 50                              -- place laissée aux onglets de métier, avec le cadre peint
local ROWS, LINE = 13, 20                          -- lignes visibles de la liste, hauteur d'une ligne
local LIST_TOP = 30                                -- du haut du panneau à la liste
local RANK_HEIGHT = 38                             -- place de la ligne du rang suivant, au-dessus de la liste
local DETAIL_LINES, DETAIL_HEIGHT = 10, 208        -- lignes de provenance, hauteur gardée au détail
local NEAREST = 3                                  -- entraîneurs ou marchands montrés, les plus proches
-- Colonnes d'une ligne de PNJ de la table.
local NPC_ID, NPC_NAME, NPC_SIDE, NPC_MAP, NPC_X, NPC_Y, NPC_PRICE = 1, 2, 3, 4, 5, 6, 7
local GROUPS = {
    { key = "ready", title = "apprenables maintenant", color = GREEN },
    { key = "later", title = "demandent plus de compétence", color = NEUTRAL },
    { key = "rank", title = "demandent le rang suivant", color = ROSE },
}
local TAGS = {
    trainer = { "Entraîneur", CYAN }, teacher = { "Entraîneur", CYAN }, vendor = { "Marchand", GOLD },
    drop = { "Butin", ORANGE }, quest = { "Quête", VIOLET }, unknown = { "Inconnue", GREY },
}

-- Lecture du métier -----------------------------------------------------------------------------

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function ForMe(side)
    return side == nil or side == "-" or side:find(Places.Side(), 1, true) ~= nil
end

local function SpellName(spell)
    return C_Spell.GetSpellName(spell)
end

-- La ligne de compétence de notre table qui correspond à un métier lu dans le jeu.
local function Match(info)
    if type(info) ~= "table" then return nil end
    local data = ns.RecipeData
    if data[info.professionID] then return info.professionID end
    if data[info.parentProfessionID] then return info.parentProfessionID end
    local name = info.professionName
    if type(name) ~= "string" or Secret(name) then return nil end
    for line, entry in pairs(data) do
        if name == SpellName(entry.skillSpell) then return line end
    end
    return nil
end

-- Le métier ouvert : ligne de compétence, compétence, plafond. Rien pour le métier d'un autre joueur
-- (lien, guilde) ou d'un PNJ.
local function ReadProfession()
    local api = C_TradeSkillUI
    if not (api and api.GetBaseProfessionInfo) then return nil end
    if api.IsTradeSkillLinked and api.IsTradeSkillLinked() then return nil end
    if api.IsTradeSkillGuild and api.IsTradeSkillGuild() then return nil end
    if api.IsNPCCrafting and api.IsNPCCrafting() then return nil end
    local child = api.GetChildProfessionInfo and api.GetChildProfessionInfo()
    local base = api.GetBaseProfessionInfo()
    local line = Match(child) or Match(base)
    if not line then return nil end
    local info = (child and (child.maxSkillLevel or 0) > 0) and child or base
    return line, info.skillLevel or 0, info.maxSkillLevel or 0
end

-- Les recettes que le jeu dit connues, d'après la fenêtre ouverte.
local function LearnedMap()
    local known = {}
    local api = C_TradeSkillUI
    if not (api.GetAllRecipeIDs and api.GetRecipeInfo) then return known end
    for _, id in ipairs(api.GetAllRecipeIDs() or {}) do
        local info = api.GetRecipeInfo(id)
        if info then known[id] = info.learned and true or false end
    end
    return known
end

local function Learned(known, spell)
    local flag = known[spell]
    if flag then return true end
    if flag == nil then
        local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(spell)
        if info and info.learned then return true end
    end
    return C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spell) or false
end

local function Status(recipe, state)
    if state.skill >= recipe.skill then return "ready" end
    if state.max < recipe.skill then return "rank" end
    return "later"
end

-- L'état du métier ouvert : { line, data, skill, max, groups = { ready, later, rank }, missing }.
local function Compute()
    local line, skill, max = ReadProfession()
    if not line then return nil end
    local data = ns.RecipeData[line]
    local state = { line = line, data = data, skill = skill, max = max, missing = 0,
        groups = { ready = {}, later = {}, rank = {} } }
    local known = LearnedMap()
    for _, recipe in ipairs(data.recipes) do
        local spec = recipe.spec
        if not Learned(known, recipe.spell) and (not spec or C_SpellBook.IsSpellKnown(spec)) then
            local group = state.groups[Status(recipe, state)]
            group[#group + 1] = recipe
            state.missing = state.missing + 1
        end
    end
    local function BySkill(a, b)
        if a.skill ~= b.skill then return a.skill < b.skill end
        return a.spell < b.spell
    end
    for _, group in pairs(state.groups) do table.sort(group, BySkill) end
    return state
end

-- Provenance ----------------------------------------------------------------------------------

local function Coins(copper)
    if not copper or copper <= 0 then return "gratuit" end
    return Market.Coins(copper)
end

local function NpcName(npc)
    local names = ns.RecipeNpcNames
    return names and names[npc[NPC_ID]] or npc[NPC_NAME]
end

local function AreaName(area)
    local name = area and C_Map.GetAreaInfo and C_Map.GetAreaInfo(area)
    return name or "?"
end

local function ItemName(item, fallback)
    if not item then return fallback end
    local name = C_Item.GetItemNameByID(item)
    if name then return name end
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(item) end
    return fallback
end

local function QuestTitle(id, fallback)
    local title = id and C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
    return title or fallback or "?"
end

local function WorldPos(map, x, y)
    if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if ok and continent and pos then return continent, pos end
    return nil
end

-- Les PNJ de mon camp, du plus proche au plus loin ; ceux d'un autre continent en dernier.
local function Nearest(npcs, limit)
    local map = C_Map.GetBestMapForUnit("player")
    local here = map and C_Map.GetPlayerMapPosition(map, "player")
    local continent, pos
    if here then continent, pos = WorldPos(map, here:GetXY()) end
    local sorted = {}
    for _, npc in ipairs(npcs or {}) do
        if ForMe(npc[NPC_SIDE]) then
            local distance = math.huge
            if continent and npc[NPC_MAP] and npc[NPC_MAP] > 0 then
                local theirs, at = WorldPos(npc[NPC_MAP], npc[NPC_X] / 100, npc[NPC_Y] / 100)
                if theirs == continent then
                    local x1, y1 = pos:GetXY()
                    local x2, y2 = at:GetXY()
                    distance = (x1 - x2) ^ 2 + (y1 - y2) ^ 2
                end
            end
            sorted[#sorted + 1] = { npc = npc, distance = distance }
        end
    end
    table.sort(sorted, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.npc[NPC_NAME] < b.npc[NPC_NAME]
    end)
    local picked = {}
    for index = 1, math.min(limit or #sorted, #sorted) do picked[index] = sorted[index].npc end
    return picked
end

local function Para(out, text)
    out[#out + 1] = { text = text }
end

local function NpcText(npc, extra)
    return ("%s · %s %.1f, %.1f%s"):format(NpcName(npc), Places.ZoneName(npc[NPC_MAP]), npc[NPC_X], npc[NPC_Y], extra or "")
end

local function NpcLine(out, npc, extra)
    out[#out + 1] = { text = NpcText(npc, extra), npc = npc }
end

-- Les entraîneurs d'une recette ou d'un rang : des numéros de ligne dans `trainers`, ou leurs propres PNJ.
local function Trainers(list, data)
    if not list then return data.trainers end
    if type(list[1]) ~= "number" then return list end
    local rows = {}
    for index, at in ipairs(list) do rows[index] = data.trainers[at] end
    return rows
end

local function RankName(rank)
    local name = rank.spell and SpellName(rank.spell)
    if not name then return "le rang suivant du métier" end
    local title = C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(rank.spell)
    if title and title ~= "" then return ("%s (%s)"):format(name, title) end
    return name
end

-- Le rang suivant du métier : le premier dont le plafond dépasse le mien. Rien au dernier rang.
local function NextRank(state)
    for _, entry in ipairs(state.data.ranks or {}) do
        if entry.cap > state.max then return entry end
    end
    return nil
end

-- Comment passer un rang : ce qu'il faut faire, son prix chez un entraîneur, le PNJ de mon camp le plus
-- proche chez qui le faire, et ce qui suit sa ligne (le prix du manuel chez un marchand).
local function RankStep(rank, data)
    if rank.item then
        local npc = Nearest(rank.vendors, 1)[1]
        return "lire " .. ItemName(rank.item, "le manuel du rang suivant"), nil, npc, npc and ("  " .. Coins(npc[NPC_PRICE]))
    elseif rank.quest then
        local title = QuestTitle(rank.quest[Places.Side()], rank.questName)
        return ("la quête « %s »"):format(title), nil, Nearest(rank.teachers, 1)[1]
    end
    return "apprendre " .. RankName(rank), Coins(rank.cost), Nearest(Trainers(rank.t, data), 1)[1]
end

-- Le rang de métier à passer avant de pouvoir apprendre la recette.
local function DescribeRank(out, state)
    local rank = NextRank(state)
    if not rank then return end
    local what, cost, npc, suffix = RankStep(rank, state.data)
    local needs = {}
    if cost then needs[#needs + 1] = cost end
    if rank.level then needs[#needs + 1] = ("niveau %d"):format(rank.level) end
    needs[#needs + 1] = ("compétence %d"):format(rank.skill)
    Para(out, ("Ton plafond est %d. D'abord %s (%s) :"):format(state.max, what, table.concat(needs, ", ")))
    if npc then NpcLine(out, npc, suffix) end
end

local function DescribeVendor(out, recipe, pattern)
    local placed = Nearest(recipe.vendors)
    local unplaced = {}
    for _, seller in ipairs(recipe.sellers or {}) do
        if ForMe(seller[2]) then unplaced[#unplaced + 1] = seller end
    end
    if #placed == 0 and #unplaced == 0 then
        return Para(out, pattern .. " : vendu seulement à l'autre faction. Voir l'hôtel des ventes.")
    end
    local price = placed[1] and placed[1][NPC_PRICE] or unplaced[1] and unplaced[1][4]
    local needs = recipe.rep and (" (demande : %s)"):format(recipe.rep) or ""
    if price then
        Para(out, ("%s, vendu %s%s par :"):format(pattern, Coins(price), needs))
    else
        Para(out, ("%s, vendu%s par (prix à voir sur place) :"):format(pattern, needs))
    end
    for index = 1, math.min(NEAREST, #placed) do NpcLine(out, placed[index]) end
    for _, seller in ipairs(unplaced) do
        out[#out + 1] = { text = ("%s · %s"):format(seller[1], AreaName(seller[3])) }
    end
end

local function DescribeQuests(out, recipe, pattern)
    local mine = {}
    for _, quest in ipairs(recipe.quests or {}) do
        if ForMe(quest.side or "AH") then mine[#mine + 1] = quest end
    end
    if #mine == 0 then
        return Para(out, pattern .. " : récompense de quête de l'autre faction. Voir l'hôtel des ventes.")
    end
    local titles = {}
    for index, quest in ipairs(mine) do titles[index] = "« " .. QuestTitle(quest.id, quest.name) .. " »" end
    Para(out, ("%s, récompense de la quête %s :"):format(pattern, table.concat(titles, " ou ")))
    for _, quest in ipairs(mine) do
        if quest.npc then NpcLine(out, quest.npc, "  (donne la quête)") end
    end
end

-- Butin relevé monstre par monstre (une seule recette de la table) : niveaux et chances.
local function DescribeDrops(out, recipe, pattern)
    local ways = {}
    if (recipe.mobs or 0) > 0 then ways[#ways + 1] = ("%d sortes de monstres"):format(recipe.mobs) end
    if recipe.chests then ways[#ways + 1] = "coffres et coffrets" end
    if recipe.fished then ways[#ways + 1] = "pêche" end
    if recipe.pickpocket then ways[#ways + 1] = "vol à la tire" end
    Para(out, ("%s : butin mondial%s."):format(pattern, #ways > 0 and (" (" .. table.concat(ways, ", ") .. ")") or ""))
    for _, drop in ipairs(recipe.drops or {}) do
        local level = drop[3] == drop[4] and tostring(drop[3]) or (drop[3] .. "-" .. drop[4])
        out[#out + 1] = { text = ("%s (%s) · %s, %.1f %%"):format(drop[1], level, AreaName(drop[2]), drop[5]) }
    end
end

-- Les lignes de provenance d'une recette : { text [, npc = ligne de PNJ cliquable] }.
local function Describe(recipe, state)
    local out = {}
    if Status(recipe, state) == "rank" then DescribeRank(out, state) end
    local pattern = ItemName(recipe.recipe, "Le patron")
    local source = recipe.source
    if source == "trainer" then
        Para(out, ("Chez l'entraîneur : %s.%s"):format(Coins(recipe.cost),
            recipe.quest and (" Aussi donnée par la quête « %s »."):format(recipe.quest) or ""))
        for _, npc in ipairs(Nearest(Trainers(recipe.t, state.data), NEAREST)) do NpcLine(out, npc) end
    elseif source == "teacher" then
        Para(out, "Enseignée gratuitement par le médecin du rang Artisan :")
        for _, rank in ipairs(state.data.ranks or {}) do
            for _, npc in ipairs(Nearest(rank.teachers, 1)) do NpcLine(out, npc) end
        end
    elseif source == "vendor" then
        DescribeVendor(out, recipe, pattern)
    elseif source == "drop" and recipe.bosses then
        Para(out, pattern .. ", butin de :")
        for _, boss in ipairs(recipe.bosses) do
            out[#out + 1] = { text = ("%s · %s"):format(boss[1], AreaName(boss[2])) }
        end
    elseif source == "drop" and recipe.world then
        Para(out, ("%s : butin mondial%s. Voir aussi l'hôtel des ventes."):format(pattern,
            recipe.world > 1 and (", sur des monstres autour du niveau %d"):format(recipe.world) or ""))
    elseif source == "drop" then
        DescribeDrops(out, recipe, pattern)
    elseif source == "quest" then
        DescribeQuests(out, recipe, pattern)
    else
        Para(out, "Provenance pas encore relevée. Voir l'hôtel des ventes.")
    end
    return out
end

-- Panneau ------------------------------------------------------------------------------------

local function RecipeName(recipe)
    return SpellName(recipe.spell) or ItemName(recipe.item, "recette " .. recipe.spell)
end

local function RecipeIcon(recipe)
    local icon = recipe.item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(recipe.item)
    return icon or (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(recipe.spell)) or 134400
end

local function TagOf(recipe)
    local tag = TAGS[recipe.source] or TAGS.unknown
    if recipe.source == "trainer" and (recipe.cost or 0) > 0 then return tag[1] .. " · " .. Coins(recipe.cost), tag[2] end
    return tag[1], tag[2]
end

local function ShowTip(row)
    local recipe = row.recipe
    if not recipe then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local ok
    if recipe.recipe and GameTooltip.SetItemByID then
        ok = pcall(GameTooltip.SetItemByID, GameTooltip, recipe.recipe)
    else
        ok = pcall(GameTooltip.SetSpellByID, GameTooltip, recipe.spell)
    end
    if ok then GameTooltip:Show() else GameTooltip:Hide() end
end

-- Clic sur une ligne de PNJ : un point de passage chez lui.
local function GoTo(self)
    local npc = self.npc
    if npc and npc[NPC_MAP] and npc[NPC_MAP] > 0 then
        Places.Waypoint(NpcName(npc), npc[NPC_MAP], npc[NPC_X], npc[NPC_Y])
    end
end

function M:BuildPanel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetSize(WIDTH, LIST_TOP + ROWS * LINE + DETAIL_HEIGHT + PAD)
    -- Avec le cadre peint de la fenêtre de métier, le panneau passe à droite des onglets de métier du jeu
    -- (une image de 34 dans une tuile de 42, accrochée au bord droit), qu'il coupait au premier jet.
    local trade = Style.painted and ns.Windows and ns.Windows.trade
    local skins = ns.modules.skins
    local inset = (trade and skins and skins.db and skins.db.enabled) and TABS_ROOM or 0
    panel:SetPoint("TOPLEFT", parent, "TOPRIGHT", 6 + inset, 0)
    panel:SetFrameStrata("HIGH")
    panel:EnableMouse(true)
    panel:EnableMouseWheel(true)
    panel:Hide()
    Style.Fill(panel, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.94):SetAllPoints()
    local accent = Style.Fill(panel, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)

    panel.title = Style.Label(panel, false, 10)
    panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
    panel.title:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    panel.title:SetText(Style.Spaced("recettes à apprendre"))
    panel.count = Style.Label(panel, false, 11, "RIGHT")
    panel.count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -PAD)
    panel.count:SetTextColor(GREY[1], GREY[2], GREY[3])

    -- Le rang suivant du métier et le PNJ le plus proche chez qui le passer : toujours visible, parce
    -- qu'Expert et Artisan ne s'apprennent pas forcément en capitale. Un clic pose un point de passage.
    local rank = CreateFrame("Button", nil, panel)
    rank:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD - 2, -(LIST_TOP - 2))
    rank:SetSize(WIDTH - 2 * PAD + 4, RANK_HEIGHT - 4)
    rank.hover = Style.Fill(rank, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.12)
    rank.hover:SetAllPoints()
    rank.text = Style.Label(rank, false, 11)
    rank.text:SetPoint("TOPLEFT", rank, "TOPLEFT", 2, -1)
    rank.text:SetWidth(WIDTH - 2 * PAD)
    rank.text:SetWordWrap(false)
    rank.where = Style.Label(rank, false, 12)
    rank.where:SetPoint("TOPLEFT", rank.text, "BOTTOMLEFT", 0, -3)
    rank.where:SetWidth(WIDTH - 2 * PAD)
    rank.where:SetWordWrap(false)
    rank:SetScript("OnClick", GoTo)
    rank:Hide()
    panel.rank = rank

    -- La liste et le détail s'accrochent à ce repère, qui descend quand la ligne du rang est montrée.
    local body = CreateFrame("Frame", nil, panel)
    body:SetSize(WIDTH, 1)
    body:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -LIST_TOP)
    panel.body = body

    panel.rows = {}
    for index = 1, ROWS do
        local row = CreateFrame("Button", nil, panel)
        row:SetPoint("TOPLEFT", body, "TOPLEFT", PAD - 4, -((index - 1) * LINE))
        row:SetSize(WIDTH - 2 * PAD + 4, LINE)
        row.back = Style.Fill(row, "BACKGROUND", ACCENT[1], ACCENT[2], ACCENT[3], 0.12)
        row.back:SetAllPoints()
        Style.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.05):SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.tag = Style.Label(row, false, 11, "RIGHT")
        row.tag:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.tag:SetWidth(108)
        row.skill = Style.Label(row, false, 11, "RIGHT")
        row.skill:SetPoint("RIGHT", row.tag, "LEFT", -4, 0)
        row.skill:SetWidth(30)
        row.skill:SetTextColor(GREY[1], GREY[2], GREY[3])
        row.name = Style.Label(row, false, 12)
        row.name:SetPoint("LEFT", row, "LEFT", 26, 0)
        row.name:SetPoint("RIGHT", row.skill, "LEFT", -4, 0)
        row.name:SetWordWrap(false)
        row.head = Style.Label(row, false, 10)
        row.head:SetPoint("LEFT", row, "LEFT", 4, 0)
        row:SetScript("OnClick", function(self)
            if self.group then
                M.db.open[self.group] = not M.db.open[self.group]
                M.offset = 0
            elseif self.recipe then
                M.selected = self.recipe.spell
            end
            M:Render()
        end)
        row:SetScript("OnEnter", ShowTip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.rows[index] = row
    end
    panel.thumb = Style.Fill(panel, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 0.6)
    panel.thumb:SetWidth(2)
    panel:SetScript("OnMouseWheel", function(_, delta)
        M.offset = (M.offset or 0) - delta * 3
        M:Render()
    end)

    local rule = Style.Fill(panel, "ARTWORK", 1, 1, 1, 0.1)
    rule:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -(ROWS * LINE + 6))
    rule:SetPoint("TOPRIGHT", body, "TOPRIGHT", -PAD, -(ROWS * LINE + 6))
    rule:SetHeight(1)
    panel.name = Style.Label(panel, true, 13)
    panel.name:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -8)
    panel.name:SetWidth(WIDTH - 2 * PAD)
    panel.name:SetWordWrap(false)
    panel.need = Style.Label(panel, false, 11)
    panel.need:SetPoint("TOPLEFT", panel.name, "BOTTOMLEFT", 0, -3)
    panel.need:SetWidth(WIDTH - 2 * PAD)
    panel.need:SetTextColor(GREY[1], GREY[2], GREY[3])
    panel.lines = {}
    for index = 1, DETAIL_LINES do
        local line = CreateFrame("Button", nil, panel)
        line:SetWidth(WIDTH - 2 * PAD)
        line.hover = Style.Fill(line, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.12)
        line.hover:SetAllPoints()
        line.text = Style.Label(line, false, 12)
        line.text:SetPoint("TOPLEFT", line, "TOPLEFT", 2, -1)
        line.text:SetWidth(WIDTH - 2 * PAD - 4)
        line.text:SetWordWrap(true)
        line:SetScript("OnClick", GoTo)
        panel.lines[index] = line
    end
    self.panel = panel
end

-- La liste à plat : un titre par groupe, puis ses recettes s'il est déplié.
local function Flatten(state, open)
    local items = {}
    for _, group in ipairs(GROUPS) do
        local recipes = state.groups[group.key]
        if #recipes > 0 then
            items[#items + 1] = { group = group, count = #recipes }
            if open[group.key] then
                for _, recipe in ipairs(recipes) do items[#items + 1] = { recipe = recipe, color = group.color } end
            end
        end
    end
    return items
end

local function FindRecipe(state, spell)
    for _, group in pairs(state.groups) do
        for _, recipe in ipairs(group) do
            if recipe.spell == spell then return recipe end
        end
    end
    return nil
end

function M:RenderDetail(state)
    local panel = self.panel
    local recipe = self.selected and FindRecipe(state, self.selected)
    local lines = recipe and Describe(recipe, state) or {}
    if recipe then
        panel.name:SetText(RecipeName(recipe))
        panel.need:SetText(("%s %d requis · tu as %d / %d"):format(SpellName(state.data.skillSpell) or "Métier",
            recipe.skill, state.skill, state.max))
    else
        panel.name:SetText("Tu connais toutes les recettes relevées.")
        panel.need:SetText("")
    end
    local anchor, room = panel.need, DETAIL_HEIGHT - 52
    for index, line in ipairs(panel.lines) do
        local entry = lines[index]
        local shown = false
        if entry then
            local clickable = entry.npc and entry.npc[NPC_MAP] and entry.npc[NPC_MAP] > 0
            line.npc = clickable and entry.npc or nil
            line.text:SetText(entry.text)
            local color = clickable and ACCENT or (entry.npc and NEUTRAL or GREY)
            if not entry.npc and index > 1 and not entry.text:find(" :$") then color = NEUTRAL end
            line.text:SetTextColor(color[1], color[2], color[3])
            local height = math.max(16, (line.text:GetStringHeight() or 14) + 3)
            if height <= room then
                room = room - height - 1
                line:SetHeight(height)
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor == panel.need and -2 or 0, anchor == panel.need and -7 or -1)
                line.hover:SetShown(clickable and true or false)
                line:EnableMouse(clickable and true or false)
                anchor, shown = line, true
            end
        end
        line:SetShown(shown)
    end
end

-- La ligne du rang suivant, entre le titre et la liste. Au dernier rang elle disparaît et la liste remonte.
function M:RenderRank(state)
    local panel = self.panel
    local strip, rank = panel.rank, NextRank(state)
    local top = LIST_TOP
    if rank then
        local what, cost, npc, suffix = RankStep(rank, state.data)
        local ready = state.skill >= rank.skill and UnitLevel("player") >= (rank.level or 0)
        local color = ready and GREEN or NEUTRAL
        strip.text:SetText(("Rang suivant dès %d%s : %s%s"):format(rank.skill,
            rank.level and (", niveau %d"):format(rank.level) or "", what, cost and (", " .. cost) or ""))
        strip.text:SetTextColor(color[1], color[2], color[3])
        local placed = npc and npc[NPC_MAP] and npc[NPC_MAP] > 0
        strip.npc = placed and npc or nil
        strip.where:SetText(npc and NpcText(npc, suffix) or "Aucun PNJ relevé pour ta faction.")
        color = placed and ACCENT or GREY
        strip.where:SetTextColor(color[1], color[2], color[3])
        strip.hover:SetShown(placed and true or false)
        strip:EnableMouse(placed and true or false)
        top = top + RANK_HEIGHT
    end
    strip:SetShown(rank ~= nil)
    panel.body:ClearAllPoints()
    panel.body:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -top)
    panel:SetHeight(top + ROWS * LINE + DETAIL_HEIGHT + PAD)
end

function M:Render()
    local panel, state = self.panel, self.state
    if not (panel and state) then return end
    self:RenderRank(state)
    -- Sans recette choisie (ou si elle vient d'être apprise), la première de la liste.
    if not (self.selected and FindRecipe(state, self.selected)) then
        local first = state.groups.ready[1] or state.groups.later[1] or state.groups.rank[1]
        self.selected = first and first.spell or nil
    end
    local items = Flatten(state, self.db.open)
    local last = math.max(0, #items - ROWS)
    self.offset = math.max(0, math.min(self.offset or 0, last))
    for index, row in ipairs(panel.rows) do
        local item = items[index + self.offset]
        row.group, row.recipe = nil, nil
        row:SetShown(item ~= nil)
        if item and item.group then
            row.group = item.group.key
            row.head:SetText(Style.Spaced(item.group.title) .. ("  %d  %s"):format(item.count,
                self.db.open[item.group.key] and "–" or "+"))
            row.head:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
            row.head:Show()
            row.icon:Hide()
            row.name:SetText("")
            row.skill:SetText("")
            row.tag:SetText("")
            row.back:Hide()
        elseif item then
            local recipe = item.recipe
            row.recipe = recipe
            row.head:Hide()
            row.icon:SetTexture(RecipeIcon(recipe))
            row.icon:Show()
            row.name:SetText(RecipeName(recipe))
            row.name:SetTextColor(item.color[1], item.color[2], item.color[3])
            row.skill:SetText(recipe.skill)
            local tag, color = TagOf(recipe)
            row.tag:SetText(tag)
            row.tag:SetTextColor(color[1], color[2], color[3])
            row.back:SetShown(recipe.spell == self.selected)
        end
    end
    -- Repère de défilement, sur le bord droit de la liste.
    if #items > ROWS then
        local track = ROWS * LINE
        local size = math.max(12, track * ROWS / #items)
        panel.thumb:ClearAllPoints()
        panel.thumb:SetPoint("TOPRIGHT", panel.body, "TOPRIGHT", -2, -((track - size) * self.offset / last))
        panel.thumb:SetHeight(size)
        panel.thumb:Show()
    else
        panel.thumb:Hide()
    end
    panel.count:SetText(state.missing == 0 and "aucune manquante" or
        (state.missing == 1 and "1 manquante" or (state.missing .. " manquantes")))
    self:RenderDetail(state)
end

-- Rafraîchissement ------------------------------------------------------------------------------

function M:Refresh()
    if not self.db.enabled then return end
    local window = _G.ProfessionsFrame
    if not (self.db.panel and window and window:IsShown()) then
        if self.panel then self.panel:Hide() end
        return
    end
    local ok, state = pcall(Compute)
    if not ok then
        self.lastError = tostring(state)
        state = nil
    end
    if not state then
        if self.panel then self.panel:Hide() end
        self.state = nil
        return
    end
    if not self.panel then self:BuildPanel(window) end
    if self.state and self.state.line ~= state.line then self.offset, self.selected = 0, nil end
    self.state = state
    local drawn, problem = pcall(self.Render, self)
    if not drawn then self.lastError = tostring(problem) end
    self.panel:Show()
end

function M:RefreshSoon()
    if self.soon then return end
    self.soon = true
    C_Timer.After(0.1, function()
        self.soon = false
        self:Refresh()
    end)
end

-- La fenêtre de métier se charge à la demande : on s'y accroche dès qu'elle existe.
function M:Watch()
    local window = _G.ProfessionsFrame
    if self.watched or not window then return end
    self.watched = true
    window:HookScript("OnShow", function() M:RefreshSoon() end)
    window:HookScript("OnHide", function()
        if M.panel then M.panel:Hide() end
    end)
    if window:IsShown() then self:RefreshSoon() end
end

function M:OnEvent(event)
    self:Watch()
    if event ~= "ADDON_LOADED" then self:RefreshSoon() end
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw recettes         : ce que le module lit du métier ouvert.
-- /ljw recettes panneau : affiche ou non le panneau accolé à la fenêtre de métier.
function M:Command(arg)
    if arg == "panneau" then
        self.db.panel = not self.db.panel
        self:Refresh()
        return ns.Print("recettes : panneau " .. (self.db.panel and "affiché avec la fenêtre de métier." or "masqué."))
    elseif arg ~= "" then
        return ns.Print("recettes : /ljw recettes, ou /ljw recettes panneau.")
    end
    local total = 0
    for _, data in pairs(ns.RecipeData or {}) do total = total + #data.recipes end
    ns.Print(("recettes : %d recettes en table, panneau %s."):format(total, self.db.panel and "activé" or "coupé"))
    local state = self.state
    if state then
        print(("  métier ouvert : %s, compétence %d / %d ; %d à apprendre maintenant, %d plus tard, %d au rang suivant"):format(
            SpellName(state.data.skillSpell) or state.line, state.skill, state.max,
            #state.groups.ready, #state.groups.later, #state.groups.rank))
        local rank = NextRank(state)
        if rank then
            local what, _, npc = RankStep(rank, state.data)
            print(("  rang suivant : dès %d, %s ; %s"):format(rank.skill, what, npc and NpcText(npc) or "aucun PNJ relevé"))
        else
            print("  rang suivant : aucun, tu es au dernier rang relevé.")
        end
    else
        print("  aucun métier lu : ouvre la fenêtre d'un de tes métiers (pas celui d'un autre joueur).")
    end
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    recettes = M.Command,
}

-- Cycle de vie ----------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "ADDON_LOADED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE",
    "TRADE_SKILL_CLOSE", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "GET_ITEM_INFO_RECEIVED" }

function M:OnEnable()
    for _, event in ipairs(EVENTS) do
        if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then
            self:RegisterEvent(event)
        end
    end
    self:Watch()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.panel then self.panel:Hide() end
end
