-- Gather.lua : une barre d'incantation peinte, qui ne vient que pendant une récolte.
--
--      ❀ ══════════════════════════════════ ❀
--        ▓▓▓▓▓▓▓▓▓▓▓▓  Cueillette      0.8          le remplissage coule, des éclats montent du bord
--      ❀ ════════════════ ☾ ════════════════ ❀
--
-- Demande de LJ (2026-12-29) : « tu peux me faire un jet de castbar qui se déclenche quand je fais de la
-- cueillette ? », puis : « fais pareil pour le minage et le dépeçage ». Trois récoltes, chacune avec son
-- habillage : plantes (feuilles et fleurs), minerai (roche, pépites, cristaux), peaux (cuir, fourrure,
-- crocs). La barre d'incantation habituelle n'est pas touchée.
--
-- L'habillage est celui des barres de ressource (Modules/ResourceArt.lua) avec trois thèmes à lui
-- (Textures/resources/herb, ore, hide : images du générateur de Figma ajustées au gabarit commun des
-- barres) : même ouverture de 230 x 16, remplissage qui coule, lueur au bord, particules, éclat à la prise.
-- Les trois habillages sont posés sur la même barre ; seul celui de la récolte en cours est montré, et
-- chacun n'est construit qu'à sa première récolte.
--
-- Le suivi : UNIT_SPELLCAST_START du joueur, puis UnitCastingInfo pour le nom, le début et la fin (lus de la
-- même façon par Modules/CraftTimer.lua, vu marcher). La barre du jeu qui découvre le remplissage est bornée
-- du début à la fin de l'incantation et reçoit l'heure à chaque image : aucun calcul n'est fait sur ces
-- bornes, elles peuvent donc être masquées. Une récolte est reconnue au numéro du sort ou à son nom (celui
-- que le jeu donne aux sorts de la liste, sinon les noms français et anglais écrits ici).
--
-- Non constaté sur ce client au moment de l'écriture : rien de ce module n'a tourné en jeu ; les numéros
-- de sort sont ceux de Classic. /ljw cueillette etat dit ce qui a été lu de la dernière incantation.
local _, ns = ...

local Style, Art = ns.Style, ns.ResourceArt

local M = ns:NewModule("Gather", {
    x = 0, y = -230, -- du centre de l'écran au milieu du bord haut de l'ouverture
})

local WIDTH, HEIGHT = 230, 16
local HOLE = { 224, 126, 799, 166 } -- le gabarit commun des barres (BAR_HOLE de ResourceArt.lua)

-- Les récoltes. `theme` : mêmes champs que Art.themes (crest, rim, side mesurés par le script de découpe).
-- `spells` : les sorts de Classic, d'apprenti à maître ; `names` : si le client ne connaît pas ces numéros.
-- `flat` : la couleur de la barre sans habillage, si l'habillage échoue. `words` : pour /ljw cueillette test.
local KINDS = {
    { key = "herb", title = "Cueillette", words = { "", "plante", "cueillette" },
        spells = { 2366, 2368, 3570, 11993, 28695 }, names = { "Cueillette", "Herb Gathering" },
        flat = { 0.35, 0.8, 0.25 },
        theme = { dir = "herb", hole = HOLE, crest = 44, rim = 72, side = 79, width = WIDTH, fillAspect = 8,
            speed = 0.09, light = { 0.78, 1, 0.59 } } },
    { key = "ore", title = "Minage", words = { "minage", "minerai" },
        spells = { 2575, 2576, 3564, 10248, 29354 }, names = { "Minage", "Mining" },
        flat = { 0.9, 0.65, 0.2 },
        theme = { dir = "ore", hole = HOLE, crest = 45, rim = 73, side = 74, width = WIDTH, fillAspect = 8,
            speed = 0.08, light = { 1, 0.84, 0.47 } } },
    { key = "hide", title = "Dépeçage", words = { "depecage", "dépeçage", "peau" },
        spells = { 8613, 8617, 8618, 10768, 32678 }, names = { "Dépeçage", "Skinning" },
        flat = { 0.8, 0.5, 0.25 },
        theme = { dir = "hide", hole = HOLE, crest = 38, rim = 87, side = 89, width = WIDTH, fillAspect = 8,
            speed = 0.08, light = { 1, 0.84, 0.65 } } },
}
local MS = 1000
local HOLD, FADE = 0.25, 0.35        -- récolte prise : la barre reste pleine un instant, puis s'efface
local CHECK = 0.25                   -- relecture de l'incantation, si le jeu n'annonce pas sa fin
local TEST_TIME = 3
local EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Reconnaissance ----------------------------------------------------------------------------

local byId, byName = {}, nil

