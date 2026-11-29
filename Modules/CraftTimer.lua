-- CraftTimer.lua : le temps total d'une série de fabrications, au format des autres affichages.
--
--        3 / 8             fabrication en cours sur le total
--        0:15              temps restant pour toute la série
--   ━━ ━━ ━─ ── ── ── ──   un segment par fabrication ; celui en cours se remplit
--   r o u l e a u …        ce que l'on fabrique
--
-- Variante « A, segments » de la maquette choisie par LJ le 2026-11-28. L'idée et la façon de suivre
-- une série viennent de NaowhForever (NaowhForever_Professions/UI/CraftTimer.lua) :
--   * la série démarre quand le jeu appelle C_TradeSkillUI.CraftRecipe(recette, nombre), que l'on
--     écoute sans y toucher (hooksecurefunc) ; seules les séries d'au moins deux fabrications comptent ;
--   * chaque fabrication est une incantation du joueur : UNIT_SPELLCAST_START donne son début et sa
--     fin exacts, UNIT_SPELLCAST_SUCCEEDED en compte une de plus ;
--   * une interruption, un échec ou l'arrêt de la série (StopRecipeRepeat) y mettent fin.
-- Entre deux fabrications le jeu marque une courte pause, mesurée au fil de la série.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("CraftTimer", {
    x = 0, y = -180,    -- du centre de l'écran au milieu du bord haut du cadre
    hideCastBar = true, -- cache la barre d'incantation du jeu pendant une série
})

local WIDTH, BAR_HEIGHT = 230, 3
local SIZES = { top = 13, main = 32, label = 11, rule = WIDTH }
local HEIGHT = Style.FaceHeight(SIZES)
local GAP_WIDE, GAP_NARROW, MANY = 3, 1, 24 -- écart entre segments, resserré au-delà de MANY fabrications
local DIM_ALPHA = 0.16                      -- segments pas encore faits
local MIN_BATCH = 2
local GUESS_CAST, FIRST_PAUSE = 3, 0.3      -- durées supposées avant la première mesure
local STALE, STOP_GRACE, END_HOLD = 5, 1, 1
local MS = 1000
local CASTING_SPELL = 9                     -- rang du numéro de sort dans les retours de UnitCastingInfo
local EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }
local SAMPLE = { count = 8, done = 2, part = 0.5, left = 17, name = "Rouleau de tisse-mage" }
local TEST = { count = 6, cast = 1.5, name = "Fabrication d'essai" }

