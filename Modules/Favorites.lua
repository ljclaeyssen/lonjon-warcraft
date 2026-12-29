-- Favorites.lua : des objets marqués « favoris », protégés de la vente et du désenchantement par erreur.
--
-- Demande de LJ (2026-12-02) : « marquer un item en favoris et bloquer la vente et le désenchant », pour
-- ne pas perdre sa canne à pêche verte ni son équipement JcJ. Un favori est un type d'objet (son numéro),
-- pas un exemplaire. Consigne de LJ : rien qui dépende de Baganator, que ce soit générique. Tout passe donc
-- par le jeu lui-même et vaut pour n'importe quels sacs.
--
-- Marquer : Alt + clic droit sur l'objet, où qu'il soit (sacs, fiche du personnage), ou /ljw favori avec
-- la souris dessus. L'objet marqué est celui que montre l'infobulle du jeu au moment du clic. C'était
-- Alt + clic gauche jusqu'au 2026-12-26 (demande de LJ : « mets-le sur alt clic droit »). J'avais écarté le
-- droit par crainte qu'un clic droit modifié soit quand même pris pour une utilisation, donc une vente chez
-- un marchand. Deux choses en protègent : les boutons de sacs du jeu traitent un clic avec une touche
-- enfoncée comme un clic modifié, pas comme une utilisation (non constaté sur ce client) ; et le geste est
-- pris à l'appui du bouton, alors que le jeu n'agit qu'au relâchement : chez un marchand, l'objet tout juste
-- marqué est donc déjà verrouillé, et celui qu'on démarque le reste jusqu'à la fermeture du marchand.
--
-- Montrer : une ligne dans l'infobulle, et sur l'icône dans les sacs un cadre cyan avec une étoile dans le
-- coin (choix de LJ sur maquette, 2026-12-02 : « cadre et étoile »). Pour rester générique, les boutons de
-- sacs sont retrouvés parmi tous les cadres du jeu à ce qu'ils portent du gabarit du jeu
-- (ContainerFrameItemButtonTemplate, méthode GetBagID) : les sacs d'origine en sont faits, et les addons de
-- sacs en héritent pour que le clic droit marche (constaté dans Baganator, ItemButton.xml). L'étoile est
-- celle des marques de raid du jeu : rien à livrer avec l'addon.
--
-- Protéger :
--   * verrou. Le jeu sait verrouiller un objet (C_Item.LockItem, dont Auctionator se sert sur ce client) :
--     il devient gris et refuse d'être utilisé ou déplacé. Les favoris des sacs sont verrouillés tant qu'un
--     marchand est ouvert, et tant que le sort Désenchanter attend sa cible ; ils sont rendus ensuite. Seuls
--     les verrous posés ici sont retirés ;
--   * rachat. Si un favori part quand même chez le marchand, il est racheté aussitôt ;
--   * le module Camelote ne vend jamais un favori.
-- Rien de cela n'a été vu en jeu au moment de l'écriture : que le verrou refuse bien la vente et le
-- désenchantement reste à constater. /ljw favori etat dit ce que le module a trouvé et fait.
local _, ns = ...

local Style = ns.Style

