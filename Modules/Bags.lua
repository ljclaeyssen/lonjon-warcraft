-- Bags.lua : la barre des sacs réduite au sac principal, dans un cadre à notre style.
--
-- Demande de LJ (2026-11-29) : garder l'illustration du sac principal, masquer les autres sacs et le
-- trousseau, et encadrer l'illustration dans un cadre de notre style.
--
-- Écrit sans relevé de la barre : seuls deux noms sont supposés, BagsBar (la barre) et
-- MainMenuBarBackpackButton (le sac principal), les mêmes depuis toujours dans le jeu. Tout bouton de la
-- barre qui n'est pas le sac principal est masqué, quel que soit son nom ; quelques noms connus sont
-- ajoutés au cas où ils ne seraient pas rangés dans la barre. /ljw sacs dit ce qui a été trouvé.
--
-- Masquer : le bouton est rendu transparent tout de suite (permis en combat), puis caché pour de bon,
-- ce qui lui retire ses clics et son infobulle, dès que le combat le permet. Le jeu le remontre de
-- lui-même quand il refait sa barre : un battement le recache.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Bags", {
    hideOthers = true, -- masque les autres sacs et le trousseau
})

local PANEL, CYAN, NEUTRAL = Style.PANEL, Style.GOOD, Style.NEUTRAL
local PANEL_ALPHA, LINE_ALPHA = 0.82, 0.3
local PAD = 3 -- marge du cadre autour de l'illustration
local BEAT = 0.5
local BUTTON_TYPES = { Button = true, CheckButton = true, ItemButton = true }
local KNOWN_NAMES = { "CharacterBag0Slot", "CharacterBag1Slot", "CharacterBag2Slot", "CharacterBag3Slot",
    "CharacterReagentBag0Slot", "KeyRingButton", "BagBarExpandToggle" }
local SIDES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }

local others, known = {}, {} -- boutons à masquer, dans l'ordre où ils ont été trouvés ; [bouton] = true
local problem                -- dernière erreur, pour /ljw sacs

local function Backpack()
    return _G.MainMenuBarBackpackButton
end

-- Cadre autour du sac principal -------------------------------------------------------------------

