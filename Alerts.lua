-- Alerts.lua : le panneau d'alertes commun aux modules, en haut de l'écran tant qu'on ne l'a pas déplacé.
--
-- Chaque module y affiche un groupe de « cartes » sous son nom de source ; les groupes s'empilent
-- sans se chevaucher, chacun avec sa durée, et le panneau se retasse quand l'un disparaît.
-- Une carte est une face du style (voir Style.lua), en deux gabarits : "big" et "small".
--
-- C'est aussi un module, pour sa position sauvegardée et ses commandes : coupé (/ljw alerts off),
-- le panneau n'affiche plus rien ; les sons des autres modules ne dépendent pas de lui.
local _, ns = ...

local Style = ns.Style

-- `y` n'a pas de valeur de départ : voir Where.
local Alerts = ns:NewModule("Alerts", { x = 0 })
ns.Alerts = Alerts

local SOUND_DIR = "Interface\\AddOns\\WeakAuras_SharedMedia\\Sounds\\"
local TOP_MARGIN = 150 -- place d'origine du panneau, sous le bord haut de l'écran
local CARD_GAP = 16
local FADE = 1
local MAX_CARDS = 8  -- par groupe
local MODELS = {
    big = { top = 13, main = 26, label = 11, rule = 220 },
    small = { top = 11, main = 17, label = 11, rule = 150 },
}

local board
local pools = { big = {}, small = {} } -- cartes libres, par gabarit
local groups, order = {}, {}           -- groupe affiché par source ; sources dans l'ordre d'apparition
local mover, sample                    -- poignée de déplacement et sa carte d'exemple

-- Position : du centre de l'écran au haut du panneau. Tant qu'il n'a pas été déplacé, c'est sa place
-- d'origine, calculée sur la hauteur de l'écran du moment.
local function Where()
    local db = Alerts.db
    return db.x, db.y or math.floor(UIParent:GetHeight() / 2 - TOP_MARGIN + 0.5)
end

local function PlaceBoard()
    if not board then return end
    board:ClearAllPoints()
    board:SetPoint("TOP", UIParent, "CENTER", Where())
end

local function Acquire(size)
    local card = table.remove(pools[size])
    if card then return card end
    if not board then
        board = CreateFrame("Frame", nil, UIParent)
        board:SetSize(1, 1)
        board:SetFrameStrata("HIGH")
        PlaceBoard()
    end
    local sizes = MODELS[size]
    card = CreateFrame("Frame", nil, board)
    card:SetSize(sizes.rule, Style.FaceHeight(sizes))
    card.size = size
    card.face = Style.Face(card, card, sizes)
    -- Fondu décoratif : c'est le minuteur de Show qui retire la carte.
    card.fade = card:CreateAnimationGroup()
    card.fadeAlpha = card.fade:CreateAnimation("Alpha")
    card.fadeAlpha:SetFromAlpha(1)
    card.fadeAlpha:SetToAlpha(0)
    card.fadeAlpha:SetDuration(FADE)
    card.fade:SetToFinalAlpha(true)
    return card
end

local function Release(card)
    card.fade:Stop()
    card:SetAlpha(1)
    card:Hide()
    table.insert(pools[card.size], card)
end