-- Les noms que le jeu donne aux récoltes, dans la langue du client : nom -> récolte.
local function Names()
    if byName then return byName end
    byName = {}
    local read = C_Spell and C_Spell.GetSpellName
    for _, kind in ipairs(KINDS) do
        for _, name in ipairs(kind.names) do byName[name] = kind end
        for _, id in ipairs(kind.spells) do
            byId[id] = kind
            local ok, name = pcall(read or error, id)
            if ok and type(name) == "string" and not Secret(name) and name ~= "" then byName[name] = kind end
        end
    end
    return byName
end

-- La récolte que désigne cette incantation, ou rien.
local function KindOf(name, spellID)
    local known = Names()
    if type(spellID) == "number" and not Secret(spellID) and byId[spellID] then return byId[spellID] end
    if type(name) == "string" and not Secret(name) then return known[name] end
    return nil
end

-- L'incantation en cours du joueur : nom, début et fin en millisecondes, numéro du sort ; rien sans incantation.
local function Casting()
    local ok, name, _, _, startMS, endMS, _, _, _, spellID = pcall(UnitCastingInfo, "player")
    if not ok or type(name) ~= "string" then return nil end
    return name, startMS, endMS, spellID
end

-- Barre ---------------------------------------------------------------------------------------

function M:Place(x, y)
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", x, y)
end

local function Frame(view, elapsed)
    local now = GetTime()
    if M.paint then M.paint:Animate(elapsed, now) end
    local cast = M.cast
    if not cast then
        if not M.unlocked then view:Hide() end
        return
    end
    if cast.endAt then
        local since = now - cast.endAt - (cast.won and HOLD or 0)
        if since >= FADE then
            M.cast = nil
            return view:Hide()
        end
        view:SetAlpha(since > 0 and 1 - since / FADE or 1)
        return
    end
    local ms = now * MS
    M.bar:SetValue(ms)
    if cast.test then
        if ms >= cast.endMS then return M:Finish(true) end
    else
        cast.checked = cast.checked + elapsed
        if cast.checked >= CHECK then
            cast.checked = 0
            if not Casting() then return M:Finish(false) end
        end
    end
    if not cast.secret then
        local tenths = math.max(0, math.floor((cast.endMS - ms) / 100 + 0.5))
        if tenths ~= cast.tenths then
            cast.tenths = tenths
            M.time:SetFormattedText("%.1f", tenths / 10)
        end
    end
end

function M:Build()
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(WIDTH, HEIGHT)
    view:SetFrameStrata("MEDIUM")
    view:Hide()
    self.view = view

    local bar = CreateFrame("StatusBar", nil, view)
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetAllPoints(view)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    self.bar = bar
    local track = bar:CreateTexture(nil, "BACKGROUND") -- le fond de la barre unie, sans habillage
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.6)
    self.track = track
    self.paints, self.failed = {}, {}

    -- Les textes, par-dessus les cadres peints (le plus haut est à six niveaux de la barre) : le nom au
    -- milieu, le temps restant à droite.
    local over = CreateFrame("Frame", nil, view)
    over:SetAllPoints(view)
    over:SetFrameLevel(bar:GetFrameLevel() + 8)
    local label = Style.Text(over, Style.BOLD, 11)
    label:SetPoint("CENTER", over, "CENTER", 0, 0)
    label:SetTextColor(1, 1, 1)
    local time = Style.Text(over, Style.BOLD, 10)
    time:SetPoint("RIGHT", over, "RIGHT", -6, 0)
    time:SetTextColor(1, 1, 1)
    self.label, self.time = label, time

    ns.OnUpdate(view, "Gather : image", Frame)
    self:Place(self.db.x, self.db.y)
end

-- Met la barre à l'habillage de cette récolte ; il est construit à sa première récolte. Sans habillage
-- (échec), la barre est unie, à la couleur de la récolte.
function M:Dress(kind)
    local key = kind.key
    if not self.paints[key] and not self.failed[key] then
        local paint, problem
        if Art then paint, problem = Art.New(self.view, kind.theme, self.bar) else problem = "ResourceArt absent" end
        self.paints[key] = paint
        if not paint then
            self.failed[key] = true
            self.lastError = "habillage peint (" .. kind.title .. ") : " .. tostring(problem)
        end
    end
    for other, paint in pairs(self.paints) do paint:SetShown(other == key) end
    local paint = self.paints[key]
    self.paint = paint
    self.track:SetShown(paint == nil)
    local flat = kind.flat
    self.bar:SetStatusBarColor(flat[1], flat[2], flat[3], paint and 0 or 1)
end

-- Une récolte commence (ou reprend après un coup reçu) : la barre va de `startMS` à `endMS`.
function M:Begin(kind, name, startMS, endMS, spellID, test)
    if type(startMS) ~= "number" or type(endMS) ~= "number" then return end
    local secret = Secret(startMS) or Secret(endMS)
    if not pcall(self.bar.SetMinMaxValues, self.bar, startMS, endMS) then return end
    self:Dress(kind)
    self.cast = { kind = kind, spellID = spellID, endMS = endMS, secret = secret, test = test, checked = 0 }
    self.bar:SetValue(GetTime() * MS)
    self.label:SetText(name)
    self.time:SetText("")
    self.view:SetAlpha(1)
    self.view:Show()
