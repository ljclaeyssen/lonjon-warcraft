-- Gather.lua : la fenêtre peinte d'une récolte, qui ne vient que pendant son incantation.
--
--    (icône)  Herboristerie              0.8     l'icône du sort dans l'anneau du métier
--    (     )  ━━━━━━━━━━━━━━──────────           la jauge de l'incantation
--
-- Demande de LJ (2026-12-29) : « tu peux me faire un jet de castbar qui se déclenche quand je fais de la
-- cueillette ? », puis : « fais pareil pour le minage et le dépeçage ». C'était d'abord trois barres
-- d'incantation peintes. Le 2026-12-30, avec la nouvelle direction artistique : « tu peux aussi supprimer
-- les 3 barres qu'on avait faites pour skin / herba / mining et faire dans ce schéma-là ». La récolte prend
-- donc la fenêtre des métiers (Modules/Plaque.lua) : l'herboristerie et le dépeçage ont leur plaque, le
-- minage reprend celle du minage des fabrications.
--
-- Une récolte est reconnue au numéro du sort ou à son nom (celui que le jeu donne aux sorts de la liste,
-- sinon les noms écrits ici). Vu en jeu le 2026-12-29 (capture de LJ), avec l'ancienne barre : elle vient
-- sur une plante, et le sort s'y appelle « Herboristerie ». Les numéros de sort sont ceux de Classic ; le
-- minage et le dépeçage n'ont pas été vus. /ljw cueillette etat dit ce qui a été lu de la dernière
-- incantation.
--
-- Pendant une récolte la barre d'incantation du jeu est cachée. Quand la barre d'incantation par école
-- (Modules/Cast.lua) est en service, la fenêtre de récolte se règle sur sa place et n'a pas de poignée à
-- elle : les deux ne sont jamais montrées ensemble. Si la fenêtre ne peut pas être créée, le module ne
-- prend aucune incantation, et la barre par école montre la récolte comme un sort ordinaire.
local _, ns = ...

local Bar = ns.CastBar -- pour lire l'incantation en cours et cacher la barre du jeu
local Plaque = ns.Plaque
local Secret = Bar.Secret

local M = ns:NewModule("Gather", {
    x = 0, y = -230, -- du centre de l'écran au milieu du bord haut du cadre
    zoom = 1.1,      -- taille de la fenêtre (1 = le gabarit tel quel)
})

-- Les récoltes. `line` : la ligne de compétence dont la plaque est prise (Data/CraftWindows.lua).
-- `spells` : les sorts de Classic, d'apprenti à maître ; `names` : si le client ne connaît pas ces numéros.
-- `words` : pour /ljw cueillette test.
local KINDS = {
    { key = "herb", title = "Herboristerie", line = 182, words = { "", "plante", "cueillette", "herboristerie" },
        spells = { 2366, 2368, 3570, 11993, 28695 }, names = { "Herboristerie", "Cueillette", "Herb Gathering" } },
    { key = "ore", title = "Minage", line = 186, words = { "minage", "minerai" },
        spells = { 2575, 2576, 3564, 10248, 29354 }, names = { "Minage", "Mining" } },
    { key = "hide", title = "Dépeçage", line = 393, words = { "depecage", "dépeçage", "peau" },
        spells = { 8613, 8617, 8618, 10768, 32678 }, names = { "Dépeçage", "Skinning" } },
}
local WIDTH, HEIGHT = 230, 16 -- le cadre d'ancrage, celui que la poignée déplace
local MS = 1000
local TEST_TIME = 3
local HOLD, FADE = 0.3, 0.3   -- la récolte faite : la fenêtre reste pleine un instant, puis s'efface
local OVERDUE = 1.5           -- une incantation dont la fin est passée depuis ce temps : on range
local EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }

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

-- Pour Modules/Cast.lua : cette incantation est-elle montrée par la fenêtre de récolte ?
function M:Takes(name, spellID)
    return self.plaque ~= nil and self.db.enabled and KindOf(name, spellID) ~= nil
end

-- Fenêtre -------------------------------------------------------------------------------------