local function Layout()
    local offset = 0
    for _, source in ipairs(order) do
        for _, card in ipairs(groups[source].cards) do
            card:ClearAllPoints()
            card:SetPoint("TOP", board, "TOP", 0, -offset)
            offset = offset + card:GetHeight() + CARD_GAP
        end
    end
    -- L'exemple de la poignée tient la place de la première carte : il s'efface devant une vraie.
    if sample then sample:SetShown(#order == 0) end
end

function Alerts.Hide(source)
    local group = groups[source]
    if not group then return end
    for _, card in ipairs(group.cards) do Release(card) end
    groups[source] = nil
    for index, each in ipairs(order) do
        if each == source then
            table.remove(order, index)
            break
        end
    end
    Layout()
end

-- Affiche les cartes de `source` pendant `hold` secondes, à la place de celles qu'elle montrait déjà.
-- Sans `hold`, elles restent jusqu'à Alerts.Hide(source).
-- Une carte : { size = "big" | "small", color = { r, g, b }, top, main, label }.
function Alerts.Show(source, cards, hold)
    Alerts.Hide(source)
    if #cards == 0 or not Alerts.db.enabled then return end
    local group = { cards = {} }
    for index = 1, math.min(#cards, MAX_CARDS) do
        local entry = cards[index]
        local card = Acquire(entry.size or "big")
        Style.Paint(card.face, entry.color or Style.GOOD)
        card.face.top:SetText(entry.top or "")
        card.face.main:SetText(entry.main or "")
        card.face.label:SetText(Style.Spaced(entry.label or ""))
        card.fade:Stop()
        card:SetAlpha(1)
        card:Show()
        if hold then
            card.fadeAlpha:SetStartDelay(hold)
            card.fade:Play()
        end
        group.cards[index] = card
    end
    groups[source] = group
    order[#order + 1] = source
    Layout()
    if not hold then return end
    C_Timer.After(hold + FADE, function()
        if groups[source] == group then Alerts.Hide(source) end
    end)
end

-- Déplacement -------------------------------------------------------------------------
-- Le panneau n'a pas de taille : on glisse une poignée, et il la rejoint.

local function MoveTo(x, y)
    Alerts.db.x, Alerts.db.y = x, y
    mover:Place(x, y)
    PlaceBoard()
end

mover = ns.NewMover("alertes", MoveTo, function(frame)
    local sizes = MODELS.big
    sample = CreateFrame("Frame", nil, frame)
    sample:SetSize(sizes.rule, Style.FaceHeight(sizes))
    sample:SetPoint("TOP", frame, "TOP", 0, 0)
    local face = Style.Face(sample, sample, sizes)
    Style.Paint(face, Style.GOOD)
    face.top:SetText("exemple")
    face.main:SetText("Alerte")
    face.label:SetText(Style.Spaced("ici"))
end)

local function SetUnlocked(unlocked)
    if not unlocked then return mover:Close() end
    local x, y = Where()
    mover:Open(MODELS.big.rule + 40, 2 * (Style.FaceHeight(MODELS.big) + CARD_GAP), x, y)
    sample:SetShown(#order == 0)
end

Alerts.commands = {
    unlock = function() SetUnlocked(true) end,
    lock = function() SetUnlocked(false) end,
}

ns.AddFrame({
    key = "alertes", alias = "alerts", anchor = "haut du panneau", module = Alerts,
    get = Where,
    set = MoveTo,
})

-- Coupé : tout ce qui est affiché s'en va, et Show ne montre plus rien.
function Alerts:OnDisable()
    while order[1] do Alerts.Hide(order[1]) end
    mover:Close()
end

-- Sons --------------------------------------------------------------------------------

Alerts.SOUND_DIR = SOUND_DIR

-- Sons du jeu lui-même, par un petit nom : { clé de SOUNDKIT, numéro si le client n'a pas la clé }.
local GAME_SOUNDS = {
    enclume = { "ITEM_REPAIR", 7994 }, -- le coup de marteau du bouton « Réparer » des marchands
}

-- Numéro du son du jeu que désigne `name` : un petit nom ci-dessus, un numéro, ou une clé de SOUNDKIT.
local function GameSound(name)
    local known = GAME_SOUNDS[name]
    if known then return SOUNDKIT and SOUNDKIT[known[1]] or known[2] end
    return tonumber(name) or (SOUNDKIT and SOUNDKIT[name:upper()]) or nil
end

-- Joue un son : d'abord un fichier du pack WeakAuras_SharedMedia (nom sans extension), sinon un son
-- du jeu (voir GameSound). Rend le chemin du fichier ou le numéro du son du jeu, sinon faux.
function Alerts.PlaySound(name)
    for _, extension in ipairs({ ".ogg", ".mp3" }) do
        local file = SOUND_DIR .. name .. extension
        local ok, played = pcall(PlaySoundFile, file, "Master")
        if ok and played then return file end
    end
    local kit = GameSound(name)
    if kit then
        local ok, played = pcall(PlaySound, kit, "Master")
        if ok and played then return kit end
    end
    return false
end
