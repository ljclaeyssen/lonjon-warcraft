-- Litany.lua : le suivi du talent de prêtre Litanie de Lumière.
--
-- Le talent (sort n° 1317006, deux rangs : 5 % puis 10 %, lu sur l'infobulle de LJ le 2026-12-08) : lancer un
-- sort de soins rend un montant de mana égal à X % du coût de base du sort, si le soin précédent était un
-- sort différent. Le cadre compte les soins, ceux qui ont déclenché le talent, et la mana rendue.
--
-- Demande de LJ (2026-12-08) : refaire chez nous l'addon LitanyOfLightTracker (Cheytac Heals, licence MIT),
-- qui ne se déclenchait pas sur son client : il reconnaît les sorts et les talents à leur nom anglais. La
-- façon de compter est reprise de lui, réécrite ; ici tout part de numéros de sorts, relevés sur Wowhead
-- Forever en anglais et en français le même jour. Un numéro par sort suffit : le client en donne le nom dans
-- sa langue, le même pour tous les rangs, et c'est ce nom qui dit « même sort » ou « sort différent »,
-- comme le fait le talent (Soins supérieurs rang 1 puis rang 2 : même sort, pas de mana rendue).
--
-- Ce que le jeu ne donne pas : la mana réellement rendue (la mana courante est masquée). Elle est donc
-- estimée : coût affiché du sort, ramené à son coût de base en défaisant les réductions des talents Soin
-- amélioré et Sagacité, multiplié par le pourcentage du talent. Les taux de ces deux talents sont ceux de
-- l'addon d'origine, que son auteur dit encore en cours de vérification.
--
-- Pas repris de l'addon d'origine : l'historique des sessions, les rapports par jour, par combat et par
-- instance, les graphiques, les réglages de couleurs.
local ADDON, ns = ...

local Style = ns.Style
local CYAN, PANEL = Style.GOOD, Style.PANEL
local GREY, GOLD = { 0.56, 0.6, 0.63 }, { 0.9, 0.76, 0.3 }

local M = ns:NewModule("Litany", {
    x = -420, y = -40,   -- du centre de l'écran au milieu du bord haut du cadre
    open = true,         -- le cadre est montré (au prêtre qui a le talent)
    resetOnLogin = true, -- compteurs remis à zéro à chaque connexion (pas à un /reload)
    painted = true,      -- le parchemin peint ; sinon la face d'avant
    zoom = 1,            -- taille du parchemin (1 = tel que sorti du script)
    stats = { heals = 0, procs = 0, saved = 0, spells = {} },
})

-- Numéros de sorts (Wowhead Forever, 2026-12-08). Un rang de chaque sort suffit.
local TALENTS = { litany = 1317006, improvedHealing = 14912, mentalAgility = 14520 }
local INNER_FOCUS = 14751 -- Focalisation améliorée : le sort suivant est gratuit
local PENANCE = 402174    -- canalisé (un événement par salve), et lançable sur un ennemi
local HEALS = { 2050, 2054, 2060, 2061, 139, 596, 401859, 401946, PENANCE, 15237 }
-- Soins inférieurs, Soins, Soins supérieurs, Soins rapides, Rénovation, Prière de soins, Prière de guérison,
-- Cercle de soins, Pénitence, Nova sacrée.
local CHEAPER = { 2050, 2054, 2060, PENANCE, 401859 } -- les sorts dont Soin amélioré réduit le coût
-- Taux par rang, en pour cent.
local LITANY_PERCENT = { 5, 10 }
local IMPROVED_HEALING = { 5, 10, 15 }
local MENTAL_AGILITY = { 3, 7, 10 } -- sur les sorts instantanés
local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
local CHANNEL_WINDOW = 3   -- secondes pendant lesquelles les salves d'une Pénitence ne recomptent pas
local SENT_FRESH = 2       -- secondes pendant lesquelles la cible notée à l'envoi vaut pour le sort
local RESCAN = { 0.5, 1.5, 3, 6 } -- les talents arrivent parfois tard après une connexion ou un changement

local baseCache = {}       -- [numéro de sort] = dernier coût de base connu
local castFree = {}        -- [identifiant d'incantation] = lancée sous Focalisation améliorée
local innerFocus = false   -- Focalisation améliorée attend son sort
local armed, channelUntil = false, 0
local sentAt, sentFriendly = 0, nil
local lastCast             -- identifiant de la dernière incantation comptée, pour ne pas la compter deux fois

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Lecture -----------------------------------------------------------------------------------

local function SpellName(id)
    if type(id) ~= "number" or Secret(id) then return nil end
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if type(name) ~= "string" or Secret(name) or name == "" then return nil end
    return name
end

-- Les noms, dans la langue du client, des sorts d'une liste : { [nom] = true }. Refait tant qu'un nom manque.
local sets = {}
local function NameSet(key, ids)
    local set = sets[key]
    if set and set.complete then return set.names end
    local names, complete = {}, true
    for _, id in ipairs(ids) do
        local name = SpellName(id)
        if name then names[name] = true else complete = false end
    end
    sets[key] = { names = names, complete = complete }
    return names
end

local function Known(id)
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    return C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(id) or false
end

-- Les rangs pris dans nos trois talents. Deux lectures, selon ce que le client offre : l'arbre de talents
-- récent (C_Traits), sinon l'ancien (GetTalentInfo). Un talent se reconnaît à son numéro de sort, ou à son nom
-- dans la langue du client. Rend les rangs, et vrai si une lecture a abouti.
local function ScanTalents()
    local byId, byName = {}, {}
    for key, id in pairs(TALENTS) do
        byId[id] = key
        local name = SpellName(id)
        if name then byName[name] = key end
    end
    local ranks = { litany = 0, improvedHealing = 0, mentalAgility = 0 }
    local read = false
    local function Consider(name, spellID, rank)
        local key = (spellID and byId[spellID]) or (name and byName[name])
        rank = tonumber(rank) or 0
        if key and rank > ranks[key] then ranks[key] = rank end
        read = true
    end
    pcall(function()
        local configID = C_ClassTalents.GetActiveConfigID()
        local config = C_Traits.GetConfigInfo(configID)
        for _, treeID in ipairs(config.treeIDs) do
            for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID)) do
                local node = C_Traits.GetNodeInfo(configID, nodeID)
                for _, entryID in ipairs(node and node.entryIDs or {}) do
                    local entry = C_Traits.GetEntryInfo(configID, entryID)
                    local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                    if def then
                        local rank = tonumber(node.activeRank) or tonumber(node.currentRank) or 0
                        local active = node.activeEntry and node.activeEntry.entryID
                        if active and active ~= entryID then rank = 0 end -- l'autre choix du même emplacement
                        Consider(def.overrideName or SpellName(def.spellID), def.spellID, rank)
                    end
                end
            end
        end
    end)
    if not read and GetNumTalentTabs and GetNumTalents and GetTalentInfo then
        pcall(function()
            for tab = 1, GetNumTalentTabs() do
                for index = 1, GetNumTalents(tab) do
                    local name, _, _, _, rank = GetTalentInfo(tab, index)
                    Consider(name, nil, rank)
                end
            end
        end)
    end
    return ranks, read
