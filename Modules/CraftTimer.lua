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
--
-- Seconde source, à nous (2026-11-29) : LJ a vu le minuteur partir avec « Tout créer » mais pas avec
-- « Créer » et une quantité saisie. Faute de pouvoir lire le code du jeu, la cause n'est pas établie. Au clic
-- sur « Créer », si le jeu ne nous a pas donné de série, la quantité est lue dans la case d'à côté, et la série
-- démarre à la première incantation de fabrication qui suit.
--
-- Fenêtre peinte (2026-12-30). LJ change la direction artistique de l'addon : « on abandonne notre DA et on
-- repart sur un truc un poil plus WoW quand même, mais on modernise », et commence par ce minuteur : « tu
-- pourrais nous générer une fenêtre et un affichage pour les crafts ? On ferait un contour par métier ? ».
-- Entre deux maquettes il a choisi « médaillon et plaque », comme son cadre de joueur, puis « tu peux le
-- faire pour tous les métiers sur ce schéma » :
--
--    (icône)  Rouleau de tisse-mage     0:15     l'icône de l'objet dans l'anneau du métier
--    (     )  ━━ ━━ ━─ ── ──  3 / 8              un segment par fabrication, puis le compte
--
-- La fenêtre elle-même est celle de Modules/Plaque.lua, que la récolte partage. Le métier d'une recette
-- vient de notre table des recettes, à défaut du métier ouvert. Sans plaque pour le métier, ou si elle
-- échoue, la face d'avant revient.
local _, ns = ...

local Style = ns.Style
local Plaque = ns.Plaque

local M = ns:NewModule("CraftTimer", {
    x = 0, y = -180,    -- du centre de l'écran au milieu du bord haut du cadre
    hideCastBar = true, -- cache la barre d'incantation du jeu pendant une série
    painted = true,     -- la fenêtre peinte du métier, quand il en a une ; sinon la face d'avant
    zoom = 1.1,         -- taille de la fenêtre peinte (1 = le gabarit tel quel)
})

local WIDTH, BAR_HEIGHT = 230, 3
local SIZES = { top = 13, main = 32, label = 11, rule = WIDTH }
local HEIGHT = Style.FaceHeight(SIZES)
local MIN_BATCH = 2
local GUESS_CAST, FIRST_PAUSE = 3, 0.3      -- durées supposées avant la première mesure
local STALE, STOP_GRACE, END_HOLD = 5, 1, 1
local ASK_GRACE = 2                         -- du clic sur « Créer » au début de la première incantation, au plus
local MS = 1000
local CASTING_SPELL = 9                     -- rang du numéro de sort dans les retours de UnitCastingInfo
local EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }
local SAMPLE = { count = 8, done = 2, part = 0.5, left = 17, name = "Rouleau de tisse-mage", line = 197 }
local TEST = { count = 6, cast = 1.5, name = "Fabrication d'essai", line = 197 }
local SEGMENTS_MAX = 20 -- au-delà, la plaque montre une seule barre continue : les segments seraient trop fins
-- Les mots de /ljw fabrication test <métier>.
local TRADES = { alchimie = 171, forge = 164, cuisine = 185, enchantement = 333, ingenierie = 202,
    secourisme = 129, cuir = 165, minage = 186, couture = 197 }

local job -- la série en cours : { recipeID, name, count, done, cast, pause, castStart, castEnd, lastEnd, start }
local asked -- quantité lue au clic sur « Créer », en attente de la première incantation : { count, at }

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
    -- La face d'avant, sur son propre cadre : elle se cache quand la fenêtre peinte prend sa place.
    local flat = CreateFrame("Frame", nil, view)
    flat:SetAllPoints(view)
    local face = Style.Face(flat, flat, SIZES)
    Style.Paint(face, Style.GOOD)
    face.rule:Hide() -- les segments prennent la place du trait
    local bar = CreateFrame("Frame", nil, flat)
    bar:SetSize(WIDTH, BAR_HEIGHT)
    bar:SetPoint("CENTER", face.rule, "CENTER", 0, 0)
    ns.OnUpdate(view, "CraftTimer : image", function()
        if job then M:Render() end
    end)
    self.view, self.flat, self.face = view, flat, face
    self.flatStrip = Plaque.NewStrip(bar, WIDTH, BAR_HEIGHT, Style.GOOD)
    self.strip, self.texts = self.flatStrip, face
    self:Place()
