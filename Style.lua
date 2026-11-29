-- Style.lua : le look commun aux modules de lonjon-warcraft.
--
-- Police Oxanium (Fonts/, licence OFL), pas de fond, et un motif repris partout, la « face » :
--
--      petit texte
--     GRAND TEXTE
--    ─────────────
--    l i b e l l é
--
-- Le contraste sur un décor clair se règle par niveaux (/ljw contraste 0 à 5), appliqués à chaud
-- à tous les textes déjà créés.
local ADDON, ns = ...

local Style = {}
ns.Style = Style

local FONT_DIR = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\"
local PALE = 0.65          -- part de blanc dans la version pâle d'une couleur
local SPACED_LABELS = true -- WoW n'a pas d'interlettrage : une espace entre chaque lettre des libellés
local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"
local BIG_TEXT = 20        -- à partir de cette taille, ombres et halos s'épaississent
local SCRIM_PAD = 4        -- débord vertical du bandeau sombre

Style.REGULAR = FONT_DIR .. "Oxanium-Regular.ttf"
Style.BOLD = FONT_DIR .. "Oxanium-Bold.ttf"
Style.WHITE = "Interface\\Buttons\\WHITE8X8"
Style.GOOD = { 0.37, 0.95, 1 }      -- cyan
Style.BAD = { 1, 0.42, 0.55 }       -- rose
Style.NEUTRAL = { 0.92, 0.95, 0.96 }

-- WoW ne sait pas flouter : un halo est imité par des copies du texte décalées derrière lui, en
-- anneaux. Un anneau : tint = couleur { r, g, b } ou "text" pour celle du texte ; alpha ; radius =
-- décalage en pixels, plus bigExtra sur les grands textes ; dirs = directions.
-- Essayé puis abandonné le 2026-11-27 : un second anneau sombre plus large (2 à 3 px) autour d'un
-- anneau lumineux. À cette distance les copies se lisent comme un texte dédoublé, pas comme un halo.
local BLACK = { 0, 0, 0 }
local DIAGONALS = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

-- flags : contour de la police. shadow : couleur de l'ombre. deep : ombre de 2 pixels sur les grands
-- textes. scrim : opacité d'un bandeau sombre, fondu sur les côtés, derrière chaque face.
local LEVELS = {
    [0] = { name = "d'origine", flags = "", shadow = { 0, 0.12, 0.16, 0.9 }, scrim = 0 },
    [1] = { name = "ombre forte", flags = "", shadow = { 0, 0, 0, 1 }, deep = true, scrim = 0 },
    [2] = { name = "contour fin", flags = "OUTLINE", shadow = { 0, 0, 0, 1 }, scrim = 0 },
    [3] = { name = "bandeau sombre", flags = "", shadow = { 0, 0, 0, 1 }, scrim = 0.5 },
    [4] = { name = "halo sombre", flags = "", shadow = { 0, 0, 0, 0 }, scrim = 0, rings = {
        { tint = BLACK, alpha = 0.55, radius = 1, bigExtra = 1, dirs = DIAGONALS },
    } },
    [5] = { name = "halo lumineux", flags = "", shadow = { 0, 0, 0, 1 }, scrim = 0, rings = {
        { tint = "text", alpha = 0.45, radius = 1, bigExtra = 1, dirs = DIAGONALS },
    } },
}
local DEFAULT_LEVEL = 4 -- choix de LJ, 2026-11-27

Style.level = DEFAULT_LEVEL
local texts, scrims = {}, {} -- tout ce qui a été créé, pour réappliquer un niveau à chaud

-- Police du texte ; si le fichier est introuvable ou refusé, celle du jeu, avec son contour.
local function SetFont(text, entry, flags)
    local ok = pcall(text.SetFont, text, entry.font, entry.size, flags)
    if not ok or not text:GetFont() then text:SetFont(STANDARD_TEXT_FONT, entry.size, "OUTLINE") end
end