end

-- Le pourcentage du talent : par son rang, sinon lu dans sa description, sinon celui du dernier rang.
local function LitanyPercent(rank)
    if LITANY_PERCENT[rank] then return LITANY_PERCENT[rank] end
    local text = C_Spell and C_Spell.GetSpellDescription and C_Spell.GetSpellDescription(TALENTS.litany)
    if type(text) == "string" and not Secret(text) then
        -- « 10 % » : le français met une espace insécable, de deux ou trois octets, avant le signe.
        local found = tonumber(text:match("(%d+)[^%d%%]?[^%d%%]?[^%d%%]?%%"))
        if found and found > 0 and found <= 100 then return found end
    end
    return LITANY_PERCENT[#LITANY_PERCENT]
end

function M:ReadTalents()
    local _, class = UnitClass("player")
    local ranks, read = ScanTalents()
    if read or not self.ranks then self.ranks, self.talentsRead = ranks, read end
    local known = self.ranks.litany > 0 or Known(TALENTS.litany)
    self.active = class == "PRIEST" and known
    self.percent = LitanyPercent(self.ranks.litany)
    self:Render()
end

-- Après un changement, les talents se lisent parfois avec retard : on relit quelques fois.
function M:ReadTalentsSoon()
    self.rescan = (self.rescan or 0) + 1
    local token = self.rescan
    self:ReadTalents()
    for _, delay in ipairs(RESCAN) do
        C_Timer.After(delay, function()
            if token == M.rescan and M.db.enabled then M:ReadTalents() end
        end)
    end
end

-- Coût en mana du sort, tel que le jeu l'affiche (réductions des talents comprises) ; 0 si illisible.
local function ShownCost(spellID)
    local read = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
    if not read then return 0 end
    local ok, costs = pcall(read, spellID)
    if not ok or type(costs) ~= "table" or (issecrettable and issecrettable(costs)) then return 0 end
    for _, cost in ipairs(costs) do
        if type(cost) == "table" and not Secret(cost.type) and not Secret(cost.cost) and cost.type == MANA then
            return cost.cost or 0
        end
    end
    return 0
end

local function Instant(spellID)
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
    local time = type(info) == "table" and info.castTime
    return type(time) == "number" and not Secret(time) and time == 0
end

-- Le coût de base : le coût affiché, les réductions des talents défaites. Gardé par sort, pour les fois où
-- le coût affiché est nul (sort gratuit).
function M:BaseCost(name, spellID, shown)
    if shown <= 0 then return baseCache[spellID] or 0 end
    local cut = 0
    if NameSet("cheaper", CHEAPER)[name] then cut = cut + (IMPROVED_HEALING[self.ranks.improvedHealing] or 0) end
    if Instant(spellID) then cut = cut + (MENTAL_AGILITY[self.ranks.mentalAgility] or 0) end
    local base = math.floor(shown / (1 - cut / 100) + 0.5)
    baseCache[spellID] = base
    return base
end

-- La cible nommée à l'envoi du sort est-elle amie ? Vrai, faux, ou rien si on ne peut pas le dire.
local function TargetIsFriendly(target)
    if Secret(target) then return nil end
    if not target or target == "" then return true end -- pas de cible : sur soi
    local ok, friendly = pcall(function()
        for _, unit in ipairs({ "target", "mouseover", "focus", "targettarget", "player" }) do
            if UnitExists(unit) and UnitName(unit) == target then
                return UnitIsFriend("player", unit) and true or false
            end
        end
    end)
    if ok then return friendly end
    return nil
end

-- Comptage ------------------------------------------------------------------------------------

function M:Reset()
    self.db.stats = { heals = 0, procs = 0, saved = 0, spells = {} }
    self:Render()
end

-- Un sort du joueur vient de réussir.
function M:Cast(castGUID, spellID)
    if Secret(spellID) then return end
    if castGUID and not Secret(castGUID) then
        if castGUID == lastCast then return end
        lastCast = castGUID
    end
    local name = SpellName(spellID)
    if not name then return end
    if name == SpellName(INNER_FOCUS) then
        innerFocus = true -- le sort suivant est gratuit
        return
    end
    -- La gratuité part avec le sort suivant, soin ou non.
    local free = castGUID and not Secret(castGUID) and castFree[castGUID]
    if free then castFree[castGUID] = nil end
    if not free and innerFocus then -- un sort instantané n'a pas de début d'incantation
        free, innerFocus = true, false
    end
    if not NameSet("heals", HEALS)[name] then return end

    local now = GetTime()
    if name == SpellName(PENANCE) then
        -- Les salves suivantes d'une canalisation ne sont pas de nouveaux sorts : seul le premier événement
        -- après un envoi compte ; si l'envoi n'a pas été vu, une fenêtre de quelques secondes en tient lieu.
        if self.sawSent then
            if not armed then return end
            armed = false
        else
            if now < channelUntil then return end
            channelUntil = now + CHANNEL_WINDOW
        end
        -- Lancée sur un ennemi, c'est une attaque : elle ne compte pas du tout.
        if now - sentAt < SENT_FRESH and sentFriendly == false then return end
    end

    local shown = ShownCost(spellID)
    local base = self:BaseCost(name, spellID, shown)
    local stats = self.db.stats
    -- Le talent compare ce soin au précédent, quel qu'il soit : c'est noté avant toute exclusion.
    local proc = stats.last ~= nil and stats.last ~= name
    stats.last = name
    stats.lastIcon = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID) or nil -- pour l'icône du cadre
    -- Gratuit sans Focalisation améliorée : offert par autre chose, on ne le compte pas.
    if not free and shown == 0 then return self:Render() end

    stats.heals = stats.heals + 1
    local entry = stats.spells[name]
    if not entry then
        entry = { casts = 0, procs = 0, saved = 0 }
        stats.spells[name] = entry
    end
    entry.casts = entry.casts + 1
    if proc then
        local saved = math.floor(base * (self.percent or 0) / 100 + 0.5)
        stats.procs, stats.saved = stats.procs + 1, stats.saved + saved
        entry.procs, entry.saved = entry.procs + 1, entry.saved + saved
    end
    self:Render()
