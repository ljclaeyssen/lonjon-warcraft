-- Plaque.lua : la fenêtre peinte d'un métier, un médaillon suivi d'une plaque.
--
--    (icône)  Rouleau de tisse-mage     0:15     l'icône dans l'anneau du métier, le nom à sa couleur
--    (     )  ━━ ━━ ━─ ── ──  3 / 8              des segments ou une jauge, un petit texte, un grand texte
--
-- Première pièce de la nouvelle direction artistique de l'addon (LJ, 2026-12-30 : « on abandonne notre DA et
-- on repart sur un truc un poil plus WoW quand même, mais on modernise »). Il a choisi ce schéma entre deux
-- maquettes (« B, médaillon et plaque », comme son cadre de joueur), l'a voulu pour tous les métiers, puis
-- pour les récoltes (« tu peux aussi supprimer les 3 barres qu'on avait faites pour skin / herba / mining et
-- faire dans ce schéma-là »). Deux modules s'en servent : le minuteur de fabrication (CraftTimer.lua, des
-- segments) et la récolte (Gather.lua, une jauge).
--
-- Les images viennent du générateur de Figma, une par métier, ajustées à un gabarit commun par
-- tasks/barres/outils/fenetres.py, qui écrit aussi Data/CraftWindows.lua : la fenêtre du gabarit, et par
-- métier la hauteur de sa fenêtre, la place de son anneau et sa couleur. Tout y est en unités du gabarit.
local ADDON, ns = ...

local Style = ns.Style

local Plaque = {}
Plaque.__index = Plaque
ns.Plaque = Plaque

