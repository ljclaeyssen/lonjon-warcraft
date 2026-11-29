-- Tooltip.lua : les infobulles du jeu, à notre style.
--
-- Demande de LJ (2026-11-29) : « un module qui fait ce que fait PrettyTooltip mais dans notre DA ».
-- Choix sur maquette : le niveau « A, rhabillée », plus les numéros d'objet et de sort. PrettyTooltip
-- dessine son propre panneau et recompose le contenu ; ici, comme pour les autres fenêtres du jeu, c'est
-- l'infobulle du jeu que l'on rhabille : elle garde ses lignes, sa place et ce que les autres addons y
-- ajoutent, et rien ne dépend de la lecture d'un texte que le jeu peut masquer.
--
-- Ce qui change :
--   - le cadre du jeu est rendu transparent, remplacé par notre fond sombre et notre filet cyan ;
--   - un trait en haut prend la couleur de la qualité de l'objet, ou de la classe ou de l'hostilité de
--     l'unité survolée ; le nom d'un joueur prend la couleur de sa classe ;
--   - les trois polices des infobulles passent à Oxanium (elles sont communes à toutes les infobulles
--     du jeu, y compris celles que ce module ne rhabille pas) ;
--   - la barre de vie sous l'infobulle d'une unité devient un trait plein ;
--   - une ligne discrète donne le numéro de l'objet ou du sort.
--
-- Le contenu vient du jeu par TooltipDataProcessor (appels après coup, jamais avant), comme le font
-- PrettyTooltip et le minuteur de vol. Chaque étape est tentée à part et notée : /ljw infobulle dit
-- lesquelles ont échoué. Un rhabillage ne se défait pas à chaud : après /ljw tooltip off, un /reload.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Tooltip", {
    ids = true, -- ligne « Objet n° » ou « Sort n° »
})

local PANEL, CYAN = Style.PANEL, Style.GOOD
local DIM = { 0.56, 0.6, 0.63 }
local GREEN, YELLOW, RED = { 0.25, 0.78, 0.38 }, { 0.9, 0.76, 0.2 }, { 0.86, 0.26, 0.24 }
local PANEL_ALPHA, LINE_ALPHA = 0.94, 0.3
local ACCENT, ACCENT_ALPHA = 2, 0.95           -- trait de couleur en haut de l'infobulle
local BAR_HEIGHT = 4                           -- barre de vie d'une unité
local FONTS = {                                -- polices communes à toutes les infobulles du jeu
    { "GameTooltipHeaderText", true, 14 },
    { "GameTooltipText", false, 12 },
    { "GameTooltipTextSmall", false, 11 },
}
-- Les infobulles rhabillées, par leur nom ; celles qui n'existent pas sur ce client sont ignorées.
-- Pas EmbeddedItemTooltip : elle est incrustée dans d'autres fenêtres, sans cadre à elle.
local NAMES = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2",
    "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2", "FriendsTooltip",
    "WorldMapTooltip", "WorldMapCompareTooltip1", "WorldMapCompareTooltip2" }
local SIDES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }

local records = {} -- [infobulle] = { tooltip, slice, accent, numbered }
local count = 0

-- Outils ----------------------------------------------------------------------------------

local journal, journalOrder = {}, {} -- [étape] = true, ou le message d'erreur

