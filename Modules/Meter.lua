-- Meter.lua : le compteur de dégâts du jeu, à notre style.
--
-- Rendu « A, barres pleines » de la maquette choisie par LJ le 2026-11-29 : même disposition que celle
-- du jeu, barres à la couleur de classe, nom à gauche et valeur à droite, sur notre fond sombre.
--
-- Comme pour les cadres d'unité (Modules/UnitFrames.lua), c'est le compteur du jeu que l'on rhabille :
-- il garde ses menus, ses séances, son redimensionnement et sa place réglée dans le mode édition. Les
-- décors du jeu sont rendus transparents, nos aplats posés en textures.
--
-- Barres : notre texture unie est accrochée au remplissage du jeu, rendu transparent, et prend la
-- couleur que le jeu lui a donnée. C'est donc toujours le jeu qui dimensionne la barre et choisit la
-- couleur ; les valeurs et les tailles des lignes, masquées sur ce client, ne sont jamais lues.
--
-- Structure relevée le 2026-11-29 (/ljw releve damagemetersessionwindow1) : une fenêtre
-- DamageMeterSessionWindowN porte Header, SessionTimer, trois boutons et MinimizeContainer (ScrollBox des
-- lignes, LocalPlayerEntry) ; une ligne porte Icon et StatusBar (Background, BackgroundEdge, Name, Value).
-- Un rhabillage ne se défait pas à chaud : après /ljw meter off, il faut un /reload.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Meter", {})

local PANEL, NEUTRAL, CYAN = Style.PANEL, Style.NEUTRAL, Style.GOOD
local GREY = { 0.56, 0.6, 0.63 }
local ICON_TINT = { 0.78, 0.84, 0.87 } -- images des boutons du bandeau, désaturées
local PANEL_ALPHA, BACK_ALPHA = 0.82, 0.07
local ACCENT = 2                        -- liseré cyan en haut du bandeau
local HEADER_HEIGHT = 32                -- repli, si le bandeau du jeu est introuvable
local BODY_PAD = 3                      -- marge du fond sous la dernière ligne
local TEXT_SIZE = 12                    -- textes du bandeau
local ROW_SIZE = 13                   -- nom et valeur des lignes, en gras : plus lisibles sur une barre claire (LJ, 2026-11-29)
local MAX_WINDOWS = 10
local BEAT = 0.5

local windows, knownWindow = {}, {}             -- une fiche par fenêtre rhabillée ; [fenêtre] = true
local rows = setmetatable({}, { __mode = "k" }) -- [ligne] = sa fiche ; les lignes sont recyclées par le jeu
local fonted = setmetatable({}, { __mode = "k" }) -- [texte] = true une fois passé à notre police
local rowCount = 0

-- Outils ----------------------------------------------------------------------------------

local journal, journalOrder = {}, {} -- [étape] = true, ou le message d'erreur

