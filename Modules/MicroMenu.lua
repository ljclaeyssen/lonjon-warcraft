-- MicroMenu.lua : la barre des petits boutons du jeu (personnage, métiers, grimoire, quêtes...), à notre style.
--
-- Rendu « C » de la maquette choisie par LJ le 2026-11-29 : les icônes du jeu gardées, sur des tuiles
-- sombres à filet fin ; le bouton dont la fenêtre est ouverte souligné en cyan ; la barre estompée tant
-- que la souris n'est pas dessus.
--
-- Comme pour les cadres d'unité (Modules/UnitFrames.lua), c'est la barre du jeu que l'on rhabille : elle
-- garde ses clics, ses infobulles, ses alertes et sa place réglée dans le mode édition. Les décors du
-- jeu sont rendus transparents, nos aplats et filets posés en textures : rien d'interdit en combat.
--
-- Structure relevée le 2026-11-29 (/ljw releve *micro) : MicroMenu (décors BorderArt et BackgroundArt)
-- porte onze boutons de 32×40 posés tous les 27 pixels ; chacun a son fond de tuile (Background,
-- PushedBackground), ses images d'icône, et FlashBorder pour les alertes.
-- Un rhabillage ne se défait pas à chaud : après /ljw micromenu off, il faut un /reload.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("MicroMenu", {
    fade = 0.35, -- opacité de la barre quand la souris n'est pas dessus ; 1 = jamais estompée
})

local PANEL, CYAN = Style.PANEL, Style.GOOD
local WHITE = { 1, 1, 1 }
local PANEL_ALPHA, LINE_ALPHA = 0.82, 0.3
local TILE_X, TILE_Y = 3, 2                    -- marges de la tuile dans le bouton : un pixel reste entre deux tuiles
local TILE_FILL, TILE_LINE, OPEN_LINE = 0.05, 0.12, 0.9
local UNDERLINE = 2                            -- trait cyan sous le bouton ouvert
local BEAT, FADE_TIME = 0.2, 0.15
local SIDES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }

local tiles = {}  -- une par bouton rhabillé : { button, hide, edges, underline, open }
local known = {}  -- [bouton] = true
local barArt = {} -- décors de la barre, tenus transparents

-- Outils ----------------------------------------------------------------------------------

local journal, journalOrder = {}, {} -- [étape] = true, ou le message d'erreur

