-- Chat.lua : la fenêtre de discussion du jeu, rhabillée à notre style.
--
-- Demande de LJ (2026-12-08) : « foutre notre DA sur le chat ». Rhabillage en place, comme le compteur de
-- dégâts et le micro-menu : les fenêtres de discussion du jeu restent en place, avec leurs onglets, leurs
-- clics, leurs réglages et leur place du mode édition. Choix de LJ sur maquette :
--   * pas de fond derrière les messages, qui prennent un contour pour rester lisibles ;
--   * messages et saisie en Oxanium (alphabet latin seulement : un message en cyrillique s'affichera mal) ;
--   * onglets sans décor : le nom en minuscules, cyan et souligné pour l'onglet actif, gris pour les autres,
--     doré quand l'onglet signale du nouveau ;
--   * zone de saisie : fond sombre et filet cyan ;
--   * boutons sur le côté (menu, canaux, amis, défilement) invisibles, montrés quand la souris est sur la
--     fenêtre de discussion ;
--   * l'heure (heures et minutes) devant chaque message, par le réglage d'horodatage du jeu.
--
-- Structure relevée le 2026-12-08 (/ljw releve chatframe1,chatframe1tab,chatframe1editbox,...) :
--   * ChatFrameN porte Background et huit textures de bord nommées ChatFrameN<Coin ou Côté>Texture,
--     ScrollBar, ScrollToBottomButton, et buttonFrame (ChatFrameNButtonFrame : mêmes fond et bords, et pour
--     la première fenêtre ChatFrameMenuButton et ChatFrameChannelButton) ;
--   * ChatFrameNTab porte Left, Middle, Right, ActiveLeft, ActiveMiddle, ActiveRight (montrées sur l'onglet
--     actif seulement), HighlightLeft, HighlightMiddle, HighlightRight, glow, Text, et le cadre
--     ChatFrameNTabFlash ;
--   * ChatFrameNEditBox porte ChatFrameNEditBox<Left, Right, Mid> et focusLeft, focusRight, focusMid, et
--     les textes header, headerSuffix, languageHeader, prompt, NewcomerHint.
-- Le jeu refait l'opacité de ses fonds à chaque survol : un décor éteint est donc tenu éteint par un
-- crochet sur son opacité, sans le cacher (l'état « montré » du jeu sert à savoir quel onglet est actif).
-- Le texte d'un onglet est le nôtre, posé sur celui du jeu : le bouton remet sa police à chaque survol.
--
-- Chaque étape est tentée à part et notée : /ljw chat dit lesquelles ont échoué.
-- Un rhabillage ne se défait pas à chaud : après /ljw chat off, il faut un /reload.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Chat", {
    timestamps = true, -- l'heure devant chaque message (réglage d'horodatage du jeu)
})

local CYAN, PANEL = Style.GOOD, Style.PANEL
local GREY, GOLD = { 0.56, 0.6, 0.63 }, { 0.9, 0.76, 0.3 }
local WINDOWS = NUM_CHAT_WINDOWS or 10
local EDGES = { "TopLeft", "TopRight", "BottomLeft", "BottomRight", "Left", "Right", "Top", "Bottom" }
local TAB_ART = { "Left", "Middle", "Right", "ActiveLeft", "ActiveMiddle", "ActiveRight",
    "HighlightLeft", "HighlightMiddle", "HighlightRight", "glow" }
local BOX_ART = { "Left", "Right", "Mid", "FocusLeft", "FocusRight", "FocusMid" }
local BOX_TEXTS = { "header", "headerSuffix", "languageHeader", "prompt", "NewcomerHint" }
local MESSAGE_FLAGS = "OUTLINE"       -- contour des messages, faute de fond
local TAB_SIZE, LINE = 11, 2          -- taille du nom d'un onglet, épaisseur du filet
local TIMESTAMPS = "%H:%M "           -- format du réglage d'horodatage : 14:02
local WATCH_EVERY = 0.15              -- secondes entre deux regards sur la souris et les onglets
local LINGER = 1.5                    -- secondes pendant lesquelles les boutons restent après le survol
-- Autour de la fenêtre de discussion, ce qui compte encore comme « dessus » : les onglets en haut, la saisie
-- en bas, la colonne des boutons à gauche, la barre de défilement à droite.
local OVER = { top = 34, bottom = -38, left = -40, right = 24 }

local failures = {}   -- [étape] = message d'erreur
local muted = {}      -- [région] = vrai : décor du jeu tenu éteint
local skinned = {}    -- [fenêtre de discussion] = { tab, label, line, flash, side = { cadres montrés au survol }, keep }

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function Step(name, action, ...)
    local ok, problem = pcall(action, ...)
    if ok then failures[name] = nil else failures[name] = tostring(problem) end
    return ok
end

