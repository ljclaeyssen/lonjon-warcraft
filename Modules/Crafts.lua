-- Crafts.lua : rappel des crafts à long temps de recharge, pour tous les personnages du compte.
--
-- Le jeu ne donne les temps de recharge que du personnage connecté. À chaque connexion, on relève
-- donc ceux du personnage et on enregistre l'heure à laquelle chaque craft redevient disponible
-- (LJW_DB.Crafts.chars, commun au compte). Ces heures servent ensuite depuis n'importe quel
-- personnage. Un personnage n'est connu qu'après s'y être connecté une fois.
--
-- Lectures reprises de NaowhForever_Combat/AuraBuffs/BuffReminders.lua, qui fait la même chose sur
-- ce client : C_Spell.GetSpellCooldown et C_Container.GetItemCooldown, sans ouvrir la fenêtre de métier.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Crafts", {
    sound = "kaching", -- fichier de WeakAuras_SharedMedia/Sounds, sans extension
    chars = {},        -- ["Prénom Nom-Royaume"] = { ready = { [clé du craft] = heure de disponibilité } }
})

-- skill : identifiant du métier. spell : sort du craft. item : objet à utiliser, quand la recharge est sur lui.
local CRAFTS = {
    { key = "mooncloth", label = "Étoffe lunaire", spell = 18560, skill = 197 },
    { key = "salt", label = "Tamis à sel", item = 15846, skill = 165 },
    { key = "arcanite", label = "Barre d'arcanite", spell = 17187, skill = 171 },
}

local SKILL_LINE = 7          -- rang de l'identifiant de métier dans les retours de GetProfessionInfo
local GCD = 1.5                -- une recharge plus courte n'est pas celle du craft
local TIME_WRAP = 2 ^ 32 / 1000 -- sur une très longue recharge, le début annoncé peut dépasser l'heure actuelle
local STORE_SLOP = 60          -- on ne réécrit pas une heure enregistrée pour moins d'une minute d'écart
local LOGIN_DELAY = 6          -- secondes après l'entrée en jeu avant le premier relevé
local RESCAN = 60              -- relevé périodique, en secondes
local CAST_DELAY = 1.5         -- relevé après un sort du joueur, pour capter le craft qui vient d'être fait
local ALERT_HOLD = 10          -- secondes d'affichage d'une alerte
local MINUTE, HOUR, DAY = 60, 3600, 86400

local function Countdown(left)
    if left <= 0 then return "prêt" end
    if left >= DAY then return ("dans %d j %d h"):format(math.floor(left / DAY), math.floor(left % DAY / HOUR)) end
    if left >= HOUR then return ("dans %d h %d min"):format(math.floor(left / HOUR), math.floor(left % HOUR / MINUTE)) end
    return ("dans %d min"):format(math.ceil(left / MINUTE))
end

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) or false
end

-- Sur Forever les personnages ont un prénom et un nom, et plusieurs personnages d'un compte peuvent
-- partager le même prénom. UnitName("player") rend les deux, le nom en second retour (constaté dans
-- FullManaForever/Profiles.lua). Un personnage s'identifie donc par « Prénom Nom ».
local function FullName()
    local first, surname = UnitName("player")
    if type(surname) == "string" and not IsSecret(surname) and surname ~= "" then return first .. " " .. surname end
    return first
end

-- Nom affiché d'une fiche : sa clé "Prénom Nom-Royaume" sans le royaume (qui peut être vide).
local function DisplayName(key)
    return key:match("^(.*)%-[^%-]*$") or key
end

-- Lecture des temps de recharge ---------------------------------------------------

local function Remaining(start, duration)
    if not duration or duration <= GCD then return 0 end
    if start > GetTime() then start = start - TIME_WRAP end
    return math.max(start + duration - GetTime(), 0)
end

-- Secondes restantes, ou nil si le client masque la valeur pour l'instant.
local function ItemLeft(item)
    local start, duration, enable = C_Container.GetItemCooldown(item)
    if IsSecret(start) or IsSecret(duration) or IsSecret(enable) then return nil end
    if enable ~= 1 then return 0 end
    return Remaining(start, duration)
end

local function SpellLeft(spell)
    local info = C_Spell.GetSpellCooldown(spell)
    if not info then return 0 end
    if IsSecret(info.startTime) or IsSecret(info.duration) or IsSecret(info.isEnabled) then return nil end
    if not info.isEnabled then return 0 end
    return Remaining(info.startTime, info.duration)
end

