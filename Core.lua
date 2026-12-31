-- Core.lua : noyau de lonjon-warcraft (modules, réglages sauvegardés, commande /ljw).
local ADDON, ns = ...

local PREFIX = "|cff33ccffLJW|r : "

ns.modules = {} -- par nom en minuscules
ns.order = {}   -- dans l'ordre de chargement

function ns.Print(text)
    print(PREFIX .. text)
end

-- Mesure de charge ------------------------------------------------------------
-- Demande de LJ (2026-12-29) : « l'addon pompe pas mal de ressources, y a moyen de voir ce qui pompe ? ».
-- Tout ce qui tourne tout seul passe par ici : les événements des modules, leurs battements (ns.Ticker) et
-- leurs images (ns.OnUpdate). Hors mesure, l'enrobage ne coûte qu'un test. /ljw charge lance une mesure.

local profile -- rien hors mesure ; pendant une mesure : [libellé] = { time, calls, worst }, en millisecondes

function ns.Timed(label, action)
    return function(...)
        if not profile then return action(...) end
        local started = debugprofilestop()
        action(...)
        local spent = debugprofilestop() - started
        local entry = profile[label]
        if not entry then
            entry = { time = 0, calls = 0, worst = 0 }
            profile[label] = entry
        end
        entry.time, entry.calls = entry.time + spent, entry.calls + 1
        if spent > entry.worst then entry.worst = spent end
    end
end

function ns.Ticker(label, period, action)
    return C_Timer.NewTicker(period, ns.Timed(label, action))
end

function ns.OnUpdate(frame, label, action)
    frame:SetScript("OnUpdate", ns.Timed(label, action))
end

-- La mémoire que le jeu compte à l'addon, en kilo-octets ; rien si le client ne la donne pas.
local function AddonMemory()
    if not (UpdateAddOnMemoryUsage and GetAddOnMemoryUsage) then return nil end
    local ok, size = pcall(function()
        UpdateAddOnMemoryUsage()
        return GetAddOnMemoryUsage(ADDON)
    end)
    return ok and type(size) == "number" and size or nil
end