-- Éteint un décor du jeu et le tient éteint : le jeu refait son opacité à chaque survol.
local function Mute(region)
    if not region or muted[region] then return end
    muted[region] = true
    region:SetAlpha(0)
    hooksecurefunc(region, "SetAlpha", function(self, alpha)
        if Secret(alpha) or alpha ~= 0 then self:SetAlpha(0) end
    end)
end

-- Rhabillage -----------------------------------------------------------------------------

-- Fond et bords d'un cadre nommé (la fenêtre, ou sa colonne de boutons).
local function MuteBox(name)
    Mute(_G[name .. "Background"])
    for _, edge in ipairs(EDGES) do Mute(_G[name .. edge .. "Texture"]) end
end

local function SkinMessages(frame)
    local _, size = frame:GetFont()
    if type(size) ~= "number" or Secret(size) or size <= 0 then size = 14 end
    frame:SetFont(Style.REGULAR, size, MESSAGE_FLAGS)
end

local function SkinTab(frame, entry)
    local tab = _G[frame:GetName() .. "Tab"]
    if not tab then error("onglet introuvable") end
    for _, key in ipairs(TAB_ART) do Mute(tab[key]) end
    Mute(tab.Text) -- le texte du jeu reste là pour sa largeur et son contenu ; c'est le nôtre que l'on voit
    -- L'alerte d'un onglet : son cadre garde son état, son image est éteinte.
    local flash = _G[frame:GetName() .. "TabFlash"]
    if flash then
        for _, region in ipairs({ flash:GetRegions() }) do Mute(region) end
    end
    local label = Style.Label(tab, false, TAB_SIZE, "CENTER")
    label:SetPoint("CENTER", tab.Text or tab, "CENTER", 0, 0)
    local line = Style.Fill(tab, "OVERLAY", CYAN[1], CYAN[2], CYAN[3], 1)
    line:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
    line:SetPoint("TOPRIGHT", label, "BOTTOMRIGHT", 0, -3)
    line:SetHeight(LINE)
    entry.tab, entry.label, entry.line, entry.flash = tab, label, line, flash
end

