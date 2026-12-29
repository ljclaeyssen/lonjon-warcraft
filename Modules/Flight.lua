-- Flight.lua : le minuteur de vol, au format des autres affichages.
--
--   prochain arrêt · thelsamar · 0:42    absent sur un vol direct
--               2:34                     temps restant pour tout le trajet
--      ━━━━ ━━━─ ───── ────             un segment par étape, large comme sa durée
--          f o r g e f e r               destination
--           [ atterrir ]                 seulement s'il reste un arrêt avant l'arrivée
--
-- Variante « A, segments » de la maquette choisie par LJ le 2026-11-29. La façon de suivre un vol vient
-- de NaowhForever (NaowhForever_QoL/Travel/Flight.lua) :
--   * le départ : le jeu appelle TakeTaxiNode(emplacement), que l'on écoute sans y toucher ; le vol
--     commence quand UnitOnTaxi("player") devient vrai et finit quand il retombe ;
--   * la durée : longueur de chaque étape (Data/Flights.lua) divisée par la vitesse de vol, puis, dès
--     que le trajet a été fait une fois, sa durée réelle, gardée dans les réglages ;
--   * atterrir plus tôt : TaxiRequestEarlyLanding(), le trajet affiché s'arrête alors au prochain arrêt.
-- S'y ajoute la durée du vol dans l'infobulle des destinations, chez le maître de vol.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Flight", {
    x = 0, y = 250,    -- du centre de l'écran au milieu du bord haut du cadre
    landButton = true, -- bouton « atterrir » sous le minuteur
    mapTime = true,    -- durée du vol dans l'infobulle des destinations
    times = {},        -- durées apprises, en secondes à la vitesse de base : ["départ|arrivée"] = durée
})

local WIDTH, BAR_HEIGHT, GAP = 260, 3, 3
local SIZES = { top = 13, main = 32, label = 11, rule = WIDTH }
local HEIGHT = Style.FaceHeight(SIZES)
local DIM_ALPHA = 0.16                               -- étapes pas encore volées
local BUTTON_WIDTH, BUTTON_HEIGHT, BUTTON_GAP = 96, 18, 8
local BUTTON_USED_ALPHA = 0.4
local FLIGHT_SPEED, HYJAL_SPEED = 30.4, 50           -- mètres par seconde
local ROUTE_KEY = 10000                              -- clé d'une étape : départ * ROUTE_KEY + arrivée
local HYJAL_ROUTES = { [5593242] = true, [32420559] = true, [523242] = true, [32420052] = true,
    [533242] = true, [32420053] = true }
local LEGACY_TREE, FREQUENT_FLIER_NODE, FREQUENT_FLIER_SPEED = 1188, 110300, 1.2
local MIN_LEARNED, MIN_LEARNED_SHARE = 10, 0.5       -- un vol trop court, ou bien plus court que prévu, n'apprend rien
local BOARD_WAIT, POLL_EVERY, END_HOLD = 10, 0.5, 1
local KEY_JOIN = "|"
local TEXT_NEXT, TEXT_LAST, TEXT_FLYING = "prochain arrêt · %s · %s", "dernière étape", "en vol"
local TEXT_LAND, TEXT_MAP = "atterrir", "Durée du vol"
local SAMPLE = { sample = true, elapsed = 66, known = 190, points = {
    { name = "Austrivage", at = 0 }, { name = "Refuge de l'Ornière", at = 50 },
    { name = "Port de Menethil", at = 95 }, { name = "Thelsamar", at = 150 }, { name = "Forgefer", at = 190 } } }
local TEST = { known = 30, points = { { name = "Départ d'essai", at = 0 }, { name = "Premier arrêt", at = 8 },
    { name = "Deuxième arrêt", at = 15 }, { name = "Troisième arrêt", at = 24 }, { name = "Arrivée d'essai", at = 30 } } }

local flight  -- le vol en cours : { from, to, start, points, known, estimate, early, test }
local pending -- un départ demandé, en attente du décollage
local poll

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- `up` : temps qui s'écoule (arrondi vers le bas) ; sinon temps restant (arrondi vers le haut).
local function Clock(seconds, up)
    seconds = math.max(0, up and math.floor(seconds) or math.ceil(seconds))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

