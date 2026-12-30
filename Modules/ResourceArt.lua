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
-- ouverture de 230 x 16 (demande de LJ : mêmes dimensions partout). La barre du prêtre, la première
-- faite, avait son propre trou ; refaite le 2026-12-29 pour aller avec sa barre d'incantation et son cadre
-- (or, émail blanc, saphirs, ni ailes ni soleil), elle est au gabarit commun comme les autres.
local BAR_HOLE = { 224, 126, 799, 166 }
-- `legacy` : la classe a son cadre de joueur (legacy.tga, legacyring.tga, legacymask.tga), monté par
-- Modules/UnitFrames.lua avec la même matière (fill.tga, back.tga).
Art.themes = {
    PRIEST = {
        dir = "priest",
        hole = BAR_HOLE, crest = 14, rim = 14, side = 18,
        width = 230,              -- largeur de l'ouverture à l'écran
        fillAspect = 8,           -- largeur sur hauteur de l'image du remplissage
        speed = 0.05,             -- défilement, en largeurs d'image par seconde
        light = { 1, 0.95, 0.8 }, -- éclats, lueur du bord, particules, lueur de barre pleine
        legacy = true,
        -- L'aura de la barre de mana : voile qui respire et étincelles hors de la règle des cinq secondes,
        -- soleils de rayons aux deux bouts quand le mana est plein (`offset` : de combien leur centre sort
        -- de l'ouverture ; `size` : leur taille).
        -- Plus de particules partout (LJ, 2026-12-30 : « côté shadow comme normal, ça mérite un poil plus de
        -- particules ») : 8 étincelles sur la barre au lieu de 5, 16 autour du portrait au lieu de 10
        -- (`ringMotes`), et des étincelles qui montent des ailes et du soleil.
        aura = { bloom = 0.22, motes = 8, full = { offset = 6, size = 33 } },
        ringMotes = 16,
        -- Lumières animées du cadre du joueur (Modules/UnitFrames.lua), en unités du gabarit depuis son coin
        -- haut gauche. `breath` : force du souffle de lumière sur tout le cadre ; `mist` : la brume de lumière
        -- derrière le cadre (son rectangle, fondu vers les bords, et sa force) ; `glows` : les foyers de lumière (`rays` : rayons qui tournent ; `motes` : étincelles
        -- qui montent de `rise` ; `medal` : une image posée au cœur du foyer, de diamètre `size`).
        -- Cadre allégé le 2026-12-29 (LJ : « on peut sûrement enlever l'encensoir et le bouquin, et les
        -- ailes à droite, pour mettre peut-être un truc glow animé ») : il ne reste que l'anneau, son soleil
        -- et les ailes de gauche ; à droite, le soleil animé de la barre d'incantation sacrée.
        -- Pas de reflet qui traverse le métal : LJ n'en veut pas sur le cadre (« l'effet brillant qui passe le
        -- long du truc j'aime pas »), il a demandé une brume de lumière à la place.
        fx = { breath = 0.08, mist = { x = 40, y = 5, w = 400, h = 246, alpha = 0.5 },
            glows = {
                { x = 368, y = 128, size = 20, rays = true, medal = "holy\\medal.tga", motes = 2, rise = 18 }, -- le soleil du bout de la fenêtre
                -- Les deux ailes : des étincelles seulement, sans halo ni cœur (`halo`, `core` : leur force).
                { x = 116, y = 96, size = 30, motes = 3, rise = 26, halo = 0, core = 0 },
                { x = 118, y = 164, size = 30, motes = 3, rise = 26, halo = 0, core = 0 },
            } },
    },
    WARRIOR = { dir = "warrior", hole = BAR_HOLE, crest = 15, rim = 16, side = 24, width = 230, fillAspect = 8, speed = 0.07,
        light = { 1, 0.62, 0.38 }, legacy = true,
        -- Le guerrier, refait à l'image du prêtre (LJ, 2026-12-29 : « tout ce qu'on a fait pour évoluer le
        -- prêtre, go le faire sur le war en équivalent »). Barre de rage : pas de règle des cinq secondes ; le
        -- voile et les braises chauffent avec la rage (`heat`), le foyer de gauche aussi, celui de droite
        -- s'allume à rage pleine. Cadre : une brume de braise, la braise animée au bout de la fenêtre, et
        -- les lueurs des deux armes avec leurs étincelles.
        aura = { bloom = 0.32, motes = 6, heat = true, full = { offset = 6, size = 33 } },
        fx = { breath = 0.08, mist = { x = 40, y = 20, w = 400, h = 220, alpha = 0.4 },
            glows = {
                { x = 369, y = 128, size = 20, rays = true, medal = "warrior\\medal.tga" }, -- la braise du bout de la fenêtre
                { x = 117, y = 160, size = 16, motes = 4, rise = 30 },                      -- la hache
                { x = 108, y = 95, size = 10, motes = 2, rise = 22 },                       -- l'épée
            } } },
    PALADIN = { dir = "paladin", hole = BAR_HOLE, crest = 70, rim = 30, side = 69, width = 230, fillAspect = 8, speed = 0.05,
        light = { 1, 0.86, 0.78 }, legacy = true },
    HUNTER = { dir = "hunter", hole = BAR_HOLE, crest = 64, rim = 78, side = 100, width = 230, fillAspect = 8, speed = 0.05,
        light = { 0.78, 1, 0.59 }, legacy = true },
    -- Le voleur, allégé par retouche des images (LJ, 2026-12-30 : « le portrait bougera pas, y a que la dague
    -- à droite du cadre de nom / HP à enlever. Faudra refaire la barre d'énergie oui, mais simplement en
    -- enlevant le masque et les dagues ») : tasks/barres/outils/voleur_sobre.py. La barre n'a plus que ses
    -- rails et ses embouts en flèche (66 / 39 / 80 avant).
    -- Puis le poison (LJ, 2026-12-30 : « et particule-moi ça à balle, si tu peux faire des particules qui font
    -- effet poison qui tombent ou autre »), en vert (`color`), sur le cadre : une fumée verte, des
    -- gouttes qui tombent des deux dagues (`drops`, `fall`, `spread` : la demi-largeur où elles naissent),
    -- des bulles qui montent des fioles, les yeux de la capuche qui luisent, et autour du portrait des
    -- particules vertes plus nombreuses, qui tombent au lieu de monter (`ringColor`, `ringDrift`).
    ROGUE = { dir = "rogue", hole = BAR_HOLE, crest = 22, rim = 21, side = 34, width = 230, fillAspect = 8, speed = 0.06,
        light = { 1, 0.86, 0.43 }, legacy = true,
        -- La barre, elle, garde des particules classiques (LJ, après avoir vu les gouttes dessous :
        -- « particules classiques sur la barre d'énergie ») : étincelles qui montent et voile léger, à la
        -- couleur du thème. Le poison reste sur le cadre.
        aura = { bloom = 0.14, motes = 10 },
        ringMotes = 26, ringColor = { 0.5, 1, 0.22 }, ringDrift = -2.5,
        fx = { color = { 0.5, 1, 0.22 }, breath = 0.06, mist = { x = 60, y = 30, w = 220, h = 200, alpha = 0.5 },
            glows = {
                { x = 124, y = 84, size = 14, halo = 0.7, core = 0.5, drops = 7, fall = 30, spread = 12 },  -- la dague du haut
                { x = 125, y = 184, size = 14, halo = 0.7, core = 0.5, drops = 7, fall = 26, spread = 14 }, -- celle du bas
                { x = 154, y = 150, size = 10, halo = 0.8, core = 0.6, motes = 5, rise = 20 },              -- les fioles
                { x = 183, y = 84, size = 7, halo = 0.9, core = 0.9 },                                      -- les yeux de la capuche
            } } },
    SHAMAN = { dir = "shaman", hole = BAR_HOLE, crest = 87, rim = 32, side = 104, width = 230, fillAspect = 8, speed = 0.06,
        light = { 0.59, 0.86, 1 }, legacy = true },
    MAGE = { dir = "mage", hole = BAR_HOLE, crest = 47, rim = 24, side = 71, width = 230, fillAspect = 8, speed = 0.05,
        light = { 0.86, 0.75, 1 }, legacy = true },
    WARLOCK = { dir = "warlock", hole = BAR_HOLE, crest = 72, rim = 33, side = 93, width = 230, fillAspect = 8, speed = 0.06,
        light = { 0.82, 0.59, 1 }, legacy = true },
    DRUID = { dir = "druid", hole = BAR_HOLE, crest = 70, rim = 34, side = 91, width = 230, fillAspect = 8, speed = 0.05,
        light = { 1, 0.75, 0.43 }, legacy = true },
}

-- La forme d'ombre du prêtre (LJ, 2026-12-30 : « on va avoir un petit souci avec le thème du prêtre, c'est
-- que des fois je mets la forme d'ombre »). Le thème a une déclinaison par forme : mêmes pièces, mêmes
-- mesures, mêmes effets, autres couleurs. Les images de « priestshadow » sont celles du prêtre recolorées
-- par tasks/barres/outils/ombre.py (métal violet sombre, plumes de corbeau, l'ombre qui coule), et le
-- soleil du bout de la fenêtre y devient une éclipse : son cœur reste sombre (`core`).
-- La forme : GetShapeshiftFormID() rend 28 en forme d'ombre et rien hors de forme, sur ce client (relevé
-- dans l'addon ShadowpriestExecute installé chez LJ, essai en jeu du 2026-11-11 ; la barre de postures du
-- prêtre y est vide, on ne peut donc pas passer par elle). Non constaté par nous.
local SHADOWFORM = 28
do
    local priest, shadow = Art.themes.PRIEST, {}
    for key, value in pairs(priest) do shadow[key] = value end
    shadow.dir = "priestshadow"
    shadow.light = { 0.74, 0.54, 1 }
    -- L'anneau, lui, est une image à part (LJ, 2026-12-30 : « refaire juste un anneau de portrait avec des
    -- tentacules du Vide ») : obsidienne, argent terni, runes violettes, tentacules à gauche à la place des
    -- ailes. Monté par tasks/barres/outils/anneau_ombre.py sur la plaque recolorée, au gabarit commun ; ce
    -- script donne aussi la place des trois tentacules, où luisent des foyers d'où montent des étincelles.
    shadow.fx = { breath = 0.08, mist = priest.fx.mist,
        glows = {
            { x = 368, y = 128, size = 20, rays = true, medal = "priestshadow\\medal.tga", core = 0.2, motes = 2, rise = 18 }, -- l'éclipse
            { x = 123, y = 104, size = 10, motes = 3, rise = 22, core = 0.5 },                           -- tentacule du haut
            { x = 109, y = 127, size = 10, motes = 3, rise = 22, core = 0.5 },                           -- celui du milieu
            { x = 123, y = 166, size = 10, motes = 3, rise = 22, core = 0.5 },                           -- celui du bas
        } }
    priest.forms = { [SHADOWFORM] = shadow }
