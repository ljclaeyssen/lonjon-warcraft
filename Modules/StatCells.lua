-- StatCells.lua : la « cellule » d'une stat, sans rien savoir des stats elles-mêmes.
--
--      1.39          ancienne valeur, petite
--     1.16s          nouvelle valeur, grande et grasse
--    ─────────       trait fin
--    vit. attaque    libellé
--
-- Le dessin vient de Style.lua (la « face »). Une cellule en a trois, identiques :
--   * la face neutre, de couleur imposée, pour les cas où le code connaît les valeurs ;
--   * les faces « monte » et « descend », pour le combat, où le code Lua ne peut ni comparer deux
--     valeurs masquées ni savoir laquelle des deux faces se voit.
--
-- Comparaison par le moteur d'affichage. Une StatusBar invisible, large comme la cellule, reçoit pour
-- bornes l'ancienne et la nouvelle valeur. Mesuré en jeu le 2026-11-27 avec des nombres ordinaires :
--   bornes dans l'ordre, valeur = borne haute -> barre pleine ;
--   bornes égales                             -> barre vide, quelle que soit la valeur ;
--   bornes à l'envers                         -> le client les rend égales, donc barre vide.
-- La barre « monte » (bornes ancienne puis nouvelle, valeur nouvelle) est donc pleine si la stat a
-- monté et vide sinon ; la barre « descend » (bornes nouvelle puis ancienne, valeur ancienne) pleine
-- si elle a baissé. Un tout ou rien exact, sans que le code en sache rien.
--
-- Chaque face est dans un cadre rogneur calé sur le remplissage de sa barre : elle se voit quand la
-- barre est pleine. Et comme un remplissage vide a une largeur nulle, les barres servent aussi
-- d'espaceurs : la barre « descend » part de la fin du remplissage « monte », et la cellule suivante
-- de la fin du remplissage « descend ». Les cellules visibles se tassent d'elles-mêmes.
--
-- Les textes passent par SetFormattedText et acceptent donc des valeurs masquées.
local _, ns = ...

local Style = ns.Style

local Cells = {}
ns.StatCells = Cells

local WIDTH = 112
local SIZES = { top = 12, main = 24, label = 11, rule = WIDTH - 28, scrim = WIDTH }
local HEIGHT = Style.FaceHeight(SIZES)

Cells.WIDTH, Cells.HEIGHT = WIDTH, HEIGHT
Cells.GOOD, Cells.BAD, Cells.NEUTRAL = Style.GOOD, Style.BAD, Style.NEUTRAL

local function Fill(face, label, oldFormat, newFormat, oldValues, newValues)
    face.label:SetText(Style.Spaced(label))
    face.top:SetFormattedText(oldFormat, unpack(oldValues))
    face.main:SetFormattedText(newFormat, unpack(newValues))
end

local function StepBar(parent, reverse)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(WIDTH, HEIGHT)
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetStatusBarColor(1, 1, 1, 0)
    bar:SetReverseFill(reverse)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return bar
end

-- Pleine si `new` > `old`, vide sinon. Inverser les deux arguments donne « a baissé ».
local function Compare(bar, old, new)
    bar:SetMinMaxValues(old, new)
    bar:SetValue(new)
end

-- Une barre de comparaison et la face qu'elle laisse voir. Le rogneur déborde d'un pixel à gauche
-- pour ne jamais avoir une largeur nulle.
local function Switch(cell, anchor, anchorPoint)
    local bar = StepBar(cell, false)
    bar:SetPoint("TOPLEFT", anchor, anchorPoint, 0, 0)
    local fill = bar:GetStatusBarTexture()
    local clip = CreateFrame("Frame", nil, cell)
    clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 0)
    clip:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, 0)
    return { bar = bar, fill = fill, clip = clip, face = Style.Face(clip, bar, SIZES) }
end

local Cell = {}

-- Face neutre, de la couleur donnée. `oldValues` et `newValues` sont des listes, lisibles ou masquées.
function Cell:ShowPlain(color, label, oldFormat, newFormat, oldValues, newValues)
    Style.Paint(self.plain, color)
    Fill(self.plain, label, oldFormat, newFormat, oldValues, newValues)
    self.plainHolder:Show()
    self.up.clip:Hide()
    self.down.clip:Hide()
    self:Show()
end

