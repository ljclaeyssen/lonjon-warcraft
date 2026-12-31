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

-- Cadres peints ---------------------------------------------------------------------------
-- Nouvelle direction (LJ, 2026-12-30) : les fenêtres ont un cadre peint. Une image générée est découpée
-- par tasks/barres/outils/fenetre_commune.py en quatre coins, gardés tels quels, et quatre bords, étirés
-- entre eux ; leurs mesures sont dans Data/Windows.lua. Son choix : le cadre de noyer et laiton
-- (« common ») pour les fenêtres, celui d'acier bleui et d'or (« tracker ») pour les panneaux de suivi.
-- L'or y remplace le cyan.

local WINDOW_ART = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\windows\\"
local WINDOW_RISE = 4    -- ce dont le cadre dépasse au-dessus d'une fenêtre
local SEAM = 1           -- un bord étiré passe d'autant sous ses deux coins : pas de jour entre eux
local SHADE_OUT = 12     -- débord de l'ombre portée autour du cadre
local SHADE_IN = 6       -- ce que les coins de l'ombre prennent sous le cadre
local SHADE_SLICE = 0.375 -- part de la texture d'ombre que prend un coin (24 pixels sur 64)
local SHADE_DROP = 4.5   -- l'ombre tombe de cette hauteur, comme sous les autres cadres peints
local SHADE_ALPHA = 0.6  -- son opacité, tant que le réglage commun (/ljw cadres ombre) n'est pas lu
local INNER = 12         -- largeur de l'assombrissement du fond le long du cadre
local LIFT = 30          -- niveaux de cadre entre une fenêtre et son cadre peint, posé sur le contenu

Style.GOLD = { 1, 0.84, 0.47 }
Style.WHITE_TEXT = { 1, 1, 1 }
Style.painted = true
-- La couleur d'accent des fenêtres : l'or avec les cadres peints, le cyan d'avant sans eux. Une seule
-- table, modifiée sur place à l'activation, pour les modules qui la gardent en variable.
Style.ACCENT = { Style.GOLD[1], Style.GOLD[2], Style.GOLD[3] }