end

function Art.For(class)
    return class and Art.themes[class] or nil
end

-- Le thème à montrer maintenant : la déclinaison de la forme en cours si le thème en a une, sinon lui-même.
-- Quand le jeu ne donne pas la forme (valeur masquée, fonction absente), la dernière lue est gardée.
local lastForm = false

-- L'identifiant de la forme en cours, ou faux hors de forme.
function Art.Form()
    if type(GetShapeshiftFormID) == "function" then
        local ok, id = pcall(GetShapeshiftFormID)
        if ok and not (issecretvalue and issecretvalue(id)) then lastForm = id or false end
    end
    return lastForm
end

function Art.Active(theme)
    if not (theme and theme.forms) then return theme end
    local form = Art.Form()
    return form and theme.forms[form] or theme
end

-- La part de ressource de l'unité, sous la forme d'une opacité que le jeu calcule lui-même : la valeur est
-- masquée, le code ne peut donc ni la lire ni la multiplier, seulement la confier à SetAlpha. Le jeu fait
-- passer le pourcentage par une courbe (10 % d'opacité à vide, 45 % à six dixièmes, 100 % à plein).
-- Procédé lu dans DandersFrames, installé chez LJ (UnitHealthPercent avec une courbe de couleurs) ; non
-- constaté ici pour UnitPowerPercent. Rend rien si le client n'a pas ces fonctions ou si l'appel échoue.
local shareCurve

function Art.CanShare()
    return UnitPowerPercent ~= nil and CreateColor ~= nil and C_CurveUtil ~= nil
        and C_CurveUtil.CreateColorCurve ~= nil and Enum ~= nil and Enum.LuaCurveType ~= nil
end

function Art.PowerAlpha(unit, powerType)
    if shareCurve == nil then
        shareCurve = false
        if Art.CanShare() then
            local ok, curve = pcall(function()
                local made = C_CurveUtil.CreateColorCurve()
                made:SetType(Enum.LuaCurveType.Linear)
                made:AddPoint(0, CreateColor(1, 1, 1, 0.1))
                made:AddPoint(0.6, CreateColor(1, 1, 1, 0.45))
                made:AddPoint(1, CreateColor(1, 1, 1, 1))
                return made
            end)
            if ok then shareCurve = curve end
        end
    end
    if not shareCurve then return nil end
    local ok, alpha = pcall(function()
        local color = UnitPowerPercent(unit, powerType, false, shareCurve)
        local _, _, _, opacity = color:GetRGBA()
        return opacity
    end)
    if ok then return alpha end
    return nil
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

-- Pose la région sur l'ouverture de la barre, en débordant de `tuck`. L'ouverture est le haut de la
-- section, sur OPENING de haut : la section de l'énergie est plus haute qu'elle (les points de combo sont
-- dessous), et une image accrochée à son bord bas serait étirée.
local function Cover(region, section, tuck)
    region:SetPoint("TOPLEFT", section, "TOPLEFT", -tuck, tuck)
    region:SetPoint("BOTTOMRIGHT", section, "TOPRIGHT", tuck, -(OPENING + tuck))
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

-- L'aura d'une barre (`theme.aura`), des lumières qui suivent l'état de la ressource. Demande de LJ
-- (2026-12-29), sur la barre de mana du prêtre : « faut rajouter des effets comme on a fait, suivant la
-- règle des 5 s, quand le mana est plein, etc. ». Deux états, deux pilotes :
--   * la règle des cinq secondes, que le code connaît (Paint:SetRule, Paint:Wake) : hors de la règle, un
--     voile de lumière respire sur la barre et des étincelles en montent (le mana revient) ; pendant la
--     règle tout s'éteint ; à sa fin, un sursaut de lumière ;
--   * la barre pleine, que seul le jeu connaît (la valeur est masquée) : un soleil de rayons, posé dans
--     un cadre à découpe accroché à une barre du jeu bornée de (maximum - 1) à maximum. Cette barre est
--     plus large que l'ouverture, pour que la lumière puisse en sortir ;
--   * la part de ressource (LJ : « le soleil de gauche peut être présent et glowy suivant le % de
--     mana ? ») : le soleil de gauche est toujours là, et son éclat suit le pourcentage, par une opacité
--     que le jeu calcule (Art.PowerAlpha, Paint:SetCharge). Celui de droite ne s'allume qu'à plein. Si le
--     client ne sait pas donner cette opacité, les deux soleils ne viennent qu'à plein.
local AURA_REACH = 70 -- de combien la lumière de barre pleine peut sortir de l'ouverture
local WAKE_TIME = 0.8 -- le sursaut de fin de règle

local function BuildAura(paint, art, section, theme)
    local spec = theme.aura
    local light = spec.color or theme.light -- l'aura peut avoir sa couleur (le poison du voleur)
    local host = CreateFrame("Frame", nil, art)
    host:SetAllPoints(art)
    host:SetFrameLevel(art:GetFrameLevel() + 6) -- au-dessus du cadre peint
    local aura = { spec = spec, calm = 1, wakeAt = -10, motes = {}, drops = {} }
    -- Un cadre dont le jeu règle l'opacité sur la part de ressource (Paint:SetCharge). Il porte le soleil de
    -- gauche ; avec `heat`, il porte aussi le voile et les étincelles : la barre chauffe avec la ressource
    -- (la rage du guerrier), au lieu de luire en permanence.
    local level
    if (spec.full or spec.heat) and Art.CanShare() then
        level = CreateFrame("Frame", nil, host)
        level:SetAllPoints(host)
        level:SetAlpha(0.35) -- en attendant la première mesure
        aura.level = level
    end
    local warm = spec.heat and level or host
    if spec.bloom then
        local bloom = Glow(warm, DIR .. "sunhalo.tga", light)
        bloom:SetPoint("CENTER", section, "TOP", 0, -paint.height / 2) -- le milieu de l'ouverture
        bloom:SetSize(paint.width + paint.padLeft + paint.padRight + 90, paint.height * 5)
        bloom:SetAlpha(0)
        aura.bloom = bloom
    end
    for index = 1, spec.motes or 0 do
        local texture = Glow(warm, DIR .. "mote.tga", light)
        texture:SetAlpha(0)
        aura.motes[index] = { texture = texture, age = -math.random() * 2, life = 0 }
    end
    for index = 1, spec.drops or 0 do -- des gouttes qui pendent sous la barre puis tombent
        local texture = Glow(warm, DIR .. "drop.tga", light)
        texture:SetAlpha(0)
        aura.drops[index] = { texture = texture, age = -math.random() * 2.5, life = 0 }
    end
    if spec.full then
        local wide = CreateFrame("StatusBar", nil, art)
        wide:SetStatusBarTexture(Style.WHITE)
        wide:SetStatusBarColor(1, 1, 1, 0)
        wide:SetPoint("TOPLEFT", section, "TOPLEFT", -AURA_REACH, 0)
        wide:SetPoint("BOTTOMRIGHT", section, "BOTTOMRIGHT", AURA_REACH, 0)
        wide:SetMinMaxValues(0, 1)
        wide:SetValue(0)
        local extent = wide:GetStatusBarTexture()
        local clip = CreateFrame("Frame", nil, host)
        clip:SetClipsChildren(true)
        clip:SetPoint("TOPLEFT", extent, "TOPLEFT", -1, AURA_REACH)
        clip:SetPoint("BOTTOMRIGHT", extent, "BOTTOMRIGHT", 0, -AURA_REACH)
        aura.wide, aura.suns = wide, {}
        local left = level or clip -- le soleil de gauche suit la part de ressource, si le client le permet
        for index, point in ipairs({ "LEFT", "RIGHT" }) do
            local x = (index == 1 and -1 or 1) * spec.full.offset
            local sun = {}
            for _, name in ipairs({ "far", "near", "halo" }) do
                local texture = Glow(index == 1 and left or clip, DIR .. (name == "halo" and "sunhalo.tga" or "sunrays.tga"), light)
                texture:SetPoint("CENTER", section, point, x, 0)
                sun[name] = texture
            end
            aura.suns[index] = sun
        end
    end
    paint.aura, paint.top = aura, host -- les textes de l'appelant passent au-dessus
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
    if theme.aura then
        local ok, problem = pcall(BuildAura, paint, art, section, theme)
        if not ok then paint.aura, paint.auraError = nil, tostring(problem) end
    end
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
    local wide = self.aura and self.aura.wide
    if wide then
        wide:SetMinMaxValues(max - 1, max)
        pcall(wide.SetValue, wide, value)
    end
end

-- L'éclat du soleil de gauche : `alpha` vient de Art.PowerAlpha, c'est une valeur masquée (ou rien).
function Paint:SetCharge(alpha)
    local level = self.aura and self.aura.level
    if level and type(alpha) == "number" then pcall(level.SetAlpha, level, alpha) end
end

-- La règle des cinq secondes court (ou non) : l'aura s'éteint pendant, et revient après.
function Paint:SetRule(running)
    self.inRule = running
end

-- La règle vient de finir : un sursaut de lumière.
function Paint:Wake()
    if self.aura then self.aura.wakeAt = GetTime() end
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

    local aura = self.aura
    if not aura then return end
    aura.calm = aura.calm + ((self.inRule and 0 or 1) - aura.calm) * math.min(1, elapsed * 3)
    local wake = math.max(0, 1 - (now - aura.wakeAt) / WAKE_TIME)
    if aura.bloom then
        aura.bloom:SetAlpha(math.min(1, aura.spec.bloom * aura.calm * (0.75 + 0.25 * math.sin(now * 1.5)) + 0.45 * wake))
    end
    for _, mote in ipairs(aura.motes) do -- les étincelles qui montent de la barre
        mote.age = mote.age + elapsed
        if mote.age >= mote.life then
            mote.age = 0
            mote.life = 1.4 + math.random() * 1.6
            mote.x = math.random() * self.width
            mote.rise = 10 + math.random() * 14
            mote.sway = (math.random() - 0.5) * 8
            mote.peak = 0.35 + math.random() * 0.5
            local size = 4 + math.random() * 5
            mote.texture:SetSize(size, size)
        end
        if mote.age < 0 then
            mote.texture:SetAlpha(0)
        else
            local along = mote.age / mote.life
            mote.texture:ClearAllPoints()
            mote.texture:SetPoint("CENTER", self.section, "TOPLEFT", mote.x + mote.sway * along, mote.rise * along)
            mote.texture:SetAlpha(mote.peak * aura.calm * math.sin(math.pi * along))
        end
    end
    for _, drop in ipairs(aura.drops) do -- les gouttes : elles enflent sous le rail du bas, puis tombent
        drop.age = drop.age + elapsed
        if drop.age >= drop.life then
            drop.age = 0
            drop.life = 0.8 + math.random() * 1.0
            drop.x = math.random() * self.width
            drop.fall = 12 + math.random() * 14
            drop.hang = 0.2 + math.random() * 0.25
            drop.peak = 0.55 + math.random() * 0.45
            drop.size = 4 + math.random() * 3
        end
        if drop.age < 0 then
            drop.texture:SetAlpha(0)
        else
            local along = drop.age / drop.life
            local swell = math.min(1, along / drop.hang)
            local fallen = along > drop.hang and ((along - drop.hang) / (1 - drop.hang)) ^ 2 or 0
            local size = drop.size * (0.45 + 0.55 * swell)
            drop.texture:SetSize(size, size * 2)
            drop.texture:ClearAllPoints()
            drop.texture:SetPoint("TOP", self.section, "TOPLEFT", drop.x,
                -(self.height + self.below - 2) - drop.fall * fallen)
            drop.texture:SetAlpha(drop.peak * aura.calm * (1 - fallen ^ 3))
        end
    end
    if aura.suns then -- barre pleine : le jeu les découvre, on les fait seulement vivre
        local size = aura.spec.full.size
        for index, sun in ipairs(aura.suns) do
            sun.far:SetRotation(now * 0.12 + index)
            sun.far:SetSize(size * 2.7, size * 2.7)
            sun.far:SetAlpha(0.3 + 0.1 * math.sin(now * 1.3 + index))
            sun.near:SetRotation(-now * 0.2)
            sun.near:SetSize(size * 1.9, size * 1.9)
            sun.near:SetAlpha(0.5 + 0.12 * math.sin(now * 2.1 + index * 2))
            local halo = size * 1.7 * (1 + 0.06 * math.sin(now * 2.6 + index))
            sun.halo:SetSize(halo, halo)
            sun.halo:SetAlpha(0.6)
        end
    end
end
