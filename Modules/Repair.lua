-- Repair.lua : rappelle de réparer tant qu'on est dans une ville ou un village avec de l'usure.
--
-- Le jeu n'expose pas la notion de ville à un addon. Ce qui s'en approche est la zone de repos
-- (IsResting, événement PLAYER_UPDATE_RESTING) : toute une capitale, mais dans un village seulement
-- l'auberge (constaté par LJ à la Retraite de Roche-Soleil, 2026-11-27).
-- Pour couvrir tout le village, on retient le nom du lieu (la sous-zone) où l'on était au repos : on
-- est « en ville » tant qu'on est au repos ou que ce nom n'a pas changé.
-- La carte reste affichée tant qu'on est en ville avec une durabilité globale sous le seuil ; elle disparaît quand
-- on quitte le lieu ou qu'on a réparé.
--
-- Réparation automatique (demande de LJ, 2026-12-10 : « comme l'addon AutoRepair ») : à l'ouverture d'un
-- marchand qui répare, tout l'équipement est réparé, et le prix est dit dans le chat. Comme AutoRepair
-- (Markyxl), dont LJ se servait en mode « sur mon or seulement » : sur son or par défaut ; au choix, sur la
-- banque de guilde d'abord, puis sur son or si la guilde n'a pas payé.
local _, ns = ...

local Style, Alerts = ns.Style, ns.Alerts

local M = ns:NewModule("Repair", {
    threshold = 100, -- rappel si la durabilité globale est sous ce pourcentage ; 100 = la moindre usure
    sound = "",      -- fichier de WeakAuras_SharedMedia/Sounds, sans extension ; vide = aucun son
    auto = true,     -- répare tout seul chez un marchand qui répare
    guild = false,   -- essaie d'abord la banque de guilde
})

local LOGIN_DELAY = 8   -- secondes après l'entrée en jeu, le temps que l'équipement soit chargé
local UPDATE_DELAY = 1  -- regroupe les événements d'une arrivée ou d'une réparation
local PREVIEW_HOLD = 10 -- durée de l'aperçu de /ljw repair quand il n'y a rien à rappeler
local PERCENT = 100

-- Durabilité globale de l'équipement, en pour cent : tous les points restants sur tous les points
-- possibles. nil si aucune pièce équipée n'a de durabilité.
-- Appelée sous pcall : en combat le client peut masquer ces valeurs.
local function Overall()
    local left, total = 0, 0
    for slot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
        local current, maximum = GetInventoryItemDurability(slot)
        if current and maximum and maximum > 0 then
            left, total = left + current, total + maximum
        end
    end
    if total == 0 then return nil end
    return left / total * PERCENT
end

-- Nom de la sous-zone (quartier, village), ou nil s'il n'y en a pas ou s'il est illisible.
local function SubZone()
    local ok, name = pcall(GetSubZoneText)
    if not ok or (issecretvalue and issecretvalue(name)) or type(name) ~= "string" or name == "" then return nil end
    return name
end

-- Sommes-nous en ville ? Au repos, oui, et on retient le nom du lieu. Sinon, tant que ce nom n'a pas
-- changé. À la sortie de la zone de repos on reprend le nom du lieu où l'on se trouve : si l'auberge
-- a son propre nom, c'est celui du village autour qui compte ensuite.
function M:InTown()
    local resting, place = IsResting(), SubZone()
    if resting then
        self.place = place or self.place
    elseif self.wasResting then
        self.place = place
    elseif place ~= self.place then
        self.place = nil
    end
    self.wasResting = resting
    return resting or self.place ~= nil
end

local function Card(overall)
    return { { size = "big", color = Style.BAD, top = "Ne pas oublier de", main = "Réparer",
        label = ("%d %%"):format(math.floor(overall)) } }
end

-- Met la carte en accord avec la situation : affichée si on est en ville avec de l'usure, cachée
-- sinon. `arrival` : on vient d'arriver, le son (s'il y en a un) peut jouer.
-- Rend la durabilité lue, ou nil si elle est illisible pour l'instant.
function M:Update(arrival)
    local inTown = self:InTown() -- suivi du lieu même en combat, pour ne pas rater une sortie
    if InCombatLockdown() then
        self.dirty = true -- la durabilité se lira à la fin du combat
        return nil
    end
    self.dirty = false
    local ok, overall = pcall(Overall)
    if not ok then return nil end
    local shown = overall and math.floor(overall)
    if not (overall and inTown and overall < self.db.threshold) then shown = nil end

    if shown ~= self.shown then
        if shown then
            Alerts.Show("repair", Card(overall))
            if arrival and not self.shown and self.db.sound ~= "" then Alerts.PlaySound(self.db.sound) end
        else
            Alerts.Hide("repair")
        end
        self.shown = shown
    end
    return overall
end

function M:Later(delay, arrival)
    self.arrival = self.arrival or arrival
    if self.pending then return end
    self.pending = true
    C_Timer.After(delay, function()
        self.pending = false
        local wasArrival = self.arrival
        self.arrival = nil
        if self.db.enabled then self:Update(wasArrival) end
    end)
end

-- Réparation automatique ---------------------------------------------------------------------

local GUILD_WAIT = 0.6 -- secondes laissées à la banque de guilde pour payer, avant de payer soi-même

-- Ce que coûte de tout réparer chez le marchand ouvert, ou rien s'il n'y a rien à réparer ici.
local function RepairCost()
    if not (CanMerchantRepair and CanMerchantRepair()) then return nil end
    local cost, can = GetRepairAllCost()
    if not can or type(cost) ~= "number" or cost <= 0 then return nil end
    return cost