local M = ns:NewModule("Favorites", {
    items = {},     -- [numéro d'objet] = true
    lock = true,    -- verrouille les favoris chez un marchand et pendant un désenchantement
    buyback = true, -- rachète un favori vendu quand même
    mark = true,    -- cadre et étoile sur l'icône des favoris dans les sacs
})

local DISENCHANT = 13262                -- le sort Désenchanter (numéro repris de DisenchantBuddy, installé ici)
local LAST_BAG = NUM_BAG_SLOTS or 4     -- du sac à dos (0) au dernier sac
local WATCH_EVERY = 0.2                 -- secondes entre deux regards sur le marchand et le sort en attente
local SAME_CLICK = 0.3                  -- un clic vu par deux écoutes ne bascule qu'une fois
local RETRY, MAX_TRIES = 2, 3           -- rachat : secondes entre deux essais, essais par objet et par visite
local CYAN = Style.GOOD
local DISCOVER_EVERY = 2                -- secondes entre deux recherches de nouveaux boutons de sacs
local MARK_EVERY = 0.4                  -- secondes entre deux mises à jour des marques sur les icônes
local SLICE = 2000                      -- cadres du jeu lus par tour, au plus : un passage complet s'étale
local IDLE_EVERY = 2                    -- secondes entre deux regards quand il n'y a rien à suivre
local EDGE, STAR_SIZE = 2, 14           -- épaisseur du cadre, côté de l'étoile
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcons" -- planche des marques de raid ; l'étoile est la première
local STAR_COORDS = { 0, 0.25, 0, 0.25 }

local held = {}      -- [sac * 1000 + emplacement] = true : les verrous que nous avons posés
local baseline = {}  -- [numéro] = exemplaires déjà au rachat à l'ouverture du marchand
local tries = {}     -- [numéro] = { count, at } : essais de rachat de la visite

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function ItemID(link)
    if type(link) ~= "string" or Secret(link) then return nil end
    return tonumber(link:match("item:(%d+)"))
end

local function ItemLabel(id)
    local read = C_Item and C_Item.GetItemInfo or GetItemInfo
    local name, link = read(id)
    return link or name or ("objet n° " .. id)
end

-- Pour les autres modules (Camelote) : cet objet est-il un favori protégé ?
ns.Favorites = {}
function ns.Favorites.Has(id)
    local db = M.db
    return db ~= nil and db.enabled and id ~= nil and not Secret(id) and db.items[id] == true
end

-- Verrou ------------------------------------------------------------------------------------

local function AtMerchant()
    local merchant = _G.MerchantFrame
    return merchant ~= nil and merchant:IsShown()
end

-- Le sort Désenchanter attend-il sa cible ? Si le client ne dit pas quel sort attend, tout sort qui vise
-- un objet compte : mieux vaut un favori qu'on ne peut pas enchanter sur le moment qu'un favori détruit.
local function Disenchanting()
    if not (SpellIsTargeting and SpellIsTargeting()) then return false end
    local current = C_Spell and C_Spell.IsCurrentSpell
    if current then
        local ok, yes = pcall(current, DISENCHANT)
        if ok and not Secret(yes) then return yes and true or false end
    end
    return not SpellCanTargetItem or SpellCanTargetItem() and true or false
end

local function Location(bag, slot)
    local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if C_Item.DoesItemExist(location) then return location end
    return nil
end

-- Verrouille les favoris des sacs. Rend le nombre d'exemplaires tenus.
local function LockAll()
    local count = 0
    for bag = 0, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and ns.Favorites.Has(info.itemID) then
                local location = Location(bag, slot)
                if location then
                    if not C_Item.IsLocked(location) then
                        C_Item.LockItem(location)
                        held[bag * 1000 + slot] = true
                    end
                    if held[bag * 1000 + slot] then count = count + 1 end
                end
            end
        end
    end
    return count
end

-- Rend les verrous que nous avons posés, et seulement ceux-là.
local function UnlockAll()
    for key in pairs(held) do
        local location = Location(math.floor(key / 1000), key % 1000)
        if location and C_Item.IsLocked(location) then C_Item.UnlockItem(location) end
        held[key] = nil
    end
end

-- Met les verrous en accord avec la situation ; appelé à intervalles et sur les événements.
-- Rend vrai tant qu'il y a un risque à suivre (marchand ouvert, désenchantement en attente).
function M:Guard()
    local risk = self.db.lock and (AtMerchant() or Disenchanting())
    if risk then
        local ok, count = pcall(LockAll)
        if ok then self.heldCount = count else self.lastError = tostring(count) end
    elseif next(held) then
        local ok, problem = pcall(UnlockAll)
        if not ok then self.lastError = tostring(problem) end
        self.heldCount = 0
    end
    return risk and true or false
end

-- Rachat ------------------------------------------------------------------------------------

-- Les favoris présents dans la liste de rachat du marchand : exemplaires par numéro, et un rang pour chacun.
local function InBuyback()
    local counts, at = {}, {}
    if not (GetNumBuybackItems and GetBuybackItemLink) then return counts, at end
    for index = 1, GetNumBuybackItems() or 0 do
        local id = ItemID(GetBuybackItemLink(index))
        if ns.Favorites.Has(id) then
            counts[id] = (counts[id] or 0) + 1
            at[id] = index
        end
    end
    return counts, at
end

-- Un favori de plus au rachat qu'à l'ouverture : il vient d'être vendu, on le reprend.
function M:Rescue()
    if not (self.db.buyback and AtMerchant() and BuybackItem) then return end
    local counts, at = InBuyback()
    local now = GetTime()
    for id, count in pairs(counts) do
        local tried = tries[id]
        if count > (baseline[id] or 0) and not (tried and (tried.count >= MAX_TRIES or now < tried.at + RETRY)) then
            tries[id] = { count = (tried and tried.count or 0) + 1, at = now }
            BuybackItem(at[id])
            self.lastRescue = ItemLabel(id)
            ns.Print(("favori : %s était vendu, je le rachète."):format(self.lastRescue))
        end
    end
end

-- Marquer -----------------------------------------------------------------------------------

function M:Toggle(id)
    local now = GetTime()
    if self.lastToggle == id and now < (self.lastToggleAt or 0) + SAME_CLICK then return end
    self.lastToggle, self.lastToggleAt = id, now
    local items = self.db.items
    if items[id] then
        items[id] = nil
        ns.Print(("favori : %s n'est plus protégé."):format(ItemLabel(id)))
    else
        items[id] = true
        ns.Print(("favori : %s est protégé de la vente et du désenchantement."):format(ItemLabel(id)))
    end
    self:Guard()
    self:Marks(true)
end

-- L'objet que montre l'infobulle du jeu, là, maintenant : son numéro, ou rien.
local function Hovered()
    local tip = _G.GameTooltip
    if not (tip and tip:IsShown()) then return nil end
    local ok, _, link = pcall(function()
        if TooltipUtil and TooltipUtil.GetDisplayedItem then return TooltipUtil.GetDisplayedItem(tip) end
        return tip:GetItem()
    end)
    return ok and ItemID(link) or nil
end

-- À l'hôtel des ventes le geste est ignoré : Auctionator y donne déjà un sens à Alt + clic (droit pour
-- acheter, gauche pour mettre en vente, lu dans les réglages de LJ), et il marquerait l'objet au passage.
-- /ljw favori, la souris sur l'objet, y marche toujours.
local function AtAuction()
    local house = _G.AuctionHouseFrame or _G.AuctionFrame
    return house ~= nil and house:IsShown()