local function TintGhosts(entry)
    if not entry.ghosts then return end
    for _, ghost in ipairs(entry.ghosts) do
        if ghost.active then
            local tint = ghost.tint
            if tint == "text" then
                ghost:SetTextColor(entry.r or 1, entry.g or 1, entry.b or 1, ghost.alpha)
            else
                ghost:SetTextColor(tint[1], tint[2], tint[3], ghost.alpha)
            end
        end
    end
end

-- Copie numéro `index` du texte, créée à la demande. Une copie qui reprend du service reçoit le
-- texte actuellement affiché (qui peut être masqué : il ne fait que transiter).
local function Ghost(entry, index)
    local ghost = entry.ghosts[index]
    if not ghost then
        ghost = entry.owner:CreateFontString(nil, "ARTWORK")
        SetFont(ghost, entry, "")
        entry.ghosts[index] = ghost
    end
    if not ghost.active then
        ghost.active = true
        ghost:SetText(entry.text:GetText())
        ghost:Show()
    end
    return ghost
end

local function ApplyText(entry)
    local level, text = LEVELS[Style.level], entry.text
    SetFont(text, entry, level.flags)
    local big = entry.size >= BIG_TEXT
    if entry.plain then
        -- Texte écrit par le client : pas de copies possibles derrière lui, donc une ombre noire franche.
        text:SetShadowColor(0, 0, 0, 1)
        text:SetShadowOffset(1, -1)
        return
    end
    local offset = level.deep and big and 2 or 1
    text:SetShadowColor(level.shadow[1], level.shadow[2], level.shadow[3], level.shadow[4])
    text:SetShadowOffset(offset, -offset)

    local used = 0
    if level.rings then
        entry.ghosts = entry.ghosts or {}
        for _, ring in ipairs(level.rings) do
            local radius = ring.radius + (big and ring.bigExtra or 0)
            for _, direction in ipairs(ring.dirs) do
                used = used + 1
                local ghost = Ghost(entry, used)
                ghost.tint, ghost.alpha = ring.tint, ring.alpha
                ghost:ClearAllPoints()
                ghost:SetPoint("CENTER", text, "CENTER", direction[1] * radius, direction[2] * radius)
            end
        end
    end
    if not entry.ghosts then return end
    for index = used + 1, #entry.ghosts do
        entry.ghosts[index].active = false
        entry.ghosts[index]:Hide()
    end
    TintGhosts(entry)
end

-- Le texte posé sur un texte du style est recopié sur les copies de son halo, sans que les modules
-- aient à le savoir.
local function Mirror(entry, method)
    local original = entry.text[method]
    entry.text[method] = function(self, ...)
        original(self, ...)
        if entry.ghosts then
            for _, ghost in ipairs(entry.ghosts) do
                if ghost.active then original(ghost, ...) end
            end
        end
    end
end

-- Idem pour la couleur, que les anneaux « couleur du texte » doivent suivre.
local function TrackColor(entry)
    local original = entry.text.SetTextColor
    entry.text.SetTextColor = function(self, r, g, b, a)
        original(self, r, g, b, a)
        entry.r, entry.g, entry.b = r, g, b
        TintGhosts(entry)
    end
end

local function ApplyScrim(scrim)
    local alpha = LEVELS[Style.level].scrim
    scrim.left:SetShown(alpha > 0)
    scrim.right:SetShown(alpha > 0)
    if alpha > 0 then
        local clear, dark = CreateColor(0, 0, 0, 0), CreateColor(0, 0.03, 0.05, alpha)
        scrim.left:SetGradient("HORIZONTAL", clear, dark)
        scrim.right:SetGradient("HORIZONTAL", dark, clear)
    end
end

-- Nom d'un niveau de contraste (0 à 5), ou nil.
function Style.LevelName(level)
    return LEVELS[level] and LEVELS[level].name or nil
end

