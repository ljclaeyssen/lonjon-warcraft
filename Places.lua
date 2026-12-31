-- Places.lua : ce que partagent les modules qui montrent des lieux (livres, sac de couchage) : la zone
-- du joueur, le point de passage, les épingles sur la carte du monde et le suivi à l'écran.
--
-- Épingles : NaowhForever passe par le système d'épingles de la carte du jeu, qui demande un gabarit en
-- XML et le contournement d'une fonction protégée en combat. Ici ce sont de simples cadres à nous, posés
-- sur le fond de la carte et replacés quand la carte ou son zoom change. Une épingle est une tuile sombre
-- à filet cyan portant une icône, et un numéro si on lui en donne un.
--
-- Point de passage : celui du jeu. Carte ouverte, il n'est posé qu'à sa fermeture (comme chez Naowh),
-- pour ne pas contaminer la carte.
local _, ns = ...

local Style = ns.Style

local Places = {}
ns.Places = Places

local CYAN, NEUTRAL, PANEL = Style.GOOD, Style.NEUTRAL, Style.PANEL
local GREY, GOLD = { 0.56, 0.6, 0.63 }, { 1, 0.82, 0.29 }
local ACCENT = Style.ACCENT -- la couleur d'accent des suivis : l'or avec les cadres peints, sinon le cyan

-- Zone et faction -----------------------------------------------------------------------------

function Places.Side()
    return UnitFactionGroup("player") == "Horde" and "H" or "A"
end

function Places.ZoneName(map)
    local info = map and C_Map.GetMapInfo(map)
    return info and info.name or "?"
end

-- La zone où se trouve le joueur : grottes et bâtiments comptent pour leur zone.
function Places.PlayerZone()
    local map = C_Map.GetBestMapForUnit("player")
    local zone = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    for _ = 1, 6 do
        local info = map and C_Map.GetMapInfo(map)
        if not info or not info.mapType or info.mapType <= zone or not info.parentMapID or info.parentMapID == 0 then
            return map
        end
        map = info.parentMapID
    end
    return map
end

-- Point de passage --------------------------------------------------------------------------------

local held -- point demandé carte ouverte, posé à sa fermeture
local mapHooked = false

