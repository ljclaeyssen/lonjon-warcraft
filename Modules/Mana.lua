-- Mana.lua : la barre de mana du joueur, avec la règle des cinq secondes.
--
--     3   ████████████████ 5746 / 5746 ░░░░   39.3/s
--         ▔▔▔▔▔▔▔▔ (liseré rose : ce qu'il reste de la règle)
--
-- Même disposition que la barre de FullManaForever dont LJ se servait (le nombre dans la barre, la
-- régénération à droite, les secondes de la règle à gauche), à notre style : aplats, Oxanium, pas de
-- reflet ni de cadre. La barre reste bleu mana foncé (demande de LJ, 2026-11-28).
--
-- Ce que le client permet, d'après FullManaForever (Core.lua, Regen.lua) et ses relevés en jeu :
--   * le mana courant est masqué en permanence, même hors combat : on ne le compare ni ne le
--     calcule jamais, on le confie à la barre (SetValue) et au texte (SetFormattedText) ;
--   * le mana maximum est lisible ;
--   * GetPowerRegen() rend la régénération normale et celle « en incantation » ; masquées en combat,
--     affichables quand même ;
--   * la règle des cinq secondes : un sort réussi qui coûte du mana suspend la régénération normale
--     pendant cinq secondes. Le sort et son coût sont lisibles (UNIT_SPELLCAST_SUCCEEDED,
--     C_Spell.GetSpellPowerCost) ; le décompte est le nôtre. Baguettes, potions et sorts gratuits ne
--     la déclenchent pas ;
--   * sur Forever la régénération est continue : pas de tick de deux secondes à montrer.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Mana", {
    x = 0, y = -230,     -- du centre de l'écran au milieu du bord haut de la barre
    hideGameBars = true, -- cache la barre de mana du jeu sous le personnage (pas celle du portrait)
})

local MANA = 0 -- Enum.PowerType.Mana
local FSR = 5  -- secondes de la règle
local BAR_WIDTH, BAR_HEIGHT = 210, 16
local STRIP_HEIGHT = 3
local SIDE_GAP = 8
local BLUE = { 0.08, 0.24, 0.66 }     -- bleu mana foncé
local SPEND = { 0.45, 0.68, 1 }       -- bleu clair : le mana que le sort en cours va consommer
local TRACK = { 0.03, 0.05, 0.07, 0.85 }
local PALE = { 0.78, 0.97, 1 }
local MANA_EVERY, REGEN_EVERY = 0.1, 0.5
local EASE = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut

local fsrUntil = 0 -- fin de la règle en cours, en temps de jeu

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Ce que ce sort coûte en mana, là, maintenant (réductions comprises) ; rien s'il n'en coûte pas.
local function ManaCost(spellID)
    if Secret(spellID) or type(spellID) ~= "number" then return nil end
    local read = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
    if not read then return nil end
    local ok, costs = pcall(read, spellID)
    if not ok or type(costs) ~= "table" or (issecrettable and issecrettable(costs)) then return nil end
    for _, cost in ipairs(costs) do
        if type(cost) == "table" and not Secret(cost.type) and not Secret(cost.cost)
            and cost.type == MANA and (cost.cost or 0) > 0 then
            return cost.cost
        end
    end
    return nil
end

-- Mana maximum, ou rien si le personnage n'en a pas (ou si le client le masque).
local function MaxMana()
    local max = UnitPowerMax("player", MANA)
    if Secret(max) or type(max) ~= "number" or max <= 0 then return nil end
    return max
end

-- Régénération par seconde : celle « en incantation » pendant la règle, la normale sinon. Peut être
-- masquée (en combat) : bonne seulement pour un affichage.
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
-- est celui du client moderne, et /ljw mana dit s'il a abouti.

local function Usable(frame)
    return type(frame) == "table" and type(frame.SetAlpha) == "function"
        and not (frame.IsForbidden and frame:IsForbidden()) and frame or nil
end

-- La barre de mana sous le personnage ; rien si on ne la trouve pas.
-- Celle du portrait n'est plus touchée : la cacher laissait un emplacement vide dans le cadre du
-- joueur (retour de LJ, 2026-11-28). Elle attendra un module sur les cadres d'unités.
local function GameBar()
    local display = _G.PersonalResourceDisplayFrame
    local personal = display and (display.PowerBar or display.ManaBar) or nil
    if not personal then personal = _G.ClassNameplateManaBarFrame end -- ancien affichage
    return Usable(personal)