-- Faces « monte » et « descend », départagées par le moteur d'affichage qui compare la première
-- nouvelle valeur à la première ancienne. Aucune ne se voit si elles sont égales.
function Cell:ShowCompared(higherIsGood, label, oldFormat, newFormat, oldValues, newValues)
    local old, new = oldValues[1], newValues[1]
    Compare(self.up.bar, old, new)
    Compare(self.down.bar, new, old)
    Style.Paint(self.up.face, higherIsGood and Style.GOOD or Style.BAD)
    Style.Paint(self.down.face, higherIsGood and Style.BAD or Style.GOOD)
    Fill(self.up.face, label, oldFormat, newFormat, oldValues, newValues)
    Fill(self.down.face, label, oldFormat, newFormat, oldValues, newValues)
    self.plainHolder:Hide()
    self.up.clip:Show()
    self.down.clip:Show()
    self:Show()
end

-- Fondu purement décoratif après `hold` secondes : c'est à l'appelant de cacher la cellule à la fin.
function Cell:FadeAfter(hold, duration)
    self.fade:Stop()
    self:SetAlpha(1)
    self.fadeAlpha:SetStartDelay(hold)
    self.fadeAlpha:SetDuration(duration)
    self.fade:Play()
end

function Cell:Reset()
    self.fade:Stop()
    self:SetAlpha(1)
    self:Hide()
end

-- Région où finit la cellule quand elle est comparée : son bord droit est le point de départ de la
-- suivante, décalé d'une cellule si celle-ci est visible, de rien sinon.
function Cell:End()
    return self.down.fill
end

function Cells.Create(parent)
    local cell = CreateFrame("Frame", nil, parent)
    cell:SetSize(WIDTH, HEIGHT)
    cell.plainHolder = CreateFrame("Frame", nil, cell)
    cell.plainHolder:SetAllPoints(cell)
    cell.plain = Style.Face(cell.plainHolder, cell, SIZES)
    cell.up = Switch(cell, cell, "TOPLEFT")
    cell.down = Switch(cell, cell.up.fill, "TOPRIGHT")
    cell.fade = cell:CreateAnimationGroup()
    cell.fadeAlpha = cell.fade:CreateAnimation("Alpha")
    cell.fadeAlpha:SetFromAlpha(1)
    cell.fadeAlpha:SetToAlpha(0)
    cell.fade:SetToFinalAlpha(true)
    for name, method in pairs(Cell) do cell[name] = method end
    cell:Hide()
    return cell
end

-- Règle de centrage -----------------------------------------------------------------------
-- Pour centrer une rangée dont le code ignore la largeur, on la mesure une seconde fois à l'échelle
-- un demi : les mêmes barres, dans un cadre réduit de moitié, alignées vers la gauche à partir d'un
-- point. Leur extrémité se trouve alors à une demi-rangée à gauche de ce point : c'est de là que part
-- la vraie rangée.

local Ruler = {}
Ruler.__index = Ruler

-- `anchor`, `point` : le milieu autour duquel centrer.
function Cells.CreateRuler(parent, anchor, point)
    local root = CreateFrame("Frame", nil, parent)
    root:SetScale(0.5)
    root:SetSize(1, 1)
    root:SetPoint("TOPRIGHT", anchor, point, 0, 0)
    return setmetatable({ root = root, bars = {} }, Ruler)
end

function Ruler:Bar(index)
    for created = #self.bars + 1, index do
        local bar = StepBar(self.root, true) -- se remplit depuis la droite : la rangée s'étend vers la gauche
        local previous = self.bars[created - 1]
        if previous then
            bar:SetPoint("TOPRIGHT", previous:GetStatusBarTexture(), "TOPLEFT", 0, 0)
        else
            bar:SetPoint("TOPRIGHT", self.root, "TOPRIGHT", 0, 0)
        end
        self.bars[created] = bar
    end
    return self.bars[index]
end

-- La cellule numéro `index` compare `old` à `new` : la règle fait de même, avec ses deux barres.
function Ruler:Arm(index, old, new)
    Compare(self:Bar(2 * index - 1), old, new)
    Compare(self:Bar(2 * index), new, old)
end

-- Les cellules à partir de `index` ne sont pas affichées : leurs barres ne comptent pour rien.
function Ruler:ClearFrom(index)
    for position = 2 * index - 1, #self.bars do
        self.bars[position]:SetMinMaxValues(0, 1)
        self.bars[position]:SetValue(0)
    end
end

-- Région dont le bord gauche est le départ de la rangée centrée.
function Ruler:End()
    local last = self.bars[#self.bars]
    return last and last:GetStatusBarTexture() or self.root
end

function Ruler:Count()
    return #self.bars
end
