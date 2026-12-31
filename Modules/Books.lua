-- Books.lua : les livres de bibliothèque de WoW Forever. Où ils se trouvent, lesquels restent à trouver,
-- à qui les rendre, et l'avancée vers les quatre récompenses.
--
-- Repris de NaowhForever_Discovery (Library.lua, Nearby.lua, BookPins, BookTracker) le 2026-11-29, à la
-- demande de LJ, qui supprime cet addon. Rien n'est enregistré : tout se lit en direct dans le jeu.
--   * rendu  : la quête de remise du livre est terminée (C_QuestLog.IsQuestFlaggedCompleted) ;
--   * porté  : l'objet est dans les sacs, ou en banque d'après la dernière visite (C_Item.GetItemCount) ;
--   * sinon à trouver.
-- Quatre affichages : le suivi à l'écran dans une zone qui a encore des livres, les épingles sur la carte,
-- l'alerte de proximité (son et ligne de chat), et la liste complète (/ljw livres).
local _, ns = ...

local Style, Places = ns.Style, ns.Places

local M = ns:NewModule("Books", {
    x = 420, y = 120, -- du centre de l'écran au milieu du bord haut du suivi
    open = false,     -- suivi ouvert : seulement à la demande, et jusqu'à ce qu'on le ferme
    pins = true,      -- épingles sur la carte
    alert = true,     -- son et ligne de chat à l'approche d'un livre
    range = 40,       -- portée de l'alerte, en mètres
})

local CYAN, NEUTRAL = Style.GOOD, Style.NEUTRAL
local ACCENT = Style.ACCENT -- dans la fenêtre : l'or avec les cadres peints, sinon le cyan
local GREY, GOLD, GREEN, RED = { 0.56, 0.6, 0.63 }, { 1, 0.82, 0.29 }, { 0.3, 0.95, 0.45 }, { 1, 0.44, 0.44 }
local BOOK_ICON, HAND_IN_ICON = "Interface\\Icons\\INV_Misc_Book_11", "Interface\\Icons\\INV_Misc_Book_07"
local REFRESH_DELAY = 0.2
local REARM = 1.5 -- l'alerte d'un livre se réarme au-delà de la portée multipliée par ceci
local TURN_IN_LABEL = { librarian = "bibliothécaire", trainer = "maître des mages" }

-- Règles ------------------------------------------------------------------------------------------

local requested = {} -- objets dont le nom a été demandé au jeu

local function Name(book)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(book.item)
    if name then return name end
    if not requested[book.item] and C_Item.RequestLoadItemDataByID then
        requested[book.item] = true
        C_Item.RequestLoadItemDataByID(book.item)
    end
    return book.name
end

local function Icon(book)
    return (C_Item.GetItemIconByID and C_Item.GetItemIconByID(book.item)) or BOOK_ICON
end

local function ForMe(book)
    return not book.missing and (book.side == "B" or book.side == Places.Side())
end

local function Done(book)
    return C_QuestLog.IsQuestFlaggedCompleted(book.quest) and true or false
end

-- "bags", "bank", ou nil.
local function Stored(book)
    if (C_Item.GetItemCount(book.item) or 0) > 0 then return "bags" end
    if (C_Item.GetItemCount(book.item, true) or 0) > 0 then return "bank" end
    return nil
end

-- "done", "bags", "bank" ou "find".
local function State(book)
    if Done(book) then return "done" end
    return Stored(book) or "find"
end

local function TurnIn(kind)
    local who = ns.LibraryTurnIns[kind or "librarian"]
    return who and who[Places.Side()]
end

local function Progress()
    local done, total = 0, 0
    for _, book in ipairs(ns.LibraryBooks) do
        if ForMe(book) then
            total = total + 1
            if Done(book) then done = done + 1 end
        end
    end
    return done, total
end

local function NextGoal()
    for _, goal in ipairs(ns.LibraryGoals) do
        if not C_QuestLog.IsQuestFlaggedCompleted(goal.quest) then return goal end
    end