local function Skills()
    local lines = {}
    local first, second = GetProfessions()
    for _, index in pairs({ first = first, second = second }) do
        local line = select(SKILL_LINE, GetProfessionInfo(index))
        if line then lines[line] = true end
    end
    return lines
end

-- false : ce craft ne concerne pas le personnage. nil : illisible pour l'instant.
-- Nombre : secondes restantes, 0 s'il est disponible.
local function OwnLeft(craft, lines, saved)
    if not next(lines) then return nil end
    if not lines[craft.skill] then return false end
    if craft.item then
        if C_Item.GetItemCount(craft.item, true) == 0 then return false end
        return ItemLeft(craft.item)
    end
    local left = SpellLeft(craft.spell)
    if left == nil then return nil end
    if C_SpellBook.IsSpellKnown(craft.spell) or left > 0 or saved[craft.key] then return left end
    return false
end

local function ScanOwn(chars, me)
    local saved = chars[me] or { ready = {} }
    local lines, now, any = Skills(), time(), false
    for _, craft in ipairs(CRAFTS) do
        local left = OwnLeft(craft, lines, saved.ready)
        local old = saved.ready[craft.key]
        if left == false then
            saved.ready[craft.key] = nil
        elseif left then
            local ready = now + math.ceil(left)
            -- Un craft déjà disponible garde son heure : inutile de la repousser à chaque relevé.
            local stillReady = left == 0 and old and old <= now
            if not stillReady and (not old or math.abs(old - ready) > STORE_SLOP) then saved.ready[craft.key] = ready end
        end
        if saved.ready[craft.key] then any = true end
    end
    chars[me] = any and saved or nil
end

function M:Scan()
    if not self.me or InCombatLockdown() then return end
    local ok, problem = pcall(ScanOwn, self.db.chars, self.me)
    if not ok and not self.scanWarned then
        self.scanWarned = true
        ns.Print("crafts : le relevé des temps de recharge a échoué : " .. tostring(problem))
    end
end

-- Alertes ---------------------------------------------------------------------------

M.told = {} -- crafts déjà annoncés pendant cette session, par "Nom-Royaume:craft"