local function Step(name, action, ...)
    local ok, problem = pcall(action, ...)
    if journal[name] == nil then journalOrder[#journalOrder + 1] = name end
    journal[name] = ok or tostring(problem)
end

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

-- Rhabillage ----------------------------------------------------------------------------------

local function SkinBar(menu)
    for _, key in ipairs({ "BorderArt", "BackgroundArt" }) do
        local art = menu[key]
        if art then
            art:SetAlpha(0)
            barArt[#barArt + 1] = art
        end
    end
    local box = menu:CreateTexture(nil, "BACKGROUND", nil, -8)
    box:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
    box:SetPoint("TOPLEFT", menu, "TOPLEFT", 0, 1)
    box:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", 0, -1)
    Tint(Outline(menu, box, "BACKGROUND", -7), CYAN, LINE_ALPHA)
end

local function SkinButton(button)
    local hide = {}
    for _, key in ipairs({ "Background", "PushedBackground" }) do
        if button[key] then
            button[key]:SetAlpha(0)
            hide[#hide + 1] = button[key]
        end
    end
    local fill = button:CreateTexture(nil, "BACKGROUND", nil, -6)
    fill:SetPoint("TOPLEFT", button, "TOPLEFT", TILE_X, -TILE_Y)
    fill:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -TILE_X, TILE_Y)
    fill:SetColorTexture(1, 1, 1, TILE_FILL)
    local edges = Outline(button, fill, "BACKGROUND", -5)
    Tint(edges, WHITE, TILE_LINE)
    local underline = button:CreateTexture(nil, "BORDER")
    underline:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT", 0, 0)
    underline:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, 0)
    underline:SetHeight(UNDERLINE)
    underline:SetColorTexture(CYAN[1], CYAN[2], CYAN[3], 1)
    underline:Hide()
    tiles[#tiles + 1] = { button = button, hide = hide, edges = edges, underline = underline, open = false }
end

-- Les boutons posés dans la barre ; le jeu peut en ajouter en cours de partie (un niveau passé).
local function Scan(menu)
    for _, child in ipairs({ menu:GetChildren() }) do
        if not known[child] and child:GetObjectType() == "Button" and child.Background then
            known[child] = true
            Step("bouton " .. tostring(child:GetName() or #tiles + 1), SkinButton, child)
        end
    end
end

local function RefreshTiles()
    for _, art in ipairs(barArt) do
        if art:GetAlpha() ~= 0 then art:SetAlpha(0) end
    end
    local alert = false
    for _, tile in ipairs(tiles) do
        for _, region in ipairs(tile.hide) do
            if region:GetAlpha() ~= 0 then region:SetAlpha(0) end
        end
        local button = tile.button
        -- Le jeu tient enfoncé le bouton dont la fenêtre est ouverte.
        local open = button:GetButtonState() == "PUSHED"
        if tile.open ~= open then
            tile.open = open
            Tint(tile.edges, open and CYAN or WHITE, open and OPEN_LINE or TILE_LINE)
            tile.underline:SetShown(open)
        end
        local flash = button.FlashBorder
        if flash and flash:IsShown() and button:IsShown() then alert = true end
    end
    M.alert = alert -- un bouton clignote : la barre ne s'estompe pas, pour ne pas manquer l'alerte
end

function M:Refresh()
    if not (self.db.enabled and self.applied) then return end
    Step("nouveaux boutons", Scan, self.menu)
    Step("rafraîchissement", RefreshTiles)
end

function M:Apply()
    if self.applied or not self.db.enabled or not MicroMenu then return end
    self.applied = true
    self.menu = MicroMenu
    Step("fond de la barre", SkinBar, MicroMenu)
    self:Refresh()
end

-- Estompage -----------------------------------------------------------------------------------
-- Pleine sous la souris ou pendant une alerte, à l'opacité de repos sinon, avec un court fondu.

local fader = CreateFrame("Frame")

local function Fade(_, elapsed)
    local menu = M.menu
    if not (menu and M.applied) then return end
    local want = (M.alert or menu:IsMouseOver()) and 1 or M.db.fade
    local now = menu:GetAlpha()
    if math.abs(now - want) < 0.005 then return end
    local step = elapsed / FADE_TIME
    menu:SetAlpha(now < want and math.min(want, now + step) or math.max(want, now - step))
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw micro             : ce qui a été rhabillé, et ce qui a échoué.
-- /ljw micro fondu <0-100> : opacité de la barre au repos ; 100 = jamais estompée.
function M:Command(arg)
    local percent = arg:match("^fondu%s+(%d+)$")
    if percent then
        self.db.fade = math.max(0, math.min(100, tonumber(percent))) / 100
        return ns.Print(("micro-menu : opacité au repos %d %%."):format(math.floor(self.db.fade * 100 + 0.5)))
    elseif arg ~= "" then
        return ns.Print("micro-menu : /ljw micro fondu <0-100>, par exemple /ljw micro fondu 35.")
    end
    if not self.applied then return ns.Print("micro-menu : pas encore rhabillé.") end
    local failed = 0
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then failed = failed + 1 end
    end
    ns.Print(("rhabillage du micro-menu : %d boutons, %d étapes, %d en échec, opacité au repos %d %%"):format(
        #tiles, #journalOrder, failed, math.floor(self.db.fade * 100 + 0.5)))
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then print(("  %s : %s"):format(name, journal[name])) end
    end
end

M.commands = {
    micro = M.Command,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEvent()
    self:Apply()
end

function M:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    if not self.beat then
        self.beat = ns.Ticker("MicroMenu : battement BEAT", BEAT, function()
            M:Apply()
            M:Refresh()
        end)
    end
    ns.OnUpdate(fader, "MicroMenu : fondu", Fade)
    if self.applied then ns.Print("micro-menu : rhabillage réactivé ; un /reload remet tout d'aplomb.") end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.beat then
        self.beat:Cancel()
        self.beat = nil
    end
    fader:SetScript("OnUpdate", nil)
    if self.menu then self.menu:SetAlpha(1) end
    if self.applied then ns.Print("micro-menu : rhabillage coupé, fais /reload pour retrouver la barre d'origine.") end
end
