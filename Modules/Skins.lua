-- Skins.lua : rhabillage des fenêtres du jeu au style de lonjon-warcraft, en les gardant telles quelles
-- (LJ ne veut pas de fenêtres de remplacement : celle de NaowhForever plantait en combat et bloquait
-- les liens de métier des autres joueurs).
--
-- Un rhabillage a besoin du nom exact de chaque pièce d'une fenêtre (cadres, fonds, textes), et il
-- n'y a ni source ni documentation de l'interface de ce client. D'où l'outil de relevé en bas de ce
-- fichier : /ljw releve parcourt la fenêtre ouverte et note sa structure dans les réglages
-- sauvegardés, que l'on relit sur le disque après un /reload.
--
-- Fenêtre de métier (ProfessionsFrame), d'après le relevé du 2026-11-28 et la maquette validée par LJ.
-- Principe : on ne déplace ni ne remplace rien d'actif. Les décors du jeu sont rendus transparents
-- (SetAlpha(0) : le jeu change leurs images selon le métier, pas leur transparence), nos fonds et nos
-- traits sont ajoutés derrière, et les textes passent en Oxanium. Chaque étape est sous pcall et
-- notée : si une pièce a changé de nom, le reste s'applique quand même et /ljw skins dit laquelle.
-- Un rhabillage ne se défait pas à chaud : après /ljw skins off, il faut un /reload.
local ADDON, ns = ...

local Style, Market = ns.Style, ns.Market
local Fill = Style.Fill

local M = ns:NewModule("Skins", {})

-- L'accent : l'or avec les cadres peints, le cyan d'avant sans eux (Style.ACCENT).
local ACCENT, NEUTRAL, PANEL = Style.ACCENT, Style.NEUTRAL, Style.PANEL
local GREY = { 0.56, 0.6, 0.63 }
local GREEN, RED = { 0.3, 0.95, 0.45 }, { 1, 0.33, 0.33 }
local GREY_CODE = "|cff8f9aa1"
local LINE_ALPHA = 0.14 -- traits et bordures discrets
local REFRESH_DELAY = 0

-- Outils ----------------------------------------------------------------------------------

local journal, journalOrder = {}, {} -- [étape] = true, ou le message d'erreur

