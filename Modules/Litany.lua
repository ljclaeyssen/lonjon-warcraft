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

    local box = CreateFrame("Frame", nil, view)
    box:SetSize(ICON, ICON)
    box:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
    Style.Fill(box, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.86):SetAllPoints()
    view.icon = box:CreateTexture(nil, "ARTWORK")
    view.icon:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
    view.icon:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -1, 1)
    view.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    Edges(box, CYAN, 1)

    local panel = CreateFrame("Frame", nil, view)
    panel:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
    panel:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    Style.Fill(panel, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.86):SetAllPoints()
    local accent = Style.Fill(panel, "BORDER", CYAN[1], CYAN[2], CYAN[3], 1)
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)

    view.title = Style.Label(panel, false, 10)
    view.title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -8)
    view.title:SetTextColor(CYAN[1], CYAN[2], CYAN[3])
    view.main = Style.Label(panel, true, 28)
    view.main:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -21)
    view.main:SetTextColor(CYAN[1], CYAN[2], CYAN[3])
    view.share = Style.Label(panel, false, 11, "RIGHT")
    view.share:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -36)
    view.share:SetTextColor(GREY[1], GREY[2], GREY[3])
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
    view.last = Style.Label(panel, true, 12)
    view.last:SetPoint("LEFT", caption, "RIGHT", 5, 0)
    view.last:SetWidth(PANEL_WIDTH - 2 * PAD - 72) -- ce qu'il reste à droite du libellé ; un nom long est coupé
    view.last:SetWordWrap(false)
    view.last:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    self.view = view
    self:Place()
end

function M:Place()
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Remplit et montre le cadre.
function M:Draw(saved, procs, heals, percent, last, icon)
    local view = self.view
    view.title:SetText(Style.Spaced(("litanie · %d %%"):format(percent)))
    view.main:SetText(tostring(saved))
    view.share:SetText(("%d / %d · %d %%"):format(procs, heals, Percent(procs, heals)))
    view.last:SetText(last or "aucun encore")
    view.icon:SetTexture(icon or (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(TALENTS.litany)) or FALLBACK_ICON)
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
        self.mover:Open(WIDTH + 30, PANEL_HEIGHT + 24, self.db.x, self.db.y)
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
    elseif arg ~= "etat" then
        return ns.Print("litanie : /ljw litanie [zero | connexion | etat] ; sans rien, ouvre ou ferme le cadre.")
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