local function Step(name, action, ...)
    local ok, problem = pcall(action, ...)
    if journal[name] == nil then journalOrder[#journalOrder + 1] = name end
    journal[name] = ok or tostring(problem)
end

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Passe un texte du jeu à notre police, et l'y remet si le jeu lui a rendu la sienne (sa taille change).
local function KeepFont(text, bold, size, color, flags)
    if not text then return end
    if fonted[text] then
        local _, now = text:GetFont()
        if type(now) == "number" and math.abs(now - size) < 0.5 then return end
    end
    fonted[text] = true
    text:SetFont(bold and Style.BOLD or Style.REGULAR, size, flags or "")
    if color then text:SetTextColor(color[1], color[2], color[3]) end
end

local function KeepHidden(list)
    for _, region in ipairs(list) do
        if region:GetAlpha() ~= 0 then region:SetAlpha(0) end
    end
end

-- Fenêtre ---------------------------------------------------------------------------------

local function SkinWindow(window)
    local record = { frame = window, hide = {}, grey = {} }
    local container = window.MinimizeContainer
    local session, kind = window.SessionDropdown, window.DamageMeterTypeDropdown
    for _, region in ipairs({ window.Header or false, container and container.Background or false,
        session and session.Background or false }) do
        if region then record.hide[#record.hide + 1] = region end
    end
    KeepHidden(record.hide)

    -- Bandeau : aplat sombre et liseré cyan en haut, comme nos fenêtres.
    local header = window:CreateTexture(nil, "BACKGROUND", nil, -8)
    header:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
    if window.Header then
        header:SetAllPoints(window.Header)
    else
        header:SetPoint("TOPLEFT", window, "TOPLEFT", 0, 0)
        header:SetPoint("TOPRIGHT", window, "TOPRIGHT", 0, 0)
        header:SetHeight(HEADER_HEIGHT)
    end
    local accent = window:CreateTexture(nil, "BACKGROUND", nil, -7)
    accent:SetColorTexture(CYAN[1], CYAN[2], CYAN[3], 1)
    accent:SetPoint("TOPLEFT", header, "TOPLEFT", 0, 0)
    accent:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, 0)
    accent:SetHeight(ACCENT)
    record.header = header

    -- Corps : le même aplat sous les lignes, de la hauteur des lignes affichées. Il est posé sur la
    -- partie qui se replie : compteur replié, seul le bandeau reste.
    if container then
        local body = container:CreateTexture(nil, "BACKGROUND", nil, -8)
        body:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
        body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
        body:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
        body:SetHeight(1)
        body:Hide()
        record.body, record.container = body, container
    end

    -- Images des boutons du bandeau : gardées, passées en gris clair.
    for _, button in ipairs({ window.MinimizeButton or false, window.SettingsDropdown or false, kind or false }) do
        if button then
            for _, region in ipairs({ button:GetRegions() }) do
                if region:GetObjectType() == "Texture" then record.grey[#record.grey + 1] = region end
            end
        end
    end
    record.texts = { { window.SessionTimer, true, CYAN }, { kind and kind.TypeName, false, NEUTRAL },
        { session and session.SessionName, true, NEUTRAL }, { session and session.Text, false, NEUTRAL },
        { container and container.NotActive, false, GREY } }

    local scrollBox = container and container.ScrollBox
    if scrollBox and type(scrollBox.Update) == "function" then
        hooksecurefunc(scrollBox, "Update", function() M:RefreshSoon() end)
    end
    windows[#windows + 1] = record
end

-- Lignes ----------------------------------------------------------------------------------

local function SkinRow(row, bar)
    local data = { hide = {} }
    for _, key in ipairs({ "Background", "BackgroundEdge" }) do
        if bar[key] then data.hide[#data.hide + 1] = bar[key] end
    end
    local back = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
    back:SetAllPoints(bar)
    back:SetColorTexture(1, 1, 1, BACK_ALPHA)
    rows[row] = data
    rowCount = rowCount + 1
    return data
end

local function RefreshRow(row)
    local bar = row.StatusBar
    if not bar then return end
    local data = rows[row] or SkinRow(row, bar)
    KeepHidden(data.hide)
    local stock = bar:GetStatusBarTexture()
    if stock then
        if stock ~= data.stock then
            data.stock = stock
            if not data.fill then
                local layer, sublevel = stock:GetDrawLayer()
                data.fill = bar:CreateTexture(nil, layer or "ARTWORK", nil, math.min(7, (tonumber(sublevel) or 0) + 1))
            end
            data.fill:ClearAllPoints()
            data.fill:SetAllPoints(stock)
        end
        -- La couleur que le jeu a donnée à son remplissage : celle de la classe.
        local r, g, b = stock:GetVertexColor()
        if type(r) == "number" and not Secret(r) and (data.r ~= r or data.g ~= g or data.b ~= b) then
            data.r, data.g, data.b = r, g, b
            data.fill:SetColorTexture(r, g, b, 1)
        end
        if stock:GetAlpha() ~= 0 then stock:SetAlpha(0) end
    end
    KeepFont(bar.Name, true, ROW_SIZE, NEUTRAL, "OUTLINE")
    KeepFont(bar.Value, true, ROW_SIZE, NEUTRAL, "OUTLINE")
end

-- Rafraîchissement ------------------------------------------------------------------------

local function RefreshWindow(record)
    KeepHidden(record.hide)
    for _, entry in ipairs(record.texts) do KeepFont(entry[1], entry[2], TEXT_SIZE, entry[3]) end
    for _, region in ipairs(record.grey) do
        if not region:IsDesaturated() then
            region:SetDesaturated(true)
            region:SetVertexColor(ICON_TINT[1], ICON_TINT[2], ICON_TINT[3])
        end
    end
    local container = record.container
    if not container then return end

    local lowest -- le bas de la ligne la plus basse, pour arrêter le fond juste dessous
    local function Visit(row)
        RefreshRow(row)
        if row:IsShown() then
            local bottom = row:GetBottom()
            if bottom and not Secret(bottom) and (not lowest or bottom < lowest) then lowest = bottom end
        end
    end
    local scrollBox = container.ScrollBox
    if scrollBox and scrollBox.ForEachFrame then scrollBox:ForEachFrame(Visit) end
    if container.LocalPlayerEntry then Visit(container.LocalPlayerEntry) end

    local top = record.header:GetBottom()
    local height = top and not Secret(top) and lowest and (top - lowest + BODY_PAD) or 0
    if height > 1 then
        if not record.height or math.abs(record.height - height) > 0.5 then
            record.height = height
            record.body:SetHeight(height)
        end
        if not record.body:IsShown() then record.body:Show() end
    elseif record.body:IsShown() then
        record.body:Hide()
    end
end

-- Les fenêtres du compteur ; le jeu peut en ouvrir d'autres en cours de partie.
local function Scan()
    for index = 1, MAX_WINDOWS do
        local window = _G["DamageMeterSessionWindow" .. index]
        if not window then break end
        if not knownWindow[window] then
            knownWindow[window] = true
            Step("fenêtre " .. index, SkinWindow, window)
        end
    end
end

function M:Refresh()
    if not self.db.enabled then return end
    Step("recherche des fenêtres", Scan)
    for index, record in ipairs(windows) do
        if record.frame:IsShown() then Step("fenêtre " .. index .. " : rafraîchissement", RefreshWindow, record) end
    end
end

function M:RefreshSoon()
    if self.soon then return end
    self.soon = true
    C_Timer.After(0, function()
        self.soon = false
        self:Refresh()
    end)
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw compteur : ce qui a été rhabillé, et ce qui a échoué.
function M:Status()
    local failed = 0
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then failed = failed + 1 end
    end
    ns.Print(("rhabillage du compteur de dégâts : %d fenêtres, %d lignes vues, %d étapes, %d en échec"):format(
        #windows, rowCount, #journalOrder, failed))
    if #windows == 0 then print("  aucune fenêtre DamageMeterSessionWindow trouvée : le compteur du jeu est-il affiché ?") end
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then print(("  %s : %s"):format(name, journal[name])) end
    end
end

M.commands = {
    compteur = M.Status,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEvent()
    self:RefreshSoon()
end

function M:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    if not self.beat then
        self.beat = ns.Ticker("Meter : battement BEAT", BEAT, function() M:Refresh() end)
    end
    if #windows > 0 then ns.Print("compteur : rhabillage réactivé ; un /reload remet tout d'aplomb.") end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.beat then
        self.beat:Cancel()
        self.beat = nil
    end
    if #windows > 0 then ns.Print("compteur : rhabillage coupé, fais /reload pour retrouver le compteur d'origine.") end
end
