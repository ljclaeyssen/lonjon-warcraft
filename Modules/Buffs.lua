-- Buffs.lua : un son et une alerte quand le joueur reçoit certains buffs (Innervation, Infusion de
-- puissance, la BL...), dans un cadre à part que l'on place où l'on veut.
--
-- Ces buffs arrivent en combat, où ce client masque les auras : le code ne peut pas y lire quels
-- buffs le joueur porte. On confie donc tout au client, par deux mécanismes prévus pour ça et repris
-- de CooldownManagerCentered (modules/Buffs/BuffSounds.lua, modules/auraTracking.lua) :
--   * C_UnitAuras.AddAuraSound : « joue tel son quand telle aura arrive sur telle unité » ;
--   * un cadre AuraContainer : on lui donne une unité et des numéros de sorts, il crée un bouton
--     qu'il montre tant que le buff est présent. Les textes posés sur ce bouton à sa création
--     apparaissent et disparaissent avec lui, sans que le code sache jamais si le buff est là.
-- Contraintes : tout se prépare hors combat (ce qui est demandé en combat attend la fin du combat),
-- le bouton ne se retouche plus après sa création, et le cadre ne se déplace pas en combat.
local _, ns = ...

local Style, Alerts = ns.Style, ns.Alerts

local M = ns:NewModule("Buffs", {
    sound = "moan",       -- fichier de WeakAuras_SharedMedia/Sounds, sans extension
    x = -420, y = 120,    -- du centre de l'écran au milieu du bord haut du cadre
    buffs = { innervation = true, infusion = true, bl = true, debiter = true },
    custom = {},          -- [numéro de sort] = nom affiché, pour les buffs ajoutés à la main
})

-- `debiter` est là pour les essais : on peut se le lancer soi-même.
-- La BL n'apparaît dans aucune liste propre à Forever : ce sont les numéros classiques, à vérifier.
local BUFFS = {
    { key = "innervation", name = "Innervation", spells = { 29166 } },
    { key = "infusion", name = "Infusion de puissance", spells = { 10060 } },
    { key = "bl", name = "Furie sanguinaire", spells = { 2825, 32182 } },
    { key = "debiter", name = "Débiter", spells = { 5171, 6774 } },
}
local BY_KEY = {}
for _, buff in ipairs(BUFFS) do BY_KEY[buff.key] = buff end

local CONTAINER_ADDON = "Blizzard_AuraContainer"
local CONTAINER_TEMPLATE = "CustomAuraContainerTemplate"
local CONTAINER_METHODS = { "SetUnit", "AddAuraGroup", "SetAuraGroupLayout", "SetEnabled", "UpdateAllAuras" }
local GROUP_KEY = "buff"
-- Pas de petit texte au-dessus ; le libellé sous le trait est le temps restant, écrit par le client.
local SIZES = { main = 22, label = 13, rule = 180, plainLabel = true }
local WIDTH = 240
local ROW_PITCH = Style.FaceHeight(SIZES) + 14
local MINUTES_FROM = 90 -- au-delà, le temps restant s'affiche en minutes

local function AurasSecret()
    return C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() == true
end

local function Dress(face, name)
    Style.Paint(face, Style.GOOD)
    face.main:SetText(name)
end

-- De quoi faire écrire le temps restant par le client : un formateur (« 12 s », « 3 min ») et la
-- liaison qui le porte. Modèle : NaowhForever/Shared/UI/Timer.lua et DandersFrames/Frames/AuraContainer.lua.
local function TimeBinding()
    local up = Enum.NumericRuleFormatRounding.Up
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    formatter:SetBreakpoints({
        { threshold = 0, format = "%d s", step = 1, rounding = up },
        { threshold = MINUTES_FROM, format = "%d min", step = 1, rounding = up, components = { { div = 60 } } },
    })
    local binding = C_DurationUtil.CreateDurationTextBinding()
    binding:SetFormatter(formatter)
    binding:SetExpiredText("")
    binding:SetZeroDurationText("")
    binding:SetEnabled(true)
    return binding
end

