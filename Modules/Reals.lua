-- Reals.lua : les donjons qu'il reste à faire aujourd'hui pour les réals de Terremine ternis.
--
-- Demande de LJ (2026-11-29) : pas un rappel après chaque boss, mais « un rappel des donjons à faire
-- aujourd'hui », dans « un petit cadre qui spawn en capitale ».
--
-- Les règles, lues le 2026-11-29 dans le guide Wowhead de la monnaie et dans le dépôt public de l'addon
-- ForeverRealsReminder (rien n'en est recopié) : le Réal de Terremine terni (monnaie 3469) tombe sur les
-- boss des donjons de niveau 60, une fois par boss, par jour et par personnage ; le dernier boss en donne
-- trois, les autres un ; le plafond est de 250 ; ils se dépensent chez Pix Xizzix, à Baie-du-Butin.
--
-- Le jeu ne dit pas quels boss ont déjà donné leur réal. Le module le déduit de ce qu'il voit : chaque
-- gain de réals dans un donjon est compté pour ce donjon, jusqu'à la remise à zéro quotidienne ; un gain
-- de trois d'un coup marque un boss de fin. Un donjon est « fait » quand tous ses boss de fin l'ont été
-- (plusieurs ailes partagent parfois le même donjon pour le jeu). Ce qui a été fait avant l'installation
-- du module, ou module coupé, n'est donc pas connu.
--
-- Les deux donjons propres à Forever n'ont pas de numéro publié : ils entrent dans la liste la première
-- fois qu'un réal y est gagné, sous le nom que le jeu leur donne.
local _, ns = ...

local Style, Places = ns.Style, ns.Places

local M = ns:NewModule("Reals", {
    x = -420, y = 160, -- du centre de l'écran au milieu du bord haut du cadre
    city = true,       -- apparaît de lui-même en capitale tant qu'il reste des donjons à faire
    open = false,      -- ouvert à la demande (/ljw reals), où que l'on soit
    learned = {},      -- donjons appris en jouant : [numéro d'instance] = nom vu en jeu
    days = {},         -- par personnage : { reset = heure de la remise à zéro, runs = { [instance] = { reals, bosses, finals } } }
})

local CURRENCY = 3469
local CAP = 250                 -- plafond, si le jeu ne le donne pas
local MIN_LEVEL = 55            -- en dessous, le cadre ne vient pas tout seul
local FINAL = 3                 -- réals donnés par un boss de fin
local MINUTE = 60
local VENDOR = { name = "Pix Xizzix", map = 1434, x = 28.4, y = 75.8 }
-- Donjons connus d'avance : numéro d'instance, nom de repli (le jeu donne le nom français), nombre de
-- boss de fin que ce numéro recouvre.
local DUNGEONS = {
    { id = 230, name = "Blackrock Depths", finals = 1 },
    { id = 229, name = "Blackrock Spire", finals = 2 },  -- bas et haut
    { id = 429, name = "Dire Maul", finals = 3 },        -- est, ouest et nord
    { id = 289, name = "Scholomance", finals = 1 },
    { id = 329, name = "Stratholme", finals = 2 },       -- vivant et mort-vivant
}

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Monnaie et calendrier ------------------------------------------------------------------------------

-- Réals possédés et plafond, ou nil si le jeu ne les donne pas.
local function Wallet()
    local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(CURRENCY)
    if type(info) ~= "table" then return nil end
    local have, cap = info.quantity, info.maxQuantity
    if type(have) ~= "number" or Secret(have) then return nil end
    if type(cap) ~= "number" or Secret(cap) or cap <= 0 then cap = CAP end
    return have, cap, info.name
end

local function SecondsToReset()
    local seconds = C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset and C_DateAndTime.GetSecondsUntilDailyReset()
    if type(seconds) ~= "number" or Secret(seconds) then seconds = GetQuestResetTime and GetQuestResetTime() end
    if type(seconds) ~= "number" or Secret(seconds) or seconds <= 0 then return nil end
    return seconds
end

local function Countdown(seconds)
    if not seconds then return "" end
    local hours, minutes = math.floor(seconds / 3600), math.floor(seconds % 3600 / MINUTE)
    if hours > 0 then return ("remise à zéro dans %d h %02d"):format(hours, minutes) end
    return ("remise à zéro dans %d min"):format(math.max(1, minutes))
end

-- La journée du personnage ; une journée passée est oubliée.
function M:Day()
    local key = UnitGUID("player") or "?"
    local day = self.db.days[key]
    local now = time()
    if not day or (day.reset and now >= day.reset) then
        day = { runs = {} }
        self.db.days[key] = day
    end
    if not day.reset then
        local left = SecondsToReset()
        if left then day.reset = now + left end
    end
    return day
end

-- Donjons -------------------------------------------------------------------------------------

local function InstanceName(id, fallback)
    local ok, name = pcall(GetRealZoneText, id)
    if ok and type(name) == "string" and not Secret(name) and name ~= "" then return name end
    return fallback
end

-- Le donjon où l'on se trouve : numéro d'instance et nom, ou rien hors d'un donjon à cinq.
local function CurrentDungeon()
    local name, kind, _, _, _, _, _, id = GetInstanceInfo()
    if kind ~= "party" or type(id) ~= "number" or Secret(id) then return nil end
    return id, (type(name) == "string" and not Secret(name)) and name or nil
end

-- La liste du jour : { id, name, finals, reals, bosses, done, state = "todo" | "partial" | "done" }.
function M:List()
    local day = self:Day()
    local list, seen = {}, {}
    local function Add(id, name, finals)
        if seen[id] then return end
        seen[id] = true
        local run = day.runs[id] or {}
        local entry = { id = id, name = name, finals = finals, reals = run.reals or 0, bosses = run.bosses or 0,
            done = run.finals or 0 }
        entry.state = entry.done >= finals and "done" or (entry.reals > 0 and "partial" or "todo")
        list[#list + 1] = entry
    end
    for _, dungeon in ipairs(DUNGEONS) do Add(dungeon.id, InstanceName(dungeon.id, dungeon.name), dungeon.finals) end
    for id, name in pairs(self.db.learned) do Add(id, InstanceName(id, name), 1) end
    local order = { todo = 1, partial = 2, done = 3 }
    table.sort(list, function(a, b)
        if order[a.state] ~= order[b.state] then return order[a.state] < order[b.state] end
        return a.name < b.name
    end)
    return list
end

-- Un gain de réals : compté pour le donjon où l'on est.
function M:Gain(amount)
    local id, name = CurrentDungeon()
    if not id then return end
    local known = false
    for _, dungeon in ipairs(DUNGEONS) do
        if dungeon.id == id then known = true end
    end
    if not known and not self.db.learned[id] then
        self.db.learned[id] = name or ("donjon " .. id)
        ns.Print(("réals : %s donne des réals, je l'ajoute à la liste."):format(self.db.learned[id]))
    end
    local runs = self:Day().runs
    local run = runs[id] or { reals = 0, bosses = 0, finals = 0 }
    run.reals, run.bosses = run.reals + amount, run.bosses + 1
    if amount >= FINAL then run.finals = run.finals + 1 end
    runs[id] = run
end

-- Compare le porte-monnaie à sa dernière lecture.
function M:Watch()
    local have = Wallet()
    if not have then return end
    local before = self.last
    self.last = have
    if before and have > before then self:Gain(have - before) end
end

-- Cadre --------------------------------------------------------------------------------------

-- « En ville » : la zone de repos, tout simplement (LJ, 2026-11-29 : « que ça détecte la zone de repos au
-- pire »). C'est toute une capitale, et l'auberge d'un village.
local function InCapital()
    return IsResting() and not IsInInstance()
end

local function Rows(list)
    local rows = {}
    for _, entry in ipairs(list) do
        local row = { text = entry.name }
        if entry.state == "done" then
            row.mark, row.dim = "ok", true
            row.sub = ("fait · %d réals"):format(entry.reals)
        elseif entry.state == "partial" then
            row.mark = "…"
            row.sub = entry.finals > 1
                and ("%d réals aujourd'hui · boss de fin %d / %d"):format(entry.reals, entry.done, entry.finals)
                or ("%d réals aujourd'hui · boss de fin à faire"):format(entry.reals)
        else
            row.mark, row.gold = "", true
            row.sub = entry.finals > 1 and ("à faire · %d ailes"):format(entry.finals) or "à faire"
        end
        rows[#rows + 1] = row
    end
    rows[#rows + 1] = { mark = "→", text = VENDOR.name, sub = Places.ZoneName(VENDOR.map) .. " · pour les dépenser",
        click = function() Places.Waypoint(VENDOR.name, VENDOR.map, VENDOR.x, VENDOR.y) end,
        tip = function(tooltip)
            tooltip:SetText(VENDOR.name, 1, 1, 1)
            tooltip:AddLine("Clic : point de passage.", 0.6, 0.6, 0.6)
        end }
    return rows
end

function M:Render()
    local list = self:List()
    local have, cap = Wallet()
    local done, today = 0, 0
    for _, entry in ipairs(list) do
        if entry.state == "done" then done = done + 1 end
        today = today + entry.reals
    end
    local note = Countdown(SecondsToReset())
    if have and have >= cap then
        note = "plafond atteint : à dépenser avant d'en gagner d'autres"
    elseif today > 0 then
        note = ("%d aujourd'hui · %s"):format(today, note)
    end
    self.tracker:Show("réals de terremine", have and ("%d / %d"):format(have, cap) or "?", #list, done, note, Rows(list))
end

-- Reste-t-il quelque chose à faire aujourd'hui ?
function M:Pending()
    local have, cap = Wallet()
    if have and have >= cap then return false end
    for _, entry in ipairs(self:List()) do
        if entry.state ~= "done" then return true end
    end
    return false
end

-- Le cadre vient de lui-même en capitale, tant qu'il reste des donjons à faire et qu'on ne l'a pas fermé
-- depuis l'arrivée ; ailleurs, seulement si on l'a ouvert par /ljw reals.
function M:Refresh()
    if not (self.db.enabled and self.tracker) or self.unlocked then return end
    local ok, problem = pcall(function()
        self:Watch()
        local capital = InCapital()
        if not capital then self.dismissed = false end
        local auto = self.db.city and capital and not self.dismissed
            and (UnitLevel("player") or 0) >= MIN_LEVEL and self:Pending()
        self.auto = auto and true or false
        if self.db.open or auto then self:Render() else self.tracker:Hide() end
    end)
    if not ok then self.lastError = tostring(problem) end
end

function M:OnEvent()
    if self.soon then return end
    self.soon = true
    C_Timer.After(0.3, function()
        self.soon = false
        self:Refresh()
    end)
end

-- Position ----------------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.tracker then self.tracker:Place(x, y) end
end

M.mover = ns.NewMover("réals de Terremine", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(290, 150, self.db.x, self.db.y)
        self.tracker:Show("réals de terremine", "34 / 250", 5, 1, "7 aujourd'hui · remise à zéro dans 6 h 12", {
            { mark = "", text = "Un donjon à faire", sub = "à faire", gold = true },
            { mark = "…", text = "Un donjon commencé", sub = "5 réals aujourd'hui · boss de fin à faire" },
            { mark = "ok", text = "Un donjon fait", sub = "fait · 9 réals", dim = true } })
    else
        self.mover:Close()
        self:Refresh()
    end
end

ns.AddFrame({
    key = "reals", alias = "real", anchor = "haut du cadre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw reals          : ouvre ou ferme le cadre, où que l'on soit.
-- /ljw reals capitale : le cadre vient ou non de lui-même en capitale.
-- /ljw reals etat     : le compte du jour, dans le chat.
function M:Command(arg)
    if arg == "" then
        if self.auto and not self.db.open then
            self.dismissed = true -- affiché de lui-même : la commande le ferme
        else
            self.db.open = not self.db.open
            if self.db.open then self.dismissed = false end
        end
        ns.Print("réals : cadre " .. ((self.db.open or (self.auto and not self.dismissed)) and "ouvert." or "fermé."))
        return self:Refresh()
    elseif arg == "capitale" then
        self.db.city = not self.db.city
        ns.Print("réals : en zone de repos, le cadre " .. (self.db.city and "vient de lui-même tant qu'il reste des donjons à faire."
            or "ne vient plus de lui-même."))
        return self:Refresh()
    elseif arg ~= "etat" then
        return ns.Print("réals : /ljw reals [capitale | etat]")
    end
    local have, cap, name = Wallet()
    ns.Print(("réals : %s, %s."):format(name or "Réal de Terremine terni",
        have and ("%d / %d"):format(have, cap) or "quantité illisible"))
    for _, entry in ipairs(self:List()) do
        local state = entry.state == "done" and "fait" or (entry.state == "partial" and "commencé" or "à faire")
        print(("  %s : %s, %d réals sur %d boss, boss de fin %d / %d"):format(entry.name, state, entry.reals,
            entry.bosses, entry.done, entry.finals))
    end
    print(("  %s ; en zone de repos : %s ; ici : %s"):format(Countdown(SecondsToReset()),
        self.db.city and "le cadre vient de lui-même" or "le cadre ne vient pas",
        InCapital() and "zone de repos" or "hors zone de repos"))
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    reals = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED_INDOORS",
    "CURRENCY_DISPLAY_UPDATE", "CHAT_MSG_CURRENCY", "PLAYER_LEVEL_UP" }

function M:OnEnable()
    if not self.tracker then
        self.tracker = Places.NewTracker(function()
            -- Fermé par sa croix : jusqu'à ce qu'on le rouvre, ou jusqu'à la prochaine arrivée en capitale.
            M.db.open = false
            M.dismissed = true
        end, function(x, y) M:MoveTo(x, y) end)
        self.tracker:Place(self.db.x, self.db.y)
    end
    for _, event in ipairs(EVENTS) do
        if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then
            self:RegisterEvent(event)
        end
    end
    -- Le compte à rebours avance, et la remise à zéro quotidienne tombe sans événement.
    if not self.beat then
        self.beat = ns.Ticker("Reals : battement MINUTE", MINUTE, function()
            if M.tracker and M.tracker:IsShown() then M:Refresh() end
        end)
    end
    self:OnEvent()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.beat then
        self.beat:Cancel()
        self.beat = nil
    end
    self.unlocked = false
    self.mover:Close()
    if self.tracker then self.tracker:Hide() end
end
