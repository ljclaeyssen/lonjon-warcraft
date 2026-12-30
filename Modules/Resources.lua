-- Resources.lua : la barre de ressource du joueur, une par ressource, toutes à la même place.
--
--     3   ████████████████ 5746 / 5746 ░░░░   39.3/s      mana : règle des cinq secondes et régénération
--         ▔▔▔▔▔▔▔▔ (liseré rose : ce qu'il reste de la règle)
--
--         ████████████ 65 / 100 ░░░░░░░                    énergie : rien d'autre que la valeur
--         ━━━ ━━━ ━━━ ─── ───                              et un segment par point de combo
--
--         ██████ 34 / 100 ░░░░░░░░░░░░░                    rage : rien d'autre que la valeur
--
-- Un seul module, une seule place, une seule poignée (idée de LJ, 2026-12-01 : « ça pourrait faire un module
-- resources, quand j'aurai un war on fera la barre de rage pareil »). Il réunit l'ancien Modules/Mana.lua
-- (2026-11-28) et la barre d'énergie écrite le 2026-12-01. Chaque personnage voit la barre de sa ressource ;
-- un druide en félin a du mana et de l'énergie : la barre de mana reste en haut, celle d'énergie dessous ;
-- en ours, celle de rage prend la place de celle d'énergie.
--
-- Mana. Même disposition que la barre de FullManaForever dont LJ se servait (le nombre dans la barre, la
-- régénération à droite, les secondes de la règle à gauche), à notre style : aplats, Oxanium, pas de reflet
-- ni de cadre. La barre reste bleu mana foncé (demande de LJ, 2026-11-28). Ce que le client permet, d'après
-- FullManaForever (Core.lua, Regen.lua) et ses relevés en jeu :
--   * le mana courant est masqué en permanence, même hors combat : on ne le compare ni ne le calcule
--     jamais, on le confie à la barre (SetValue) et au texte (SetFormattedText) ;
--   * le mana maximum est lisible ;
--   * GetPowerRegen() rend la régénération normale et celle « en incantation » ; masquées en combat,
--     affichables quand même ;
--   * la règle des cinq secondes : un sort réussi qui coûte du mana suspend la régénération normale pendant
--     cinq secondes. Le sort et son coût sont lisibles (UNIT_SPELLCAST_SUCCEEDED, C_Spell.GetSpellPowerCost) ;
--     le décompte est le nôtre. Baguettes, potions et sorts gratuits ne la déclenchent pas ;
--   * sur Forever la régénération est continue : pas de tick de deux secondes à montrer.
--
-- Énergie. Demande de LJ (2026-12-01) : « comme celle de mana, sans mettre la régen ni la 5s rule, et juste
-- en dessous un truc esthétique pour les 5 points de combo ». Choix sur maquette : segments plats sur toute
-- la largeur, rouges tout le temps. L'énergie est tenue pour masquée comme le mana. Chaque point de combo
-- est une barre bornée de (n - 1) à n : le client la remplit ou non, sans que le code sache combien il y a
-- de points (procédé de DandersFrames_UnitFrames/ClassPower.lua, installé sur ce client). La barre
-- n'apparaît que si la ressource affichée est l'énergie : un voleur toujours, un druide en félin seulement.
--
-- Rage. Demande de LJ (2026-12-21) : « faut la rage maintenant, tout pareil que les autres ». La même barre
-- que celle d'énergie, en rouge foncé, sans rien dessous : un guerrier toujours, un druide en ours seulement.
-- Tenue pour masquée elle aussi.
local _, ns = ...

local Style = ns.Style
local Art = ns.ResourceArt -- l'habillage peint, un thème par classe (Modules/ResourceArt.lua)

local M = ns:NewModule("Resources", {
    x = 0, y = -230,     -- du centre de l'écran au milieu du bord haut de la première barre
    hideGameBars = true, -- cache la barre de ressource du jeu sous le personnage (pas celle du portrait)
    painted = true,      -- barre peinte au thème de la classe, quand la classe en a un
})

local POWER = Enum and Enum.PowerType or {}
local MANA, RAGE, ENERGY, COMBO = POWER.Mana or 0, POWER.Rage or 1, POWER.Energy or 3, POWER.ComboPoints or 4
local FSR = 5 -- secondes de la règle
local BAR_WIDTH, BAR_HEIGHT = 210, 16
local STACK_GAP = 6                           -- entre deux barres, quand le personnage en a deux
local STRIP_HEIGHT = 3
local SIDE_GAP = 8
local POINTS = 5
local PIP_HEIGHT, PIP_GAP, ROW_GAP = 5, 3, 3  -- hauteur d'un segment, écart entre segments, écart sous la barre
local ENERGY_HEIGHT = BAR_HEIGHT + ROW_GAP + PIP_HEIGHT
local BLUE = { 0.08, 0.24, 0.66 }     -- bleu mana foncé
local SPEND = { 0.45, 0.68, 1 }       -- bleu clair : le mana que le sort en cours va consommer
local GOLD = { 0.72, 0.58, 0.06 }     -- jaune énergie foncé, pour que le nombre blanc reste lisible
local RED = { 0.88, 0.28, 0.24 }      -- points de combo
local CRIMSON = { 0.62, 0.10, 0.10 }  -- rouge rage foncé, même raison
local TRACK = { 0.03, 0.05, 0.07, 0.85 }
local PALE = { 0.78, 0.97, 1 }
local DIM_ALPHA = 0.16                -- segment d'un point pas encore gagné
local MANA_EVERY, REGEN_EVERY, ENERGY_EVERY = 0.1, 0.5, 0.05
local EASE = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local CASTING_SPELL = 9 -- rang du numéro de sort dans les retours de UnitCastingInfo

local fsrUntil = 0 -- fin de la règle en cours, en temps de jeu

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Lecture -------------------------------------------------------------------------------

-- Ce que ce sort coûte dans cette ressource, là, maintenant (réductions comprises) ; rien s'il n'en coûte pas.
local function PowerCost(spellID, kind)
    if Secret(spellID) or type(spellID) ~= "number" then return nil end
    local read = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
    if not read then return nil end
    local ok, costs = pcall(read, spellID)
    if not ok or type(costs) ~= "table" or (issecrettable and issecrettable(costs)) then return nil end
    for _, cost in ipairs(costs) do
        if type(cost) == "table" and not Secret(cost.type) and not Secret(cost.cost)
            and cost.type == kind and (cost.cost or 0) > 0 then
            return cost.cost
        end
    end
    return nil
end

local function ManaCost(spellID)
    return PowerCost(spellID, MANA)
end

-- Mana maximum, ou rien si le personnage n'en a pas (ou si le client le masque).
local function MaxMana()
    local max = UnitPowerMax("player", MANA)
    if Secret(max) or type(max) ~= "number" or max <= 0 then return nil end
    return max
end

-- Maximum de cette ressource, ou rien si ce n'est pas la ressource affichée (ou si le client le masque).
local function MaxShown(wanted)
    local kind = UnitPowerType("player")
    if Secret(kind) or kind ~= wanted then return nil end
    local max = UnitPowerMax("player", wanted)
    if Secret(max) or type(max) ~= "number" or max <= 0 then return nil end
    return max
end

local function MaxEnergy() return MaxShown(ENERGY) end
local function MaxRage() return MaxShown(RAGE) end

-- Régénération du mana par seconde : celle « en incantation » pendant la règle, la normale sinon. Peut
-- être masquée (en combat) : bonne seulement pour un affichage.
local function Regen(inRule)
    local base, casting
    if UnitPowerType("player") ~= MANA and GetPowerRegenForPowerType then
        base, casting = GetPowerRegenForPowerType(MANA) -- druide transformé : son mana, pas sa rage
    else
        base, casting = GetPowerRegen()
    end
    if inRule then return casting end
    return base
end

-- Barre de mana du jeu -------------------------------------------------------------------
-- La nôtre remplace celle de l'affichage de ressources sous le personnage (demande de LJ,
-- 2026-11-28) : elle est rendue transparente, rien d'autre. Le relevé par mots-clés a confirmé que
-- PersonalResourceDisplayFrame existe sur ce client, mais pas son intérieur : le chemin ci-dessous
-- est celui du client moderne, et /ljw ressource dit s'il a abouti.

local function Usable(frame)
    return type(frame) == "table" and type(frame.SetAlpha) == "function"
        and not (frame.IsForbidden and frame:IsForbidden()) and frame or nil
end

-- La barre de mana sous le personnage ; rien si on ne la trouve pas.
-- Celle du portrait n'est pas touchée : la cacher laissait un emplacement vide dans le cadre du
-- joueur (retour de LJ, 2026-11-28).
local function GameBar()
    local display = _G.PersonalResourceDisplayFrame
    local personal = display and (display.PowerBar or display.ManaBar) or nil
    if not personal then personal = _G.ClassNameplateManaBarFrame end -- ancien affichage
    return Usable(personal)
end

-- Le jeu montre-t-il là une ressource que nous dessinons nous-mêmes ? Le mana, l'énergie (accord de LJ,
-- 2026-12-01) ou la rage. Toute autre ressource reste à la barre du jeu.
local function Drawn()
    local kind = UnitPowerType("player")
    if Secret(kind) then return false end
    return (kind == MANA and MaxMana() ~= nil) or MaxEnergy() ~= nil or MaxRage() ~= nil
