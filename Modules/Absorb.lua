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
--
-- L'Âme affaiblie (demande de LJ, 2026-12-31 : « une barre verticale qui suit la courbure du bouclier
-- pour le temps d'âme affaiblie qu'il me reste sur moi ») : un trait de la même courbe que la pile, le
-- long de son bord droit, plein quand le bouclier vient d'être posé et qui se vide par le haut.
--   * Hors combat le code lit l'aura (sort 6788, C_UnitAuras.GetPlayerAuraBySpellID) : son début et sa
--     durée sont des nombres ordinaires, le trait se vide par un simple calcul à chaque image.
--   * En combat l'aura est illisible. Le trait part alors de notre propre lancer de Mot de pouvoir :
--     Bouclier sur nous (UNIT_SPELLCAST_SUCCEEDED), pour la durée apprise hors combat (15 s sinon). Une
--     Âme affaiblie posée en combat par un autre prêtre n'est donc vue qu'à la fin du combat.
--   * Premier jet abandonné le jour même : un cadre AuraContainer du client (comme Modules/Buffs.lua)
--     avec SetDurationBar. Tout se construisait sans erreur, le jeu donnait l'aura présente, et rien
--     ne s'affichait (carnet de bord lu dans les réglages enregistrés). Cause non trouvée.
local ADDON, ns = ...

local Style = ns.Style