local function Step(name, action, ...)
    local ok, problem = pcall(action, ...)
    if journal[name] == nil then journalOrder[#journalOrder + 1] = name end
    journal[name] = ok or tostring(problem)
end

local function Hide(region)
    if region and region.SetAlpha then region:SetAlpha(0) end
end

-- Rend transparentes les images d'un cadre ; `keep(region)` peut en épargner.
local function HideTextures(frame, keep)
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:GetObjectType() == "Texture" and not (keep and keep(region)) then region:SetAlpha(0) end
    end
end

local function Font(text, bold, size, color)
    if not text then return end
    text:SetFont(bold and Style.BOLD or Style.REGULAR, size, "")
    if color then text:SetTextColor(color[1], color[2], color[3]) end
end

-- Un filet d'un pixel autour d'un cadre.
local function Border(frame, color, alpha)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local edge = Fill(frame, "OVERLAY", color[1], color[2], color[3], alpha)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
    end
end

local function Plain(text)
    return (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
end

-- Fenêtre de métier : le cadre peint ----------------------------------------------------------
-- Nouvelle direction artistique (2026-12-30). Choix de LJ, un à un avant de générer : un seul cadre pour
-- tous les métiers, « mais j'aimerais sur les grands contours un clin d'œil à chaque métier (même la joa
-- et la calligraphie, même s'ils sont pas encore sur Forever) » ; les clins d'œil répartis comme sur le
-- schéma (quatre par côté, six en bas) ; la matière : un établi d'artisan (bois sombre, fer forgé,
-- laiton). Vu en jeu le jour même (capture de LJ) : le côté droit est celui des onglets de métier du jeu,
-- qui recouvraient les quatre cartouches posés là, dont celui du métier ouvert. Ils sont donc répartis sur
-- le côté gauche (cinq) et le bas (neuf), plus gros et moins assombris qu'au premier jet. Le cadre vient de Style.Dress (« trade », découpé par tasks/barres/outils/fenetre_commune.py) ;
-- comme il s'étire avec la fenêtre, les clins d'œil sont des pièces à part, quatorze cartouches
-- (Textures/windows/trade/nods.tga, tasks/barres/outils/cartouches.py) que l'on répartit le long des
-- bords. Celui du métier ouvert s'allume, et l'icône du métier vient dans l'anneau du coin.

local WINDOW_ART = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\windows\\"
local DISC = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\crafts\\disc.tga"
-- Les lignes de compétence, dans l'ordre de la planche de cartouches : alchimie, forge, enchantement,
-- ingénierie, travail du cuir, couture, joaillerie ; calligraphie, herboristerie, minage, dépeçage,
-- cuisine, secourisme, pêche.
local NODS = { 171, 164, 333, 202, 165, 197, 755, 773, 182, 186, 393, 185, 129, 356 }
local NOD_COLUMNS, NOD_CELL, NOD_SHEET_W, NOD_SHEET_H = 7, 64, 512, 128
-- La barre de titre peinte descend jusque-là sous le haut de la fenêtre. 23 au premier jet : sur la
-- capture de LJ le titre du jeu tombait 4 unités sous le milieu de la barre (« le label et la croix
-- qui louchent »). C'est la barre qui descend : on ne déplace pas le titre du jeu.
local TRADE_UNDER = 27
local CROSS_DROP = 2     -- la croix, sous le centre du bouton du jeu : 5 sans le cadre peint
local NOD, NOD_LIT = 34, 44 -- taille d'un cartouche, et de celui du métier ouvert
local NOD_DIM = 0.85     -- les autres sont assombris d'autant
local NOD_LEFT = 5       -- cartouches sur le côté gauche ; les autres en bas
local NOD_FIRST, NOD_LAST = 50, 70 -- à gauche : du bas de la barre au premier, du dernier au bas de la fenêtre
local NOD_INSET = 70     -- en bas : du coin de la fenêtre au premier et au dernier

-- Répartit les cartouches autour de la fenêtre : le côté gauche de haut en bas, puis le bas de gauche
-- à droite. Rien à droite : c'est la place des onglets de métier du jeu. Appelé quand le cadre change
-- de taille.
local function PlaceNods(chrome, chromeWidth, chromeHeight)
    if issecretvalue and (issecretvalue(chromeWidth) or issecretvalue(chromeHeight)) then return end
    if chromeWidth < 100 or chromeHeight < 100 then return end -- pas encore mis en page
    local kind, frame = chrome.kind, chrome.window
    local width = chromeWidth - kind.left - kind.right
    local height = chromeHeight - chrome.rise - kind.bottom
    local side = kind.edgeRight[1] - kind.into -- l'épaisseur du bord de bois
    local first, last = TRADE_UNDER + NOD_FIRST, height - NOD_LAST
    local below = #chrome.nods - NOD_LEFT
    for index, nod in ipairs(chrome.nods) do
        local x, y
        if index <= NOD_LEFT then
            x, y = -side / 2, first + (index - 1) * (last - first) / (NOD_LEFT - 1)
        else
            x, y = NOD_INSET + (index - NOD_LEFT - 1) * (width - 2 * NOD_INSET) / (below - 1), height + kind.bottom / 2
        end
        nod:ClearAllPoints()
        nod:SetPoint("CENTER", frame, "TOPLEFT", x, -y)
    end
end

-- Les onglets de métier du jeu, accrochés au bord droit de la fenêtre.
local TAB_KEYS = { "ProfessionsOverviewTab", "Professions1Tab", "Professions2Tab", "Professions3Tab",
    "Professions4Tab", "Professions5Tab", "Professions6Tab", "Professions7Tab" }
local TAB_TILE = 4   -- débord de la tuile sombre d'un onglet autour de son image (voir SkinTab)
local TAB_ROOM = 5   -- jour laissé entre les onglets et le bois, en haut et en bas
local CAP = 3        -- hauteur de la ferrure qui ferme un bout de bois coupé
local IRON, BRASS = { 0.17, 0.17, 0.18 }, { 0.78, 0.62, 0.3 }

local function Readable(value)
    return value ~= nil and not (issecretvalue and issecretvalue(value))
end

-- Perce le bord droit du cadre peint devant les onglets (LJ, sur sa capture où ils chevauchaient le
-- bois : « tu peux pas percer le cadre là où il y a les onglets ? »). Le bord droit devient deux
-- tronçons, au-dessus et au-dessous des onglets montrés, chacun fermé par une petite ferrure. Si la
-- place des onglets ne peut pas être lue, le bord reste d'un seul tenant.
local function PierceForTabs(frame)
    local chrome = M.chrome
    if not (chrome and chrome.edges) then return end
    local kind, upper, corners = chrome.kind, chrome.edges.right, chrome.corners
    if not chrome.lower then
        local lower = chrome:CreateTexture(nil, "ARTWORK", nil, 1)
        lower:SetTexture(chrome.dir .. "right.tga")
        lower:SetWidth(kind.edgeRight[1])
        lower:SetTexCoord(0, kind.edgeRight[2], 0, 1)
        chrome.lower = lower
        chrome.caps = {}
        for index = 1, 2 do
            local cap = chrome:CreateTexture(nil, "ARTWORK", nil, 3)
            cap:SetColorTexture(IRON[1], IRON[2], IRON[3], 1)
            local line = chrome:CreateTexture(nil, "ARTWORK", nil, 4)
            line:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 1)
            line:SetHeight(1)
            chrome.caps[index] = { cap = cap, line = line }
        end
    end
    local lower, caps = chrome.lower, chrome.caps
    local top, high, low = frame:GetTop(), nil, nil
    if Readable(top) then
        for _, key in ipairs(TAB_KEYS) do
            local tab = frame[key]
            local icon = tab and tab:IsShown() and tab.Icon
            if icon then
                local iconTop, iconBottom = icon:GetTop(), icon:GetBottom()
                if Readable(iconTop) and Readable(iconBottom) then
                    high = high and math.max(high, iconTop) or iconTop
                    low = low and math.min(low, iconBottom) or iconBottom
                end
            end
        end
    end
    upper:ClearAllPoints()
    upper:SetPoint("TOPRIGHT", corners.tr, "BOTTOMRIGHT", 0, chrome.seam)
    if not high then
        upper:SetPoint("BOTTOMRIGHT", corners.br, "TOPRIGHT", 0, -chrome.seam)
        upper:Show()
        lower:Hide()
        for _, each in ipairs(caps) do
            each.cap:Hide()
            each.line:Hide()
        end
        return
    end
    -- Du haut de la fenêtre au début du jour, puis à sa fin.
    local from = top - high - TAB_TILE - TAB_ROOM
    local to = top - low + TAB_TILE + TAB_ROOM
    local width = kind.edgeRight[1] - kind.into -- la largeur du bois, sans sa frange
    -- Le tronçon du haut n'existe que s'il reste du bois entre l'équerre et les onglets.
    local cornerEnd = corners.tr:GetHeight() - chrome.rise
    local above = from - cornerEnd > CAP + 2
    upper:SetShown(above)
    if above then upper:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", kind.right, -from) end
    lower:ClearAllPoints()
    lower:SetPoint("TOPRIGHT", frame, "TOPRIGHT", kind.right, -to)
    lower:SetPoint("BOTTOMRIGHT", corners.br, "TOPRIGHT", 0, -chrome.seam)
    lower:Show()
    -- Les ferrures : sous le tronçon du haut, sur celui du bas.
    local function Cap(each, shown, y, lineAbove)
        each.cap:SetShown(shown)
        each.line:SetShown(shown)
        if not shown then return end
        each.cap:ClearAllPoints()
        each.cap:SetPoint("TOPRIGHT", frame, "TOPRIGHT", kind.right, -y)
        each.cap:SetSize(width, CAP)
        each.line:ClearAllPoints()
        each.line:SetPoint(lineAbove and "BOTTOMLEFT" or "TOPLEFT", each.cap, lineAbove and "TOPLEFT" or "BOTTOMLEFT", 0, 0)
        each.line:SetPoint(lineAbove and "BOTTOMRIGHT" or "TOPRIGHT", each.cap, lineAbove and "TOPRIGHT" or "BOTTOMRIGHT", 0, 0)
    end
    Cap(caps[1], above, from - CAP, false)
    Cap(caps[2], true, to, true)
end

-- Le métier ouvert : son rang dans NODS (ou nil), et sa ligne de compétence.
local function OpenTrade()
    local ok, info = pcall(function() return C_TradeSkillUI.GetBaseProfessionInfo() end)
    if not ok or type(info) ~= "table" then return nil, nil end
    for index, line in ipairs(NODS) do
        if line == info.professionID or line == info.parentProfessionID then return index, line end
    end
    return nil, info.professionID
end

-- Allume le cartouche du métier ouvert et met son icône dans l'anneau ; sur la vue d'ensemble, aucun.
local function RefreshChrome(frame)
    local chrome = M.chrome
    if not chrome then return end
    local book = frame.BookPage
    local lit, line
    if not (book and book:IsShown()) then lit, line = OpenTrade() end
    for index, nod in ipairs(chrome.nods) do
        local on = index == lit
        local size, shade = on and NOD_LIT or NOD, on and 1 or NOD_DIM
        nod:SetSize(size, size)
        nod:SetVertexColor(shade, shade, shade)
    end
    chrome.glow:SetShown(lit ~= nil)
    if lit then
        chrome.glow:ClearAllPoints()
        chrome.glow:SetPoint("CENTER", chrome.nods[lit], "CENTER", 0, 0)
    end
    if chrome.emblem then
        local icon
        if line and C_TradeSkillUI.GetTradeSkillTexture then
            local ok, texture = pcall(C_TradeSkillUI.GetTradeSkillTexture, line)
            if ok then icon = texture end
        end
        if not icon and line then
            -- À défaut : l'image que le jeu a mise dans le portrait de la fenêtre, que l'on a rendu transparent.
            local portrait = frame.PortraitContainer and frame.PortraitContainer.portrait
            local ok, texture = pcall(function() return portrait:GetTexture() end)
            if ok then icon = texture end
        end
        chrome.emblem:SetShown(icon ~= nil)
        if icon then chrome.emblem:SetTexture(icon) end
    end
end

local function PaintChrome(frame)
    local kind = ns.Windows and ns.Windows.trade
    if not kind then return end
    -- Au niveau de la bordure du jeu, sous son titre et sa croix.
    local level = frame.NineSlice and frame.NineSlice.GetFrameLevel and frame.NineSlice:GetFrameLevel() or nil
    local chrome = Style.Dress(frame, "trade", kind.top - TRADE_UNDER, level)
    if not chrome then return end
    M.partial = chrome -- pour le cacher si la suite échoue
    chrome.window = frame
    if kind.ring then
        local emblem = chrome:CreateTexture(nil, "BACKGROUND")
        emblem:SetSize(kind.ring[3] + 2, kind.ring[3] + 2)
        emblem:SetPoint("CENTER", chrome, "TOPLEFT", kind.ring[1], -kind.ring[2])
        emblem:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local mask = chrome:CreateMaskTexture()
        mask:SetTexture(DISC, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(emblem)
        emblem:AddMaskTexture(mask)
        emblem:Hide()
        chrome.emblem = emblem
    end
    chrome.glow = chrome:CreateTexture(nil, "ARTWORK", nil, 7)
    chrome.glow:SetTexture(WINDOW_ART .. "glow.tga")
    chrome.glow:SetBlendMode("ADD")
    chrome.glow:SetVertexColor(Style.GOLD[1], Style.GOLD[2], Style.GOLD[3], 0.75)
    chrome.glow:SetSize(2 * NOD_LIT, 2 * NOD_LIT)
    chrome.glow:Hide()
    chrome.nods = {}
    for index = 1, #NODS do
        local nod = chrome:CreateTexture(nil, "OVERLAY")
        nod:SetTexture(WINDOW_ART .. "trade\\nods.tga")
        local column, row = (index - 1) % NOD_COLUMNS, math.floor((index - 1) / NOD_COLUMNS)
        nod:SetTexCoord(column * NOD_CELL / NOD_SHEET_W, (column + 1) * NOD_CELL / NOD_SHEET_W,
            row * NOD_CELL / NOD_SHEET_H, (row + 1) * NOD_CELL / NOD_SHEET_H)
        nod:SetSize(NOD, NOD)
        chrome.nods[index] = nod
    end
    chrome:SetScript("OnSizeChanged", PlaceNods)
    PlaceNods(chrome, chrome:GetWidth(), chrome:GetHeight())
    M.chrome, M.partial = chrome, nil
end

-- Fenêtre de métier : pièces fixes --------------------------------------------------------

local function SkinChrome(frame)
    Hide(frame.NineSlice)
    Hide(frame.Bg)
    Hide(frame.TopTileStreaks)
    Hide(frame.PortraitContainer)
    local title = frame.TitleContainer and frame.TitleContainer.TitleText
    if M.chrome then return Font(title, true, 15, Style.GOLD) end
    if M.partial then M.partial:Hide() end -- un cadre peint resté en plan : l'aspect d'avant prend sa place
    Fill(frame, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.96):SetAllPoints()
    local accent = Fill(frame, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)
    Font(title, true, 16, NEUTRAL)
end

local function SkinClose(frame)
    local close = frame.CloseButton
    HideTextures(close)
    local rest = M.chrome and Style.GOLD or NEUTRAL
    local over = M.chrome and Style.WHITE_TEXT or ACCENT
    local cross = Style.Label(close, true, 18, "CENTER")
    cross:SetPoint("CENTER", close, "CENTER", -3, M.chrome and -CROSS_DROP or -5)
    cross:SetText("×")
    cross:SetTextColor(rest[1], rest[2], rest[3])
    close:HookScript("OnEnter", function() cross:SetTextColor(over[1], over[2], over[3]) end)
    close:HookScript("OnLeave", function() cross:SetTextColor(rest[1], rest[2], rest[3]) end)
end

-- Le fond de la page de fabrication n'a pas de nom : on le reconnaît à son image.
local function SkinPage(page)
    HideTextures(page, function(region)
        local atlas = region:GetAtlas()
        return not (type(atlas) == "string" and atlas:lower():find("background", 1, true))
    end)
end

-- La barre de niveau du métier (page.RankBar) n'est pas rhabillée : LJ la trouve belle telle quelle
-- (2026-11-28). Un trait fin cyan avait été essayé à sa place.

local function SkinList(list)
    Hide(list.Background)
    Hide(list.BackgroundNineSlice)

    local search = list.SearchBox
    Hide(search.Left)
    Hide(search.Right)
    Hide(search.Middle)
    local under = Fill(search, "BACKGROUND", 1, 1, 1, LINE_ALPHA)
    under:SetPoint("BOTTOMLEFT")
    under:SetPoint("BOTTOMRIGHT")
    under:SetHeight(1)
    search:SetFont(Style.REGULAR, 12, "")
    Font(search.Instructions, false, 12)

    local filter = list.FilterDropdown
    Hide(filter.Background)
    Border(filter, { 1, 1, 1 }, LINE_ALPHA)
    Font(filter.Text, false, 12, GREY)

    local bar = list.ScrollBar
    HideTextures(bar.Track)
    HideTextures(bar.Track.Thumb)
    Fill(bar.Track.Thumb, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 0.8):SetAllPoints()
    Fill(bar.Track, "BACKGROUND", 1, 1, 1, 0.06):SetAllPoints()
    HideTextures(bar.Back)
    HideTextures(bar.Forward)
end

local function SkinForm(form)
    Hide(form.Background)
    Hide(form.NineSlice)
    -- Le cadre à coins ouvragés autour du détail n'a pas de nom : on le reconnaît à son image.
    HideTextures(form, function(region) return region:GetAtlas() ~= "common-insideframe" end)
    Font(form.OutputText, true, 16)
    Font(form.OutputSubText, false, 12)
    Font(form.Description, false, 12)
    Font(form.RequiredTools, false, 11)
    Font(form.Cooldown, false, 11)
    Font(form.Reagents and form.Reagents.Label, false, 11, GREY)
    Font(form.OptionalReagents and form.OptionalReagents.Label, false, 11, GREY)
    Font(form.TrackRecipeCheckbox and form.TrackRecipeCheckbox.Text, false, 11)

    -- L'image de l'objet : carrée, avec un filet, au lieu du médaillon rond.
    local icon = form.OutputIcon
    Hide(icon.IconBorder)
    if icon.Icon and icon.CircleMask then pcall(icon.Icon.RemoveMaskTexture, icon.Icon, icon.CircleMask) end
    icon.Icon:ClearAllPoints()
    icon.Icon:SetAllPoints(icon)
    icon.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    Border(icon, { 1, 1, 1 }, 0.25)
end

-- Polices des boutons, selon leur état : le jeu les applique lui-même quand il active, survole ou
-- grise un bouton. C'est aussi lui qui recolore le texte d'un bouton à chaque changement d'état : un
-- simple SetTextColor ne tient pas (les catégories de la liste restaient dorées), il faut passer par là.
local fontSets = {}
local function FontSet(name, size)
    if fontSets[name] then return fontSets[name] end
    local set = {}
    for state, color in pairs({ Normal = ACCENT, Highlight = NEUTRAL, Disabled = { 0.36, 0.4, 0.43 } }) do
        local font = CreateFont("LJWSkin" .. name .. state)
        font:SetFont(Style.REGULAR, size, "")
        font:SetTextColor(color[1], color[2], color[3])
        set[state] = font
    end
    fontSets[name] = set
    return set
end

local function ButtonFonts()
    return FontSet("Button", 13)
end

local function SkinButton(button)
    HideTextures(button)
    Border(button, ACCENT, 0.9)
    Fill(button, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.12):SetAllPoints()
    local fonts = ButtonFonts()
    button:SetNormalFontObject(fonts.Normal)
    button:SetHighlightFontObject(fonts.Highlight)
    button:SetDisabledFontObject(fonts.Disabled)
end

local function SkinQuantity(box)
    HideTextures(box, function(region) return (region:GetWidth() or 0) <= 2 end) -- on garde le curseur de saisie
    Border(box, { 1, 1, 1 }, LINE_ALPHA)
    box:SetFont(Style.REGULAR, 13, "")
end

-- Onglets de métiers, sur le côté : image carrée sur fond sombre, trait cyan sur l'onglet actif.
local function SkinTab(tab)
    Hide(tab.Background)
    Hide(tab.TabGlow)
    local icon = tab.Icon
    if tab.Mask then pcall(icon.RemoveMaskTexture, icon, tab.Mask) end
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetSize(34, 34)
    local back = Fill(tab, "BACKGROUND", PANEL[1], PANEL[2], PANEL[3], 0.96)
    back:SetPoint("TOPLEFT", icon, "TOPLEFT", -4, 4)
    back:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 4, -4)
    local selected = tab.SelectedTexture
    selected:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    selected:ClearAllPoints()
    selected:SetPoint("TOPLEFT", back, "TOPLEFT", 0, 0)
    selected:SetPoint("BOTTOMLEFT", back, "BOTTOMLEFT", 0, 0)
    selected:SetWidth(2)
    local hover = tab.HighlightTexture
    hover:SetColorTexture(1, 1, 1, 0.1)
    hover:ClearAllPoints()
    hover:SetAllPoints(back)
end

-- Vue d'ensemble des métiers (premier onglet) ------------------------------------------------
-- Une carte par métier : son fond illustré laisse la place à un aplat discret au filet fin, ses
-- textes passent en Oxanium et les images des sorts deviennent carrées. La barre de niveau de chaque
-- métier et le bouton pour l'oublier restent ceux du jeu (LJ aime la barre telle quelle).
-- Le jeu réécrit ces cartes à chaque mise à jour de la page : polices et couleurs sont donc reposées
-- à chaque fois, le reste une seule fois par carte.

local BOOK_CARDS = { "PrimaryProfession1", "PrimaryProfession2", "SecondaryProfession1", "SecondaryProfession2",
    "SecondaryProfession3" }

local function SkinCard(card)
    if not card.ljwSkin then
        card.ljwSkin = true
        Hide(card.Background)
        Fill(card, "BACKGROUND", 1, 1, 1, 0.035):SetAllPoints()
        Border(card, { 1, 1, 1 }, 0.1)
    end
    Font(card.ProfessionName, true, 14, NEUTRAL)
    Font(card.specialization, false, 12, ACCENT)
    Font(card.missingHeader, true, 13, GREY)
    Font(card.missingText, false, 12, GREY)
    for _, button in ipairs({ card:GetChildren() }) do
        if button.IconTexture and button.spellString then -- un bouton de sort du métier
            if not button.ljwSkin then
                button.ljwSkin = true
                Hide(button.IconBorder)
                if button.OutlineMask then pcall(button.IconTexture.RemoveMaskTexture, button.IconTexture, button.OutlineMask) end
                button.IconTexture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                Border(button, { 1, 1, 1 }, 0.25)
            end
            Font(button.spellString, false, 12, NEUTRAL)
            Font(button.subSpellString, false, 11, GREY)
        end
    end
end

local function RefreshBook(book)
    local content = book.ProfessionsContentFrame or book
    for _, key in ipairs(BOOK_CARDS) do
        if content[key] then SkinCard(content[key]) end
    end
end

-- Fenêtre de métier : largeur et position ---------------------------------------------------

local EXTRA_WIDTH = 80 -- largeur ajoutée à la fenêtre, donnée tout entière à la liste de recettes
local nativeWidth      -- largeur d'origine de la fenêtre, relevée une fois avant d'y toucher
local base             -- mesures d'origine de la page de métier, relevées une fois avant d'y toucher
local cardWidth = {}   -- largeur d'origine de chaque carte de la vue d'ensemble

local function Locked(frame)
    return InCombatLockdown() and frame:IsProtected()
end

local function Differs(a, b)
    return math.abs(a - b) > 0.5
end

local function NativeWidth(frame)
    if not nativeWidth then
        local width = frame:GetWidth()
        if width < 600 or width > 800 then return nil end -- pas encore à sa taille : on réessaiera
        nativeWidth = width
    end
    return nativeWidth
end

-- La vue d'ensemble prend la même largeur que les pages de métier, pour que la fenêtre ne change pas
-- de taille en passant de l'une aux autres. Les deux cartes du haut prennent toute la largeur ajoutée,
-- les trois du bas se la partagent ; barres de niveau et boutons d'oubli sont accrochés à droite ou
-- au milieu de leur carte : ils suivent.
local function WidenBook(frame, book)
    if Locked(frame) then return end
    local width = NativeWidth(frame)
    if not width then return end
    local want = width + EXTRA_WIDTH
    if Differs(frame:GetWidth(), want) then frame:SetWidth(want) end
    if Differs(book:GetWidth(), want) then book:SetWidth(want) end
    local content = book.ProfessionsContentFrame
    if not content then return end
    if Differs(content:GetWidth(), want) then content:SetWidth(want) end
    for _, key in ipairs(BOOK_CARDS) do
        local card = content[key]
        if card then
            if not cardWidth[key] and card:GetWidth() > 100 then cardWidth[key] = card:GetWidth() end
            local target = cardWidth[key] and cardWidth[key] + (key:find("^Primary") and EXTRA_WIDTH or EXTRA_WIDTH / 3)
            if target and Differs(card:GetWidth(), target) then card:SetWidth(target) end
        end
    end
end

-- Élargit la fenêtre et sa liste. Le détail est accroché au bord droit de la liste et les boutons au
-- bord droit de la page : ils suivent. Rappelé à chaque rafraîchissement, car le jeu peut remettre sa
-- largeur en changeant d'onglet ; sans effet quand tout est déjà à la bonne taille.
local function Widen(frame, page)
    if Locked(frame) then return end
    local list = page.RecipeList
    if not base then
        local width = NativeWidth(frame)
        if not width then return end
        -- La vue d'ensemble a pu élargir la fenêtre avant ce premier relevé : il se fait à la largeur d'origine.
        if Differs(frame:GetWidth(), width) then frame:SetWidth(width) end
        local point, relativeTo, relativePoint, x, y = page.RankBar:GetPoint(1)
        base = { frame = width, list = list:GetWidth(), search = list.SearchBox:GetWidth(),
            box = list.ScrollBox:GetWidth(), rank = { point, relativeTo, relativePoint, x, y } }
    end
    local want = base.frame + EXTRA_WIDTH
    if Differs(frame:GetWidth(), want) then frame:SetWidth(want) end
    if Differs(page:GetWidth(), want) then page:SetWidth(want) end
    if Differs(list:GetWidth(), base.list + EXTRA_WIDTH) then list:SetWidth(base.list + EXTRA_WIDTH) end
    if Differs(list.SearchBox:GetWidth(), base.search + EXTRA_WIDTH) then list.SearchBox:SetWidth(base.search + EXTRA_WIDTH) end
    if Differs(list.ScrollBox:GetWidth(), base.box + EXTRA_WIDTH) then list.ScrollBox:SetWidth(base.box + EXTRA_WIDTH) end
    local rank = base.rank -- la barre de niveau reste au milieu
    if rank[1] and rank[4] then page.RankBar:SetPoint(rank[1], rank[2], rank[3], rank[4] + EXTRA_WIDTH / 2, rank[5]) end
end

-- Remet la fenêtre là où LJ l'a laissée. Le jeu la replace lui-même à chaque ouverture : c'est
-- rappelé juste après.
local function RestorePlace(frame)
    local place = M.db.professionPlace
    if not place or Locked(frame) then return end
    frame:ClearAllPoints()
    frame:SetPoint(place.point, UIParent, place.relativePoint, place.x, place.y)
end

-- La fenêtre se glisse par son bandeau du haut : une poignée invisible, qui laisse la croix libre.
local function MakeMovable(frame)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    handle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, 0)
    handle:SetHeight(30)
    handle:SetFrameLevel(505) -- au-dessus de la page, sous le titre et la croix
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if not Locked(frame) then frame:StartMoving() end
    end)
    handle:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        pcall(frame.SetUserPlaced, frame, false) -- la position est gardée par nous, pas par le jeu
        local point, _, relativePoint, x, y = frame:GetPoint(1)
        if point then M.db.professionPlace = { point = point, relativePoint = relativePoint, x = x, y = y } end
    end)