end

-- Cache ou rend la barre du jeu. On ne la cache que si nous dessinons la ressource qu'elle montre.
local function ApplyGameBars(hide)
    local alpha = hide and 0 or 1
    local personal = GameBar()
    if personal and personal:GetAlpha() ~= alpha then personal:SetAlpha(alpha) end
end

-- Les points de combo du jeu sous le personnage (retour de LJ, 2026-12-01 : « t'as pas caché les points
-- d'énergie du jeu »). Aucun relevé de ces cadres sur ce client : les noms ci-dessous sont ceux du client
-- moderne (le bloc de classe de l'affichage de ressources) puis des anciens, et /ljw ressource dit combien
-- ont été trouvés.
local POINT_FRAMES = { "prdClassFrame", "ClassNameplateBarRogueFrame", "ClassNameplateBarFeralDruidFrame",
    "ClassNameplateBarRogueDruidFrame" }

local function GamePoints()
    local found = {}
    local display = _G.PersonalResourceDisplayFrame
    local container = Usable(display and display.ClassFrameContainer)
    if container then found[#found + 1] = container end
    for _, name in ipairs(POINT_FRAMES) do
        local frame = Usable(_G[name])
        if frame then found[#found + 1] = frame end
    end
    return found
end

-- Cache ou rend les points de combo du jeu. On ne les rend que si c'est nous qui les avions cachés : le bloc
-- de classe sert aussi à d'autres classes, auxquelles on ne touche pas.
local pointsHidden = false
local function ApplyGamePoints(hide)
    if not hide and not pointsHidden then return end
    local alpha = hide and 0 or 1
    for _, frame in ipairs(GamePoints()) do
        if frame:GetAlpha() ~= alpha then frame:SetAlpha(alpha) end
    end
    pointsHidden = hide and true or false
end

-- Sections -----------------------------------------------------------------------------

-- Une barre à notre style : fond sombre, aplat de couleur, texte blanc au centre.
local function NewBar(parent, color)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetStatusBarColor(color[1], color[2], color[3], 1)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return bar
end

local function BuildMana(parent)
    local section = CreateFrame("Frame", nil, parent)
    section:SetSize(BAR_WIDTH, BAR_HEIGHT)
    local track = section:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(TRACK[1], TRACK[2], TRACK[3], TRACK[4])

    -- Sous la barre, une seconde barre plus claire, toujours remplie jusqu'au mana actuel. Pendant
    -- une incantation la barre du dessus s'arrête au mana d'après le sort : la partie claire qui
    -- dépasse est ce que le sort va consommer. (Même principe que FullManaForever.)
    local spend = NewBar(section, SPEND)
    spend:SetAllPoints()
    local bar = NewBar(section, BLUE)
    bar:SetAllPoints()
    bar:SetFrameLevel(spend:GetFrameLevel() + 1)

    -- Liseré de la règle, le long du bas de la barre : il raccourcit pendant cinq secondes.
    local bad = Style.BAD
    local strip = bar:CreateTexture(nil, "OVERLAY")
    strip:SetColorTexture(bad[1], bad[2], bad[3], 1)
    strip:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    strip:SetHeight(STRIP_HEIGHT)
    strip:Hide()

    -- Les textes sont sur un cadre au-dessus du remplissage.
    local over = CreateFrame("Frame", nil, bar)
    over:SetAllPoints()
    local text = Style.Text(over, Style.BOLD, 12)
    text:SetPoint("CENTER", over, "CENTER", 0, 0)
    text:SetTextColor(1, 1, 1)
    local seconds = Style.Text(over, Style.BOLD, 16)
    seconds:SetPoint("RIGHT", section, "LEFT", -SIDE_GAP, 0)
    seconds:SetTextColor(bad[1], bad[2], bad[3])
    local regen = Style.Text(over, Style.REGULAR, 12)
    regen:SetPoint("LEFT", section, "RIGHT", SIDE_GAP, 0)

    section.spend, section.bar, section.strip = spend, bar, strip
    section.text, section.seconds, section.regen = text, seconds, regen
    section.track, section.over, section.flatStrip, section.color = track, over, strip, BLUE
    return section
end

-- Une section qui ne montre que la valeur : la barre en haut, le nombre dedans (énergie, rage).
local function BuildPlain(parent, color, height)
    local section = CreateFrame("Frame", nil, parent)
    section:SetSize(BAR_WIDTH, height)

    local bar = NewBar(section, color)
    bar:SetPoint("TOPLEFT", section, "TOPLEFT", 0, 0)
    bar:SetSize(BAR_WIDTH, BAR_HEIGHT)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(TRACK[1], TRACK[2], TRACK[3], TRACK[4])
    local over = CreateFrame("Frame", nil, bar)
    over:SetAllPoints()
    local text = Style.Text(over, Style.BOLD, 12)
    text:SetPoint("CENTER", over, "CENTER", 0, 0)
    text:SetTextColor(1, 1, 1)

    section.bar, section.text = bar, text
    section.track, section.over, section.color, section.extra = track, over, color, height - BAR_HEIGHT
    return section
end

local function BuildRage(parent)
    return BuildPlain(parent, CRIMSON, BAR_HEIGHT)
end

local function BuildEnergy(parent)
    local section = BuildPlain(parent, GOLD, ENERGY_HEIGHT)

    -- Les points de combo : une barre par point, bornée de (n - 1) à n.
    local width = (BAR_WIDTH - (POINTS - 1) * PIP_GAP) / POINTS
    local pips = {}
    for index = 1, POINTS do
        local pip = NewBar(section, RED)
        pip:SetPoint("BOTTOMLEFT", section, "BOTTOMLEFT", (index - 1) * (width + PIP_GAP), 0)
        pip:SetSize(width, PIP_HEIGHT)
        pip:SetMinMaxValues(index - 1, index)
        local dim = pip:CreateTexture(nil, "BACKGROUND")
        dim:SetAllPoints()
        dim:SetColorTexture(1, 1, 1, DIM_ALPHA)
        pips[index] = pip
    end

    section.pips = pips
    return section
end

-- Habillage ---------------------------------------------------------------------------

-- Met une section à l'habillage voulu : peinte au thème donné, ou plate comme avant (pas de thème).
-- La section prend la taille de l'ouverture du cadre peint ; les barres du jeu deviennent invisibles et ne
-- servent plus qu'à découvrir l'image (voir ResourceArt.lua).
-- Un habillage par thème, créé à sa première venue et gardé : le thème peut changer en jeu (la forme
-- d'ombre du prêtre a le sien), l'habillage d'avant se retire alors.
local function Dress(section, theme)
    section.paints = section.paints or {}
    if theme and section.paints[theme] == nil then
        local paint, problem = Art.New(section, theme, section.bar, section.spend)
        section.paints[theme] = paint or false
        if not paint then M.lastError = "habillage peint : " .. tostring(problem) end
    end
    local paint = theme and section.paints[theme] or nil
    if section.paint and section.paint ~= paint then section.paint:SetShown(false) end
    section.paint = paint
    local on = paint ~= nil
    section.painted = on
    section.width = on and paint.width or BAR_WIDTH
    local height = on and paint.height or BAR_HEIGHT
    if section.pips then
        -- Les points de combo : à la largeur de la barre, et sous les ornements du cadre quand elle est peinte.
        local drop = (on and paint.below or 0) + ROW_GAP
        local width = (section.width - (POINTS - 1) * PIP_GAP) / POINTS
        section.extra = drop + PIP_HEIGHT
        for index, pip in ipairs(section.pips) do
            pip:ClearAllPoints()
            pip:SetPoint("TOPLEFT", section.bar, "BOTTOMLEFT", (index - 1) * (width + PIP_GAP), -drop)
            pip:SetSize(width, PIP_HEIGHT)
        end
    end
    section:SetSize(section.width, height + (section.extra or 0))
    section.bar:SetSize(section.width, height) -- sans effet sur la barre de mana, accrochée à sa section
    section.track:SetShown(not on)
    local color = section.color
    section.bar:SetStatusBarColor(color[1], color[2], color[3], on and 0 or 1)
    if section.spend then section.spend:SetStatusBarColor(SPEND[1], SPEND[2], SPEND[3], on and 0 or 1) end
    if paint then paint:SetShown(true) end
    section.over:SetFrameLevel((on and paint.top or section.bar):GetFrameLevel() + 1)
    if section.flatStrip then
        -- Le liseré de la règle est celui de l'habillage ; les textes des côtés s'écartent des ornements.
        section.flatStrip:Hide()
        if paint then paint.strip:Hide() end
        section.strip = on and paint.strip or section.flatStrip
        section.seconds:ClearAllPoints()
        section.seconds:SetPoint("RIGHT", section, "LEFT", -(SIDE_GAP + (on and paint.padLeft or 0)), 0)
        section.regen:ClearAllPoints()
        section.regen:SetPoint("LEFT", section, "RIGHT", SIDE_GAP + (on and paint.padRight or 0), 0)
    end
    -- Ce qu'elle occupe sous son bord haut, pour la barre du dessous ; et ce que ses ornements dépassent
    -- au-dessus, quand c'est elle qui est dessous.
    section.stack = height + (on and paint.below or 0)
    section.lift = on and paint.above or 0
end

-- Habille les barres au thème de la classe (demande de LJ, 2026-12-29) : mana, énergie et rage.
function M:Skin()
    local _, class = UnitClass("player")
    local theme = self.db.painted and Art and Art.Active(Art.ForBar(class)) or nil
    self.theme = theme
    Dress(self.mana, theme)
    Dress(self.energy, theme)
    Dress(self.rage, theme)
    self.manaShown = nil -- les tailles ont pu changer : Layout repose les sections
end

-- Le thème suit la forme : la forme d'ombre du prêtre a sa déclinaison (Art.Active). Relu à l'événement de
-- changement de forme et, faute de savoir si le jeu le donne au prêtre, deux fois par seconde.
function M:FollowForm()
    if not (self.db.painted and Art and self.theme) then return end
    local _, class = UnitClass("player")
    if Art.Active(Art.ForBar(class)) == self.theme then return end
    self:Skin()
    self:Layout()
    if self.manaShown then self:ShowMana() end
end

function M:Flash(section)
    if section.painted then section.paint:Flash() end
end

-- Cadre -------------------------------------------------------------------------------

-- Le cadre n'est qu'un point d'accroche, toujours présent : c'est lui qui relève les ressources à
-- intervalles et décide quelles sections montrer.
function M:Build()
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(BAR_WIDTH, 1)
    view:SetFrameStrata("MEDIUM")
    self.view = view
    self.mana, self.energy, self.rage = BuildMana(view), BuildEnergy(view), BuildRage(view)
    self.mana:Hide()
    self.energy:Hide()
    self.rage:Hide()
    self.dressed = { self.mana, self.energy, self.rage }
    self:Skin()
    self.sinceMana, self.sinceRegen, self.sinceEnergy = MANA_EVERY, REGEN_EVERY, ENERGY_EVERY
    ns.OnUpdate(view, "Resources : image", function(_, elapsed)
        local ok, problem = pcall(M.Tick, M, elapsed)
        if not ok then M.lastError = tostring(problem) end
    end)
    self:Place()
end

function M:Place()
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Quelles sections montrer, et où : la première en haut, la suivante dessous (l'énergie ou la rage, jamais
-- les deux : c'est la ressource affichée). Pendant le déplacement des cadres, un personnage sans aucune des
-- trois voit la barre de mana, vide, pour savoir où elle sera.
-- Rend les maximums du mana, de l'énergie et de la rage (rien pour une ressource que le personnage n'a pas).
function M:Layout()
    local maxMana, maxEnergy, maxRage = MaxMana(), MaxEnergy(), MaxRage()
    local showMana = maxMana ~= nil or (self.unlocked == true and maxEnergy == nil and maxRage == nil)
    local showEnergy, showRage = maxEnergy ~= nil, maxRage ~= nil
    if showMana ~= self.manaShown or showEnergy ~= self.energyShown or showRage ~= self.rageShown then
        self.manaShown, self.energyShown, self.rageShown = showMana, showEnergy, showRage
        local below = showMana and -((self.mana.stack or BAR_HEIGHT) + STACK_GAP) or 0
        self.mana:SetShown(showMana)
        self.mana:ClearAllPoints()
        self.mana:SetPoint("TOP", self.view, "TOP", 0, 0)
        -- Sous la barre de mana, la seconde barre descend encore de la hauteur de ses propres ornements.
        self.energy:SetShown(showEnergy)
        self.energy:ClearAllPoints()
        self.energy:SetPoint("TOP", self.view, "TOP", 0, below - (showMana and self.energy.lift or 0))
        self.rage:SetShown(showRage)
        self.rage:ClearAllPoints()
        self.rage:SetPoint("TOP", self.view, "TOP", 0, below - (showMana and self.rage.lift or 0))
    end
    return maxMana, maxEnergy, maxRage
end

-- Affichage -----------------------------------------------------------------------------

function M:ShowMana()
    local max = MaxMana()
    if not max then return end
    local section = self.mana
    local mana = UnitPower("player", MANA) -- masqué : seulement pour les barres et le texte
    -- Le mana est masqué, donc pas de « mana − coût ». On décale à la place les bornes de la barre du
    -- dessus : de (coût) à (maximum + coût), elle se remplit comme s'il restait mana − coût.
    local cost = self.castCost or 0
    section.spend:SetMinMaxValues(0, max)
    pcall(section.spend.SetValue, section.spend, mana)
    section.bar:SetMinMaxValues(cost, max + cost)
    if not (EASE and cost == 0 and pcall(section.bar.SetValue, section.bar, mana, EASE)) then
        pcall(section.bar.SetValue, section.bar, mana)
    end
    if not pcall(section.text.SetFormattedText, section.text, "%d / %d", mana, max) then section.text:SetText("") end
    if section.painted then
        section.paint:SetFull(mana, max)
        section.paint:SetCharge(Art.PowerAlpha("player", MANA)) -- l'éclat du soleil de gauche suit le mana
    end
end

function M:ShowRegen(inRule)
    local regen = self.mana.regen
    local value = Regen(inRule)
    if not pcall(regen.SetFormattedText, regen, "%.1f/s", value) then regen:SetText("") end
    local color = inRule and Style.BAD or PALE
    regen:SetTextColor(color[1], color[2], color[3])
end

-- Remplit une section simple. Masquée ou non, la valeur ne sert qu'à la barre et au texte.
local function Fill(section, value, max)
    section.bar:SetMinMaxValues(0, max)
    if not (EASE and pcall(section.bar.SetValue, section.bar, value, EASE)) then
        pcall(section.bar.SetValue, section.bar, value)
    end
    if not pcall(section.text.SetFormattedText, section.text, "%d / %d", value, max) then section.text:SetText("") end
end

-- Les points de combo, comme l'énergie, ne servent qu'aux barres.
function M:ShowEnergy(max)
    local section = self.energy
    local energy = UnitPower("player", ENERGY)
    Fill(section, energy, max)
    if section.painted then section.paint:SetFull(energy, max) end
    local points = UnitPower("player", COMBO)
    for _, pip in ipairs(section.pips) do
        if not pcall(pip.SetValue, pip, points) then pip:SetValue(0) end
    end
end

function M:ShowRage(max)
    local section, rage = self.rage, UnitPower("player", RAGE)
    Fill(section, rage, max)
    if section.painted then
        section.paint:SetFull(rage, max)
        section.paint:SetCharge(Art.PowerAlpha("player", RAGE)) -- la barre chauffe avec la rage
    end
end

-- Chaque image : le liseré et les secondes de la règle, qui sont nos propres nombres. Les ressources et la
-- régénération sont relues à intervalles, et tout de suite quand la règle commence ou finit.
function M:Tick(elapsed)
    local left = math.max(0, fsrUntil - GetTime())
    local inRule = left > 0
    local mana = self.mana
    mana.strip:SetShown(inRule)
    if inRule then mana.strip:SetWidth((mana.width or BAR_WIDTH) * left / FSR) end
    local count = inRule and tostring(math.ceil(left - 0.001)) or ""
    if count ~= self.shownCount then
        self.shownCount = count
        mana.seconds:SetText(count)
    end

    -- Barres peintes : le remplissage coule, et un éclat marque la fin de la règle des cinq secondes.
    local ended = self.ruleOn and not inRule
    self.ruleOn = inRule
    local now = GetTime()
    for _, section in ipairs(self.dressed) do
        if section.painted and section:IsShown() then
            if section == mana then
                section.paint:SetRule(inRule)
                if ended then
                    section.paint:Flash()
                    section.paint:Wake()
                end
            end
            section.paint:Animate(elapsed, now)
        end
    end

    self.sinceEnergy = self.sinceEnergy + elapsed
    if self.sinceEnergy >= ENERGY_EVERY then
        self.sinceEnergy = 0
        local _, maxEnergy, maxRage = self:Layout() -- un changement de forme ou de ressource se voit ici aussi
        if maxEnergy then self:ShowEnergy(maxEnergy) end
        if maxRage then self:ShowRage(maxRage) end
    end
    self.sinceMana = self.sinceMana + elapsed
    if self.sinceMana >= MANA_EVERY then
        self.sinceMana = 0
        if self.manaShown then self:ShowMana() end
    end
    self.sinceRegen = self.sinceRegen + elapsed
    if self.sinceRegen >= REGEN_EVERY or inRule ~= self.wasInRule then
        self.sinceRegen, self.wasInRule = 0, inRule
        self:FollowForm()
        if self.manaShown then self:ShowRegen(inRule) end
        -- Rappelé régulièrement : le jeu peut remettre ses barres visibles, et un druide change de forme.
        if self.db.hideGameBars or self.gameBarsHidden then
            self.gameBarsHidden = self.db.hideGameBars and Drawn()
            pcall(ApplyGameBars, self.gameBarsHidden)
        end
        pcall(ApplyGamePoints, self.db.hideGameBars and MaxEnergy() ~= nil) -- nos segments les remplacent
    end
end

-- Le coût du sort en cours d'incantation, pour le marquer sur la barre de mana ; tout de suite à l'écran.
function M:SetCastCost(cost)
    if cost == self.castCost then return end
    self.castCost = cost
    if self.manaShown then self:ShowMana() end
end

function M:OnEvent(event, _, _, spellID)
    if event == "UNIT_SPELLCAST_START" then
        return self:SetCastCost(ManaCost(spellID))
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if ManaCost(spellID) then
            fsrUntil = GetTime() + FSR
            self:Flash(self.mana) -- éclat du sort lancé
        end
        if PowerCost(spellID, RAGE) then self:Flash(self.rage) end
        if PowerCost(spellID, ENERGY) then self:Flash(self.energy) end
        return self:SetCastCost(nil)
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        -- Un échec peut arriver pendant qu'un autre sort s'incante toujours (touche pressée trop tôt).
        if select(CASTING_SPELL, UnitCastingInfo("player")) == nil then self:SetCastCost(nil) end
        return
    end
    self:FollowForm()
    self:Layout() -- entrée en jeu, forme, maximum ou type de ressource changé
end

-- Position --------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.view then self:Place() end
end

M.mover = ns.NewMover("barre de ressource", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(BAR_WIDTH + 120, BAR_HEIGHT + 28, self.db.x, self.db.y)
        fsrUntil = GetTime() + FSR -- montre aussi la règle, le temps de placer la barre
    else
        self.mover:Close()
    end
    self:Layout()
end

-- « mana » reste accepté par /ljw pos : c'était le nom du cadre avant le regroupement.
ns.AddFrame({
    key = "ressource", alias = "mana", anchor = "haut de la barre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw ressource      : état
-- /ljw ressource test : joue la règle des cinq secondes sans rien lancer
-- /ljw ressource jeu  : cache ou non la barre de ressource du jeu sous le personnage
-- /ljw ressource peinte : barre peinte au thème de la classe, ou barre plate
-- /ljw mana, /ljw energie et /ljw rage font la même chose.
function M:Command(arg)
    if arg == "test" then
        fsrUntil = GetTime() + FSR
        return
    elseif arg == "jeu" then
        self.db.hideGameBars = not self.db.hideGameBars
        if not self.db.hideGameBars then
            self.gameBarsHidden = false
            pcall(ApplyGameBars, false)
            pcall(ApplyGamePoints, false)
        end
        return ns.Print("ressources : la barre de mana, d'énergie ou de rage du jeu sous le personnage est "
            .. (self.db.hideGameBars and "cachée." or "laissée visible."))
    end
    if arg == "peinte" then
        self.db.painted = not self.db.painted
        self:Skin()
        self:Layout()
        if self.db.painted and not self.theme then
            return ns.Print("ressources : barre peinte demandée, mais ta classe n'a pas encore de thème : elle reste plate.")
        end
        return ns.Print("ressources : barre " .. (self.db.painted and "peinte au thème de ta classe." or "plate."))
    end
    local maxMana, maxEnergy, maxRage = MaxMana(), MaxEnergy(), MaxRage()
    ns.Print(("ressources : position x %d, y %d. /ljw ressource test | jeu | peinte"):format(self.db.x, self.db.y))
    print("  habillage : " .. (not self.db.painted and "plat (choisi)"
        or (self.theme and "peint, thème " .. self.theme.dir or "plat, ta classe n'a pas encore de thème")))
    local _, class = UnitClass("player")
    local base = Art and Art.ForBar(class)
    if base and base.forms then -- le thème change avec la forme : ce que le jeu en dit
        local form = Art.Form()
        print("  forme lue : " .. (form and tostring(form) or "aucune") .. " (28 = forme d'ombre, thème « priestshadow »)")
    end
    print("  mana : " .. (maxMana and ("maximum %d ; règle des 5 s %s"):format(maxMana,
        fsrUntil > GetTime() and "en cours" or "inactive") or "ce personnage n'en a pas, barre cachée"))
    print("  énergie : " .. (maxEnergy and ("maximum %d, %d points de combo"):format(maxEnergy, POINTS)
        or "pas la ressource affichée de ce personnage, barre cachée"))
    print("  rage : " .. (maxRage and ("maximum %d"):format(maxRage)
        or "pas la ressource affichée de ce personnage, barre cachée"))
    local ok, personal = pcall(GameBar)
    print(("  barre de ressource du jeu sous le personnage : %s, %s (celle du portrait n'est pas touchée)"):format(
        self.db.hideGameBars and "à cacher" or "laissée visible", ok and personal and "trouvée" or "INTROUVABLE"))
    local found, points = pcall(GamePoints)
    local count = found and #points or 0
    print(count > 0 and ("  points de combo du jeu sous le personnage : %d cadre(s) trouvé(s), cachés avec l'énergie"):format(count)
        or "  points de combo du jeu sous le personnage : aucun cadre connu. /ljw releve *combo,personalresource,prd puis /reload")
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    ressource = M.Command,
    ressources = M.Command,
    mana = M.Command,
    energie = M.Command,
    rage = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

-- Réglages d'avant le regroupement (2026-12-01) : la place et les choix de la barre de mana étaient rangés
-- sous « Mana ». On les reprend une fois, puis on vide les anciens noms. Rend faux si la barre de mana
-- était coupée : le module regroupé le reste.
local function Adopt(db)
    local saved = LJW_DB
    local old = type(saved) == "table" and saved.Mana
    if type(saved) == "table" then saved.Mana, saved.Energy = nil, nil end
    if type(old) ~= "table" then return true end
    if type(old.x) == "number" then db.x = old.x end
    if type(old.y) == "number" then db.y = old.y end
    if type(old.hideGameBars) == "boolean" then db.hideGameBars = old.hideGameBars end
    if old.enabled == false then
        db.enabled = false
        return false
    end
    return true
end

function M:OnEnable()
    if not Adopt(self.db) then return end
    if not self.view then self:Build() end
    self.view:Show()
    self:Place()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    self:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    self:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
        self:RegisterUnitEvent(event, "player")
    end
    self:Layout()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.gameBarsHidden = false
    pcall(ApplyGameBars, false) -- notre barre s'en va : celle du jeu revient
    pcall(ApplyGamePoints, false)
    self.unlocked = false
    self.mover:Close()
    if self.view then self.view:Hide() end
end