end

-- Choisit l'affichage : la fenêtre peinte du métier `line` quand il en a une, sinon la face d'avant.
function M:Dress(line)
    local def = self.db.painted and not self.plaqueFailed and Plaque.For(line) or nil
    if def then
        local ok, problem = pcall(function()
            if not self.plaque then self.plaque = Plaque.New(self.view, self.db.zoom) end
            self.plaque:Dress(def, job and job.icon)
        end)
        if not ok then
            self.plaqueFailed, self.lastError, def = true, tostring(problem), nil
        end
    end
    local painted = def ~= nil
    self.painted = painted
    self.flat:SetShown(not painted)
    if self.plaque then self.plaque:SetShown(painted) end
    self.strip = painted and self.plaque.strip or self.flatStrip
    self.texts = painted and self.plaque.texts or self.face
    self.shownTop, self.shownMain, self.shownName = nil, nil, nil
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

-- `done` fabrications finies sur `count`, la suivante faite à `part` (0 à 1), `left` secondes restantes.
function M:Draw(count, done, part, left, name)
    local strip, texts = self.strip, self.texts
    -- Sur la plaque, une longue série tient en une seule barre continue.
    local whole = self.painted and count > SEGMENTS_MAX
    Plaque.Layout(strip, whole and 1 or count)
    local top, main = math.min(count, done + 1) .. " / " .. count, Clock(left)
    if top ~= self.shownTop then
        self.shownTop = top
        texts.top:SetText(top)
    end
    if main ~= self.shownMain then
        self.shownMain = main
        texts.main:SetText(main)
    end
    if name ~= self.shownName then
        self.shownName = name
        if self.painted then
            self.plaque:SetName(name)
        else
            texts.label:SetText(Style.Spaced((name or ""):lower()))
        end
    end
    if whole then
        local share = math.min(1, (done + part) / count)
        strip.fills[1]:SetShown(share > 0)
        if share > 0 then strip.fills[1]:SetWidth(strip.segment * share) end
    else
        for index = 1, count do
            local share = index <= done and 1 or (index == done + 1 and part or 0)
            local fill = strip.fills[index]
            fill:SetShown(share > 0)
            if share > 0 then fill:SetWidth(strip.segment * share) end
        end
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
    job, asked = nil, nil
    RestoreCastBars()
    self:UnregisterAllEvents()
    if self.watch then
        self.watch:Cancel()
        self.watch = nil
    end
    if not self.view then return end
    if self.unlocked then
        self:Dress(SAMPLE.line)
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
    self:Dress(job.line)
    if not job.test then
        for _, event in ipairs(EVENTS) do self:RegisterUnitEvent(event, "player") end
        self:RegisterEvent("UPDATE_TRADESKILL_CAST_STOPPED")
        -- Filet de sécurité : si plus rien n'arrive bien après la durée d'une fabrication, on range.
        self.watch = ns.Ticker("CraftTimer : battement 1", 1, function()
            if job and not job.test and GetTime() > job.touched + job.cast + job.pause + STALE then M:Stop() end
        end)
    end
    self:Render()
end

-- Le métier d'une recette (sa ligne de compétence) : d'après notre table des recettes, sinon le métier ouvert.
local lineBySpell

local function LineOf(recipeID)
    if not lineBySpell then
        lineBySpell = {}
        for line, entry in pairs(ns.RecipeData or {}) do
            for _, recipe in ipairs(entry.recipes or {}) do
                if recipe.spell then lineBySpell[recipe.spell] = line end
            end
        end
    end
    if lineBySpell[recipeID] then return lineBySpell[recipeID] end
    local windows = ns.CraftWindows or {}
    local ok, info = pcall(function() return C_TradeSkillUI.GetBaseProfessionInfo() end)
    if ok and type(info) == "table" then
        if windows[info.professionID] then return info.professionID end
        if windows[info.parentProfessionID] then return info.parentProfessionID end
    end
    return nil