end

-- Fenêtre de métier : pièces qui changent --------------------------------------------------

local CHANCE_RIGHT = 96 -- du bord droit de la ligne au bord droit de la colonne des chances
local CHANCE_WIDTH = 40
local TRIVIAL, OPTIMAL = 3, 0 -- valeurs de recipeInfo.relativeDifficulty : grise, orange

-- Niveau du métier affiché : avec ses bonus (celui qui compte pour les chances), sans, et son plafond.
local function Skill()
    local child, professionBase = C_TradeSkillUI.GetChildProfessionInfo(), C_TradeSkillUI.GetBaseProfessionInfo()
    local info = (child and (child.maxSkillLevel or 0) > 0) and child or professionBase
    if not info then return nil end
    local level = info.skillLevel or 0
    return level + (info.skillModifier or 0), level, info.maxSkillLevel or 0
end

-- Chance qu'une fabrication fasse monter la compétence, de 0 à 1 ; rien si on ne sait pas.
-- Même calcul que NaowhForever (NaowhForever_Professions/SkillUps.lua) : 100 % tant que la recette
-- est orange, 0 quand elle est grise, et entre le seuil jaune et le seuil gris, la part qui reste à
-- parcourir. Le seuil gris vient du jeu quand il le donne, sinon de Data/RecipeSkill.lua.
local function Chance(info, skill)
    local difficulty = info.relativeDifficulty
    if difficulty == TRIVIAL then return 0 end
    if difficulty == OPTIMAL then return 1 end
    local thresholds = ns.RecipeSkill and ns.RecipeSkill[info.recipeID]
    if not thresholds then return nil end
    local yellow, grey = thresholds[1], thresholds[2]
    if type(info.maxTrivialLevel) == "number" and info.maxTrivialLevel > 0 then grey = info.maxTrivialLevel end
    if yellow > grey then return nil end
    if skill >= grey then return 0 end
    if skill < yellow then return 1 end
    return (grey - skill) / (grey - yellow)