-- L'ombre portée : une texture floue découpée en neuf et étirée autour de `chrome`. Elle est créée
-- sur `owner`, donc sous tout son contenu. Rend ses neuf morceaux.
local function Shade(owner, chrome)
    local slice, size, out, drop = SHADE_SLICE, SHADE_OUT + SHADE_IN, SHADE_OUT, SHADE_DROP
    local parts = {}
    local function Part(u0, u1, v0, v1)
        local part = owner:CreateTexture(nil, "BACKGROUND", nil, -8)
        part:SetTexture(WINDOW_ART .. "shade.tga")
        part:SetTexCoord(u0, u1, v0, v1)
        part:SetVertexColor(0, 0, 0)
        parts[#parts + 1] = part
        return part
    end
    local function Corner(u0, u1, v0, v1, point, x, y)
        local part = Part(u0, u1, v0, v1)
        part:SetSize(size, size)
        part:SetPoint(point, chrome, point, x, y)
        return part
    end
    local function Between(u0, u1, v0, v1, from, fromPoint, to, toPoint)
        local part = Part(u0, u1, v0, v1)
        part:SetPoint("TOPLEFT", from, fromPoint)
        part:SetPoint("BOTTOMRIGHT", to, toPoint)
    end
    local tl = Corner(0, slice, 0, slice, "TOPLEFT", -out, out - drop)
    local tr = Corner(1 - slice, 1, 0, slice, "TOPRIGHT", out, out - drop)
    local bl = Corner(0, slice, 1 - slice, 1, "BOTTOMLEFT", -out, -out - drop)
    local br = Corner(1 - slice, 1, 1 - slice, 1, "BOTTOMRIGHT", out, -out - drop)
    Between(slice, 1 - slice, 0, slice, tl, "TOPRIGHT", tr, "BOTTOMLEFT")
    Between(slice, 1 - slice, 1 - slice, 1, bl, "TOPRIGHT", br, "BOTTOMLEFT")
    Between(0, slice, slice, 1 - slice, tl, "BOTTOMLEFT", bl, "TOPRIGHT")
    Between(1 - slice, 1, slice, 1 - slice, tr, "BOTTOMLEFT", br, "TOPRIGHT")
    Between(slice, 1 - slice, slice, 1 - slice, tl, "BOTTOMRIGHT", br, "TOPLEFT")
    return parts
end

-- Habille `frame` du cadre peint `key` (« common », « tracker »). Le cadre déborde de `frame` : de
-- l'épaisseur de ses bords sur les côtés et en bas, de `rise` en haut. Sa barre de titre descend donc
-- jusqu'à kind.top - rise sous le haut de `frame` : rien d'autre ne doit s'y trouver. Rend un cadre
-- enfant posé au-dessus du contenu, avec .titleX et .titleY (où poser un titre, depuis son coin haut
-- gauche), .kind et .rise ; ou nil si les cadres peints sont coupés ou si celui-ci n'existe pas.
-- `level` : niveau de cadre à lui donner, pour une fenêtre du jeu dont le titre et la croix vivent à
-- un niveau connu ; sinon il se pose LIFT niveaux au-dessus de `frame`.
function Style.Dress(frame, key, rise, level)
    local kind = Style.painted and ns.Windows and ns.Windows[key]
    if not kind then return nil end
    local chrome = CreateFrame("Frame", nil, frame)
    chrome:SetPoint("TOPLEFT", frame, "TOPLEFT", -kind.left, rise)
    chrome:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", kind.right, -kind.bottom)
    chrome:SetFrameLevel(level or (frame:GetFrameLevel() + LIFT))
    chrome.kind, chrome.rise = kind, rise
    -- Le milieu de la barre de titre : elle est en retrait de kind.bar quand un ornement de coin la dépasse.
    chrome.titleX, chrome.titleY = kind.ornament + 5, -(kind.bar + (kind.top - kind.bar) / 2)
    local dir = WINDOW_ART .. kind.dir .. "\\"

    local function Piece(name, sublevel)
        local piece = chrome:CreateTexture(nil, "ARTWORK", nil, sublevel)
        piece:SetTexture(dir .. name .. ".tga")
        return piece
    end
    -- Chaque morceau est dans le coin haut gauche de sa texture : spec = { largeur, hauteur, u, v }.
    local function Corner(name, point)
        local spec = kind[name]
        local piece = Piece(name, 2)
        piece:SetSize(spec[1], spec[2])
        piece:SetTexCoord(0, spec[3], 0, spec[4])
        piece:SetPoint(point)
        return piece
    end
    local tl, tr = Corner("tl", "TOPLEFT"), Corner("tr", "TOPRIGHT")
    local bl, br = Corner("bl", "BOTTOMLEFT"), Corner("br", "BOTTOMRIGHT")
    local top = Piece("top", 1)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT", -SEAM, 0)
    top:SetPoint("TOPRIGHT", tr, "TOPLEFT", SEAM, 0)
    top:SetHeight(kind.edgeTop[1])
    top:SetTexCoord(0, 1, 0, kind.edgeTop[2])
    local bottom = Piece("bottom", 1)
    bottom:SetPoint("BOTTOMLEFT", bl, "BOTTOMRIGHT", -SEAM, 0)
    bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT", SEAM, 0)
    bottom:SetHeight(kind.edgeBottom[1])
    bottom:SetTexCoord(0, 1, 0, kind.edgeBottom[2])
    local left = Piece("left", 1)
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT", 0, SEAM)
    left:SetPoint("BOTTOMLEFT", bl, "TOPLEFT", 0, -SEAM)
    left:SetWidth(kind.edgeLeft[1])
    left:SetTexCoord(0, kind.edgeLeft[2], 0, 1)
    local right = Piece("right", 1)
    right:SetPoint("TOPRIGHT", tr, "BOTTOMRIGHT", 0, SEAM)
    right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT", 0, -SEAM)
    right:SetWidth(kind.edgeRight[1])
    right:SetTexCoord(0, kind.edgeRight[2], 0, 1)
    -- Pour qui veut retoucher le cadre (la fenêtre de métier perce son bord droit devant les onglets du jeu).
    chrome.corners = { tl = tl, tr = tr, bl = bl, br = br }
    chrome.edges = { top = top, bottom = bottom, left = left, right = right }
    chrome.seam, chrome.dir = SEAM, dir

    -- Le fond de l'ouverture, assombri le long du cadre.
    local open, panel = kind.top - rise, kind.panel
    local fill = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    fill:SetColorTexture(panel[1], panel[2], panel[3], 0.96)
    fill:SetPoint("TOPLEFT", frame, "TOPLEFT", -1, 1 - open)
    fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 1, -1)
    local clear, dark = CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.5)
    local function Dim(orientation, from, to, first, second, across)
        local dim = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
        dim:SetTexture(Style.WHITE)
        dim:SetGradient(orientation, from, to)
        dim:SetPoint(first, frame, first, 0, (first == "TOPLEFT" or first == "TOPRIGHT") and -open or 0)
        dim:SetPoint(second, frame, second, 0, (second == "TOPLEFT" or second == "TOPRIGHT") and -open or 0)
        if across then dim:SetHeight(INNER) else dim:SetWidth(INNER) end
    end
    Dim("VERTICAL", clear, dark, "TOPLEFT", "TOPRIGHT", true)        -- sous la barre de titre
    Dim("VERTICAL", dark, clear, "BOTTOMLEFT", "BOTTOMRIGHT", true)
    Dim("HORIZONTAL", dark, clear, "TOPLEFT", "BOTTOMLEFT", false)
    Dim("HORIZONTAL", clear, dark, "TOPRIGHT", "BOTTOMRIGHT", false)

    -- La souris prend la fenêtre par son cadre aussi. Sous pcall : une fenêtre du jeu peut le refuser.
    pcall(frame.SetHitRectInsets, frame, -kind.left, -kind.right, -rise, -kind.bottom)

    local shade = Shade(frame, chrome)
    local function Tint()
        local alpha = ns.ResourceArt and ns.ResourceArt.shadowAlpha or SHADE_ALPHA
        for _, part in ipairs(shade) do part:SetAlpha(alpha) end
    end
    chrome:SetScript("OnShow", Tint)
    Tint()
    return chrome