function Style.SetLevel(level)
    if not LEVELS[level] then return false end
    Style.level = level
    -- Sous pcall : certains textes vivent sur des cadres que le client interdit de retoucher (les
    -- alertes de buff). Ils gardent leur look jusqu'au rechargement, sans bloquer les autres.
    for _, entry in ipairs(texts) do pcall(ApplyText, entry) end
    for _, scrim in ipairs(scrims) do pcall(ApplyScrim, scrim) end
    return true
end

function Style.Spaced(label)
    if not SPACED_LABELS then return label end
    local chars = {}
    for char in label:gmatch(UTF8_CHAR) do chars[#chars + 1] = char end
    return table.concat(chars, " ")
end

-- `plain` : texte que le client écrira lui-même (un temps restant, par exemple). Il ne passe pas par
-- nos SetText, donc pas de halo : seulement une ombre.
function Style.Text(owner, font, size, plain)
    local entry = { text = owner:CreateFontString(nil, "OVERLAY"), owner = owner, font = font, size = size,
        plain = plain }
    texts[#texts + 1] = entry
    if not plain then
        Mirror(entry, "SetText")
        Mirror(entry, "SetFormattedText")
        TrackColor(entry)
    end
    ApplyText(entry)
    return entry.text
end

function Style.FaceHeight(sizes)
    return (sizes.top or 0) + sizes.main + 9 + sizes.label + 3
end

-- Bandeau sombre derrière une face : deux moitiés en dégradé, opaque au centre, transparent aux bords.
local function Scrim(owner, anchor, sizes)
    local half, height = (sizes.scrim or sizes.rule * 1.4) / 2, Style.FaceHeight(sizes) + 2 * SCRIM_PAD
    local scrim = { left = owner:CreateTexture(nil, "BACKGROUND"), right = owner:CreateTexture(nil, "BACKGROUND") }
    scrim.left:SetTexture(Style.WHITE)
    scrim.left:SetSize(half, height)
    scrim.left:SetPoint("TOPRIGHT", anchor, "TOP", 0, SCRIM_PAD)
    scrim.right:SetTexture(Style.WHITE)
    scrim.right:SetSize(half, height)
    scrim.right:SetPoint("TOPLEFT", anchor, "TOP", 0, SCRIM_PAD)
    scrims[#scrims + 1] = scrim
    ApplyScrim(scrim)
    return scrim
end

-- `sizes` : { top, main, label = tailles de police, rule = largeur du trait, scrim = largeur du
-- bandeau sombre (facultatif), plainLabel = le libellé sera écrit par le client }. Sans `top`, la face
-- n'a pas de petit texte. Les éléments sont créés sur `owner` et centrés en haut de `anchor`.
function Style.Face(owner, anchor, sizes)
    local top = sizes.top or 0
    local face = {
        scrim = Scrim(owner, anchor, sizes),
        top = top > 0 and Style.Text(owner, Style.REGULAR, top) or nil,
        main = Style.Text(owner, Style.BOLD, sizes.main),
        label = Style.Text(owner, Style.REGULAR, sizes.label, sizes.plainLabel),
        rule = owner:CreateTexture(nil, "ARTWORK"),
    }
    local ruleY = -(top + sizes.main + 5)
    if face.top then face.top:SetPoint("TOP", anchor, "TOP", 0, 0) end
    face.main:SetPoint("TOP", anchor, "TOP", 0, top > 0 and -(top + 1) or 0)
    face.rule:SetSize(sizes.rule, 1)
    face.rule:SetPoint("TOP", anchor, "TOP", 0, ruleY)
    face.label:SetPoint("TOP", anchor, "TOP", 0, ruleY - 4)
    return face
end

-- Grand texte et trait de la couleur donnée, petit texte et libellé dans sa version pâle.
function Style.Paint(face, color)
    local r, g, b = color[1], color[2], color[3]
    local paleR, paleG, paleB = r + (1 - r) * PALE, g + (1 - g) * PALE, b + (1 - b) * PALE
    face.main:SetTextColor(r, g, b)
    face.rule:SetColorTexture(r, g, b, 1)
    if face.top then face.top:SetTextColor(paleR, paleG, paleB) end
    face.label:SetTextColor(paleR, paleG, paleB)
end

-- Fenêtres ------------------------------------------------------------------------------
-- Les tableaux (caisses, rouleaux) ont un fond sombre : leurs textes n'ont pas besoin de halo.

Style.PANEL = { 0.03, 0.05, 0.07 } -- fond des fenêtres
Style.WINDOW_PAD = 18              -- marge intérieure

-- Texte de fenêtre : sans halo, sur une seule ligne.
function Style.Label(owner, bold, size, justify)
    local text = Style.Text(owner, bold and Style.BOLD or Style.REGULAR, size, true)
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    return text
end

function Style.Fill(owner, layer, r, g, b, a)
    local texture = owner:CreateTexture(nil, layer)
    texture:SetColorTexture(r, g, b, a)
    return texture
end

-- Fenêtre au look commun : fond sombre, liseré cyan en haut, titre, sous-titre, croix. Elle se
-- glisse à la souris et se ferme avec Échap ou la croix. `name` : nom global du cadre, exigé par
-- UISpecialFrames. Rend la fenêtre et son sous-titre, que l'appelant remplit. Elle est visible : à
-- l'appelant de la cacher une fois son contenu posé (des largeurs de texte se mesurent mieux ainsi).
function Style.Window(name, title, width, height)
    local r, g, b = unpack(Style.GOOD)
    local n1, n2, n3 = unpack(Style.NEUTRAL)
    local panel, pad = Style.PANEL, Style.WINDOW_PAD
    local window = CreateFrame("Frame", name, UIParent)
    window:SetSize(width, height)
    window:SetPoint("CENTER")
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    tinsert(UISpecialFrames, name)

    Style.Fill(window, "BACKGROUND", panel[1], panel[2], panel[3], 0.94):SetAllPoints()
    local accent = Style.Fill(window, "BORDER", r, g, b, 1)
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)

    local heading = Style.Label(window, true, 20)
    heading:SetPoint("TOPLEFT", pad, -14)
    heading:SetText(title)
    heading:SetTextColor(n1, n2, n3)
    local subtitle = Style.Label(window, false, 10)
    subtitle:SetPoint("TOPLEFT", pad, -40)

    local close = CreateFrame("Button", nil, window)
    close:SetSize(26, 26)
    close:SetPoint("TOPRIGHT", -8, -8)
    local cross = Style.Label(close, true, 18, "CENTER")
    cross:SetAllPoints()
    cross:SetText("×")
    cross:SetTextColor(n1, n2, n3)
    close:SetScript("OnEnter", function() cross:SetTextColor(r, g, b) end)
    close:SetScript("OnLeave", function() cross:SetTextColor(n1, n2, n3) end)
    close:SetScript("OnClick", function() window:Hide() end)
    return window, subtitle
end

-- Réglage sauvegardé et commande --------------------------------------------------------

local M = ns:NewModule("Style", { contrast = DEFAULT_LEVEL })

function M:OnEnable()
    if not Style.SetLevel(self.db.contrast) then self.db.contrast = Style.level end
end

-- /ljw contraste : liste les niveaux. /ljw contraste <niveau> : en applique un.
function M:Contrast(arg)
    local level = tonumber(arg)
    if level and Style.SetLevel(level) then
        self.db.contrast = level
        ns.Print(("contraste %d : %s."):format(level, LEVELS[level].name))
        return
    end
    ns.Print("contraste des textes (/ljw contraste <niveau>, à comparer avec /ljw unlock)")
    for index = 0, #LEVELS do
        print(("  %d : %s%s"):format(index, LEVELS[index].name, index == Style.level and "  <- actuel" or ""))
    end
end

M.commands = { contraste = M.Contrast }
