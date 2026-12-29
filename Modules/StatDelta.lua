-- StatDelta.lua : affiche les variations de stats du joueur, sous forme de cellules (voir StatCells.lua).
--
-- Hors combat : les stats sont de vrais nombres. Un changement est détecté par soustraction, et sa
-- cellule (ancienne valeur, nouvelle valeur) s'affiche quelques secondes, tassée avec les autres.
--
-- En combat : ce client masque les stats (valeurs secrètes). Un addon peut les transformer en texte
-- et les afficher, rien d'autre. Mesuré en jeu le 2026-11-26, depuis du code d'addon :
--   refusés  : arithmétique, comparaison, math.*, string.* (sauf format), clé de table,
--              Curve:Evaluate, NumericRuleFormatter:FormatNumber, Duration:SetTimeFromStart ;
--   acceptés : tostring, concaténation, string.format, FontString:SetText et SetFormattedText,
--              StatusBar:SetValue et SetMinMaxValues.
-- Le code ne peut donc ni calculer un écart ni savoir si une stat a bougé. Chaque stat suivie a une
-- cellule qui compare, par l'affichage, la valeur actuelle à celle d'il y a quelques secondes : elle
-- apparaît quand la stat change et disparaît peu après (voir UpdateBlock). Les cellules visibles sont
-- tassées et centrées par le client lui-même (voir StatCells.lua).
local _, ns = ...

local Cells = ns.StatCells

local M = ns:NewModule("StatDelta", {
    point = "CENTER", relPoint = "CENTER", x = 0, y = -160,
    hold = 4,    -- hors combat : secondes pendant lesquelles une cellule reste visible
    fade = 1,    -- hors combat : durée du fondu
    columns = 4, -- cellules par rangée
    -- Stats suivies en combat (/ljw combat <clé> pour basculer).
    combat = {
        str = true, agi = true, sta = false, int = false, spi = false,
        ap = true, rap = false, dmg = true, speed = true, haste = true, crit = true,
        heal = false, armor = false, dodge = false, parry = false, block = false, run = true,
    },
    combatFilter = true, -- ne montrer que les stats qui ont bougé (/ljw combat filtre | tout)
})

local SCAN_DELAY = 0.1     -- regroupe la rafale d'événements d'un même changement
local TRAIL_DELAY = 0.6    -- second passage, pour les stats que le client met à jour après l'événement
local BLOCK_REFRESH = 0.25 -- rythme de relevé en combat
local WINDOW = 3           -- en combat, un changement reste affiché entre WINDOW et 2 x WINDOW secondes
local QUIET = 2            -- silence après un chargement, le temps que les stats se stabilisent
local FIRST_SCHOOL, LAST_SCHOOL = 2, 7
local BASE_RUN_SPEED = 7   -- vitesse de course à 100 %
local GAP = 8              -- espace entre deux cellules
local ROWS = 2             -- hauteur du cadre déplaçable, en rangées

-- Par format : texte de l'ancienne valeur (sans unité) et de la nouvelle, et plus petit écart qui
-- compte hors combat (`eps`). En combat, c'est le client qui compare : le moindre écart compte.
local FORMAT = {
    int = { old = "%.0f", new = "%.0f", eps = 0.5 },
    dec = { old = "%.1f", new = "%.1f", eps = 0.05 },
    pct = { old = "%.1f", new = "%.1f%%", eps = 0.05 },
    sec = { old = "%.2f", new = "%.2fs", eps = 0.005 },
}

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) or false
end

-- Lectures --------------------------------------------------------------------
-- Chaque lecture est appelée sous pcall : une fonction absente du client ou une
-- valeur secrète fait simplement sauter la stat pour ce passage.

local function Primary(index)
    return function()
        local _, effective = UnitStat("player", index)
        return effective
    end
end

local function AttackPower()
    local base, bonus, malus = UnitAttackPower("player")
    return base + bonus + malus
end

local function AttackPowerBonus()
    local _, bonus = UnitAttackPower("player")
    return bonus
end

local function RangedAttackPower()
    local base, bonus, malus = UnitRangedAttackPower("player")
    return base + bonus + malus
end

local function RangedAttackPowerBonus()
    local _, bonus = UnitRangedAttackPower("player")
    return bonus
end

local function DamageRange()
    local low, high = UnitDamage("player")
    return low, high
end

local function MainDamage()
    local low, high = UnitDamage("player")
    return (low + high) / 2
end

