-- Settings.lua : la fenêtre de réglages (/ljw tout seul, ou le bouton de la minicarte).
--
-- Disposition « A » de la maquette choisie par LJ le 2026-11-29 : la liste des modules à gauche, par
-- familles, chacun avec son interrupteur ; à droite, les réglages du module choisi.
--
-- Principe : la fenêtre ne réimplémente rien. Chaque contrôle lance la commande de chat qui existait
-- déjà (ns.Run), avec ses contrôles, ses effets et son message de confirmation. Deux conséquences :
--   * beaucoup de commandes basculent une valeur au lieu de la fixer : une case lit donc la valeur
--     actuelle et ne lance la commande que si elle diffère (Flip) ;
--   * un curseur n'applique sa valeur qu'au relâchement : une ligne dans le chat, pas cinquante.
-- Après chaque action, les contrôles relisent les réglages : ils montrent ce qui a réellement été pris.
--
-- Ce fichier est chargé en dernier : tous les modules existent déjà.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Settings", {
    button = true, -- bouton sur la minicarte
    angle = 215,   -- sa place autour de la minicarte, en degrés
})

local CYAN, NEUTRAL, PANEL, ROSE = Style.GOOD, Style.NEUTRAL, Style.PANEL, Style.BAD
local ACCENT = Style.ACCENT -- dans la fenêtre : l'or avec les cadres peints, sinon le cyan
local GREY, WHITE = { 0.56, 0.6, 0.63 }, { 1, 1, 1 }
local PAD = Style.WINDOW_PAD
local WIDTH, HEIGHT = 690, 756
local TOP = 56                           -- du haut de la fenêtre au contenu, sous le titre
local SIDE = 196                         -- largeur de la liste des modules
local ITEM, GROUP = 18, 22               -- hauteur d'une ligne de la liste, d'un nom de famille (30 lignes : 19 débordait)
local PANE = WIDTH - SIDE - 3 * PAD      -- largeur du volet de droite
local ROW = 28                           -- hauteur d'une ligne de réglage
local LINE = 0.08                        -- filets de séparation
local SLIDER, VALUE = 130, 112           -- largeur d'un curseur, et de sa valeur écrite
local LIST_SHOWN = 5                     -- lignes d'une liste (personnages, buffs ajoutés)
local SIDES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }

-- Accès aux modules --------------------------------------------------------------------------

local function Mod(name)
    return ns.modules[name:lower()]
end

local function Db(name)
    local module = Mod(name)
    return module and module.db or {}
end

local function Run(command, arg)
    return ns.Run(command, arg or "")
end

-- Pour une commande qui bascule : ne la lance que si la valeur voulue n'est pas déjà là.
local function Flip(get, command, arg)
    return function(value)
        if (get() and true or false) ~= value then Run(command, arg) end
    end
end

-- Pièces d'interface -------------------------------------------------------------------------