end

function M:Handle(event, ...)
    if event == "UNIT_SPELLCAST_SENT" then
        local _, target, _, spellID = ...
        self.sawSent = true
        if not Secret(spellID) and SpellName(spellID) == SpellName(PENANCE) then
            armed, sentAt, sentFriendly = true, GetTime(), TargetIsFriendly(target)
        end
    elseif event == "UNIT_SPELLCAST_START" then
        local _, castGUID = ...
        if innerFocus and castGUID and not Secret(castGUID) then
            castFree[castGUID] = true
            innerFocus = false
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if not self.active then return end
        local _, castGUID, spellID = ...
        self:Cast(castGUID, spellID)
    elseif event == "PLAYER_DEAD" then
        innerFocus, armed, channelUntil = false, false, 0 -- la mort retire Focalisation améliorée
        wipe(castFree)
    elseif event == "PLAYER_ENTERING_WORLD" then
        local login = ...
        innerFocus = false
        wipe(castFree)
        if login and self.db.resetOnLogin then self.db.stats = { heals = 0, procs = 0, saved = 0, spells = {} } end
        self:ReadTalentsSoon()
    else
        self:ReadTalentsSoon() -- talents ou sorts changés
    end
end

function M:OnEvent(event, ...)
    local ok, problem = pcall(self.Handle, self, event, ...)
    if not ok then self.lastError = tostring(problem) end
end

-- Cadre -------------------------------------------------------------------------------------
-- Choix de LJ sur maquette (2026-12-08), d'après la fenêtre de l'addon d'origine : l'icône du dernier soin
-- à gauche ; à droite un panneau à notre style, la mana rendue en grand, les procs sur les soins en petit,
-- le dernier soin dessous. Pas de détail par sort dans le cadre : /ljw litanie etat le donne.