end

local function RowInfo(row)
    local node = row.GetElementData and row:GetElementData()
    local data = node and node.GetData and node:GetData()
    local info = type(data) == "table" and data.recipeInfo
    return type(info) == "table" and info or nil
end

-- Lignes de la liste : le jeu les recycle en défilant, on les reprend donc à chaque mise à jour.
local function RefreshRows(box)
    local skill, level, cap = Skill()
    local canGain = skill ~= nil and level < cap -- à fond dans la compétence : plus rien à gagner
    box:ForEachFrame(function(row)
        if row.Label then
            if not row.ljwSkin then
                row.ljwSkin = true
                if row.SelectedOverlay then row.SelectedOverlay:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18) end
                if row.HighlightOverlay then row.HighlightOverlay:SetColorTexture(1, 1, 1, 0.12) end
                row.ljwChance = Style.Label(row, false, 11, "RIGHT")
                row.ljwChance:SetPoint("RIGHT", row, "RIGHT", -CHANCE_RIGHT, 0)
                row.ljwChance:SetWidth(CHANCE_WIDTH)
            end
            row.Label:SetFont(Style.REGULAR, 12, "") -- la couleur de difficulté posée par le jeu est gardée
            if row.Count then row.Count:SetFont(Style.REGULAR, 12, "") end

            -- Chance de monter en compétence, de la couleur de difficulté de la recette.
            local info = RowInfo(row)
            local chance = canGain and info and Chance(info, skill)
            local chanceShown = chance ~= nil and chance ~= false and chance > 0
            if chanceShown then
                row.ljwChance:SetText(("%d %%"):format(math.floor(chance * 100 + 0.5)))
                row.ljwChance:SetTextColor(row.Label:GetTextColor())
            end
            row.ljwChance:SetShown(chanceShown)

            -- Le jeu donne au nom toute la largeur de la ligne ; il passerait sous la chance et sous
            -- le coût (module Costs) affichés à droite. On le raccourcit juste ce qu'il faut (le jeu
            -- remet sa largeur à chaque fois qu'il réutilise la ligne).
            local cost = row.ljwCost
            local left, right = row.Label:GetLeft(), row:GetRight()
            if left and right then
                local reserved = 8
                if chanceShown then
                    reserved = CHANCE_RIGHT + CHANCE_WIDTH + 8
                elseif cost and cost:IsShown() then
                    reserved = cost:GetStringWidth() + 16
                end
                local count = row.Count and row.Count:IsShown() and row.Count:GetStringWidth() or 0
                local room = right - left - reserved - count
                if row.Label:GetStringWidth() > room then row.Label:SetWidth(math.max(40, room)) end
            end
        elseif row.ButtonText then
            if not row.ljwSkin then
                row.ljwSkin = true
                HideTextures(row)
                local icon = row.CollapseButton and row.CollapseButton.Icon
                if icon then
                    icon:SetDesaturated(true)
                    icon:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3])
                end
            end
            local fonts = FontSet("Header", 12)
            row:SetNormalFontObject(fonts.Normal)
            row:SetHighlightFontObject(fonts.Highlight)
        end
    end)