local function Place(name, map, x, y)
    if not (C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
        return ns.Print("point de passage : ce client n'en a pas.")
    end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(map) then
        return ns.Print(("point de passage : impossible sur la carte de %s."):format(Places.ZoneName(map)))
    end
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    ns.Print(("point de passage : %s (%s, %.1f %.1f)."):format(name, Places.ZoneName(map), x, y))
end

local function PlaceSafely(name, map, x, y)
    local ok, problem = pcall(Place, name, map, x, y)
    if not ok then ns.Print("point de passage : échec (" .. tostring(problem) .. ").") end
end

-- `x`, `y` : en pour cent de la carte `map`.
function Places.Waypoint(name, map, x, y)
    local worldMap = _G.WorldMapFrame
    if worldMap and worldMap:IsShown() then
        held = { name, map, x, y }
        if not mapHooked then
            mapHooked = true
            worldMap:HookScript("OnHide", function()
                local waiting = held
                held = nil
                if waiting then C_Timer.After(0, function() PlaceSafely(unpack(waiting)) end) end
            end)
        end
        return ns.Print(("point de passage : %s, posé à la fermeture de la carte."):format(name))
    end
    PlaceSafely(name, map, x, y)
end

-- Épingles sur la carte du monde ----------------------------------------------------------------------
-- Chaque module enregistre une fonction `collect(mapID)` qui rend la liste de ses épingles pour cette
-- carte : { x, y (pour cent), icon, number, dim, tip = function(tooltip), click = function() }.

local PIN = 20             -- côté d'une épingle, en unités de la fenêtre de carte (elle ne grossit pas au zoom)
local PIN_LEVEL = 2200     -- au-dessus des épingles du jeu
local PIN_EVERY = 0.2
local layers, pins = {}, {} -- fonctions de collecte ; cadres d'épingles, réutilisés
local driver, pinsDirty, shownMap, shownScale, shownWidth
local pinsError

local function NewPin(canvas)
    local pin = CreateFrame("Button", nil, canvas)
    pin:SetSize(PIN, PIN)
    Style.Fill(pin, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.92):SetAllPoints()
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local edge = Style.Fill(pin, "OVERLAY", CYAN[1], CYAN[2], CYAN[3], 1)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
    end
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetPoint("TOPLEFT", 2, -2)
    pin.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pin.badge = Style.Fill(pin, "OVERLAY", CYAN[1], CYAN[2], CYAN[3], 1)
    pin.badge:SetSize(11, 11)
    pin.badge:SetPoint("CENTER", pin, "BOTTOMRIGHT", -1, 1)
    pin.number = pin:CreateFontString(nil, "OVERLAY", nil, 7)
    pin.number:SetFont(Style.BOLD, 9, "")
    pin.number:SetTextColor(0.03, 0.07, 0.1)
    pin.number:SetPoint("CENTER", pin.badge, "CENTER", 0, 0)
    pin:SetScript("OnEnter", function(self)
        if not (self.data and self.data.tip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.data.tip(GameTooltip)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pin:SetScript("OnClick", function(self)
        if self.data and self.data.click then self.data.click() end
    end)
    return pin
end

local function LayoutPins(worldMap, canvas, mapID)
    local used = 0
    local scale = canvas:GetScale()
    local width, height = canvas:GetSize()
    if not (mapID and scale and scale > 0 and width and width > 0) then return end
    local own = 1 / scale -- annule le zoom de la carte : l'épingle garde sa taille à l'écran
    for _, collect in ipairs(layers) do
        local ok, list = pcall(collect, mapID)
        if not ok then pinsError = tostring(list) end
        for _, data in ipairs(ok and list or {}) do
            used = used + 1
            local pin = pins[used]
            if not pin then
                pin = NewPin(canvas)
                pins[used] = pin
            end
            pin.data = data
            pin:SetFrameLevel(canvas:GetFrameLevel() + PIN_LEVEL)
            pin:SetScale(own)
            pin:ClearAllPoints()
            -- Les décalages se comptent dans l'échelle de l'épingle, d'où la division.
            pin:SetPoint("CENTER", canvas, "TOPLEFT", width * data.x / 100 / own, -height * data.y / 100 / own)
            pin.icon:SetTexture(data.icon or 134400)
            pin.badge:SetShown(data.number ~= nil)
            pin.number:SetText(data.number and tostring(data.number) or "")
            pin:SetAlpha(data.dim and 0.55 or 1)
            pin:Show()
        end
    end
    for index = used + 1, #pins do pins[index]:Hide() end
end

local function WatchMap()
    local worldMap = _G.WorldMapFrame
    if not (worldMap and worldMap:IsShown() and worldMap.GetCanvas and worldMap.GetMapID) then return end
    local canvas = worldMap:GetCanvas()
    if not canvas then return end
    local mapID, scale, width = worldMap:GetMapID(), canvas:GetScale(), canvas:GetWidth()
    if not pinsDirty and mapID == shownMap and scale == shownScale and width == shownWidth then return end
    pinsDirty, shownMap, shownScale, shownWidth = false, mapID, scale, width
    local ok, problem = pcall(LayoutPins, worldMap, canvas, mapID)
    if not ok then pinsError = tostring(problem) end
end

function Places.AddPins(collect)
    layers[#layers + 1] = collect
    if driver then return end
    driver = CreateFrame("Frame")
    local waited = 0
    ns.OnUpdate(driver, "Places : épingles de la carte", function(_, elapsed)
        waited = waited + elapsed
        if waited < PIN_EVERY then return end
        waited = 0
        WatchMap()
    end)
end

-- Les épingles sont à refaire (un livre ramassé, une étape franchie, un réglage changé).
function Places.RefreshPins()
    pinsDirty = true
end

function Places.PinsError()
    return pinsError
end

-- Suivi à l'écran ---------------------------------------------------------------------------------
-- Un cadre à notre style : titre espacé et compteur, segments, une note, des lignes cliquables. Il pend
-- du point (x, y) compté du centre de l'écran, comme les autres cadres déplaçables.
-- Ligne : { mark = texte de la pastille ("20", "3", "+" ...), text, sub, dim, gold, click, tip }.

-- Avec les cadres peints (Style.Dress, cadre « tracker » : acier bleui et or, choix de LJ du 2026-12-30),
-- le titre, le compteur et la croix montent dans la barre de titre, qui dépasse de TRACKER_RISE au-dessus
-- du cadre ; le reste garde sa place.
local TRACKER_WIDTH, TRACKER_PAD = 270, 10
local TRACKER_RISE = 16
local MAX_ROWS = 9
local MARK = 16

local Tracker = {}
Tracker.__index = Tracker

local function TrackerRow(tracker)
    local frame = tracker.frame
    local row = CreateFrame("Button", nil, frame)
    -- Une ligne capte la souris pour son clic : elle relaie le glisser au suivi.
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", tracker.startDrag)
    row:SetScript("OnDragStop", tracker.stopDrag)
    row.line = Style.Fill(row, "BACKGROUND", 1, 1, 1, 0.07)
    row.line:SetPoint("TOPLEFT")
    row.line:SetPoint("TOPRIGHT")
    row.line:SetHeight(1)
    Style.Fill(row, "HIGHLIGHT", 1, 1, 1, 0.05):SetAllPoints()
    row.box = CreateFrame("Frame", nil, row)
    row.box:SetSize(MARK, MARK)
    row.box:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -5)
    row.edges = {}
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local edge = Style.Fill(row.box, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 0.5)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
        row.edges[#row.edges + 1] = edge
    end
    row.mark = Style.Label(row.box, true, 10, "CENTER")
    row.mark:SetPoint("CENTER", 0, 0)
    local textWidth = TRACKER_WIDTH - 2 * TRACKER_PAD - MARK - 7
    row.text = Style.Label(row, false, 12)
    row.text:SetPoint("TOPLEFT", row, "TOPLEFT", MARK + 7, -5)
    row.text:SetWidth(textWidth)
    row.sub = Style.Label(row, false, 11)
    row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -1)
    row.sub:SetWidth(textWidth)
    row.sub:SetWordWrap(true)
    row.sub:SetJustifyV("TOP")
    row.sub:SetTextColor(GREY[1], GREY[2], GREY[3])
    row:SetScript("OnClick", function(self)
        if self.data and self.data.click then self.data.click() end
    end)
    row:SetScript("OnEnter", function(self)
        if not (self.data and self.data.tip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        self.data.tip(GameTooltip)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

-- `onClose` : appelé quand on ferme le suivi par sa croix.
-- `onMoved(x, y)` : appelé quand on a glissé le suivi à la souris ; à lui d'enregistrer la position.
-- Le suivi se glisse directement, sans passer par /ljw unlock (demande de LJ, 2026-11-29).
function Places.NewTracker(onClose, onMoved)
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(TRACKER_WIDTH, 60)
    frame:SetFrameStrata("LOW")
    frame:Hide()
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    local chrome = Style.Dress(frame, "tracker", TRACKER_RISE)
    local rise = chrome and TRACKER_RISE or 0 -- la position enregistrée est celle du haut visible
    local function StartDrag()
        frame:StartMoving()
    end
    local function StopDrag()
        frame:StopMovingOrSizing()
        local left = frame:GetCenter()
        local centerX, centerY = UIParent:GetCenter()
        local top = frame:GetTop()
        if onMoved and left and top and centerX then
            onMoved(math.floor(left - centerX + 0.5), math.floor(top + rise - centerY + 0.5))
        end
    end
    frame:SetScript("OnDragStart", StartDrag)
    frame:SetScript("OnDragStop", StopDrag)
    local tracker = setmetatable({ frame = frame, rows = {}, segments = {}, startDrag = StartDrag, stopDrag = StopDrag,
        rise = rise, painted = chrome ~= nil }, Tracker)
    local function Close()
        frame:Hide()
        if onClose then onClose() end
    end
    if chrome then
        local close = Style.Close(chrome, Close)
        tracker.count = Style.Label(chrome, true, 12, "RIGHT")
        tracker.count:SetPoint("RIGHT", close, "LEFT", -5, 0)
        tracker.title = Style.Label(chrome, true, 12)
        tracker.title:SetPoint("LEFT", chrome, "TOPLEFT", chrome.titleX, chrome.titleY)
        tracker.title:SetWidth(TRACKER_WIDTH - 136)
        tracker.title:SetTextColor(Style.GOLD[1], Style.GOLD[2], Style.GOLD[3])
    else
        Style.Fill(frame, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.82):SetAllPoints()
        local accent = Style.Fill(frame, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 1)
        accent:SetPoint("TOPLEFT")
        accent:SetPoint("TOPRIGHT")
        accent:SetHeight(2)
        local close = CreateFrame("Button", nil, frame)
        close:SetSize(16, 16)
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -5)
        local cross = Style.Label(close, true, 13, "CENTER")
        cross:SetAllPoints()
        cross:SetText("×")
        cross:SetTextColor(GREY[1], GREY[2], GREY[3])
        close:SetScript("OnClick", Close)
        tracker.count = Style.Label(frame, true, 14, "RIGHT")
        tracker.count:SetPoint("TOPRIGHT", close, "TOPLEFT", -6, 0)
        tracker.title = Style.Label(frame, false, 10)
        tracker.title:SetPoint("TOPLEFT", frame, "TOPLEFT", TRACKER_PAD, -9)
        tracker.title:SetWidth(TRACKER_WIDTH - 2 * TRACKER_PAD - 70)
        tracker.title:SetTextColor(NEUTRAL[1], NEUTRAL[2], NEUTRAL[3])
    end
    tracker.count:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    tracker.bar = CreateFrame("Frame", nil, frame)
    tracker.bar:SetPoint("TOPLEFT", frame, "TOPLEFT", TRACKER_PAD, -28)
    tracker.bar:SetSize(TRACKER_WIDTH - 2 * TRACKER_PAD, 3)
    tracker.note = Style.Label(frame, false, 11)
    tracker.note:SetPoint("TOPLEFT", tracker.bar, "BOTTOMLEFT", 0, -4)
    tracker.note:SetWidth(TRACKER_WIDTH - 2 * TRACKER_PAD)
    tracker.note:SetTextColor(GREY[1], GREY[2], GREY[3])
    return tracker
end

function Tracker:Place(x, y)
    self.frame:ClearAllPoints()
    self.frame:SetPoint("TOP", UIParent, "CENTER", x, y - self.rise)
end

function Tracker:Hide()
    self.frame:Hide()
end

function Tracker:IsShown()
    return self.frame:IsShown()
end

-- `total` segments, dont `filled` allumés.
local function DrawSegments(self, total, filled)
    local gap = total > 20 and 1 or 2
    local width = (self.bar:GetWidth() - (total - 1) * gap) / total
    for index = 1, math.max(total, #self.segments) do
        local segment = self.segments[index]
        if index <= total and not segment then
            segment = self.bar:CreateTexture(nil, "ARTWORK")
            self.segments[index] = segment
        end
        if segment then
            segment:SetShown(index <= total)
            if index <= total then
                segment:ClearAllPoints()
                segment:SetPoint("LEFT", self.bar, "LEFT", (index - 1) * (width + gap), 0)
                segment:SetSize(width, 3)
                if index <= filled then
                    segment:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
                else
                    segment:SetColorTexture(1, 1, 1, 0.16)
                end
            end
        end
    end
end

-- Remplit et montre le suivi.
function Tracker:Show(title, count, total, filled, note, rows)
    -- Dans la barre de titre : en clair, avec sa majuscule ; sinon en petites lettres espacées.
    self.title:SetText(self.painted and title:gsub("^%l", string.upper) or Style.Spaced(title))
    self.count:SetText(count)
    DrawSegments(self, math.max(1, total), filled)
    self.note:SetText(note or "")
    local y = 28 + 3 + 4 + 14 + 4
    local extra = #rows - MAX_ROWS
    for index = 1, math.max(math.min(#rows, MAX_ROWS), #self.rows) do
        local row, data = self.rows[index], rows[index]
        if index > MAX_ROWS then data = nil end
        if data and not row then
            row = TrackerRow(self)
            self.rows[index] = row
        end
        if row then
            row:SetShown(data ~= nil)
            if data then
                if index == MAX_ROWS and extra > 0 then
                    data = { mark = "+", text = ("et %d autres"):format(extra + 1), dim = true }
                end
                row.data = data
                row.mark:SetText(data.mark or "")
                local markColor = data.dim and GREY or ACCENT
                row.mark:SetTextColor(markColor[1], markColor[2], markColor[3])
                for _, edge in ipairs(row.edges) do edge:SetColorTexture(markColor[1], markColor[2], markColor[3], 0.5) end
                row.text:SetText(data.text or "")
                local color = data.gold and GOLD or NEUTRAL
                row.text:SetTextColor(color[1], color[2], color[3])
                row.sub:SetText(data.sub or "")
                row:SetAlpha(data.dim and 0.5 or 1)
                local subHeight = (data.sub and data.sub ~= "") and (row.sub:GetStringHeight() + 1) or 0
                local height = 5 + 13 + subHeight + 5
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", self.frame, "TOPLEFT", TRACKER_PAD, -y)
                row:SetSize(TRACKER_WIDTH - 2 * TRACKER_PAD, height)
                y = y + height
            end
        end
    end
    self.frame:SetHeight(y + 6)
    self.frame:Show()
end