local function Step(name, action, ...)
    local ok, problem = pcall(action, ...)
    if journal[name] == nil then journalOrder[#journalOrder + 1] = name end
    journal[name] = ok or tostring(problem)
    return ok
end

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function Active()
    return M.db and M.db.enabled
end

-- Rhabillage, une fois par infobulle ----------------------------------------------------------

local function Clear(record)
    local slice = record.slice
    if not slice then return end
    local alpha = slice:GetAlpha()
    if Secret(alpha) or alpha ~= 0 then slice:SetAlpha(0) end
end

local function SetAccent(record, r, g, b)
    if r then
        record.accent:SetColorTexture(r, g, b, ACCENT_ALPHA)
        record.accent:Show()
    else
        record.accent:Hide()
    end
end

local function Skin(tooltip)
    local record = { tooltip = tooltip, slice = tooltip.NineSlice }
    local box = tooltip:CreateTexture(nil, "BACKGROUND", nil, -8)
    box:SetAllPoints(tooltip)
    box:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
    for _, side in ipairs(SIDES) do
        local edge = tooltip:CreateTexture(nil, "BACKGROUND", nil, -7)
        edge:SetPoint(side[1], box, side[1])
        edge:SetPoint(side[2], box, side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
        edge:SetColorTexture(CYAN[1], CYAN[2], CYAN[3], LINE_ALPHA)
    end
    record.accent = tooltip:CreateTexture(nil, "BACKGROUND", nil, -6)
    record.accent:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    record.accent:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
    record.accent:SetHeight(ACCENT)
    record.accent:Hide()
    Clear(record)
    -- Le jeu reprend son cadre à chaque affichage : on repasse derrière lui.
    tooltip:HookScript("OnShow", function()
        if Active() then Clear(record) end
    end)
    -- Une infobulle vidée repart sans couleur ni numéro : le contenu suivant les redonnera.
    if tooltip:HasScript("OnTooltipCleared") then
        tooltip:HookScript("OnTooltipCleared", function()
            record.numbered = nil
            SetAccent(record)
        end)
    end
    records[tooltip] = record
    count = count + 1
end

-- Une infobulle interdite aux addons (celle des barres de vie flottantes) ne se touche pas.
local function Usable(tooltip)
    if type(tooltip) ~= "table" or not tooltip.CreateTexture or not tooltip.HookScript then return false end
    if tooltip.IsForbidden and tooltip:IsForbidden() then return false end
    return true
end

local function SkinFonts()
    for _, entry in ipairs(FONTS) do
        local font = _G[entry[1]]
        if font and font.SetFont then font:SetFont(entry[2] and Style.BOLD or Style.REGULAR, entry[3], "") end
    end
end

-- La barre de vie que le jeu pose sous l'infobulle d'une unité : un trait plein sur fond sombre. Sa
-- couleur reste celle que le jeu lui donne.
local function SkinBar()
    local bar = GameTooltipStatusBar
    if not bar then return end
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetHeight(BAR_HEIGHT)
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(bar)
    back:SetColorTexture(PANEL[1], PANEL[2], PANEL[3], PANEL_ALPHA)
end

-- Contenu, à chaque infobulle ------------------------------------------------------------------

local function AddNumber(record, label, id)
    if not M.db.ids or record.numbered then return end
    if Secret(id) or type(id) ~= "number" then return end
    record.numbered = true
    record.tooltip:AddLine(("%s n° %d"):format(label, id), DIM[1], DIM[2], DIM[3])
end

local function OnItem(tooltip, data)
    local record = records[tooltip]
    if not (record and Active() and data) then return end
    local id = data.id
    if Secret(id) or type(id) ~= "number" then return end
    local quality = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    local color = type(quality) == "number" and not Secret(quality) and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then SetAccent(record, color.r, color.g, color.b) end
    AddNumber(record, "Objet", id)
end

local function OnSpell(tooltip, data)
    local record = records[tooltip]
    if not (record and Active() and data) then return end
    AddNumber(record, "Sort", data.id)
end

-- Joueur : sa classe. Créature : son hostilité envers nous. Rend aussi si c'est un joueur.
local function UnitColor(unit)
    if UnitIsPlayer(unit) then
        local _, class = UnitClass(unit)
        local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
        if color then return color.r, color.g, color.b, true end
        return nil
    end
    if UnitIsTapDenied and UnitIsTapDenied(unit) then return DIM[1], DIM[2], DIM[3], false end
    local reaction = UnitReaction(unit, "player")
    if type(reaction) ~= "number" or Secret(reaction) then return nil end
    local color = reaction <= 3 and RED or (reaction == 4 and YELLOW or GREEN)
    return color[1], color[2], color[3], false
end

local function OnUnit(tooltip)
    local record = records[tooltip]
    if not (record and Active()) then return end
    local _, unit = tooltip:GetUnit()
    if Secret(unit) or type(unit) ~= "string" then unit = "mouseover" end
    if not UnitExists(unit) then return end
    local r, g, b, player = UnitColor(unit)
    if type(r) ~= "number" or Secret(r) then return end
    SetAccent(record, r, g, b)
    if player then
        local name = tooltip.GetName and tooltip:GetName()
        local first = name and _G[name .. "TextLeft1"]
        if first then first:SetTextColor(r, g, b) end
    end
end

-- Les erreurs d'un appel après coup ne doivent pas remonter dans l'infobulle du jeu.
local function Guard(name, action)
    return function(tooltip, data)
        Step(name, action, tooltip, data)
    end
end

local function Listen()
    if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
        error("TooltipDataProcessor absent : pas de couleur ni de numéro")
    end
    local kinds = Enum.TooltipDataType
    if kinds.Item then TooltipDataProcessor.AddTooltipPostCall(kinds.Item, Guard("contenu : objet", OnItem)) end
    if kinds.Spell then TooltipDataProcessor.AddTooltipPostCall(kinds.Spell, Guard("contenu : sort", OnSpell)) end
    if kinds.UnitAura then TooltipDataProcessor.AddTooltipPostCall(kinds.UnitAura, Guard("contenu : aura", OnSpell)) end
    if kinds.Unit then TooltipDataProcessor.AddTooltipPostCall(kinds.Unit, Guard("contenu : unité", OnUnit)) end
end

-- Mise en place ----------------------------------------------------------------------------

-- Les infobulles pas encore rhabillées ; certaines n'existent qu'une fois leur fenêtre chargée.
function M:Scan()
    if not (self.db.enabled and self.applied) then return end
    for _, name in ipairs(NAMES) do
        local tooltip = _G[name]
        if tooltip and not records[tooltip] and journal["infobulle " .. name] == nil and Usable(tooltip) then
            Step("infobulle " .. name, Skin, tooltip)
        end
    end
end

function M:Apply()
    if self.applied or not self.db.enabled or not GameTooltip then return end
    self.applied = true
    Step("polices", SkinFonts)
    Step("barre de vie", SkinBar)
    Step("écoute du contenu", Listen)
    self:Scan()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("PrettyTooltip")
    if loaded then
        ns.Print("infobulles : PrettyTooltip est chargé et remplace l'infobulle du jeu par la sienne ; "
            .. "la nôtre ne se verra que s'il est désactivé.")
    end
end

-- Commande ----------------------------------------------------------------------------------

-- /ljw infobulle         : ce qui a été rhabillé, et ce qui a échoué.
-- /ljw infobulle numeros : affiche ou non le numéro de l'objet ou du sort.
function M:Command(arg)
    if arg == "numeros" then
        self.db.ids = not self.db.ids
        return ns.Print("infobulles : numéros d'objet et de sort " .. (self.db.ids and "affichés." or "masqués."))
    elseif arg ~= "" then
        return ns.Print("infobulles : /ljw infobulle, ou /ljw infobulle numeros.")
    end
    if not self.applied then return ns.Print("infobulles : pas encore rhabillées.") end
    local failed = 0
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then failed = failed + 1 end
    end
    ns.Print(("rhabillage des infobulles : %d infobulles, %d étapes, %d en échec, numéros %s"):format(
        count, #journalOrder, failed, self.db.ids and "affichés" or "masqués"))
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then print(("  %s : %s"):format(name, journal[name])) end
    end
end

M.commands = {
    infobulle = M.Command,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEvent()
    self:Apply()
    self:Scan()
end

function M:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("ADDON_LOADED")
    if self.applied then ns.Print("infobulles : rhabillage réactivé ; un /reload remet tout d'aplomb.") end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.applied then ns.Print("infobulles : rhabillage coupé, fais /reload pour retrouver les infobulles d'origine.") end
end