-- Branche le libellé de la face sur le temps restant du buff. Rend la façon qui a marché :
-- "liaison" (notre format), "défaut" (celui du client), ou nil : le libellé dit alors « actif ».
local function BindTime(slot, label)
    if type(slot.SetDurationText) == "function" then
        local made, binding = pcall(TimeBinding)
        if made and pcall(slot.SetDurationText, slot, label, { binding = binding }) then return "liaison" end
        if pcall(slot.SetDurationText, slot, label, {}) then return "défaut" end
    end
    label:SetText(Style.Spaced("actif"))
    return nil
end

-- Buffs suivis, dans l'ordre des lignes : les prédéfinis, puis ceux ajoutés à la main par numéro croissant.
function M:Entries()
    local on, entries = self.db.enabled, {}
    for _, buff in ipairs(BUFFS) do
        entries[#entries + 1] = { key = buff.key, name = buff.name, spells = buff.spells,
            enabled = on and self.db.buffs[buff.key] == true }
    end
    local ids = {}
    for id in pairs(self.db.custom) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        entries[#entries + 1] = { key = "sort" .. id, name = self.db.custom[id], spells = { id }, enabled = on }
    end
    return entries
end

-- Sons --------------------------------------------------------------------------------

function M:SoundFile()
    return self.db.soundFile or (Alerts.SOUND_DIR .. self.db.sound .. ".ogg")
end

function M:SyncSounds(entries)
    for _, id in ipairs(self.soundIDs) do pcall(C_UnitAuras.RemoveAuraSound, id) end
    wipe(self.soundIDs)
    local file = self:SoundFile()
    for _, entry in ipairs(entries) do
        if entry.enabled then
            for _, spell in ipairs(entry.spells) do
                local id = C_UnitAuras.AddAuraSound(Enum.UnitAuraSoundTrigger.Added,
                    { unitToken = "player", spellID = spell, outputChannel = "Master", soundFileName = file })
                if id then self.soundIDs[#self.soundIDs + 1] = id end
            end
        end
    end
end

-- Lignes d'alerte -----------------------------------------------------------------------

function M:PlaceHolder()
    self.holder:ClearAllPoints()
    self.holder:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Une ligne : un AuraContainer à un seul groupe d'un seul bouton. Le client donne au conteneur la
-- taille de son contenu, donc zéro tant que le buff est absent. Les conteneurs sont accrochés les uns
-- sous les autres : les buffs actifs s'empilent depuis le haut du cadre, sans trou.
-- Modèle : CooldownManagerCentered/modules/Buffs/CustomAuraProvider.lua (EnsureControllers,
-- InitializeAuraFrame, ApplyGroupLayout, ChainContainers).
function M:NewRow(entry)
    if not self.holder then
        if not (C_AddOns.IsAddOnLoaded(CONTAINER_ADDON) or C_AddOns.LoadAddOn(CONTAINER_ADDON)) then
            error(CONTAINER_ADDON .. " ne se charge pas")
        end
        self.holder = CreateFrame("Frame", nil, UIParent)
        self.holder:SetSize(WIDTH, 1)
        self:PlaceHolder()
    end

    local container = CreateFrame("AuraContainer", nil, self.holder, CONTAINER_TEMPLATE)
    for _, method in ipairs(CONTAINER_METHODS) do
        if type(container[method]) ~= "function" then error("AuraContainer sans la méthode " .. method) end
    end
    container:SetUnit("player")
    container:SetEnabled(false)
    local spells = {}
    for _, spell in ipairs(entry.spells) do spells[spell] = true end
    local name = entry.name
    container:AddAuraGroup(GROUP_KEY, "HELPFUL", {
        candidateFilters = { includeSpellIDs = spells },
        sortMethod = AuraContainerSortMethod and AuraContainerSortMethod.Default,
        sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Normal,
        maxFrameCount = 1,
        -- Tout se pose ici : après ce rappel, le client interdit de retoucher le bouton.
        initializeFrame = function(button)
            if button.SetIgnoringChildrenForBounds then button:SetIgnoringChildrenForBounds(true) end
            if button.SetCollapsesLayout then button:SetCollapsesLayout(true) end
            button:EnableMouse(false)
            button:SetAlpha(1)
            button:SetSize(WIDTH, ROW_PITCH)
            local face = Style.Face(button, button, SIZES)
            Dress(face, name)
            self.timer = BindTime(button, face.label)
        end,
    })
    -- Une seule colonne qui descend ; chaque élément a la taille d'une ligne.
    if AnchorUtil and AnchorUtil.FlowLayoutAxis and AnchorUtil.FlowDirection and container.SetFlowLayoutAxis then
        container:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Vertical)
        container:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Down)
        container:SetFlowLayoutAnchorPoint("TOPLEFT")
    end
    container:SetAuraGroupLayout(GROUP_KEY, { elementSpacing = 0, elementWidth = WIDTH, elementHeight = ROW_PITCH })

    -- Sous la ligne précédente ; la première part du haut du cadre.
    container:ClearAllPoints()
    if self.lastContainer then
        container:SetPoint("TOP", self.lastContainer, "BOTTOM", 0, 0)
    else
        container:SetPoint("TOP", self.holder, "TOP", 0, 0)
    end
    self.lastContainer = container

    self.rowCount = self.rowCount + 1
    local row = { container = container }
    self.rows[entry.key] = row
    return row