end

-- "claimed", "ahead" (pas assez de livres), "level" (niveau trop bas) ou "ready".
local function GoalState(goal, done)
    if C_QuestLog.IsQuestFlaggedCompleted(goal.quest) then return "claimed" end
    if done < goal.books then return "ahead" end
    if goal.level and UnitLevel("player") < goal.level then return "level" end
    return "ready"
end

local function Where(spot)
    return spot[4] or ("%.1f %.1f"):format(spot[2], spot[3])
end

local function Go(book, spot)
    Places.Waypoint(Name(book), spot[1], spot[2], spot[3])
end

-- Les emplacements, sur la carte `mapID`, de mes livres dans l'état `wanted` ("find" ou "done").
local function OnMap(mapID, wanted)
    local list = {}
    for _, book in ipairs(ns.LibraryBooks) do
        if ForMe(book) and (State(book) == wanted) then
            for _, spot in ipairs(book.spots) do
                if spot[1] == mapID then list[#list + 1] = { book = book, spot = spot } end
            end
        end
    end
    return list
end

-- Livres portés, par destinataire et par rangement : { [kind] = { bags = n, bank = n } }.
local function Carried()
    local carried, any = {}, false
    for _, book in ipairs(ns.LibraryBooks) do
        if ForMe(book) and not Done(book) then
            local stored = Stored(book)
            if stored then
                local kind = book.turnIn or "librarian"
                carried[kind] = carried[kind] or { bags = 0, bank = 0 }
                carried[kind][stored] = carried[kind][stored] + 1
                any = true
            end
        end
    end
    return carried, any
end

local function CountText(count)
    return count == 1 and "1 livre" or (count .. " livres")
end

-- Suivi à l'écran -------------------------------------------------------------------------------------

local function BookTip(book, spot)
    return function(tooltip)
        tooltip:SetText(Name(book), 1, 1, 1)
        tooltip:AddLine(("%s, %s (%.1f %.1f)"):format(Places.ZoneName(spot[1]), Where(spot), spot[2], spot[3]), CYAN[1], CYAN[2], CYAN[3])
        if spot[5] then tooltip:AddLine(spot[5], 0.85, 0.85, 0.85, true) end
        local who = TurnIn(book.turnIn)
        if who then tooltip:AddLine(("À rendre à %s, %s"):format(who.name, who.place), 0.55, 0.75, 1, true) end
        tooltip:AddLine("Clic : point de passage.", 0.6, 0.6, 0.6)
    end
end

function M:RenderTracker(zone)
    local done, total = Progress()
    local goal = NextGoal()
    local target, note = total, ("%d livres rendus sur %d"):format(done, total)
    if goal then
        target = goal.books
        local state = GoalState(goal, done)
        local who = TurnIn(goal.turnIn)
        if state == "ahead" then
            note = ("encore %d avant « %s »"):format(goal.books - done, goal.name)
        elseif state == "level" then
            note = ("« %s » : assez de livres, au niveau %d"):format(goal.name, goal.level)
        else
            note = ("« %s » à réclamer auprès de %s"):format(goal.name, who and who.name or "?")
        end
    end

    local rows = {}
    for kind, counts in pairs(Carried()) do
        local who = TurnIn(kind)
        for _, storage in ipairs({ "bags", "bank" }) do
            if counts[storage] > 0 and who then
                rows[#rows + 1] = { mark = "!", gold = true,
                    text = ("%s dans %s"):format(CountText(counts[storage]), storage == "bags" and "tes sacs" or "ta banque"),
                    sub = ("à rendre à %s, %s"):format(who.name, who.place),
                    click = function() Places.Waypoint(who.name, who.map, who.x, who.y) end }
            end
        end
    end
    for _, entry in ipairs(OnMap(zone, "find")) do
        local book, spot = entry.book, entry.spot
        local sub = Where(spot) .. (spot[5] and (" · " .. spot[5]) or "")
        rows[#rows + 1] = { mark = tostring(book.tier), text = Name(book), sub = sub,
            click = function() Go(book, spot) end, tip = BookTip(book, spot) }
    end
    for _, entry in ipairs(OnMap(zone, "done")) do
        rows[#rows + 1] = { mark = "ok", text = Name(entry.book), dim = true }
    end
    if #rows == 0 then rows[1] = { mark = "-", text = "Aucun livre dans cette zone", dim = true } end
    self.tracker:Show("livres · " .. Places.ZoneName(zone):lower(), ("%d / %d"):format(done, target),
        math.min(target, 40), math.min(done, 40), note, rows)
end

-- Le suivi ne s'ouvre jamais de lui-même (demande de LJ, 2026-11-29, comme pour le sac de couchage) : on
-- l'ouvre par /ljw livres suivi ou par les réglages, et il reste ouvert jusqu'à ce qu'on le ferme, d'une
-- session à l'autre. Ouvert, il suit la zone où l'on se trouve.
function M:RefreshTracker()
    self.zone = Places.PlayerZone() -- sert aussi à l'alerte de proximité
    if not self.tracker then return end
    if self.unlocked then return end -- l'exemple reste affiché pendant le déplacement
    if self.db.open and self.zone then
        self:RenderTracker(self.zone)
    else
        self.tracker:Hide()
    end
end

-- Épingles ------------------------------------------------------------------------------------------

local function CollectPins(mapID)
    local list = {}
    if not (M.db and M.db.enabled and M.db.pins) then return list end
    for _, entry in ipairs(OnMap(mapID, "find")) do
        local book, spot = entry.book, entry.spot
        list[#list + 1] = { x = spot[2], y = spot[3], icon = Icon(book), tip = BookTip(book, spot),
            click = function() Go(book, spot) end }
    end
    for kind, counts in pairs(Carried()) do
        local who = TurnIn(kind)
        local count = counts.bags + counts.bank
        if who and who.map == mapID and count > 0 then
            list[#list + 1] = { x = who.x, y = who.y, icon = HAND_IN_ICON,
                tip = function(tooltip)
                    tooltip:SetText(who.name, 1, 1, 1)
                    tooltip:AddLine(count == 1 and "Prend le livre que tu portes." or ("Prend les %d livres que tu portes."):format(count), 0.55, 0.75, 1)
                    tooltip:AddLine("Clic : point de passage.", 0.6, 0.6, 0.6)
                end,
                click = function() Places.Waypoint(who.name, who.map, who.x, who.y) end }
        end
    end
    return list
end

-- Alerte de proximité ---------------------------------------------------------------------------------
-- Hors instance, vérifiée une fois par seconde, seulement pendant que l'on se déplace.

local targets = {} -- livres à trouver dans la zone : { book, spot, x, y (position dans le monde) }
local alerted = {} -- [quête du livre] = vrai tant que l'on n'est pas reparti
local ticker

local function WorldPosition(zone, x, y)
    local _, position = C_Map.GetWorldPosFromMapPos(zone, CreateVector2D(x, y))
    if not position then return nil end
    return position:GetXY()
end

local function CheckNearby()
    if #targets == 0 then return end
    local zone = M.zone
    local spot = zone and C_Map.GetPlayerMapPosition(zone, "player")
    if not spot then return end
    local mapX, mapY = spot:GetXY()
    local x, y = WorldPosition(zone, mapX, mapY)
    if not x then return end
    local range = M.db.range
    for _, target in ipairs(targets) do
        local distance = math.sqrt((target.x - x) ^ 2 + (target.y - y) ^ 2)
        local quest = target.book.quest
        if distance <= range and not alerted[quest] then
            alerted[quest] = true
            if PlaySound and SOUNDKIT and SOUNDKIT.MAP_PING then PlaySound(SOUNDKIT.MAP_PING, "Master") end
            ns.Print(("livre de bibliothèque à proximité : %s, à %d m (%s)."):format(Name(target.book), math.floor(distance + 0.5), Where(target.spot)))
        elseif distance > range * REARM then
            alerted[quest] = nil
        end
    end
end

local function StopTicker()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function M:RefreshNearby()
    wipe(targets)
    local zone = self.zone
    if self.db.alert and zone and not IsInInstance() then
        for _, entry in ipairs(OnMap(zone, "find")) do
            local ok, x, y = pcall(WorldPosition, zone, entry.spot[2] / 100, entry.spot[3] / 100)
            if ok and x then targets[#targets + 1] = { book = entry.book, spot = entry.spot, x = x, y = y } end
        end
    end
    if #targets == 0 then StopTicker() end
end

function M:OnMoving(moving)
    if moving and #targets > 0 then
        if not ticker then ticker = ns.Ticker("Books : battement 1", 1, function() pcall(CheckNearby) end) end
    else
        StopTicker()
        pcall(CheckNearby)
    end
end

-- Liste complète ------------------------------------------------------------------------------------

local WINDOW_NAME = "LJWBooksWindow"
local WIDTH, HEIGHT, PAD = 640, 540, Style.WINDOW_PAD
local LIST_TOP, LINE, VISIBLE = 152, 20, 18
local STATE_TEXT = { done = "rendu", bags = "dans les sacs", bank = "en banque", find = "à trouver" }
local STATE_COLOR = { done = GREY, bags = GOLD, bank = GOLD, find = RED }
local GOAL_TEXT = { claimed = "réclamée", ahead = "encore %d", level = "au niveau %d", ready = "prête" }

function M:BuildWindow()
    local window, subtitle = Style.Window(WINDOW_NAME, "Livres de bibliothèque", WIDTH, HEIGHT)
    self.subtitle = subtitle
    self.goalLines = {}
    for index = 1, #ns.LibraryGoals do
        local line = Style.Label(window, false, 12)
        line:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -(58 + (index - 1) * 18))
        line:SetWidth(WIDTH - 2 * PAD)
        self.goalLines[index] = line
    end
    local rule = Style.Fill(window, "ARTWORK", 1, 1, 1, 0.1)
    rule:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -(LIST_TOP - 8))
    rule:SetPoint("TOPRIGHT", window, "TOPRIGHT", -PAD, -(LIST_TOP - 8))
    rule:SetHeight(1)

    self.lines = {}
    for index = 1, VISIBLE do
        local row = CreateFrame("Button", nil, window)
        row:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -(LIST_TOP + (index - 1) * LINE))
        row:SetSize(WIDTH - 2 * PAD - 12, LINE)
        Style.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.05):SetAllPoints()
        row.tier = Style.Label(row, true, 11, "RIGHT")
        row.tier:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.tier:SetWidth(22)
        row.name = Style.Label(row, false, 12)
        row.name:SetPoint("LEFT", row, "LEFT", 30, 0)
        row.name:SetWidth(280)
        row.place = Style.Label(row, false, 11)
        row.place:SetPoint("LEFT", row, "LEFT", 318, 0)
        row.place:SetWidth(180)
        row.state = Style.Label(row, false, 11, "RIGHT")
        row.state:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        row.state:SetWidth(90)
        row:SetScript("OnClick", function(self)
            if self.item and self.item.book then Go(self.item.book, self.item.spot) end
        end)
        row:SetScript("OnEnter", function(self)
            if not (self.item and self.item.book) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            BookTip(self.item.book, self.item.spot)(GameTooltip)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.lines[index] = row
    end

    local bar = CreateFrame("Slider", nil, window)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(4)
    bar:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -LIST_TOP)
    bar:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -6, PAD)
    Style.Fill(bar, "BACKGROUND", 1, 1, 1, 0.06):SetAllPoints()
    local thumb = Style.Fill(bar, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    thumb:SetSize(4, 40)
    bar:SetThumbTexture(thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    if bar.SetObeyStepOnDrag then bar:SetObeyStepOnDrag(true) end
    bar:SetValue(0)
    bar:SetScript("OnValueChanged", function(_, value)
        local offset = math.floor(value + 0.5)
        if offset ~= M.offset then
            M.offset = offset
            M:DrawList()
        end
    end)
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * 3) end)
    window:Hide()
    self.window, self.bar, self.offset = window, bar, 0
