-- Absorb.lua : l'absorption totale du joueur, en une pile de segments dorés avec le montant dessous.
--
--      ▬▬▬
--       ▬▬▬         un segment = `segment` points d'absorption (réglage, 50 par défaut) ;
--        ▬▬▬        ils s'éteignent par le haut à mesure que le bouclier est entamé
--       ▬▬▬
--      ▬▬▬
--       650         le total, tous boucliers confondus
--
-- Repris de l'idée de PriestShieldVisual, mais pour toutes les absorptions, sans durée ni Âme
-- affaiblie, et sans ses images. Le jeu ne donne que le total (UnitGetTotalAbsorbs), jamais la part de
-- chaque bouclier : d'où une seule couleur (choix de LJ, 2026-11-28).
--
-- En combat ce total est masqué : le code ne peut ni le comparer ni le diviser, seulement le confier
-- à des barres et à un texte que le jeu dessine lui-même.
--   * La pile : une barre invisible, verticale, de bornes 0 et 20 × segment. Un cadre rogneur calé
--     sur son remplissage contient les segments : on en voit d'autant plus que le total est haut.
--   * Le montant : dans un second rogneur, calé sur une barre de bornes 0 et 1. Il disparaît donc à
--     zéro sans que le code teste quoi que ce soit.
local ADDON, ns = ...

local Style = ns.Style

local M = ns:NewModule("Absorb", {
    segment = 50,    -- points d'absorption par segment
    x = 110, y = 95, -- du centre de l'écran au milieu du bord haut de la pile
})

-- Géométrie reprise de PriestShieldVisual (mêmes mesures, image refaite) : des segments arrondis de
-- 28 × 11,25 dont le corps occupe les trois quarts de la hauteur, espacés de 9, sur un arc en sinus.
-- L'image a des bords adoucis et n'est pas calée sur la grille de pixels : c'est ce qui rend l'arc
-- lisse. Des rectangles unis calés au pixel, essayés d'abord, donnaient un escalier (retour de LJ).
local SEGMENTS = 20
local SEGMENT_TEXTURE = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\AbsorbSegment.tga" -- 128 × 32, blanche
local SEGMENT_WIDTH, SEGMENT_HEIGHT = 28, 11.25
local PITCH = 10                    -- d'un segment au suivant, vers le haut (9 chez PriestShieldVisual ; LJ les veut plus espacés)
local BULGE = 16                    -- ventre de la pile, vers la droite, à mi-hauteur
local WIDTH = SEGMENT_WIDTH + BULGE + 16
local PILE_HEIGHT = SEGMENTS * PITCH -- une tranche de PITCH par segment : la barre et la pile vont du même pas
local TEXT_GAP, TEXT_HEIGHT, TEXT_SIZE = 6, 22, 18
local HEIGHT = PILE_HEIGHT + TEXT_GAP + TEXT_HEIGHT
local GOLD = { 1, 0.91, 0.43 }      -- la couleur du bouclier dans PriestShieldVisual
local SAMPLE_SEGMENTS = 13.4        -- pile d'exemple, en segments
local TEST_HOLD = 5
local EASE = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Barre que l'on ne voit pas : seul compte son remplissage, sur lequel se cale un rogneur.
local function HiddenBar(parent, width, height, vertical)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(width, height)
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetStatusBarColor(1, 1, 1, 0)
    if vertical then bar:SetOrientation("VERTICAL") end
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return bar
end

-- Le total d'absorption : un nombre, lisible ou masqué. Zéro si le client ne répond pas.
local function Total()
    if not UnitGetTotalAbsorbs then return 0 end
    local ok, amount = pcall(UnitGetTotalAbsorbs, "player")
    if not ok then return 0 end
    if not Secret(amount) and type(amount) ~= "number" then return 0 end
    return amount
end

-- Cadre -------------------------------------------------------------------------------