-- Crafts disponibles. `all` faux : seulement ceux qui n'ont pas encore été annoncés, qu'on marque.
function M:Due(all)
    local now, due = time(), {}
    for key, char in pairs(self.db.chars) do
        for _, craft in ipairs(CRAFTS) do
            local ready = char.ready[craft.key]
            local id = key .. ":" .. craft.key
            if ready and ready <= now then
                if all or not self.told[id] then
                    due[#due + 1] = { name = DisplayName(key), label = craft.label, own = key == self.me }
                end
                self.told[id] = true
            else
                self.told[id] = nil -- refait depuis : il sera annoncé de nouveau à son retour
            end
        end
    end
    table.sort(due, function(a, b)
        if a.own ~= b.own then return a.own end
        if a.name ~= b.name then return a.name < b.name end
        return a.label < b.label
    end)
    return due
end

-- Crafts encore en recharge, avec leur temps restant : ceux du personnage connecté d'abord, puis
-- du plus proche au plus lointain.
function M:Pending()
    local now, pending = time(), {}
    for key, char in pairs(self.db.chars) do
        for _, craft in ipairs(CRAFTS) do
            local ready = char.ready[craft.key]
            if ready and ready > now then
                pending[#pending + 1] = { name = DisplayName(key), label = craft.label, left = ready - now,
                    own = key == self.me }
            end
        end
    end
    table.sort(pending, function(a, b)
        if a.own ~= b.own then return a.own end
        return a.left < b.left
    end)
    return pending
end

-- Joue le son choisi ; s'il est introuvable (pack absent, nom inconnu), un son du jeu à la place.
function M:PlaySound()
    if ns.Alerts.PlaySound(self.db.sound) then return true end
    PlaySound(SOUNDKIT.RAID_WARNING, "Master")
    return false
end

-- Une carte par craft sur le panneau d'alertes commun : d'abord les crafts prêts (`ready`), en grand
-- et en cyan, puis ceux encore en recharge (`pending`, facultatif), en réduit avec leur temps restant.
-- Le son ne joue que s'il y a au moins un craft prêt.
function M:Alert(ready, pending)
    local cards = {}
    for _, entry in ipairs(ready) do
        cards[#cards + 1] = { size = "big", color = Style.GOOD, top = entry.name, main = entry.label,
            label = "craft prêt" }
    end
    for _, entry in ipairs(pending or {}) do
        cards[#cards + 1] = { size = "small", color = Style.NEUTRAL, top = entry.name, main = entry.label,
            label = Countdown(entry.left) }
    end
    if #cards == 0 then return end
    ns.Alerts.Show("crafts", cards, ALERT_HOLD)
    if #ready > 0 then self:PlaySound() end
end

-- Relevé, puis alerte pour ce qui vient de devenir disponible. `silent` : marquer sans alerter.
-- `withPending` : montrer aussi, en réduit, ce qui est encore en recharge (à la connexion).
-- Rien en combat : l'alerte attendra le relevé suivant.
function M:Check(silent, withPending)
    if InCombatLockdown() then return end
    self:Scan()
    local due = self:Due(false)
    if not silent then self:Alert(due, withPending and self:Pending() or nil) end
end

-- Commandes -------------------------------------------------------------------------

function M:List()
    local keys = {}
    for key in pairs(self.db.chars) do keys[#keys + 1] = key end
    table.sort(keys)
    if #keys == 0 then
        ns.Print("crafts : aucun personnage enregistré. Connecte-toi sur ceux qui ont un de ces crafts.")
        return
    end
    ns.Print("crafts à temps de recharge")
    local now = time()
    for _, key in ipairs(keys) do
        local char, parts = self.db.chars[key], {}
        for _, craft in ipairs(CRAFTS) do
            local ready = char.ready[craft.key]
            if ready then parts[#parts + 1] = craft.label .. " " .. Countdown(ready - now) end
        end
        print(("  %s : %s"):format(DisplayName(key), table.concat(parts, ", ")))
    end
end

function M:Forget(name)
    -- Nom complet exigé : plusieurs personnages peuvent partager un prénom.
    for key in pairs(self.db.chars) do
        if DisplayName(key):lower() == name or key:lower() == name then
            self.db.chars[key] = nil
            ns.Print(("crafts : %s oublié."):format(DisplayName(key)))
            return
        end
    end
    ns.Print(("crafts : aucun personnage enregistré sous le nom « %s »."):format(name))
end

-- /ljw crafts                : état de tous les personnages, et rappel de ce qui est disponible
-- /ljw crafts test           : fausse alerte, pour juger le look et le son
-- /ljw crafts son <nom>      : change le son et le joue
-- /ljw crafts oublie <perso> : retire un personnage
function M:Command(arg)
    local word, rest = (arg or ""):match("^(%S*)%s*(.-)$")
    if word == "test" then
        return self:Alert({ { name = FullName(), label = CRAFTS[1].label } },
            { { name = "Autre Perso", label = CRAFTS[3].label, left = 2 * DAY + 5 * HOUR } })
    elseif word == "son" then
        if rest ~= "" then self.db.sound = rest end
        local found = self:PlaySound()
        ns.Print(("crafts : son « %s »%s."):format(self.db.sound, found and "" or " introuvable, son du jeu à la place"))
    elseif word == "oublie" and rest ~= "" then
        self:Forget(rest)
    elseif word == "" then
        self:Scan()
        self:List()
        self:Alert(self:Due(true), self:Pending())
    else
        ns.Print("crafts : /ljw crafts [test | son <nom> | oublie <perso>]")
    end
end

M.commands = { crafts = M.Command }

-- Cycle de vie ------------------------------------------------------------------------

function M:Start(silent)
    self.me = FullName() .. "-" .. (GetRealmName() or "")
    self.started = true
    C_Timer.After(LOGIN_DELAY, function()
        if self.db.enabled then self:Check(silent, true) end
    end)
end

function M:OnEvent(event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        if self.started then return end
        local _, isReloadingUi = ...
        self:Start(isReloadingUi == true) -- un /reload relève sans alerter
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and not self.castPending then
        self.castPending = true
        C_Timer.After(CAST_DELAY, function()
            self.castPending = false
            if self.db.enabled then self:Check() end
        end)
    end
end

function M:OnEnable()
    -- Les fiches des premières versions (reconnaissables à leur champ `name`) ont pu être attribuées
    -- au mauvais personnage quand plusieurs partagent un prénom : on les jette, un passage sur le bon
    -- personnage les recrée.
    for key, char in pairs(self.db.chars) do
        if char.name then self.db.chars[key] = nil end
    end
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    self.ticker = ns.Ticker("Crafts : battement RESCAN", RESCAN, function() self:Check() end)
    if self.started then self:Check(true) end -- réactivé en cours de session
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
    ns.Alerts.Hide("crafts")
end