end

function M:DrawList()
    for index, row in ipairs(self.lines) do
        local item = self.items[index + self.offset]
        row.item = item
        row:SetShown(item ~= nil)
        if item and item.zone then
            row.tier:SetText("")
            row.name:SetText(Style.Spaced(item.zone:lower()))
            row.name:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
            row.place:SetText("")
            row.state:SetText("")
        elseif item then
            local state = State(item.book)
            local color = STATE_COLOR[state]
            row.tier:SetText(tostring(item.book.tier))
            row.tier:SetTextColor(GREY[1], GREY[2], GREY[3])
            row.name:SetText(Name(item.book))
            row.name:SetTextColor(unpack(state == "done" and GREY or NEUTRAL))
            row.place:SetText(Where(item.spot))
            row.place:SetTextColor(GREY[1], GREY[2], GREY[3])
            row.state:SetText(STATE_TEXT[state])
            row.state:SetTextColor(color[1], color[2], color[3])
        end
    end
end

function M:RefreshWindow()
    if not (self.window and self.window:IsShown()) then return end
    local done, total = Progress()
    local who = TurnIn("librarian")
    self.subtitle:SetText(("%d rendus sur %d · à remettre à %s, %s · un clic pose un point de passage"):format(
        done, total, who and who.name or "?", who and who.place or "?"))
    for index, goal in ipairs(ns.LibraryGoals) do
        local state = GoalState(goal, done)
        local label = GOAL_TEXT[state]:format(state == "ahead" and (goal.books - done) or (goal.level or 0))
        local rewards = {}
        for _, id in ipairs(goal.rewards) do
            rewards[#rewards + 1] = (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or ("objet " .. id)
        end
        local line = self.goalLines[index]
        line:SetText(("%d livres%s · %s · %s · %s"):format(goal.books, goal.reported and " (non confirmé)" or "", goal.name,
            label, table.concat(rewards, " ou ")))
        line:SetTextColor(unpack(state == "claimed" and GREY or (state == "ready" and GREEN or NEUTRAL)))
    end

    -- Les livres par zone, dans l'ordre des données ; un livre à deux emplacements paraît deux fois.
    local items, zones, byZone = {}, {}, {}
    for _, book in ipairs(ns.LibraryBooks) do
        if ForMe(book) then
            for _, spot in ipairs(book.spots) do
                if not byZone[spot[1]] then
                    byZone[spot[1]] = {}
                    zones[#zones + 1] = spot[1]
                end
                table.insert(byZone[spot[1]], { book = book, spot = spot })
            end
        end
    end
    for _, zone in ipairs(zones) do
        items[#items + 1] = { zone = Places.ZoneName(zone) }
        for _, entry in ipairs(byZone[zone]) do items[#items + 1] = entry end
    end
    self.items = items
    local last = math.max(0, #items - VISIBLE)
    self.bar:SetMinMaxValues(0, last)
    self.bar:SetShown(last > 0)
    self.offset = math.min(self.offset, last)
    self:DrawList()
end

function M:ToggleWindow()
    if not self.window then self:BuildWindow() end
    if self.window:IsShown() then
        self.window:Hide()
    else
        self.window:Show()
        self:RefreshWindow()
    end
end

-- Rafraîchissement ------------------------------------------------------------------------------------

function M:Refresh()
    if not self.db.enabled then return end
    local ok, problem = pcall(function()
        self:RefreshTracker()
        self:RefreshNearby()
        self:RefreshWindow()
        Places.RefreshPins()
    end)
    if not ok then self.lastError = tostring(problem) end
end

function M:RefreshSoon()
    if self.soon then return end
    self.soon = true
    C_Timer.After(REFRESH_DELAY, function()
        self.soon = false
        self:Refresh()
    end)
end

function M:OnEvent(event)
    if event == "PLAYER_STARTED_MOVING" then return self:OnMoving(true) end
    if event == "PLAYER_STOPPED_MOVING" then return self:OnMoving(false) end
    self:RefreshSoon()
end

-- Position ----------------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.tracker then self.tracker:Place(x, y) end
end

M.mover = ns.NewMover("livres de bibliothèque", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(290, 150, self.db.x, self.db.y)
        self.tracker:Show("livres · exemple", "12 / 20", 20, 12, "encore 8 avant « Mécène de la bibliothèque »", {
            { mark = "!", gold = true, text = "2 livres dans tes sacs", sub = "à rendre au bibliothécaire" },
            { mark = "20", text = "Un livre à trouver", sub = "son lieu · l'indication pour l'atteindre" } })
    else
        self.mover:Close()
        self:RefreshTracker()
    end
end

ns.AddFrame({
    key = "livres", alias = "books", anchor = "haut du suivi", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

local TOGGLES = { suivi = { "open", "le suivi à l'écran ouvert" }, epingles = { "pins", "les épingles sur la carte" },
    alerte = { "alert", "l'alerte de proximité" } }

-- /ljw livres             : la liste complète.
-- /ljw livres suivi | epingles | alerte : montre ou cache chacun.
-- /ljw livres portee <n>  : portée de l'alerte, de 10 à 100 mètres.
-- /ljw livres etat        : où en est le module.
function M:Command(arg)
    local toggle = TOGGLES[arg]
    if toggle then
        self.db[toggle[1]] = not self.db[toggle[1]]
        ns.Print(("livres : %s, %s."):format(toggle[2], self.db[toggle[1]] and "oui" or "non"))
        return self:Refresh()
    end
    local range = arg:match("^portee%s+(%d+)$")
    if range then
        self.db.range = math.max(10, math.min(100, tonumber(range)))
        return ns.Print(("livres : alerte à moins de %d m."):format(self.db.range))
    end
    if arg == "etat" then
        local done, total = Progress()
        ns.Print(("livres de bibliothèque : %d rendus sur %d"):format(done, total))
        print(("  zone : %s, %d livres à y trouver, %d surveillés par l'alerte"):format(Places.ZoneName(self.zone),
            self.zone and #OnMap(self.zone, "find") or 0, #targets))
        print(("  suivi %s, épingles %s, alerte %s à %d m"):format(self.db.open and "ouvert" or "fermé",
            self.db.pins and "oui" or "non", self.db.alert and "oui" or "non", self.db.range))
        if self.lastError then print("  dernière erreur : " .. self.lastError) end
        if Places.PinsError() then print("  dernière erreur d'épingles : " .. Places.PinsError()) end
        return
    end
    if arg ~= "" then return ns.Print("livres : /ljw livres [suivi | epingles | alerte | portee <10-100> | etat]") end
    self:ToggleWindow()
end

M.commands = {
    livres = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN",
    "PLAYERBANKSLOTS_CHANGED", "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING" }

function M:OnEnable()
    if not self.tracker then
        self.tracker = Places.NewTracker(function()
            M.db.open = false -- fermé par sa croix : jusqu'à ce qu'on le rouvre
        end, function(x, y) M:MoveTo(x, y) end)
        self.tracker:Place(self.db.x, self.db.y)
        Places.AddPins(CollectPins)
    end
    for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
    self:RefreshSoon()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.unlocked = false
    self.mover:Close()
    StopTicker()
    wipe(targets)
    if self.tracker then self.tracker:Hide() end
    if self.window then self.window:Hide() end
    Places.RefreshPins()
end