local job -- la série en cours : { recipeID, name, count, done, cast, pause, castStart, castEnd, lastEnd, start }

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function Clock(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

-- Affichage -----------------------------------------------------------------------------

function M:Build()
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(WIDTH, HEIGHT)
    view:SetFrameStrata("HIGH") -- reste lisible si une fenêtre du jeu passe à cet endroit de l'écran
    view:Hide()
    local face = Style.Face(view, view, SIZES)
    Style.Paint(face, Style.GOOD)
    face.rule:Hide() -- les segments prennent la place du trait
    local bar = CreateFrame("Frame", nil, view)
    bar:SetSize(WIDTH, BAR_HEIGHT)
    bar:SetPoint("CENTER", face.rule, "CENTER", 0, 0)
    view:SetScript("OnUpdate", function()
        if job then M:Render() end
    end)
    self.view, self.face, self.bar, self.tracks, self.fills = view, face, bar, {}, {}
    self:Place()
end

-- Sur l'écran de jeu, à sa place réglable, comme le minuteur de NaowhForever : LJ ne le veut pas
-- dans la fenêtre de métier (2026-11-28).
function M:Place()
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Barre d'incantation du jeu : cachée pendant une série, le minuteur la remplace (demande de LJ). On
-- la rend transparente sans la toucher autrement, et on lui rend sa transparence à la fin. Le jeu la
-- remet opaque à chaque incantation : c'est donc rappelé à chaque image, tant que la série dure.
local CAST_BARS = { "PlayerCastingBarFrame", "CastingBarFrame" }
local hiddenBars = {} -- [barre] = sa transparence d'origine

local function HideCastBars()
    for _, name in ipairs(CAST_BARS) do
        local bar = _G[name]
        if bar and bar.SetAlpha then
            if hiddenBars[bar] == nil then hiddenBars[bar] = bar:GetAlpha() end
            if bar:GetAlpha() ~= 0 then bar:SetAlpha(0) end
        end
    end
end

local function RestoreCastBars()
    for bar, alpha in pairs(hiddenBars) do bar:SetAlpha(alpha) end
    wipe(hiddenBars)
end

-- Dispose `count` segments sur la largeur du cadre.
function M:Layout(count)
    if self.laidOut == count then return end
    self.laidOut = count
    local gap = count > MANY and GAP_NARROW or GAP_WIDE
    local width = (WIDTH - (count - 1) * gap) / count
    local r, g, b = unpack(Style.GOOD)
    for index = 1, math.max(count, #self.tracks) do
        local track, fill = self.tracks[index], self.fills[index]
        if index <= count and not track then
            track = self.bar:CreateTexture(nil, "BACKGROUND")
            track:SetColorTexture(1, 1, 1, DIM_ALPHA)
            fill = self.bar:CreateTexture(nil, "ARTWORK")
            fill:SetColorTexture(r, g, b, 1)
            self.tracks[index], self.fills[index] = track, fill
        end
        if track then
            track:SetShown(index <= count)
            fill:Hide()
            if index <= count then
                local x = (index - 1) * (width + gap)
                track:ClearAllPoints()
                track:SetPoint("LEFT", self.bar, "LEFT", x, 0)
                track:SetSize(width, BAR_HEIGHT)
                fill:ClearAllPoints()
                fill:SetPoint("LEFT", self.bar, "LEFT", x, 0)
                fill:SetHeight(BAR_HEIGHT)
            end
        end
    end
    self.segment = width
end

-- `done` fabrications finies sur `count`, la suivante faite à `part` (0 à 1), `left` secondes restantes.
function M:Draw(count, done, part, left, name)
    self:Layout(count)
    local top, main = math.min(count, done + 1) .. " / " .. count, Clock(left)
    if top ~= self.shownTop then
        self.shownTop = top
        self.face.top:SetText(top)
    end
    if main ~= self.shownMain then
        self.shownMain = main
        self.face.main:SetText(main)
    end
    if name ~= self.shownName then
        self.shownName = name
        self.face.label:SetText(Style.Spaced((name or ""):lower()))
    end
    for index = 1, count do
        local share = index <= done and 1 or (index == done + 1 and part or 0)
        local fill = self.fills[index]
        fill:SetShown(share > 0)
        if share > 0 then fill:SetWidth(self.segment * share) end
    end
    self.view:Show()
end

-- Série en cours ---------------------------------------------------------------------------

-- Où en est la série : fabrications finies, part de celle en cours, secondes restantes.
local function Progress(now)
    if job.test then
        local elapsed = now - job.start
        local done = math.min(job.count, math.floor(elapsed / job.cast))
        if done >= job.count then return job.count, 0, 0 end
        return done, (elapsed % job.cast) / job.cast, job.count * job.cast - elapsed
    end
    local after = math.max(0, job.count - job.done - 1)
    if job.castEnd and now < job.castEnd then
        local length = job.castEnd - job.castStart
        return job.done, length > 0 and (now - job.castStart) / length or 0,
            (job.castEnd - now) + after * (job.cast + job.pause)
    end
    return job.done, 0, (job.count - job.done) * job.cast + after * job.pause
end

function M:Render()
    if self.db.hideCastBar and not job.test then HideCastBars() end
    local done, part, left = Progress(GetTime())
    self:Draw(job.count, done, part, left, job.name)
    if job.test and done >= job.count and not job.ending then self:Finish() end
end

function M:Stop()
    job = nil
    RestoreCastBars()
    self:UnregisterAllEvents()
    if self.watch then
        self.watch:Cancel()
        self.watch = nil
    end
    if not self.view then return end
    if self.unlocked then
        self:Draw(SAMPLE.count, SAMPLE.done, SAMPLE.part, SAMPLE.left, SAMPLE.name)
    else
        self.view:Hide()
    end
end

-- Dernière fabrication faite : la série reste affichée un instant, pleine, puis s'en va.
function M:Finish()
    local finished = job
    finished.ending = true
    C_Timer.After(END_HOLD, function()
        if job == finished then M:Stop() end
    end)
end

function M:Begin(new)
    self:Stop()
    job = new
    job.start = GetTime()
    job.touched = job.start -- dernier signe de vie de la série
    if not self.view then self:Build() end
    if not job.test then
        for _, event in ipairs(EVENTS) do self:RegisterUnitEvent(event, "player") end
        self:RegisterEvent("UPDATE_TRADESKILL_CAST_STOPPED")
        -- Filet de sécurité : si plus rien n'arrive bien après la durée d'une fabrication, on range.
        self.watch = C_Timer.NewTicker(1, function()
            if job and not job.test and GetTime() > job.touched + job.cast + job.pause + STALE then M:Stop() end
        end)
    end
    self:Render()
end

-- Le jeu vient de lancer `count` fabrications de `recipeID`.
local function OnCraft(recipeID, count)
    if not (M.db and M.db.enabled) or type(recipeID) ~= "number" then return end
    local asked = tonumber(count) or 1
    count = asked
    local recipe = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
    if type(recipe) == "table" and type(recipe.numAvailable) == "number" and recipe.numAvailable > 0 then
        count = math.min(count, recipe.numAvailable) -- pas plus que ce que les composants permettent
    end
    -- Gardé pour /ljw fabrication : de quoi comprendre pourquoi une série ne s'est pas affichée.
    M.lastCraft = ("recette %d, %s demandée(s), %d retenue(s)%s"):format(recipeID, tostring(asked), count,
        count < MIN_BATCH and ", pas de minuteur en dessous de deux" or "")
    if count < MIN_BATCH then return end
    local spell = C_Spell.GetSpellInfo(recipeID)
    local cast = type(spell) == "table" and (spell.castTime or 0) / MS or 0
    M:Begin({ recipeID = recipeID, count = count, done = 0, pause = FIRST_PAUSE,
        name = (type(recipe) == "table" and recipe.name) or (type(spell) == "table" and spell.name) or "",
        cast = cast > 0 and cast or GUESS_CAST })
end

-- L'incantation s'est arrêtée sans réussir : si la suivante ne démarre pas très vite, la série est finie.
local function CastStopped()
    local stopped = job
    C_Timer.After(STOP_GRACE, function()
        if job ~= stopped or job.ending then return end
        if select(CASTING_SPELL, UnitCastingInfo("player")) ~= job.recipeID then M:Stop() end
    end)
end

function M:OnEvent(event, _, _, spellID)
    if not job or job.test then return end
    if event == "UPDATE_TRADESKILL_CAST_STOPPED" then return CastStopped() end
    if spellID ~= job.recipeID then return end
    job.touched = GetTime()
    if event == "UNIT_SPELLCAST_START" then
        local now = job.touched
        if job.lastEnd then job.pause = now - job.lastEnd end
        local _, _, _, startMS, endMS = UnitCastingInfo("player")
        if type(startMS) == "number" and type(endMS) == "number" and not Secret(startMS) then
            job.castStart, job.castEnd = startMS / MS, endMS / MS
            job.cast = job.castEnd - job.castStart
        else
            job.castStart, job.castEnd = now, now + job.cast -- durée exacte indisponible : celle du sort
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        job.done = job.done + 1
        job.lastEnd, job.castStart, job.castEnd = GetTime(), nil, nil
        if job.done >= job.count then self:Finish() end
    elseif event == "UNIT_SPELLCAST_FAILED" and select(CASTING_SPELL, UnitCastingInfo("player")) == job.recipeID then
        return -- un clic de trop pendant l'incantation : la série continue
    else
        self:Stop()
    end
end

-- Position --------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.view then self:Place() end
end

M.mover = ns.NewMover("temps de fabrication", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if not self.view then self:Build() end
    if unlocked then
        self.mover:Open(WIDTH + 40, HEIGHT + 16, self.db.x, self.db.y)
        if not job then self:Draw(SAMPLE.count, SAMPLE.done, SAMPLE.part, SAMPLE.left, SAMPLE.name) end
    else
        self.mover:Close()
        if not job then self.view:Hide() end
    end
end

ns.AddFrame({
    key = "fabrication", alias = "craft", anchor = "haut du cadre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw fabrication test  : joue une série d'essai, sans rien fabriquer.
-- /ljw fabrication barre : cache ou non la barre d'incantation du jeu pendant une série.
-- /ljw fabrication       : l'état du minuteur, pour comprendre ce qui s'est passé à la dernière série.
function M:Command(arg)
    if arg == "test" then
        return self:Begin({ test = true, count = TEST.count, cast = TEST.cast, name = TEST.name, done = 0 })
    elseif arg == "barre" then
        self.db.hideCastBar = not self.db.hideCastBar
        if not self.db.hideCastBar then RestoreCastBars() end
        return ns.Print("fabrication : la barre d'incantation du jeu est "
            .. (self.db.hideCastBar and "cachée pendant une série." or "laissée visible."))
    end
    ns.Print("minuteur de fabrication (/ljw fabrication test | barre)")
    print("  écoute des fabrications : " .. (self.hooked and "en place" or "PAS en place"))
    print("  dernière fabrication lancée : " .. (self.lastCraft or "aucune vue depuis le chargement"))
    print("  série en cours : " .. (job and ("%d / %d"):format(job.done, job.count) or "aucune"))
    print(("  cadre : %s, x %d, y %d"):format(not self.view and "pas encore créé"
        or (self.view:IsShown() and "affiché" or "caché"), self.db.x, self.db.y))
    print("  barre d'incantation du jeu : " .. (self.db.hideCastBar and "cachée pendant une série" or "laissée visible"))
end

M.commands = {
    fabrication = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

-- Les crochets ne se retirent pas : coupé, le module les ignore simplement.
function M:OnEnable()
    if self.hooked then return end
    self.hooked = true
    hooksecurefunc(C_TradeSkillUI, "CraftRecipe", OnCraft)
    if C_TradeSkillUI.StopRecipeRepeat then
        hooksecurefunc(C_TradeSkillUI, "StopRecipeRepeat", function()
            if job and not job.test then M:Stop() end
        end)
    end
end

function M:OnDisable()
    self.unlocked = false
    self.mover:Close()
    self:Stop()
end