end

-- La croix d'un cadre peint, dans sa douille ; une lueur dorée au survol. Si l'image ne porte pas la
-- croix, elle est écrite.
function Style.Close(chrome, onClick)
    local kind, gold = chrome.kind, Style.GOLD
    local close = CreateFrame("Button", nil, chrome)
    close:SetSize(22, 22)
    close:SetPoint("CENTER", chrome, "TOPRIGHT", -kind.socket[1], -kind.socket[2])
    local glow = close:CreateTexture(nil, "HIGHLIGHT")
    glow:SetTexture(WINDOW_ART .. "glow.tga")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(gold[1], gold[2], gold[3], 0.55)
    glow:SetPoint("TOPLEFT", -5, 5)
    glow:SetPoint("BOTTOMRIGHT", 5, -5)
    if kind.cross then
        local cross = Style.Label(close, true, 14, "CENTER")
        cross:SetPoint("CENTER", 0, 0)
        cross:SetText("×")
        cross:SetTextColor(gold[1], gold[2], gold[3])
    end
    close:SetScript("OnClick", onClick)
    return close
end

-- Fenêtre au look commun : cadre peint, titre dans sa barre, sous-titre, croix ; sans les cadres
-- peints (/ljw fenetres), l'aspect d'avant : fond sombre, liseré cyan en haut. Elle se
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

    local chrome = Style.Dress(window, "common", WINDOW_RISE)
    if chrome then
        local gold = Style.GOLD
        local heading = Style.Label(chrome, true, 15)
        heading:SetPoint("LEFT", chrome, "TOPLEFT", chrome.titleX, chrome.titleY)
        heading:SetText(title)
        heading:SetTextColor(gold[1], gold[2], gold[3])
        Style.Close(chrome, function() window:Hide() end)
        local subtitle = Style.Label(window, false, 10)
        subtitle:SetPoint("TOPLEFT", pad, -40)
        return window, subtitle
    end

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

local M = ns:NewModule("Style", { contrast = DEFAULT_LEVEL, painted = true })

function M:OnEnable()
    if not Style.SetLevel(self.db.contrast) then self.db.contrast = Style.level end
    -- Ce module est le premier activé : les fenêtres des autres ne sont pas encore bâties.
    Style.painted = self.db.painted ~= false
    if not Style.painted then
        local accent, cyan = Style.ACCENT, Style.GOOD
        accent[1], accent[2], accent[3] = cyan[1], cyan[2], cyan[3]
    end
end

-- /ljw fenetres : cadres peints, ou l'aspect d'avant. Les fenêtres ne sont bâties qu'une fois : le
-- changement se voit après /reload.
function M:Windows()
    self.db.painted = not self.db.painted
    ns.Print(("fenêtres : %s. /reload pour l'appliquer."):format(self.db.painted and "cadres peints" or "aspect d'avant (fond sombre, liseré cyan)"))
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

M.commands = { contraste = M.Contrast, fenetres = M.Windows }