end

-- Deux écoutes du même geste, selon ce que le client offre : tout clic de souris (GLOBAL_MOUSE_DOWN) ou, à
-- défaut, les clics modifiés sur un objet (HandleModifiedItemClick). La seconde ne sert que si la première
-- manque : l'une part à l'appui, l'autre au relâchement, et les deux ensemble basculeraient deux fois.
local function OnModifiedItemClick(link)
    if not (M.db and M.db.enabled) or M.clicks or not IsAltKeyDown() or AtAuction() then return end
    if GetMouseButtonClicked and GetMouseButtonClicked() ~= "RightButton" then return end
    local id = ItemID(link)
    if id then M:Toggle(id) end
end

-- Marque sur l'icône --------------------------------------------------------------------------

local buttons = setmetatable({}, { __mode = "k" }) -- [bouton de sac] = true
local marks = setmetatable({}, { __mode = "k" })   -- [bouton de sac] = notre cadre posé dessus

-- Cherche parmi les cadres du jeu ceux qui sont des boutons de sacs. Un cadre interdit ne se lit pas.
-- Le parcours de tous les cadres est lourd (des dizaines de milliers avec les addons de LJ) : refait toutes
-- les deux secondes, c'était le plus gros poste de l'addon (LJ, 2026-12-29 : « l'addon pompe pas mal »).
-- Le jeu range ses cadres à la suite, dans l'ordre de leur création, et n'en détruit pas : après un premier
-- passage complet, on ne lit donc que ceux créés depuis le dernier vu. `whole` : repartir du début, par
-- précaution, aux moments où des sacs s'ouvrent pour la première fois (connexion, marchand, banque).
-- Un passage complet d'une traite prenait encore 18,6 ms, plus d'une image (mesure de LJ par /ljw charge,
-- 2026-12-29) : il est donc étalé, SLICE cadres par tour. Rend le nombre de boutons connus, et vrai s'il
-- reste des cadres à lire.
local cursor, known = nil, 0

-- Un bouton de sac qui apparaît réveille la veille tout de suite (voir le battement, en bas du fichier).
local function Wake()
    M.awake = true
end

local function Discover(whole)
    if whole then cursor = nil end
    local frame = EnumerateFrames(cursor)
    local left = SLICE
    while frame and left > 0 do
        if not buttons[frame] and not (frame.IsForbidden and frame:IsForbidden())
            and type(frame.GetBagID) == "function" and type(frame.GetID) == "function" then
            buttons[frame] = true
            known = known + 1
            if not InCombatLockdown() then pcall(frame.HookScript, frame, "OnShow", Wake) end
        end
        cursor = frame
        frame = EnumerateFrames(frame)
        left = left - 1
    end
    return known, frame ~= nil
end

-- Le numéro de l'objet d'un emplacement, sans créer de table quand le client le permet.
local function ItemAt(bag, slot)
    if C_Container.GetContainerItemID then return C_Container.GetContainerItemID(bag, slot) end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    return info and info.itemID or nil
end

-- Notre marque sur un bouton : un cadre cyan au bord de l'icône, l'étoile à cheval sur le coin haut gauche.
-- C'est un cadre à nous, au-dessus du bouton ; il ne prend pas les clics.
local function NewMark(button)
    local mark = CreateFrame("Frame", nil, button)
    mark:SetPoint("TOPLEFT", button, "TOPLEFT", -1, 1)
    mark:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, -1)
    mark:SetFrameLevel(button:GetFrameLevel() + 6)
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local edge = Style.Fill(mark, "BORDER", CYAN[1], CYAN[2], CYAN[3], 1)
        local flat = side == "TOP" or side == "BOTTOM"
        edge:SetPoint(flat and (side .. "LEFT") or ("TOP" .. side))
        edge:SetPoint(flat and (side .. "RIGHT") or ("BOTTOM" .. side))
        if flat then edge:SetHeight(EDGE) else edge:SetWidth(EDGE) end
    end
    local star = mark:CreateTexture(nil, "OVERLAY")
    star:SetTexture(STAR)
    star:SetTexCoord(STAR_COORDS[1], STAR_COORDS[2], STAR_COORDS[3], STAR_COORDS[4])
    star:SetSize(STAR_SIZE, STAR_SIZE)
    star:SetPoint("CENTER", mark, "TOPLEFT", 3, -3)
    return mark
