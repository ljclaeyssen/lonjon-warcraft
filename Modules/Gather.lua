-- Gather.lua : une barre d'incantation peinte, qui ne vient que pendant une récolte.
--
--      ❀ ══════════════════════════════════ ❀
--        ▓▓▓▓▓▓▓▓▓▓▓▓  Herboristerie   0.8          le remplissage coule, des éclats montent du bord
--      ❀ ════════════════ ☾ ════════════════ ❀
--
-- Demande de LJ (2026-12-29) : « tu peux me faire un jet de castbar qui se déclenche quand je fais de la
-- cueillette ? », puis : « fais pareil pour le minage et le dépeçage ». Trois récoltes, chacune avec son
-- habillage (Textures/resources/herb, ore, hide : images du générateur de Figma ajustées au gabarit commun
-- des barres) : plantes (feuilles et fleurs), minerai (roche, pépites, cristaux), peaux (cuir, fourrure,
-- crocs). La barre elle-même est celle de Modules/CastBar.lua.
--
-- Une récolte est reconnue au numéro du sort ou à son nom (celui que le jeu donne aux sorts de la liste,
-- sinon les noms écrits ici). Vu en jeu le 2026-12-29 (capture de LJ) : la barre vient sur une plante, et
-- le sort s'y appelle « Herboristerie ». Les numéros de sort sont ceux de Classic ; le minage et le
-- dépeçage n'ont pas été vus. /ljw cueillette etat dit ce qui a été lu de la dernière incantation.
--
-- Pendant une récolte la barre d'incantation du jeu est cachée (elle se posait sur la nôtre). Quand la
-- barre d'incantation par école (Modules/Cast.lua) est en service, la barre de récolte prend sa place à
-- l'écran et n'a pas de poignée à elle : les deux ne sont jamais montrées ensemble.
local _, ns = ...

local Bar = ns.CastBar
local Secret = Bar.Secret

local M = ns:NewModule("Gather", {
    x = 0, y = -230, -- du centre de l'écran au milieu du bord haut de l'ouverture
})

-- Les récoltes. `theme` : mêmes champs que Art.themes (crest, rim, side mesurés par le script de découpe).
-- `spells` : les sorts de Classic, d'apprenti à maître ; `names` : si le client ne connaît pas ces numéros.
-- `flat` : la couleur de la barre sans habillage, si l'habillage échoue. `words` : pour /ljw cueillette test.
local KINDS = {
    { key = "herb", title = "Herboristerie", words = { "", "plante", "cueillette", "herboristerie" },
        spells = { 2366, 2368, 3570, 11993, 28695 }, names = { "Herboristerie", "Cueillette", "Herb Gathering" },
        flat = { 0.35, 0.8, 0.25 },
        theme = { dir = "herb", hole = Bar.hole, crest = 44, rim = 72, side = 79, width = Bar.width, fillAspect = 8,
            speed = 0.09, light = { 0.78, 1, 0.59 } } },
    { key = "ore", title = "Minage", words = { "minage", "minerai" },
        spells = { 2575, 2576, 3564, 10248, 29354 }, names = { "Minage", "Mining" },
        flat = { 0.9, 0.65, 0.2 },
        theme = { dir = "ore", hole = Bar.hole, crest = 45, rim = 73, side = 74, width = Bar.width, fillAspect = 8,
            speed = 0.08, light = { 1, 0.84, 0.47 } } },
    { key = "hide", title = "Dépeçage", words = { "depecage", "dépeçage", "peau" },
        spells = { 8613, 8617, 8618, 10768, 32678 }, names = { "Dépeçage", "Skinning" },
        flat = { 0.8, 0.5, 0.25 },
        theme = { dir = "hide", hole = Bar.hole, crest = 38, rim = 87, side = 89, width = Bar.width, fillAspect = 8,
            speed = 0.08, light = { 1, 0.84, 0.65 } } },
}
local MS = 1000
local TEST_TIME = 3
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

-- Pour Modules/Cast.lua : cette incantation est-elle montrée par la barre de récolte ?
function M:Takes(name, spellID)
    return self.bar ~= nil and self.db.enabled and KindOf(name, spellID) ~= nil
end

-- Barre ---------------------------------------------------------------------------------------

-- La barre d'incantation par école, si elle est en service : la barre de récolte se met à sa place.
local function Host()
    local cast = ns.modules.cast
    return cast and cast.db and cast.db.enabled and cast.bar and cast or nil
end

function M:Position()
    local host = Host()
    if host then return host.db.x, host.db.y end
    return self.db.x, self.db.y
