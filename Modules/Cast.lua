-- Cast.lua : la barre d'incantation du joueur, habillée selon l'école de magie du sort.
--
--      ◆ ▓▓▓▓▓▓▓▓▓▓▓▓▓▓  Boule de feu      1.4 ░░░░░░░ ◆      sept habillages : arcanes, feu, givre,
--                                                              nature, ombre, sacré, et un neutre
--
-- Demande de LJ (2026-12-29) : « tu peux me faire une castbar par école de magie ? Sans ornement en haut
-- ni en bas non plus ». Les habillages (Textures/resources/arcane, fire, frost, nature, shadow, holy,
-- plain : images du générateur de Figma ajustées au gabarit commun des barres) n'ont donc que deux rails
-- droits et un petit embout à chaque bout : 26 à 31 de haut à l'écran, pour s'empiler contre les autres
-- barres. La barre elle-même est celle de Modules/CastBar.lua.
--
-- L'école. Vu en jeu le 2026-12-29 (LJ : « j'ai toujours le fallback ») : sur ce client le jeu ne donne pas
-- l'école d'un sort. Dans l'ordre :
--   1. notre table, numéro de sort -> école (Data/SpellSchools.lua, ns.SpellSchoolLists), relevée sur les
--      listes de sorts de Wowhead pour WoW Forever, une page par classe (demande de LJ : « parcours tous
--      les sorts de chaque classe sur Wowhead pour récupérer les écoles »). Un sort absent de la table mais
--      du même nom qu'un sort qui y est (un autre rang) prend son école. OpulentCastingBars fait de même
--      avec sa propre table écrite à la main ; rien de lui n'est repris ici, ni table, ni code, ni images ;
--   2. ce que le jeu en dit : C_Spell.GetSpellSchools (liste de 1 physique, 2 sacré, 4 feu, 8 nature,
--      16 givre, 32 ombre, 64 arcanes), sinon le masque d'écoles de C_Spell.GetSpellInfo. Un sort à
--      plusieurs écoles prend la première dans l'ordre arcanes, ombre, givre, nature, feu, sacré ;
--   3. l'habillage neutre.
--
-- Les récoltes restent à Modules/Gather.lua, qui se met à la place de cette barre. La barre d'incantation
-- du jeu est cachée tant que ce module est en service (réglage `hideStock`, /ljw incantation jeu).
--
-- Non constaté sur ce client au moment de l'écriture : rien de ce module n'a tourné en jeu.
-- /ljw incantation etat dit ce qui a été lu de la dernière incantation.
local _, ns = ...

local Bar = ns.CastBar
local Secret = Bar.Secret

local M = ns:NewModule("Cast", {
    x = 0, y = -230,  -- du centre de l'écran au milieu du bord haut de l'ouverture
    hideStock = true, -- cacher la barre d'incantation du jeu
})

-- `aspect` : largeur sur hauteur de l'image du remplissage (8 sans autre indication).
local function Theme(dir, crest, rim, side, speed, light, aspect)
    return { dir = dir, hole = Bar.hole, crest = crest, rim = rim, side = side, width = Bar.width,
        fillAspect = aspect or 8, speed = speed, light = light }
end

-- Les écoles, dans l'ordre où un sort à plusieurs écoles les prend. `bit` : la valeur de l'école pour le jeu.
-- `flat` : la couleur de la barre sans habillage, si l'habillage échoue. `words` : pour /ljw incantation test.
local SCHOOLS = {
    { key = "arcane", bit = 64, title = "Arcanes", words = { "arcanes", "arcane" }, flat = { 0.8, 0.4, 1 },
        theme = Theme("arcane", 21, 21, 77, 0.08, { 0.92, 0.6, 1 }) },
    { key = "shadow", bit = 32, title = "Ombre", words = { "ombre" }, flat = { 0.5, 0.3, 0.9 },
        -- Les flammes des deux bouts ne sont plus peintes dans le cadre (LJ, 2026-12-31 : « une flamme un peu
        -- similaire mais totalement animée ») : le cadre s'arrête à ses embouts (32 de débord au lieu de 95) et
        -- Modules/CastBar.lua joue la flamme calculée par tasks/barres/outils/flamme_ombre.py, qui donne ces
        -- nombres. Elle sort de 114 pixels de toile à gauche de l'ouverture, un peu plus que la peinte (95).
        theme = Theme("shadow", 18, 17, 32, 0.07, { 0.78, 0.6, 1 }),
        flames = { sheet = ns.ResourceArt.dir .. "shadow\\flame.tga", columns = 8, rows = 8, fps = 36, shift = 26,
            cell = 128, base = { 112, 64 }, foot = 205, halo = { 0.47, 0.16, 1 }, long = { 0.9, 1.15 }, tall = { 0.9, 1 }, grow = 0.25, motes = 4, burst = 44 } },
    { key = "frost", bit = 16, title = "Givre", words = { "givre" }, flat = { 0.4, 0.75, 1 },
        theme = Theme("frost", 19, 19, 39, 0.07, { 0.75, 0.92, 1 }) },
    { key = "nature", bit = 8, title = "Nature", words = { "nature" }, flat = { 0.3, 0.85, 0.4 },
        theme = Theme("nature", 32, 19, 88, 0.09, { 0.67, 1, 0.67 }) },
    { key = "fire", bit = 4, title = "Feu", words = { "feu" }, flat = { 1, 0.5, 0.15 },
        theme = Theme("fire", 20, 19, 89, 0.1, { 1, 0.75, 0.43 }) },
    { key = "holy", bit = 2, title = "Sacré", words = { "sacre", "sacré" }, flat = { 1, 0.85, 0.4 },
        theme = Theme("holy", 14, 15, 41, 0.07, { 1, 0.94, 0.7 }),
        -- Un soleil rayonnant à chaque bout, animé par Modules/CastBar.lua.
        radiance = { medal = ns.ResourceArt.dir .. "holy\\medal.tga", size = 30, offset = 9, power = 1.6, bloom = 0.3 } },
    { key = "plain", title = "Neutre", words = { "neutre", "physique" }, flat = { 0.7, 0.78, 0.9 },
        -- Refaite le 2026-12-31 (LJ : « elle est laide ») : acier bleui et filets d'or. Remplissage aux
        -- couleurs des six écoles, l'une fondue dans l'autre (tasks/barres/outils/arc_en_ciel.py) : une bande
        -- deux fois plus longue que les autres, d'où l'aspect de 16 et la vitesse réduite d'autant.
        theme = Theme("plain", 15, 14, 43, 0.04, { 0.86, 0.92, 1 }, 16) },
}
local PLAIN = SCHOOLS[#SCHOOLS]
local MS = 1000
local TEST_TIME = 2.5
local EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP" }
local OPENING = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_DELAYED = true,
    UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_CHANNEL_UPDATE = true }