end

-- Emplacements de composants de la recette affichée : image carrée, nom en Oxanium, prix à droite.
local function RefreshSlots(form, recipeID)
    local costs = ns.modules.costs
    local reagents = costs and costs.db.enabled and recipeID and costs:Reagents(recipeID) or {}
    for _, slot in ipairs({ form.Reagents:GetChildren() }) do
        if slot.Name and slot.Button and slot:IsShown() then
            if not slot.ljwSkin then
                slot.ljwSkin = true
                Hide(slot.Button.SlotBackground)
                Hide(slot.Button.IconBorder)
                Border(slot.Button, { 1, 1, 1 }, 0.25)
                slot.ljwPrice = Style.Label(slot, false, 12, "RIGHT")
                slot.ljwPrice:SetPoint("LEFT", slot, "RIGHT", 8, 0)
                slot.ljwPrice:SetWidth(128)
            end
            Font(slot.Name, false, 12)
            -- Le composant de cet emplacement, retrouvé par son nom dans le texte « 0 / 1 Fil grossier ».
            local shown, price = Plain(slot.Name:GetText()), ""
            for _, reagent in ipairs(reagents) do
                local name = Market.ItemName(reagent.id)
                if name and shown:find(name, 1, true) then
                    local unit, vendor = Market.BuyPrice(reagent.id)
                    price = GREY_CODE .. (vendor and "pnj" or "hv") .. "|r   "
                        .. (unit and Market.Coins(unit * reagent.need) or "?")
                    break
                end
            end
            slot.ljwPrice:SetText(price)
        end
    end