-- La barre d'incantation par école, si elle est en service : la fenêtre de récolte se règle sur sa place.
local function Host()
    local cast = ns.modules.cast
    return cast and cast.db and cast.db.enabled and cast.bar and cast or nil
end

function M:Position()
    local host = Host()
    if host then return host.db.x, host.db.y end
    return self.db.x, self.db.y
end

function M:Place()
    local x, y = self:Position()
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", x, y)
end

function M:Build()
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(WIDTH, HEIGHT)
    view:Hide()
    self.view = view
    local ok, plaque = pcall(Plaque.New, view, self.db.zoom)
    if not ok then
        self.lastError = tostring(plaque)
        return
    end
    plaque:SetShown(true)
    plaque.texts.top:SetText("")
    self.plaque, self.gauge = plaque, plaque:Gauge()
    ns.OnUpdate(view, "Gather : image", function()
        if M.cast then M:Render() end
    end)
    self:Place()
end

-- L'icône d'un sort de récolte, si le jeu la donne.
local function IconOf(spellID)
    if type(spellID) ~= "number" or Secret(spellID) then return nil end
    local ok, icon = pcall(function() return C_Spell.GetSpellTexture(spellID) end)
    return ok and icon or nil
end

-- Met la fenêtre à cette récolte et à ce nom. Rend faux si la récolte n'a pas de plaque.
function M:Dress(kind, name, spellID)
    local def = Plaque.For(kind.line)
    if not def then return false end
    self.plaque:Dress(def, IconOf(spellID) or IconOf(kind.spells[1]))
    self.plaque:SetName(name or kind.title)
    return true
end

function M:Clear()
    self.cast = nil
    if self.view then self.view:Hide() end
    Bar.HideStock("gather", false)
end

function M:Begin(kind, name, startMS, endMS, info)
    if not (self.plaque and self:Dress(kind, name, info.spellID)) then return end
    -- Les bornes peuvent être masquées : elles sont confiées à la jauge, et le temps n'est alors pas écrit.
    self.gauge:SetMinMaxValues(startMS, endMS)
    self.cast = { startMS = startMS, endMS = endMS, secret = Secret(startMS) or Secret(endMS),
        spellID = info.spellID, test = info.test }
    self:Place()
    self.view:SetAlpha(1)
    self.view:Show()
    Bar.HideStock("gather", true)
    self:Render()
end

-- La récolte est faite : la jauge pleine, un instant, puis la fenêtre s'efface.
function M:Finish()
    local cast = self.cast
    if not cast or cast.doneAt then return end
    cast.doneAt = GetTime()
    self.gauge:SetMinMaxValues(0, 1)
    self.gauge:SetValue(1)
    self.plaque.texts.main:SetText("")
end

function M:Render()
    local cast, now = self.cast, GetTime()
    if cast.doneAt then
        local since = now - cast.doneAt
        if since >= HOLD + FADE then return self:Clear() end
        self.view:SetAlpha(since <= HOLD and 1 or 1 - (since - HOLD) / FADE)
        return
    end
    pcall(self.gauge.SetValue, self.gauge, now * MS)
    if cast.secret then
        self.plaque.texts.main:SetText("")
        return
    end
    local left = (cast.endMS - now * MS) / MS
    if left <= 0 and cast.test then return self:Finish() end
    if left < -OVERDUE then return self:Clear() end -- la fin n'est jamais venue
    self.plaque.texts.main:SetFormattedText("%.1f", math.max(0, left))
end

function M:OnEvent(event, _, _, spellID)
    if self.unlocked or not self.plaque then return end
    if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_DELAYED" then
        local name, startMS, endMS, id, channel = Bar.Casting()
        local kind = type(name) == "string" and not channel and KindOf(name, id) or nil
        if event == "UNIT_SPELLCAST_START" then
            self.seen = { name = Secret(name) and "masqué" or name, id = Secret(id) and "masqué" or id,
                kind = kind and kind.title }
        end
        if kind then
            self:Begin(kind, name, startMS, endMS, { spellID = id })
        elseif event == "UNIT_SPELLCAST_START" and self.cast and not self.cast.test then
            self:Clear() -- une autre incantation a pris la place
        end
        return
    end
    local cast = self.cast
    if not cast or cast.test or cast.doneAt then return end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Seulement le sort de la récolte : un sort instantané lancé pendant ne la termine pas.
        if Secret(spellID) or Secret(cast.spellID) or cast.spellID == nil or spellID == cast.spellID then
            self:Finish()
        end
    elseif not Bar.Casting() then
        self:Clear() -- arrêtée ou interrompue ; un clic de trop pendant l'incantation ne compte pas
    end