local function Frame(button)
    local box = button:CreateTexture(nil, "BACKGROUND", nil, -8)
    box:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
    box:SetPoint("TOPLEFT", button, "TOPLEFT", -PAD, PAD)
    box:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", PAD, -PAD)
    for _, side in ipairs(SIDES) do
        local edge = button:CreateTexture(nil, "BACKGROUND", nil, -7)
        edge:SetPoint(side[1], box, side[1])
        edge:SetPoint(side[2], box, side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
        edge:SetColorTexture(CYAN[1], CYAN[2], CYAN[3], LINE_ALPHA)
    end
    -- Le nombre d'emplacements libres, quand le jeu l'affiche sur le sac.
    local count = button.Count
    if count and count.SetFont then
        count:SetFont(Style.BOLD, 11, "OUTLINE")
        count:SetTextColor(NEUTRAL[1], NEUTRAL[2], NEUTRAL[3])
    end
end

-- Autres sacs et trousseau ------------------------------------------------------------------------

local function Add(button)
    if button and not known[button] and button ~= Backpack() then
        known[button] = true
        others[#others + 1] = button
    end
end

local function Scan()
    local bar = _G.BagsBar
    if bar then
        for _, child in ipairs({ bar:GetChildren() }) do
            if BUTTON_TYPES[child:GetObjectType()] then Add(child) end
        end
    end
    for _, name in ipairs(KNOWN_NAMES) do
        local button = _G[name]
        if type(button) == "table" and button.GetObjectType then Add(button) end
    end
end

local function Locked(button)
    return InCombatLockdown() and button:IsProtected()
end

local hiddenByUs = {} -- [bouton] = true : c'est nous qui l'avons caché, pas le jeu

-- Le décor de la barre (le cadre à cases que le jeu dessine derrière les sacs) : sans les sacs il reste
-- un cadre vide (capture de LJ, 2026-11-29). Ce sont les images posées directement sur la barre.
local art, artKnown = {}, {}

local function SetBarArt(alpha)
    local bar = _G.BagsBar
    if not bar then return end
    for _, region in ipairs({ bar:GetRegions() }) do
        if not artKnown[region] and region:GetObjectType() == "Texture" then
            artKnown[region] = true
            art[#art + 1] = region
        end
    end
    for _, region in ipairs(art) do
        if region:GetAlpha() ~= alpha then region:SetAlpha(alpha) end
    end
end

local function HideOthers()
    Scan()
    SetBarArt(0)
    for _, button in ipairs(others) do
        if button:GetAlpha() ~= 0 then button:SetAlpha(0) end
        if button:IsShown() and not Locked(button) then
            hiddenByUs[button] = true
            button:Hide()
        end
    end
end

-- Ne remontre que ce que nous avons caché : un bouton que le jeu cachait de lui-même le reste.
local function ShowOthers()
    SetBarArt(1)
    for _, button in ipairs(others) do
        if button:GetAlpha() ~= 1 then button:SetAlpha(1) end
        if hiddenByUs[button] and not button:IsShown() and not Locked(button) then
            hiddenByUs[button] = nil
            button:Show()
        end
    end
end

function M:Refresh()
    if not self.db.enabled then return end
    local backpack = Backpack()
    if backpack and not self.framed then
        self.framed = true
        local ok, message = pcall(Frame, backpack)
        if not ok then problem = "cadre : " .. tostring(message) end
    end
    if self.db.hideOthers and backpack then -- sans sac principal reconnu, on ne masque rien
        local ok, message = pcall(HideOthers)
        if not ok then problem = "masquage : " .. tostring(message) end
    end
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw sacs      : ce qui a été trouvé et masqué.
-- /ljw sacs tous : remontre ou remasque les autres sacs et le trousseau (pour équiper un sac neuf).
function M:Command(arg)
    if arg == "tous" then
        self.db.hideOthers = not self.db.hideOthers
        if self.db.hideOthers then
            self:Refresh()
            return ns.Print("sacs : autres sacs et trousseau masqués.")
        end
        local ok, message = pcall(ShowOthers)
        if not ok then problem = "affichage : " .. tostring(message) end
        return ns.Print("sacs : autres sacs et trousseau remontrés. /ljw sacs tous pour les remasquer.")
    end
    local names = {}
    for _, button in ipairs(others) do names[#names + 1] = tostring(button:GetName() or "sans nom") end
    ns.Print("barre des sacs (/ljw sacs tous : remontre ou remasque les autres sacs)")
    print("  barre du jeu : " .. (_G.BagsBar and "trouvée" or "PAS trouvée (BagsBar)"))
    print("  sac principal : " .. (Backpack() and (self.framed and "encadré" or "trouvé, pas encore encadré")
        or "PAS trouvé (MainMenuBarBackpackButton)"))
    print(("  autres boutons : %d %s%s"):format(#others, self.db.hideOthers and "masqués" or "laissés visibles",
        #names > 0 and (" (" .. table.concat(names, ", ") .. ")") or ""))
    -- De quoi ajuster sans relevé complet : les images de la barre et celles du sac principal.
    local function Describe(region)
        local ok, text = pcall(function()
            local width, height = region:GetSize()
            return ("%s %s %s %.0fx%.0f alpha %.1f"):format(region:GetObjectType(), tostring(region:GetDrawLayer()),
                tostring(region:GetAtlas() or region:GetTexture() or "-"), width or 0, height or 0, region:GetAlpha())
        end)
        return ok and text or "illisible"
    end
    print(("  décor de la barre : %d images rendues transparentes"):format(#art))
    for _, region in ipairs(art) do print("    " .. Describe(region)) end
    local backpack = Backpack()
    if backpack then
        print("  images du sac principal :")
        for _, region in ipairs({ backpack:GetRegions() }) do
            if region:GetObjectType() == "Texture" then print("    " .. Describe(region)) end
        end
    end
    if problem then print("  dernière erreur : " .. problem) end
end

M.commands = {
    sacs = M.Command,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEvent()
    self:Refresh()
end

function M:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("PLAYER_REGEN_ENABLED") -- ce que le combat a empêché de cacher l'est à sa sortie
    if not self.beat then
        self.beat = ns.Ticker("Bags : battement BEAT", BEAT, function() M:Refresh() end)
    end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.beat then
        self.beat:Cancel()
        self.beat = nil
    end
    pcall(ShowOthers)
    if self.framed then ns.Print("sacs : autres sacs remontrés ; le cadre du sac principal part au prochain /reload.") end
end