-- /ljw charge [secondes] : mesure pendant dix secondes (3 à 120) ce que chaque partie de l'addon calcule,
-- puis le dit dans le chat, du plus lourd au plus léger. Le relevé est gardé dans les réglages (charge).
local function Charge(arg)
    if profile then return ns.Print("charge : une mesure est déjà en cours.") end
    local seconds = math.max(3, math.min(120, tonumber(arg) or 10))
    local before, started = AddonMemory(), debugprofilestop()
    profile = {}
    ns.Print(("charge : mesure pendant %d secondes, joue normalement."):format(seconds))
    C_Timer.After(seconds, function()
        local data = profile
        profile = nil
        local span = math.max(0.001, (debugprofilestop() - started) / 1000)
        local rows, total = {}, 0
        for label, entry in pairs(data) do
            rows[#rows + 1] = { label = label, time = entry.time / span, calls = entry.calls / span, worst = entry.worst }
            total = total + entry.time / span
        end
        table.sort(rows, function(a, b) return a.time > b.time end)
        local after = AddonMemory()
        ns.Print(("charge sur %.0f s : %.2f ms de calcul par seconde au total (à 60 images par seconde, une image dure 16,7 ms)."):format(span, total))
        for index = 1, math.min(#rows, 14) do
            local row = rows[index]
            print(("  %s : %.2f ms/s, %.0f appels/s, pire appel %.2f ms"):format(row.label, row.time, row.calls, row.worst))
        end
        if before and after then
            print(("  mémoire de l'addon : %.0f ko ; %+.0f ko pendant la mesure, soit %+.1f ko/s"):format(after, after - before, (after - before) / span))
        end
        print("  non mesuré : ce que l'addon ajoute aux infobulles et aux fenêtres du jeu (crochets), et l'affichage des images.")
        if type(LJW_DB) == "table" then
            LJW_DB.charge = { at = date("%Y-%m-%d %H:%M"), seconds = span, total = total, memory = after,
                growth = before and after and (after - before) / span or nil, rows = rows }
        end
    end)
end
ns.Charge = Charge

-- Modules ---------------------------------------------------------------------

local Module = {}
Module.__index = Module

-- Enregistrer un événement inconnu du client lève une erreur : pcall permet
-- d'écouter des événements optionnels sans casser le chargement.
function Module:RegisterEvent(event)
    return pcall(self.frame.RegisterEvent, self.frame, event)
end

function Module:RegisterUnitEvent(event, unit)
    return pcall(self.frame.RegisterUnitEvent, self.frame, event, unit)
end

function Module:UnregisterAllEvents()
    self.frame:UnregisterAllEvents()
end

-- Déclare un module. `defaults` remplit module.db (sauvegardé) au chargement.
-- Le module peut définir OnEnable, OnDisable, OnEvent(event, ...) et une table
-- `commands` : { unlock = function(self, arg) ... end }.
function ns:NewModule(name, defaults)
    defaults = defaults or {}
    if defaults.enabled == nil then defaults.enabled = true end
    local module = setmetatable({ name = name, defaults = defaults, frame = CreateFrame("Frame") }, Module)
    local handle = ns.Timed(name .. " : événements", function(event, ...)
        if module.OnEvent then module:OnEvent(event, ...) end
    end)
    module.frame:SetScript("OnEvent", function(_, event, ...) handle(event, ...) end)
    ns.modules[name:lower()] = module
    ns.order[#ns.order + 1] = module
    return module
end

local function Fill(db, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            if type(db[key]) ~= "table" then db[key] = {} end
            Fill(db[key], value)
        elseif db[key] == nil then
            db[key] = value
        end
    end
    return db
end

local function SetEnabled(module, on)
    if module.db.enabled ~= on then
        module.db.enabled = on
        local hook = on and module.OnEnable or module.OnDisable
        if hook then hook(module) end
    end
    ns.Print(("%s %s."):format(module.name, on and "activé" or "désactivé"))
end
ns.SetEnabled = SetEnabled -- pour la fenêtre de réglages (Settings.lua)

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, addon)
    if addon ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    -- Réglages d'avant le renommage (2026-11-29) : ils étaient rangés sous LJMDR_DB. On les reprend tels
    -- quels, puis on vide l'ancien nom pour que le jeu ne l'écrive plus.
    LJW_DB = LJW_DB or LJMDR_DB or {}
    LJMDR_DB = nil
    for _, module in ipairs(ns.order) do
        module.db = Fill(LJW_DB[module.name] or {}, module.defaults)
        LJW_DB[module.name] = module.db
        if module.db.enabled and module.OnEnable then module:OnEnable() end
    end
end)

-- Poignée de déplacement --------------------------------------------------------
-- Un rectangle bleu à glisser, pour les cadres qui ne peuvent pas l'être eux-mêmes (cadre des
-- buffs, protégé par le client ; panneau d'alertes, sans taille propre). Sa position se compte du
-- centre de l'écran au milieu de son bord haut : c'est de là que pendent les cartes.

local Mover = {}
Mover.__index = Mover

-- `onMoved(x, y)` : appelé à la fin d'un glisser ; à lui d'enregistrer la position et de rappeler Place.
-- `decorate(frame)` : facultatif, pose un exemple dans la poignée à sa création.
function ns.NewMover(title, onMoved, decorate)
    return setmetatable({ title = title, onMoved = onMoved, decorate = decorate }, Mover)
end

function Mover:Offset()
    local x = self.frame:GetCenter()
    local screenX, screenY = UIParent:GetCenter()
    return math.floor(x - screenX + 0.5), math.floor(self.frame:GetTop() - screenY + 0.5)
end

function Mover:ShowCoords(x, y)
    self.coords:SetFormattedText("x %d   y %d", x, y)
end

-- Sans effet tant que la poignée n'a jamais été ouverte.
function Mover:Place(x, y)
    if not self.frame then return end
    self.frame:ClearAllPoints()
    self.frame:SetPoint("TOP", UIParent, "CENTER", x, y)
    self:ShowCoords(x, y)
end

function Mover:Build()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        frame:StartMoving()
        frame:SetScript("OnUpdate", function() self:ShowCoords(self:Offset()) end)
    end)
    frame:SetScript("OnDragStop", function()
        frame:SetScript("OnUpdate", nil)
        frame:StopMovingOrSizing()
        self.onMoved(self:Offset())
    end)

    local backdrop = frame:CreateTexture(nil, "BACKGROUND")
    backdrop:SetAllPoints()
    backdrop:SetColorTexture(0, 0.6, 1, 0.25)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("BOTTOM", frame, "TOP", 0, 2)
    title:SetText(("LJW : %s (glisser, puis /ljw lock)"):format(self.title))
    self.coords = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    self.coords:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6)
    self.frame = frame
    if self.decorate then self.decorate(frame) end