-- « Forgefer, Dun Morogh » : seul le nom du lieu est gardé.
local function Short(name)
    return name and (name:match("^[^,]+") or name) or nil
end

-- Trajet --------------------------------------------------------------------------------

-- Le talent « Frequent Flier » accélère les vols.
local function SpeedMultiplier()
    if not (C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetNodeInfo) then return 1 end
    local ok, node = pcall(function()
        local config = C_Traits.GetConfigIDByTreeID(LEGACY_TREE)
        return config and C_Traits.GetNodeInfo(config, FREQUENT_FLIER_NODE)
    end)
    if ok and type(node) == "table" and type(node.activeRank) == "number" and not Secret(node.activeRank)
        and node.activeRank > 0 then
        return FREQUENT_FLIER_SPEED
    end
    return 1
end

local function RouteKey(from, to)
    if from and to then return from .. KEY_JOIN .. to end
end

-- Les durées que NaowhForever a apprises avant nous (mêmes clés, même unité) sont recopiées une fois
-- dans nos réglages, tant qu'il est encore installé : LJ le supprime, et ses vols ne doivent pas être
-- à réapprendre. Les trajets que nous connaissons déjà gardent notre durée.
local function ImportNaowhTimes()
    if M.db.importedNaowh then return end
    local naowh = _G.NaowhForever
    if not (naowh and type(naowh.AccountSettings) == "function") then return end
    local ok, account = pcall(naowh.AccountSettings)
    local times = ok and type(account) == "table" and account.flightBaseTimes
    if type(times) ~= "table" then return end
    local count = 0
    for key, seconds in pairs(times) do
        if type(key) == "string" and type(seconds) == "number" and M.db.times[key] == nil then
            M.db.times[key] = seconds
            count = count + 1
        end
    end
    M.db.importedNaowh = true
    ns.Print(("vol : %d durées de trajet reprises de NaowhForever."):format(count))
end

-- Durée apprise d'un trajet, à la vitesse actuelle. Écartée si elle est bien plus courte que
-- l'estimation : le vol qui l'a donnée avait dû être écourté.
local function Learned(from, to, estimate)
    local key = RouteKey(from, to)
    if not key then return nil end
    local seconds = M.db.times[key]
    if type(seconds) ~= "number" then return nil end
    seconds = seconds / SpeedMultiplier()
    if estimate and seconds < estimate * MIN_LEARNED_SHARE then return nil end
    return seconds
end

local function CurrentNodeName()
    for index = 1, NumTaxiNodes() do
        if TaxiNodeGetType(index) == "CURRENT" then return TaxiNodeName(index) end
    end
end