end

local function Coins(copper)
    return ns.Market.Coins(copper)
end

-- Répare sur son or. `after` : texte ajouté quand la guilde n'a pas payé.
local function RepairOnOwnGold(after)
    local cost = RepairCost()
    if not cost then return end
    if cost > GetMoney() then
        return ns.Print(("réparation : pas assez d'or pour réparer (%s)."):format(Coins(cost)))
    end
    RepairAllItems(false)
    ns.Print(("réparation : équipement réparé pour %s%s."):format(Coins(cost), after or ""))
end

function M:AutoRepair()
    if not self.db.auto then return end
    local cost = RepairCost()
    if not cost then return end
    if self.db.guild and IsInGuild() and CanGuildBankRepair and CanGuildBankRepair() then
        RepairAllItems(true)
        -- La guilde peut refuser (plafond du jour, banque vide) sans le dire : on regarde ce qu'il reste à payer.
        return C_Timer.After(GUILD_WAIT, function()
            if not RepairCost() then
                return ns.Print(("réparation : équipement réparé sur la banque de guilde (%s)."):format(Coins(cost)))
            end
            RepairOnOwnGold(", la banque de guilde n'ayant pas payé")
        end)
    end
    RepairOnOwnGold()
end

function M:OnEvent(event, ...)
    if event == "MERCHANT_SHOW" then
        local ok, problem = pcall(self.AutoRepair, self)
        if not ok then self.lastError = tostring(problem) end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if self.dirty then self:Later(UPDATE_DELAY) end
    elseif event == "PLAYER_ENTERING_WORLD" and not self.started then
        self.started = true
        local _, isReloadingUi = ...
        self:Later(LOGIN_DELAY, not isReloadingUi) -- après un /reload la carte revient, sans le son
    elseif event == "PLAYER_UPDATE_RESTING" then
        self:Later(UPDATE_DELAY, IsResting())
    else
        self:Later(UPDATE_DELAY) -- usure, réparation, changement d'équipement, changement de zone
    end
end

-- /ljw repair               : durabilité actuelle, et montre la carte
-- /ljw repair auto          : répare ou non tout seul chez un marchand
-- /ljw repair guilde        : essaie ou non la banque de guilde d'abord
-- /ljw repair seuil <1-100> : rappel sous ce pourcentage (100 = la moindre usure)
-- /ljw repair son <nom>     : son joué à l'arrivée ; « aucun » pour le couper. Un fichier du pack
--                               (moan, kaching...) ou un son du jeu (enclume, un numéro : voir Alerts.lua)
function M:Command(arg)
    local word, rest = (arg or ""):match("^(%S*)%s*(.-)$")
    if word == "auto" then
        self.db.auto = not self.db.auto
        return ns.Print("réparation : chez un marchand qui répare, l'équipement est "
            .. (self.db.auto and "réparé tout seul." or "laissé tel quel."))
    elseif word == "guilde" then
        self.db.guild = not self.db.guild
        return ns.Print("réparation automatique : " .. (self.db.guild and "la banque de guilde d'abord, ton or ensuite."
            or "sur ton or seulement."))
    elseif word == "seuil" then
        local threshold = tonumber(rest)
        if threshold and threshold >= 1 and threshold <= PERCENT then self.db.threshold = math.floor(threshold) end
        ns.Print(("réparation : rappel quand la durabilité globale est sous %d %%."):format(self.db.threshold))
        self:Update()
    elseif word == "son" then
        if rest == "aucun" then
            self.db.sound = ""
        elseif rest ~= "" then
            self.db.sound = rest
        end
        if self.db.sound == "" then return ns.Print("réparation : aucun son.") end
        local found = Alerts.PlaySound(self.db.sound)
        ns.Print(("réparation : son « %s »%s."):format(self.db.sound, found and "" or " introuvable"))
    elseif word == "" then
        local overall = self:Update()
        if not overall then
            return ns.Print("réparation : durabilité illisible pour l'instant, ou aucune pièce équipée n'en a.")
        end
        ns.Print(("réparation : durabilité globale %d %%, rappel sous %d %%, %s."):format(math.floor(overall),
            self.db.threshold, IsResting() and "zone de repos"
                or self.place and ("toujours à " .. self.place) or "hors ville"))
        print(("  réparation automatique : %s%s"):format(self.db.auto and "en place" or "coupée",
            self.db.auto and (self.db.guild and ", banque de guilde d'abord" or ", sur ton or") or ""))
        if _G.frmautorepair then print("  l'addon AutoRepair est encore chargé : il répare lui aussi, tu peux le désactiver.") end
        if self.lastError then print("  dernière erreur : " .. self.lastError) end
        -- Rien à rappeler ici : un aperçu de la carte, qui s'efface tout seul.
        if not self.shown then Alerts.Show("repair", Card(overall), PREVIEW_HOLD) end
    else
        ns.Print("réparation : /ljw repair [auto | guilde | seuil <1-100> | son <nom> | son aucun]")
    end
end

M.commands = { repair = M.Command }

function M:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("PLAYER_UPDATE_RESTING")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
    self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    self:RegisterEvent("ZONE_CHANGED")
    self:RegisterEvent("ZONE_CHANGED_INDOORS")
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    self:RegisterEvent("MERCHANT_SHOW")
    if self.started then self:Later(UPDATE_DELAY) end -- réactivé en cours de session
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.dirty, self.shown, self.place, self.wasResting = false, nil, nil, nil
    Alerts.Hide("repair")
end