-- UnitDamage renvoie des dégâts de main gauche même sans arme : la vitesse de
-- main gauche (nil sans arme) sert de témoin.
local function OffDamage()
    local _, offSpeed = UnitAttackSpeed("player")
    if not offSpeed then return 0 end
    local _, _, low, high = UnitDamage("player")
    return (low + high) / 2
end

local function AttackSpeed()
    return (UnitAttackSpeed("player"))
end

-- Vitesse de course maximale (2e retour), pas la vitesse instantanée : elle ne tombe pas à 0 à l'arrêt.
local function RunSpeedRaw()
    local _, run = GetUnitSpeed("player")
    return run
end

local function RunSpeed()
    return RunSpeedRaw() / BASE_RUN_SPEED * 100
end

local function Armor()
    local _, effective = UnitArmor("player")
    return effective
end

local function Hit()
    return GetCombatRatingBonus(CR_HIT_MELEE) + (GetHitModifier() or 0)
end

local function BestSchool(read)
    return function()
        local best
        for school = FIRST_SCHOOL, LAST_SCHOOL do
            local value = read(school)
            if not best or value > best then best = value end
        end
        return best
    end
end

-- label : nom complet, pour le chat. short : libellé de la cellule.
-- Suivi en combat (une stat sans `tracked` ni `now` n'est suivie que hors combat) :
--   now : lecture des valeurs brutes, sans aucun calcul. `tracked = true` : `read` convient tel quel.
--   nowOld, nowNew : formats en combat quand ce qu'on y lit diffère de la stat suivie hors combat.
--   nowShort : libellé en combat, pour la même raison.
local STATS = {
    { key = "str", label = "Force", short = "force", read = Primary(1), format = "int", tracked = true },
    { key = "agi", label = "Agilité", short = "agilité", read = Primary(2), format = "int", tracked = true },
    { key = "sta", label = "Endurance", short = "endurance", read = Primary(3), format = "int", tracked = true },
    { key = "int", label = "Intelligence", short = "intel.", read = Primary(4), format = "int", tracked = true },
    { key = "spi", label = "Esprit", short = "esprit", read = Primary(5), format = "int", tracked = true },
    { key = "ap", label = "Puissance d'attaque", short = "puissance", read = AttackPower, format = "int",
        now = AttackPowerBonus, nowShort = "pa buffs" },
    { key = "rap", label = "PA à distance", short = "pa dist.", read = RangedAttackPower, format = "int",
        now = RangedAttackPowerBonus, nowShort = "pa d. buffs" },
    { key = "dmg", label = "Dégâts", short = "dégâts", read = MainDamage, format = "dec",
        now = DamageRange, nowOld = "%.0f-%.0f", nowNew = "%.0f-%.0f" },
    { key = "offdmg", label = "Dégâts main gauche", short = "dégâts mg", read = OffDamage, format = "dec" },
    { key = "speed", label = "Vitesse d'attaque", short = "vit. attaque", read = AttackSpeed, format = "sec",
        lowerIsBetter = true, tracked = true },
    { key = "haste", label = "Hâte", short = "hâte", read = GetMeleeHaste, format = "pct", tracked = true },
    { key = "crit", label = "Critique", short = "critique", read = GetCritChance, format = "pct", tracked = true },
    { key = "hit", label = "Toucher", short = "toucher", read = Hit, format = "pct" },
    { key = "spell", label = "Puissance des sorts", short = "p. sorts", read = BestSchool(GetSpellBonusDamage),
        format = "int" },
    { key = "heal", label = "Soins", short = "soins", read = GetSpellBonusHealing, format = "int", tracked = true },
    { key = "scrit", label = "Critique des sorts", short = "crit. sorts", read = BestSchool(GetSpellCritChance),
        format = "pct" },
    { key = "armor", label = "Armure", short = "armure", read = Armor, format = "int", tracked = true },
    { key = "dodge", label = "Esquive", short = "esquive", read = GetDodgeChance, format = "pct", tracked = true },
    { key = "parry", label = "Parade", short = "parade", read = GetParryChance, format = "pct", tracked = true },
    { key = "block", label = "Blocage", short = "blocage", read = GetBlockChance, format = "pct", tracked = true },
    { key = "run", label = "Vitesse de déplacement", short = "déplacement", read = RunSpeed, format = "pct",
        now = RunSpeedRaw, nowOld = "%.1f", nowNew = "%.1f" },
}

local BY_KEY = {}
for _, stat in ipairs(STATS) do
    BY_KEY[stat.key] = stat
    if stat.tracked then stat.now = stat.read end
end

-- Les événements absents de ce client sont ignorés à l'enregistrement (pcall dans Core).
local EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "COMBAT_RATING_UPDATE",
    "ADDON_RESTRICTION_STATE_CHANGED", "PLAYER_DAMAGE_DONE_MODS", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING" }
local UNIT_EVENTS = { "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_DAMAGE",
    "UNIT_ATTACK_SPEED", "UNIT_RESISTANCES", "UNIT_AURA" }

-- Exemples pour /ljw test et /ljw unlock : clé, ancienne valeur, nouvelle valeur.
local SAMPLE = { { "speed", 1.39, 1.16 }, { "haste", 15, 38 }, { "str", 97, 85 }, { "crit", 20.1, 21.3 } }

local function StatsSecret()
    return C_Secrets and C_Secrets.ShouldUnitStatsBeSecret and C_Secrets.ShouldUnitStatsBeSecret() or false
end

-- Nombre lisible de la stat, ou nil (fonction absente, erreur, valeur secrète).
local function Read(stat)
    if not stat.read then return nil end
    local ok, value = pcall(stat.read)
    if not ok or IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

local function Pack(ok, ...)
    if ok then return { ... } end
end

-- Valeurs brutes de la stat pour le suivi en combat : la liste, puis vrai si l'une est masquée.
-- nil si la lecture échoue ou rend autre chose que des nombres.
local function ReadNow(stat)
    local values = Pack(pcall(stat.now))
    if not values or #values == 0 then return nil end
    local masked = false
    for index = 1, #values do
        local value = values[index]
        if IsSecret(value) then
            masked = true
        elseif type(value) ~= "number" then
            return nil
        end
    end
    return values, masked
end

local function IsGood(stat, delta)
    return (delta > 0) ~= (stat.lowerIsBetter == true)
end

-- Grille ------------------------------------------------------------------------

-- Place la cellule dans la grille. `inRow` : nombre de cellules de sa rangée, pour la centrer.
function M:Place(cell, index, inRow)
    local columns = self.db.columns
    local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
    local pitch = Cells.WIDTH + GAP
    local indent = (columns - inRow) * pitch / 2
    cell:ClearAllPoints()
    cell:SetPoint("TOPLEFT", self.view, "TOPLEFT", indent + column * pitch, -row * (Cells.HEIGHT + GAP))
end

-- Hors combat : cellules éphémères -------------------------------------------------

M.base = {} -- dernière valeur vue, nil tant qu'elle est illisible
M.quietUntil = 0

function M:LayoutFlash()
    local total, columns = #self.flashOrder, self.db.columns
    for index, entry in ipairs(self.flashOrder) do
        local row = math.floor((index - 1) / columns)
        self:Place(entry.cell, index, math.min(columns, total - row * columns))
    end
end

function M:Unflash(entry)
    for index, each in ipairs(self.flashOrder) do
        if each == entry then
            table.remove(self.flashOrder, index)
            break
        end
    end
    self.flashed[entry.stat.key] = nil
    entry.token = nil
    entry.cell:Reset()
    self.pool[#self.pool + 1] = entry.cell
    self:LayoutFlash()
end

function M:ClearFlash()
    while self.flashOrder[1] do self:Unflash(self.flashOrder[1]) end
end

-- Affiche ou met à jour la cellule de la stat. Tant qu'elle est visible, l'ancienne valeur reste
-- celle du premier changement : un changement d'arme en deux temps montre le résultat net.
function M:Flash(stat, old, new)
    local entry = self.flashed[stat.key]
    if not entry then
        entry = { stat = stat, old = old, cell = table.remove(self.pool) or Cells.Create(self.view) }
        self.flashed[stat.key] = entry
        self.flashOrder[#self.flashOrder + 1] = entry
    end
    local format = FORMAT[stat.format]
    local delta = new - entry.old
    if math.abs(delta) < format.eps then return self:Unflash(entry) end -- revenue à sa valeur de départ

    entry.cell:ShowPlain(IsGood(stat, delta) and Cells.GOOD or Cells.BAD, stat.short, format.old, format.new,
        { entry.old }, { new })
    entry.cell:FadeAfter(self.db.hold, self.db.fade)
    self:LayoutFlash()

    local token = {}
    entry.token = token
    C_Timer.After(self.db.hold + self.db.fade, function()
        if entry.token == token then self:Unflash(entry) end
    end)
end

-- En combat : cellules comparées par le client -----------------------------------------

M.older = {} -- relevé du début de la fenêtre précédente : l'ancienne valeur affichée
M.newer = {} -- relevé du début de la fenêtre en cours (lisible ou masqué)

function M:Slot(index)
    local cell = self.slots[index]
    if not cell then
        cell = Cells.Create(self.view)
        self.slots[index] = cell
    end
    return cell
end

function M:HideSlots(from)
    for index = from, #self.slots do self.slots[index]:Hide() end
end

-- Ancre les cellules de combat. "chain" : chacune part de la fin de la précédente, donc seules les
-- visibles prennent de la place, et la première part du bout de la règle de centrage : la rangée est
-- tassée et centrée par le client. "grid" : places fixes, pour l'exemple et le mode « tout ».
function M:LayoutSlots(mode)
    local stamp = mode .. ":" .. #self.slots .. ":" .. self.ruler:Count()
    if self.slotStamp == stamp then return end
    self.slotStamp = stamp
    for index, cell in ipairs(self.slots) do
        if mode ~= "chain" then
            self:Place(cell, index, self.db.columns)
        else
            cell:ClearAllPoints()
            if index == 1 then
                cell:SetPoint("TOPLEFT", self.ruler:End(), "TOPLEFT", 0, 0)
            else
                cell:SetPoint("TOPLEFT", self.slots[index - 1]:End(), "TOPRIGHT", 0, 0)
            end
        end
    end
end

function M:ShowSample()
    for index, sample in ipairs(SAMPLE) do
        local stat = BY_KEY[sample[1]]
        local format = FORMAT[stat.format]
        self:Slot(index):ShowPlain(IsGood(stat, sample[3] - sample[2]) and Cells.GOOD or Cells.BAD, stat.short,
            format.old, format.new, { sample[2] }, { sample[3] })
    end
    self:HideSlots(#SAMPLE + 1)
    self:LayoutSlots("grid")
end

-- Cellule et règle comparent ensemble, sinon la rangée ne serait plus centrée.
local function Compare(cell, ruler, index, higherIsGood, label, oldFormat, newFormat, old, now)
    cell:ShowCompared(higherIsGood, label, oldFormat, newFormat, old, now)
    ruler:Arm(index, old[1], now[1])
end

function M:FillSlot(index, stat, old, now)
    local format = FORMAT[stat.format]
    local oldFormat, newFormat = stat.nowOld or format.old, stat.nowNew or format.new
    local label = stat.nowShort or stat.short
    local cell = self:Slot(index)
    if self.db.combatFilter and not self.filterBroken then
        local ok, problem = pcall(Compare, cell, self.ruler, index, not stat.lowerIsBetter, label, oldFormat,
            newFormat, old, now)
        if ok then return end
        self.filterBroken = true
        ns.Print("filtre de combat indisponible, toutes les stats suivies sont affichées : " .. tostring(problem))
    end
    cell:ShowPlain(Cells.NEUTRAL, label, oldFormat, newFormat, old, now)
end

function M:ShowSlots(current)
    local count = 0
    for _, stat in ipairs(STATS) do
        local now, old = current[stat.key], self.older[stat.key]
        if now and old and #old == #now then
            local ok, problem = pcall(self.FillSlot, self, count + 1, stat, old, now)
            if ok then
                count = count + 1
            elseif not self.blockWarned then
                self.blockWarned = true
                ns.Print("une cellule de combat n'a pas pu s'afficher : " .. tostring(problem))
            end
        end
    end
    self:HideSlots(count + 1)
    local chained = self.db.combatFilter and not self.filterBroken
    if chained then self.ruler:ClearFrom(count + 1) end
    self:LayoutSlots(chained and "chain" or "grid")
end

-- Relevé des stats suivies en combat. Le temps est découpé en fenêtres de WINDOW secondes ; chaque
-- cellule compare la valeur actuelle au relevé pris au début de la fenêtre PRÉCÉDENTE. Un changement
-- reste donc affiché entre une et deux fenêtres, sans qu'on ait besoin de savoir quand il a eu lieu,
-- ni d'un événement pour le signaler.
function M:UpdateBlock()
    local chosen, time = self.db.combat, GetTime()
    local current, masked = {}, false
    for _, stat in ipairs(STATS) do
        if stat.now and chosen[stat.key] then
            local now, hidden = ReadNow(stat)
            if now then
                current[stat.key] = now
                if hidden then masked = true end
            end
        end
    end

    if masked then
        if not self.nextShift then
            -- Début du masquage : le dernier relevé lisible sert de référence aux deux premières fenêtres.
            self:ClearFlash()
            self.older = self.newer
            self.nextShift = time + WINDOW
        elseif time >= self.nextShift then
            self.older, self.newer = self.newer, current
            self.nextShift = time + WINDOW
        end
        self:ShowSlots(current)
    else
        -- Tout est lisible : les cellules éphémères reprennent la main.
        if self.blockOn then
            self.nextShift = nil
            if self.unlocked then self:ShowSample() else self:HideSlots(1) end
        end
        self.newer = current
    end
    self.blockOn = masked

    -- Relevé régulier tant que le combat dure ou que des stats sont masquées.
    local watch = masked or InCombatLockdown()
    if watch and not self.ticker then
        self.ticker = ns.Ticker("StatDelta : battement BLOCK_REFRESH", BLOCK_REFRESH, self.blockTick)
    elseif not watch and self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
end

-- Détection ---------------------------------------------------------------------

function M:Scan()
    if not self.db.enabled then return end
    local silent = GetTime() < self.quietUntil
    -- Stat par stat : une valeur masquée vide son repère, qui se recale en silence
    -- dès qu'elle redevient lisible.
    for _, stat in ipairs(STATS) do
        local value = Read(stat)
        local old = self.base[stat.key]
        self.base[stat.key] = value
        if value and old and not silent and math.abs(value - old) >= FORMAT[stat.format].eps then
            self:Flash(stat, old, value)
        end
    end
    self:UpdateBlock()
end

-- Un passage juste après l'événement, un second un peu plus tard. Les événements qui arrivent
-- entre-temps ne reprogramment rien.
function M:Queue()
    if not self.pending then
        self.pending = true
        C_Timer.After(SCAN_DELAY, self.scanSoon)
    end
    if not self.trailing then
        self.trailing = true
        C_Timer.After(TRAIL_DELAY, self.scanLater)
    end
end

function M:OnEvent(event)
    if event == "PLAYER_ENTERING_WORLD" then
        wipe(self.base)
        self.quietUntil = GetTime() + QUIET
    end
    self:Queue()
end

-- Cadre -------------------------------------------------------------------------

-- La position se compte du centre de l'écran au centre du cadre : 0 0 = cadre centré.
function M:CenterOffset()
    local x, y = self.view:GetCenter()
    local screenX, screenY = UIParent:GetCenter()
    return math.floor(x - screenX + 0.5), math.floor(y - screenY + 0.5)
end

function M:ShowCoords()
    self.moverCoords:SetFormattedText("x %d   y %d", self:CenterOffset())
end

function M:MoveTo(x, y)
    local db = self.db
    db.point, db.relPoint, db.x, db.y = "CENTER", "CENTER", x, y
    self.view:ClearAllPoints()
    self.view:SetPoint("CENTER", UIParent, "CENTER", x, y)
    self:ShowCoords()
end

local function StartDrag(view)
    view:StartMoving()
    view:SetScript("OnUpdate", function() M:ShowCoords() end)
end

-- Fin du glisser : le client a ancré le cadre à sa guise, on le ramène à un ancrage au centre.
local function StopDrag(view)
    view:SetScript("OnUpdate", nil)
    view:StopMovingOrSizing()
    M:MoveTo(M:CenterOffset())
end

function M:Build()
    local db = self.db
    local view = CreateFrame("Frame", "LJWStatDelta", UIParent)
    view:SetSize(db.columns * (Cells.WIDTH + GAP) - GAP, ROWS * (Cells.HEIGHT + GAP) - GAP)
    view:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
    view:SetClampedToScreen(true)
    view:SetMovable(true)
    view:EnableMouse(false)
    view:RegisterForDrag("LeftButton")
    view:SetScript("OnDragStart", StartDrag)
    view:SetScript("OnDragStop", StopDrag)

    self.moverBackdrop = view:CreateTexture(nil, "BACKGROUND")
    self.moverBackdrop:SetAllPoints()
    self.moverBackdrop:SetColorTexture(0, 0.6, 1, 0.25)
    self.moverBackdrop:Hide()

    self.moverTitle = view:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    self.moverTitle:SetPoint("BOTTOM", view, "TOP", 0, 2)
    self.moverTitle:SetText("LJW : variations de stats (glisser, puis /ljw lock)")
    self.moverTitle:Hide()

    self.moverCoords = view:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    self.moverCoords:SetPoint("BOTTOM", view, "BOTTOM", 0, 6)
    self.moverCoords:Hide()

    self.view = view
    self.ruler = Cells.CreateRuler(view, view, "TOP") -- centre la rangée de combat sur le haut du cadre
    self.slots = {}      -- cellules de combat
    self.pool = {}       -- cellules éphémères libres
    self.flashed = {}    -- cellules éphémères affichées, par clé de stat
    self.flashOrder = {} -- les mêmes, dans l'ordre d'apparition
end

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    self.view:EnableMouse(unlocked)
    self.moverBackdrop:SetShown(unlocked)
    self.moverTitle:SetShown(unlocked)
    self.moverCoords:SetShown(unlocked)
    if unlocked then self:MoveTo(self:CenterOffset()) end -- même endroit, mais ancré au centre
    -- Hors combat, des cellules d'exemple montrent la grille.
    if self.blockOn then return end
    if unlocked then
        self:ClearFlash()
        self:ShowSample()
    else
        self:HideSlots(1)
    end
end

function M:Test()
    if self.blockOn then return ns.Print("test indisponible pendant que les stats sont masquées.") end
    if self.unlocked then return self:ShowSample() end
    for _, sample in ipairs(SAMPLE) do self:Flash(BY_KEY[sample[1]], sample[2], sample[3]) end
end

function M:Status()
    if StatsSecret() then ns.Print("le client annonce qu'il masque les stats en ce moment.") end
    local missing = {}
    for _, stat in ipairs(STATS) do
        if not Read(stat) then missing[#missing + 1] = stat.label end
    end
    ns.Print(("stats lisibles %d/%d (%s)."):format(#STATS - #missing, #STATS,
        InCombatLockdown() and "en combat" or "hors combat"))
    if #missing > 0 then print("  illisibles : " .. table.concat(missing, ", ")) end
end

-- Pour /ljw pos (voir Core.lua). Le cadre n'existe que si le module a été activé : Core le vérifie.
ns.AddFrame({
    key = "stats", anchor = "milieu du cadre", module = M,
    get = function() return M:CenterOffset() end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- /ljw combat : liste les stats suivies en combat. /ljw combat <clé> : en ajoute ou en retire une.
-- /ljw combat filtre | tout : seulement les stats qui ont bougé, ou toutes.
function M:Combat(key)
    local chosen = self.db.combat
    if key == "filtre" or key == "tout" then
        self.db.combatFilter = key == "filtre"
        self.filterBroken = nil
        ns.Print(key == "filtre" and "combat : seulement les stats qui ont bougé."
            or "combat : toutes les stats suivies, en permanence.")
        return self:Queue()
    end
    local stat = BY_KEY[key or ""]
    if stat and stat.now then
        chosen[key] = not chosen[key]
        ns.Print(("%s %s suivi en combat."):format(stat.label, chosen[key] and "ajoutée au" or "retirée du"))
        return self:Queue()
    end
    ns.Print(("stats suivies en combat (/ljw combat <clé> pour basculer), mode %s"):format(
        self.db.combatFilter and "filtre" or "tout"))
    for _, each in ipairs(STATS) do
        if each.now then
            print(("  %s : %s (%s)"):format(each.key, chosen[each.key] and "oui" or "non", each.label))
        end
    end
end

M.commands = {
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
    test = M.Test,
    status = M.Status,
    combat = M.Combat,
}

-- Cycle de vie ------------------------------------------------------------------

function M:OnEnable()
    if not self.view then
        self:Build()
        self.scanSoon = function()
            self.pending = false
            self:Scan()
        end
        self.scanLater = function()
            self.trailing = false
            self:Scan()
        end
        self.blockTick = function() self:UpdateBlock() end
    end
    -- Restes des essais et réglages de l'ancien affichage en lignes.
    local db = self.db
    db.diag, db.probe, db.combatCompact, db.width, db.height, db.fontSize, db.maxLines = nil, nil, nil, nil, nil, nil, nil
    self.view:Show()
    for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
    for _, event in ipairs(UNIT_EVENTS) do self:RegisterUnitEvent(event, "player") end
    wipe(self.base)
    self.quietUntil = GetTime() + QUIET
    self:Queue()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
    self.blockOn, self.nextShift = false, nil
    self:ClearFlash()
    self:SetUnlocked(false)
    self.view:Hide()
    wipe(self.base)
end