local function Edge(owner, color, alpha)
    local edges = {}
    for _, side in ipairs(SIDES) do
        local edge = Style.Fill(owner, "BORDER", color[1], color[2], color[3], alpha)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
        edges[#edges + 1] = edge
    end
    return edges
end

local function Tint(edges, color, alpha)
    for _, edge in ipairs(edges) do edge:SetColorTexture(color[1], color[2], color[3], alpha) end
end

local function Text(owner, bold, size, color, justify)
    local text = Style.Label(owner, bold, size, justify)
    text:SetTextColor(color[1], color[2], color[3])
    return text
end

local function TextButton(parent, label, width, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 20)
    Edge(button, ACCENT, 0.45)
    Style.Fill(button, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.14):SetAllPoints()
    local text = Text(button, false, 12, ACCENT, "CENTER")
    text:SetPoint("CENTER", 0, 0)
    text:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

-- Case à cocher : un carré à filet cyan, plein quand elle est cochée.
local function Box(parent, size)
    local box = CreateFrame("Button", nil, parent)
    box:SetSize(size, size)
    Edge(box, ACCENT, 0.8)
    box.mark = Style.Fill(box, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    box.mark:SetPoint("TOPLEFT", 3, -3)
    box.mark:SetPoint("BOTTOMRIGHT", -3, 3)
    return box
end

local function Field(parent, width, numeric)
    local field = CreateFrame("EditBox", nil, parent)
    field:SetSize(width, 20)
    field:SetAutoFocus(false)
    field:SetFont(Style.REGULAR, 12, "")
    field:SetTextColor(NEUTRAL[1], NEUTRAL[2], NEUTRAL[3])
    field:SetTextInsets(5, 5, 0, 0)
    field:SetMaxLetters(40)
    if numeric then field:SetNumeric(true) end
    Style.Fill(field, "BACKGROUND", 1, 1, 1, 0.05):SetAllPoints()
    Edge(field, NEUTRAL, 0.2)
    field:SetScript("OnEscapePressed", field.ClearFocus)
    return field
end

-- Interrupteur d'un module, dans la liste.
local function Switch(parent, get, set)
    local switch = CreateFrame("Button", nil, parent)
    switch:SetSize(24, 12)
    local edges = Edge(switch, ACCENT, 0.9)
    local knob = Style.Fill(switch, "ARTWORK", 1, 1, 1, 1)
    knob:SetSize(9, 6)
    function switch.Refresh()
        local on = get() and true or false
        local color = on and ACCENT or GREY
        Tint(edges, color, on and 0.9 or 0.6)
        knob:SetColorTexture(color[1], color[2], color[3], 1)
        knob:ClearAllPoints()
        knob:SetPoint(on and "RIGHT" or "LEFT", switch, on and "RIGHT" or "LEFT", on and -3 or 3, 0)
    end
    switch:SetScript("OnClick", function() set(not (get() and true or false)) end)
    return switch
end

-- Volet d'un module --------------------------------------------------------------------------
-- Un volet empile des lignes de réglage. Chaque ligne laisse dans `controls` une fonction qui relit
-- le réglage et met le contrôle à jour.

local Pane = {}
Pane.__index = Pane

local function NewPane(host, entry)
    local frame = CreateFrame("Frame", nil, host)
    frame:SetAllPoints(host)
    frame:Hide()
    local pane = setmetatable({ frame = frame, entry = entry, controls = {}, y = 0 }, Pane)
    local title = Text(frame, true, 17, NEUTRAL)
    title:SetPoint("TOPLEFT", 0, 0)
    title:SetText(entry.title)
    pane.text = Text(frame, false, 12, GREY)
    pane.text:SetPoint("TOPLEFT", 0, -24)
    pane.body = CreateFrame("Frame", nil, frame)
    pane.body:SetPoint("TOPLEFT", 0, -48)
    pane.body:SetPoint("BOTTOMRIGHT", 0, 0)
    -- Module coupé : ses réglages sont grisés, et ce cadre posé par-dessus en arrête les clics.
    pane.block = CreateFrame("Frame", nil, frame)
    pane.block:SetAllPoints(pane.body)
    pane.block:SetFrameLevel(pane.body:GetFrameLevel() + 30)
    pane.block:EnableMouse(true)
    pane.block:Hide()
    return pane
end

function Pane:Later()
    C_Timer.After(0.05, function() M:RefreshAll() end)
end

function Pane:Row(height, label)
    height = height or ROW
    local row = CreateFrame("Frame", nil, self.body)
    row:SetPoint("TOPLEFT", self.body, "TOPLEFT", 0, -self.y)
    row:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", 0, -self.y)
    row:SetHeight(height)
    local line = Style.Fill(row, "BACKGROUND", 1, 1, 1, LINE)
    line:SetPoint("TOPLEFT")
    line:SetPoint("TOPRIGHT")
    line:SetHeight(1)
    if label then
        local text = Text(row, false, 13, NEUTRAL)
        text:SetPoint("LEFT", row, "LEFT", 0, 0)
        text:SetText(label)
    end
    self.y = self.y + height
    return row
end

function Pane:Check(label, get, set)
    local row = self:Row(ROW, label)
    local box = Box(row, 14)
    box:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    box:SetScript("OnClick", function()
        set(not (get() and true or false))
        self:Later()
    end)
    self.controls[#self.controls + 1] = function() box.mark:SetShown(get() and true or false) end
end

-- `format(valeur)` : le texte écrit à droite du curseur. La valeur n'est appliquée qu'au relâchement.
function Pane:Slider(label, low, high, step, get, set, format)
    local row = self:Row(ROW, label)
    local value = Text(row, true, 13, ACCENT, "RIGHT")
    value:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    value:SetWidth(VALUE)
    local slider = CreateFrame("Slider", nil, row)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(SLIDER, 14)
    slider:SetPoint("RIGHT", value, "LEFT", -8, 0)
    local track = Style.Fill(slider, "BACKGROUND", 1, 1, 1, 0.16)
    track:SetPoint("LEFT", slider, "LEFT", 0, 0)
    track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
    track:SetHeight(3)
    local thumb = Style.Fill(slider, "OVERLAY", 1, 1, 1, 1)
    thumb:SetSize(4, 12)
    slider:SetThumbTexture(thumb)
    local fill = Style.Fill(slider, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)
    fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)
    fill:SetHeight(3)
    slider:SetMinMaxValues(low, high)
    slider:SetValueStep(step)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    local function Snap(raw)
        return math.max(low, math.min(high, math.floor(raw / step + 0.5) * step))
    end
    slider:SetScript("OnValueChanged", function(_, raw) value:SetText(format(Snap(raw))) end)
    slider:SetScript("OnMouseUp", function()
        local wanted = Snap(slider:GetValue())
        if wanted ~= get() then set(wanted) end
        self:Later()
    end)
    self.controls[#self.controls + 1] = function()
        local now = Snap(tonumber(get()) or low)
        slider:SetValue(now)
        value:SetText(format(now))
    end
end

function Pane:Action(label, caption, run)
    local row = self:Row(ROW, label)
    local button = TextButton(row, caption, 96, function()
        run()
        self:Later()
    end)
    button:SetPoint("RIGHT", row, "RIGHT", -2, 0)
end

-- Texte d'explication, sur une ou deux lignes.
function Pane:Note(text, lines)
    local row = self:Row(8 + 15 * (lines or 1))
    local note = Text(row, false, 12, GREY)
    note:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -6)
    note:SetWidth(PANE)
    note:SetWordWrap(true)
    note:SetJustifyV("TOP")
    note:SetText(text)
end

-- Son : champ libre, flèches pour parcourir la liste connue (chaque pas le joue), bouton d'écoute.
-- `apply(nom)` lance la commande du module, qui retient le nom et joue le son.
function Pane:Sound(label, get, apply)
    local row = self:Row(ROW, label)
    local function Current()
        return get() or ""
    end
    local function Step(delta)
        local list = ns.Sounds or {}
        if #list == 0 then return end
        local index
        for position, name in ipairs(list) do
            if name == Current() then
                index = position
                break
            end
        end
        if index then index = (index - 1 + delta) % #list + 1 else index = delta > 0 and 1 or #list end
        apply(list[index])
        self:Later()
    end
    local play = TextButton(row, "écouter", 60, function()
        if Current() ~= "" and ns.Alerts then ns.Alerts.PlaySound(Current()) end
    end)
    play:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    local forward = TextButton(row, ">", 20, function() Step(1) end)
    forward:SetPoint("RIGHT", play, "LEFT", -4, 0)
    local field = Field(row, 118)
    field:SetPoint("RIGHT", forward, "LEFT", -4, 0)
    local back = TextButton(row, "<", 20, function() Step(-1) end)
    back:SetPoint("RIGHT", field, "LEFT", -4, 0)
    field:SetScript("OnEnterPressed", function()
        apply(strtrim(field:GetText()):lower())
        field:ClearFocus()
        self:Later()
    end)
    self.controls[#self.controls + 1] = function()
        if not field:HasFocus() then field:SetText(Current()) end
    end
end

-- Champ et bouton : `run(texte)` reçoit ce qui a été tapé, en minuscules.
function Pane:Input(label, caption, run, numeric)
    local row = self:Row(ROW, label)
    local field
    local function Send()
        local text = strtrim(field:GetText()):lower()
        if text == "" then return end
        run(text)
        field:SetText("")
        field:ClearFocus()
        self:Later()
    end
    local button = TextButton(row, caption, 70, Send)
    button:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    field = Field(row, 80, numeric)
    field:SetPoint("RIGHT", button, "LEFT", -4, 0)
    field:SetScript("OnEnterPressed", Send)
end

-- Grille de cases à cocher : `items` = { { label, get, set }, ... }.
function Pane:Checks(title, items, columns)
    local lines = math.ceil(#items / columns)
    local row = self:Row(28 + lines * 20, nil)
    local head = Text(row, false, 13, NEUTRAL)
    head:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -7)
    head:SetText(title)
    local width = PANE / columns
    for index, item in ipairs(items) do
        local column, line = (index - 1) % columns, math.floor((index - 1) / columns)
        local box = Box(row, 12)
        box:SetPoint("TOPLEFT", row, "TOPLEFT", column * width, -(28 + line * 20))
        local text = Text(row, false, 12, NEUTRAL)
        text:SetPoint("LEFT", box, "RIGHT", 6, 0)
        text:SetText(item.label)
        box:SetScript("OnClick", function()
            item.set(not (item.get() and true or false))
            self:Later()
        end)
        self.controls[#self.controls + 1] = function() box.mark:SetShown(item.get() and true or false) end
    end
end

-- Liste d'éléments à retirer : `items()` rend { { label, remove }, ... }.
function Pane:List(title, items, empty)
    local row = self:Row(28 + LIST_SHOWN * 20, nil)
    local head = Text(row, false, 13, NEUTRAL)
    head:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -7)
    local lines = {}
    for index = 1, LIST_SHOWN do
        local line = { text = Text(row, false, 12, GREY) }
        line.text:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(28 + (index - 1) * 20))
        line.button = TextButton(row, "retirer", 60, function()
            if line.remove then line.remove() end
            self:Later()
        end)
        line.button:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -(26 + (index - 1) * 20))
        line.button:SetHeight(17)
        lines[index] = line
    end
    self.controls[#self.controls + 1] = function()
        local list = items()
        head:SetText(#list > LIST_SHOWN and ("%s (%d, les %d premiers)"):format(title, #list, LIST_SHOWN) or title)
        for index, line in ipairs(lines) do
            local item = list[index]
            line.remove = item and item.remove or nil
            line.text:SetText(item and item.label or (index == 1 and empty or ""))
            line.button:SetShown(item ~= nil)
        end
    end
end

function Pane:Refresh()
    local module = self.entry.module and Mod(self.entry.module)
    local on = not module or module.db.enabled
    self.body:SetAlpha(on and 1 or 0.35)
    self.block:SetShown(not on)
    self.text:SetText(self.entry.text .. (on and "" or "  ·  module coupé"))
    self.text:SetTextColor(unpack(on and GREY or ROSE))
    for _, refresh in ipairs(self.controls) do refresh() end
end

-- Contenu : familles, modules, réglages ------------------------------------------------------------

local STATS = { { "str", "Force" }, { "agi", "Agilité" }, { "sta", "Endurance" }, { "int", "Intelligence" },
    { "spi", "Esprit" }, { "ap", "Puissance d'attaque" }, { "rap", "PA à distance" }, { "dmg", "Dégâts" },
    { "speed", "Vitesse d'attaque" }, { "haste", "Hâte" }, { "crit", "Critique" }, { "heal", "Soins" },
    { "armor", "Armure" }, { "dodge", "Esquive" }, { "parry", "Parade" }, { "block", "Blocage" },
    { "run", "Déplacement" } }
local BUFFS = { { "innervation", "Innervation" }, { "infusion", "Infusion de puissance" },
    { "bl", "Furie sanguinaire" }, { "debiter", "Débiter" } }

local function Percent(value)
    return ("%d %%"):format(value)
end

-- Cases d'une table de bascules : `source()` rend la table, la commande reçoit la clé.
local function Toggles(pairsList, source, command)
    local items = {}
    for _, pair in ipairs(pairsList) do
        local key = pair[1]
        local function get()
            return source()[key]
        end
        items[#items + 1] = { label = pair[2], get = get, set = Flip(get, command, key) }
    end
    return items
end

local GROUPS = {
    { name = "général", entries = {
        { title = "Général", text = "Ce qui vaut pour tout l'addon.", build = function(pane)
            pane:Slider("Contraste des textes", 0, 5, 1, function() return Style.level end,
                function(level) Run("contraste", tostring(level)) end,
                function(level) return ("%d · %s"):format(level, Style.LevelName(level) or "?") end)
            pane:Check("Déplacer les cadres à la souris", function() return ns.unlocked end,
                function(on) Run(on and "unlock" or "lock") end)
            pane:Check("Bouton sur la minicarte", function() return M.db.button end, function(on)
                M.db.button = on
                M:UpdateButton()
            end)
            pane:Action("Recharger l'interface", "recharger", ReloadUI)
            pane:Note("Toutes les commandes restent valables : /ljw aide en donne la liste. La place exacte d'un cadre se "
                .. "règle aussi au clavier, par /ljw pos.", 2)
        end },
    } },
    { name = "affichages", entries = {
        { title = "Stats en combat", module = "StatDelta", text = "Les variations de tes stats, à l'écran.", build = function(pane)
            pane:Check("Ne montrer que les stats qui ont bougé", function() return Db("StatDelta").combatFilter end,
                function(on) Run("combat", on and "filtre" or "tout") end)
            pane:Checks("Stats suivies en combat", Toggles(STATS, function() return Db("StatDelta").combat or {} end, "combat"), 3)
            pane:Action("Aperçu", "tester", function() Run("test") end)
        end },
        { title = "Absorption", module = "Absorb", text = "Une pile de segments pour l'absorption totale.", build = function(pane)
            pane:Slider("Points par segment", 10, 500, 10, function() return Db("Absorb").segment end,
                function(points) Run("absorb", "segment " .. points) end, tostring)
            pane:Check("Trait d'Âme affaiblie le long de la pile", function() return Db("Absorb").soul end,
                function() Run("absorb", "ame") end)
            pane:Action("Aperçu", "tester", function() Run("absorb", "test") end)
        end },
        { title = "Barre de ressource", module = "Resources", text = "Mana, énergie ou rage selon le personnage, à la même place.", build = function(pane)
            pane:Note("Mana : régénération et règle des cinq secondes. Énergie : les points de combo en cinq segments dessous. Rage : la valeur seule.")
            local function hidden() return Db("Resources").hideGameBars end
            pane:Check("Cacher la barre et les points de combo du jeu sous le personnage", hidden, Flip(hidden, "ressource", "jeu"))
            local function painted() return Db("Resources").painted end
            pane:Check("Barre peinte au thème de la classe", painted, Flip(painted, "ressource", "peinte"))
            pane:Action("Jouer la règle des cinq secondes", "tester", function() Run("ressource", "test") end)
        end },
        { title = "Litanie de Lumière", module = "Litany", text = "Prêtre : les soins qui déclenchent le talent, et la mana rendue.", build = function(pane)
            pane:Note("La mana rendue est estimée d'après le coût des sorts : le jeu ne la donne pas.")
            local function reset() return Db("Litany").resetOnLogin end
            pane:Check("Remettre les compteurs à zéro à chaque connexion", reset, Flip(reset, "litanie", "connexion"))
            pane:Action("Cadre du suivi", "ouvrir ou fermer", function() Run("litanie") end)
            pane:Action("Compteurs", "remettre à zéro", function() Run("litanie", "zero") end)
        end },
        { title = "Minuteur de fabrication", module = "CraftTimer", text = "Le temps restant d'une série de fabrications.", build = function(pane)
            local function hidden() return Db("CraftTimer").hideCastBar end
            pane:Check("Cacher la barre d'incantation du jeu pendant une série", hidden, Flip(hidden, "fabrication", "barre"))
            pane:Action("Série d'essai", "tester", function() Run("fabrication", "test") end)
        end },
        { title = "Minuteur de vol", module = "Flight", text = "Le temps restant et les arrêts d'un vol.", build = function(pane)
            local function land() return Db("Flight").landButton end
            local function map() return Db("Flight").mapTime end
            pane:Check("Bouton « atterrir » sous le minuteur", land, Flip(land, "vol", "bouton"))
            pane:Check("Durée du vol sur la carte de vol", map, Flip(map, "vol", "carte"))
            pane:Action("Vol d'essai de trente secondes", "tester", function() Run("vol", "test") end)
        end },
    } },
    { name = "alertes", entries = {
        { title = "Panneau d'alertes", module = "Alerts", text = "Les cartes de réparation, de crafts et de buffs.", build = function(pane)
            pane:Note("Pas de réglage. Sa place se choisit avec « Déplacer les cadres à la souris », dans Général.")
        end },
        { title = "Réparation", module = "Repair", text = "Réparation chez le marchand, et rappel en ville quand l'équipement est usé.", build = function(pane)
            local function auto() return Db("Repair").auto end
            pane:Check("Réparer tout seul chez un marchand qui répare", auto, Flip(auto, "repair", "auto"))
            local function guild() return Db("Repair").guild end
            pane:Check("Sur la banque de guilde d'abord, sur ton or ensuite", guild, Flip(guild, "repair", "guilde"))
            pane:Slider("Seuil de durabilité", 1, 100, 1, function() return Db("Repair").threshold end,
                function(threshold) Run("repair", "seuil " .. threshold) end, Percent)
            pane:Sound("Son (vide : aucun)", function() return Db("Repair").sound end,
                function(name) Run("repair", "son " .. (name == "" and "aucun" or name)) end)
            pane:Action("Aperçu de la carte", "tester", function() Run("repair") end)
        end },
        { title = "Crafts à recharge", module = "Crafts", text = "Étoffe lunaire, tamis à sel, barre d'arcanite.", build = function(pane)
            pane:Sound("Son", function() return Db("Crafts").sound end,
                function(name) if name ~= "" then Run("crafts", "son " .. name) end end)
            pane:Action("Alerte d'essai", "tester", function() Run("crafts", "test") end)
            pane:List("Personnages suivis", function()
                local list = {}
                for name in pairs(Db("Crafts").chars or {}) do
                    list[#list + 1] = { label = name, remove = function() Run("crafts", "oublie " .. name:lower()) end }
                end
                table.sort(list, function(a, b) return a.label < b.label end)
                return list
            end, "aucun pour l'instant")
        end },
        { title = "Buffs reçus", module = "Buffs", text = "Un son et une carte quand un buff arrive.", build = function(pane)
            pane:Checks("Buffs surveillés", Toggles(BUFFS, function() return Db("Buffs").buffs or {} end, "buffs"), 2)
            pane:Sound("Son du pack", function() return Db("Buffs").sound end,
                function(name) if name ~= "" then Run("buffs", "son " .. name) end end)
            pane:Input("Ajouter un buff par son numéro de sort", "ajouter", function(id) Run("buffs", "ajoute " .. id) end, true)
            pane:List("Buffs ajoutés à la main", function()
                local list = {}
                for id, name in pairs(Db("Buffs").custom or {}) do
                    list[#list + 1] = { label = ("%s (%s)"):format(tostring(name), tostring(id)),
                        remove = function() Run("buffs", "retire " .. tostring(id)) end }
                end
                table.sort(list, function(a, b) return a.label < b.label end)
                return list
            end, "aucun")
        end },
        { title = "Réals de Terremine", module = "Reals", text = "Les donjons qu'il reste à faire aujourd'hui pour les réals ternis.", build = function(pane)
            local function city() return Db("Reals").city end
            pane:Check("Le cadre vient de lui-même en zone de repos", city, Flip(city, "reals", "capitale"))
            pane:Action("Cadre des réals", "ouvrir ou fermer", function() Run("reals") end)
            pane:Note("Il ne compte que les réals gagnés depuis que le module est en place.")
        end },
    } },
    { name = "métiers", entries = {
        { title = "Coûts de fabrication", module = "Costs", text = "Le coût complet à côté de chaque recette.", build = function(pane)
            pane:Note("Pas de réglage. Vert : rentable à l'hôtel des ventes ; bleu : rentable chez un marchand ; rouge : ni l'un ni l'autre.", 2)
        end },
        { title = "Caisses détournées", module = "Crates", text = "Le coût de la faveur marchande, caisse par caisse.", build = function(pane)
            pane:Action("Tableau des caisses", "ouvrir", function() Run("caisses") end)
            pane:Note("Les filtres par métier et le tri se règlent dans le tableau.")
        end },
        { title = "Commissions d'artisan", module = "Writs", text = "Ce que coûte chaque commission, de la moins chère à la plus chère.", build = function(pane)
            pane:Action("Tableau des commissions", "ouvrir", function() Run("commissions") end)
            pane:Note("Les commissions déjà faites sur ce personnage sont masquées : une case du tableau les remontre.")
            pane:Note("Un clic sur une ligne pose un point de passage chez le PNJ à qui la livrer.")
        end },
        { title = "Rouleaux d'étoffe", module = "Bolts", text = "Rouleau acheté ou étoffes à tisser, et gain à la revente.", build = function(pane)
            pane:Slider("Commission de l'HV", 0, 20, 1, function() return Db("Bolts").cut end,
                function(cut) Run("rouleaux", "commission " .. cut) end, Percent)
            pane:Action("Tableau des rouleaux", "ouvrir", function() Run("rouleaux") end)
            pane:Note("Cette commission sert aussi au calcul de rentabilité des coûts de fabrication.")
        end },
        { title = "Fenêtre de métier", module = "Skins", reload = true, text = "La fenêtre de métier du jeu, à notre style.", build = function(pane)
            pane:Action("Oublier la position de la fenêtre", "remettre", function() Run("skins", "place") end)
        end },
        { title = "Recettes à apprendre", module = "Recipes", text = "Les recettes qui te manquent, et où les obtenir.", build = function(pane)
            local function panel() return Db("Recipes").panel end
            pane:Check("Panneau accolé à la fenêtre de métier", panel, Flip(panel, "recettes", "panneau"))
            pane:Note("Un clic sur un entraîneur ou un marchand pose un point de passage.")
        end },
    } },
    { name = "interface", entries = {
        { title = "Cadres d'unité", module = "UnitFrames", reload = true, text = "Ton cadre, façon cadre d'origine, et celui du familier.", build = function(pane)
            local function always() return Db("UnitFrames").statusText end
            pane:Check("Valeur et pour cent de vie toujours affichés", always, Flip(always, "cadres", "montants"))
            pane:Note("Ce réglage est celui du jeu (texte d'état) : il vaut pour tous les cadres.")
            local function painted() return Db("UnitFrames").painted end
            pane:Check("Cadre peint au thème de la classe (sinon neutre, mêmes dimensions)", painted, Flip(painted, "cadres", "peints"))
            local function sparkle() return Db("UnitFrames").particles end
            pane:Check("Cadre animé : particules et lumières (cadre peint)", sparkle, Flip(sparkle, "cadres", "particules"))
            pane:Slider("Taille de ton cadre", 60, 130, 5, function() return math.floor((Db("UnitFrames").scale or 1) * 100 + 0.5) end,
                function(percent) Run("cadres", "taille " .. percent) end, function(percent) return percent .. " %" end)
            pane:Note("La cible et le focus gardent le cadre du jeu.")
        end },
        { title = "Micro-menu", module = "MicroMenu", reload = true, text = "La barre des petits boutons.", build = function(pane)
            pane:Slider("Opacité au repos", 0, 100, 5,
                function() return math.floor((Db("MicroMenu").fade or 0) * 100 + 0.5) end,
                function(percent) Run("micro", "fondu " .. percent) end, Percent)
        end },
        { title = "Sacs", module = "Bags", text = "Le sac principal seul, encadré.", build = function(pane)
            local function hidden() return Db("Bags").hideOthers end
            pane:Check("Masquer les autres sacs et le trousseau", hidden, Flip(hidden, "sacs", "tous"))
            pane:Note("Décoche le temps d'équiper un sac neuf.")
        end },
        { title = "Camelote", module = "Junk", text = "Les objets gris vendus d'eux-mêmes chez un marchand.", build = function(pane)
            local function report() return Db("Junk").report end
            pane:Check("Dire dans le chat ce qui a été vendu", report, Flip(report, "camelote", "bilan"))
            pane:Note("Seuls les objets gris qui ont un prix de vente partent, dès qu'un marchand s'ouvre.")
        end },
        { title = "Favoris", module = "Favorites", text = "Des objets marqués, protégés de la vente et du désenchantement.", build = function(pane)
            pane:Note("Alt + clic droit sur un objet le marque ou le libère ; ou /ljw favori, la souris dessus.")
            local function mark() return Db("Favorites").mark end
            pane:Check("Cadre et étoile sur l'icône des favoris dans les sacs", mark, Flip(mark, "favori", "marque"))
            local function lock() return Db("Favorites").lock end
            pane:Check("Verrouiller les favoris chez un marchand et pendant un désenchantement", lock, Flip(lock, "favori", "verrou"))
            local function buyback() return Db("Favorites").buyback end
            pane:Check("Racheter aussitôt un favori vendu quand même", buyback, Flip(buyback, "favori", "rachat"))
            pane:Action("Liste des favoris", "dans le chat", function() Run("favori", "liste") end)
        end },
        { title = "Compteur de dégâts", module = "Meter", reload = true, text = "Le compteur de dégâts du jeu, à notre style.", build = function(pane)
            pane:Note("Pas de réglage.")
        end },
        { title = "Infobulles", module = "Tooltip", reload = true, text = "Les infobulles du jeu, à notre style.", build = function(pane)
            local function ids() return Db("Tooltip").ids end
            pane:Check("Numéro de l'objet ou du sort", ids, Flip(ids, "infobulle", "numeros"))
            pane:Note("Les polices des infobulles sont communes à tout le jeu : elles changent partout.")
        end },
        { title = "Discussion", module = "Chat", reload = true, text = "La fenêtre de discussion du jeu, à notre style.", build = function(pane)
            local function stamps() return Db("Chat").timestamps end
            pane:Check("L'heure devant chaque message", stamps, Flip(stamps, "chat", "heure"))
            pane:Note("Les boutons du côté reviennent quand la souris passe sur la fenêtre de discussion.")
            pane:Note("Oxanium ne couvre que l'alphabet latin : un message en cyrillique ou en coréen s'affiche mal.")
        end },
        { title = "IPS max. à Zul'Farrak", module = "FpsCap", text = "Une petite fenêtre pour la limite d'images, dans Zul'Farrak seulement.", build = function(pane)
            pane:Note("Elle vient d'elle-même à l'arrivée dans le donjon. Un clic sur sa ligne coche ou décoche l'option "
                .. "graphique « IPS max. à l'avant-plan » ; le curseur reste celui du jeu.", 2)
            pane:Action("Option du jeu", "basculer", function() Run("ips", "bascule") end)
        end },
        { title = "Barre d'incantation", module = "Cast", text = "Ta barre d'incantation, habillée selon l'école de magie du sort.", build = function(pane)
            pane:Note("Arcanes, feu, givre, nature, ombre, sacré, et un habillage neutre pour le reste. Deux rails et "
                .. "un embout à chaque bout, rien au-dessus ni au-dessous. Pour la déplacer : /ljw unlock.", 2)
            local function stock() return Db("Cast").hideStock end
            pane:Check("Cacher la barre d'incantation du jeu", stock, Flip(stock, "incantation", "jeu"))
            pane:Action("Incantation d'essai (école suivante)", "lancer", function() Run("incantation", "test") end)
        end },
        { title = "Fenêtre de récolte", module = "Gather", text = "Une fenêtre peinte au métier, le temps de l'incantation, quand tu cueilles, mines ou dépèces.", build = function(pane)
            pane:Note("Elle vient pendant la récolte, avec un habillage par métier, à la place de la barre d'incantation. "
                .. "La barre du jeu est cachée pendant la récolte.", 2)
            pane:Action("Cueillette d'essai", "lancer", function() Run("cueillette", "test") end)
            pane:Action("Minage d'essai", "lancer", function() Run("cueillette", "test minage") end)
            pane:Action("Dépeçage d'essai", "lancer", function() Run("cueillette", "test depecage") end)
        end },
    } },
    { name = "découverte", entries = {
        { title = "Livres de bibliothèque", module = "Books", text = "Où sont les livres, lesquels te manquent, à qui les rendre.", build = function(pane)
            local function tracker() return Db("Books").open end
            local function pins() return Db("Books").pins end
            local function alert() return Db("Books").alert end
            pane:Check("Suivi des livres de la zone ouvert", tracker, Flip(tracker, "livres", "suivi"))
            pane:Check("Épingles sur la carte du monde", pins, Flip(pins, "livres", "epingles"))
            pane:Check("Son et ligne de chat à l'approche d'un livre", alert, Flip(alert, "livres", "alerte"))
            pane:Slider("Portée de l'alerte", 10, 100, 5, function() return Db("Books").range end,
                function(range) Run("livres", "portee " .. range) end, function(range) return range .. " m" end)
            pane:Action("Tous les livres et les récompenses", "ouvrir", function() Run("livres") end)
        end },
        { title = "Sac de couchage", module = "SleepingBag", text = "La chaîne cachée du Sac de couchage douillet, en sept étapes.", build = function(pane)
            local function open() return Db("SleepingBag").open end
            local function pins() return Db("SleepingBag").pins end
            pane:Check("Suivi des sept étapes ouvert", open, Flip(open, "sac", "suivi"))
            pane:Check("Épingles numérotées sur la carte du monde", pins, Flip(pins, "sac", "epingles"))
            pane:Action("Où en est la chaîne (dans le chat)", "afficher", function() Run("sac", "etat") end)
            pane:Note("Le suivi ne s'ouvre qu'à la demande (ici ou par /ljw sac) et reste ouvert jusqu'à ce que tu le fermes.")
        end },
        { title = "Entraînement", module = "Training", text = "Les sorts de ta classe : quoi apprendre, quand, et pour combien.", build = function(pane)
            local function alert() return Db("Training").alert end
            local function panel() return Db("Training").panel end
            pane:Check("Carte d'alerte au passage de niveau", alert, Flip(alert, "sorts", "alerte"))
            pane:Check("Panneau à côté de la fenêtre de l'entraîneur", panel, Flip(panel, "sorts", "panneau"))
            pane:Action("Fenêtre du planificateur", "ouvrir", function() Run("sorts") end)
            pane:Action("Rangs les plus hauts dans mes barres", "appliquer", function() Run("sorts", "rangs") end)
            pane:Note("Les prix deviennent ceux de ton entraîneur après une première visite. Un clic droit sur un sort, dans "
                .. "la fenêtre, le sort du plan.", 2)
        end },
    } },
}

-- Fenêtre ---------------------------------------------------------------------------------

function M:Select(entry)
    if self.current then
        self.current.frame:Hide()
        self.current.entry.item.back:Hide()
    end
    if not entry.pane then
        entry.pane = NewPane(self.host, entry)
        entry.build(entry.pane)
        if entry.reload then
            entry.pane:Note("Coupé, ce module ne rend l'apparence d'origine du jeu qu'après un rechargement.")
            entry.pane:Action("Recharger l'interface", "recharger", ReloadUI)
        end
    end
    self.current = entry.pane
    entry.item.back:Show()
    entry.pane.frame:Show()
    entry.pane:Refresh()
end

function M:RefreshAll()
    if not (self.window and self.window:IsShown()) then return end
    for _, group in ipairs(GROUPS) do
        for _, entry in ipairs(group.entries) do
            local module = entry.module and Mod(entry.module)
            local on = not module or module.db.enabled
            entry.item.text:SetTextColor(unpack(on and NEUTRAL or GREY))
            if entry.item.switch then entry.item.switch.Refresh() end
        end
    end
    if self.current then self.current:Refresh() end
end

function M:Build()
    local window, subtitle = Style.Window("LJWSettingsWindow", "lonjon-warcraft", WIDTH, HEIGHT)
    subtitle:SetText(Style.Spaced("réglages"))
    subtitle:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])

    local divider = Style.Fill(window, "ARTWORK", 1, 1, 1, LINE)
    divider:SetPoint("TOPLEFT", window, "TOPLEFT", SIDE + 6, -TOP)
    divider:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", SIDE + 6, PAD)
    divider:SetWidth(1)

    local y = TOP
    for _, group in ipairs(GROUPS) do
        local head = Text(window, false, 10, ACCENT)
        head:SetPoint("TOPLEFT", window, "TOPLEFT", PAD, -(y + 8))
        head:SetText(Style.Spaced(group.name))
        y = y + GROUP
        for _, entry in ipairs(group.entries) do
            local item = CreateFrame("Button", nil, window)
            item:SetPoint("TOPLEFT", window, "TOPLEFT", 6, -y)
            item:SetSize(SIDE - 6, ITEM)
            item.back = Style.Fill(item, "BACKGROUND", ACCENT[1], ACCENT[2], ACCENT[3], 0.12)
            item.back:SetAllPoints()
            item.back:Hide()
            Style.Fill(item, "HIGHLIGHT", 1, 1, 1, 0.05):SetAllPoints()
            item.text = Text(item, false, 13, NEUTRAL)
            item.text:SetPoint("LEFT", item, "LEFT", PAD - 6, 0)
            item.text:SetText(entry.title)
            item:SetScript("OnClick", function() M:Select(entry) end)
            if entry.module and Mod(entry.module) then
                item.switch = Switch(item, function() return Mod(entry.module).db.enabled end, function(on)
                    ns.SetEnabled(Mod(entry.module), on)
                    M:RefreshAll()
                end)
                item.switch:SetPoint("RIGHT", item, "RIGHT", -8, 0)
            end
            entry.item = item
            y = y + ITEM
        end
    end

    self.host = CreateFrame("Frame", nil, window)
    self.host:SetPoint("TOPLEFT", window, "TOPLEFT", SIDE + 6 + PAD, -(TOP + 4))
    self.host:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -PAD, PAD)
    window:SetScript("OnShow", function() M:RefreshAll() end)
    window:Hide()
    self.window = window
    self:Select(GROUPS[1].entries[1])
end

function M:Toggle()
    if not self.window then self:Build() end
    if self.window:IsShown() then
        self.window:Hide()
    else
        self.window:Show()
    end
end

-- /ljw tout seul (Core.lua) et le bouton de la minicarte passent par ici.
function ns.OpenSettings()
    local ok, problem = pcall(M.Toggle, M)
    if not ok then ns.Print("réglages : la fenêtre n'a pas pu s'ouvrir (" .. tostring(problem) .. "). /ljw aide liste les commandes.") end
end

-- Bouton de la minicarte ---------------------------------------------------------------------
-- Une petite tuile sombre à filet cyan, que l'on glisse autour de la minicarte.

local BUTTON_SIZE, BUTTON_OUT = 24, 8 -- taille, et distance au bord de la minicarte

function M:PlaceButton()
    local angle = math.rad(self.db.angle or 215)
    local radius = Minimap:GetWidth() / 2 + BUTTON_OUT
    self.button:ClearAllPoints()
    self.button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function M:BuildButton()
    local button = CreateFrame("Button", "LJWMinimapButton", Minimap)
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    Style.Fill(button, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.92):SetAllPoints()
    Edge(button, CYAN, 0.8)
    Style.Fill(button, "HIGHLIGHT", CYAN[1], CYAN[2], CYAN[3], 0.2):SetAllPoints()
    local text = Text(button, true, 11, CYAN, "CENTER")
    text:SetPoint("CENTER", 0, 0)
    text:SetText("LJ")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            Run(ns.unlocked and "lock" or "unlock")
            M:RefreshAll()
        else
            ns.OpenSettings()
        end
    end)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function()
        button:SetScript("OnUpdate", function()
            local centerX, centerY = Minimap:GetCenter()
            local cursorX, cursorY = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            if not (centerX and centerY and scale and scale > 0) then return end
            M.db.angle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX))
            M:PlaceButton()
        end)
    end)
    button:SetScript("OnDragStop", function() button:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("lonjon-warcraft", CYAN[1], CYAN[2], CYAN[3])
        GameTooltip:AddLine("Clic gauche : réglages", 1, 1, 1)
        GameTooltip:AddLine("Clic droit : déplacer les cadres", 1, 1, 1)
        GameTooltip:AddLine("Glisser : déplacer ce bouton", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.button = button
end

function M:UpdateButton()
    local wanted = self.db.enabled and self.db.button and Minimap ~= nil
    if wanted and not self.button then
        local ok, problem = pcall(self.BuildButton, self)
        if not ok then
            self.buttonError = tostring(problem)
            return
        end
    end
    if not self.button then return end
    self.button:SetShown(wanted and true or false)
    if wanted then self:PlaceButton() end
end

-- Cycle de vie ----------------------------------------------------------------------------

function M:OnEnable()
    self:UpdateButton()
end

function M:OnDisable()
    self:UpdateButton()
end
