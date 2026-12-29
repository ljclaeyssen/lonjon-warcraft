-- FpsCap.lua : une petite fenêtre, à Zul'Farrak, pour l'option graphique « IPS max. à l'avant-plan ».
--
--     ▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
--      z u l ' f a r r a k         20 ips  ×
--      ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━        allumé : la limite est en service
--      limite d'images à l'avant-plan
--      ▣  IPS max. à l'avant-plan                 la case : un clic sur la ligne la bascule
--         en service · 20 images par seconde
--
-- Demande de LJ (2026-12-26) : « un petit module de toggle pour cette option des graphismes, juste la
-- checkbox, osef du slider. À afficher UNIQUEMENT à Zul'Farrak », puis : « une petite fenêtre qui spawn à
-- l'image de celle des réals de Terremine quand on arrive en capitale ». C'est donc le même suivi que celui
-- des réals (Places.NewTracker) : il vient de lui-même à l'arrivée dans l'instance de Zul'Farrak, se ferme
-- par sa croix jusqu'à la prochaine arrivée, se glisse à la souris. Ailleurs, rien n'est montré ni touché.
--
-- L'option du jeu, ce sont deux réglages du client : useMaxFPS (la case, « 0 » ou « 1 ») et maxFPS (le
-- curseur). On ne bascule que le premier ; le second est seulement lu, pour l'écrire dans la fenêtre.
-- useMaxFPSBk, le même réglage pour l'arrière-plan, est lu et écrit par ForeverFishing sur ce client :
-- ces noms y existent. Un changement fait dans les options du jeu se voit ici dans la demi-seconde.
local _, ns = ...

local Places = ns.Places

local M = ns:NewModule("FpsCap", {
    x = 0, y = 220, -- du centre de l'écran au milieu du bord haut de la fenêtre
})

local ZUL_FARRAK = 209               -- numéro d'instance (8e retour de GetInstanceInfo)
local ZUL_FARRAK_NAME = "Zul'Farrak" -- le même nom en français et en anglais, si le numéro diffère sur Forever
local USE, LIMIT = "useMaxFPS", "maxFPS"
local TITLE, NOTE, OPTION = "zul'farrak", "limite d'images à l'avant-plan", "IPS max. à l'avant-plan"
local EVERY = 0.5

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Lecture et écriture ---------------------------------------------------------------------

local function Read(name)
    local read = C_CVar and C_CVar.GetCVar or GetCVar
    local ok, value = pcall(read, name)
    if not ok or Secret(value) or value == nil then return nil end
    return tostring(value)
end

-- La limite est-elle en service ? Rien si le client ne le dit pas.
local function Capped()
    local value = Read(USE)
    if value == nil then return nil end
    return value == "1"
end

-- Le nombre d'images par seconde du curseur, ou rien.
local function Limit()
    local value = tonumber(Read(LIMIT) or "")
    if not value or value <= 0 then return nil end
    return math.floor(value + 0.5)
end

local function InZulFarrak()
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    if not Secret(id) and id == ZUL_FARRAK then return true end
    return not Secret(name) and name == ZUL_FARRAK_NAME and IsInInstance() and true or false
end

-- Bascule l'option du jeu. Rend son nouvel état, tel que le client le relit.
function M:Toggle()
    local write = C_CVar and C_CVar.SetCVar or SetCVar
    local ok, problem = pcall(write, USE, Capped() and "0" or "1")
    if not ok then self.lastError = tostring(problem) end
    if self.tracker and self.tracker:IsShown() and not self.unlocked then self:Render() end
    return Capped()
end

-- Fenêtre -----------------------------------------------------------------------------------

local function State(on, limit)
    if on == nil then return "le jeu ne donne pas ce réglage" end
    if not on then return "hors service · pas de limite" end
    return limit and ("en service · %d images par seconde"):format(limit) or "en service"
end

-- Remplit et montre la fenêtre ; ne redessine que si l'option a changé depuis le dernier dessin.
function M:Render()
    local on, limit = Capped(), Limit()
    local key = tostring(on) .. "|" .. tostring(limit)
    if key == self.drawn and self.tracker:IsShown() then return end
    self.drawn = key
    self.tracker:Show(TITLE, limit and ("%d ips"):format(limit) or "", 1, on and 1 or 0, NOTE, {
        { mark = on and "ok" or "", text = OPTION, sub = State(on, limit),
            click = function() M:Toggle() end,
            tip = function(tooltip)
                tooltip:SetText(OPTION, 1, 1, 1)
                tooltip:AddLine("Clic : basculer l'option du jeu.", 0.6, 0.6, 0.6)
            end },
    })
end