end

-- Sous les composants de la recette affichée, à la place du texte d'Auctionator, en trois groupes
-- séparés par un espace (disposition demandée par LJ le 2026-11-28) :
--   coût
--   revente à l'hôtel des ventes, commission déduite, et le gain qu'elle laisse
--   revente à un PNJ, et le gain qu'elle laisse
local SUMMARY_ROW, SUMMARY_GAP = 17, 10
local SUMMARY_ROWS = { -- clé, espace au-dessus, valeur en gras
    { key = "cost", gap = 0, bold = true },
    { key = "auction", gap = SUMMARY_GAP },
    { key = "auctionGain", gap = 0 },
    { key = "vendor", gap = SUMMARY_GAP },
    { key = "vendorGain", gap = 0 },
}

local function Summary(form)
    if M.summary then return M.summary end
    local summary = CreateFrame("Frame", nil, form)
    summary:SetPoint("TOPLEFT", form.Reagents, "BOTTOMLEFT", 1, -12)
    local rule = Fill(summary, "BACKGROUND", 1, 1, 1, LINE_ALPHA)
    rule:SetPoint("TOPLEFT")
    rule:SetPoint("TOPRIGHT")
    rule:SetHeight(1)
    summary.rows = {}
    local y = -8
    for _, row in ipairs(SUMMARY_ROWS) do
        y = y - row.gap
        local label = Style.Label(summary, false, 11)
        label:SetPoint("TOPLEFT", summary, "TOPLEFT", 0, y)
        label:SetTextColor(GREY[1], GREY[2], GREY[3])
        local value = Style.Label(summary, row.bold, 12, "RIGHT")
        value:SetPoint("TOPRIGHT", summary, "TOPRIGHT", 0, y)
        summary.rows[row.key] = { label = label, value = value }
        y = y - SUMMARY_ROW
    end
    summary:SetSize(297, -y)
    M.summary = summary
    return summary
end

-- Une revente et le gain qu'elle laisse. `resale` peut manquer ; le gain ne se calcule que si le coût est complet.
local function ShowResale(rows, key, title, resale, total, complete)
    local line, gain = rows[key], rows[key .. "Gain"]
    line.label:SetText(Style.Spaced(title))
    line.value:SetText(resale and Market.Coins(resale) or GREY_CODE .. "inconnue|r")
    line.value:SetTextColor(NEUTRAL[1], NEUTRAL[2], NEUTRAL[3])
    if resale and complete then
        local left = resale - total
        local tint = left >= 0 and GREEN or RED
        gain.label:SetText(Style.Spaced("gain"))
        gain.value:SetText((left < 0 and "- " or "") .. Market.Coins(math.abs(left)))
        gain.value:SetTextColor(tint[1], tint[2], tint[3])
    else
        gain.label:SetText("")
        gain.value:SetText("")
    end
end

local function RefreshSummary(form, recipeID)
    local theirs = _G.AuctionatorCraftingInfoProfessionsFrame
    local costs = ns.modules.costs
    local total, unknown, count
    if costs and costs.db.enabled and recipeID then total, unknown, count = costs:Cost(recipeID) end
    local summary = Summary(form)
    if not total then
        summary:Hide()
        if theirs and theirs.Total then theirs.Total:SetAlpha(1) end -- pas de coût chez nous : on rend le sien
        return
    end
    if theirs and theirs.Total then theirs.Total:SetAlpha(0) end
    summary:Show()
    local rows = summary.rows
    local complete = unknown == 0
    local color = complete and costs:Color(recipeID, total) or GREY
    rows.cost.label:SetText(Style.Spaced("coût"))
    rows.cost.value:SetText(unknown == count and "?" or (Market.Coins(total) .. (complete and "" or " + ?")))
    rows.cost.value:SetTextColor(color[1], color[2], color[3])

    local auction, vendor = costs:Resales(recipeID)
    ShowResale(rows, "auction", ("revente hv, %s %% déduits"):format(tostring(Market.cut)), auction, total, complete)
    ShowResale(rows, "vendor", "revente pnj", vendor, total, complete)
end

-- Application -----------------------------------------------------------------------------

local function Page()
    local frame = _G.ProfessionsFrame
    return frame, frame and frame.CraftingPage
end

local function SelectedRecipe(form)
    local info = form.GetRecipeInfo and form:GetRecipeInfo()
    return type(info) == "table" and info.recipeID or nil
end

function M:Refresh()
    if not (self.db.enabled and self.applied) then return end
    local frame, page = Page()
    if not page then return end
    local book = frame.BookPage
    if book and book:IsShown() then
        Step("vue d'ensemble", RefreshBook, book)
        Step("largeur de la vue d'ensemble", WidenBook, frame, book)
    end
    if page:IsShown() then Step("largeur", Widen, frame, page) end
    Step("cartouches et emblème du métier", RefreshChrome, frame)
    Step("bord percé devant les onglets", PierceForTabs, frame)
    Step("lignes de recettes", RefreshRows, page.RecipeList.ScrollBox)
    local recipeID = SelectedRecipe(page.SchematicForm)
    Step("composants", RefreshSlots, page.SchematicForm, recipeID)
    Step("coût et gain", RefreshSummary, page.SchematicForm, recipeID)