end

-- L'icône d'une recette : celle que le jeu lui donne, sinon celle de son sort.
local function IconOf(recipeID, recipe)
    if type(recipe) == "table" and recipe.icon and not Secret(recipe.icon) then return recipe.icon end
    local ok, icon = pcall(function() return C_Spell.GetSpellTexture(recipeID) end)
    return ok and icon or nil
end

-- Une série de `count` fabrications de `recipeID` démarre. `source` dit qui l'annonce : le jeu, ou le clic
-- sur « Créer » ; dans ce second cas le sort doit être une recette, pour ne pas prendre une autre incantation.
local function Launch(recipeID, count, source)
    if not (M.db and M.db.enabled) or type(recipeID) ~= "number" then return end
    local wanted = tonumber(count) or 1
    count = wanted
    local recipe = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
    if type(recipe) ~= "table" and source ~= "jeu" then
        M.lastCraft = ("sort %d incanté après %s, mais le jeu ne le connaît pas comme recette"):format(recipeID, source)
        return
    end
    if type(recipe) == "table" and type(recipe.numAvailable) == "number" and recipe.numAvailable > 0 then
        count = math.min(count, recipe.numAvailable) -- pas plus que ce que les composants permettent
    end
    -- Gardé pour /ljw fabrication : de quoi comprendre pourquoi une série ne s'est pas affichée.
    M.lastCraft = ("recette %d, %s demandée(s), %d retenue(s), annoncée par %s%s"):format(recipeID, tostring(wanted),
        count, source, count < MIN_BATCH and ", pas de minuteur en dessous de deux" or "")
    if count < MIN_BATCH then return end
    local spell = C_Spell.GetSpellInfo(recipeID)
    local cast = type(spell) == "table" and (spell.castTime or 0) / MS or 0
    M:Begin({ recipeID = recipeID, count = count, done = 0, pause = FIRST_PAUSE,
        line = LineOf(recipeID), icon = IconOf(recipeID, recipe),
        name = (type(recipe) == "table" and recipe.name) or (type(spell) == "table" and spell.name) or "",
        cast = cast > 0 and cast or GUESS_CAST })
end