local M = ns:NewModule("Absorb", {
    segment = 50,    -- points d'absorption par segment
    soul = true,     -- le trait d'Âme affaiblie le long de la pile
    soulSeconds = 15, -- durée de l'Âme affaiblie, réapprise à chaque lecture hors combat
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
-- Le trait d'Âme affaiblie. Image dessinée par tasks/barres/outils/ame_affaiblie.py, qui a les mêmes
-- mesures : un trait blanc de 4 d'épaisseur, de la courbe des segments, haut de PILE_HEIGHT.
local SOUL_SPELL = 6788
local SOUL_TEXTURE = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\AbsorbSoul.tga" -- 64 × 512, blanche
local SOUL_WIDTH, SOUL_HEIGHT = 32, 256
local SOUL_RISE = 28                -- du haut de l'image au haut de la pile
local SOUL_LEFT = 4                 -- du milieu de la pile au bord gauche de l'image : le trait passe à 4 des segments
local SOUL_COLOR = { 0.92, 0.34, 0.36 }
local SOUL_TRACK = 0.45             -- opacité du trait sombre, sous le temps restant
local SOUL_SAMPLE = 0.6             -- part du temps restant montrée dans l'exemple
local SHIELD_SPELL = 17             -- Mot de pouvoir : Bouclier, rang 1 : tous les rangs portent le même nom
-- Unités où chercher un allié qui porterait le nom visé par notre lancer.
local OTHERS = { "target", "focus", "mouseover" }
for index = 1, 4 do OTHERS[#OTHERS + 1] = "party" .. index end
for index = 1, 40 do OTHERS[#OTHERS + 1] = "raid" .. index end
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

local function AurasSecret()
    return C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() == true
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
    -- Le trait d'Âme affaiblie : montré tant qu'un décompte court (ou pour l'exemple), vidé à chaque image.
    self.soulArc, self.soulBar = self:SoulArc(root)
    self.soulArc:Hide()
    ns.OnUpdate(self.soulArc, "absorb : Âme affaiblie", function()
        if self.sample then return self.soulBar:SetValue(SOUL_SAMPLE) end
        local start, seconds = self.soulStart, self.soulSeconds
        if not start then return self:RefreshSoul() end
        local left = 1 - (GetTime() - start) / seconds
        if left <= 0 then return self:StopSoul() end
        self.soulBar:SetValue(left)
    end)
    self:Place()
    self:ApplyScale()
end

function M:Place()
    self.root:ClearAllPoints()
    self.root:SetPoint("TOP", UIParent, "CENTER", self.db.x, self.db.y)
end

-- Âme affaiblie ---------------------------------------------------------------------------

-- Le trait, sur `owner` dont le haut est celui de la pile : un trait sombre entier et, par-dessus, le
-- trait de couleur dans un rogneur calé sur le remplissage d'une barre verticale que l'on ne voit pas.
-- Rend le cadre qui porte le tout, et la barre : c'est elle qu'il faut remplir.
function M:SoulArc(owner)
    local holder = CreateFrame("Frame", nil, owner)
    holder:SetSize(SOUL_WIDTH, PILE_HEIGHT)
    holder:SetPoint("TOPLEFT", owner, "TOP", SOUL_LEFT, 0)
    local bar = HiddenBar(holder, SOUL_WIDTH, PILE_HEIGHT, true)
    bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    local clip = CreateFrame("Frame", nil, holder)
    clip:SetClipsChildren(true)
    clip:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, -1)
    clip:SetPoint("TOPRIGHT", bar:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
    for _, layer in ipairs({ { holder, "BACKGROUND", 0, 0, 0, SOUL_TRACK },
        { clip, "ARTWORK", SOUL_COLOR[1], SOUL_COLOR[2], SOUL_COLOR[3], 1 } }) do
        local arc = layer[1]:CreateTexture(nil, layer[2])
        arc:SetTexture(SOUL_TEXTURE, "CLAMP", "CLAMP", "LINEAR")
        arc:SetVertexColor(layer[3], layer[4], layer[5], layer[6])
        if arc.SetSnapToPixelGrid then
            arc:SetSnapToPixelGrid(false)
            arc:SetTexelSnappingBias(0)
        end
        arc:SetSize(SOUL_WIDTH, SOUL_HEIGHT)
        arc:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, SOUL_RISE)
    end
    return holder, bar
end

-- Carnet de bord du trait, gardé dans les réglages (donc écrit sur le disque au /reload) et dit par
-- /ljw absorb. Une ligne n'est réécrite que si elle change.
function M:Note(key, text)
    self.notes = self.notes or {}
    if self.notes[key] == text then return end
    self.notes[key] = text
    self.db.soulState = self.db.soulState or {}
    self.db.soulState[key] = ("%s (%s)"):format(text, date("%H:%M:%S"))
end

function M:RefreshSoul()
    self.soulArc:SetShown(self.db.soul and (self.sample or self.soulStart ~= nil))
end

-- Le décompte court de `start` (une heure de GetTime) pendant `seconds` secondes.
function M:StartSoul(start, seconds)
    self.soulStart, self.soulSeconds = start, seconds
    self:RefreshSoul()
end

function M:StopSoul()
    self.soulStart, self.soulSeconds = nil, nil
    self:RefreshSoul()
end

-- Ce que le code peut lire de l'aura : "présente" avec son début et sa durée (ou sans, si le jeu les
-- masque), "absente", ou "inconnue" avec la raison (en combat une aura introuvable n'est pas une aura partie).
function M:ReadSoul()
    local read = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not read then return "inconnue", "C_UnitAuras.GetPlayerAuraBySpellID absent" end
    local ok, aura = pcall(read, SOUL_SPELL)
    if not ok then return "inconnue", "lecture refusée : " .. tostring(aura) end
    if Secret(aura) then return "inconnue", "aura masquée par le client" end
    if aura == nil then
        if InCombatLockdown() or AurasSecret() then return "inconnue", "auras illisibles en ce moment" end
        return "absente"
    end
    if type(aura) ~= "table" then return "inconnue", "réponse inattendue : " .. type(aura) end
    local ends, seconds = aura.expirationTime, aura.duration
    if Secret(ends) or Secret(seconds) or type(ends) ~= "number" or type(seconds) ~= "number" or seconds <= 0 then
        return "présente"
    end
    return "présente", ends - seconds, seconds
end

function M:ScanSoul()
    if not self.db.soul then return end
    local state, start, seconds = self:ReadSoul()
    -- Deux lignes au carnet : ce que le jeu laisse lire en combat n'a jamais été constaté pour cette aura.
    local key = InCombatLockdown() and "lecture en combat" or "lecture"
    if state == "présente" and seconds then
        self.db.soulSeconds = seconds
        self:StartSoul(start, seconds)
        self:Note(key, ("aura présente, %d s en tout"):format(seconds))
    elseif state == "présente" then
        -- Présente mais sans temps lisible : la durée apprise, à partir de maintenant, si rien ne court déjà.
        if not self.soulStart then self:StartSoul(GetTime(), self.db.soulSeconds) end
        self:Note(key, "aura présente, temps masqué : durée apprise")
    elseif state == "absente" then
        self:StopSoul()
        self:Note(key, "aura absente")
    else
        self:Note(key, "inconnue : " .. tostring(start))
    end
end

-- Notre bouclier, quel que soit le rang : même nom que le rang 1.
local function IsShield(spellID)
    if Secret(spellID) or type(spellID) ~= "number" then return false end
    local name = C_Spell and C_Spell.GetSpellName
    if not name then return false end
    local ok, cast = pcall(name, spellID)
    local found, shield = pcall(name, SHIELD_SPELL)
    if not (ok and found) or Secret(cast) or Secret(shield) then return false end
    return type(cast) == "string" and cast == shield
end

-- Le lancer vise-t-il un autre que nous ? Vrai seulement si un allié présent porte le nom visé ; un nom
-- masqué, absent ou d'ennemi compte pour nous (le jeu pose alors le bouclier sur le lanceur).
local function OnSomeoneElse(target)
    if Secret(target) or type(target) ~= "string" or target == "" then return false end
    for _, unit in ipairs(OTHERS) do
        local ok, other = pcall(function()
            if not UnitExists(unit) or UnitIsUnit(unit, "player") or UnitCanAttack("player", unit) then return false end
            local name = UnitName(unit)
            return type(name) == "string" and name ~= "" and target:sub(1, #name) == name
        end)
        if ok and other == true then return true end
    end
    return false
end

-- Notre bouclier vient de partir. Si l'aura est lisible, c'est elle qui fait foi ; sinon (combat) le
-- trait part de maintenant pour la durée apprise.
function M:OnShieldCast()
    local onOther = self.castOnOther
    self.castOnOther = nil
    if not self.db.soul then return end
    if onOther then return self:Note("lancer", "bouclier sur un autre : rien") end
    local state = self:ReadSoul()
    if state == "inconnue" then
        self:StartSoul(GetTime(), self.db.soulSeconds)
        self:Note("lancer", ("bouclier sur soi, aura illisible : %d s à partir du lancer"):format(self.db.soulSeconds))
    else
        self:Note("lancer", "bouclier sur soi, aura lisible : c'est elle qui compte")
        self:ScanSoul()
    end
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
    self:RefreshSoul()
    if on then
        self:Show(math.floor(SAMPLE_SEGMENTS * self.db.segment))
    else
        self:Update()
    end
end

function M:OnEvent(event, unit, second, third, fourth)
    if event == "UNIT_AURA" then return self:ScanSoul() end
    if event == "UNIT_SPELLCAST_SENT" then -- unité, cible, lancer, sort
        if not Secret(unit) and unit == "player" and IsShield(fourth) then self.castOnOther = OnSomeoneElse(second) end
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then -- unité, lancer, sort
        if IsShield(third) then self:OnShieldCast() end
        return
    end
    self:Update()
    self:ScanSoul() -- entrée en jeu, fin de combat, levée d'une restriction : l'aura redevient lisible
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
-- /ljw absorb ame              : montre ou cache le trait d'Âme affaiblie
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
    elseif word == "ame" or word == "âme" then
        self.db.soul = not self.db.soul
        if self.soulArc then
            self:RefreshSoul()
            self:ScanSoul()
        end
        ns.Print(("absorb : trait d'Âme affaiblie %s."):format(self.db.soul and "montré" or "caché"))
    elseif word == "" then
        local amount = Total()
        ns.Print(("absorb : %s ; un segment vaut %d points ; position x %d, y %d."):format(
            Secret(amount) and "total masqué par le jeu en ce moment, affiché quand même"
            or ("total %d"):format(amount), self.db.segment, self.db.x, self.db.y))
        print(("  Âme affaiblie : %s ; durée apprise %d s"):format(not self.db.soul and "trait caché (/ljw absorb ame)"
            or self.soulStart and ("décompte en cours, %.1f s restantes"):format(self.soulSeconds - (GetTime() - self.soulStart))
            or "pas de décompte en cours", self.db.soulSeconds))
        for key, text in pairs(self.db.soulState or {}) do print(("    %s : %s"):format(key, text)) end
    else
        ns.Print("absorb : /ljw absorb [test | segment <points> | ame]")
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
    self:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
    self:RegisterUnitEvent("UNIT_AURA", "player")
    self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    self:RegisterEvent("UNIT_SPELLCAST_SENT")
    if not self.noted then
        self.noted, self.db.soulState = true, {} -- un carnet par session
    end
    self:Update()
    self:ScanSoul()
end

function M:OnDisable()
    self:UnregisterAllEvents()
    self.mover:Close()
    self.unlocked, self.sample = false, false
    self.root:Hide()
    self:StopSoul()
end