-- La fenêtre vient d'elle-même à Zul'Farrak, tant qu'on ne l'a pas fermée depuis l'arrivée ; elle n'existe
-- nulle part ailleurs.
function M:Refresh()
    if not (self.db.enabled and self.tracker) or self.unlocked then return end
    local ok, problem = pcall(function()
        local inside = InZulFarrak()
        if not inside then self.dismissed = false end
        self.inside = inside
        if inside and not self.dismissed then self:Render() else self.tracker:Hide() end
    end)
    if not ok then self.lastError = tostring(problem) end
end

function M:OnEvent()
    if self.soon then return end
    self.soon = true
    C_Timer.After(0.3, function()
        self.soon = false
        self:Refresh()
    end)
    -- À l'entrée dans une instance, le jeu ne donne pas toujours son numéro tout de suite : seconde lecture.
    C_Timer.After(2, function() M:Refresh() end)
end

-- Position ----------------------------------------------------------------------------------

function M:MoveTo(x, y)
    self.db.x, self.db.y = x, y
    self.mover:Place(x, y)
    if self.tracker then self.tracker:Place(x, y) end
end

M.mover = ns.NewMover("ips max (Zul'Farrak)", function(x, y) M:MoveTo(x, y) end)

function M:SetUnlocked(unlocked)
    self.unlocked = unlocked
    if unlocked then
        self.mover:Open(290, 100, self.db.x, self.db.y)
        self.tracker:Show(TITLE, "20 ips", 1, 1, NOTE, {
            { mark = "ok", text = OPTION, sub = State(true, 20) } })
    else
        self.mover:Close()
        self.drawn = nil
        self:Refresh()
    end
end

ns.AddFrame({
    key = "ips", anchor = "haut de la fenêtre", module = M,
    get = function() return M.db.x, M.db.y end,
    set = function(x, y) M:MoveTo(x, y) end,
})

-- Commandes -----------------------------------------------------------------------------

-- /ljw ips         : à Zul'Farrak, ouvre ou ferme la fenêtre ; ailleurs, l'état.
-- /ljw ips bascule : bascule l'option du jeu, où que l'on soit.
-- /ljw ips etat    : ce que le module lit de l'option et du lieu.
function M:Command(arg)
    if arg == "bascule" then
        local on = self:Toggle()
        if on == nil then return ns.Print("ips : le jeu ne donne pas ce réglage (" .. USE .. ").") end
        return ns.Print("ips : limite à l'avant-plan " .. (on and "en service." or "hors service."))
    elseif arg == "" and InZulFarrak() then
        self.dismissed = not self.dismissed
        ns.Print("ips : fenêtre " .. (self.dismissed and "fermée." or "ouverte."))
        return self:Refresh()
    elseif arg ~= "" and arg ~= "etat" then
        return ns.Print("ips : /ljw ips [bascule | etat]")
    end
    local on, limit = Capped(), Limit()
    local name, kind, _, _, _, _, _, id = GetInstanceInfo()
    ns.Print(("ips : %s, %s. /ljw ips bascule"):format(OPTION, State(on, limit)))
    print("  fenêtre : " .. (InZulFarrak() and (self.dismissed and "fermée par sa croix, /ljw ips la rouvre" or "à l'écran")
        or "elle ne vient qu'à Zul'Farrak"))
    print(("  lieu lu : %s, type %s, instance n° %s (Zul'Farrak : n° %d)"):format(
        Secret(name) and "masqué" or tostring(name), Secret(kind) and "masqué" or tostring(kind),
        Secret(id) and "masqué" or tostring(id), ZUL_FARRAK))
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

M.commands = {
    ips = M.Command,
    unlock = function(self) self:SetUnlocked(true) end,
    lock = function(self) self:SetUnlocked(false) end,
}

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    if not self.tracker then
        self.tracker = Places.NewTracker(function()
            M.dismissed = true -- fermée par sa croix : jusqu'à la prochaine arrivée à Zul'Farrak, ou /ljw ips
        end, function(x, y) M:MoveTo(x, y) end)
        self.tracker:Place(self.db.x, self.db.y)
    end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    -- L'option a pu changer dans les options du jeu : relue tant que la fenêtre est à l'écran.
    if not self.beat then
        self.beat = ns.Ticker("FpsCap : battement EVERY", EVERY, function()
            if M.tracker and M.tracker:IsShown() and not M.unlocked then M:Refresh() end
        end)
    end
    self:OnEvent()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.beat then
        self.beat:Cancel()
        self.beat = nil
    end
    self.unlocked = false
    self.mover:Close()
    if self.tracker then self.tracker:Hide() end
end