local DIR = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\crafts\\"
-- Textes grossis et plaque allongée le 2026-12-30 (LJ, sur sa première capture en jeu, où le nom de l'objet
-- était coupé : « tu peux faire le cadre avec le texte plus gros […] pas besoin que ça respecte l'échelle
-- du portrait d'unité pour les métiers, on veut de la lisibilité »). La fenêtre fait 190 de large au lieu
-- de 150, et la taille de départ des modules est de 110 % au lieu de 80.
local PAD, CLOCK, COUNT = 5, 54, 30     -- marge intérieure, place du grand texte, place du petit texte
local NAME, TIME, SMALL, BAR = 10.5, 20, 8.5, 5 -- tailles des trois textes, hauteur de la bande
local NAME_BIG = 12                     -- le nom, quand il tient à cette taille dans sa place
local DROP = 4.5                         -- de combien l'ombre portée tombe sous la plaque
local GAP_WIDE, GAP_NARROW, MANY = 3, 1, 24 -- écart entre segments, resserré au-delà de MANY
local DIM_ALPHA = 0.16                   -- segment pas encore fait, fond de jauge
local DEFAULT_SHADE = 0.6
-- De l'ancre d'un module (le milieu du bord haut de son cadre) au haut de la fenêtre de la plaque : avec ce
-- décalage, le tout (anneau et outils à gauche compris) reste à peu près centré sur l'ancre.
Plaque.shiftX, Plaque.shiftY = 80, -56
Plaque.zoom = 1.1                        -- la taille de départ des fenêtres (1 = le gabarit tel quel)
Plaque.unknownIcon = 134400              -- le point d'interrogation du jeu

-- Le métier de cette ligne de compétence a-t-il sa plaque ? Rend son entrée de Data/CraftWindows.lua.
function Plaque.For(line)
    local windows = ns.CraftWindows
    return windows and line and windows[line] or nil
end

-- Segments ------------------------------------------------------------------------------------

-- Une bande de segments : son cadre, sa largeur, sa hauteur et sa couleur.
function Plaque.NewStrip(bar, width, height, color)
    return { bar = bar, width = width, height = height, color = color, tracks = {}, fills = {} }
end

-- Dispose `count` segments sur la largeur de la bande.
function Plaque.Layout(strip, count)
    if strip.laidOut == count then return end
    strip.laidOut = count
    local gap = count == 1 and 0 or (count > MANY and GAP_NARROW or GAP_WIDE)
    local width = (strip.width - (count - 1) * gap) / count
    local r, g, b = unpack(strip.color)
    for index = 1, math.max(count, #strip.tracks) do
        local track, fill = strip.tracks[index], strip.fills[index]
        if index <= count and not track then
            track = strip.bar:CreateTexture(nil, "BACKGROUND")
            track:SetColorTexture(1, 1, 1, DIM_ALPHA)
            fill = strip.bar:CreateTexture(nil, "ARTWORK")
            strip.tracks[index], strip.fills[index] = track, fill
        end
        if track then
            track:SetShown(index <= count)
            fill:Hide()
            if index <= count then
                local x = (index - 1) * (width + gap)
                track:ClearAllPoints()
                track:SetPoint("LEFT", strip.bar, "LEFT", x, 0)
                track:SetSize(width, strip.height)
                fill:SetColorTexture(r, g, b, 1) -- la couleur change avec le métier
                fill:ClearAllPoints()
                fill:SetPoint("LEFT", strip.bar, "LEFT", x, 0)
                fill:SetHeight(strip.height)
            end
        end
    end
    strip.segment = width
end

-- Fenêtre -------------------------------------------------------------------------------------

-- Crée la fenêtre sur `parent`, cachée, sans métier encore. Peut échouer : l'appelant la crée sous pcall.
function Plaque.New(parent, scale)
    local windows = ns.CraftWindows
    local win, canvas = windows.window, windows.canvas
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(win[3], win[4])
    frame:SetScale(scale or Plaque.zoom)
    frame:SetPoint("TOP", parent, "TOP", Plaque.shiftX, Plaque.shiftY)
    frame:Hide()
    local plaque = setmetatable({ frame = frame, window = win }, Plaque)
    local function Layer(sublevel)
        return frame:CreateTexture(nil, "BACKGROUND", nil, sublevel)
    end
    -- De bas en haut : l'ombre portée, les fonds de la fenêtre et de l'anneau, l'icône, le cadre peint.
    plaque.shadow = Layer(-8)
    plaque.shadow:SetVertexColor(0, 0, 0) -- l'image est blanche
    plaque.shadow:SetSize(canvas[1], canvas[2])
    plaque.shadow:SetPoint("TOPLEFT", frame, "TOPLEFT", -win[1], win[2] - DROP)
    plaque.back = Layer(-7)
    plaque.back:SetColorTexture(0.055, 0.047, 0.08, 0.94)
    plaque.well = Layer(-7)
    plaque.well:SetColorTexture(0.1, 0.09, 0.15, 1)
    plaque.icon = Layer(-6)
    plaque.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- sans la bordure des icônes du jeu
    plaque.mask = frame:CreateMaskTexture()
    plaque.mask:SetTexture(DIR .. "disc.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    plaque.well:AddMaskTexture(plaque.mask)
    plaque.icon:AddMaskTexture(plaque.mask)
    plaque.art = Layer(-3)
    plaque.art:SetSize(canvas[1], canvas[2])
    plaque.art:SetPoint("TOPLEFT", frame, "TOPLEFT", -win[1], win[2])
    -- La fenêtre du métier, au-dessus du cadre peint : le nom, la bande, le petit texte, le grand texte.
    local panel = CreateFrame("Frame", nil, frame)
    panel:SetFrameLevel(frame:GetFrameLevel() + 2)
    plaque.panel = panel
    local texts = { main = Style.Label(panel, true, TIME, "RIGHT"), label = Style.Label(panel, true, NAME, "LEFT"),
        top = Style.Label(panel, false, SMALL, "RIGHT") }
    texts.main:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
    texts.main:SetTextColor(1, 1, 1)
    plaque.nameRoom = win[3] - 2 * PAD - CLOCK
    texts.label:SetWidth(plaque.nameRoom)
    texts.top:SetTextColor(0.92, 0.87, 0.75)
    local bar = CreateFrame("Frame", nil, panel)
    local wide = win[3] - 2 * PAD - CLOCK - COUNT
    bar:SetSize(wide, BAR)
    texts.top:SetPoint("RIGHT", bar, "RIGHT", COUNT - 2, 0)
    plaque.texts, plaque.strip = texts, Plaque.NewStrip(bar, wide, BAR, Style.GOOD)
    return plaque
end

-- Met la fenêtre au métier `def` (une entrée de Data/CraftWindows.lua) et à cette icône.
function Plaque:Dress(def, icon)
    local win = self.window
    if self.def ~= def then
        self.def = def
        local dir = DIR .. def.dir .. "\\"
        self.art:SetTexture(dir .. "frame.tga")
        self.shadow:SetTexture(dir .. "shadow.tga")
        local own, ring, light = def.window, def.ring, def.light
        self.panel:ClearAllPoints()
        self.panel:SetPoint("TOPLEFT", self.frame, "TOPLEFT", own[1] - win[1], -(own[2] - win[2]))
        self.panel:SetSize(own[3], own[4])
        self.back:ClearAllPoints()
        self.back:SetPoint("TOPLEFT", self.panel, "TOPLEFT", -3, 3)
        self.back:SetPoint("BOTTOMRIGHT", self.panel, "BOTTOMRIGHT", 3, -3)
        for _, region in ipairs({ self.well, self.icon, self.mask }) do
            region:ClearAllPoints()
            region:SetPoint("TOPLEFT", self.frame, "TOPLEFT", ring[1] - win[1] - 2, -(ring[2] - win[2]) + 2)
            region:SetSize(ring[3] + 4, ring[4] + 4)
        end
        self.texts.label:SetTextColor(light[1], light[2], light[3])
        self.texts.label:ClearAllPoints()
        self.texts.label:SetPoint("LEFT", self.panel, "TOPLEFT", PAD, -own[4] * 0.32)
        self.strip.bar:ClearAllPoints()
        self.strip.bar:SetPoint("LEFT", self.panel, "TOPLEFT", PAD, -own[4] * 0.72)
        self.strip.color, self.strip.laidOut = light, nil
        if self.gauge then self.gauge:SetStatusBarColor(light[1], light[2], light[3], 1) end
    end
    -- L'opacité commune des ombres portées (/ljw cadres ombre) : ResourceArt.lua la tient.
    self.shadow:SetAlpha(ns.ResourceArt and ns.ResourceArt.shadowAlpha or DEFAULT_SHADE)
    icon = icon or Plaque.unknownIcon
    if self.shownIcon ~= icon then
        self.shownIcon = icon
        self.icon:SetTexture(icon)
    end
end

-- Une jauge à la place des segments, sur toute la largeur de la bande et de son petit texte : une barre
-- du jeu, pour qu'elle suive une valeur même masquée (les bornes d'une incantation peuvent l'être).
function Plaque:Gauge()
    if self.gauge then return self.gauge end
    local strip = self.strip
    local track = strip.bar:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(1, 1, 1, DIM_ALPHA)
    local gauge = CreateFrame("StatusBar", nil, strip.bar)
    gauge:SetStatusBarTexture(Style.WHITE)
    gauge:SetPoint("LEFT", strip.bar, "LEFT", 0, 0)
    gauge:SetSize(strip.width + COUNT - 2, strip.height)
    track:SetAllPoints(gauge)
    local light = self.def and self.def.light or strip.color
    gauge:SetStatusBarColor(light[1], light[2], light[3], 1)
    gauge:SetMinMaxValues(0, 1)
    gauge:SetValue(0)
    self.gauge = gauge
    return gauge
end

-- Écrit le nom : en grand s'il tient dans sa place, sinon à la taille d'en dessous ; plus long encore, le
-- jeu le coupe.
function Plaque:SetName(name)
    local label = self.texts.label
    local font, _, flags = label:GetFont()
    local measure = label.GetUnboundedStringWidth or label.GetStringWidth
    for _, size in ipairs({ NAME_BIG, NAME }) do
        if font then label:SetFont(font, size, flags) end
        label:SetText(name or "")
        local ok, wide = pcall(measure, label)
        if not ok or (issecretvalue and issecretvalue(wide)) or type(wide) ~= "number" or wide <= self.nameRoom then break end
    end
end

function Plaque:SetScale(scale)
    self.frame:SetScale(scale)
end

function Plaque:SetShown(shown)
    self.frame:SetShown(shown)
end
