-- ResourceArt.lua : l'habillage peint d'une barre de ressource, un thème par classe.
--
-- Demande de LJ (2026-12-29), après avoir vu Opulent Casting Bars : des barres de ressource peintes. Ses
-- choix : tout peint, un thème par classe, cadre et remplissage au thème, et quatre mouvements (remplissage
-- qui coule, lueur au bout, particules, éclats). Les neuf classes ont leur barre peinte, plus sobre que le
-- cadre du joueur (LJ, 2026-12-29 : « pas besoin de les faire bling-bling comme les cadres »).
-- Les neuf classes ont en plus leur cadre de joueur (Modules/UnitFrames.lua), au gabarit commun Art.legacy.
--
-- Même principe qu'Opulent, aucune de ses images : des couches empilées sur une toile commune.
--
--     fond          Textures/resources/<thème>/back.tga    la matière de la barre vide
--     remplissage   .../fill.tga                           la barre pleine, en bande qui boucle
--     cadre         .../frame.tga                          l'ornement, troué au milieu, par-dessus
--     masque        .../mask.tga                           la forme du trou : fond et remplissage n'en sortent pas
--
-- Les images des thèmes viennent du générateur d'images de Figma (2026-12-29), détourées et raccordées par
-- script ; la lueur et la particule (Textures/resources/glow.tga, mote.tga) sont dessinées par script, en
-- blanc, et teintées ici à la couleur du thème.
--
-- La ressource est masquée par le jeu : le code ne sait pas où en est la barre. Le remplissage est donc
-- posé en entier dans un cadre à découpe accroché à la texture d'une barre du jeu rendue invisible : c'est
-- le jeu qui découvre l'image, sans la déformer (procédé de Modules/Absorb.lua et StatCells.lua, vu marcher).
-- La lueur et les particules sont accrochées au même bord ; la lueur de barre pleine est un second cadre à
-- découpe, sur une barre bornée de (maximum - 1) à maximum, comme nos points de combo.
--
-- Non constaté sur ce client au moment de l'écriture : le masque sur une texture d'un autre cadre (chaque
-- cadre crée donc le sien), la répétition horizontale d'une texture décalée par SetTexCoord.
local ADDON, ns = ...

local Style = ns.Style

local Art = {}
ns.ResourceArt = Art

local DIR = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\resources\\"
local CANVAS_W, CANVAS_H = 1024, 256 -- la toile sur laquelle cadre et masque sont dessinés
local TUCK = 3                       -- fond et remplissage passent de 3 sous le bord du cadre
local OPENING = 16                   -- hauteur de l'ouverture d'une barre, la même pour toutes les classes
Art.dir, Art.canvasWidth, Art.canvasHeight, Art.tuck = DIR, CANVAS_W, CANVAS_H, TUCK -- pour Modules/UnitFrames.lua
local STRIP = 3                      -- hauteur du liseré de la règle des cinq secondes
local MOTES = 6
local FLASH_TIME, FLASH_ALPHA = 0.45, 0.6
local PULSE_LOW, PULSE_HIGH, PULSE_SPEED = 0.08, 0.26, 2.6 -- lueur de barre pleine
local UNDER_ALPHA = 0.4              -- la part que le sort en cours va consommer, plus pâle