end

-- La récolte s'arrête. Réussie : la barre se remplit, un éclat, puis elle s'efface ; sinon elle s'efface.
function M:Finish(success)
    local cast = self.cast
    if not cast then return end
    if success and not cast.won then
        cast.won = true
        self.bar:SetMinMaxValues(0, 1)
        self.bar:SetValue(1)
        self.time:SetText("")
        if self.paint then self.paint:Flash() end
    end
    if not cast.endAt then cast.endAt = GetTime() end
end

function M:OnEvent(event, _, _, spellID)
    if self.unlocked then return end
    if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_DELAYED" then
        local name, startMS, endMS, id = Casting()
        local kind = type(name) == "string" and KindOf(name, id) or nil
        if event == "UNIT_SPELLCAST_START" then
            self.seen = { name = Secret(name) and "masqué" or name, id = Secret(id) and "masqué" or id,
                kind = kind and kind.title }
        end
        if kind then
            self:Begin(kind, name, startMS, endMS, id)
        elseif event == "UNIT_SPELLCAST_START" and self.cast and not self.cast.test then
            self:Finish(false) -- une autre incantation a pris la place
        end
        return
    end
    local cast = self.cast
    if not cast or cast.test then return end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Seulement le sort de la récolte : un sort instantané lancé pendant ne la termine pas.
        if Secret(spellID) or Secret(cast.spellID) or cast.spellID == nil or spellID == cast.spellID then
            self:Finish(true)
        end
    elseif not Casting() then
        self:Finish(false) -- arrêtée ou interrompue ; un clic de trop pendant l'incantation ne compte pas
    end
end

-- Position ----------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.view then self:Place(x, y) end
end

M.mover = ns.NewMover("barre de récolte", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    if not self.view then return end
    self.unlocked = unlocked
    self.cast = nil
    if unlocked then
        local kind = KINDS[1]
        self.mover:Open(WIDTH, HEIGHT, self.db.x, self.db.y)
        self:Dress(kind)
        self.bar:SetMinMaxValues(0, 1)
        self.bar:SetValue(0.6)
        self.label:SetText(kind.title)
        self.time:SetText("1.2")
        self.view:SetAlpha(1)
        self.view:Show()
    else
        self.mover:Close()
        self.view:Hide()
    end
end

ns.AddFrame({
    key = "cueillette", anchor = "haut de la barre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

local function KindNamed(word)
    for _, kind in ipairs(KINDS) do
        for _, known in ipairs(kind.words) do
            if known == word then return kind end
        end
    end
    return nil
end

-- /ljw cueillette                           : ce que le module a lu de la dernière incantation.
-- /ljw cueillette test [minage | depecage]  : une récolte d'essai de trois secondes (sans rien : une plante).
function M:Command(arg)
    local word = arg:match("^test%s*(.-)%s*$")
    if word then
        local kind = KindNamed(word)
        if not kind then return ns.Print("cueillette : /ljw cueillette test [minage | depecage]") end
        if not self.view or self.unlocked then return ns.Print("cueillette : verrouille d'abord les cadres (/ljw lock).") end
        local now = GetTime() * MS
        self:Begin(kind, kind.title, now, now + TEST_TIME * MS, nil, true)
        return ns.Print(("cueillette : essai de %d secondes (%s)."):format(TEST_TIME, kind.title))
    elseif arg ~= "" and arg ~= "etat" then
        return ns.Print("cueillette : /ljw cueillette [test [minage | depecage] | etat]")
    end
    local known = Names()
    ns.Print("cueillette : barre d'incantation pendant une récolte. /ljw cueillette test [minage | depecage]")
    for _, kind in ipairs(KINDS) do
        local list = {}
        for name, owner in pairs(known) do
            if owner == kind then list[#list + 1] = name end
        end
        table.sort(list)
        print(("  %s : noms reconnus %s ; habillage %s"):format(kind.title, table.concat(list, ", "),
            self.failed and self.failed[kind.key] and "en échec, barre unie" or "peint"))
    end
    local seen = self.seen
    print("  dernière incantation lue : " .. (seen and ("%s, sort n° %s, %s"):format(tostring(seen.name),
        tostring(seen.id), seen.kind and ("reconnue : " .. seen.kind) or "pas une récolte") or "aucune depuis le chargement"))
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    cueillette = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    if not self.view then self:Build() end
    for _, event in ipairs(EVENTS) do self:RegisterUnitEvent(event, "player") end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.unlocked = false
    self.cast = nil
    self.mover:Close()
    if self.view then self.view:Hide() end
end