end

-- Le bouton, visible, montre-t-il un favori, là, maintenant ?
local function ShowsFavorite(button)
    local ok, bag = pcall(button.GetBagID, button)
    local slot = button:GetID()
    if not ok or type(bag) ~= "number" or type(slot) ~= "number" or slot < 1 then return false end
    return ns.Favorites.Has(ItemAt(bag, slot))
end

-- Met chaque marque en accord avec ce que son bouton montre. Une marque ne se crée pas en combat.
-- Rend le nombre de marques montrées, et le nombre de boutons de sacs à l'écran.
local function RefreshMarks(wanted)
    local shown, visible = 0, 0
    for button in pairs(buttons) do
        local seen = button:IsVisible()
        if seen then visible = visible + 1 end
        local show = wanted and seen and ShowsFavorite(button)
        local mark = marks[button]
        if show and not mark and not InCombatLockdown() then
            mark = NewMark(button)
            marks[button] = mark
        end
        if mark then mark:SetShown(show) end
        if show and mark then shown = shown + 1 end
    end
    return shown, visible
end

-- `now` : tout de suite, sans attendre le prochain tour (un objet vient d'être marqué ou libéré).
function M:Marks(now)
    local time = GetTime()
    if self.db.mark and (self.rescan or time >= (self.discoverAt or 0)) then
        local ok, found, more = pcall(Discover, self.rescan)
        self.rescan = false
        -- Passage inachevé : la suite au tour d'après ; sinon, on ne revient que dans deux secondes.
        self.discoverAt = (ok and more) and 0 or time + DISCOVER_EVERY
        self.sweeping = ok and more or false
        if ok then self.buttonCount = found else self.lastError = tostring(found) end
    end
    if not now and time < (self.marksAt or 0) then return end
    self.marksAt = time + MARK_EVERY
    local ok, shown, visible = pcall(RefreshMarks, self.db.mark)
    if ok then self.markCount, self.visibleCount = shown, visible else self.lastError = tostring(shown) end
end

-- La veille. Demande de LJ (2026-12-29) : « pourquoi favoris tourne même quand le sac est fermé ? ».
-- Elle n'a rien à suivre tant qu'aucun bouton de sac n'est à l'écran et qu'il n'y a ni marchand ni
-- désenchantement : elle dort alors, avec un seul regard toutes les deux secondes (les boutons d'un addon
-- de sacs naissent sans prévenir, il faut bien les trouver). Elle se réveille tout de suite quand un bouton
-- connu apparaît (Wake), sur un événement de sacs ou de marchand, et reste éveillée tant que des sacs sont
-- ouverts, qu'un risque dure ou qu'un passage complet est en cours.
function M:Watch()
    local now = GetTime()
    if not self.awake and now < (self.lookAt or 0) then return end
    self.lookAt = now + IDLE_EVERY
    local risk = self:Guard()
    self:Marks()
    self.awake = risk or self.sweeping == true or (self.db.mark and (self.visibleCount or 0) > 0) or false
end

-- Infobulle -----------------------------------------------------------------------------------

local function OnTooltipItem(tooltip, data)
    if not (M.db and M.db.enabled) or type(data) ~= "table" then return end
    if ns.Favorites.Has(data.id) then
        tooltip:AddLine("Favori : protégé de la vente et du désenchantement", CYAN[1], CYAN[2], CYAN[3])
    end
end

-- Événements ---------------------------------------------------------------------------------

function M:OnEvent(event, button)
    if event == "GLOBAL_MOUSE_DOWN" then
        if button ~= "RightButton" or not IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() then return end
        if AtAuction() then return end
        local id = Hovered()
        if id then self:Toggle(id) end
        return
    elseif event == "PLAYER_ENTERING_WORLD" or event == "BANKFRAME_OPENED" then
        self.rescan, self.awake = true, true -- des sacs peuvent s'ouvrir pour la première fois : un passage complet
        return
    elseif event == "MERCHANT_SHOW" then
        self.rescan = true
        wipe(tries)
        local ok, counts = pcall(InBuyback)
        baseline = ok and counts or {}
    elseif event == "MERCHANT_UPDATE" or event == "BAG_UPDATE_DELAYED" then
        local ok, problem = pcall(self.Rescue, self)
        if not ok then self.lastError = tostring(problem) end
    end
    self:Guard()
    self.awake = true -- un tour de veille, qui se rendort s'il n'y a rien à suivre
end

-- Commande ----------------------------------------------------------------------------------

function M:List()
    local labels = {}
    for id in pairs(self.db.items) do labels[#labels + 1] = ItemLabel(id) end
    table.sort(labels)
    if #labels == 0 then
        return ns.Print("favoris : aucun. Alt + clic droit sur un objet, ou /ljw favori avec la souris dessus.")
    end
    ns.Print(("favoris : %d objet%s protégé%s."):format(#labels, #labels > 1 and "s" or "", #labels > 1 and "s" or ""))
    for _, label in ipairs(labels) do print("  " .. label) end
end

function M:Status()
    self:List()
    print(("  verrou chez le marchand et pendant un désenchantement : %s ; %d exemplaire(s) tenu(s) en ce moment"):format(
        self.db.lock and "en place" or "coupé", self.heldCount or 0))
    print(("  cadre et étoile sur l'icône : %s ; %d bouton(s) de sacs trouvé(s), %d marqué(s) en ce moment"):format(
        self.db.mark and "affichés" or "masqués", self.buttonCount or 0, self.markCount or 0))
    print(("  rachat d'un favori vendu : %s ; dernier rachat : %s"):format(self.db.buyback and "en place" or "coupé",
        self.lastRescue or "aucun depuis le chargement"))
    print("  veille : " .. (self.awake and "éveillée (sacs ouverts, marchand, désenchantement ou passage en cours)"
        or "en sommeil, un regard toutes les deux secondes"))
    print(("  geste Alt + clic droit (ignoré à l'hôtel des ventes) : %s"):format(self.clicks and "tous les clics écoutés"
        or (self.hooked and "clics modifiés sur un objet seulement" or "PAS écouté, reste /ljw favori")))
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(DISENCHANT)
    print(("  sort surveillé : %s ; le client dit quel sort attend sa cible : %s"):format(name or "INCONNU (n° " .. DISENCHANT .. ")",
        C_Spell and C_Spell.IsCurrentSpell and "oui" or "non, tout sort visant un objet verrouille"))
    if self.lastError then print("  dernière erreur : " .. self.lastError) end
end

-- /ljw favori        : bascule l'objet sous la souris ; sans objet sous la souris, la liste.
-- /ljw favori liste  : la liste des favoris.
-- /ljw favori marque : affiche ou non le cadre et l'étoile sur l'icône dans les sacs.
-- /ljw favori verrou : pose ou non le verrou chez le marchand et pendant un désenchantement.
-- /ljw favori rachat : rachète ou non un favori vendu quand même.
-- /ljw favori etat   : la liste, et ce que le module a trouvé et fait.
function M:Command(arg)
    if arg == "" then
        local id = Hovered()
        if id then return self:Toggle(id) end
        return self:List()
    elseif arg == "liste" then
        return self:List()
    elseif arg == "etat" then
        return self:Status()
    elseif arg == "verrou" then
        self.db.lock = not self.db.lock
        self:Guard()
        return ns.Print("favoris : verrou chez le marchand et pendant un désenchantement " .. (self.db.lock and "en place." or "coupé."))
    elseif arg == "marque" then
        self.db.mark = not self.db.mark
        self.rescan = true
        self:Marks(true)
        return ns.Print("favoris : cadre et étoile sur l'icône " .. (self.db.mark and "affichés." or "masqués."))
    elseif arg == "rachat" then
        self.db.buyback = not self.db.buyback
        return ns.Print("favoris : un favori vendu quand même est " .. (self.db.buyback and "racheté aussitôt." or "laissé au marchand."))
    end
    ns.Print("favoris : /ljw favori [liste | marque | verrou | rachat | etat] ; sans rien, bascule l'objet sous la souris.")
end

M.commands = { favori = M.Command, favoris = M.Command }

-- Cycle de vie ----------------------------------------------------------------------------

-- Les crochets ne se retirent pas : coupé, le module les ignore simplement.
function M:OnEnable()
    if not self.setup then
        self.setup = true
        if type(HandleModifiedItemClick) == "function" then
            hooksecurefunc("HandleModifiedItemClick", OnModifiedItemClick)
            self.hooked = true
        end
        if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnTooltipItem)
        end
    end
    self.clicks = self:RegisterEvent("GLOBAL_MOUSE_DOWN")
    self:RegisterEvent("MERCHANT_SHOW")
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("BANKFRAME_OPENED")
    self:RegisterEvent("MERCHANT_CLOSED")
    self:RegisterEvent("MERCHANT_UPDATE")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    self:RegisterEvent("CURRENT_SPELL_CAST_CHANGED")
    if not self.watch then
        self.watch = ns.Ticker("Favorites : battement WATCH_EVERY", WATCH_EVERY, function()
            if M.db.enabled then M:Watch() end
        end)
    end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.watch then
        self.watch:Cancel()
        self.watch = nil
    end
    pcall(UnlockAll)
    pcall(RefreshMarks, false)
    self.heldCount, self.markCount = 0, 0
end
