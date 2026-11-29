-- SleepingBag.lua : la chaîne de quêtes cachée du Sac de couchage douillet, étape par étape.
--
-- Repris de NaowhForever_Discovery (SleepingBag.lua, BagPins, BagTracker) le 2026-11-29, à la demande de
-- LJ, qui supprime cet addon. Sept objets à cliquer dans l'ordre, à partir du niveau 14 ; les deux
-- premiers sont inversés entre l'Alliance et la Horde. Rien n'est enregistré : une étape est faite quand
-- sa quête cachée est terminée (C_QuestLog.IsQuestFlaggedCompleted), la première dès que la quête qu'elle
-- démarre est terminée ou dans le journal. L'étape en cours est la première qui n'est pas faite.
-- Deux affichages : le suivi des sept étapes à l'écran et les épingles numérotées sur la carte.
local _, ns = ...

local Style, Places = ns.Style, ns.Places

local M = ns:NewModule("SleepingBag", {
    x = 420, y = -120, -- du centre de l'écran au milieu du bord haut du suivi
    open = false,      -- suivi ouvert : seulement à la demande (/ljw sac), et jusqu'à ce qu'on le ferme
    pins = true,       -- épingles sur la carte
})

local CYAN = Style.GOOD
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_07"
local REFRESH_DELAY = 0.2

-- Règles ------------------------------------------------------------------------------------------

local function Steps()
    return ns.SleepingBag.steps[Places.Side()]
end

local function StepDone(step)
    if step.started then
        return (C_QuestLog.IsQuestFlaggedCompleted(step.started) or C_QuestLog.IsOnQuest(step.started)) and true or false
    end
    return C_QuestLog.IsQuestFlaggedCompleted(step.done) and true or false
end

-- Le rang de l'étape en cours, ou nil quand la chaîne est finie.
local function Current()
    for index, step in ipairs(Steps()) do
        if not StepDone(step) then return index end
    end
    return nil
end

-- Deux étapes portent le même nom dans deux zones : on ajoute alors la zone.
local function Name(step)
    for _, other in ipairs(Steps()) do
        if other ~= step and other.object == step.object and other.map ~= step.map then
            return ("%s (%s)"):format(step.object, Places.ZoneName(step.map))
        end
    end
    return step.object
end

local function Where(step)
    return ("%s, %s"):format(Places.ZoneName(step.map), step.place)
end

local function Go(step)
    Places.Waypoint(Name(step), step.map, step.x, step.y)
end

local function Icon()
    return (C_Item.GetItemIconByID and C_Item.GetItemIconByID(ns.SleepingBag.item)) or BAG_ICON
end

local function StepTip(step, number, now)
    return function(tooltip)
        tooltip:SetText(("Sac de couchage, étape %d"):format(number), 1, 1, 1)
        tooltip:AddLine(Name(step), 1, 0.82, 0.29)
        tooltip:AddLine(("%s (%.1f %.1f)"):format(Where(step), step.x, step.y), CYAN[1], CYAN[2], CYAN[3], true)
        tooltip:AddLine(step.tip, 0.85, 0.85, 0.85, true)
        if not now then tooltip:AddLine("Une étape ultérieure.", 0.6, 0.6, 0.6) end
        tooltip:AddLine("Clic : point de passage.", 0.6, 0.6, 0.6)
    end
end

-- Suivi à l'écran -------------------------------------------------------------------------------------