-- École ---------------------------------------------------------------------------------------

local known = {} -- numéro de sort -> école, une fois lue

-- Les écoles que le jeu donne au sort : une liste de valeurs, ou un masque ; rien si le jeu ne le dit pas.
local function ReadSchools(spellID)
    local list = C_Spell and C_Spell.GetSpellSchools
    if list then
        local ok, values = pcall(list, spellID)
        if ok and type(values) == "table" and not Secret(values) then return values, nil end
    end
    local info = C_Spell and C_Spell.GetSpellInfo
    if info then
        local ok, data = pcall(info, spellID)
        if ok and type(data) == "table" and not Secret(data) then
            local mask = data.schoolMask
            if type(mask) ~= "number" then mask = data.spellSchool end
            if type(mask) == "number" and not Secret(mask) then return nil, mask end
        end
    end
    return nil, nil
end

local function Has(values, mask, bit)
    if values then
        for _, value in ipairs(values) do
            if not Secret(value) and value == bit then return true end
        end
        return false
    end
    return mask ~= nil and mask % (bit * 2) >= bit
end

-- La table : numéro de sort -> école, et nom de sort -> école pour les rangs qu'elle n'a pas.
-- Les noms ne sont demandés au jeu qu'au premier sort absent de la table (un millier d'appels, une fois).
local listed, named, listedCount

local function LoadListed()
    if listed then return listedCount end
    listed, listedCount = {}, 0
    local lists = ns.SpellSchoolLists or {}
    for _, school in ipairs(SCHOOLS) do
        for _, id in ipairs(lists[school.key] or {}) do
            if not listed[id] then listedCount = listedCount + 1 end
            listed[id] = school
        end
    end
    return listedCount
end

local function Listed(spellID)
    LoadListed()
    if listed[spellID] then return listed[spellID], "table" end
    if listedCount == 0 then return nil end
    local read = C_Spell and C_Spell.GetSpellName
    if not read then return nil end
    if not named then
        named = {}
        for id, school in pairs(listed) do
            local ok, name = pcall(read, id)
            if ok and type(name) == "string" and not Secret(name) and name ~= "" and not named[name] then
                named[name] = school
            end
        end
    end
    local ok, name = pcall(read, spellID)
    if ok and type(name) == "string" and not Secret(name) and named[name] then
        return named[name], "table, par le nom"
    end
    return nil
end