end

-- Cache ou rend la barre du jeu. On ne la cache que si le joueur est bien sur du mana : pour un
-- druide transformé, elle montre sa rage ou son énergie, qu'il doit garder.
local function ApplyGameBars(hide)
    local alpha = hide and 0 or 1
    local personal = GameBar()
    if personal and personal:GetAlpha() ~= alpha then personal:SetAlpha(alpha) end
end

-- Cadre -------------------------------------------------------------------------------

function M:Build()
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(BAR_WIDTH, BAR_HEIGHT)
    view:SetFrameStrata("MEDIUM")
    local track = view:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(TRACK[1], TRACK[2], TRACK[3], TRACK[4])

    -- Sous la barre, une seconde barre plus claire, toujours remplie jusqu'au mana actuel. Pendant
    -- une incantation la barre du dessus s'arrête au mana d'après le sort : la partie claire qui
    -- dépasse est ce que le sort va consommer. (Même principe que FullManaForever.)
    local spend = CreateFrame("StatusBar", nil, view)
    spend:SetAllPoints()
    spend:SetStatusBarTexture(Style.WHITE)
    spend:SetStatusBarColor(SPEND[1], SPEND[2], SPEND[3], 1)
    spend:SetMinMaxValues(0, 1)
    spend:SetValue(0)

    local bar = CreateFrame("StatusBar", nil, view)
    bar:SetAllPoints()
    bar:SetFrameLevel(spend:GetFrameLevel() + 1)
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetStatusBarColor(BLUE[1], BLUE[2], BLUE[3], 1)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    self.spend = spend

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
    seconds:SetPoint("RIGHT", view, "LEFT", -SIDE_GAP, 0)
    seconds:SetTextColor(bad[1], bad[2], bad[3])
    local regen = Style.Text(over, Style.REGULAR, 12)
    regen:SetPoint("LEFT", view, "RIGHT", SIDE_GAP, 0)

    view:SetScript("OnUpdate", function(_, elapsed) M:OnUpdate(elapsed) end)
    self.view, self.bar, self.strip, self.text, self.seconds, self.regen = view, bar, strip, text, seconds, regen
    self.sinceMana, self.sinceRegen = MANA_EVERY, REGEN_EVERY
    self:Place()
end

function M:Place()
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Affichage -----------------------------------------------------------------------------

-- Montre la barre aux personnages qui ont du mana, la cache aux autres. Rend le mana maximum.
function M:Check()
    local max = MaxMana()
    self.view:SetShown(max ~= nil or self.unlocked == true)
    return max
end

function M:ShowMana()
    local max = MaxMana()
    if not max then
        if not self.unlocked then self.view:Hide() end
        return
    end
    local mana = UnitPower("player", MANA) -- masqué : seulement pour les barres et le texte
    -- Le mana est masqué, donc pas de « mana − coût ». On décale à la place les bornes de la barre du
    -- dessus : de (coût) à (maximum + coût), elle se remplit comme s'il restait mana − coût.
    local cost = self.castCost or 0
    self.spend:SetMinMaxValues(0, max)
    pcall(self.spend.SetValue, self.spend, mana)
    self.bar:SetMinMaxValues(cost, max + cost)
    if not (EASE and cost == 0 and pcall(self.bar.SetValue, self.bar, mana, EASE)) then pcall(self.bar.SetValue, self.bar, mana) end
    if not pcall(self.text.SetFormattedText, self.text, "%d / %d", mana, max) then self.text:SetText("") end
end

function M:ShowRegen(inRule)
    local value = Regen(inRule)
    if not pcall(self.regen.SetFormattedText, self.regen, "%.1f/s", value) then self.regen:SetText("") end
    local color = inRule and Style.BAD or PALE
    self.regen:SetTextColor(color[1], color[2], color[3])
end