end

function M:RefreshSoon()
    if self.soon then return end
    self.soon = true
    C_Timer.After(REFRESH_DELAY, function()
        self.soon = false
        self:Refresh()
    end)
end

-- Rhabille la fenêtre de métier, une seule fois ; ensuite seules les pièces qui changent sont reprises.
function M:Apply()
    if self.applied or not self.db.enabled then return end
    local frame, page = Page()
    if not page then return end
    self.applied = true
    Step("cadre peint", PaintChrome, frame)
    Step("cadre et fond", SkinChrome, frame)
    Step("croix de fermeture", SkinClose, frame)
    Step("fond de la page", SkinPage, page)
    Step("liste, recherche et filtre", SkinList, page.RecipeList)
    Step("détail de la recette", SkinForm, page.SchematicForm)
    Step("bouton Créer", SkinButton, page.CreateButton)
    Step("bouton Tout créer", SkinButton, page.CreateAllButton)
    Step("quantité", SkinQuantity, page.CreateMultipleInputBox)
    for _, key in ipairs(TAB_KEYS) do
        if frame[key] then Step("onglet " .. key, SkinTab, frame[key]) end
    end
    Step("déplacement", MakeMovable, frame)
    Step("crochets", function()
        hooksecurefunc(page.RecipeList.ScrollBox, "Update", function() M:RefreshSoon() end)
        hooksecurefunc(page.SchematicForm, "Init", function() M:RefreshSoon() end)
        local book = frame.BookPage
        if book then
            book:HookScript("OnShow", function() M:RefreshSoon() end)
            if type(book.Update) == "function" then hooksecurefunc(book, "Update", function() M:RefreshSoon() end) end
        end
    end)
    Step("position", RestorePlace, frame)
    self:Refresh()
end

-- La vue d'ensemble (touche K) s'ouvre sans aucun événement de métier : c'est l'ouverture de la
-- fenêtre elle-même qui déclenche le rhabillage. Elle n'existe qu'une fois son addon chargé par le jeu.
function M:Watch()
    local window = Page()
    if self.watched or not window then return end
    self.watched = true
    self.frame:UnregisterEvent("ADDON_LOADED")
    window:HookScript("OnShow", function()
        if not M.db.enabled then return end
        M:Apply()
        -- Le jeu place la fenêtre en l'ouvrant : on la remet à sa place juste après.
        C_Timer.After(0, function()
            if M.db.enabled and M.applied then Step("position", RestorePlace, window) end
        end)
        M:RefreshSoon()
    end)
    if window:IsShown() then self:Apply() end
end

function M:OnEvent(event)
    self:Watch()
    if event == "ADDON_LOADED" then return end
    self:Apply()
    self:RefreshSoon()
end