local ICON, GAP, PANEL_WIDTH, PANEL_HEIGHT, PAD = 44, 6, 190, 86, 10
local WIDTH = ICON + GAP + PANEL_WIDTH
local FALLBACK_ICON = 134943 -- l'icône de l'addon d'origine, si le talent n'en donne pas
local RESET_ICON = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\reset.tga"

local function Rate(part, whole)
    return whole > 0 and part / whole or 0
end

local function Percent(part, whole)
    return math.floor(Rate(part, whole) * 100 + 0.5)
end

local function Edges(owner, color, alpha)
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local edge = Style.Fill(owner, "BORDER", color[1], color[2], color[3], alpha)
        local flat = side == "TOP" or side == "BOTTOM"
        edge:SetPoint(flat and (side .. "LEFT") or ("TOP" .. side))
        edge:SetPoint(flat and (side .. "RIGHT") or ("BOTTOM" .. side))
        if flat then edge:SetHeight(1) else edge:SetWidth(1) end
    end
end

function M:Build()
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(WIDTH, PANEL_HEIGHT)
    view:SetFrameStrata("LOW")
    view:Hide()
    -- Le cadre se glisse directement à la souris, comme les suivis.
    view:SetMovable(true)
    view:SetClampedToScreen(true)
    view:EnableMouse(true)
    view:RegisterForDrag("LeftButton")
    view:SetScript("OnDragStart", function() view:StartMoving() end)
    view:SetScript("OnDragStop", function()
        view:StopMovingOrSizing()
        local x, top = view:GetCenter(), view:GetTop()
        local centerX, centerY = UIParent:GetCenter()
        if x and top and centerX then M:MoveTo(math.floor(x - centerX + 0.5), math.floor(top - centerY + 0.5)) end
    end)

    self.view = view
    self:Dress()
    self:Place()
end

-- La face d'avant : l'icône à gauche, un panneau sombre à liseré cyan à droite.
function M:BuildFlat()
    local flat = CreateFrame("Frame", nil, self.view)
    flat:SetSize(WIDTH, PANEL_HEIGHT)
    flat:SetPoint("TOPLEFT", self.view, "TOPLEFT", 0, 0)

    local box = CreateFrame("Frame", nil, flat)
    box:SetSize(ICON, ICON)
    box:SetPoint("TOPLEFT", flat, "TOPLEFT", 0, 0)
    Style.Fill(box, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.86):SetAllPoints()
    flat.icon = box:CreateTexture(nil, "ARTWORK")
    flat.icon:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
    flat.icon:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
    flat.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    Edges(box, CYAN, 1)

    local panel = CreateFrame("Frame", nil, flat)
    panel:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
    panel:SetPoint("TOPRIGHT", flat, "TOPRIGHT", 0, 0)
    Style.Fill(panel, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.86):SetAllPoints()
    local accent = Style.Fill(panel, "BORDER", CYAN[1], CYAN[2], CYAN[3], 1)
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)

    flat.title = Style.Label(panel, false, 10)
    flat.title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -8)
    flat.title:SetTextColor(CYAN[1], CYAN[2], CYAN[3])
    flat.main = Style.Label(panel, true, 28)
    flat.main:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -21)
    flat.main:SetTextColor(CYAN[1], CYAN[2], CYAN[3])
    flat.share = Style.Label(panel, false, 11, "RIGHT")
    flat.share:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -36)
    flat.share:SetTextColor(GREY[1], GREY[2], GREY[3])
    -- Remise à zéro, dans le coin du panneau (demande de LJ, 2026-12-08) : gris, cyan sous la souris.
    -- Une icône plutôt qu'un mot (retour de LJ) : une flèche circulaire blanche, dessinée par nous
    -- (Textures/reset.tga), teintée ici.
    local reset = CreateFrame("Button", nil, panel)
    reset:SetSize(18, 18)
    reset:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD + 4, -4)
    local arrow = reset:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(13, 13)
    arrow:SetPoint("CENTER")
    arrow:SetTexture(RESET_ICON)
    arrow:SetVertexColor(GREY[1], GREY[2], GREY[3])
    reset:SetScript("OnEnter", function(self)
        arrow:SetVertexColor(CYAN[1], CYAN[2], CYAN[3])
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remettre les compteurs à zéro", 1, 1, 1)
        GameTooltip:Show()
    end)
    reset:SetScript("OnLeave", function()
        arrow:SetVertexColor(GREY[1], GREY[2], GREY[3])
        GameTooltip:Hide()
    end)
    reset:SetScript("OnClick", function() M:Reset() end)

    local unit = Style.Label(panel, false, 9)
    unit:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -52)
    unit:SetTextColor(GREY[1], GREY[2], GREY[3])
    unit:SetText(Style.Spaced("mana rendue"))
    local caption = Style.Label(panel, false, 11)
    caption:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -67)
    caption:SetTextColor(GREY[1], GREY[2], GREY[3])
    caption:SetText("dernier soin")
    flat.last = Style.Label(panel, true, 12)
    flat.last:SetPoint("LEFT", caption, "RIGHT", 5, 0)
    flat.last:SetWidth(PANEL_WIDTH - 2 * PAD - 72) -- ce qu'il reste à droite du libellé ; un nom long est coupé
    flat.last:SetWordWrap(false)
    flat.last:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    return flat
