-- UnitFrames.lua : les cadres du joueur, de la cible, du familier et du focus, à notre style.
--
-- Comme pour la fenêtre de métier (Modules/Skins.lua), ce sont les cadres du jeu que l'on rhabille : ils
-- gardent leur clic, leur menu, leurs auras et leur place réglée dans le mode édition.
--
-- Rendu « compact » choisi par LJ le 2026-11-29 : plus de portrait, une barre de vie à la couleur de la
-- classe ou de l'hostilité qui porte le nom d'un côté et « valeur | pour cent » de l'autre, et la
-- ressource en filet dessous. La cible, le focus et leurs cibles sont en miroir du joueur : nom à droite,
-- montants à gauche.
--
-- Méthode : les décors du jeu sont rendus transparents (le jeu change ses images, pas leur transparence),
-- nos aplats et filets sont posés en textures. Les barres de vie et de ressource du jeu sont rendues
-- transparentes elles aussi, sans être déplacées : le jeu les remet à sa taille quand la cible change et
-- interdit d'y toucher en combat.
--
-- Barres : ce sont les nôtres, deux par cadre, invisibles. On leur passe la vie et la ressource de
-- l'unité sans pouvoir les lire (elles sont masquées sur ce client) ; le jeu dimensionne leur
-- remplissage, et notre aplat de couleur est accroché à ce rectangle. L'aplat est posé sur le cadre qui
-- porte le nom, en arrière-plan : le nom se lit ainsi par-dessus. Rien ici n'est interdit en combat.
--
-- Structure relevée le 2026-11-29 (/ljw releve playerframe,targetframe,petframe,focusframe,...).
-- Chaque étape est tentée à part et notée : /ljw cadres dit lesquelles ont échoué.
-- Un rhabillage ne se défait pas à chaud : après /ljw unitframes off, il faut un /reload.
--
-- Cadre du joueur, façon cadre d'origine (choix de LJ, 2026-12-29, après un premier cadre compact peint
-- vu tourner en jeu le même jour) : un anneau à gauche avec le portrait du jeu, une fenêtre à droite avec
-- le nom sur un bandeau, la vie et la ressource ; le niveau dans une pastille au bas de l'anneau. Le cadre
-- est peint au thème de la classe du personnage (Modules/ResourceArt.lua), ou neutre, à notre style, pour
-- une classe sans thème. Dans les deux cas le gabarit est le même (Art.legacy) : LJ veut des cadres aux
-- mêmes dimensions d'une classe à l'autre, pour ne pas défaire ses réglages d'interface.
-- La cible, le focus et leurs cibles ne sont plus rhabillés : LJ leur rend le cadre du jeu, « on avisera
-- plus tard ». Leur code reste ici (TargetParts), sans être appelé. Le familier garde son petit cadre plat.
-- Tout est en textures sur le cadre qui porte le nom, sous les textes ; la vie peinte est découverte par un
-- masque accroché à la texture de notre barre invisible (vu tourner). Jamais essayé sur ce client à
-- l'écriture : SetPortraitTexture sur une image à nous, et remontrer les dégâts reçus et le repos du jeu.
local _, ns = ...

local Style = ns.Style
local Art = ns.ResourceArt

local M = ns:NewModule("UnitFrames", {
    statusText = true, -- valeur et pour cent de vie toujours affichés (réglage « texte d'état » du jeu)
    painted = true,    -- cadre du joueur peint au thème de la classe, quand elle en a un ; sinon cadre neutre
    scale = 0.85,      -- taille du cadre du joueur (1 = le gabarit tel quel) ; la même pour toutes les classes
    particles = true,  -- particules de lumière autour du portrait, à la couleur de la classe (cadre peint seulement)
    shadow = 60,       -- opacité de l'ombre portée du cadre et des barres, en pour cent (0 : pas d'ombre)
    halo = 0,          -- force du halo de couleur des thèmes qui en ont un, en pour cent (0 : pas de halo)
})

local PANEL, NEUTRAL, CYAN, ROSE = Style.PANEL, Style.NEUTRAL, Style.GOOD, Style.BAD
local GREY = { 0.56, 0.6, 0.63 }
local GREEN, YELLOW, RED = { 0.25, 0.78, 0.38 }, { 0.9, 0.76, 0.2 }, { 0.86, 0.26, 0.24 }
local MANA = { 0.08, 0.24, 0.66 }  -- le bleu profond du module Mana
local PANEL_ALPHA, BACK_ALPHA = 0.82, 0.08
local LINE_ALPHA, HOT_ALPHA = 0.3, 0.9
local PAD = 2                      -- marge du fond autour des barres
local INSET = 5                    -- entre le bord de la barre et les textes
local SEP_GAP = 3                  -- de part et d'autre du trait entre la valeur et le pour cent
local MIDDLE = 8                   -- vide gardé entre le nom et les montants
local ROOM_STEP = 8                -- la place des montants est arrondie, pour ne pas recaler le nom à chaque coup
-- Gabarits : hauteur de la barre de vie et du filet de ressource, polices, place gardée aux montants quand
-- le jeu ne laisse pas mesurer leur texte. Grands cadres (joueur, cible, focus) puis petits.
-- Barres un peu plus épaisses qu'au premier jet (demande de LJ, 2026-11-29).
-- `width` : largeur imposée aux grands cadres, pour qu'ils soient tous pareils.
local BIG = { health = 26, power = 4, name = 12, min = 9, value = 11, level = 10, room = 80, width = 188 }
local SMALL = { health = 18, power = 3, name = 10, min = 8, value = 9, level = 9, room = 56 }
local CORNER = 3                   -- du coin du cadre au niveau, posé à cheval sur le bord du haut
local BEAT = 0.5                   -- reprise des pièces que le jeu peut reposer
local PULSE = 0.05                 -- vie et ressource passées à nos barres
local TAGS = { elite = "+", rareelite = "r+", rare = "r", worldboss = "boss" } -- collé au niveau : « 25+ »
local SIDES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }

local Legacy = Art and Art.legacy  -- le gabarit du cadre du joueur, commun à toutes les classes
-- Cadre du joueur : polices des trois rangées ; les hauteurs viennent du gabarit.
local LEGACY_ON = Legacy ~= nil
local LEGACY_FONTS = { name = 10, value = 10, level = 9 } -- à la taille 100 %
local LEGACY_KIT = { name = 10, min = 8, value = 10, level = 9, room = 0 }
local SCALE_LOW, SCALE_HIGH = 0.6, 1.3
local TUCK = 3                     -- le contenu passe de 3 sous le bord du cadre peint

-- Le gabarit à la taille choisie (demande de LJ, 2026-12-29 : « c'est vrai qu'il est massif »). La taille
-- vaut pour toutes les classes : les cadres gardent tous les mêmes dimensions, quelle qu'elle soit.
local Dims = Legacy

local function Resize(scale)
    if not Legacy then return end
    Dims = {}
    for key, value in pairs(Legacy) do
        Dims[key] = type(value) == "number" and value * scale or value
    end
    for key, size in pairs(LEGACY_FONTS) do
        LEGACY_KIT[key] = math.max(7, math.floor(size * scale + 0.5))
    end
    LEGACY_KIT.min = math.max(6, LEGACY_KIT.name - 2)
end
local BAND = { 0.055, 0.047, 0.047 } -- le bandeau derrière le nom
local FILL_ASPECT = 8              -- largeur sur hauteur de l'image du remplissage peint
local FLOW = 0.03                  -- défilement du remplissage peint, en largeurs d'image par seconde
local HOT_TINT = { 1, 0.7, 0.76 }  -- teinte du cadre peint du joueur en combat
local NEUTRAL_TINT = { 1, 1, 1 }   -- hors combat : l'image telle quelle

local records = {} -- un par cadre rhabillé

-- Outils ----------------------------------------------------------------------------------

local journal, journalOrder = {}, {} -- [étape] = true, ou le message d'erreur

local reported = {} -- [étape] = dernière erreur déjà dite dans le chat