-- Chaque image : le liseré et les secondes de la règle, qui sont nos propres nombres. Le mana et la
-- régénération sont relus à intervalles, et tout de suite quand la règle commence ou finit.
function M:OnUpdate(elapsed)
    local left = math.max(0, fsrUntil - GetTime())
    local inRule = left > 0
    self.strip:SetShown(inRule)
    if inRule then self.strip:SetWidth(BAR_WIDTH * left / FSR) end
    local count = inRule and tostring(math.ceil(left - 0.001)) or ""
    if count ~= self.shownCount then
        self.shownCount = count
        self.seconds:SetText(count)
    end

    self.sinceMana = self.sinceMana + elapsed
    if self.sinceMana >= MANA_EVERY then
        self.sinceMana = 0
        self:ShowMana()
    end
    self.sinceRegen = self.sinceRegen + elapsed
    if self.sinceRegen >= REGEN_EVERY or inRule ~= self.wasInRule then
        self.sinceRegen, self.wasInRule = 0, inRule
        self:ShowRegen(inRule)
        -- Rappelé régulièrement : le jeu peut remettre ses barres visibles, et un druide change de forme.
        if self.db.hideGameBars or self.gameBarsHidden then
            self.gameBarsHidden = self.db.hideGameBars and MaxMana() ~= nil and UnitPowerType("player") == MANA
            pcall(ApplyGameBars, self.gameBarsHidden)
        end
    end
end

local CASTING_SPELL = 9 -- rang du numéro de sort dans les retours de UnitCastingInfo

-- Le coût du sort en cours d'incantation, pour le marquer sur la barre ; tout de suite à l'écran.
function M:SetCastCost(cost)
    if cost == self.castCost then return end
    self.castCost = cost
    if self.view:IsShown() then self:ShowMana() end
end

function M:OnEvent(event, _, _, spellID)
    if event == "UNIT_SPELLCAST_START" then
        return self:SetCastCost(ManaCost(spellID))
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if ManaCost(spellID) then fsrUntil = GetTime() + FSR end
        return self:SetCastCost(nil)
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        -- Un échec peut arriver pendant qu'un autre sort s'incante toujours (touche pressée trop tôt).
        if select(CASTING_SPELL, UnitCastingInfo("player")) == nil then self:SetCastCost(nil) end
        return
    end
    self:Check() -- entrée en jeu, mana maximum ou type de ressource changé
end

-- Position --------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.view then self:Place() end
end

M.mover = ns.NewMover("barre de mana", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(BAR_WIDTH + 120, BAR_HEIGHT + 28, self.db.x, self.db.y)
        fsrUntil = GetTime() + FSR -- montre aussi la règle, le temps de placer la barre
    else
        self.mover:Close()
    end
    self:Check()
end

ns.AddFrame({
    key = "mana", anchor = "haut de la barre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw mana      : état
-- /ljw mana test : joue la règle des cinq secondes sans rien lancer
-- /ljw mana jeu  : cache ou non la barre de mana du jeu sous le personnage
function M:Command(arg)
    if arg == "test" then
        fsrUntil = GetTime() + FSR
        return
    elseif arg == "jeu" then
        self.db.hideGameBars = not self.db.hideGameBars
        if not self.db.hideGameBars then
            self.gameBarsHidden = false
            pcall(ApplyGameBars, false)
        end
        return ns.Print("mana : la barre de mana du jeu sous le personnage est "
            .. (self.db.hideGameBars and "cachée." or "laissée visible."))
    end
    local max = MaxMana()
    ns.Print(("mana : %s ; règle des 5 s %s ; position x %d, y %d. /ljw mana test | jeu"):format(
        max and ("maximum %d"):format(max) or "ce personnage n'a pas de mana, barre cachée",
        fsrUntil > GetTime() and "en cours" or "inactive", self.db.x, self.db.y))
    local ok, personal = pcall(GameBar)
    print(("  barre de mana du jeu sous le personnage : %s, %s (celle du portrait n'est pas touchée)"):format(
        self.db.hideGameBars and "à cacher" or "laissée visible", ok and personal and "trouvée" or "INTROUVABLE"))
end

M.commands = {
    mana = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    if not self.view then self:Build() end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    self:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
        self:RegisterUnitEvent(event, "player")
    end
    self:Check()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.gameBarsHidden = false
    pcall(ApplyGameBars, false) -- notre barre s'en va : celle du jeu revient
    self.unlocked = false
    self.mover:Close()
    self.view:Hide()
end