end

function M:SyncRows(entries)
    local wanted = {}
    for _, entry in ipairs(entries) do
        local row = self.rows[entry.key] or (entry.enabled and self:NewRow(entry)) or nil
        if row then
            wanted[entry.key] = true
            row.container:SetEnabled(entry.enabled)
            if entry.enabled then
                row.container:Show()
                row.container:UpdateAllAuras()
            else
                row.container:Hide()
            end
        end
    end
    -- Un buff retiré de la liste garde son conteneur jusqu'au rechargement, vide donc de taille nulle.
    for key, row in pairs(self.rows) do
        if not wanted[key] then
            row.container:SetEnabled(false)
            row.container:Hide()
        end
    end
end

-- Met les sons et les lignes en accord avec les réglages. En combat, ou tant que le client masque
-- les auras, c'est reporté : rend faux.
function M:Apply()
    if InCombatLockdown() or AurasSecret() then
        self.dirty = true
        return false
    end
    self.dirty = false
    local entries = self:Entries()
    for _, step in ipairs({ { "le son", self.SyncSounds }, { "l'alerte", self.SyncRows } }) do
        local ok, problem = pcall(step[2], self, entries)
        if not ok and not self.warned[step[1]] then
            self.warned[step[1]] = true
            ns.Print(("buffs : %s ne fonctionne pas sur ce client : %s"):format(step[1], tostring(problem)))
        end
    end
    return true
end

-- Poignée de déplacement ------------------------------------------------------------------
-- Le cadre des alertes est protégé par le client ; on déplace donc une poignée ordinaire, et le
-- cadre la rejoint (hors combat).

-- En combat, la poignée et le réglage bougent tout de suite ; le cadre, lui, à la fin du combat.
function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if not self.holder then return end
    if InCombatLockdown() then
        self.moved = true
    else
        self.moved = false
        self:PlaceHolder()
    end
end

M.mover = ns.NewMover("buffs reçus", function(x, y) M:MoveTo(x, y) end, function(frame)
    local sample = Style.Face(frame, frame, SIZES) -- exemple, à la place de la première ligne
    Dress(sample, BUFFS[2].name)
    sample.label:SetText("12 s")
end)

function M:SetUnlocked(unlocked)
    if not unlocked then return self.mover:Close() end
    if InCombatLockdown() then return ns.Print("buffs : le cadre ne se déplace pas en combat.") end
    self.mover:Open(WIDTH, math.max(self.rowCount, 2) * ROW_PITCH, self.db.x, self.db.y)
end

ns.AddFrame({
    key = "buffs", anchor = "haut du cadre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y)
        M:MoveTo(x, y)
        return M.moved and "appliquée à la fin du combat" or nil
    end,
})

-- Commandes -----------------------------------------------------------------------------

function M:List()
    ns.Print("buffs suivis (/ljw buffs <clé> pour basculer)")
    for _, buff in ipairs(BUFFS) do
        print(("  %s : %s (%s, sort %s)"):format(buff.key, self.db.buffs[buff.key] and "oui" or "non", buff.name,
            table.concat(buff.spells, " et ")))
    end
    for id, name in pairs(self.db.custom) do
        print(("  ajouté : %s (sort %d)"):format(name, id))
    end
    print(("  son : %s    position : x %d, y %d (/ljw pos buffs <x> <y>)"):format(self.db.sound, self.db.x, self.db.y))
    if self.rowCount > 0 then
        print("  temps restant : " .. (self.timer and ("oui (" .. self.timer .. ")") or "non, le client ne le donne pas"))
    end
    if self.dirty then print("  un réglage attend la fin du combat pour s'appliquer.") end