-- Une étape qui échoue n'arrête pas les autres. Son erreur est dite une fois dans le chat, et gardée
-- dans les réglages (relus après un /reload).
local function Step(name, action, ...)
    local ok, problem = pcall(action, ...)
    if journal[name] == nil then journalOrder[#journalOrder + 1] = name end
    journal[name] = ok or tostring(problem)
    if ok then return end
    problem = tostring(problem)
    if reported[name] == problem then return end
    reported[name] = problem
    ns.Print(("cadres, étape « %s » en échec : %s"):format(name, problem))
    local db = M.db
    if db then
        db.failures = db.failures or {}
        db.failures[name] = problem
    end
end

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Vrai si la région est montrée ; vrai aussi quand le jeu ne le dit pas.
local function Shown(region)
    local shown = region:IsShown()
    if Secret(shown) then return true end
    return shown and true or false
end

-- Vrai si `value` n'est pas lisible ou s'écarte de `wanted`.
local function Differs(value, wanted)
    return type(value) ~= "number" or Secret(value) or math.abs(value - wanted) > 0.5
end

-- Les quatre bords d'une région (gauche, droite, haut, bas), ou rien si le jeu ne les donne pas.
local function Rect(region)
    if not region then return nil end
    local left, right, top, bottom = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
    if not (left and right and top and bottom) then return nil end
    if Secret(left) or Secret(right) or Secret(top) or Secret(bottom) then return nil end
    return left, right, top, bottom
end

-- Les arguments non nuls, dans l'ordre et sans doublon : une pièce absente ne troue pas la liste, et un
-- texte que le jeu range sous deux noms n'y est qu'une fois.
local function List(...)
    local list, seen = {}, {}
    for index = 1, select("#", ...) do
        local value = select(index, ...)
        if value and not seen[value] then
            seen[value] = true
            list[#list + 1] = value
        end
    end
    return list
end

local function Font(text, bold, size, color, flags)
    if not text then return end
    text:SetFont(bold and Style.BOLD or Style.REGULAR, size, flags or "")
    if color then text:SetTextColor(color[1], color[2], color[3]) end
end

-- Largeur du texte affiché, ou nil si le jeu ne la donne pas (texte masqué).
local function Width(text)
    if not text then return nil end
    local ok, width = pcall(text.GetStringWidth, text)
    if ok and type(width) == "number" and not Secret(width) then return width end
    return nil
end

-- Un filet d'un pixel autour de `target`, en textures de `owner`.
local function Outline(owner, target, layer, sublevel)
    local edges = {}
    for _, side in ipairs(SIDES) do
        local edge = owner:CreateTexture(nil, layer, nil, sublevel)
        edge:SetPoint(side[1], target, side[1])
        edge:SetPoint(side[2], target, side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
        edges[#edges + 1] = edge
    end
    return edges
end

local function Tint(edges, color, alpha)
    for _, edge in ipairs(edges) do edge:SetColorTexture(color[1], color[2], color[3], alpha) end
end

-- Couleur d'une de nos textures, écrite seulement quand elle change.
local function Paint(texture, r, g, b)
    if texture.r ~= r or texture.g ~= g or texture.b ~= b then
        texture.r, texture.g, texture.b = r, g, b
        texture:SetColorTexture(r, g, b, 1)
    end
end

-- Accroche une région du jeu là où on la veut, seulement si elle n'y est pas déjà.
-- Le jeu masque l'accroche d'un texte dont la place dépend d'une valeur masquée (les montants de vie du
-- joueur, relevé en jeu le 2026-11-29) : on ne peut alors pas la comparer, et on la repose à chaque fois.
local function Pin(region, point, relative, relativePoint, x, y)
    if not (region and relative) then return end
    local count = region:GetNumPoints()
    if not Secret(count) and count == 1 then
        local at, to, toPoint, atX, atY = region:GetPoint(1)
        local hidden = Secret(at) or Secret(to) or Secret(toPoint) or Secret(atX) or Secret(atY)
        if not hidden and at == point and to == relative and toPoint == relativePoint
            and math.abs((atX or 0) - x) < 0.5 and math.abs((atY or 0) - y) < 0.5 then
            return
        end
    end
    region:ClearAllPoints()
    region:SetPoint(point, relative, relativePoint, x, y)
end

-- Fait disparaître pour de bon une pièce du jeu. La rendre transparente une fois ne suffit pas pour
-- celles que le jeu anime lui-même : le halo du repos et l'éclat des dégâts reçus voient leur opacité
-- réécrite à chaque image, le portrait de la cible de la cible à chaque variation de vie (LJ, 2026-11-29).
-- On repasse donc derrière le jeu, à chacun de ses appels. Une image ou un texte est en plus caché ; un
-- cadre ne l'est pas, le jeu interdisant de cacher les siens en combat.
local killed = {}

local function Kill(region)
    if killed[region] then return end
    killed[region] = true
    local function Clear(self, alpha)
        if M.db and M.db.enabled and (Secret(alpha) or alpha ~= 0) then self:SetAlpha(0) end
    end
    region:SetAlpha(0)
    hooksecurefunc(region, "SetAlpha", Clear)
    if region.SetVertexColor then
        hooksecurefunc(region, "SetVertexColor", function(self, _, _, _, alpha)
            if alpha ~= nil then Clear(self, alpha) end
        end)
    end
    local kind = region.GetObjectType and region:GetObjectType()
    if kind ~= "Texture" and kind ~= "FontString" then return end
    local function Vanish(self)
        if M.db and M.db.enabled then self:Hide() end
    end
    region:Hide()
    hooksecurefunc(region, "Show", Vanish)
    hooksecurefunc(region, "SetShown", function(self, shown)
        if Secret(shown) or shown then Vanish(self) end
    end)
end

-- Couleurs ----------------------------------------------------------------------------------

-- Joueur : sa classe. Créature : son hostilité envers nous. Gris pour qui est déconnecté ou déjà pris.
local function HealthColor(unit)
    if UnitIsPlayer(unit) then
        if UnitIsConnected and not UnitIsConnected(unit) then return GREY[1], GREY[2], GREY[3] end
        local _, class = UnitClass(unit)
        local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
        if color then return color.r, color.g, color.b end
        return GREEN[1], GREEN[2], GREEN[3]
    end
    if UnitIsTapDenied and UnitIsTapDenied(unit) then return GREY[1], GREY[2], GREY[3] end
    local reaction = UnitReaction(unit, "player")
    local color = GREEN
    if type(reaction) == "number" and not Secret(reaction) then
        color = reaction <= 3 and RED or (reaction == 4 and YELLOW or GREEN)
    end
    return color[1], color[2], color[3]
end

local function PowerColor(unit)
    local _, token = UnitPowerType(unit)
    local color = token and token ~= "MANA" and PowerBarColor and PowerBarColor[token]
    if type(color) == "table" and color.r then return color.r, color.g, color.b end
    return MANA[1], MANA[2], MANA[3]
end

-- Une valeur masquée ou une fonction absente lève une erreur : la barre prend alors la couleur de repli.
local function ColorOf(entry, unit)
    local pick, fallback = HealthColor, GREEN
    if entry.kind == "power" then pick, fallback = PowerColor, MANA end
    local ok, r, g, b = pcall(pick, unit)
    if ok and type(r) == "number" and not Secret(r) then return r, g, b end
    return fallback[1], fallback[2], fallback[3]
end

-- Pièces de chaque cadre ----------------------------------------------------------------------

-- Les textes d'une barre. En mode « les deux », le jeu écrit le pour cent dans LeftText et la valeur dans
-- RightText ; dans les autres modes, tout va dans le texte du milieu. `holder` porte les textes, `bar`
-- est la barre elle-même (ce sont deux cadres distincts sur les grands cadres).
local function BarTexts(holder, bar)
    local other = bar ~= holder and bar or {}
    return {
        value = holder.RightText, percent = holder.LeftText,
        solo = List(holder.HealthBarText, holder.ManaBarText, holder.TextString, holder.DeadText, holder.UnconsciousText,
            other.TextString, other.DeadText, other.UnconsciousText),
    }
end

local function AllTexts(texts)
    local all = List(texts.value, texts.percent)
    for _, text in ipairs(texts.solo) do all[#all + 1] = text end
    return all
end

-- Ajoute à `list` ce qui ne se voit plus : le portrait, la barre de ressource du jeu tout entière (avec
-- ses textes et ses éclats) et, quand ses textes ne sont pas posés sur elle, sa barre de vie tout entière
-- (remplissage, soins prévus, perte animée). Ce sont nos barres qui s'affichent à leur place.
local function Hidden(list, portrait, power, health)
    for _, region in ipairs(List(portrait, power, health)) do list[#list + 1] = region end
    return list
end

-- Sur les grands cadres, la barre de vie du jeu n'est pas seule dans son conteneur : la perte de vie
-- animée et la perte de vie maximale sont des barres voisines, que le jeu fait apparaître à l'ancienne
-- place de la barre (LJ, 2026-11-29 : un clignotement à chaque perte de vie). Tous les cadres du
-- conteneur sont donc masqués ; ses textes, eux, sont des régions et restent.
local function HealthFrames(list, container)
    local known = {}
    for _, region in ipairs(list) do known[region] = true end
    for _, child in ipairs({ container:GetChildren() }) do
        if not known[child] then list[#list + 1] = child end
    end
    return list
end

local function PlayerParts()
    local frame = PlayerFrame
    local container = frame.PlayerFrameContainer
    local content = frame.PlayerFrameContent
    local main, contextual = content.PlayerFrameContentMain, content.PlayerFrameContentContextual
    local health, power = main.HealthBarsContainer, main.ManaBarArea and main.ManaBarArea.ManaBar
    contextual = contextual or {}
    return {
        unit = "player", frame = frame, origin = container, big = true, legacy = LEGACY_ON,
        portrait = container.PlayerPortrait,
        -- Le portrait du jeu reste caché : le nôtre est dans l'anneau. Les dégâts reçus et le « zzz » du
        -- repos ne sont plus cachés, ils sont reposés sur l'anneau (LegacyTexts). Restent cachés : le halo
        -- du jeu (il a la forme de son propre cadre), les épées du combat, le cercle du niveau.
        hit = main.HitIndicator, rest = contextual.PlayerRestLoop,
        hide = HealthFrames(Hidden(List(container.FrameTexture, container.VehicleFrameTexture, container.AlternatePowerFrameTexture,
            container.FrameFlash, main.StatusTexture, main.LevelBackgroundCircle,
            contextual.PlayerPortraitCornerIcon, contextual.AttackIcon),
            container.PlayerPortrait, power, health.HealthBar), health),
        name = PlayerName, level = PlayerLevelText, labels = main,
        badges = List(main.PvpBackgroundIcon, contextual.PVPIcon),
        health = health.HealthBar, healthTexts = BarTexts(health, health.HealthBar),
        power = power,
    }
end

-- La cible et le focus ont le même gabarit, en miroir du joueur.
local function TargetParts(frame, unit)
    local container = frame.TargetFrameContainer
    local main = frame.TargetFrameContent.TargetFrameContentMain
    local contextual = frame.TargetFrameContent.TargetFrameContentContextual or {}
    local health, power = main.HealthBarsContainer, main.ManaBar
    return {
        unit = unit, frame = frame, origin = container, big = true, mirror = true, tagged = true,
        portrait = container.Portrait,
        hide = HealthFrames(Hidden(List(container.FrameTexture, container.Flash, container.BossPortraitFrameTexture,
            main.ReputationColor, main.LevelBackgroundCircle), container.Portrait, power, health.HealthBar), health),
        name = main.Name, level = main.LevelText, skull = contextual.HighLevelTexture, labels = main,
        badges = List(contextual.PvpBackgroundIcon, contextual.PvpIcon), mark = contextual.RaidTargetIcon,
        health = health.HealthBar, healthTexts = BarTexts(health, health.HealthBar),
        power = power,
    }
end

-- Les images posées directement sur un cadre. À relever avant d'y créer les nôtres.
local function DirectTextures(frame)
    local list = {}
    for _, region in ipairs({ frame:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "Texture" then list[#list + 1] = region end
    end
    return list
end

-- Le familier et les deux « cible de la cible » : petits cadres, même gabarit à quelques noms près.
-- Sur ces cadres, toutes les images posées directement sur le cadre sont du décor (portrait, contour,
-- alerte de menace) : on les masque toutes, sans se fier aux seuls noms connus. Le portrait de la cible
-- de la cible échappait à la liste par noms (LJ, 2026-11-29).
local function SmallParts(frame, unit, mirror)
    local health, power = frame.healthbar or frame.HealthBar, frame.manabar or frame.ManaBar
    local name = frame.GetName and frame:GetName()
    local portrait = frame.portrait or frame.Portrait or (name and _G[name .. "Portrait"]) or nil
    local pet = frame == PetFrame
    local decor = List(frame.FrameTexture, pet and PetFrameTexture or nil, frame.threatIndicator,
        pet and PetAttackModeTexture or nil, pet and PetHitIndicator or nil, frame.portrait, frame.Portrait,
        name and _G[name .. "Portrait"] or nil)
    local known = {}
    for _, region in ipairs(decor) do known[region] = true end
    for _, region in ipairs(DirectTextures(frame)) do
        if not known[region] then decor[#decor + 1] = region end
    end
    return {
        unit = unit, frame = frame, origin = frame, mirror = mirror,
        portrait = portrait,
        -- Le jeu rend son opacité au portrait de ces cadres à chaque variation de vie (il le teinte selon
        -- l'état de l'unité) : le rendre transparent ne tient pas, on le cache.
        gone = List(frame.portrait, frame.Portrait, name and _G[name .. "Portrait"] or nil),
        hide = Hidden(decor, nil, power, nil),
        name = frame.name or frame.Name or (pet and PetName or nil),
        health = health, healthTexts = health and BarTexts(health, health) or { solo = {} },
        power = power,
    }
end

-- Rhabillage, une fois par cadre ------------------------------------------------------------------

-- Une barre à nous. Le jeu remet les siennes à sa taille quand la cible change et interdit d'y toucher
-- en combat (LJ, 2026-11-29 : cadre défait en changeant de cible en combat) ; les nôtres ne sont pas
-- protégées. La barre elle-même est invisible : elle ne sert qu'à faire dimensionner son remplissage par
-- le jeu, à partir d'une valeur qu'on lui passe sans pouvoir la lire. Ce qui se voit, le fond et l'aplat
-- de couleur, est posé sur `owner` (le cadre qui porte le nom), en arrière-plan, pour passer sous les
-- textes.
local function Driver(parent, owner, kind)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local extent = bar:GetStatusBarTexture()
    extent:SetAlpha(0)
    local back = owner:CreateTexture(nil, "BACKGROUND", nil, -6)
    back:SetAllPoints(bar)
    back:SetColorTexture(1, 1, 1, BACK_ALPHA)
    local fill = owner:CreateTexture(nil, "BACKGROUND", nil, -5)
    fill:SetPoint("TOPLEFT", extent, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMRIGHT", extent, "BOTTOMRIGHT", 0, 0)
    return { bar = bar, kind = kind, back = back, fill = fill }
end

-- Cadre du joueur, façon cadre d'origine ------------------------------------------------------------

-- Particules autour du portrait (idée de LJ, 2026-12-29 : « on peut voir pour faire des particules sur le
-- portrait en plus »). Des points de lumière à la couleur du thème naissent sur l'anneau, tournent
-- lentement autour de lui en s'en écartant, montent un peu et s'éteignent. Aucune du côté de la fenêtre,
-- pour ne pas passer sur le nom. L'image est celle des particules des barres (mote.tga), teintée.
-- Tout est exprimé en fraction du diamètre de l'anneau : elles suivent la taille du cadre.
local MOTES = 10     -- par défaut ; un thème peut en demander plus (`ringMotes`), jusqu'à MOTES_MAX
local MOTES_MAX = 28
local MOTE_GAP = math.rad(55) -- demi-angle laissé libre vers la fenêtre, à droite de l'anneau

local function SpawnMote(mote)
    mote.age = 0
    mote.life = 1.4 + math.random() * 1.6
    mote.angle = MOTE_GAP + math.random() * (2 * math.pi - 2 * MOTE_GAP)
    mote.turn = (math.random() - 0.5) * 0.9   -- radians par seconde, dans un sens ou dans l'autre
    mote.start = 0.5 + math.random() * 0.12   -- sur la bande de l'anneau
    mote.drift = 0.08 + math.random() * 0.18  -- ce dont elle s'écarte pendant sa vie
    mote.rise = 0.05 + math.random() * 0.15   -- ce dont elle monte
    mote.size = 0.07 + math.random() * 0.09
    mote.peak = 0.35 + math.random() * 0.6
end

-- Lumières animées du cadre peint (LJ, 2026-12-29, après la barre sacrée : « faudrait voir pour animer
-- aussi le portrait du prêtre, plutôt que faire un énorme truc statique »). Rien n'est animé dans l'image :
-- ce sont des couches de lumière blanches (rayons, halo, reflet, étincelles ; Textures/resources/sunrays,
-- sunhalo, mist, mote), teintées à la couleur du thème et posées sur le cadre aux endroits que le thème
-- donne (`theme.fx`, en unités du gabarit). Par foyer : deux étoiles de rayons qui tournent en sens
-- contraires, un halo qui respire, un cœur qui bat, des étincelles qui montent. Sur tout le cadre : un
-- souffle de lumière (l'image du cadre reposée en clair, très pâle). Derrière le cadre : une brume de
-- lumière, deux voiles de volutes (mist.tga) qui défilent lentement en sens contraires, fondus vers les
-- bords par un masque rond. (Un reflet traversait d'abord le métal ; LJ n'en a pas voulu.)
local MIST = { { speed = 0.012, repeats = 1, gain = 1 }, { speed = -0.02, repeats = 1.6, gain = 0.65 } }
local MIST_DENSE = { MIST[1], MIST[2], { speed = 0.017, repeats = 1.3, gain = 0.85 }, { speed = -0.009, repeats = 0.75, gain = 0.75 } }
-- Les membres qui bougent (LJ, 2026-12-30 : « et les ailes et les tentacules, on pourrait les faire
-- bouger ? »). Ce qui dépasse de l'anneau à gauche est sorti de l'image du cadre par
-- tasks/barres/outils/membres.py : le cadre devient un corps (`fx.body`) et des membres (`fx.limbs`, une
-- vignette chacun, toutes à la même place `fx.limbBox`). Chaque membre est montré en bandes verticales
-- qui affichent chacune sa tranche de la vignette ; à chaque image, les coordonnées de texture des bandes
-- sont décalées en hauteur, de rien près de l'anneau (`base`) à `amp` au bout (`tip`) : la vignette se
-- déforme comme un tissu, sans couture entre les bandes puisque leurs bords partagent le même décalage.
-- `lag` fait courir une onde de l'anneau vers le bout (les tentacules) ; un `amp` négatif inverse le
-- mouvement (les deux ailes battent en sens contraires). Non constaté sur ce client : SetTexCoord à huit
-- valeurs. À la première erreur, le cadre entier revient (ShowLimbs).
local LIMB_STRIPS = 8
local SHADOW_DROP = 4.5 -- de combien l'ombre portée du cadre tombe sous lui, en unités du gabarit
-- Les chaînes (`fx.chains`) : ce qui est souple et courbe ne se déforme pas ainsi. LJ, devant les
-- tentacules ondulant en bloc : « le mouvement est pas naturel », puis « tente les segments ». Chaque
-- tentacule est découpé le long de sa propre courbe en pièces rigides (tasks/barres/outils/tentacules.py),
-- une image carrée par pièce, centrée sur son articulation. À chaque image, chaque articulation tourne un
-- peu par rapport à la précédente (un balancement lent, une onde qui court de la base vers le bout, le
-- bout qui s'enroule) ; la pièce est posée là où la chaîne l'amène, et son image est tournée d'autant par
-- ses coordonnées de texture. La première pièce, la racine, ne tourne pas. Les pièces sont posées sur un
-- cadre à nous, sous celui qui porte l'anneau (art.under), le bout dessous et la base dessus : le bout de
-- chaque pièce se fond dans la suivante. La fumée (`smoke`) ne bouge pas, tout au fond.

local function BuildFx(parts, theme)
    local art, spec = parts.art, theme.fx
    local light = spec.color or theme.light -- les lumières du cadre peuvent avoir leur couleur (le poison du voleur)
    local owner = art.frame:GetParent()
    local fx = { all = {}, glows = {}, motes = {}, drops = {}, spec = spec }
    local function Lit(path, sublevel)
        local texture = owner:CreateTexture(nil, "BACKGROUND", nil, sublevel)
        texture:SetTexture(path)
        texture:SetBlendMode("ADD")
        texture:SetVertexColor(light[1], light[2], light[3])
        texture:SetAlpha(0)
        fx.all[#fx.all + 1] = texture
        return texture
    end
    local frame = Art.dir .. theme.dir .. "\\" .. ((spec.limbs or spec.chains) and spec.body or "legacy.tga")
    if spec.shroud then -- la fumée du camouflage : par-dessus le cadre, sous les textes
        local tint = spec.shroud.color
        local shroud = { level = 0, check = 0, veils = {}, puffs = {} }
        local function Smoke(path, horizontal)
            local texture = owner:CreateTexture(nil, "BACKGROUND", nil, 1)
            texture:SetTexture(path, horizontal, "CLAMP")
            texture:SetVertexColor(tint[1], tint[2], tint[3])
            texture:SetAlpha(0)
            fx.all[#fx.all + 1] = texture
            return texture
        end
        shroud.mask = owner:CreateMaskTexture()
        shroud.mask:SetTexture(Art.dir .. "smokering.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        for index, layer in ipairs(MIST) do
            local texture = Smoke(Art.dir .. "mist.tga", "REPEAT")
            texture:AddMaskTexture(shroud.mask)
            shroud.veils[index] = { texture = texture, layer = layer, offset = math.random() }
        end
        for index = 1, spec.shroud.puffs or 0 do
            shroud.puffs[index] = { texture = Smoke(Art.dir .. "puff.tga", "CLAMP"), age = -math.random() * 3, life = 0 }
        end
        fx.shroud = shroud
    end
    if spec.chains then
        local chains = spec.chains
        local host = art.under or owner
        local dir = Art.dir .. theme.dir .. "\\"
        fx.chains, fx.limbTextures = {}, {}
        local function Piece(path, sublevel)
            -- Sur le cadre du dessous, l'ordre est donné par les sous-couches ; à défaut de ce cadre, tout va
            -- sous l'anneau à la sous-couche libre, dans l'ordre de création.
            local texture = host:CreateTexture(nil, "BACKGROUND", nil, host == owner and -4 or sublevel)
            texture:SetTexture(path, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            texture:Hide()
            fx.all[#fx.all + 1] = texture
            fx.limbTextures[#fx.limbTextures + 1] = texture
            return texture
        end
        if chains.smoke then fx.smoke = Piece(dir .. chains.smoke, -5) end
        for index, chain in ipairs(chains.list) do
            local entry = { spec = chain, segments = {} }
            for rank = #chain.joints, 1, -1 do -- le bout d'abord : la base passe dessus
                entry.segments[rank] = Piece(dir .. chain.file .. rank .. ".tga", 2 - rank)
            end
            fx.chains[index] = entry
        end
    end
    if spec.limbs then -- sous le cadre, au-dessus de la vie peinte
        fx.limbs, fx.limbTextures = {}, fx.limbTextures or {}
        for index, limb in ipairs(spec.limbs) do
            local entry = { spec = limb, strips = {}, phase = limb.phase or index * 1.3 }
            for strip = 1, LIMB_STRIPS do
                local texture = owner:CreateTexture(nil, "BACKGROUND", nil, -4)
                texture:SetTexture(Art.dir .. theme.dir .. "\\" .. limb.file)
                texture:Hide()
                fx.all[#fx.all + 1] = texture
                fx.limbTextures[#fx.limbTextures + 1] = texture
                entry.strips[strip] = texture
            end
            fx.limbs[index] = entry
        end
    end
    if spec.breath then
        fx.breath = Lit(frame, 0)
        fx.breath:SetVertexColor(1, 1, 1) -- ses propres couleurs
        fx.breath:SetAllPoints(art.frame)
    end
    if spec.mist then
        -- Sous tout le reste (le portrait et le fond de la fenêtre la cachent) : elle ne se voit qu'autour.
        -- Sur le cadre de l'anneau, donc par-dessus l'ombre portée et les tentacules, qui sont sur le cadre du
        -- dessous. (Je l'avais un temps passée sous l'ombre ; LJ : « je parlais de mettre ça au-dessus de
        -- l'ombre portée, une brume ombre comme on avait déjà mis ».) `color` : sa couleur, sinon celle des
        -- lumières ; `dense` : quatre voiles au lieu de deux.
        local tint = spec.mist.color or light
        fx.mistMask = owner:CreateMaskTexture()
        fx.mistMask:SetTexture(Art.dir .. "sunhalo.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        fx.mists = {}
        for index, layer in ipairs(spec.mist.dense and MIST_DENSE or MIST) do
            local texture = owner:CreateTexture(nil, "BACKGROUND", nil, -8)
            texture:SetTexture(Art.dir .. "mist.tga", "REPEAT", "CLAMP")
            -- `blend` : en addition (une lumière, qui blanchit sur fond clair) ou en fondu normal (une
            -- couleur posée, qui garde sa teinte sur tous les fonds).
            texture:SetBlendMode(spec.mist.blend or "ADD")
            texture:SetVertexColor(tint[1], tint[2], tint[3])
            texture:SetAlpha(0)
            texture:AddMaskTexture(fx.mistMask)
            fx.all[#fx.all + 1] = texture
            fx.mists[index] = { texture = texture, layer = layer, offset = math.random() }
        end
    end
    for index, glow in ipairs(spec.glows or {}) do
        local entry = { spec = glow, phase = index * 1.7 }
        if glow.rays then
            entry.far = Lit(Art.dir .. "sunrays.tga", 2)
            entry.near = Lit(Art.dir .. "sunrays.tga", 3)
        end
        entry.halo = Lit(Art.dir .. "sunhalo.tga", 4)
        if glow.medal then -- une image à ses propres couleurs, entre le halo et le cœur
            entry.medal = owner:CreateTexture(nil, "BACKGROUND", nil, 5)
            entry.medal:SetTexture(Art.dir .. glow.medal)
            fx.all[#fx.all + 1] = entry.medal
        end
        entry.core = Lit(Art.dir .. "sunhalo.tga", 6)
        entry.layers = { entry.halo, entry.core }
        for _, texture in ipairs({ entry.medal or false, entry.far or false, entry.near or false }) do
            if texture then entry.layers[#entry.layers + 1] = texture end
        end
        fx.glows[index] = entry
        for _ = 1, glow.motes or 0 do
            fx.motes[#fx.motes + 1] = { texture = Lit(Art.dir .. "mote.tga", 7), glow = glow,
                age = -math.random() * 2, life = 0 }
        end
        for _ = 1, glow.drops or 0 do -- des gouttes qui enflent puis tombent (`fall` : de combien)
            fx.drops[#fx.drops + 1] = { texture = Lit(Art.dir .. "drop.tga", 7), glow = glow,
                age = -math.random() * 2.5, life = 0 }
        end
    end
    return fx
end

local function AnimateFx(parts, elapsed)
    local art = parts.art
    local fx = art.fx
    if not (fx and fx.shown) then return end
    local now, spec, frame = GetTime(), fx.spec, art.frame
    local k = Dims.width / Legacy.width -- la taille choisie pour le cadre
    if fx.breath then fx.breath:SetAlpha(spec.breath * (0.5 + 0.5 * math.sin(now * 1.1))) end
    if art.glowBase then art.glow:SetAlpha(art.glowBase * (0.82 + 0.18 * math.sin(now * 1.3))) end -- le halo respire
    local moved = fx.k ~= k
    fx.k = k
    local shroud = fx.shroud
    if shroud then
        local def = spec.shroud
        shroud.check = shroud.check - elapsed
        if shroud.check <= 0 then -- dix fois par seconde : rien ne dit que le jeu prévienne
            shroud.check = 0.1
            shroud.on = Art.Stealthed() or (M.shroudUntil ~= nil and now < M.shroudUntil)
        end
        shroud.level = shroud.level + ((shroud.on and 1 or 0) - shroud.level) * math.min(1, elapsed * 3)
        local level = shroud.level < 0.004 and 0 or shroud.level
        local size = def.size * k
        if moved then
            shroud.mask:ClearAllPoints()
            shroud.mask:SetPoint("CENTER", frame, "TOPLEFT", def.x * k, -def.y * k)
            shroud.mask:SetSize(size, size)
        end
        for index, veil in ipairs(shroud.veils) do
            if moved then
                veil.texture:ClearAllPoints()
                veil.texture:SetPoint("CENTER", frame, "TOPLEFT", def.x * k, -def.y * k)
                veil.texture:SetSize(size, size)
            end
            veil.offset = (veil.offset + elapsed * veil.layer.speed * 3) % 1
            veil.texture:SetTexCoord(veil.offset, veil.offset + veil.layer.repeats * 0.6, 0, 1)
            veil.texture:SetAlpha(def.alpha * level * veil.layer.gain * (0.85 + 0.15 * math.sin(now * 0.9 + index * 2)))
        end
        local ring = Legacy.ring
        for _, puff in ipairs(shroud.puffs) do
            puff.age = puff.age + elapsed
            if puff.age >= puff.life then
                if shroud.on then -- une nouvelle bouffée, sur l'anneau, pas du côté de la fenêtre
                    puff.age = 0
                    puff.life = 1.8 + math.random() * 1.6
                    puff.angle = MOTE_GAP + math.random() * (2 * math.pi - 2 * MOTE_GAP)
                    puff.turn = (math.random() - 0.5) * 0.7
                    puff.start = (0.52 + math.random() * 0.14) * ring
                    puff.drift = (0.12 + math.random() * 0.22) * ring
                    puff.small = (0.32 + math.random() * 0.14) * ring
                    puff.grown = (0.62 + math.random() * 0.28) * ring
                    puff.spin = (math.random() - 0.5) * 1.2
                    puff.peak = 0.3 + math.random() * 0.3
                else
                    puff.age, puff.life = -math.random(), 0 -- en attente
                end
            end
            if puff.age < 0 or puff.life == 0 then
                puff.texture:SetAlpha(0)
            else
                local along = puff.age / puff.life
                local angle = puff.angle + puff.turn * puff.age
                local radius = puff.start + puff.drift * along
                local wide = (puff.small + (puff.grown - puff.small) * along) * k
                puff.texture:SetSize(wide, wide)
                puff.texture:ClearAllPoints()
                puff.texture:SetPoint("CENTER", frame, "TOPLEFT", (def.x + math.cos(angle) * radius) * k,
                    -(def.y - math.sin(angle) * radius - 0.1 * ring * along) * k)
                puff.texture:SetRotation(puff.spin * puff.age)
                puff.texture:SetAlpha(puff.peak * level * math.sin(math.pi * along))
            end
        end
        if def.dim and shroud.dim ~= level then -- le portrait s'assombrit, un peu bleuté
            shroud.dim = level
            local shade = 1 - def.dim * level
            art.portrait:SetVertexColor(shade, shade, math.min(1, shade + 0.12 * level))
        end
    end
    if fx.chains then
        local chains = spec.chains
        local cell = chains.cell * k
        local sway, ripple, curl = math.rad(chains.sway), math.rad(chains.ripple), math.rad(chains.curl)
        if moved and fx.smoke then
            local box = spec.limbBox
            fx.smoke:ClearAllPoints()
            fx.smoke:SetPoint("TOPLEFT", frame, "TOPLEFT", box.left * k, -box.top * k)
            fx.smoke:SetSize(box.width * k, box.height * k)
        end
        for index, entry in ipairs(fx.chains) do
            local chain, phase = entry.spec, (index - 1) * 2.1
            local joints, count = chain.joints, #entry.segments
            local swing = sway * math.sin(2 * math.pi * now / chain.sway + phase)
            local total, x, y = 0, joints[1][1], joints[1][2]
            for rank, texture in ipairs(entry.segments) do
                local turn = (chains.grow[rank] or 1) * (swing
                    + ripple * math.sin(2 * math.pi * now / chain.ripple + phase * 1.7 - chains.lag * (rank - 1)))
                if rank == count then -- le bout s'enroule et se déroule
                    turn = turn + curl * math.sin(2 * math.pi * now / (chain.ripple * 1.6) + phase)
                end
                total = total + turn
                local c, s = math.cos(total), math.sin(total)
                if moved then texture:SetSize(cell, cell) end
                texture:ClearAllPoints()
                texture:SetPoint("CENTER", frame, "TOPLEFT", x * k, -y * k)
                -- L'image tournée de `total` autour de son centre, dans le sens contraire des aiguilles.
                -- Coins : haut gauche, bas gauche, haut droit, bas droit.
                local hc, hs = c / 2, s / 2
                texture:SetTexCoord(0.5 - hc + hs, 0.5 - hs - hc, 0.5 - hc - hs, 0.5 - hs + hc,
                    0.5 + hc + hs, 0.5 + hs - hc, 0.5 + hc - hs, 0.5 + hs + hc)
                local after = joints[rank + 1]
                if after then -- l'articulation suivante, portée par cette pièce
                    local dx, dy = after[1] - joints[rank][1], after[2] - joints[rank][2]
                    x, y = x + dx * c + dy * s, y - dx * s + dy * c
                end
            end
        end
    end
    if fx.limbs then
        local box = spec.limbBox
        local wide = box.width / LIMB_STRIPS
        for _, entry in ipairs(fx.limbs) do
            local limb = entry.spec
            local t = now * 2 * math.pi / limb.period + entry.phase
            local before -- le décalage au bord gauche de la bande, celui du bord droit de la précédente
            for edge = 0, LIMB_STRIPS do
                local x = box.left + edge * wide
                local along = math.max(0, math.min(1, (limb.base - x) / (limb.base - limb.tip)))
                local shift = limb.amp * along ^ (limb.curve or 1.4) * math.sin(t - (limb.lag or 0) * along) / box.height
                if edge > 0 then
                    local texture = entry.strips[edge]
                    if moved then
                        texture:ClearAllPoints()
                        texture:SetPoint("TOPLEFT", frame, "TOPLEFT", (x - wide) * k, -box.top * k)
                        texture:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", x * k, -(box.top + box.height) * k)
                    end
                    local u0, u1 = (edge - 1) / LIMB_STRIPS, edge / LIMB_STRIPS
                    -- Coins : haut gauche, bas gauche, haut droit, bas droit. Un décalage positif descend l'image.
                    texture:SetTexCoord(u0, -before, u0, 1 - before, u1, -shift, u1, 1 - shift)
                end
                before = shift
            end
        end
    end
    if fx.mists then
        local region = spec.mist
        if moved then
            fx.mistMask:ClearAllPoints()
            fx.mistMask:SetPoint("TOPLEFT", frame, "TOPLEFT", region.x * k, -region.y * k)
            fx.mistMask:SetSize(region.w * k, region.h * k)
        end
        for index, mist in ipairs(fx.mists) do
            local layer = mist.layer
            if moved then
                mist.texture:ClearAllPoints()
                mist.texture:SetPoint("TOPLEFT", frame, "TOPLEFT", region.x * k, -region.y * k)
                mist.texture:SetSize(region.w * k, region.h * k)
            end
            mist.offset = (mist.offset + elapsed * layer.speed) % 1
            mist.texture:SetTexCoord(mist.offset, mist.offset + layer.repeats, 0, 1)
            mist.texture:SetAlpha(region.alpha * layer.gain * (0.8 + 0.2 * math.sin(now * 0.7 + index * 2)))
        end
    end
    for _, entry in ipairs(fx.glows) do
        local glow, t = entry.spec, now + entry.phase
        local size = glow.size * k
        if moved then
            for _, texture in ipairs(entry.layers) do
                texture:ClearAllPoints()
                texture:SetPoint("CENTER", frame, "TOPLEFT", glow.x * k, -glow.y * k)
            end
        end
        if entry.far then
            entry.far:SetSize(size * 3, size * 3)
            entry.far:SetRotation(t * 0.1)
            entry.far:SetAlpha(0.24 + 0.08 * math.sin(t * 1.3))
            entry.near:SetSize(size * 2.1, size * 2.1)
            entry.near:SetRotation(-t * 0.18)
            entry.near:SetAlpha(0.38 + 0.12 * math.sin(t * 2.1))
        end
        local halo = size * 1.9 * (1 + 0.07 * math.sin(t * 2.4))
        entry.halo:SetSize(halo, halo)
        entry.halo:SetAlpha(0.42 * (glow.halo or 1))
        entry.core:SetSize(size * 0.9, size * 0.9)
        entry.core:SetAlpha((0.4 + 0.25 * math.sin(t * 3)) * (glow.core or 1))
        if entry.medal then entry.medal:SetSize(size, size) end
    end
    for _, mote in ipairs(fx.motes) do
        mote.age = mote.age + elapsed
        if mote.age >= mote.life then
            mote.age = 0
            mote.life = 1.2 + math.random() * 1.4
            mote.dx = (math.random() - 0.5) * mote.glow.size * 0.9
            mote.sway = (math.random() - 0.5) * 6
            mote.rise = (mote.glow.rise or 18) * (0.6 + math.random() * 0.6)
            mote.peak = 0.4 + math.random() * 0.5
            local size = (2.5 + math.random() * 3) * k
            mote.texture:SetSize(size, size)
        end
        if mote.age < 0 then
            mote.texture:SetAlpha(0)
        else
            local along = mote.age / mote.life
            mote.texture:ClearAllPoints()
            mote.texture:SetPoint("CENTER", frame, "TOPLEFT", (mote.glow.x + mote.dx + mote.sway * along) * k,
                -(mote.glow.y - mote.rise * along) * k)
            mote.texture:SetAlpha(mote.peak * math.sin(math.pi * along))
        end
    end -- etincelles
    -- Les gouttes : chacune enfle sur place (`hang`, la part de sa vie), puis tombe de plus en plus vite et
    -- s'éteint en bas de sa chute.
    for _, drop in ipairs(fx.drops) do
        drop.age = drop.age + elapsed
        if drop.age >= drop.life then
            drop.age = 0
            drop.life = 0.9 + math.random() * 1.1
            drop.dx = (math.random() - 0.5) * 2 * (drop.glow.spread or drop.glow.size * 0.5)
            drop.dy = (math.random() - 0.5) * (drop.glow.size * 0.4)
            drop.fall = (drop.glow.fall or 20) * (0.6 + math.random() * 0.5)
            drop.hang = 0.2 + math.random() * 0.25
            drop.peak = 0.55 + math.random() * 0.45
            drop.size = 3 + math.random() * 2.5
        end
        if drop.age < 0 then
            drop.texture:SetAlpha(0)
        else
            local along = drop.age / drop.life
            local swell = math.min(1, along / drop.hang)
            local fallen = along > drop.hang and ((along - drop.hang) / (1 - drop.hang)) ^ 2 or 0
            local size = drop.size * (0.45 + 0.55 * swell) * k
            drop.texture:SetSize(size, size * 2)
            drop.texture:ClearAllPoints()
            drop.texture:SetPoint("CENTER", frame, "TOPLEFT", (drop.glow.x + drop.dx) * k,
                -(drop.glow.y + drop.dy + drop.fall * fallen) * k)
            drop.texture:SetAlpha(drop.peak * (1 - fallen ^ 3))
        end
    end
end

local function Sparkle(parts, elapsed)
    local art = parts.art
    local ring = Dims.ring
    for index = 1, art.moteCount or MOTES do
        local mote = art.motes[index]
        mote.age = mote.age + elapsed
        if mote.age >= mote.life then
            SpawnMote(mote)
            mote.texture:SetSize(mote.size * ring, mote.size * ring)
        end
        if mote.age < 0 then
            mote.texture:SetAlpha(0) -- pas encore née : les premières ne partent pas toutes ensemble
        else
            local along = mote.age / mote.life
            local angle = mote.angle + mote.turn * mote.age
            local radius = (mote.start + mote.drift * along) * ring
            mote.texture:ClearAllPoints()
            -- `ringDrift` : elles montent (1, par défaut) ou tombent (négatif : le poison du voleur).
            mote.texture:SetPoint("CENTER", art.portrait, "CENTER", math.cos(angle) * radius,
                math.sin(angle) * radius + mote.rise * (art.ringDrift or 1) * along * ring)
            mote.texture:SetAlpha(mote.peak * math.sin(math.pi * along))
        end
    end
    AnimateFx(parts, elapsed)
end

-- Le cadre entier, ou son corps seul quand ses membres sont animés à part (`on`). Les membres prennent la
-- teinte du cadre (le rouge du combat).
local function ShowLimbs(art, on)
    local fx = art.fx
    local limbs = on and fx and fx.limbTextures and true or false
    local image = Art.dir .. art.key .. "\\" .. (limbs and fx.spec.body or "legacy.tga")
    if art.frameImage ~= image then
        art.frameImage = image
        art.frame:SetTexture(image)
    end
    if fx and fx.limbTextures then
        local tint = art.hot and HOT_TINT or NEUTRAL_TINT
        for _, texture in ipairs(fx.limbTextures) do
            texture:SetVertexColor(tint[1], tint[2], tint[3])
            texture:SetShown(limbs)
        end
    end
end

local FitName -- définie plus bas, avec les textes des cadres plats ; LegacyTexts s'en sert

-- Les pièces du cadre du joueur, créées une fois. Elles sont posées sur `owner`, en arrière-plan : le fond
-- et le portrait dessous, le bandeau du nom et les remplissages, le cadre par-dessus, la pastille du niveau
-- au-dessus du cadre, le tout sous les textes. Le cadre et ses deux masques (l'anneau, la fenêtre) sont
-- choisis dans DressLegacy : ceux du thème de la classe, ou le cadre neutre.
local function BuildLegacy(parts, owner)
    local health, power = parts.bars[1], parts.bars[2]
    local _, class = UnitClass("player")
    local theme = Art.For(class)
    local art = { theme = theme and theme.legacy and theme or nil, offset = 0 }
    local function Layer(sublevel)
        local texture = owner:CreateTexture(nil, "BACKGROUND", nil, sublevel)
        texture:Hide()
        return texture
    end
    art.frame = Layer(-3)
    art.ringMask, art.windowMask = owner:CreateMaskTexture(), owner:CreateMaskTexture()
    art.ringMask:SetAllPoints(art.frame)
    art.windowMask:SetAllPoints(art.frame)

    art.portrait = Layer(-7) -- une image à nous, que le jeu remplit du portrait du personnage
    art.portrait:AddMaskTexture(art.ringMask)
    art.back = Layer(-7)
    art.back:AddMaskTexture(art.windowMask)
    art.band = Layer(-6)     -- le bandeau sombre derrière le nom
    art.band:SetColorTexture(BAND[1], BAND[2], BAND[3], 1)
    art.band:AddMaskTexture(art.windowMask)

    -- La vie peinte : l'image entière, découverte par un masque qui suit le remplissage de notre barre.
    -- Le masque part un peu à gauche de la fenêtre, pour n'avoir jamais une largeur nulle.
    local extent = health.bar:GetStatusBarTexture()
    art.fill = Layer(-5)
    art.fill:SetPoint("TOPLEFT", health.bar, "TOPLEFT", -TUCK, 0)
    art.fill:SetPoint("BOTTOMRIGHT", health.bar, "BOTTOMRIGHT", TUCK, 0)
    art.fill:AddMaskTexture(art.windowMask)
    art.progress = owner:CreateMaskTexture()
    art.progress:SetTexture(Style.WHITE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    art.progress:SetPoint("TOPLEFT", health.bar, "TOPLEFT", -(TUCK + 1), 0)
    art.progress:SetPoint("BOTTOMRIGHT", extent, "BOTTOMRIGHT", 0, 0)
    art.fill:AddMaskTexture(art.progress)

    -- Nos aplats restent dans la fenêtre ; leurs voiles de fond n'ont plus lieu d'être.
    for _, entry in ipairs({ health, power }) do
        entry.fill:AddMaskTexture(art.windowMask)
        entry.back:SetAlpha(0)
    end
    art.pastille = Layer(-2)
    art.pastille:SetTexture(Art.dir .. "pastille.tga")

    -- Les particules : au-dessus du cadre peint, sous les textes. Un petit cadre à nous les anime à chaque
    -- image tant que le cadre du joueur est à l'écran ; à la première erreur il s'arrête, sans rien casser.
    art.motes = {}
    for index = 1, MOTES_MAX do
        local texture = Layer(-1)
        texture:SetTexture(Art.dir .. "mote.tga")
        texture:SetBlendMode("ADD")
        art.motes[index] = { texture = texture, age = -math.random() * 2.5, life = 0 }
    end
    -- Un cadre à nous sous celui qui porte l'anneau, pour les pièces qui doivent passer dessous dans un
    -- ordre précis (les tentacules articulés de BuildFx). Créé ici, à l'entrée en jeu, plutôt qu'en combat.
    local ok, under = pcall(function()
        local level = owner:GetFrameLevel()
        if level < 1 then return nil end
        local made = CreateFrame("Frame", nil, owner)
        made:SetAllPoints(owner)
        made:SetFrameLevel(level - 1)
        return made
    end)
    art.under = ok and under or nil
    -- L'ombre portée du cadre (LJ, 2026-12-30 : « pour donner du relief, un pote designer me propose de
    -- mettre une ombre portée diffuse ») : la silhouette du cadre en noir, floue, tout au fond et un peu plus
    -- bas (SHADOW_DROP). Image faite par tasks/barres/outils/ombre_portee.py, pour les thèmes qui la
    -- demandent (`dropShadow`). Elle ne suit pas les ailes ni les tentacules qui bougent : elle est floue.
    -- Ordre sur le cadre du dessous : la brume (-8), l'ombre (-7), le halo (-6), la fumée (-5) et les
    -- pièces des tentacules (-4 à 1).
    art.shadow = (art.under or owner):CreateTexture(nil, "BACKGROUND", nil, art.under and -7 or -8)
    art.shadow:SetVertexColor(0, 0, 0) -- l'image est blanche : noire pour l'ombre
    art.shadow:Hide()
    -- Le halo, par-dessus l'ombre : la silhouette du cadre, plus large, à la couleur que donne le thème
    -- (`outerGlow`), en fondu normal. Sur un fond sombre, où une ombre ne se voit pas, c'est lui qui
    -- détache le cadre.
    art.glow = (art.under or owner):CreateTexture(nil, "BACKGROUND", nil, art.under and -6 or -8)
    art.glow:Hide()
    art.driver = CreateFrame("Frame", nil, parts.frame)
    art.driver:Hide()
    ns.OnUpdate(art.driver, "UnitFrames : particules", function(self, elapsed)
        local ok, problem = pcall(Sparkle, parts, elapsed)
        if ok then return end
        self:Hide()
        pcall(ShowLimbs, parts.art, false) -- les membres ne bougent plus : le cadre entier revient
        Step(parts.label .. " : particules", error, problem)
    end)
    parts.art = art
end

-- La place de la fenêtre, depuis le coin de `origin` : `slot` désigne le coin de l'ouverture de l'anneau.
local function LegacyWindow(parts)
    local slot = parts.slot
    return slot.x + Dims.windowLeft - Dims.ringLeft, slot.y - (Dims.windowTop - Dims.ringTop)
end

-- Nos deux barres dans la fenêtre : sous le bandeau du nom, la vie, puis la ressource.
local function LegacyBars(parts)
    if parts.placed or #parts.bars < 2 then return end
    parts.placed = true
    local x, y = LegacyWindow(parts)
    local health, power = parts.bars[1].bar, parts.bars[2].bar
    health:ClearAllPoints()
    health:SetPoint("TOPLEFT", parts.origin, "TOPLEFT", x, y - Dims.name - Dims.line)
    health:SetSize(Dims.windowWidth, Dims.health)
    power:ClearAllPoints()
    power:SetPoint("TOPLEFT", parts.origin, "TOPLEFT", x, y - Dims.name - Dims.health - 2 * Dims.line)
    power:SetSize(Dims.windowWidth, Dims.power)
end

-- Les pièces peintes, posées une fois l'emprise mesurée. Le panneau sombre des cadres plats devient un
-- simple point d'accroche invisible, à la place de la fenêtre.
local function PlaceLegacy(parts)
    local art = parts.art
    if not art or art.placed then return end
    art.placed = true
    local slot, origin = parts.slot, parts.origin
    local x, y = LegacyWindow(parts)
    local function Put(texture, left, top, width, height)
        texture:ClearAllPoints()
        texture:SetPoint("TOPLEFT", origin, "TOPLEFT", left, top)
        texture:SetSize(width, height)
    end
    Put(art.frame, slot.x - Dims.ringLeft, slot.y + Dims.ringTop, Dims.width, Dims.height)
    Put(art.shadow, slot.x - Dims.ringLeft, slot.y + Dims.ringTop - SHADOW_DROP * Dims.width / Legacy.width,
        Dims.width, Dims.height)
    Put(art.glow, slot.x - Dims.ringLeft, slot.y + Dims.ringTop, Dims.width, Dims.height)
    Put(art.portrait, slot.x - TUCK, slot.y + TUCK, Dims.ring + 2 * TUCK, Dims.ring + 2 * TUCK)
    Put(art.back, x - TUCK, y + TUCK, Dims.windowWidth + 2 * TUCK, Dims.windowHeight + 2 * TUCK)
    Put(art.band, x - TUCK, y + TUCK, Dims.windowWidth + 2 * TUCK, Dims.name + TUCK)
    art.pastille:ClearAllPoints()
    art.pastille:SetPoint("CENTER", origin, "TOPLEFT", slot.x + Dims.ring / 2 - Dims.pastilleOut, slot.y - Dims.ring / 2 - Dims.pastilleOut)
    art.pastille:SetSize(Dims.pastille, Dims.pastille)
    art.repeats = (Dims.windowWidth + 2 * TUCK) / (Dims.health * FILL_ASPECT)
    if parts.box then
        Put(parts.box, x, y, Dims.windowWidth, Dims.windowHeight)
        parts.box:SetAlpha(0)
        parts.box:Show()
    end
end

-- Les textes : le nom au milieu de son bandeau, « valeur | pour cent » au milieu de la vie, le niveau dans
-- sa pastille. Les dégâts reçus et le repos sont ceux du jeu, reposés sur l'anneau ; ce sont des cadres du
-- jeu, on ne les déplace que hors combat.
local function LegacyTexts(parts)
    local art, bar = parts.art, parts.anchor
    if not (art and art.placed and bar) then return end
    if parts.name then
        Pin(parts.name, "CENTER", bar, "TOP", 0, Dims.line + Dims.name / 2)
        FitName(parts, Dims.windowWidth - 2 * INSET)
    end
    local texts, sep = parts.healthTexts, parts.sep
    for _, text in ipairs(texts.solo) do Pin(text, "CENTER", bar, "CENTER", 0, 0) end
    if texts.value and texts.percent and sep then
        Pin(sep, "CENTER", bar, "CENTER", 0, 0)
        Pin(texts.value, "RIGHT", sep, "LEFT", -SEP_GAP, 0)
        Pin(texts.percent, "LEFT", sep, "RIGHT", SEP_GAP, 0)
        local both = Shown(texts.value) and Shown(texts.percent)
        if sep:IsShown() ~= both then sep:SetShown(both) end
    end
    if parts.level then Pin(parts.level, "CENTER", art.pastille, "CENTER", 0, 0) end
    for _, badge in ipairs(parts.badges or {}) do Pin(badge, "LEFT", parts.box, "RIGHT", 4, 0) end
    if not InCombatLockdown() then
        if parts.hit then Pin(parts.hit, "CENTER", art.portrait, "CENTER", 0, 0) end
        if parts.rest then Pin(parts.rest, "CENTER", art.portrait, "TOPRIGHT", -6, -6) end
    end
end

-- Le cadre peint de la classe, ou le cadre neutre : mêmes pièces, mêmes places, seules les images changent.
-- Refait seulement quand le choix, le combat ou le portrait changent.
local portraitStale = true -- le portrait est à redemander au jeu

local function DressLegacy(parts)
    local art = parts.art
    if not (art and art.placed) then return end
    -- Le thème suit la forme (la forme d'ombre du prêtre a sa déclinaison) : relu à chaque passage.
    local theme = M.db.painted and Art.Active(art.theme) or nil
    local key = theme and theme.dir or Dims.neutral
    if art.key ~= key then
        art.key = key
        local dir = Art.dir .. key .. "\\"
        art.frame:SetTexture(dir .. "legacy.tga")
        art.frameImage = dir .. "legacy.tga"
        local cast = theme ~= nil and theme.dropShadow and true or false
        if cast then art.shadow:SetTexture(dir .. "legacyshadow.tga") end
        art.shadow:SetShown(cast)
        local lit = theme ~= nil and theme.outerGlow and true or false
        if lit then
            art.glow:SetTexture(dir .. "legacyglow.tga")
            art.glow:SetVertexColor(theme.outerGlow[1], theme.outerGlow[2], theme.outerGlow[3])
        end
        art.glow:Hide() -- montré plus bas, si le réglage du halo n'est pas à zéro
        art.lit, art.glowBase = lit, nil
        art.ringMask:SetTexture(dir .. "legacyring.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        art.windowMask:SetTexture(dir .. "legacymask.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        if theme then
            art.back:SetTexture(dir .. "back.tga")
            art.fill:SetTexture(dir .. "fill.tga", "REPEAT", "CLAMP")
        else
            art.back:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], 1)
        end
        art.fill:SetShown(theme ~= nil)
        parts.bars[1].fill:SetAlpha(theme and 0 or 1) -- l'aplat de vie laisse la place à l'image peinte
        for _, texture in ipairs({ art.frame, art.portrait, art.back, art.band, art.pastille }) do texture:Show() end
    end
    local shade = (M.db.shadow or 60) / 100
    if art.shade ~= shade then
        art.shade = shade
        art.shadow:SetAlpha(shade)
    end
    local glowing = art.lit and (M.db.halo or 0) > 0 and M.db.halo / 100 or nil
    if art.glow:IsShown() ~= (glowing ~= nil) then art.glow:SetShown(glowing ~= nil) end
    if art.glowBase ~= glowing then -- AnimateFx le fait respirer autour de cette valeur
        art.glowBase = glowing
        if glowing then art.glow:SetAlpha(glowing) end
    end
    local hot = parts.hot and true or false
    if art.hot ~= hot then
        art.hot = hot
        local tint = hot and HOT_TINT or NEUTRAL_TINT
        art.frame:SetVertexColor(tint[1], tint[2], tint[3])
        if art.fx and art.fx.limbTextures then
            for _, texture in ipairs(art.fx.limbTextures) do texture:SetVertexColor(tint[1], tint[2], tint[3]) end
        end
    end
    if portraitStale then
        portraitStale = false
        SetPortraitTexture(art.portrait, parts.unit)
    end
    -- Les particules : avec le cadre peint seulement, à la couleur de son thème.
    local sparkle = theme ~= nil and M.db.particles and true or false
    if art.sparkle ~= sparkle or art.sparkleKey ~= key then
        art.sparkle, art.sparkleKey = sparkle, key
        local light = theme and (theme.ringColor or theme.light) or NEUTRAL_TINT
        art.moteCount = math.min(MOTES_MAX, theme and theme.ringMotes or MOTES)
        art.ringDrift = theme and theme.ringDrift or 1
        for index, mote in ipairs(art.motes) do
            mote.texture:SetVertexColor(light[1], light[2], light[3])
            mote.texture:SetShown(sparkle and index <= art.moteCount)
        end
        art.driver:SetShown(sparkle)
        -- Les lumières animées du thème, s'il en a : un jeu de couches par thème (la forme d'ombre a le
        -- sien), créé à sa première venue ; à la première erreur il est abandonné. Celui d'avant se retire.
        if art.fx then
            art.fx.shown = false
            for _, texture in ipairs(art.fx.all) do texture:Hide() end
            if art.fx.shroud then -- la fumée s'en va : le portrait retrouve ses couleurs
                art.fx.shroud.dim, art.fx.shroud.level = nil, 0
                art.portrait:SetVertexColor(1, 1, 1)
            end
        end
        art.fxSets = art.fxSets or {}
        if sparkle and theme.fx and art.fxSets[key] == nil then
            local ok, result = pcall(BuildFx, parts, theme)
            art.fxSets[key] = ok and result or false
            if not ok then Step(parts.label .. " : lumières", error, result) end
        end
        art.fx = sparkle and art.fxSets[key] or nil
        if art.fx then
            art.fx.shown = true
            art.fx.k = nil
            for _, texture in ipairs(art.fx.all) do texture:Show() end
        end
        ShowLimbs(art, true) -- le corps seul si ce thème a des membres animés, sinon le cadre entier
    end
end

-- Le remplissage peint coule : ses coordonnées sont décalées à chaque battement de M:Feed.
local function Flow(parts, elapsed)
    local art = parts.art
    if not (art and art.repeats and art.fill:IsShown()) then return end
    art.offset = (art.offset - elapsed * FLOW) % 1
    art.fill:SetTexCoord(art.offset, art.offset + art.repeats, 0, 1)
end

local function Skin(label, parts)
    local kit, mirror = parts.kit, parts.mirror
    parts.label, parts.bars = label, {}
    Step(label .. " : décors", function()
        for _, region in ipairs(parts.hide) do Kill(region) end
        for _, region in ipairs(parts.gone or {}) do Kill(region) end
    end)
    Step(label .. " : fond", function()
        local owner = parts.origin
        parts.box = owner:CreateTexture(nil, "BACKGROUND", nil, -8)
        parts.box:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
        parts.box:Hide() -- montré une fois l'emprise mesurée
        parts.edges = Outline(owner, parts.box, "BACKGROUND", -7)
        Tint(parts.edges, CYAN, LINE_ALPHA)
        for _, edge in ipairs(parts.edges) do edge:Hide() end
    end)
    Step(label .. " : barres", function()
        local owner = parts.name and parts.name:GetParent() or parts.labels or parts.frame
        parts.bars[1] = Driver(parts.frame, owner, "health")
        parts.bars[2] = Driver(parts.frame, owner, "power")
        parts.anchor = parts.bars[1].bar -- les textes s'accrochent à notre barre de vie
        parts.feedHealth, parts.feedPower = label .. " : valeur de vie", label .. " : valeur de ressource"
    end)
    if parts.legacy then
        Step(label .. " : cadre façon origine", function()
            if #parts.bars < 2 then error("barres absentes") end
            BuildLegacy(parts, parts.name and parts.name:GetParent() or parts.labels or parts.frame)
        end)
    end
    Step(label .. " : textes", function()
        local name, level, texts = parts.name, parts.level, parts.healthTexts
        if name then
            Font(name, true, kit.name, NEUTRAL, "OUTLINE")
            name:SetJustifyH(parts.legacy and "CENTER" or (mirror and "RIGHT" or "LEFT"))
            name:SetWordWrap(false)
        end
        if level then
            -- Celui de la cible garde la couleur que le jeu lui donne (difficulté du combat).
            Font(level, true, kit.level, parts.legacy and YELLOW or (not parts.tagged and NEUTRAL or nil), "OUTLINE")
            level:SetJustifyH(parts.legacy and "CENTER" or (mirror and "RIGHT" or "LEFT"))
        end
        for _, text in ipairs(AllTexts(texts)) do Font(text, true, kit.value, NEUTRAL, "OUTLINE") end
        if texts.value and texts.percent then
            parts.sep = Style.Label(texts.value:GetParent(), true, kit.value, "CENTER")
            Font(parts.sep, true, kit.value, GREY, "OUTLINE")
            parts.sep:SetText("|")
            parts.sep:Hide()
        end
        if parts.tagged then
            parts.tag = Style.Label(parts.labels, true, kit.level, "RIGHT")
            Font(parts.tag, true, kit.level, YELLOW, "OUTLINE")
            parts.tagText = ""
        end
    end)
    records[#records + 1] = parts
end

-- Rafraîchissement, répété ------------------------------------------------------------------

-- L'emprise du cadre compact, relevée une fois, avant d'y toucher : de bord à bord du portrait et de la
-- barre de vie du jeu, à la hauteur de celle-ci. Comptée depuis le coin de `origin`. Un cadre jamais
-- affiché n'a pas encore de place : on réessaie au battement suivant.
local function Measure(parts)
    if parts.slot then return true end
    local origin, health, portrait = parts.origin, parts.health, parts.portrait
    if not health then return false end
    local originLeft, originTop = origin:GetLeft(), origin:GetTop()
    local left, right, top = health:GetLeft(), health:GetRight(), health:GetTop()
    if not (originLeft and originTop and left and right and top) then return false end
    if portrait then
        local portraitLeft, portraitRight = portrait:GetLeft(), portrait:GetRight()
        if portraitLeft and portraitRight then
            left, right = math.min(left, portraitLeft), math.max(right, portraitRight)
        end
    end
    if right - left < 30 then return false end
    local x, y, width = left - originLeft, top - originTop, right - left
    -- Un cadre réglable dans le mode édition est centré dans la zone que ce mode dessine, à largeur
    -- fixe : deux cadres alignés dans le mode édition le sont alors aussi à l'écran (LJ, 2026-11-29 :
    -- le jeu ne range pas ses barres au même endroit dans le cadre du joueur et dans celui de la cible).
    local zoneLeft, zoneRight, zoneTop, zoneBottom = Rect(parts.frame.Selection)
    local centred = zoneLeft and zoneRight - zoneLeft > 30 and true or false
    if parts.legacy then
        -- Cadre du joueur : c'est le bloc du gabarit (anneau, écart, fenêtre) qui est centré dans la zone,
        -- pas les ornements. Le coin retenu est celui de l'ouverture de l'anneau.
        if centred then
            local block = Dims.windowLeft + Dims.windowWidth - Dims.ringLeft
            x = math.floor(zoneLeft - originLeft + (zoneRight - zoneLeft - block) / 2 + 0.5)
            y = math.floor(zoneTop - originTop - (zoneTop - zoneBottom - Dims.ring) / 2 + 0.5)
        end
        parts.slot = { x = x, y = y, width = Dims.windowWidth, centred = centred }
        return true
    end
    if centred then
        local kit = parts.kit
        width = kit.width or width
        x = math.floor(zoneLeft - originLeft + (zoneRight - zoneLeft - width) / 2 + 0.5)
        y = math.floor(zoneTop - originTop - (zoneTop - zoneBottom - (kit.health + 1 + kit.power)) / 2 + 0.5)
    end
    parts.slot = { x = x, y = y, width = width, centred = centred }
    return true
end

-- Nos deux barres, rangées une fois pour toutes : la vie, et le filet de ressource dessous.
local function PlaceBars(parts)
    if parts.placed or #parts.bars < 2 then return end
    parts.placed = true
    local slot, kit, origin = parts.slot, parts.kit, parts.origin
    local health, power = parts.bars[1].bar, parts.bars[2].bar
    health:ClearAllPoints()
    health:SetPoint("TOPLEFT", origin, "TOPLEFT", slot.x, slot.y)
    health:SetSize(slot.width, kit.health)
    power:ClearAllPoints()
    power:SetPoint("TOPLEFT", origin, "TOPLEFT", slot.x, slot.y - kit.health - 1)
    power:SetSize(slot.width, kit.power)
end

-- Passe au jeu la vie et la ressource de l'unité, pour qu'il dimensionne nos remplissages. Ces valeurs
-- sont masquées : on ne fait que les transmettre. Une unité sans ressource a un maximum nul, et une barre
-- aux bornes égales reste vide.
local function FeedHealth(bar, unit)
    bar:SetMinMaxValues(0, UnitHealthMax(unit))
    bar:SetValue(UnitHealth(unit))
end

local function FeedPower(bar, unit)
    bar:SetMinMaxValues(0, UnitPowerMax(unit))
    bar:SetValue(UnitPower(unit))
end

local function Feed(parts)
    local unit = parts.unit
    if #parts.bars < 2 or not UnitExists(unit) then return end
    Step(parts.feedHealth, FeedHealth, parts.bars[1].bar, unit)
    Step(parts.feedPower, FeedPower, parts.bars[2].bar, unit)
end

-- Le fond entoure la barre de vie et le filet de ressource, que celui-ci soit montré ou non : le cadre
-- garde la même taille d'une cible à l'autre.
local function PlaceBox(parts)
    if parts.boxed or not parts.box then return end
    parts.boxed = true
    local slot, kit = parts.slot, parts.kit
    parts.box:ClearAllPoints()
    parts.box:SetPoint("TOPLEFT", parts.origin, "TOPLEFT", slot.x - PAD, slot.y + PAD)
    parts.box:SetSize(slot.width + 2 * PAD, kit.health + 1 + kit.power + 2 * PAD)
    parts.box:Show()
    for _, edge in ipairs(parts.edges) do edge:Show() end
end

-- La couleur de nos remplissages, et l'image de remplissage du jeu rendue transparente là où sa barre
-- de vie n'est pas masquée en entier (petits cadres : elle porte des textes).
local function RefreshBars(parts)
    for _, entry in ipairs(parts.bars) do Paint(entry.fill, ColorOf(entry, parts.unit)) end
    local stock = parts.health and parts.health:GetStatusBarTexture()
    if stock and Differs(stock:GetAlpha(), 0) then stock:SetAlpha(0) end
end

-- « valeur | pour cent » du côté opposé au nom ; le texte unique (autres modes du jeu, « Mort ») aussi.
local function PlaceValues(parts)
    local bar, texts, mirror = parts.anchor, parts.healthTexts, parts.mirror
    if not bar then return end
    local edge, inset = mirror and "LEFT" or "RIGHT", mirror and INSET or -INSET
    for _, text in ipairs(texts.solo) do Pin(text, edge, bar, edge, inset, 0) end
    local value, percent, sep = texts.value, texts.percent, parts.sep
    if not (value and percent and sep) then return end
    if mirror then
        Pin(value, "LEFT", bar, "LEFT", INSET, 0)
        Pin(sep, "LEFT", value, "RIGHT", SEP_GAP, 0)
        Pin(percent, "LEFT", sep, "RIGHT", SEP_GAP, 0)
    else
        Pin(percent, "RIGHT", bar, "RIGHT", -INSET, 0)
        Pin(sep, "RIGHT", percent, "LEFT", -SEP_GAP, 0)
        Pin(value, "RIGHT", sep, "LEFT", -SEP_GAP, 0)
    end
    local both = Shown(value) and Shown(percent)
    if sep:IsShown() ~= both then sep:SetShown(both) end
end

-- La place que prennent les montants dans la barre. Si le jeu ne laisse pas mesurer un texte affiché
-- (valeur masquée), on garde la place prévue par le gabarit.
local function ValueRoom(parts)
    local texts = parts.healthTexts
    local total = 0
    for _, text in ipairs(AllTexts(texts)) do
        if Shown(text) then
            local width = Width(text)
            if not width then return parts.kit.room end
            total = total + width + SEP_GAP
        end
    end
    if total == 0 then return 0 end
    if parts.sep and parts.sep:IsShown() then total = total + (Width(parts.sep) or 4) + SEP_GAP end
    return math.ceil((total + MIDDLE) / ROOM_STEP) * ROOM_STEP
end

-- Le nom doit se lire en entier (demande de LJ, 2026-11-29) : sa police rétrécit d'un point à la fois
-- tant qu'il ne tient pas dans `width` ; à la taille minimale, il est coupé. Refait seulement quand le
-- nom ou la place changent. Un nom qui tient garde sa largeur naturelle : le niveau s'accroche à son bord.
function FitName(parts, width)
    local name, kit = parts.name, parts.kit
    local text = name:GetText()
    if Secret(text) then text = nil end
    if text ~= nil and text == parts.fitText and parts.fitWidth and math.abs(parts.fitWidth - width) < 0.5 then return end
    parts.fitText, parts.fitWidth = text, width
    local fits = false
    if text then
        name:SetWidth(0) -- sans largeur imposée, pour mesurer le nom entier
        local size = kit.name
        while true do
            name:SetFont(Style.BOLD, size, "OUTLINE")
            local needed = name.GetUnboundedStringWidth and name:GetUnboundedStringWidth() or name:GetStringWidth()
            local known = type(needed) == "number" and not Secret(needed)
            if known and needed <= width then
                fits = true
                break
            end
            if not known or size <= kit.min then break end
            size = size - 1
        end
    end
    if not fits then name:SetWidth(width) end
end

-- Le nom contre un bord de la barre de vie, avec toute la place que les montants laissent. Le niveau
-- n'est plus dans la barre (demande de LJ, 2026-11-29, pour lire le nom en entier) : il est à cheval sur
-- le bord du haut du cadre, dans le coin du côté du nom. Sur la cible : « 25+ », le « + » des élites
-- collé au niveau ; la tête de mort des cibles trop fortes prend la place du niveau.
local function PlaceTexts(parts)
    local bar, name, level, box, mirror = parts.anchor, parts.name, parts.level, parts.box, parts.mirror
    if not bar then return end
    local near = mirror and "RIGHT" or "LEFT"
    local toward = mirror and -1 or 1 -- du bord vers le milieu du cadre
    Pin(name, near, bar, near, toward * INSET, 0)
    FitName(parts, math.max(24, parts.slot.width - 2 * INSET - ValueRoom(parts)))
    if not (level and box) then return end
    local corner = mirror and "TOPRIGHT" or "TOPLEFT"
    local tag, tagWidth = parts.tag, 0
    if tag then
        local ok, kind = pcall(UnitClassification, parts.unit)
        local label = ok and not Secret(kind) and TAGS[kind] or ""
        if label ~= parts.tagText then
            parts.tagText = label
            tag:SetText(label)
        end
        if label ~= "" then tagWidth = Width(tag) or 8 end
    end
    -- En miroir, le « + » est au bord et le niveau à sa gauche ; sinon le niveau au bord, le « + » après.
    local levelAt, tagAt = CORNER, CORNER
    if mirror then levelAt = CORNER + tagWidth else tagAt = CORNER + (Width(level) or 14) end
    Pin(level, near, box, corner, toward * levelAt, 0)
    if tag then Pin(tag, near, box, corner, toward * tagAt, 0) end
    local skull = parts.skull
    if skull then
        Pin(skull, near, box, corner, toward * levelAt, 0)
        if Differs(skull:GetHeight(), 16) then skull:SetSize(12.5, 16) end
    end
end

-- Logo de faction un peu plus gros que celui du jeu (demande de LJ, 2026-11-29). Le jeu lui rend sa
-- taille quand il change d'image : toute taille qui n'est pas la nôtre est prise pour sa taille
-- d'origine, et agrandie à son tour. `sizes` : [logo] = { largeur, hauteur } voulues.
local BADGE_SCALE = 1.12

local function Grow(sizes, badge)
    local width, height = badge:GetSize()
    if type(width) ~= "number" or Secret(width) or Secret(height) or width < 1 or height < 1 then return end
    local want = sizes[badge]
    if want and math.abs(width - want[1]) < 0.5 and math.abs(height - want[2]) < 0.5 then return end
    want = { width * BADGE_SCALE, height * BADGE_SCALE }
    sizes[badge] = want
    badge:SetSize(want[1], want[2])
end

local function RefreshParts(parts)
    for _, region in ipairs(parts.hide) do
        if Differs(region:GetAlpha(), 0) then region:SetAlpha(0) end
    end
    for _, region in ipairs(parts.gone or {}) do
        if region:IsShown() then region:Hide() end
    end
    -- Chaque étape à part : un texte qui refuse de se ranger ne doit pas laisser la barre du jeu visible.
    local label = parts.label
    Step(label .. " : couleurs", RefreshBars, parts)
    if not Measure(parts) then return end
    if parts.legacy then
        Step(label .. " : place des barres", LegacyBars, parts)
        Step(label .. " : place du cadre", PlaceLegacy, parts)
        Step(label .. " : place des textes", LegacyTexts, parts)
        parts.hot = InCombatLockdown() and true or false
        Step(label .. " : habillage", DressLegacy, parts)
        return
    end
    Step(label .. " : place des barres", PlaceBars, parts)
    Step(label .. " : place du fond", PlaceBox, parts)
    if parts.name then Step(label .. " : place du nom", PlaceTexts, parts) end
    Step(label .. " : place des montants", PlaceValues, parts)
    if not parts.box then return end
    -- Logo de faction accolé au cadre, à l'extérieur, du côté du nom : sur le coin, il couvrirait le nom.
    local mirror = parts.mirror
    parts.badgeSizes = parts.badgeSizes or {}
    for _, badge in ipairs(parts.badges or {}) do
        Pin(badge, mirror and "LEFT" or "RIGHT", parts.box, mirror and "RIGHT" or "LEFT", mirror and 2 or -2, 0)
        Grow(parts.badgeSizes, badge)
    end
    -- Marque de raid (crâne, croix...) à cheval sur le haut du cadre : elle se posait sur le portrait.
    if parts.mark then Pin(parts.mark, "CENTER", parts.box, "TOP", 0, 0) end
    local hot = parts.unit == "player" and InCombatLockdown() and true or false
    if parts.hot ~= hot then
        parts.hot = hot
        Tint(parts.edges, hot and ROSE or CYAN, hot and HOT_ALPHA or LINE_ALPHA)
    end
end

function M:Refresh()
    if not (self.db.enabled and self.applied) then return end
    for _, parts in ipairs(records) do
        -- Un cadre caché n'est repris qu'une fois, pour être prêt quand il apparaîtra.
        if parts.frame:IsShown() or not parts.seen then
            parts.seen = true
            Step(parts.label .. " : rafraîchissement", RefreshParts, parts)
            Feed(parts)
        end
    end
end

-- Vie et ressource, vingt fois par seconde, pour les cadres affichés : la « cible de la cible » n'a pas
-- d'événement à elle, et une barre de vie doit suivre sans retard.
function M:Feed()
    if not (self.db.enabled and self.applied) then return end
    for _, parts in ipairs(records) do
        if parts.frame:IsShown() then
            Feed(parts)
            Flow(parts, PULSE)
        end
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

-- Valeur et pour cent toujours affichés (demandes de LJ, 2026-11-29) --------------------------------
-- C'est le jeu qui écrit ces textes et décide de les montrer : en permanence, ou seulement au survol.
-- Forcer leur affichage barre par barre obligerait à écrire dans les cadres du jeu, ce qui les
-- contamine. On passe donc par le réglage du jeu lui-même (Options > Interface > texte d'état), mis sur
-- « les deux » : valeur et pour cent. La valeur d'avant nous est gardée pour pouvoir la rendre.
-- Ce réglage vaut pour tous les cadres du jeu.

local WANTED = "BOTH"

local function ReadSetting(name)
    local ok, value = pcall(GetCVar, name)
    return ok and value or nil
end

function M:ApplyStatusText()
    if not self.db.statusText then return end
    local display = ReadSetting("statusTextDisplay")
    if display == nil or display == WANTED then return end
    self.db.statusBefore = self.db.statusBefore or { display = display, text = ReadSetting("statusText") }
    pcall(SetCVar, "statusTextDisplay", WANTED)
    pcall(SetCVar, "statusText", "1")
    ns.Print("cadres : valeur et pour cent de vie affichés en permanence (réglage « texte d'état » du jeu). "
        .. "/ljw cadres montants pour rendre ce réglage au jeu.")
end

function M:ToggleStatusText()
    self.db.statusText = not self.db.statusText
    if self.db.statusText then
        self:ApplyStatusText()
        if ReadSetting("statusTextDisplay") == WANTED then return ns.Print("cadres : valeur et pour cent affichés en permanence.") end
        return ns.Print("cadres : je n'ai pas pu changer le réglage du jeu ; choisis « les deux » dans Options > Interface.")
    end
    local before = self.db.statusBefore
    if before then
        pcall(SetCVar, "statusTextDisplay", before.display or "NONE")
        if before.text then pcall(SetCVar, "statusText", before.text) end
        self.db.statusBefore = nil
    end
    ns.Print("cadres : je ne touche plus au réglage « texte d'état » du jeu"
        .. (before and ", remis comme avant." or "."))
end

-- Rhabille les cadres, une seule fois ; ensuite seules les pièces qui bougent sont reprises.
function M:Apply()
    if self.applied or not self.db.enabled or not PlayerFrame then return end
    self.applied = true
    self.db.failures = nil -- celles de la séance précédente
    Resize(math.max(SCALE_LOW, math.min(SCALE_HIGH, self.db.scale or 1)))
    self:ApplyStatusText()
    local function Add(label, build, ...)
        local ok, parts = pcall(build, ...)
        if journal[label] == nil then journalOrder[#journalOrder + 1] = label end
        journal[label] = ok or tostring(parts)
        if not ok then return end
        parts.kit = parts.legacy and LEGACY_KIT or (parts.big and BIG or SMALL)
        Skin(label, parts)
    end
    -- Le joueur et son familier seulement : la cible, le focus et leurs cibles gardent le cadre du jeu
    -- (décision de LJ, 2026-12-29). TargetParts et le miroir de SmallParts restent pour le jour où on y revient.
    Add("joueur", PlayerParts)
    if PetFrame then Add("familier", SmallParts, PetFrame, "pet", false) end
    self:Refresh()
end

-- Change la taille du cadre du joueur, à chaud : tout est reposé au prochain rafraîchissement.
function M:SetScale(percent)
    local scale = math.max(SCALE_LOW, math.min(SCALE_HIGH, percent / 100))
    self.db.scale = scale
    Resize(scale)
    for _, parts in ipairs(records) do
        if parts.legacy then
            parts.slot, parts.placed, parts.fitText = nil, false, nil
            if parts.art then parts.art.placed = false end
            local kit = parts.kit
            for _, text in ipairs(AllTexts(parts.healthTexts)) do Font(text, true, kit.value, NEUTRAL, "OUTLINE") end
            if parts.sep then Font(parts.sep, true, kit.value, GREY, "OUTLINE") end
            if parts.level then Font(parts.level, true, kit.level, YELLOW, "OUTLINE") end
        end
    end
    self:Refresh()
    return scale
end

function M:OnEvent()
    portraitStale = true -- entrée en jeu, portrait ou modèle changé : le portrait est redemandé au jeu
    self:Apply()
    self:RefreshSoon()
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw cadres          : ce qui a été rhabillé, et ce qui a échoué.
-- /ljw cadres montants : valeur et pour cent de vie toujours affichés, ou réglage rendu au jeu.
-- /ljw cadres peints   : cadre du joueur peint au thème de la classe, ou neutre ; mêmes dimensions.
-- /ljw cadres taille <60-130> : taille du cadre du joueur, en pour cent.
-- /ljw cadres particules : particules de lumière autour du portrait, ou non.
-- /ljw cadres fumee : montre six secondes la fumée de camouflage (voleur).
-- /ljw cadres ombre <0-100> : opacité de l'ombre portée du cadre et des barres.
-- /ljw cadres halo <0-100> : force du halo lumineux, pour les thèmes qui en ont un.
function M:Status(arg)
    if arg == "montants" then return self:ToggleStatusText() end
    local shade = arg:match("^ombre%s*(%d*)$")
    if shade then -- l'opacité de l'ombre portée, pour le cadre et pour les barres
        if shade ~= "" then
            self.db.shadow = math.max(0, math.min(100, tonumber(shade)))
            Art.SetShadowAlpha(self.db.shadow / 100)
            self:Refresh()
        end
        return ns.Print(("cadres : ombre portée à %d %% d'opacité. /ljw cadres ombre <0-100>"):format(self.db.shadow or 60))
    end
    local halo = arg:match("^halo%s*(%d*)$")
    if halo then -- la force du halo lumineux, pour le cadre et pour les barres
        if halo ~= "" then
            self.db.halo = math.max(0, math.min(100, tonumber(halo)))
            Art.SetGlowAlpha(self.db.halo / 100)
            self:Refresh()
        end
        return ns.Print(("cadres : halo de couleur à %d %% (0 : coupé). /ljw cadres halo <0-100>"):format(self.db.halo or 0))
    end
    local size = arg:match("^taille%s*(%d*)$")
    if size then
        if size == "" then
            return ns.Print(("cadres : taille du cadre du joueur %d %%. /ljw cadres taille <60-130>"):format(
                math.floor((self.db.scale or 1) * 100 + 0.5)))
        end
        local scale = self:SetScale(tonumber(size))
        return ns.Print(("cadres : taille du cadre du joueur %d %%."):format(math.floor(scale * 100 + 0.5)))
    end
    if arg == "fumee" then -- la fumée du camouflage, six secondes, sans se camoufler
        self.shroudUntil = GetTime() + 6
        return ns.Print("cadres : fumée de camouflage montrée six secondes, si le thème de ta classe en a une.")
    end
    if arg == "particules" then
        self.db.particles = not self.db.particles
        self:Refresh()
        return ns.Print("cadres : particules et lumières animées du cadre " .. (self.db.particles and "allumées." or "éteintes."))
    end
    if arg == "peints" then
        self.db.painted = not self.db.painted
        self:Refresh()
        local themed = false
        for _, parts in ipairs(records) do themed = themed or (parts.art ~= nil and parts.art.theme ~= nil) end
        if self.db.painted and self.applied and not themed then
            return ns.Print("cadres : cadre peint demandé, mais ta classe n'a pas encore de thème : il reste neutre.")
        end
        return ns.Print("cadres : ton cadre est " .. (self.db.painted and "peint au thème de ta classe." or "neutre.")
            .. " Mêmes dimensions dans les deux cas.")
    end
    if not self.applied then return ns.Print("cadres : pas encore rhabillés.") end
    local failed = 0
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then failed = failed + 1 end
    end
    ns.Print(("rhabillage des cadres d'unité : %d cadres, %d étapes, %d en échec"):format(#records, #journalOrder, failed))
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then print(("  %s : %s"):format(name, journal[name])) end
    end
    for _, parts in ipairs(records) do
        local slot = parts.slot
        if slot then
            print(("  %s : barre de %d sur %d, %s"):format(parts.label, slot.width + 0.5, parts.kit.health,
                slot.centred and "centrée dans sa zone du mode édition" or "à la place que le jeu lui donnait"))
        else
            print(("  %s : pas encore mesuré (cadre jamais affiché)"):format(parts.label))
        end
    end
    for _, parts in ipairs(records) do
        if parts.art then
            print(("  cadre du joueur : %s (%s). /ljw cadres peints"):format(
                parts.art.key and ("images « " .. parts.art.key .. " »") or "pas encore habillé",
                self.db.painted and "peint demandé" or "neutre demandé"))
            if parts.art.fx and parts.art.fx.shroud then -- ce que le jeu dit du camouflage
                local ok, hidden = pcall(function() return IsStealthed() end)
                print(("  fumée de camouflage : %s (IsStealthed : %s ; forme : %s). /ljw cadres fumee pour la voir"):format(
                    Art.Stealthed() and "camouflé" or "pas camouflé", ok and tostring(hidden) or "absente",
                    tostring(Art.Form() or "aucune")))
            end
        end
    end
    print(("  montants : %s (réglage du jeu : %s)"):format(self.db.statusText and "valeur et pour cent" or "laissés au jeu",
        tostring(ReadSetting("statusTextDisplay"))))
end

M.commands = {
    cadres = M.Status,
}

-- Cycle de vie ----------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED", "UNIT_PET", "UNIT_FACTION", "UNIT_DISPLAYPOWER", "UNIT_LEVEL",
    "UNIT_CLASSIFICATION_CHANGED", "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE",
    "UPDATE_SHAPESHIFT_FORM" } -- la forme d'ombre change le thème du cadre ; sinon le battement s'en charge

function M:OnEnable()
    Art.SetShadowAlpha((self.db.shadow or 60) / 100) -- les barres prennent le même réglage
    Art.SetGlowAlpha((self.db.halo or 0) / 100)
    for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
    -- Le portrait du joueur seulement : ces événements tombent pour toutes les unités alentour.
    self:RegisterUnitEvent("UNIT_PORTRAIT_UPDATE", "player")
    self:RegisterUnitEvent("UNIT_MODEL_CHANGED", "player")
    -- Battement : la « cible de la cible » change sans événement, et le jeu peut reposer une pièce.
    if not self.beat then
        self.beat = ns.Ticker("UnitFrames : battement BEAT", BEAT, function()
            M:Apply()
            M:Refresh()
        end)
    end
    if not self.pulse then
        self.pulse = ns.Ticker("UnitFrames : battement PULSE", PULSE, function()
            M:Feed()
        end)
    end
    if self.applied then ns.Print("cadres : rhabillage réactivé pour les pièces qui changent ; un /reload remet tout d'aplomb.") end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.beat then
        self.beat:Cancel()
        self.beat = nil
    end
    if self.pulse then
        self.pulse:Cancel()
        self.pulse = nil
    end
    if self.applied then ns.Print("cadres : rhabillage coupé, fais /reload pour retrouver les cadres d'origine.") end
end