function M:RenderTracker(at)
    local steps = Steps()
    local rows = {}
    for index, step in ipairs(steps) do
        local row = { text = Name(step), click = function() Go(step) end, tip = StepTip(step, index, index == at) }
        if index < at then
            row.mark, row.dim = "ok", true
        elseif index == at then
            row.mark, row.sub = tostring(index), Where(step) .. " · " .. step.tip
        else
            row.mark, row.sub = tostring(index), Where(step)
        end
        rows[#rows + 1] = row
    end
    self.tracker:Show("sac de couchage", ("%d / %d"):format(at - 1, #steps), #steps, at - 1, "une étape par segment", rows)
end

-- Le suivi ne s'ouvre jamais de lui-même (demande de LJ, 2026-11-29 : il s'ouvrait à chaque /reload) :
-- on l'ouvre par /ljw sac ou par les réglages, et il reste ouvert jusqu'à ce qu'on le ferme, d'une
-- session à l'autre. La chaîne terminée, il n'a plus rien à montrer.
function M:RefreshTracker()
    if not self.tracker or self.unlocked then return end
    local at = Current()
    if self.db.open and at then
        self:RenderTracker(at)
    else
        self.tracker:Hide()
    end
end

-- Épingles ------------------------------------------------------------------------------------------

local function CollectPins(mapID)
    local list = {}
    if not (M.db and M.db.enabled and M.db.pins) then return list end
    local steps, at = Steps(), Current()
    if not at then return list end
    for index = at, #steps do
        local step, before = steps[index], steps[index - 1]
        -- Deux étapes au même endroit (la sacoche sous la sacoche) ne font qu'une épingle.
        local same = index > at and before and before.map == step.map and before.x == step.x and before.y == step.y
        if step.map == mapID and not same then
            list[#list + 1] = { x = step.x, y = step.y, icon = Icon(), number = index, dim = index ~= at,
                tip = StepTip(step, index, index == at), click = function() Go(step) end }
        end
    end
    return list
end

-- Rafraîchissement ------------------------------------------------------------------------------------

function M:Refresh()
    if not self.db.enabled then return end
    local ok, problem = pcall(function()
        self:RefreshTracker()
        Places.RefreshPins()
    end)
    if not ok then self.lastError = tostring(problem) end
end

function M:OnEvent()
    if self.soon then return end
    self.soon = true
    C_Timer.After(REFRESH_DELAY, function()
        self.soon = false
        self:Refresh()
    end)
end

-- Position ----------------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.tracker then self.tracker:Place(x, y) end
end

M.mover = ns.NewMover("sac de couchage", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(290, 150, self.db.x, self.db.y)
        self.tracker:Show("sac de couchage", "2 / 7", 7, 2, "une étape par segment", {
            { mark = "ok", text = "Une étape faite", dim = true },
            { mark = "3", text = "L'étape en cours", sub = "sa zone, son lieu · l'indication pour l'atteindre" },
            { mark = "4", text = "Une étape à venir", sub = "sa zone, son lieu" } })
    else
        self.mover:Close()
        self:RefreshTracker()
    end
end

ns.AddFrame({
    key = "sac", alias = "bag", anchor = "haut du suivi", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw sac          : ouvre ou ferme le suivi des étapes (/ljw sac suivi fait de même).
-- /ljw sac epingles : montre ou cache les épingles sur la carte.
-- /ljw sac etat     : où en est la chaîne, dans le chat.
function M:Command(arg)
    if arg == "" or arg == "suivi" then
        if not self.db.open and not Current() then
            return ns.Print("sac de couchage : chaîne terminée, il n'y a plus rien à suivre.")
        end
        self.db.open = not self.db.open
        ns.Print("sac de couchage : suivi " .. (self.db.open and "ouvert." or "fermé."))
        return self:Refresh()
    elseif arg == "epingles" then
        self.db.pins = not self.db.pins
        ns.Print("sac de couchage : les épingles sur la carte, " .. (self.db.pins and "oui." or "non."))
        return self:Refresh()
    elseif arg ~= "etat" then
        return ns.Print("sac de couchage : /ljw sac [epingles | etat]")
    end
    local steps, at = Steps(), Current()
    if not at then
        ns.Print("sac de couchage : chaîne terminée, les sept étapes sont faites.")
    else
        local step = steps[at]
        ns.Print(("sac de couchage : étape %d sur %d, %s"):format(at, #steps, Name(step)))
        print(("  %s (%.1f %.1f)"):format(Where(step), step.x, step.y))
        print("  " .. step.tip)
        if UnitLevel("player") < ns.SleepingBag.level then
            print(("  la chaîne demande le niveau %d."):format(ns.SleepingBag.level))
        end
    end
    print(("  suivi %s, épingles %s"):format(self.db.open and "ouvert" or "fermé", self.db.pins and "oui" or "non"))
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    sac = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
    "QUEST_REMOVED", "PLAYER_LEVEL_UP" }

function M:OnEnable()
    if not self.tracker then
        self.tracker = Places.NewTracker(function()
            M.db.open = false -- fermé par sa croix : jusqu'à ce qu'on le rouvre
        end, function(x, y) M:MoveTo(x, y) end)
        self.tracker:Place(self.db.x, self.db.y)
        Places.AddPins(CollectPins)
    end
    for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
    self:OnEvent()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.unlocked = false
    self.mover:Close()
    if self.tracker then self.tracker:Hide() end
    Places.RefreshPins()
end
