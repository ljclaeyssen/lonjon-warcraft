-- UnitFrames.lua : les cadres du joueur, de la cible, du familier et du focus, à notre style.
--
-- Comme pour la fenêtre de métier (Modules/Skins.lua), ce sont les cadres du jeu que l'on rhabille : ils
-- gardent leur clic, leur menu, leurs auras et leur place réglée dans le mode édition. Rendu « A, portrait
-- gardé » de la maquette choisie par LJ le 2026-11-29, vie à la couleur de la classe ou de l'hostilité.
--
-- Méthode : les décors du jeu sont rendus transparents (le jeu change ses images, pas leur transparence),
-- nos aplats et filets sont posés en textures. On ne touche qu'à des régions (textures, textes), jamais
-- à la taille ni à la place d'un cadre : rien ici n'est interdit en combat.
--
-- Barres : notre texture unie est accrochée au rectangle de l'image de remplissage du jeu, elle-même
-- rendue transparente. C'est donc toujours le jeu qui dimensionne la barre, et l'on n'a aucune valeur à
-- lire (la vie et le mana sont masqués sur ce client).
--
-- Structure relevée le 2026-11-29 (/ljw releve playerframe,targetframe,petframe,focusframe,...).
-- Chaque étape est tentée à part et notée : /ljw cadres dit lesquelles ont échoué.
-- Un rhabillage ne se défait pas à chaud : après /ljw unitframes off, il faut un /reload.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("UnitFrames", {
    statusText = true, -- montants de vie et de ressource toujours affichés (réglage « texte d'état » du jeu)
})

local PANEL, NEUTRAL, CYAN, ROSE = Style.PANEL, Style.NEUTRAL, Style.GOOD, Style.BAD
local GREY = { 0.56, 0.6, 0.63 }
local GREEN, YELLOW, RED = { 0.25, 0.78, 0.38 }, { 0.9, 0.76, 0.2 }, { 0.86, 0.26, 0.24 }
local MANA = { 0.08, 0.24, 0.66 }  -- le bleu profond du module Mana
local PANEL_ALPHA, BACK_ALPHA = 0.82, 0.08
local LINE_ALPHA, HOT_ALPHA, PORTRAIT_LINE = 0.3, 0.9, 0.25
local PAD = 5                      -- marge du fond autour des pièces
-- Nom : police, taille minimale (elle rétrécit jusque-là pour qu'il tienne en entier, puis il est coupé),
-- écart entre le haut de la barre de vie et le bas du nom. Grands cadres (joueur, cible, focus) puis petits.
local BIG_NAME = { size = 12, min = 9, gap = 3, bold = true }
local SMALL_NAME = { size = 10, min = 8, gap = 2, bold = false }
local PORTRAIT_GAP = 5             -- entre le portrait et les barres
local TAG_GAP = 6                  -- entre le nom et « élite »
local BEAT = 0.5
local TAGS = { elite = "élite", rareelite = "rare élite", rare = "rare", worldboss = "boss" }
local SIDES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }

local records = {} -- un par cadre rhabillé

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

-- Les arguments non nuls, dans l'ordre : une pièce absente ne troue pas la liste.
local function List(...)
    local list = {}
    for index = 1, select("#", ...) do
        local value = select(index, ...)
        if value then list[#list + 1] = value end
    end
    return list
end

local function Font(text, bold, size, color, flags)
    if not text then return end
    text:SetFont(bold and Style.BOLD or Style.REGULAR, size, flags or "")
    if color then text:SetTextColor(color[1], color[2], color[3]) end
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
local function Pin(region, point, relative, relativePoint, x, y)
    if not (region and relative) then return end
    if region:GetNumPoints() == 1 then
        local at, to, toPoint, atX, atY = region:GetPoint(1)
        if at == point and to == relative and toPoint == relativePoint
            and math.abs((atX or 0) - x) < 0.5 and math.abs((atY or 0) - y) < 0.5 then
            return
        end
    end
    region:ClearAllPoints()
    region:SetPoint(point, relative, relativePoint, x, y)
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

local function BarTexts(holder, bar)
    return List(holder.HealthBarText, holder.ManaBarText, holder.TextString, holder.LeftText, holder.RightText,
        holder.DeadText, holder.UnconsciousText, bar ~= holder and bar.DeadText or nil,
        bar ~= holder and bar.UnconsciousText or nil)
end

local function PlayerParts()
    local frame = PlayerFrame
    local container = frame.PlayerFrameContainer
    local content = frame.PlayerFrameContent
    local main, contextual = content.PlayerFrameContentMain, content.PlayerFrameContentContextual
    local health, power = main.HealthBarsContainer, main.ManaBarArea and main.ManaBarArea.ManaBar
    return {
        unit = "player", frame = frame, origin = container, big = true, fit = true,
        portrait = container.PlayerPortrait, mask = container.PlayerPortraitMask,
        hide = List(container.FrameTexture, container.VehicleFrameTexture, container.AlternatePowerFrameTexture,
            container.FrameFlash, main.StatusTexture, main.LevelBackgroundCircle,
            contextual and contextual.PlayerPortraitCornerIcon),
        name = PlayerName, level = PlayerLevelText, labels = main,
        badges = List(main.PvpBackgroundIcon, contextual and contextual.PVPIcon), badgeCorner = "TOPLEFT",
        health = health.HealthBar, healthTexts = BarTexts(health, health.HealthBar),
        power = power, powerTexts = power and BarTexts(power, power) or {},
    }
end

-- La cible et le focus ont le même gabarit.
local function TargetParts(frame, unit)
    local container = frame.TargetFrameContainer
    local main = frame.TargetFrameContent.TargetFrameContentMain
    local contextual = frame.TargetFrameContent.TargetFrameContentContextual
    local health, power = main.HealthBarsContainer, main.ManaBar
    return {
        unit = unit, frame = frame, origin = container, big = true, tagged = true, fit = true, align = true,
        portrait = container.Portrait, mask = container.PortraitMask,
        hide = List(container.FrameTexture, container.Flash, container.BossPortraitFrameTexture, main.ReputationColor,
            main.LevelBackgroundCircle),
        name = main.Name, level = main.LevelText, labels = main,
        badges = List(contextual and contextual.PvpBackgroundIcon, contextual and contextual.PvpIcon),
        badgeCorner = "TOPRIGHT",
        health = health.HealthBar, healthTexts = BarTexts(health, health.HealthBar),
        power = power, powerTexts = power and BarTexts(power, power) or {},
    }
end

-- Le familier et les deux « cible de la cible » : petits cadres, même gabarit à quelques noms près.
-- `fit` : portrait ramené à la hauteur du nom et des barres, ressource alignée sur la vie. Pas pour le
-- familier, dont la barre de vie est accrochée au portrait : déplacer l'un déplacerait l'autre.
local function SmallParts(frame, unit, fit)
    local health, power = frame.healthbar or frame.HealthBar, frame.manabar or frame.ManaBar
    return {
        unit = unit, frame = frame, origin = frame, fit = fit, align = fit,
        portrait = frame.portrait or frame.Portrait, mask = frame.PortraitMask,
        hide = List(frame.FrameTexture, frame == PetFrame and PetFrameTexture or nil, frame.threatIndicator,
            frame == PetFrame and PetAttackModeTexture or nil),
        name = frame.name or frame.Name or (frame == PetFrame and PetName or nil),
        health = health, healthTexts = health and BarTexts(health, health) or {},
        power = power, powerTexts = power and BarTexts(power, power) or {},
    }
end

-- Rhabillage, une fois par cadre ------------------------------------------------------------------

local function Cover(bar, kind)
    local back = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
    back:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    back:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    back:SetColorTexture(1, 1, 1, BACK_ALPHA)
    return { bar = bar, kind = kind, back = back, inset = 0 }
end

local function Skin(label, parts)
    parts.label, parts.bars = label, {}
    Step(label .. " : décors", function()
        for _, region in ipairs(parts.hide) do region:SetAlpha(0) end
    end)
    Step(label .. " : fond", function()
        local owner = parts.origin
        parts.box = owner:CreateTexture(nil, "BACKGROUND", nil, -8)
        parts.box:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
        -- En attendant la première mesure : l'emprise que le jeu donne au cadre dans son mode édition.
        if parts.frame.Selection then parts.box:SetAllPoints(parts.frame.Selection) else parts.box:SetAllPoints(owner) end
        parts.edges = Outline(owner, parts.box, "BACKGROUND", -7)
        Tint(parts.edges, CYAN, LINE_ALPHA)
    end)
    Step(label .. " : portrait", function()
        if not parts.portrait then return end
        Tint(Outline(parts.origin, parts.portrait, "BORDER", 0), NEUTRAL, PORTRAIT_LINE)
    end)
    Step(label .. " : barres", function()
        if parts.health then parts.bars[#parts.bars + 1] = Cover(parts.health, "health") end
        if parts.power then parts.bars[#parts.bars + 1] = Cover(parts.power, "power") end
    end)
    Step(label .. " : textes", function()
        Font(parts.name, parts.nameStyle.bold, parts.nameStyle.size, NEUTRAL)
        if parts.name and parts.fit then
            parts.name:SetJustifyH("LEFT")
            parts.name:SetWordWrap(false)
        end
        if parts.level then
            -- Le niveau va dans le coin du portrait. Celui de la cible garde la couleur que le jeu lui
            -- donne (difficulté du combat).
            Font(parts.level, true, 10, not parts.tagged and NEUTRAL or nil, "OUTLINE")
            parts.level:SetJustifyH("RIGHT")
        end
        -- Montants en gras : le maigre à contour se lisait mal sur une barre claire (LJ, 2026-11-29).
        for _, text in ipairs(parts.healthTexts) do Font(text, true, 11, NEUTRAL, "OUTLINE") end
        for _, text in ipairs(parts.powerTexts) do Font(text, true, 10, NEUTRAL, "OUTLINE") end
        if parts.tagged then
            parts.tag = Style.Label(parts.labels, false, 11, "RIGHT")
            parts.tag:SetTextColor(YELLOW[1], YELLOW[2], YELLOW[3])
            parts.tagText = ""
        end
    end)
    records[#records + 1] = parts
end

-- Rafraîchissement, répété ------------------------------------------------------------------

-- Pose notre remplissage sur celui du jeu, que l'on rend transparent.
local function RefreshBar(entry, unit)
    local stock = entry.bar:GetStatusBarTexture()
    if not stock then return end
    if stock ~= entry.stock or entry.placed ~= entry.inset then
        entry.stock, entry.placed = stock, entry.inset
        if not entry.fill then
            local layer, sublevel = stock:GetDrawLayer()
            entry.fill = entry.bar:CreateTexture(nil, layer or "ARTWORK", nil, math.min(7, (tonumber(sublevel) or 0) + 1))
        end
        entry.fill:ClearAllPoints()
        entry.fill:SetPoint("TOPLEFT", stock, "TOPLEFT", 0, 0)
        entry.fill:SetPoint("BOTTOMRIGHT", stock, "BOTTOMRIGHT", 0, entry.inset)
        entry.back:SetPoint("BOTTOMRIGHT", entry.bar, "BOTTOMRIGHT", 0, entry.inset)
    end
    if stock:GetAlpha() ~= 0 then stock:SetAlpha(0) end
    Paint(entry.fill, ColorOf(entry, unit))
end

-- Sur le cadre du joueur, la barre de vie du jeu descend de deux pixels sous le haut de la barre de
-- mana (un masque le cachait) : notre remplissage s'arrête un pixel au-dessus.
local function Overlap(parts)
    local health, power = parts.bars[1], parts.power
    if not (health and health.kind == "health" and power and power:IsShown()) then return end
    local bottom, top = parts.health:GetBottom(), power:GetTop()
    if not (bottom and top) then return end
    local inset = top - bottom + 1
    health.inset = inset > 0 and inset or 0
end

-- Le nom doit se lire en entier (demande de LJ, 2026-11-29) : sa police rétrécit d'un point à la fois
-- tant qu'il ne tient pas dans `width` ; en dessous de NAME_MIN, il est coupé. Refait seulement quand
-- le nom ou la place changent.
local function FitName(parts, width)
    local name = parts.name
    local text = name:GetText()
    if Secret(text) then text = nil end
    if text ~= nil and text == parts.fitText and parts.fitWidth and math.abs(parts.fitWidth - width) < 0.5 then return end
    parts.fitText, parts.fitWidth = text, width
    if text then
        local style = parts.nameStyle
        name:SetWidth(0) -- sans largeur imposée, pour mesurer le nom entier
        local size = style.size
        while true do
            name:SetFont(style.bold and Style.BOLD or Style.REGULAR, size, "")
            local needed = name.GetUnboundedStringWidth and name:GetUnboundedStringWidth() or name:GetStringWidth()
            if size <= style.min or type(needed) ~= "number" or Secret(needed) or needed <= width then break end
            size = size - 1
        end
    end
    name:SetWidth(width)
end

-- Le nom prend toute la ligne au-dessus de la barre de vie ; le niveau va dans le coin du portrait ;
-- « élite », « rare » ou « boss » se met au bout de la ligne du nom.
local function PlaceTexts(parts)
    local bar = parts.health
    local NAME_GAP = parts.nameStyle.gap
    Pin(parts.name, "BOTTOMLEFT", bar, "TOPLEFT", 1, NAME_GAP)
    local room = 0
    if parts.tag then
        local ok, kind = pcall(UnitClassification, parts.unit)
        local label = ok and not Secret(kind) and TAGS[kind] or ""
        if label ~= parts.tagText then
            parts.tagText = label
            parts.tag:SetText(label)
        end
        Pin(parts.tag, "BOTTOMRIGHT", bar, "TOPRIGHT", -1, NAME_GAP)
        if label ~= "" then room = parts.tag:GetStringWidth() + TAG_GAP end
    end
    if parts.level and parts.portrait then Pin(parts.level, "BOTTOMRIGHT", parts.portrait, "BOTTOMRIGHT", -2, 2) end
    local width = bar:GetWidth()
    if type(width) == "number" and not Secret(width) and width > room + 20 then FitName(parts, width - room - 2) end
end

-- Le portrait ne dicte pas la hauteur du cadre (demande de LJ, 2026-11-29) : il prend celle du nom et
-- des deux barres, et se range contre elles. Sa place se compte depuis le coin du cadre, pas depuis les
-- barres : rien ne dépend ainsi de rien en boucle. La barre de ressource compte même cachée, pour que le
-- portrait garde la même taille d'une cible à l'autre.
local function PlacePortrait(parts)
    local portrait, health, origin, power = parts.portrait, parts.health, parts.origin, parts.power
    if not (parts.fit and portrait and health) then return end
    local originLeft, originTop = origin:GetLeft(), origin:GetTop()
    local top, bottom, left, right = health:GetTop(), health:GetBottom(), health:GetLeft(), health:GetRight()
    if not (originLeft and originTop and top and bottom and left and right) then return end
    if power and power:GetBottom() and power:GetLeft() and power:GetRight() then
        bottom = math.min(bottom, power:GetBottom())
        left, right = math.min(left, power:GetLeft()), math.max(right, power:GetRight())
    end
    top = top + parts.nameStyle.gap + parts.nameStyle.size
    local side = top - bottom
    if parts.portraitLeft == nil then -- de quel côté des barres le jeu l'a mis
        local at = portrait:GetLeft()
        if not at then return end
        parts.portraitLeft = at < left
    end
    if math.abs(portrait:GetWidth() - side) > 0.5 or math.abs(portrait:GetHeight() - side) > 0.5 then
        portrait:SetSize(side, side)
    end
    local x = parts.portraitLeft and (left - PORTRAIT_GAP - side) or (right + PORTRAIT_GAP)
    Pin(portrait, "TOPLEFT", origin, "TOPLEFT", x - originLeft, top - originTop)
end

-- Sur la cible, le focus et les « cible de la cible », le jeu fait la barre de ressource plus large que
-- la barre de vie (son décor la débordait). On la ramène à la même largeur, calée dessous. C'est la seule
-- opération sur un cadre : elle attend la fin du combat si la barre est protégée.
local function AlignPower(parts)
    local health, power = parts.health, parts.power
    if not (parts.align and health and power) then return end
    if InCombatLockdown() and power:IsProtected() then return end
    local width = health:GetWidth()
    if type(width) ~= "number" or Secret(width) or width < 10 then return end
    if math.abs(power:GetWidth() - width) > 0.5 then power:SetWidth(width) end
    Pin(power, "TOPLEFT", health, "BOTTOMLEFT", 0, -1)
end

-- Logo de faction un peu plus gros que celui du jeu (demande de LJ, 2026-11-29). Le jeu lui rend sa
-- taille quand il change d'image : toute taille qui n'est pas la nôtre est prise pour sa taille
-- d'origine, et agrandie à son tour. `sizes` : [logo] = { largeur, hauteur } voulues.
local BADGE_SCALE = 1.12

local function Grow(sizes, badge)
    local width, height = badge:GetSize()
    if type(width) ~= "number" or Secret(width) or width < 1 or height < 1 then return end
    local want = sizes[badge]
    if want and math.abs(width - want[1]) < 0.5 and math.abs(height - want[2]) < 0.5 then return end
    want = { width * BADGE_SCALE, height * BADGE_SCALE }
    sizes[badge] = want
    badge:SetSize(want[1], want[2])
end

-- Le fond épouse les pièces visibles (portrait, nom, barres), où que le jeu les ait mises.
local function PlaceBox(parts)
    local origin = parts.origin
    local originLeft, originTop = origin:GetLeft(), origin:GetTop()
    if not (originLeft and originTop) then return end
    local left, right, top, bottom
    for _, piece in ipairs(parts.pieces) do
        if piece:IsShown() then
            local l, r, t, b = piece:GetLeft(), piece:GetRight(), piece:GetTop(), piece:GetBottom()
            if l and r and t and b then
                left, right = left and math.min(left, l) or l, right and math.max(right, r) or r
                top, bottom = top and math.max(top, t) or t, bottom and math.min(bottom, b) or b
            end
        end
    end
    if not left then return end
    local x, y = left - originLeft - PAD, top - originTop + PAD
    local width, height = right - left + 2 * PAD, top - bottom + 2 * PAD
    if parts.boxX and math.abs(parts.boxX - x) < 0.5 and math.abs(parts.boxY - y) < 0.5
        and math.abs(parts.boxW - width) < 0.5 and math.abs(parts.boxH - height) < 0.5 then
        return
    end
    parts.boxX, parts.boxY, parts.boxW, parts.boxH = x, y, width, height
    parts.box:ClearAllPoints()
    parts.box:SetPoint("TOPLEFT", origin, "TOPLEFT", x, y)
    parts.box:SetSize(width, height)
end

local function RefreshParts(parts)
    for _, region in ipairs(parts.hide) do
        if region:GetAlpha() ~= 0 then region:SetAlpha(0) end
    end
    local portrait, mask = parts.portrait, parts.mask
    if portrait and mask and portrait.GetNumMaskTextures and portrait:GetNumMaskTextures() > 0 then
        portrait:RemoveMaskTexture(mask) -- portrait carré
    end
    AlignPower(parts)
    if parts.fit and parts.health and parts.name then PlaceTexts(parts) end
    Overlap(parts)
    for _, entry in ipairs(parts.bars) do RefreshBar(entry, parts.unit) end
    PlacePortrait(parts)
    if parts.box then
        PlaceBox(parts)
        -- Logo de faction à cheval sur le coin du cadre, côté portrait (demande de LJ, 2026-11-29).
        parts.badgeSizes = parts.badgeSizes or {}
        for _, badge in ipairs(parts.badges or {}) do
            Pin(badge, "CENTER", parts.box, parts.badgeCorner, 0, 0)
            Grow(parts.badgeSizes, badge)
        end
        local hot = parts.unit == "player" and InCombatLockdown() and true or false
        if parts.hot ~= hot then
            parts.hot = hot
            Tint(parts.edges, hot and ROSE or CYAN, hot and HOT_ALPHA or LINE_ALPHA)
        end
    end
end

function M:Refresh()
    if not (self.db.enabled and self.applied) then return end
    for _, parts in ipairs(records) do
        -- Un cadre caché n'est repris qu'une fois, pour être prêt quand il apparaîtra.
        if parts.frame:IsShown() or not parts.seen then
            parts.seen = true
            Step(parts.label .. " : rafraîchissement", RefreshParts, parts)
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

-- Montants toujours affichés (demande de LJ, 2026-11-29) ------------------------------------------
-- C'est le jeu qui écrit ces textes et décide de les montrer : en permanence, ou seulement au survol.
-- Forcer leur affichage barre par barre obligerait à écrire dans les cadres du jeu, ce qui les
-- contamine. On passe donc par le réglage du jeu lui-même (Options > Interface > texte d'état), mis sur
-- « valeur numérique » s'il était sur « aucun ». L'ancienne valeur est gardée pour pouvoir la rendre.
-- Ce réglage vaut pour la vie comme pour la ressource, et pour tous les cadres.

local function ReadSetting(name)
    local ok, value = pcall(GetCVar, name)
    return ok and value or nil
end

function M:ApplyStatusText()
    if not self.db.statusText or ReadSetting("statusTextDisplay") ~= "NONE" then return end
    self.db.statusBefore = { display = "NONE", text = ReadSetting("statusText") }
    pcall(SetCVar, "statusTextDisplay", "NUMERIC")
    pcall(SetCVar, "statusText", "1")
    ns.Print("cadres : montants de vie et de ressource affichés en permanence (réglage « texte d'état » du jeu). "
        .. "/ljw cadres montants pour revenir à l'affichage au survol.")
end

function M:ToggleStatusText()
    self.db.statusText = not self.db.statusText
    if self.db.statusText then
        self:ApplyStatusText()
        if ReadSetting("statusTextDisplay") ~= "NONE" then return ns.Print("cadres : montants affichés en permanence.") end
        return ns.Print("cadres : je n'ai pas pu changer le réglage du jeu ; coche-le dans Options > Interface.")
    end
    local before = self.db.statusBefore
    if before then
        pcall(SetCVar, "statusTextDisplay", before.display or "NONE")
        if before.text then pcall(SetCVar, "statusText", before.text) end
        self.db.statusBefore = nil
    end
    ns.Print("cadres : je ne touche plus au réglage « texte d'état » du jeu"
        .. (before and ", remis comme avant (au survol)." or "."))
end

-- Rhabille les cadres, une seule fois ; ensuite seules les pièces qui bougent sont reprises.
function M:Apply()
    if self.applied or not self.db.enabled or not PlayerFrame then return end
    self.applied = true
    self:ApplyStatusText()
    local function Add(label, build, ...)
        local ok, parts = pcall(build, ...)
        if journal[label] == nil then journalOrder[#journalOrder + 1] = label end
        journal[label] = ok or tostring(parts)
        if not ok then return end
        parts.pieces = List(parts.portrait, parts.name, parts.health, parts.power)
        parts.nameStyle = parts.big and BIG_NAME or SMALL_NAME
        Skin(label, parts)
    end
    Add("joueur", PlayerParts)
    if TargetFrame then Add("cible", TargetParts, TargetFrame, "target") end
    if FocusFrame then Add("focus", TargetParts, FocusFrame, "focus") end
    if PetFrame then Add("familier", SmallParts, PetFrame, "pet") end
    local targetTarget = TargetFrame and (TargetFrame.totFrame or TargetFrameToT) or TargetFrameToT
    if targetTarget then Add("cible de la cible", SmallParts, targetTarget, "targettarget", true) end
    local focusTarget = FocusFrame and (FocusFrame.totFrame or FocusFrameToT) or FocusFrameToT
    if focusTarget then Add("cible du focus", SmallParts, focusTarget, "focustarget", true) end
    self:Refresh()
end

function M:OnEvent()
    self:Apply()
    self:RefreshSoon()
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw cadres          : ce qui a été rhabillé, et ce qui a échoué.
-- /ljw cadres montants : montants de vie et de ressource toujours affichés, ou seulement au survol.
function M:Status(arg)
    if arg == "montants" then return self:ToggleStatusText() end
    if not self.applied then return ns.Print("cadres : pas encore rhabillés.") end
    local failed = 0
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then failed = failed + 1 end
    end
    ns.Print(("rhabillage des cadres d'unité : %d cadres, %d étapes, %d en échec"):format(#records, #journalOrder, failed))
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then print(("  %s : %s"):format(name, journal[name])) end
    end
    print(("  montants : %s (réglage du jeu : %s)"):format(self.db.statusText and "toujours affichés" or "laissés au jeu",
        tostring(ReadSetting("statusTextDisplay"))))
end

M.commands = {
    cadres = M.Status,
}

-- Cycle de vie ----------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED", "UNIT_PET", "UNIT_FACTION", "UNIT_DISPLAYPOWER", "UNIT_LEVEL",
    "UNIT_CLASSIFICATION_CHANGED", "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE" }

function M:OnEnable()
    for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
    -- Battement : la « cible de la cible » change sans événement, et le jeu peut reposer une pièce.
    if not self.beat then
        self.beat = C_Timer.NewTicker(BEAT, function()
            M:Apply()
            M:Refresh()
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
    if self.applied then ns.Print("cadres : rhabillage coupé, fais /reload pour retrouver les cadres d'origine.") end
end