end

-- Position ----------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.view then self:Place() end
end

M.mover = ns.NewMover("fenêtre de récolte", function(x, y) M:MoveTo(x, y) end)

-- Sa poignée ne vient que si elle a sa propre place (barre d'incantation par école hors service).
function M:SetUnlocked(unlocked)
    if not self.plaque then return end
    self.unlocked = unlocked and not Host() and true or false
    if self.unlocked then
        self.cast = nil
        self.mover:Open(WIDTH, HEIGHT, self.db.x, self.db.y)
        self:Place()
        self:Dress(KINDS[1])
        self.gauge:SetMinMaxValues(0, 1)
        self.gauge:SetValue(0.6)
        self.plaque.texts.main:SetText("1.2")
        self.view:SetAlpha(1)
        self.view:Show()
    else
        self.mover:Close()
        if not self.cast then self.view:Hide() end
    end
end

ns.AddFrame({
    key = "cueillette", anchor = "haut du cadre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y)
        M:MoveTo(x, y)
        if Host() then return "tant que la barre d'incantation est en service, la fenêtre de récolte se règle sur sa place (/ljw pos incantation)" end
    end,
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
-- /ljw cueillette taille <60-160>           : taille de la fenêtre, en pour cent.
function M:Command(arg)
    local word = arg:match("^test%s*(.-)%s*$")
    if word then
        local kind = KindNamed(word)
        if not kind then return ns.Print("cueillette : /ljw cueillette test [minage | depecage]") end
        if not self.plaque then return ns.Print("cueillette : la fenêtre n'a pas pu être créée (" .. tostring(self.lastError) .. ").") end
        if self.unlocked then return ns.Print("cueillette : verrouille d'abord les cadres (/ljw lock).") end
        local now = GetTime() * MS
        self:Begin(kind, kind.title, now, now + TEST_TIME * MS, { test = true })
        return ns.Print(("cueillette : essai de %d secondes (%s)."):format(TEST_TIME, kind.title))
    elseif arg:match("^taille") then
        local size = tonumber(arg:match("^taille%s*(%d+)$"))
        if size then
            self.db.zoom = math.max(60, math.min(160, size)) / 100
            if self.plaque then self.plaque:SetScale(self.db.zoom) end
        end
        return ns.Print(("cueillette : fenêtre à %d %%. /ljw cueillette taille <60-160>"):format(
            math.floor((self.db.zoom or 1.1) * 100 + 0.5)))
    elseif arg ~= "" and arg ~= "etat" then
        return ns.Print("cueillette : /ljw cueillette [test [minage | depecage] | taille <60-160> | etat]")
    end
    local known = Names()
    ns.Print("cueillette : fenêtre peinte pendant une récolte. /ljw cueillette test [minage | depecage] | taille <60-160>")
    for _, kind in ipairs(KINDS) do
        local list = {}
        for name, owner in pairs(known) do
            if owner == kind then list[#list + 1] = name end
        end
        table.sort(list)
        print(("  %s : noms reconnus %s ; plaque %s"):format(kind.title, table.concat(list, ", "),
            Plaque.For(kind.line) and "présente" or "ABSENTE"))
    end
    local seen = self.seen
    print("  dernière incantation lue : " .. (seen and ("%s, sort n° %s, %s"):format(tostring(seen.name),
        tostring(seen.id), seen.kind and ("reconnue : " .. seen.kind) or "pas une récolte") or "aucune depuis le chargement"))
    print("  place : " .. (Host() and "celle de la barre d'incantation" or "la sienne (/ljw pos cueillette)"))
    if not self.plaque then print("  fenêtre : pas créée ; la barre d'incantation par école montre les récoltes") end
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
    self.mover:Close()
    self:Clear()
end