-- `hole` : le trou du cadre de barre dans la toile (gauche, haut, droite, bas), mesuré par le script de découpe.
-- `crest`, `rim`, `side` : ce que les ornements dépassent au-dessus et au-dessous du trou, en pixels de toile ; ils
-- servent à écarter ce qui se pose contre la barre (une seconde barre, les points de combo).
-- BAR_HOLE : le gabarit commun des barres. Les cadres de barre faits à partir du 2026-12-29 y sont ajustés
-- par tasks/barres/outils/build.py (les rails sont étirés, pas les ornements) : toutes les classes ont une
-- ouverture de 230 x 16 (demande de LJ : mêmes dimensions partout). La barre du prêtre, plus ancienne, a son
-- propre trou, étiré d'un pour cent pour tomber sur la même ouverture.
local BAR_HOLE = { 224, 126, 799, 166 }
-- `legacy` : la classe a son cadre de joueur (legacy.tga, legacyring.tga, legacymask.tga), monté par
-- Modules/UnitFrames.lua avec la même matière (fill.tga, back.tga).
Art.themes = {
    PRIEST = {
        dir = "priest",
        hole = { 141, 137, 883, 188 }, crest = 108, rim = 38,
        width = 230,              -- largeur de l'ouverture à l'écran
        fillAspect = 8,           -- largeur sur hauteur de l'image du remplissage
        speed = 0.05,             -- défilement, en largeurs d'image par seconde
        light = { 1, 0.95, 0.8 }, -- éclats, lueur du bord, particules, lueur de barre pleine
        legacy = true,
    },
    WARRIOR = { dir = "warrior", hole = BAR_HOLE, crest = 38, rim = 66, side = 140, width = 230, fillAspect = 8, speed = 0.07,
        light = { 1, 0.62, 0.38 }, legacy = true },
    PALADIN = { dir = "paladin", hole = BAR_HOLE, crest = 70, rim = 30, side = 69, width = 230, fillAspect = 8, speed = 0.05,
        light = { 1, 0.86, 0.78 }, legacy = true },
    HUNTER = { dir = "hunter", hole = BAR_HOLE, crest = 64, rim = 78, side = 100, width = 230, fillAspect = 8, speed = 0.05,
        light = { 0.78, 1, 0.59 }, legacy = true },
    ROGUE = { dir = "rogue", hole = BAR_HOLE, crest = 66, rim = 39, side = 80, width = 230, fillAspect = 8, speed = 0.06,
        light = { 1, 0.86, 0.43 }, legacy = true },
    SHAMAN = { dir = "shaman", hole = BAR_HOLE, crest = 87, rim = 32, side = 104, width = 230, fillAspect = 8, speed = 0.06,
        light = { 0.59, 0.86, 1 }, legacy = true },
    MAGE = { dir = "mage", hole = BAR_HOLE, crest = 47, rim = 24, side = 71, width = 230, fillAspect = 8, speed = 0.05,
        light = { 0.86, 0.75, 1 }, legacy = true },
    WARLOCK = { dir = "warlock", hole = BAR_HOLE, crest = 72, rim = 33, side = 93, width = 230, fillAspect = 8, speed = 0.06,
        light = { 0.82, 0.59, 1 }, legacy = true },
    DRUID = { dir = "druid", hole = BAR_HOLE, crest = 70, rim = 34, side = 91, width = 230, fillAspect = 8, speed = 0.05,
        light = { 1, 0.75, 0.43 }, legacy = true },
}

function Art.For(class)
    return class and Art.themes[class] or nil
end

-- Le thème de la classe, seulement s'il a une barre de ressource peinte.
function Art.ForBar(class)
    local theme = Art.For(class)
    return theme and theme.hole and theme or nil
end

-- Le gabarit du cadre du joueur, en unités d'écran. Le même pour toutes les classes (demande de LJ,
-- 2026-12-29 : « faut que tous les cadres de chaque classe aient exactement les mêmes dimensions pour pas
-- ruiner mes réglages d'interface »). Les images de chaque classe sont ajustées à ce gabarit par
-- tasks/barres/outils/legacy.py, où les mêmes nombres sont écrits en pixels de toile (deux par unité) :
-- ne pas changer l'un sans l'autre, ni sans refaire toutes les classes.
Art.legacy = {
    width = 512, height = 256,               -- la toile (1024 x 512 pixels)
    ringLeft = 152, ringTop = 96, ring = 64, -- l'ouverture de l'anneau, où va le portrait
    windowLeft = 230, windowTop = 111, windowWidth = 130, windowHeight = 34,
    name = 10, health = 15, power = 7,       -- les trois rangées de la fenêtre, séparées d'un trait
    line = 1,                                -- ce trait
    pastille = 19, pastilleOut = 25,         -- la pastille du niveau : son côté, son écart au centre de l'anneau
    neutral = "neutral",                     -- le cadre des classes sans thème, à notre style
}

-- Pose la région sur l'ouverture de la barre, en débordant de `tuck`.
local function Cover(region, section, tuck)
    region:SetPoint("TOPLEFT", section, "TOPLEFT", -tuck, tuck)
    region:SetPoint("BOTTOMRIGHT", section, "BOTTOMRIGHT", tuck, -tuck)
end