-- /ljw skins        : ce qui a été rhabillé, et ce qui a échoué.
-- /ljw skins place  : oublie la position de la fenêtre de métier, qui reprend celle du jeu.
function M:Status(arg)
    if arg == "place" then
        self.db.professionPlace = nil
        return ns.Print("rhabillage : position de la fenêtre de métier oubliée, elle reprendra sa place à la prochaine ouverture.")
    end
    if not self.applied then
        return ns.Print(("rhabillage : pas encore appliqué, ouvre la fenêtre des métiers (fenêtre %s)."):format(
            self.watched and "surveillée" or "pas encore chargée par le jeu"))
    end
    local failed = 0
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then failed = failed + 1 end
    end
    ns.Print(("rhabillage de la fenêtre de métier : %d étapes, %d en échec"):format(#journalOrder, failed))
    for _, name in ipairs(journalOrder) do
        if journal[name] ~= true then print(("  %s : %s"):format(name, journal[name])) end
    end
end

function M:OnEnable()
    self:RegisterEvent("TRADE_SKILL_SHOW")
    self:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
    self:RegisterEvent("SKILL_LINES_CHANGED")
    if not self.watched then self:RegisterEvent("ADDON_LOADED") end
    self:Watch()
    if self.applied then ns.Print("rhabillage réactivé pour les pièces qui changent ; un /reload remet tout d'aplomb.") end
end

function M:OnDisable()
    self:UnregisterAllEvents()
    if self.applied then ns.Print("rhabillage coupé : fais /reload pour retrouver la fenêtre d'origine.") end
end

-- Relevé -------------------------------------------------------------------------------

local DEFAULT_TARGET = "ProfessionsFrame"
local MAX_DEPTH = 10     -- profondeur de cadres
local SEARCH_DEPTH = 6   -- profondeur d'un relevé par mots-clés, qui porte sur plusieurs cadres
local SEARCH_FRAMES = 40 -- cadres relevés au plus par mots-clés
local depthLimit = MAX_DEPTH
local MAX_CHILDREN = 40  -- cadres enfants notés par cadre (une liste de recettes en a des dizaines, tous pareils)
local MAX_LINES = 5000
local TEXT_LENGTH = 40

local lines

local function Line(depth, text)
    if #lines < MAX_LINES then lines[#lines + 1] = ("  "):rep(depth) .. text end
end

-- Appelle une méthode si elle existe, sans jamais lever d'erreur. Rend jusqu'à cinq valeurs.
local function Try(object, method, ...)
    local call = object[method]
    if type(call) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(call, object, ...)
    if ok then return a, b, c, d, e end
    return nil
end

local function Number(value)
    if issecretvalue and issecretvalue(value) then return "masqué" end
    return type(value) == "number" and ("%.0f"):format(value) or "?"
end

local function Color(r, g, b, a)
    if type(r) ~= "number" or (issecretvalue and issecretvalue(r)) then return "?" end
    return ("%.2f,%.2f,%.2f,%.2f"):format(r, g or 0, b or 0, a or 1)
end

local function Short(text)
    if text == nil then return "" end
    if issecretvalue and issecretvalue(text) then return "<masqué>" end
    text = tostring(text):gsub("[\r\n]+", " / ")
    if #text > TEXT_LENGTH then text = text:sub(1, TEXT_LENGTH) .. "..." end
    return text
end

-- Sous quel nom chaque enfant est rangé dans la table de son parent : frame.CraftingPage, frame.Bg...
local function KeysOf(frame)
    local keys = {}
    pcall(function()
        for key, value in pairs(frame) do
            if type(key) == "string" and type(value) == "table" and not keys[value] then keys[value] = key end
        end
    end)
    return keys
end

local function Common(object, key)
    local w, h = Try(object, "GetSize")
    return ("%s clé=%s nom=%s %s %sx%s"):format(Try(object, "GetObjectType") or "?", tostring(key or "-"),
        tostring(Try(object, "GetName") or "-"), Try(object, "IsShown") and "affiché" or "caché", Number(w), Number(h))
end

local function DumpRegion(depth, region, key)
    if Try(region, "IsForbidden") then return Line(depth, "région interdite clé=" .. tostring(key or "-")) end
    local kind = Try(region, "GetObjectType")
    local text = Common(region, key) .. " couche=" .. tostring(Try(region, "GetDrawLayer") or "?")
    if kind == "FontString" then
        local font, size, flags = Try(region, "GetFont")
        text = text .. (" texte=\"%s\" police=%s,%s,%s couleur=%s"):format(Short(Try(region, "GetText")),
            Short(font), Number(size), tostring(flags or ""), Color(Try(region, "GetTextColor")))
    else
        local alpha = Try(region, "GetAlpha")
        text = text .. (" atlas=%s texture=%s teinte=%s alpha=%s"):format(tostring(Try(region, "GetAtlas") or "-"),
            Short(Try(region, "GetTexture")), Color(Try(region, "GetVertexColor")),
            type(alpha) == "number" and ("%.2f"):format(alpha) or "?")
    end
    Line(depth, text)
end

local function DumpFrame(depth, frame, key)
    if #lines >= MAX_LINES then return end
    if Try(frame, "IsForbidden") then return Line(depth, "cadre interdit clé=" .. tostring(key or "-")) end
    local point, relativeTo, relativePoint, x, y = Try(frame, "GetPoint", 1)
    local anchor = "-"
    if point then
        -- tostring : sur certains cadres (lignes du compteur de dégâts) GetName ne rend pas un texte.
        local target = type(relativeTo) == "table" and tostring(Try(relativeTo, "GetName") or "sans nom") or "?"
        anchor = ("%s>%s.%s %s,%s"):format(tostring(point), target, tostring(relativePoint), Number(x), Number(y))
    end
    Line(depth, ("%s niveau=%s strate=%s ancre=%s"):format(Common(frame, key), Number(Try(frame, "GetFrameLevel")),
        tostring(Try(frame, "GetFrameStrata") or "?"), anchor))
    if depth >= depthLimit then return Line(depth + 1, "(plus profond : non relevé)") end

    local keys = KeysOf(frame)
    local okRegions, regions = pcall(function() return { frame:GetRegions() } end)
    if okRegions then
        for _, region in ipairs(regions) do DumpRegion(depth + 1, region, keys[region]) end
    end
    local okChildren, children = pcall(function() return { frame:GetChildren() } end)
    if okChildren then
        for index, child in ipairs(children) do
            if index > MAX_CHILDREN then
                Line(depth + 1, ("(et %d autres cadres enfants)"):format(#children - MAX_CHILDREN))
                break
            end
            DumpFrame(depth + 1, child, keys[child])
        end
    end
end

-- Un cadre global d'après son nom, sans tenir compte de la casse (la commande arrive en minuscules).
local function FindFrame(wanted)
    local exact = _G[wanted]
    if type(exact) == "table" and exact.GetObjectType then return exact, wanted end
    wanted = wanted:lower()
    for name, value in pairs(_G) do
        if type(name) == "string" and name:lower() == wanted and type(value) == "table" and value.GetObjectType then
            return value, name
        end
    end
    return nil
end

-- Relevé par mots-clés, quand on ne connaît pas le nom d'un cadre : tous les cadres globaux dont le
-- nom contient l'un des mots, chacun relevé sur quelques niveaux.
function M:DumpMatching(words)
    local wanted = {}
    for word in words:gmatch("[^,%s]+") do wanted[#wanted + 1] = word:lower() end
    if #wanted == 0 then return ns.Print("relevé : /ljw releve *mot1,mot2") end
    local found = {}
    for name, value in pairs(_G) do
        if type(name) == "string" and type(value) == "table" then
            local ok, isFrame = pcall(function() return type(value.GetChildren) == "function" and type(value.GetObjectType) == "function" end)
            if ok and isFrame then
                local lower = name:lower()
                for _, word in ipairs(wanted) do
                    if lower:find(word, 1, true) then
                        found[#found + 1] = name
                        break
                    end
                end
            end
        end
    end
    table.sort(found)
    lines = {}
    Line(0, ("recherche « %s » : %d cadres globaux"):format(table.concat(wanted, ", "), #found))
    Line(0, "noms : " .. table.concat(found, " "))
    depthLimit = SEARCH_DEPTH
    for index, name in ipairs(found) do
        if index > SEARCH_FRAMES then
            Line(0, ("(et %d autres cadres, non relevés)"):format(#found - SEARCH_FRAMES))
            break
        end
        Line(0, "=== " .. name .. " ===")
        local ok, problem = pcall(DumpFrame, 1, _G[name], nil)
        if not ok then Line(1, "ERREUR pendant le relevé : " .. tostring(problem)) end
    end
    depthLimit = MAX_DEPTH
    self.db.dump = { target = "*" .. table.concat(wanted, ","), at = date("%Y-%m-%d %H:%M:%S"), shown = true, lines = lines }
    ns.Print(("relevé par mots-clés : %d cadres trouvés, %d lignes%s. Tape /reload pour l'écrire sur le disque."):format(
        #found, #lines, #lines >= MAX_LINES and " (tronqué)" or ""))
    lines = nil
end

-- /ljw releve [nom du cadre] : note la structure d'une fenêtre (celle des métiers par défaut).
-- /ljw releve nom1,nom2      : plusieurs cadres dans le même relevé, l'un après l'autre.
-- /ljw releve *mot1,mot2     : relève tous les cadres dont le nom contient l'un des mots.
function M:Dump(arg)
    if arg and arg:sub(1, 1) == "*" then return self:DumpMatching(arg:sub(2)) end
    local wanted = (arg and arg ~= "") and arg or DEFAULT_TARGET
    local names, missing, hidden = {}, {}, {}
    lines = {}
    for each in wanted:gmatch("[^,%s]+") do
        local frame, name = FindFrame(each)
        if frame then
            names[#names + 1] = name
            if not Try(frame, "IsShown") then hidden[#hidden + 1] = name end
            Line(0, "=== " .. name .. " ===")
            local ok, problem = pcall(DumpFrame, 0, frame, nil)
            if not ok then Line(0, "ERREUR pendant le relevé : " .. tostring(problem)) end
        else
            missing[#missing + 1] = each
        end
    end
    if #names == 0 then
        lines = nil
        return ns.Print(("relevé : aucun cadre « %s ». Ouvre d'abord la fenêtre, puis recommence."):format(wanted))
    end
    self.db.dump = { target = table.concat(names, ","), at = date("%Y-%m-%d %H:%M:%S"), shown = #hidden == 0,
        lines = lines }
    ns.Print(("relevé de %s : %d lignes%s. Tape /reload pour l'écrire sur le disque."):format(table.concat(names, ", "),
        #lines, #lines >= MAX_LINES and " (tronqué)" or ""))
    if #hidden > 0 then print("  cachés pendant le relevé (structure notée, valeurs peut-être vides) : " .. table.concat(hidden, ", ")) end
    if #missing > 0 then print("  introuvables : " .. table.concat(missing, ", ")) end
    lines = nil
end

M.commands = {
    skins = M.Status,
    releve = M.Dump,
}