-- Le jeu vient de lancer `count` fabrications de `recipeID`. (Il passe d'autres arguments ensuite.)
local function OnCraft(recipeID, count)
    Launch(recipeID, count, "jeu")
end

-- La quantité saisie dans la case à côté du bouton « Créer ».
local function Quantity(box)
    if not box then return nil end
    local ok, value = pcall(function() return box.GetValue and box:GetValue() or box:GetNumber() end)
    return ok and tonumber(value) or nil
end

-- Clic sur « Créer », après le jeu. S'il nous a donné la série à l'instant, rien à faire ; sinon la quantité
-- de la case est gardée un instant, pour la première incantation de fabrication qui suit.
local function OnCreateClick(page)
    if not (M.db and M.db.enabled) then return end
    local now = GetTime()
    local count = Quantity(page.CreateMultipleInputBox)
    local given = job and not job.test and job.start == now
    M.lastClick = ("%s dans la case, série %s"):format(tostring(count),
        given and "déjà annoncée par le jeu" or "pas annoncée par le jeu")
    if given or (job and not job.test) or not count or count < MIN_BATCH then return end
    local mine = { count = count, at = now }
    asked = mine
    M:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
    C_Timer.After(ASK_GRACE, function()
        if asked ~= mine then return end
        asked = nil
        if not job then M:UnregisterAllEvents() end
    end)
end

-- Le bouton « Créer » : la fenêtre de métier se charge à la demande, on s'y accroche quand elle s'ouvre.
local loader = CreateFrame("Frame")
loader:SetScript("OnEvent", function(self)
    local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
    local button = page and page.CreateButton
    if not button then return end
    self:UnregisterAllEvents()
    button:HookScript("OnClick", function() OnCreateClick(page) end)
    M.clickHooked = true
end)

-- L'incantation s'est arrêtée sans réussir : si la suivante ne démarre pas très vite, la série est finie.
local function CastStopped()
    local stopped = job
    C_Timer.After(STOP_GRACE, function()
        if job ~= stopped or job.ending then return end
        if select(CASTING_SPELL, UnitCastingInfo("player")) ~= job.recipeID then M:Stop() end
    end)
end

function M:OnEvent(event, _, _, spellID)
    -- Première incantation après un clic sur « Créer » que le jeu ne nous a pas annoncé : la série démarre ici.
    if asked and not job and event == "UNIT_SPELLCAST_START" then
        local want = asked
        asked = nil
        if GetTime() <= want.at + ASK_GRACE then Launch(spellID, want.count, "le clic sur Créer") end
        if not job then return self:UnregisterAllEvents() end
    end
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
        if not job then
            self:Dress(SAMPLE.line)
            self:Draw(SAMPLE.count, SAMPLE.done, SAMPLE.part, SAMPLE.left, SAMPLE.name)
        end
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

-- /ljw fabrication test [métier] : joue une série d'essai, sans rien fabriquer (couture par défaut ;
--                                  alchimie, forge, cuisine, enchantement, ingenierie, secourisme, cuir, minage).
-- /ljw fabrication barre  : cache ou non la barre d'incantation du jeu pendant une série.
-- /ljw fabrication peinte : la fenêtre peinte du métier, ou la face d'avant.
-- /ljw fabrication taille <60-160> : taille de la fenêtre peinte, en pour cent.
-- /ljw fabrication        : l'état du minuteur, pour comprendre ce qui s'est passé à la dernière série.
function M:Command(arg)
    local trade = arg:match("^test%s*(%a*)$")
    if trade then
        return self:Begin({ test = true, count = TEST.count, cast = TEST.cast, name = TEST.name, done = 0,
            line = TRADES[trade] or TEST.line })
    elseif arg == "peinte" then
        self.db.painted = not self.db.painted
        self.plaqueFailed = nil
        if self.view and (job or self.unlocked) then self:Dress(job and job.line or SAMPLE.line) end
        return ns.Print("fabrication : " .. (self.db.painted and "fenêtre peinte au métier." or "face d'avant, sans fenêtre."))
    elseif arg:match("^taille") then
        local size = tonumber(arg:match("^taille%s*(%d+)$"))
        if size then
            self.db.zoom = math.max(60, math.min(160, size)) / 100
            if self.plaque then self.plaque:SetScale(self.db.zoom) end
        end
        return ns.Print(("fabrication : fenêtre peinte à %d %%. /ljw fabrication taille <60-160>"):format(
            math.floor((self.db.zoom or 1.1) * 100 + 0.5)))
    elseif arg == "barre" then
        self.db.hideCastBar = not self.db.hideCastBar
        if not self.db.hideCastBar then RestoreCastBars() end
        return ns.Print("fabrication : la barre d'incantation du jeu est "
            .. (self.db.hideCastBar and "cachée pendant une série." or "laissée visible."))
    end
    ns.Print("minuteur de fabrication (/ljw fabrication test [métier] | barre | peinte | taille <60-160>)")
    print("  affichage : " .. (not self.db.painted and "face d'avant (choisie)"
        or (self.plaqueFailed and "face d'avant, la fenêtre peinte a échoué : " .. tostring(self.lastError)
        or (self.painted and "fenêtre peinte, métier « " .. tostring(self.plaque.def and self.plaque.def.dir) .. " »"
        or "fenêtre peinte quand le métier en a une"))))
    print("  écoute des fabrications : " .. (self.hooked and "en place" or "PAS en place"))
    print("  dernière fabrication lancée : " .. (self.lastCraft or "aucune vue depuis le chargement"))
    print("  bouton Créer : " .. (self.clickHooked and "écouté" or "pas encore écouté (ouvre un métier)")
        .. " ; dernier clic : " .. (self.lastClick or "aucun vu depuis le chargement"))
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
    if not self.clickHooked then
        loader:RegisterEvent("TRADE_SKILL_SHOW")
        loader:GetScript("OnEvent")(loader) -- la fenêtre est peut-être déjà là
    end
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