end

function M:Begin(kind, name, startMS, endMS, info)
    self.bar:Place(self:Position())
    if self.bar:Begin(kind, name, startMS, endMS, info) then Bar.HideStock("gather", true) end
end

function M:OnEvent(event, _, _, spellID)
    local bar = self.bar
    if bar.unlocked then return end
    if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_DELAYED" then
        local name, startMS, endMS, id, channel = Bar.Casting()
        local kind = type(name) == "string" and not channel and KindOf(name, id) or nil
        if event == "UNIT_SPELLCAST_START" then
            self.seen = { name = Secret(name) and "masqué" or name, id = Secret(id) and "masqué" or id,
                kind = kind and kind.title }
        end
        if kind then
            self:Begin(kind, name, startMS, endMS, { spellID = id })
        elseif event == "UNIT_SPELLCAST_START" and bar.cast and not bar.cast.test then
            bar:Finish(false) -- une autre incantation a pris la place
        end
        return
    end
    local cast = bar.cast
    if not cast or cast.test then return end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Seulement le sort de la récolte : un sort instantané lancé pendant ne la termine pas.
        if Secret(spellID) or Secret(cast.spellID) or cast.spellID == nil or spellID == cast.spellID then
            bar:Finish(true)
        end
    elseif not Bar.Casting() then
        bar:Stopped() -- arrêtée ou interrompue ; un clic de trop pendant l'incantation ne compte pas
    end
end

-- Position ----------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.bar then self.bar:Place(self:Position()) end
end

M.mover = ns.NewMover("barre de récolte", function(x, y) M:MoveTo(x, y) end)

-- Sa poignée ne vient que si elle a sa propre place (barre d'incantation par école hors service).
function M:SetUnlocked(unlocked)
    if not self.bar then return end
    if unlocked and not Host() then
        self.mover:Open(Bar.width, Bar.height, self.db.x, self.db.y)
        self.bar:Place(self.db.x, self.db.y)
        self.bar:Preview(KINDS[1])
    else
        self.mover:Close()
        self.bar:Clear()
    end
end

ns.AddFrame({
    key = "cueillette", anchor = "haut de la barre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y)
        M:MoveTo(x, y)
        if Host() then return "tant que la barre d'incantation est en service, la barre de récolte se met à sa place (/ljw pos incantation)" end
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
function M:Command(arg)
    local word = arg:match("^test%s*(.-)%s*$")
    if word then
        local kind = KindNamed(word)
        if not kind then return ns.Print("cueillette : /ljw cueillette test [minage | depecage]") end
        if not self.bar or self.bar.unlocked then return ns.Print("cueillette : verrouille d'abord les cadres (/ljw lock).") end
        local now = GetTime() * MS
        self:Begin(kind, kind.title, now, now + TEST_TIME * MS, { test = true })
        return ns.Print(("cueillette : essai de %d secondes (%s)."):format(TEST_TIME, kind.title))
    elseif arg ~= "" and arg ~= "etat" then
        return ns.Print("cueillette : /ljw cueillette [test [minage | depecage] | etat]")
    end
    local known = Names()
    local failed = self.bar and self.bar.failed or {}
    ns.Print("cueillette : barre d'incantation pendant une récolte. /ljw cueillette test [minage | depecage]")
    for _, kind in ipairs(KINDS) do
        local list = {}
        for name, owner in pairs(known) do
            if owner == kind then list[#list + 1] = name end
        end
        table.sort(list)
        print(("  %s : noms reconnus %s ; habillage %s"):format(kind.title, table.concat(list, ", "),
            failed[kind.key] and "en échec, barre unie" or "peint"))
    end
    local seen = self.seen
    print("  dernière incantation lue : " .. (seen and ("%s, sort n° %s, %s"):format(tostring(seen.name),
        tostring(seen.id), seen.kind and ("reconnue : " .. seen.kind) or "pas une récolte") or "aucune depuis le chargement"))
    print("  place : " .. (Host() and "celle de la barre d'incantation" or "la sienne (/ljw pos cueillette)"))
    if self.bar and self.bar.lastError then print("  dernière erreur : " .. self.bar.lastError) end
end

M.commands = {
    cueillette = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    if not self.bar then
        self.bar = Bar.New("Gather")
        self.bar.onHide = function() Bar.HideStock("gather", false) end
        self.bar:Place(self:Position())
    end
    for _, event in ipairs(EVENTS) do self:RegisterUnitEvent(event, "player") end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.mover:Close()
    if self.bar then self.bar:Clear() end
end