-- L'école qui habille ce sort, et d'où elle vient (pour /ljw incantation etat).
local function SchoolOf(spellID)
    if type(spellID) ~= "number" or Secret(spellID) then return PLAIN, "numéro de sort illisible" end
    if known[spellID] then return known[spellID].school, known[spellID].read end
    local fromTable, how = Listed(spellID)
    if fromTable then
        known[spellID] = { school = fromTable, read = how }
        return fromTable, how
    end
    local values, mask = ReadSchools(spellID)
    local read
    if values then
        local parts = {}
        for _, value in ipairs(values) do parts[#parts + 1] = Secret(value) and "masqué" or tostring(value) end
        read = "écoles " .. (parts[1] and table.concat(parts, ", ") or "aucune")
    elseif mask then
        read = "masque " .. mask
    else
        return PLAIN, "le jeu ne donne pas l'école" -- pas retenu : il la donnera peut-être plus tard
    end
    local school = PLAIN
    for _, candidate in ipairs(SCHOOLS) do
        if candidate.bit and Has(values, mask, candidate.bit) then
            school = candidate
            break
        end
    end
    known[spellID] = { school = school, read = read }
    return school, read
end

-- Barre ---------------------------------------------------------------------------------------

function M:OnEvent(event, _, _, spellID)
    local bar = self.bar
    if bar.unlocked then return end
    if OPENING[event] then
        local name, startMS, endMS, id, channel = Bar.Casting()
        if type(name) ~= "string" then return end
        local gather = ns.modules.gather
        if gather and gather:Takes(name, id) then
            if bar.cast and not bar.cast.test then bar:Finish(false) end
            return -- une récolte : la fenêtre de récolte la montre, à la même place
        end
        local school, read = SchoolOf(id)
        self.seen = { name = Secret(name) and "masqué" or name, id = Secret(id) and "masqué" or id,
            read = read, school = school.title, channel = channel }
        bar:Begin(school, name, startMS, endMS, { spellID = id, channel = channel })
        return
    end
    local cast = bar.cast
    if not cast or cast.test then return end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Une canalisation « réussit » dès son départ ; un sort instantané lancé pendant ne termine rien.
        if cast.channel then return end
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
    if self.bar then self.bar:Place(x, y) end
end

M.mover = ns.NewMover("barre d'incantation", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    if not self.bar then return end
    if unlocked then
        self.mover:Open(Bar.width, Bar.height, self.db.x, self.db.y)
        self.bar:Preview(SCHOOLS[1])
    else
        self.mover:Close()
        self.bar:Clear()
    end
end

ns.AddFrame({
    key = "incantation", anchor = "haut de la barre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

local function SchoolNamed(word)
    for index, school in ipairs(SCHOOLS) do
        for _, candidate in ipairs(school.words) do
            if candidate == word then return school, index end
        end
    end
    return nil
end

-- /ljw incantation               : ce que le module a lu de la dernière incantation.
-- /ljw incantation test [école]  : une incantation d'essai ; sans école, la suivante à chaque fois.
-- /ljw incantation jeu           : cache ou remontre la barre d'incantation du jeu.
function M:Command(arg)
    local word = arg:match("^test%s*(.-)%s*$")
    if word then
        if not self.bar or self.bar.unlocked then return ns.Print("incantation : verrouille d'abord les cadres (/ljw lock).") end
        local school, index
        if word == "" then
            index = (self.testIndex or 0) % #SCHOOLS + 1
            school = SCHOOLS[index]
        else
            school, index = SchoolNamed(word)
            if not school then
                return ns.Print("incantation : /ljw incantation test [arcanes | ombre | givre | nature | feu | sacre | neutre]")
            end
        end
        self.testIndex = index
        local now = GetTime() * MS
        self.bar:Begin(school, school.title, now, now + TEST_TIME * MS, { test = true })
        return ns.Print("incantation : essai, école " .. school.title .. ".")
    elseif arg == "jeu" then
        self.db.hideStock = not self.db.hideStock
        Bar.HideStock("cast", self.db.hideStock)
        return ns.Print("incantation : barre d'incantation du jeu " .. (self.db.hideStock and "cachée." or "montrée, à côté de la nôtre."))
    elseif arg ~= "" and arg ~= "etat" then
        return ns.Print("incantation : /ljw incantation [test [école] | jeu | etat]")
    end
    ns.Print("incantation : barre d'incantation habillée selon l'école du sort. /ljw incantation test")
    local seen = self.seen
    print("  dernière incantation lue : " .. (seen and ("%s%s, sort n° %s, %s -> %s"):format(tostring(seen.name),
        seen.channel and " (canalisation)" or "", tostring(seen.id), tostring(seen.read), seen.school)
        or "aucune depuis le chargement"))
    local count = LoadListed()
    print("  table des écoles : " .. (count > 0 and (count .. " sorts") or "absente (Data/SpellSchools.lua)"))
    print("  barre du jeu : " .. (self.db.hideStock and "cachée" or "montrée") .. " (/ljw incantation jeu)")
    local failed = {}
    for key in pairs(self.bar and self.bar.failed or {}) do failed[#failed + 1] = key end
    if failed[1] then print("  habillages en échec, barre unie : " .. table.concat(failed, ", ")) end
    if self.bar and self.bar.lastError then print("  dernière erreur : " .. self.bar.lastError) end
end

M.commands = {
    incantation = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    if not self.bar then
        self.bar = Bar.New("Cast")
        self.bar:Place(self.db.x, self.db.y)
    end
    for _, event in ipairs(EVENTS) do self:RegisterUnitEvent(event, "player") end
    Bar.HideStock("cast", self.db.hideStock)
end

function M:OnDisable()
    self:UnregisterAllEvents()
    Bar.HideStock("cast", false)
    self.mover:Close()
    if self.bar then self.bar:Clear() end
end