-- Les arrêts du trajet vers l'emplacement `slot` de la carte de vol, chacun avec le moment où on
-- l'atteint (nil dès qu'une étape n'est pas dans la table), et la durée totale estimée, ou nil.
local function Route(slot)
    local nodeAt = {}
    local mapID = GetTaxiMapID and GetTaxiMapID()
    local nodes = mapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and C_TaxiMap.GetAllTaxiNodes(mapID)
    for _, node in ipairs(nodes or {}) do nodeAt[node.slotIndex] = node.nodeID end

    local first = TaxiGetNodeSlot(slot, 1, true)
    local from, to = nodeAt[first], nodeAt[TaxiGetNodeSlot(slot, 1, false)]
    local hyjal = from and to and HYJAL_ROUTES[from * ROUTE_KEY + to]
    local speed = (hyjal and HYJAL_SPEED or FLIGHT_SPEED) * SpeedMultiplier()
    local stops = { { name = TaxiNodeName(first), at = 0 } }
    local seconds = 0
    for hop = 1, GetNumRoutes(slot) do
        local stopSlot = TaxiGetNodeSlot(slot, hop, false)
        local a, b = nodeAt[TaxiGetNodeSlot(slot, hop, true)], nodeAt[stopSlot]
        local length = a and b and ns.FlightRoutes[a * ROUTE_KEY + b]
        seconds = seconds and length and seconds + length / speed or nil
        stops[hop + 1] = { name = TaxiNodeName(stopSlot), at = seconds }
    end
    local total = stops[#stops].at
    return stops, total and total > 0 and total or nil
end

-- Affichage -----------------------------------------------------------------------------

local function Edge(owner, r, g, b, a)
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local line = Style.Fill(owner, "BORDER", r, g, b, a)
        local flat = side == "TOP" or side == "BOTTOM"
        line:SetPoint(flat and side .. "LEFT" or "TOP" .. side)
        line:SetPoint(flat and side .. "RIGHT" or "BOTTOM" .. side)
        if flat then line:SetHeight(1) else line:SetWidth(1) end
    end
end

local Retarget -- défini plus bas

function M:BuildButton(view)
    local r, g, b = unpack(Style.GOOD)
    local button = CreateFrame("Button", nil, view)
    button:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
    button:SetPoint("TOP", view, "BOTTOM", 0, -BUTTON_GAP)
    local panel = Style.PANEL
    Style.Fill(button, "BACKGROUND", panel[1], panel[2], panel[3], 0.75):SetAllPoints()
    Edge(button, r, g, b, 0.45)
    local glow = Style.Fill(button, "HIGHLIGHT", r, g, b, 0.14)
    glow:SetAllPoints()
    local text = Style.Label(button, false, 12, "CENTER")
    text:SetPoint("CENTER", 0, 0)
    text:SetTextColor(r, g, b)
    text:SetText(TEXT_LAND)
    button:SetScript("OnClick", function()
        if not flight or flight.early then return end
        if flight.test then return Retarget() end -- le vol d'essai fait comme si
        if TaxiRequestEarlyLanding then TaxiRequestEarlyLanding() end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Atterrir au prochain arrêt", r, g, b)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()
    return button
end

function M:Build()
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(WIDTH, HEIGHT)
    view:SetFrameStrata("HIGH")
    view:Hide()
    local face = Style.Face(view, view, SIZES)
    face.rule:Hide() -- les segments prennent la place du trait
    local bar = CreateFrame("Frame", nil, view)
    bar:SetSize(WIDTH, BAR_HEIGHT)
    bar:SetPoint("CENTER", face.rule, "CENTER", 0, 0)
    ns.OnUpdate(view, "Flight : image", function()
        if flight then M:Render() end
    end)
    self.view, self.face, self.bar, self.tracks, self.fills = view, face, bar, {}, {}
    self.button = self:BuildButton(view)
    self:Place()
end

function M:Place()
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Découpe le trajet `shown` en étapes et dispose un segment par étape. Sans durée d'étapes, un seul
-- segment ; sans durée du tout, il reste éteint et le grand texte comptera le temps écoulé.
function M:Layout(shown)
    self.laidOut, shown.changed = shown, nil
    local points = shown.points
    local count = points and #points or 0
    local known = shown.known and shown.known > 0 and shown.known or nil
    local placed = known ~= nil and count >= 2
    for index = 2, placed and count or 0 do
        if not points[index].at then placed = false end
    end
    local legs = {}
    if placed then
        for index = 2, count do
            legs[#legs + 1] = { from = points[index - 1].at, to = points[index].at, name = Short(points[index].name) }
        end
    else
        legs[1] = { from = 0, to = known or 0 }
    end
    self.legs, self.known = legs, known
    -- Trajet aux arrêts inconnus : le bouton reste proposé, sauf sur un vol que l'on sait direct.
    self.landAlways = not placed and count ~= 2

    local color = known and Style.GOOD or Style.NEUTRAL
    Style.Paint(self.face, color)
    local usable = WIDTH - (#legs - 1) * GAP
    local x = 0
    for index = 1, math.max(#legs, #self.tracks) do
        local track, fill, leg = self.tracks[index], self.fills[index], legs[index]
        if leg and not track then
            track = self.bar:CreateTexture(nil, "BACKGROUND")
            track:SetColorTexture(1, 1, 1, DIM_ALPHA)
            fill = self.bar:CreateTexture(nil, "ARTWORK")
            self.tracks[index], self.fills[index] = track, fill
        end
        if track then
            track:SetShown(leg ~= nil)
            fill:Hide()
            if leg then
                leg.width = known and math.max(1, (leg.to - leg.from) / known * usable) or usable
                track:ClearAllPoints()
                track:SetPoint("LEFT", self.bar, "LEFT", x, 0)
                track:SetSize(leg.width, BAR_HEIGHT)
                fill:ClearAllPoints()
                fill:SetPoint("LEFT", self.bar, "LEFT", x, 0)
                fill:SetHeight(BAR_HEIGHT)
                fill:SetColorTexture(color[1], color[2], color[3], 1)
                x = x + leg.width + GAP
            end
        end
    end

    local to = Short(count >= 2 and points[count].name or shown.to)
    self.face.label:SetText(Style.Spaced((to or TEXT_FLYING):lower()))
    self.shownTop, self.shownMain = nil, nil
end

-- Le trajet `shown`, `elapsed` secondes après le décollage.
function M:Draw(shown, elapsed)
    if self.laidOut ~= shown or shown.changed then self:Layout(shown) end
    local legs, known = self.legs, self.known

    local nextLeg -- l'étape qui mène au prochain arrêt intermédiaire
    for index = 1, #legs - 1 do
        if legs[index].to > elapsed then
            nextLeg = legs[index]
            break
        end
    end
    local top = ""
    if #legs > 1 then
        top = nextLeg and TEXT_NEXT:format(nextLeg.name:lower(), Clock(nextLeg.to - elapsed)) or TEXT_LAST
    end
    if top ~= self.shownTop then
        self.shownTop = top
        self.face.top:SetText(top)
    end
    local main = known and Clock(known - elapsed) or Clock(elapsed, true)
    if main ~= self.shownMain then
        self.shownMain = main
        self.face.main:SetText(main)
    end

    for index, leg in ipairs(legs) do
        local length = leg.to - leg.from
        local share = 0
        if known then share = length > 0 and math.max(0, math.min(1, (elapsed - leg.from) / length)) or (elapsed >= leg.to and 1 or 0) end
        local fill = self.fills[index]
        fill:SetShown(share > 0)
        if share > 0 then fill:SetWidth(leg.width * share) end
    end

    local button = self.button
    local wanted = self.db.landButton and (self.landAlways or nextLeg ~= nil)
    if button:IsShown() ~= wanted then button:SetShown(wanted) end
    if wanted then
        local used = shown.early and true or false
        if button.used ~= used then
            button.used = used
            button:SetAlpha(used and BUTTON_USED_ALPHA or 1)
            button:EnableMouse(not used)
            if used and GameTooltip:IsOwned(button) then GameTooltip:Hide() end
        end
    end
    self.view:Show()
end

function M:Render()
    local elapsed = GetTime() - flight.start
    if flight.test and elapsed >= flight.known + END_HOLD then return self:Stop() end
    self:Draw(flight, flight.test and math.min(elapsed, flight.known) or elapsed)
end

-- Vol en cours --------------------------------------------------------------------------------

local function StopPoll()
    if poll then
        poll:Cancel()
        poll = nil
    end
end

function M:Stop()
    flight = nil
    if not pending then StopPoll() end
    if not self.view then return end
    if self.unlocked then
        self:Draw(SAMPLE, SAMPLE.elapsed)
    else
        self.view:Hide()
    end
end

-- `route` : ce que le départ a donné (nil quand on se connecte en plein vol : trajet inconnu).
function M:Board(route)
    pending = nil
    flight = { from = route and route.from, to = route and route.to, start = GetTime(),
        points = route and route.points, known = route and route.known, estimate = route and route.estimate }
    self.lastFlight = route and ("%s vers %s, %s"):format(tostring(route.from), tostring(route.to),
        route.known and Clock(route.known) or "durée inconnue") or "trajet inconnu (déjà en vol)"
    if not self.view then self:Build() end
    self:Render()
end

-- Atterrissage : la durée réelle du trajet est gardée pour la prochaine fois.
function M:Land()
    local elapsed = GetTime() - flight.start
    local key = RouteKey(flight.from, flight.to)
    local short = flight.estimate and elapsed < flight.estimate * MIN_LEARNED_SHARE
    if key and elapsed > MIN_LEARNED and not flight.early and not short then
        self.db.times[key] = math.floor(elapsed * SpeedMultiplier() + 0.5)
        self.lastFlight = (self.lastFlight or "") .. (", fait en %s (appris)"):format(Clock(elapsed, true))
    end
    self:Stop()
end

local function Tick()
    if flight and not flight.test then
        if not UnitOnTaxi("player") then M:Land() end
    elseif pending then
        if UnitOnTaxi("player") then
            M:Board(pending)
        elseif GetTime() - pending.at > BOARD_WAIT then
            pending = nil
            if not flight then StopPoll() end
        end
    else
        StopPoll()
    end
end

local function StartPoll()
    if not poll then poll = ns.Ticker("Flight : battement POLL_EVERY", POLL_EVERY, Tick) end
end

-- Le jeu vient de demander le vol vers l'emplacement `slot`.
local function OnTake(slot)
    if not (M.db and M.db.enabled) then return end
    local ok, points, estimate = pcall(Route, slot)
    if not ok then
        M.lastTake = "trajet illisible : " .. tostring(points)
        points, estimate = nil, nil
    end
    local okNames, from, to = pcall(function() return CurrentNodeName(), TaxiNodeName(slot) end)
    if not okNames then from, to = nil, nil end
    local learned = Learned(from, to, estimate)
    if learned and estimate and points then
        for _, stop in ipairs(points) do stop.at = stop.at * learned / estimate end
    end
    if points and #points < 2 then points = nil end
    pending = { from = from, to = to, points = points, known = learned or estimate, estimate = estimate, at = GetTime() }
    if ok then
        M.lastTake = ("%s vers %s : %s"):format(tostring(from), tostring(to), learned and ("appris, " .. Clock(learned))
            or estimate and ("estimé, " .. Clock(estimate)) or "durée inconnue")
    end
    StartPoll()
end

-- Atterrissage demandé au prochain arrêt (notre bouton ou celui du jeu) : le trajet s'y arrête.
function Retarget()
    if not flight or flight.early then return end
    flight.early = true
    local elapsed = GetTime() - flight.start
    local kept = {}
    for _, stop in ipairs(flight.points or {}) do
        kept[#kept + 1] = stop
        if stop.at and stop.at > elapsed then
            flight.points, flight.known = kept, stop.at
            break
        end
    end
    flight.changed = true
end

-- Carte de vol --------------------------------------------------------------------------

local function AddMapTime(slot)
    if not (M.db and M.db.enabled and M.db.mapTime) or type(slot) ~= "number" then return end
    local ok, seconds = pcall(function()
        if TaxiNodeGetType(slot) ~= "REACHABLE" then return nil end
        local _, estimate = Route(slot)
        return Learned(CurrentNodeName(), TaxiNodeName(slot), estimate) or estimate
    end)
    if not ok or not seconds then return end
    local r, g, b = unpack(Style.GOOD)
    GameTooltip:AddDoubleLine(TEXT_MAP, Clock(seconds), r, g, b, 1, 1, 1)
    GameTooltip:Show()
end

-- La grande carte de vol n'existe qu'une fois son addon chargé par le jeu.
function M:HookFlightMap()
    if self.flightMapHooked or type(FlightMap_FlightPointPinMixin) ~= "table"
        or type(FlightMap_FlightPointPinMixin.OnMouseEnter) ~= "function" then
        return
    end
    self.flightMapHooked = true
    self.frame:UnregisterEvent("ADDON_LOADED")
    hooksecurefunc(FlightMap_FlightPointPinMixin, "OnMouseEnter", function(pin)
        local data = pin.taxiNodeData
        if type(data) == "table" then AddMapTime(data.slotIndex) end
    end)
end

-- Position --------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.view then self:Place() end
end

M.mover = ns.NewMover("minuteur de vol", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if not self.view then self:Build() end
    if unlocked then
        self.mover:Open(WIDTH + 40, HEIGHT + BUTTON_GAP + BUTTON_HEIGHT + 16, self.db.x, self.db.y)
        if not flight then self:Draw(SAMPLE, SAMPLE.elapsed) end
    else
        self.mover:Close()
        if not flight then self.view:Hide() end
    end
end

ns.AddFrame({
    key = "vol", alias = "flight", anchor = "haut du cadre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

local function Count(list)
    local count = 0
    for _ in pairs(list or {}) do count = count + 1 end
    return count
end

-- /ljw vol test   : joue un vol d'essai de trente secondes, sans voler.
-- /ljw vol bouton : montre ou non le bouton « atterrir ».
-- /ljw vol carte  : montre ou non la durée du vol dans l'infobulle des destinations.
-- /ljw vol        : l'état du minuteur, pour comprendre ce qui s'est passé au dernier vol.
function M:Command(arg)
    if arg == "test" then
        if flight and not flight.test then return ns.Print("vol : un vrai vol est en cours, pas de vol d'essai.") end
        pending = nil
        flight = { test = true, start = GetTime(), known = TEST.known, points = TEST.points }
        if not self.view then self:Build() end
        return self:Render()
    elseif arg == "bouton" then
        self.db.landButton = not self.db.landButton
        return ns.Print("vol : le bouton « atterrir » est " .. (self.db.landButton and "affiché." or "caché."))
    elseif arg == "carte" then
        self.db.mapTime = not self.db.mapTime
        return ns.Print("vol : la durée dans l'infobulle des destinations est "
            .. (self.db.mapTime and "affichée." or "cachée."))
    end
    ns.Print("minuteur de vol (/ljw vol test | bouton | carte)")
    print(("  écoute des départs : %s ; atterrissage anticipé : %s"):format(self.takeHooked and "en place" or "PAS en place",
        self.landHooked and "en place" or "PAS en place"))
    print(("  carte de vol : petite carte %s, grande carte %s"):format(self.taxiHooked and "en place" or "absente",
        self.flightMapHooked and "en place" or "pas encore chargée"))
    print("  dernier départ demandé : " .. (self.lastTake or "aucun vu depuis le chargement"))
    print("  dernier vol : " .. (self.lastFlight or "aucun vu depuis le chargement"))
    print("  vol en cours : " .. (flight and (flight.test and "vol d'essai" or "oui") or pending and "décollage attendu" or "aucun"))
    print(("  trajets appris : %d (durées de NaowhForever %s)"):format(Count(self.db.times),
        self.db.importedNaowh and "reprises" or "pas reprises : il faut une connexion avec lui installé"))
    print(("  cadre : %s, x %d, y %d"):format(not self.view and "pas encore créé"
        or (self.view:IsShown() and "affiché" or "caché"), self.db.x, self.db.y))
    print(("  bouton « atterrir » : %s ; durée sur la carte : %s"):format(self.db.landButton and "affiché" or "caché",
        self.db.mapTime and "affichée" or "cachée"))
end

M.commands = {
    vol = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

-- Déjà en vol (connexion, /reload, module réactivé) : le trajet n'est pas connu, on compte le temps.
local function CatchFlight()
    if flight or pending or not (UnitOnTaxi and UnitOnTaxi("player")) then return end
    M:Board(nil)
    StartPoll()
end

function M:OnEvent(event)
    if event == "ADDON_LOADED" then return self:HookFlightMap() end
    -- Entrée en jeu : tous les addons sont chargés, NaowhForever compris s'il est encore là.
    pcall(ImportNaowhTimes)
    CatchFlight()
end

-- Les crochets ne se retirent pas : coupé, le module les ignore simplement.
function M:OnEnable()
    if not self.takeHooked and type(TakeTaxiNode) == "function" then
        self.takeHooked = true
        hooksecurefunc("TakeTaxiNode", OnTake)
    end
    if not self.landHooked and type(TaxiRequestEarlyLanding) == "function" then
        self.landHooked = true
        hooksecurefunc("TaxiRequestEarlyLanding", function()
            if M.db.enabled then Retarget() end
        end)
    end
    if not self.taxiHooked and type(TaxiNodeOnButtonEnter) == "function" then
        self.taxiHooked = true
        hooksecurefunc("TaxiNodeOnButtonEnter", function(button)
            if type(button) == "table" and button.GetID then AddMapTime(button:GetID()) end
        end)
    end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    if not self.flightMapHooked then self:RegisterEvent("ADDON_LOADED") end
    self:HookFlightMap()
    CatchFlight()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.unlocked = false
    self.mover:Close()
    pending = nil
    self:Stop()
end