end

function Mover:Open(width, height, x, y)
    if not self.frame then self:Build() end
    self.frame:SetSize(width, height)
    self:Place(x, y)
    self.frame:Show()
end

function Mover:Close()
    if self.frame then self.frame:Hide() end
end

-- Cadres déplaçables ------------------------------------------------------------
-- Chaque module déclare le sien, pour /ljw pos :
--   { key, alias, anchor, module, get = function() return x, y end, set = function(x, y) [return remarque] end }
-- `anchor` dit quel point du cadre la position désigne ; elle se compte depuis le centre de l'écran.

ns.frames = {}         -- dans l'ordre de déclaration
local frameByName = {} -- par clé et par alias

function ns.AddFrame(frame)
    ns.frames[#ns.frames + 1] = frame
    frameByName[frame.key] = frame
    if frame.alias then frameByName[frame.alias] = frame end
end

local function Describe(frame)
    if not frame.module.db.enabled then return frame.key .. " : module désactivé" end
    local x, y = frame.get()
    return ("%s : x %d, y %d (%s)"):format(frame.key, x, y, frame.anchor)
end

local NUMBER = "(-?%d+%.?%d*)"
local function Rounded(text)
    return math.floor(tonumber(text) + 0.5)
end
local POSITION_USAGE = "  /ljw pos <cadre> <x> <y>   ou   /ljw pos <cadre> x <valeur>   ou   /ljw pos <cadre> y <valeur>"

-- /ljw pos                  : position de chaque cadre
-- /ljw pos <cadre>          : position d'un cadre
-- /ljw pos <cadre> <x> <y>, /ljw pos <cadre> x <valeur>, /ljw pos <cadre> y <valeur> : la fixe
-- Sans nom de cadre devant les nombres, c'est celui des stats.
local function Position(arg)
    local frame = frameByName[arg:match("^%a+") or ""]
    if frame then
        arg = arg:match("^%a+%s*(.-)$")
    elseif arg == "" then
        ns.Print("position des cadres, comptée depuis le centre de l'écran")
        for _, each in ipairs(ns.frames) do print("  " .. Describe(each)) end
        return print(POSITION_USAGE)
    else
        frame = frameByName.stats
    end
    if arg == "" or not frame.module.db.enabled then return ns.Print(Describe(frame) .. ".") end

    local x, y = frame.get()
    local axis, value = arg:match("^([xy])%s*=?%s*" .. NUMBER .. "$")
    local first, second = arg:match("^" .. NUMBER .. "[%s,;]+" .. NUMBER .. "$")
    if axis == "x" then
        x = Rounded(value)
    elseif axis == "y" then
        y = Rounded(value)
    elseif first then
        x, y = Rounded(first), Rounded(second)
    else
        ns.Print("position : je n'ai pas compris « " .. arg .. " ». Cadres : stats, alertes, buffs, absorb, fabrication, ressource, litanie, vol, livres, sac, reals, ips, cueillette, incantation.")
        return print(POSITION_USAGE)
    end
    local note = frame.set(x, y)
    ns.Print(Describe(frame) .. (note and (", " .. note) or "") .. ".")
end

-- Commande --------------------------------------------------------------------

local function Help()
    ns.Print("commandes (/ljw tout seul ouvre la fenêtre de réglages)")
    print("  /ljw <module> on|off")
    print("  /ljw unlock | lock : montre ou cache les poignées pour glisser les cadres (stats, alertes, buffs, absorb, fabrication, ressource, vol, livres, sac)")
    print("  /ljw pos [<cadre> <x> <y>] : position d'un cadre au clavier, 0 0 = centre de l'écran")
    print("  /ljw test | status")
    print("  /ljw charge [secondes] : mesure ce que chaque partie de l'addon calcule, du plus lourd au plus léger (dix secondes par défaut)")
    print("  /ljw contraste [0-5] : lisibilité des textes sur décor clair")
    print("  /ljw fenetres : cadres peints des fenêtres et des suivis, ou l'aspect d'avant (après /reload)")
    print("  /ljw combat [clé | filtre | tout] : stats suivies en combat")
    print("  /ljw crafts [test | son <nom> | oublie <perso>] : crafts à temps de recharge")
    print("  /ljw repair [auto | guilde | seuil <1-100> | son <nom>] : réparation automatique chez le marchand, rappel de réparation en ville")
    print("  /ljw buffs [<clé> | son <nom> | ajoute <numéro>] : son et alerte sur buff reçu")
    print("  /ljw caisses : caisses détournées classées par coût de la faveur marchande")
    print("  /ljw commissions : commissions d'artisan classées par coût à l'hôtel des ventes (objet demandé + commission), où les livrer, lesquelles sont déjà faites")
    print("  /ljw absorb [test | segment <points> | ame] : pile de segments pour l'absorption totale ; ame : le trait d'Âme affaiblie")
    print("  /ljw rouleaux [commission <pourcent>] : rouleau d'étoffe acheté ou étoffes à tisser, gain à l'HV")
    print("  /ljw couts : état de l'affichage du coût de fabrication dans la fenêtre de métier")
    print("  /ljw skins [place] : état du rhabillage de la fenêtre de métier ; place = oublie sa position")
    print("  /ljw fabrication [test [métier] | barre | peinte | taille <60-160>] : état du minuteur de fabrication ; test = série d'essai (couture, alchimie, forge, cuisine, enchantement, ingenierie, secourisme, cuir, minage) ; barre = cache ou non la barre du jeu ; peinte = fenêtre peinte du métier ou face d'avant")
    print("  /ljw ressource [test | jeu | peinte] : barre de mana (règle des cinq secondes), d'énergie (points de combo) ou de rage ; test = joue la règle ; jeu = cache ou non la barre de ressource du jeu ; peinte = barre peinte au thème de la classe, ou plate")
    print("  /ljw litanie [zero | connexion | etat | peinte | taille <60-160>] : prêtre, suivi du talent Litanie de Lumière ; sans rien, ouvre ou ferme le cadre ; peinte = parchemin peint ou face d'avant")
    print("  /ljw vol [test | bouton | carte | peinte | taille <60-160>] : état du minuteur de vol ; peinte = fenêtre peinte ou face d'avant ; test = vol d'essai ; bouton = atterrir au prochain arrêt ; carte = durée sur la carte de vol")
    print("  /ljw cadres [montants | peints | particules | fumee | ombre <0-100> | halo <0-100> | taille <60-130>] : état du rhabillage du cadre du joueur et de celui du familier ; montants = valeur et pour cent de vie toujours affichés, ou réglage rendu au jeu ; peints = cadre peint au thème de la classe, ou neutre, mêmes dimensions ; taille = taille de ton cadre en pour cent ; particules = points de lumière autour du portrait")
    print("  /ljw micro [fondu <0-100>] : état du rhabillage du micro-menu ; fondu = son opacité quand la souris n'est pas dessus")
    print("  /ljw sacs [tous] : barre des sacs réduite au sac principal encadré ; tous = remontre ou remasque les autres sacs et le trousseau")
    print("  /ljw compteur : état du rhabillage du compteur de dégâts du jeu")
    print("  /ljw camelote [bilan] : objets gris vendus d'eux-mêmes chez un marchand ; bilan = dit ou non dans le chat ce qui a été vendu")
    print("  /ljw favori [liste | marque | verrou | rachat | etat] : objets protégés de la vente et du désenchantement ; sans rien, bascule l'objet sous la souris (ou Alt + clic droit dessus)")
    print("  /ljw incantation [test [école] | jeu | etat] : barre d'incantation habillée selon l'école de magie du sort ; test = incantation d'essai (sans école : la suivante à chaque fois) ; jeu = cache ou remontre la barre d'incantation du jeu")
    print("  /ljw cueillette [test [minage | depecage] | etat] : barre d'incantation peinte pendant une récolte (plante, minerai, peau) ; test = récolte d'essai de trois secondes ; etat = ce qui a été lu de la dernière incantation")
    print("  /ljw ips [bascule | etat] : à Zul'Farrak, ouvre ou ferme la fenêtre de la limite d'images ; bascule = coche ou décoche « IPS max. à l'avant-plan », où que l'on soit")
    print("  /ljw reals [capitale | etat] : donjons qu'il reste à faire aujourd'hui pour les réals de Terremine ternis ; sans rien, ouvre ou ferme le cadre")
    print("  /ljw recettes [panneau] : recettes du métier ouvert qui te manquent et où les obtenir ; panneau = l'affiche ou le masque")
    print("  /ljw chat [heure] : état du rhabillage de la fenêtre de discussion ; heure = met ou non l'heure devant chaque message")
    print("  /ljw infobulle [numeros] : état du rhabillage des infobulles ; numeros = affiche ou masque le numéro de l'objet ou du sort")
    print("  /ljw livres [suivi | epingles | alerte | portee <10-100> | etat] : livres de bibliothèque ; sans rien, la liste complète")
    print("  /ljw sac [epingles | etat] : sac de couchage ; sans rien, ouvre ou ferme le suivi des étapes")
    print("  /ljw sorts [rangs | alerte | panneau | etat] : planificateur d'entraînement ; sans rien, sa fenêtre ; rangs = rangs les plus hauts dans les barres")
    print("  /ljw releve [cadre] : note la structure d'une fenêtre du jeu (métiers par défaut), pour son rhabillage")
    for _, module in ipairs(ns.order) do
        print(("  module %s : %s"):format(module.name:lower(), module.db.enabled and "activé" or "désactivé"))
    end
end

-- Exécute une commande comme si elle avait été tapée après /ljw : `command` et `arg` en minuscules.
-- Rend vrai si quelqu'un y a répondu. La fenêtre de réglages passe par ici : ses contrôles ont ainsi
-- exactement l'effet des commandes.
function ns.Run(command, arg)
    arg = arg or ""
    -- Un nom de module n'est prioritaire que suivi de on|off : une commande peut porter le même nom.
    local module = ns.modules[command]
    if module and (arg == "on" or arg == "off") then
        SetEnabled(module, arg == "on")
        return true
    end
    if command == "pos" then
        Position(arg)
        return true
    end
    if command == "charge" then
        Charge(arg)
        return true
    end
    if command == "unlock" or command == "lock" then ns.unlocked = command == "unlock" end

    local handled = false
    for _, each in ipairs(ns.order) do
        local run = each.commands and each.commands[command]
        if run and each.db.enabled then
            run(each, arg)
            handled = true
        end
    end
    return handled
end

SLASH_LJW1 = "/ljw"
SlashCmdList.LJW = function(msg)
    -- `arg` : tout ce qui suit le premier mot, sans les espaces de bord.
    local command, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if command == "" then
        if ns.OpenSettings then return ns.OpenSettings() end
        return Help()
    end
    if command == "aide" or command == "help" then return Help() end
    if not ns.Run(command, arg) then Help() end
end