end

-- Parchemin (nouvelle direction artistique, 2026-12-30) ----------------------------------------
-- Choix de LJ, pas à pas avant de générer l'image : la forme (« Parchemin »), le ton (« sombre, encre
-- d'or »), « avec un peu un flux de lumière autour ». L'image (un rouleau de vélin sombre entre deux
-- rouleaux dorés, une lettrine à l'ouverture vide, un sceau de cire) est ajustée par
-- tasks/barres/outils/parchemin.py, qui donne aussi les nombres ci-dessous. Le flux de lumière n'est pas
-- peint : un voile doré qui respire derrière le parchemin, et deux traînées de lumière qui en font le
-- tour. Leur forme vient de quatre retours de LJ le même jour : « une traînée tout autour du parchemin »,
-- « plus larges et plus légères, genre semi-transparent », « pas rectilignes non plus, genre un peu
-- zigzag autour des contours », puis, sur un tracé dessiné à la main par-dessus la maquette, « plus
-- espacés dans cette idée-là » : une grande boucle souple qui passe tantôt dehors, tantôt sur le parchemin.
-- La face d'avant reste (/ljw litanie peinte, ou si le parchemin ne peut pas être bâti).

local SCROLL_ART = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\windows\\litany\\"
local SOFT_DOT = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\windows\\glow.tga"
-- En unités d'écran, dans la toile de frame.tga (512 x 128), comptées de son coin haut gauche.
local SCROLL = {
    canvasW = 512, canvasH = 128,
    left = 106, top = 3.5, width = 300, height = 121, -- l'emprise du parchemin
    hole = { 132.3, 41.7, 36.8, 43.3 },               -- l'ouverture de la lettrine : gauche, haut, largeur, hauteur
    sheetTop = 24.8, sheetRight = 388.2, sheetBottom = 104.2, -- la feuille, à son liseré d'or
    text = 182,                                       -- où le texte commence, à droite de la lettrine
    seal = { 377.6, 36.8, 10.5 },                     -- le sceau de cire : centre, rayon
    drop = 4.5,                                       -- l'ombre portée tombe de cette hauteur
}
local INK, SOFT, NAME = Style.GOLD, { 0.69, 0.63, 0.53 }, { 1, 0.77, 0.35 }
local LIGHT = { 1, 0.8, 0.35 }   -- le voile
local SPARK = { 1, 0.92, 0.66 }  -- les éclats
local VEIL, VEIL_SWING, VEIL_PACE = 0.34, 0.09, 1.4 -- opacité du voile, son battement, sa cadence
local LAP = 14                   -- secondes pour qu'une traînée fasse le tour
local COMETS, TAIL = 2, 40       -- traînées qui tournent, et points de chacune
local TAIL_GAP = 6               -- unités entre deux points : ils se recouvrent, pour un trait continu
local TRAIL_WIDE, TRAIL_THIN = 28, 12 -- largeur d'un point en tête de traînée, et en queue
local TRAIL_ALPHA = 0.14         -- opacité d'un point en tête ; quatre à cinq points se recouvrent
-- La boucle : un ovale un peu carré centré sur le parchemin, qui longe le bord de la feuille et déborde
-- les rouleaux, déformé par une onde longue (cinq ondulations sur le tour, comptées en distance pour
-- qu'elles soient aussi espacées sur les grands côtés qu'aux bouts) qui glisse lentement.
local ORBIT_A, ORBIT_B = 158, 48 -- ses demi-axes, en unités
local ORBIT_SQUARE = 0.5         -- 1 : une ellipse ; plus petit : plus proche d'un rectangle
local WAVE = 15                  -- écart de l'onde à l'ovale, vers le dehors puis vers le dedans
local LOBES = 5                  -- ondulations sur un tour
local WAVE_DRIFT = 0.3           -- glissement de l'onde, en radians par seconde
local SAMPLES = 240              -- pas de la table qui rend la vitesse régulière le long de l'ovale

-- Le point de la boucle à l'angle donné, compté du centre du parchemin (y vers le bas). Sans `phase`,
-- l'ovale seul ; avec, l'ovale écarté le long de sa normale par l'onde, prise à cette phase.
local function Orbit(angle, phase)
    local cos, sin = math.cos(angle), math.sin(angle)
    local x = ORBIT_A * (cos < 0 and -1 or 1) * math.abs(cos) ^ ORBIT_SQUARE
    local y = ORBIT_B * (sin < 0 and -1 or 1) * math.abs(sin) ^ ORBIT_SQUARE
    if not phase then return x, y end
    local nx, ny = x / (ORBIT_A * ORBIT_A), y / (ORBIT_B * ORBIT_B)
    local norm = math.sqrt(nx * nx + ny * ny)
    if norm == 0 then return x, y end
    local sway = WAVE * math.sin(phase)
    return x + nx / norm * sway, y + ny / norm * sway
end

-- À angle régulier, un point file sur les grands côtés et traîne aux bouts. Cette table donne, pour des
-- pas égaux de distance le long de l'ovale, l'angle où l'on se trouve. Rend la table et la longueur du tour.
local function Pacing()
    local lengths, total = { 0 }, 0
    local fromX, fromY = Orbit(0)
    for index = 1, SAMPLES do
        local x, y = Orbit(2 * math.pi * index / SAMPLES)
        total = total + math.sqrt((x - fromX) ^ 2 + (y - fromY) ^ 2)
        lengths[index + 1] = total
        fromX, fromY = x, y
    end
    local angles, step = {}, 1
    for index = 0, SAMPLES - 1 do
        local target = total * index / SAMPLES
        while lengths[step + 1] < target do step = step + 1 end
        local span = lengths[step + 1] - lengths[step]
        angles[index + 1] = 2 * math.pi * (step - 1 + (span > 0 and (target - lengths[step]) / span or 0)) / SAMPLES
    end
    angles[SAMPLES + 1] = 2 * math.pi
    return angles, total
end

-- L'angle à la distance `d` (entre 0 et `lap`) le long de l'ovale.
local function AngleAt(angles, d, lap)
    local place = d / lap * SAMPLES
    local index = math.floor(place)
    local from = angles[index + 1]
    return from + (angles[index + 2] - from) * (place - index)
end

function M:BuildScroll()
    local view, s = self.view, SCROLL
    local scroll = CreateFrame("Frame", nil, view)
    scroll:SetSize(s.width, s.height)
    scroll:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    -- Pose `region` par son `point` sur le point (x, y) de la toile.
    local function At(region, point, x, y)
        region:SetPoint(point, scroll, "TOPLEFT", x - s.left, s.top - y)
    end

    scroll.shadow = scroll:CreateTexture(nil, "BACKGROUND", nil, -8)
    scroll.shadow:SetTexture(SCROLL_ART .. "shadow.tga")
    scroll.shadow:SetVertexColor(0, 0, 0)
    scroll.shadow:SetSize(s.canvasW, s.canvasH)
    At(scroll.shadow, "TOPLEFT", 0, s.drop)
    -- Le voile : la silhouette floue du parchemin, agrandie et dorée. En fondu normal, pour rester doré
    -- sur un décor clair.
    scroll.veil = scroll:CreateTexture(nil, "BACKGROUND", nil, -7)
    scroll.veil:SetTexture(SCROLL_ART .. "shadow.tga")
    scroll.veil:SetVertexColor(LIGHT[1], LIGHT[2], LIGHT[3])
    scroll.veil:SetSize(s.canvasW * 1.1, s.canvasH * 1.3)
    At(scroll.veil, "CENTER", s.canvasW / 2, s.canvasH / 2)

    -- L'icône du dernier soin, derrière l'ouverture de la lettrine. L'ouverture est plus haute que large :
    -- l'icône est rognée sur les côtés plutôt qu'écrasée.
    local wide, tall = s.hole[3] + 3, s.hole[4] + 3
    local half = 0.42 * math.min(1, wide / tall)
    scroll.icon = scroll:CreateTexture(nil, "BACKGROUND", nil, 2)
    scroll.icon:SetSize(wide, tall)
    scroll.icon:SetTexCoord(0.5 - half, 0.5 + half, 0.08, 0.92)
    At(scroll.icon, "CENTER", s.hole[1] + s.hole[3] / 2, s.hole[2] + s.hole[4] / 2)

    scroll.art = scroll:CreateTexture(nil, "ARTWORK")
    scroll.art:SetTexture(SCROLL_ART .. "frame.tga")
    scroll.art:SetSize(s.canvasW, s.canvasH)
    At(scroll.art, "TOPLEFT", 0, 0)

    local function Label(bold, size, color, justify)
        local label = Style.Label(scroll, bold, size, justify)
        label:SetTextColor(color[1], color[2], color[3])
        return label
    end
    scroll.title = Label(false, 9, SOFT)
    At(scroll.title, "TOPLEFT", s.text, s.sheetTop + 5)
    scroll.main = Label(true, 28, INK)
    At(scroll.main, "TOPLEFT", s.text, s.sheetTop + 16)
    local unit = Label(false, 8, SOFT)
    At(unit, "TOPLEFT", s.text, s.sheetTop + 47)
    unit:SetText(Style.Spaced("mana rendue"))
    scroll.share = Label(false, 11, SOFT, "RIGHT")
    At(scroll.share, "RIGHT", s.sheetRight - 8, s.sheetTop + 40)
    local caption = Label(false, 10.5, SOFT)
    At(caption, "TOPLEFT", s.text, s.sheetTop + 61)
    caption:SetText("dernier soin")
    scroll.last = Label(true, 11.5, NAME)
    scroll.last:SetPoint("LEFT", caption, "RIGHT", 5, 0)
    scroll.last:SetWidth(s.sheetRight - 8 - s.text - 70) -- un nom long est coupé
    scroll.last:SetWordWrap(false)

    -- La remise à zéro : le sceau de cire, qui s'éclaire sous la souris.
    local reset = CreateFrame("Button", nil, scroll)
    reset:SetSize(2 * s.seal[3], 2 * s.seal[3])
    At(reset, "CENTER", s.seal[1], s.seal[2])
    local lit = reset:CreateTexture(nil, "HIGHLIGHT")
    lit:SetTexture(SOFT_DOT)
    lit:SetBlendMode("ADD")
    lit:SetVertexColor(INK[1], INK[2], INK[3], 0.7)
    lit:SetPoint("TOPLEFT", -6, 6)
    lit:SetPoint("BOTTOMRIGHT", 6, -6)
    reset:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remettre les compteurs à zéro", 1, 1, 1)
        GameTooltip:Show()
    end)
    reset:SetScript("OnLeave", function() GameTooltip:Hide() end)
    reset:SetScript("OnClick", function() M:Reset() end)

    -- Les traînées : sur un cadre enfant, au-dessus de l'image et des textes.
    local sparks = CreateFrame("Frame", nil, scroll)
    sparks:SetAllPoints()
    scroll.dots = {}
    for comet = 1, COMETS do
        for rank = 1, TAIL do
            local dot = sparks:CreateTexture(nil, "OVERLAY")
            dot:SetTexture(SOFT_DOT)
            dot:SetBlendMode("ADD")
            local fade = 1 - (rank - 1) / TAIL
            dot:SetVertexColor(SPARK[1], SPARK[2], SPARK[3], TRAIL_ALPHA * fade)
            local size = TRAIL_THIN + (TRAIL_WIDE - TRAIL_THIN) * fade
            dot:SetSize(size, size)
            scroll.dots[#scroll.dots + 1] = { texture = dot, comet = comet, rank = rank }
        end
    end
    local angles, lap = Pacing()
    local centerX, centerY = s.left + s.width / 2, s.top + s.height / 2
    ns.OnUpdate(scroll, "litanie : flux de lumière", function()
        local now = GetTime()
        scroll.veil:SetAlpha(VEIL + VEIL_SWING * math.sin(now * VEIL_PACE))
        local head = (now % LAP) / LAP * lap
        for _, dot in ipairs(scroll.dots) do
            local d = (head + (dot.comet - 1) * lap / COMETS - (dot.rank - 1) * TAIL_GAP) % lap
            local x, y = Orbit(AngleAt(angles, d, lap), 2 * math.pi * LOBES * d / lap + now * WAVE_DRIFT)
            dot.texture:SetPoint("CENTER", scroll, "TOPLEFT", centerX + x - s.left, s.top - centerY - y)
        end
    end)
    return scroll
end

-- Montre le parchemin ou la face d'avant, bâtis à la demande, et donne sa taille au cadre.
function M:Dress()
    local view = self.view
    if not view then return end
    local painted = self.db.painted
    if painted and not self.scroll and not self.scrollFailed then
        local ok, result = pcall(self.BuildScroll, self)
        if ok then
            self.scroll = result
        else
            self.scrollFailed, self.lastError = true, tostring(result)
        end
    end
    painted = painted and self.scroll ~= nil
    if not painted and not self.flat then self.flat = self:BuildFlat() end
    if self.flat then self.flat:SetShown(not painted) end
    if self.scroll then self.scroll:SetShown(painted) end
    self.face = painted and self.scroll or self.flat
    if painted then
        -- La taille se règle sur le parchemin, pas sur le cadre : sa position reste comptée à l'échelle de l'écran.
        local zoom = self.db.zoom
        self.scroll:SetScale(zoom)
        self.scroll.shadow:SetAlpha(ns.ResourceArt and ns.ResourceArt.shadowAlpha or 0.6)
        view:SetSize(SCROLL.width * zoom, SCROLL.height * zoom)
    else
        view:SetSize(WIDTH, PANEL_HEIGHT)
    end
end

function M:Place()
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Remplit et montre le cadre : le parchemin ou la face d'avant, qui portent les mêmes champs.
function M:Draw(saved, procs, heals, percent, last, icon)
    local view, face = self.view, self.face
    face.title:SetText(Style.Spaced(("litanie · %d %%"):format(percent)))
    face.main:SetText(tostring(saved))
    face.share:SetText(("%d / %d · %d %%"):format(procs, heals, Percent(procs, heals)))
    face.last:SetText(last or "aucun encore")
    face.icon:SetTexture(icon or (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(TALENTS.litany)) or FALLBACK_ICON)
    -- L'ombre portée suit le réglage commun (/ljw cadres ombre), lu ici parce qu'il arrive après nous.
    if face.shadow then face.shadow:SetAlpha(ns.ResourceArt and ns.ResourceArt.shadowAlpha or 0.6) end
    view:Show()
end

function M:Render()
    local view = self.view
    if not view or self.unlocked then return end
    if not (self.db.enabled and self.active and self.db.open) then return view:Hide() end
    local stats = self.db.stats
    self:Draw(stats.saved, stats.procs, stats.heals, self.percent or 0, stats.last, stats.lastIcon)
end

-- Position ----------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.view then self:Place() end
end

M.mover = ns.NewMover("litanie de Lumière", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(self.view:GetWidth() + 30, self.view:GetHeight() + 24, self.db.x, self.db.y)
        self:Draw(430, 11, 14, 10, "Un sort de soins")
    else
        self.mover:Close()
        self:Render()
    end
end

ns.AddFrame({
    key = "litanie", anchor = "haut du cadre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw litanie           : ouvre ou ferme le cadre.
-- /ljw litanie zero      : remet les compteurs à zéro.
-- /ljw litanie connexion : remet ou non les compteurs à zéro à chaque connexion.
-- /ljw litanie etat      : ce que le module lit des talents et des sorts, et les compteurs.
-- /ljw litanie peinte    : le parchemin peint, ou la face d'avant.
-- /ljw litanie taille <60-160> : taille du parchemin, en pour cent.
function M:Command(arg)
    if arg == "" then
        self.db.open = not self.db.open
        self:Render()
        if not self.active then
            return ns.Print("litanie : cadre réservé au prêtre qui a le talent Litanie de Lumière (/ljw litanie etat).")
        end
        return ns.Print("litanie : cadre " .. (self.db.open and "ouvert." or "fermé."))
    elseif arg == "zero" then
        self:Reset()
        return ns.Print("litanie : compteurs remis à zéro.")
    elseif arg == "connexion" then
        self.db.resetOnLogin = not self.db.resetOnLogin
        return ns.Print("litanie : à chaque connexion, les compteurs sont " .. (self.db.resetOnLogin and "remis à zéro." or "gardés."))
    elseif arg == "peinte" then
        self.db.painted = not self.db.painted
        self:Dress()
        self:Render()
        if self.db.painted and not self.scroll then
            return ns.Print("litanie : le parchemin n'a pas pu être bâti, la face d'avant reste (/ljw litanie etat).")
        end
        return ns.Print("litanie : " .. (self.db.painted and "parchemin peint." or "face d'avant."))
    elseif arg:match("^taille") then
        local size = tonumber(arg:match("^taille%s*(%d+)$"))
        if size and size >= 60 and size <= 160 then
            self.db.zoom = size / 100
            self:Dress()
            self:Render()
        end
        return ns.Print(("litanie : parchemin à %d %%. /ljw litanie taille <60-160>"):format(math.floor(self.db.zoom * 100 + 0.5)))
    elseif arg ~= "etat" then
        return ns.Print("litanie : /ljw litanie [zero | connexion | etat | peinte | taille <60-160>] ; sans rien, ouvre ou ferme le cadre.")
    end
    local ranks = self.ranks or { litany = 0, improvedHealing = 0, mentalAgility = 0 }
    local stats = self.db.stats
    ns.Print(("litanie : %s, suivi %s."):format(SpellName(TALENTS.litany) or ("sort n° " .. TALENTS.litany .. " INCONNU du client"),
        self.active and "actif" or "inactif (pas prêtre, ou talent pas pris)"))
    print(("  talents %s : litanie rang %d (%d %% du coût), %s rang %d, %s rang %d ; talent connu comme sort : %s"):format(
        self.talentsRead and "lus" or "PAS lus", ranks.litany, self.percent or 0,
        SpellName(TALENTS.improvedHealing) or "Soin amélioré ?", ranks.improvedHealing,
        SpellName(TALENTS.mentalAgility) or "Sagacité ?", ranks.mentalAgility, Known(TALENTS.litany) and "oui" or "non"))
    local heals = {}
    for name in pairs(NameSet("heals", HEALS)) do heals[#heals + 1] = name end
    table.sort(heals)
    print(("  sorts de soins reconnus (%d sur %d) : %s"):format(#heals, #HEALS, table.concat(heals, ", ")))
    print(("  compteurs : %d soins, %d avec mana rendue, %d mana estimée ; dernier soin : %s"):format(stats.heals, stats.procs,
        stats.saved, stats.last or "aucun"))
    -- Le détail par sort, que le cadre ne montre pas.
    local names = {}
    for name in pairs(stats.spells) do names[#names + 1] = name end
    table.sort(names, function(a, b)
        if stats.spells[a].casts ~= stats.spells[b].casts then return stats.spells[a].casts > stats.spells[b].casts end
        return a < b
    end)
    for _, name in ipairs(names) do
        local entry = stats.spells[name]
        print(("    %s : %d soins, %d avec mana rendue (%d %%), %d mana"):format(name, entry.casts, entry.procs,
            Percent(entry.procs, entry.casts), entry.saved))
    end
    if _G.LitanyOfLightTrackerFrame then print("  l'addon LitanyOfLightTracker est encore chargé : les deux comptent en même temps.") end
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    litanie = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

local CAST_EVENTS = { "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED" }
-- Selon le client, l'un ou l'autre annonce un changement de talents ; un événement inconnu est ignoré.
local TALENT_EVENTS = { "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED",
    "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "SPELLS_CHANGED" }

function M:OnEnable()
    if not self.view then self:Build() end
    for _, event in ipairs(CAST_EVENTS) do self:RegisterUnitEvent(event, "player") end
    for _, event in ipairs(TALENT_EVENTS) do self:RegisterEvent(event) end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("PLAYER_DEAD")
    self:ReadTalentsSoon()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.unlocked = false
    self.mover:Close()
    if self.view then self.view:Hide() end
end