local function SkinEditBox(frame)
    local box = frame.editBox or _G[frame:GetName() .. "EditBox"]
    if not box then error("zone de saisie introuvable") end
    local name = box:GetName()
    for _, suffix in ipairs(BOX_ART) do Mute(_G[name .. suffix]) end
    local back = Style.Fill(box, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.86)
    back:SetPoint("TOPLEFT", box, "TOPLEFT", 5, -5)
    back:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -5, 5)
    local line = Style.Fill(box, "BORDER", CYAN[1], CYAN[2], CYAN[3], 1)
    line:SetPoint("TOPLEFT", back, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", back, "TOPRIGHT", 0, 0)
    line:SetHeight(LINE)
    local _, size = box:GetFont()
    if type(size) ~= "number" or Secret(size) or size <= 0 then size = 14 end
    box:SetFont(Style.REGULAR, size, "")
    for _, key in ipairs(BOX_TEXTS) do
        if box[key] and box[key].SetFont then box[key]:SetFont(Style.REGULAR, size, "") end
    end
end

-- Les cadres montrés seulement quand la souris est sur la fenêtre.
local function SideFrames(frame, index)
    local side = {}
    local function Add(piece)
        if type(piece) == "table" and piece.SetAlpha and not (piece.IsForbidden and piece:IsForbidden()) then
            side[#side + 1] = piece
        end
    end
    Add(frame.buttonFrame or _G[frame:GetName() .. "ButtonFrame"])
    Add(frame.ScrollBar)
    Add(frame.ScrollToBottomButton)
    if index == 1 then
        Add(_G.QuickJoinToastButton)
        Add(_G.TextToSpeechButtonFrame)
    end
    return side
end

local function SkinWindow(index)
    local frame = _G["ChatFrame" .. index]
    if not frame then return end
    local entry = skinned[frame]
    if not entry then
        entry = { side = {} }
        skinned[frame] = entry
        local name = frame:GetName()
        Step(name .. " : fond", MuteBox, name)
        Step(name .. " : fond des boutons", MuteBox, name .. "ButtonFrame")
        Step(name .. " : onglet", SkinTab, frame, entry)
        Step(name .. " : saisie", SkinEditBox, frame)
        Step(name .. " : boutons", function() entry.side = SideFrames(frame, index) end)
    end
    -- La police se repose à chaque passage : le jeu la refait quand on change la taille du texte.
    Step(frame:GetName() .. " : police", SkinMessages, frame)
end

function M:Skin()
    for index = 1, WINDOWS do SkinWindow(index) end
    self:Watch()
end

-- Survol et onglets ------------------------------------------------------------------------

-- L'onglet actif est celui dont le jeu montre le décor « actif » ; une alerte montrée le dore.
local function RefreshTab(entry)
    local tab, label = entry.tab, entry.label
    if not (tab and label) or not tab:IsShown() then return end
    local text = tab.Text and tab.Text:GetText()
    if type(text) ~= "string" or Secret(text) then text = "" end
    text = text:lower()
    if text ~= entry.shownText then
        entry.shownText = text
        label:SetText(text)
    end
    local active = tab.ActiveLeft ~= nil and tab.ActiveLeft:IsShown()
    local alert = entry.flash ~= nil and entry.flash:IsShown()
    local color = active and CYAN or (alert and GOLD or GREY)
    label:SetTextColor(color[1], color[2], color[3])
    entry.line:SetShown(active)
end

local function Hovered(frame, index)
    if not frame:IsVisible() then return false end
    if MouseIsOver(frame, OVER.top, OVER.bottom, OVER.left, OVER.right) then return true end
    local friends = index == 1 and _G.QuickJoinToastButton
    return friends and friends:IsVisible() and MouseIsOver(friends) or false
end

-- Les boutons du côté : montrés tant que la souris est sur la fenêtre, et un instant après.
local function RefreshSide(frame, index, entry, now)
    if Hovered(frame, index) then entry.keep = now + LINGER end
    local alpha = now < (entry.keep or 0) and 1 or 0
    for _, piece in ipairs(entry.side) do
        local current = piece:GetAlpha()
        if Secret(current) or current ~= alpha then piece:SetAlpha(alpha) end
    end
end

function M:Watch()
    local now = GetTime()
    for index = 1, WINDOWS do
        local frame = _G["ChatFrame" .. index]
        local entry = frame and skinned[frame]
        if entry then
            Step("onglets", RefreshTab, entry)
            Step("survol", RefreshSide, frame, index, entry, now)
        end
    end
end

-- Heure -------------------------------------------------------------------------------------

-- Le réglage d'horodatage du jeu. La valeur d'avant est gardée, pour la rendre si on décoche.
function M:ApplyTimestamps()
    local read = C_CVar and C_CVar.GetCVar or GetCVar
    local write = C_CVar and C_CVar.SetCVar or SetCVar
    local current = read("showTimestamps")
    if self.db.timestamps then
        if current ~= TIMESTAMPS then
            self.db.previous = current or "none"
            write("showTimestamps", TIMESTAMPS)
        end
    elseif self.db.previous then
        if current == TIMESTAMPS then write("showTimestamps", self.db.previous) end
        self.db.previous = nil
    end
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw chat       : état du rhabillage, étapes en échec.
-- /ljw chat heure : met ou non l'heure devant chaque message.
function M:Command(arg)
    if arg == "heure" then
        self.db.timestamps = not self.db.timestamps
        Step("heure", self.ApplyTimestamps, self)
        return ns.Print("chat : l'heure devant chaque message est " .. (self.db.timestamps and "affichée" or "rendue au réglage du jeu")
            .. ". Si rien ne change, un /reload l'applique.")
    elseif arg ~= "" then
        return ns.Print("chat : /ljw chat, ou /ljw chat heure.")
    end
    local windows = 0
    for _ in pairs(skinned) do windows = windows + 1 end
    ns.Print(("chat : %d fenêtres de discussion rhabillées ; heure devant les messages : %s."):format(windows,
        self.db.timestamps and "oui" or "réglage du jeu"))
    local names = {}
    for name in pairs(failures) do names[#names + 1] = name end
    table.sort(names)
    if #names == 0 then
        print("  aucune étape en échec.")
    else
        for _, name in ipairs(names) do print(("  ÉCHEC %s : %s"):format(name, failures[name])) end
    end
end

M.commands = { chat = M.Command }

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEvent()
    self:Skin() -- entrée en jeu, fenêtres de discussion refaites : rien n'est fait deux fois
end

function M:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("UPDATE_CHAT_WINDOWS")
    self:RegisterEvent("UPDATE_FLOATING_CHAT_WINDOWS")
    Step("heure", self.ApplyTimestamps, self)
    self:Skin()
    if not self.watch then
        self.watch = ns.Ticker("Chat : battement WATCH_EVERY", WATCH_EVERY, function()
            if M.db.enabled then M:Watch() end
        end)
    end
end

-- Coupé, le module ne suit plus la souris et rend l'horodatage ; les décors éteints le restent jusqu'au
-- prochain /reload, mais les boutons du côté reviennent.
function M:OnDisable()
    self:UnregisterAllEvents()
    if self.watch then
        self.watch:Cancel()
        self.watch = nil
    end
    for _, entry in pairs(skinned) do
        for _, piece in ipairs(entry.side) do pcall(piece.SetAlpha, piece, 1) end
    end
    if self.db.previous then
        local write = C_CVar and C_CVar.SetCVar or SetCVar
        pcall(write, "showTimestamps", self.db.previous)
        self.db.previous = nil
    end
end