function M:Build()
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetSize(WIDTH, HEIGHT)
    root:SetFrameStrata("MEDIUM")

    -- La pile. Le rogneur dépasse d'un pixel sous la barre pour ne jamais avoir une hauteur nulle ;
    -- aucun segment ne se trouve dans ce pixel.
    local pile = HiddenBar(root, WIDTH, PILE_HEIGHT, true)
    pile:SetPoint("TOP", root, "TOP", 0, 0)
    local stack = CreateFrame("Frame", nil, root)
    stack:SetClipsChildren(true)
    stack:SetPoint("BOTTOMLEFT", pile, "BOTTOMLEFT", 0, -1)
    stack:SetPoint("TOPRIGHT", pile:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
    for index = 1, SEGMENTS do
        local along = (index - 1) / (SEGMENTS - 1) -- 0 en bas, 1 en haut
        local segment = stack:CreateTexture(nil, "ARTWORK")
        segment:SetTexture(SEGMENT_TEXTURE, "CLAMP", "CLAMP", "LINEAR")
        segment:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
        -- Positions fractionnaires gardées telles quelles : les arrondir au pixel casse l'arc.
        if segment.SetSnapToPixelGrid then
            segment:SetSnapToPixelGrid(false)
            segment:SetTexelSnappingBias(0)
        end
        segment:SetSize(SEGMENT_WIDTH, SEGMENT_HEIGHT)
        segment:SetPoint("CENTER", pile, "BOTTOM", (math.sin(math.pi * along) - 0.5) * BULGE, (index - 0.5) * PITCH)
    end

    -- Le montant, sous la pile.
    local gate = HiddenBar(root, WIDTH + 40, TEXT_HEIGHT, false)
    gate:SetPoint("TOP", pile, "BOTTOM", 0, -TEXT_GAP)
    local label = CreateFrame("Frame", nil, root)
    label:SetClipsChildren(true)
    label:SetPoint("TOPLEFT", gate, "TOPLEFT", -1, 0)
    label:SetPoint("BOTTOMRIGHT", gate:GetStatusBarTexture(), "BOTTOMRIGHT", 0, 0)
    local text = Style.Text(label, Style.BOLD, TEXT_SIZE)
    text:SetPoint("CENTER", gate, "CENTER", 0, 0)
    text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    self.root, self.pile, self.gate, self.text = root, pile, gate, text
    self:Place()
    self:ApplyScale()
end

function M:Place()
    self.root:ClearAllPoints()
    self.root:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

function M:ApplyScale()
    self.pile:SetMinMaxValues(0, SEGMENTS * self.db.segment)
end

-- Affichage -----------------------------------------------------------------------------

-- `amount` : lisible ou masqué. La pile varie en douceur si le client le permet.
function M:Show(amount)
    if not (EASE and pcall(self.pile.SetValue, self.pile, amount, EASE)) then self.pile:SetValue(amount) end
    self.gate:SetValue(amount)
    self.text:SetFormattedText("%d", amount)
end

-- Tant qu'un exemple est affiché (essai ou poignée), le vrai total attend.
function M:Update()
    if self.sample then return end
    self:Show(Total())
end

function M:SetSample(on)
    self.sample = on
    if on then
        self:Show(math.floor(SAMPLE_SEGMENTS * self.db.segment))
    else
        self:Update()
    end
end

function M:OnEvent()
    self:Update()
end

-- Position --------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    self:Place()
end

M.mover = ns.NewMover("absorption", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(WIDTH + 40, HEIGHT, self.db.x, self.db.y)
    else
        self.mover:Close()
    end
    self:SetSample(unlocked)
end

ns.AddFrame({
    key = "absorb", anchor = "haut de la pile", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw absorb                  : état
-- /ljw absorb segment <points> : valeur d'un segment
-- /ljw absorb test             : pile d'exemple pendant quelques secondes
function M:Command(arg)
    local word, rest = (arg or ""):match("^(%S*)%s*(.-)$")
    if word == "test" then
        self:SetSample(true)
        C_Timer.After(TEST_HOLD, function()
            if self.db.enabled and not self.unlocked then self:SetSample(false) end
        end)
    elseif word == "segment" then
        local points = tonumber(rest)
        if points and points >= 1 then
            self.db.segment = math.floor(points)
            self:ApplyScale()
            self:Update()
        end
        ns.Print(("absorb : un segment vaut %d points, la pile pleine %d."):format(self.db.segment,
            SEGMENTS * self.db.segment))
    elseif word == "" then
        local amount = Total()
        ns.Print(("absorb : %s ; un segment vaut %d points ; position x %d, y %d."):format(
            Secret(amount) and "total masqué par le jeu en ce moment, affiché quand même"
            or ("total %d"):format(amount), self.db.segment, self.db.x, self.db.y))
    else
        ns.Print("absorb : /ljw absorb [test | segment <points>]")
    end
end

M.commands = {
    absorb = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    if not self.root then self:Build() end
    self.root:Show()
    self:RegisterUnitEvent("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("PLAYER_REGEN_ENABLED") -- au cas où un changement aurait été manqué en combat
    self:Update()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.mover:Close()
    self.unlocked, self.sample = false, false
    self.root:Hide()
end