-- Le masque du trou, créé par le cadre qui porte la texture à masquer.
local function HoleMask(owner, canvas, path)
    local mask = owner:CreateMaskTexture()
    mask:SetTexture(path, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(canvas)
    return mask
end

-- Un cadre à découpe dont le bord droit est celui du remplissage de `bar` : ce qu'il contient se découvre
-- avec la ressource. Il commence un peu à gauche de l'ouverture, pour n'avoir jamais une largeur nulle.
local function Clip(parent, section, bar, lead, tuck)
    local clip = CreateFrame("Frame", nil, parent)
    clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT", section, "TOPLEFT", -lead, tuck)
    clip:SetPoint("BOTTOMRIGHT", bar:GetStatusBarTexture(), "BOTTOMRIGHT", 0, -tuck)
    return clip
end

local function Glow(owner, path, color)
    local texture = owner:CreateTexture(nil, "ARTWORK")
    texture:SetTexture(path)
    texture:SetVertexColor(color[1], color[2], color[3])
    texture:SetBlendMode("ADD")
    return texture
end

local Paint = {}
Paint.__index = Paint

local function Build(art, section, theme, bar, under)
    local hole = theme.hole
    local scale = theme.width / (hole[3] - hole[1])
    -- La hauteur est imposée : l'image est étirée de quelques pour cent pour que son trou y tombe, et toutes
    -- les classes ont une barre de la même taille.
    local height = OPENING
    local scaleY = height / (hole[4] - hole[2])
    local dir = DIR .. theme.dir .. "\\"
    local light = theme.light
    local paint = setmetatable({ theme = theme, section = section, width = theme.width, height = height,
        padLeft = (theme.side or hole[1]) * scale, padRight = (theme.side or (CANVAS_W - hole[3])) * scale,
        above = (theme.crest or hole[2]) * scaleY, below = (theme.rim or (CANVAS_H - hole[4])) * scaleY,
        offset = 0, flashAt = -FLASH_TIME, motes = {} }, Paint)

    -- La toile : le trou du cadre tombe exactement sur l'ouverture.
    art:SetSize(CANVAS_W * scale, CANVAS_H * scaleY)
    art:SetPoint("TOPLEFT", section, "TOPLEFT", -hole[1] * scale, hole[2] * scaleY)
    art:SetFrameLevel(bar:GetFrameLevel() + 1)
    paint.art = art

    local back = art:CreateTexture(nil, "BACKGROUND")
    back:SetTexture(dir .. "back.tga")
    Cover(back, section, TUCK)
    back:AddMaskTexture(HoleMask(art, art, dir .. "mask.tga"))

    -- Le remplissage. Pour le mana il est posé deux fois : pâle jusqu'à la ressource (`under`), plein jusqu'à
    -- ce qu'il en restera après le sort en cours (`bar`).
    paint.repeats = (theme.width + 2 * TUCK) / ((height + 2 * TUCK) * theme.fillAspect)
    paint.fills = {}
    local sources = under and { { under, UNDER_ALPHA }, { bar, 1 } } or { { bar, 1 } }
    for index, source in ipairs(sources) do
        local clip = Clip(art, section, source[1], TUCK + 1, TUCK)
        clip:SetFrameLevel(art:GetFrameLevel() + index)
        local fill = clip:CreateTexture(nil, "ARTWORK")
        fill:SetTexture(dir .. "fill.tga", "REPEAT", "CLAMP")
        Cover(fill, section, TUCK)
        fill:SetAlpha(source[2])
        fill:AddMaskTexture(HoleMask(clip, art, dir .. "mask.tga"))
        paint.fills[index] = fill
    end

    -- Lueur de barre pleine : une barre du jeu bornée de (maximum - 1) à maximum découvre un voile clair.
    local full = CreateFrame("StatusBar", nil, art)
    full:SetStatusBarTexture(Style.WHITE)
    full:SetStatusBarColor(1, 1, 1, 0)
    full:SetAllPoints(section)
    full:SetMinMaxValues(0, 1)
    full:SetValue(0)
    paint.full = full
    local fullClip = Clip(art, section, full, 1, 0)
    fullClip:SetFrameLevel(art:GetFrameLevel() + 3)
    local veil = fullClip:CreateTexture(nil, "ARTWORK")
    veil:SetColorTexture(light[1], light[2], light[3], 1)
    veil:SetBlendMode("ADD")
    veil:SetAllPoints(section) -- pas de débord : rien dans le pixel d'avance du cadre à découpe
    veil:SetAlpha(PULSE_LOW)
    veil:AddMaskTexture(HoleMask(fullClip, art, dir .. "mask.tga"))
    paint.veil = veil

    -- Au-dessus du remplissage, sous le cadre : liseré de la règle, éclat, lueur du bord, particules.
    local shine = CreateFrame("Frame", nil, art)
    shine:SetAllPoints(art)
    shine:SetFrameLevel(art:GetFrameLevel() + 4)
    local shineMask = HoleMask(shine, art, dir .. "mask.tga")
    local bad = Style.BAD
    local strip = shine:CreateTexture(nil, "ARTWORK", nil, 1)
    strip:SetColorTexture(bad[1], bad[2], bad[3], 1)
    strip:SetPoint("BOTTOMLEFT", section, "BOTTOMLEFT", 0, 0)
    strip:SetHeight(STRIP)
    strip:AddMaskTexture(shineMask)
    strip:Hide()
    paint.strip = strip
    local flash = shine:CreateTexture(nil, "ARTWORK", nil, 2)
    flash:SetColorTexture(light[1], light[2], light[3], 1)
    flash:SetBlendMode("ADD")
    Cover(flash, section, TUCK)
    flash:AddMaskTexture(shineMask)
    flash:SetAlpha(0)
    paint.flash = flash

    local edge = bar:GetStatusBarTexture()
    paint.edge = edge
    local spark = Glow(shine, DIR .. "glow.tga", light)
    spark:SetSize(height * 1.6, height * 3)
    spark:SetPoint("CENTER", edge, "RIGHT", 0, 0)
    spark:SetAlpha(0.85)
    for index = 1, MOTES do
        local mote = { texture = Glow(shine, DIR .. "mote.tga", light), age = 0, life = 0 }
        mote.texture:SetAlpha(0)
        paint.motes[index] = mote
    end

    local top = CreateFrame("Frame", nil, art)
    top:SetAllPoints(art)
    top:SetFrameLevel(art:GetFrameLevel() + 5)
    local frame = top:CreateTexture(nil, "ARTWORK")
    frame:SetTexture(dir .. "frame.tga")
    frame:SetAllPoints(art)
    paint.top = top
    return paint
end

-- `section` : le cadre de la barre, que l'appelant met à la taille de l'ouverture (paint.width, paint.height).
-- `bar` : la barre du jeu qui suit la ressource ; `under` (facultative) : celle qui montre aussi la part du
-- sort en cours. Rend l'habillage, ou rien et l'erreur : ce qui a pu être créé avant l'erreur est caché.
function Art.New(section, theme, bar, under)
    local art = CreateFrame("Frame", nil, section)
    local ok, result = pcall(Build, art, section, theme, bar, under)
    if ok then return result end
    art:Hide()
    return nil, result
end

function Paint:SetShown(shown)
    self.art:SetShown(shown)
    if not shown then self.strip:Hide() end
end

-- Un éclat sur toute la barre, qui retombe de lui-même.
function Paint:Flash()
    self.flashAt = GetTime()
end

-- `value` peut être masquée : elle est confiée à la barre, jamais comparée.
function Paint:SetFull(value, max)
    self.full:SetMinMaxValues(max - 1, max)
    pcall(self.full.SetValue, self.full, value)
end

-- Une particule repart du bord de la progression : elle monte, dérive, et s'éteint.
local function Respawn(mote, height)
    mote.age = 0
    mote.life = 0.9 + math.random() * 1.1
    mote.x = -8 + math.random() * 12
    mote.y = (math.random() - 0.5) * height
    mote.dx = -6 + math.random() * 10
    mote.dy = 10 + math.random() * 16
    mote.peak = 0.35 + math.random() * 0.55
    local size = 5 + math.random() * 6
    mote.texture:SetSize(size, size)
end

-- À chaque image : le remplissage coule, l'éclat retombe, la lueur de barre pleine respire, les particules montent.
function Paint:Animate(elapsed, now)
    local theme = self.theme
    self.offset = (self.offset - elapsed * theme.speed) % 1
    for _, fill in ipairs(self.fills) do
        fill:SetTexCoord(self.offset, self.offset + self.repeats, 0, 1)
    end

    local since = (now - self.flashAt) / FLASH_TIME
    local alpha = since < 1 and FLASH_ALPHA * (1 - since) or 0
    if alpha ~= self.flashAlpha then
        self.flashAlpha = alpha
        self.flash:SetAlpha(alpha)
    end
    self.veil:SetAlpha(PULSE_LOW + (PULSE_HIGH - PULSE_LOW) * (0.5 + 0.5 * math.sin(now * PULSE_SPEED)))

    for _, mote in ipairs(self.motes) do
        mote.age = mote.age + elapsed
        if mote.age >= mote.life then Respawn(mote, self.height) end
        local along = mote.age / mote.life
        mote.texture:ClearAllPoints()
        mote.texture:SetPoint("CENTER", self.edge, "RIGHT", mote.x + mote.dx * along, mote.y + mote.dy * along)
        mote.texture:SetAlpha(mote.peak * math.sin(math.pi * along))
    end
end