end

-- Applique et dit si c'est fait ou reporté.
function M:Commit(message)
    ns.Print(message .. (self:Apply() and "." or ", appliqué à la fin du combat."))
end

-- /ljw buffs                      : liste
-- /ljw buffs <clé>                : active ou coupe un buff prédéfini
-- /ljw buffs son <nom>            : change le son et le joue
-- /ljw buffs ajoute <numéro> [nom], /ljw buffs retire <numéro>
-- /ljw buffs test                 : joue le son
-- La position du cadre se règle avec /ljw unlock ou /ljw pos buffs <x> <y> (voir Core.lua).
function M:Command(arg)
    local word, rest = (arg or ""):match("^(%S*)%s*(.-)$")
    if word == "" then
        self:List()
    elseif word == "test" then
        if not Alerts.PlaySound(self.db.sound) then ns.Print(("buffs : son « %s » introuvable."):format(self.db.sound)) end
    elseif word == "son" then
        if rest == "" then return ns.Print(("buffs : son « %s »."):format(self.db.sound)) end
        local file = Alerts.PlaySound(rest)
        if not file then return ns.Print(("buffs : son « %s » introuvable, réglage inchangé."):format(rest)) end
        -- Le client joue lui-même le son du buff, à partir d'un fichier : un son du jeu ne convient pas.
        if type(file) ~= "string" then
            return ns.Print(("buffs : « %s » est un son du jeu, il faut ici un fichier du pack. Réglage inchangé."):format(rest))
        end
        self.db.sound, self.db.soundFile = rest, file
        self:Commit(("buffs : son « %s »"):format(rest))
    elseif word == "ajoute" then
        local id, name = rest:match("^(%d+)%s*(.-)$")
        id = tonumber(id)
        if not id then return ns.Print("buffs : /ljw buffs ajoute <numéro du sort> [nom]") end
        if name == "" then name = C_Spell.GetSpellName(id) or ("sort " .. id) end
        self.db.custom[id] = name
        self:Commit(("buffs : %s (sort %d) ajouté"):format(name, id))
    elseif word == "retire" then
        local id = tonumber(rest)
        if not (id and self.db.custom[id]) then return ns.Print("buffs : aucun buff ajouté sous ce numéro.") end
        self.db.custom[id] = nil
        self:Commit(("buffs : sort %d retiré"):format(id))
    elseif BY_KEY[word] then
        self.db.buffs[word] = not self.db.buffs[word]
        self:Commit(("buffs : %s %s"):format(BY_KEY[word].name, self.db.buffs[word] and "suivi" or "ignoré"))
    else
        ns.Print("buffs : /ljw buffs [<clé> | son <nom> | ajoute <numéro> [nom] | retire <numéro> | test]")
        print("  position du cadre : /ljw pos buffs <x> <y>")
    end
end

M.commands = {
    buffs = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

M.soundIDs = {} -- déclarations de son en cours
M.rows = {}     -- lignes d'alerte, par clé de buff
M.rowCount = 0
M.warned = {}

function M:OnEvent(event)
    if event == "PLAYER_REGEN_DISABLED" then
        self.mover:Close() -- la poignée ne sert à rien en combat
        return
    end
    -- Entrée en jeu, fin de combat, levée d'une restriction : on applique ce qui attend.
    if self.moved and not InCombatLockdown() then self:MoveTo(self.db.x, self.db.y) end
    if event == "PLAYER_ENTERING_WORLD" and not self.started then
        self.started = true
        self:Apply()
    elseif self.dirty then
        self:Apply()
    end
end

function M:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    if self.started then self:Apply() end -- réactivé en cours de session
end

-- Coupé : plus aucun buff n'est suivi. En combat, ça attend la fin du combat.
function M:OnDisable()
    self:UnregisterAllEvents()
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self.mover:Close()
    self:Apply()
end
