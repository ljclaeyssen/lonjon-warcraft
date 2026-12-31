-- CastBar.lua : le socle des barres d'incantation peintes (Modules/Cast.lua par école de magie,
-- Modules/Gather.lua pour les récoltes), et le masquage de la barre d'incantation du jeu.
--
-- Une barre, c'est une ouverture de 230 x 16 habillée par Modules/ResourceArt.lua : remplissage qui
-- coule, lueur au bord, particules, éclat à la fin. Elle peut porter plusieurs habillages (un par école,
-- un par récolte) : chacun est construit à son premier usage, et seul celui de l'incantation en cours est
-- montré. Si un habillage échoue, la barre est unie, à la couleur donnée.
--
-- Le temps : la barre du jeu qui découvre le remplissage est bornée du début à la fin de l'incantation
-- (UnitCastingInfo, UnitChannelInfo, en millisecondes) et reçoit l'heure à chaque image. Aucun calcul
-- n'est fait sur ces bornes pour remplir la barre : elles peuvent donc être masquées. Seul le temps
-- restant écrit à droite en a besoin ; il n'est pas écrit si elles le sont.
-- Premier jet : une canalisation se remplit comme une incantation, de gauche à droite.
--
-- Le rayonnement (LJ, 2026-12-29 : « go me full animer cette castbar sacrée ») : un habillage peut porter
-- un soleil à chaque bout (`look.radiance`). Aucune image n'est animée : ce sont des couches fixes que le
-- code fait vivre, comme le fait OpulentCastingBars (défilement, rotation, masques, particules ; lu dans
-- son code, rien n'en est repris). Par soleil : deux étoiles de rayons qui tournent en sens contraires, un
-- halo qui respire, le médaillon, un cœur qui bat. Le soleil de gauche brille dès le départ ; celui de
-- droite s'éveille à mesure que l'incantation avance et s'embrase quand elle réussit. Un reflet traverse
-- le métal du cadre toutes les quelques secondes, découpé par l'image du cadre elle-même.
-- Non constaté sur ce client : Texture:SetRotation (utilisé par Opulent), une image de cadre comme masque.
--
-- Les flammes (LJ, 2026-12-31 : « plutôt qu'avoir les flammes statiques en image sur la barre de l'élément
-- ombre, on pourrait pas faire une flamme un peu similaire mais totalement animée ? ») : un habillage peut
-- porter une flamme à chaque bout (`look.flames`). Ici c'est bien une suite d'images : la flamme est calculée
-- par tasks/barres/outils/flamme_ombre.py, qui en écrit la boucle sur une planche (8 x 8 vignettes), et le
-- code montre une vignette après l'autre. La flamme est sous l'image du cadre : son pied est caché par
-- l'embout. Celle de droite est le miroir de celle de gauche, décalée dans la boucle. Avec elles : un halo
-- qui respire, des étincelles qui s'en échappent, et l'embrasement (LJ : « mettre un embrasement quand tu es
-- à fond ») : à la réussite les flammes enflent, blanchissent et crachent une gerbe d'étincelles, le
-- temps que la barre s'efface. Hors embrasement, rien ne dépasse des rails ; pendant, la flamme les dépasse.
-- Non constaté sur ce client : Texture:SetDesaturated (la copie claire de l'embrasement).
--
-- La barre du jeu : LJ, capture du 2026-12-29, « la castbar blizz se met par défaut au-dessus de notre
-- beau travail ». Tant qu'un module le demande, les barres d'incantation du joueur que le jeu connaît
-- sont rendues transparentes et recachées chaque fois que le jeu les montre ; leurs événements ne sont
-- pas touchés, elles reviennent donc d'elles-mêmes à l'incantation suivante quand plus personne ne le
-- demande. Les noms de ces cadres sur ce client sont lus dans OpulentCastingBars (installé chez LJ).
local _, ns = ...

local Style, Art = ns.Style, ns.ResourceArt

local CastBar = {}
CastBar.__index = CastBar
ns.CastBar = CastBar

local WIDTH, HEIGHT = 230, 16
CastBar.width, CastBar.height = WIDTH, HEIGHT
CastBar.hole = { 224, 126, 799, 166 } -- le gabarit commun des barres (BAR_HOLE de ResourceArt.lua)
local MS = 1000
local HOLD, FADE = 0.25, 0.35 -- incantation réussie : la barre reste pleine un instant, puis s'efface
local CHECK = 0.25            -- relecture de l'incantation, si le jeu n'annonce pas sa fin
local NEAR_END = 300          -- une canalisation arrêtée à moins de 0,3 s de sa fin est allée au bout
local DIR = Art and Art.dir or ""
local DIM, CHARGED = 0.14, 0.6 -- soleil de droite : au départ, puis juste avant la réussite (1 = embrasé)
local FLARE_TIME = 0.6         -- l'embrasement de la réussite
local SWEEP_EVERY, SWEEP_TIME, SWEEP_WIDTH, SWEEP_HEIGHT = 3.2, 0.9, 46, 44 -- le reflet sur le métal

local function Secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end
CastBar.Secret = Secret

-- L'incantation ou la canalisation en cours du joueur : nom, début et fin en millisecondes, numéro du
-- sort, et vrai pour une canalisation ; rien si le joueur n'incante pas.
function CastBar.Casting()
    local ok, name, _, _, startMS, endMS, _, _, _, spellID = pcall(UnitCastingInfo, "player")
    if ok and type(name) == "string" then return name, startMS, endMS, spellID, false end
    local okChannel, channel, _, _, channelStart, channelEnd, _, _, channelSpell = pcall(UnitChannelInfo, "player")
    if okChannel and type(channel) == "string" then return channel, channelStart, channelEnd, channelSpell, true end
    return nil
end

-- La barre du jeu -----------------------------------------------------------------------------

local STOCK = { "PlayerCastingBarFrame", "CastingBarFrame", "GamepadPlayerCastingBarFrame", "OverlayPlayerCastingBarFrame" }
local askers, hooked = {}, {}

local function Conceal(frame)
    frame:SetAlpha(0)
    if not (InCombatLockdown() and frame.IsProtected and frame:IsProtected()) then frame:Hide() end
end

-- `owner` demande (ou cesse de demander) que la barre d'incantation du jeu soit cachée.
function CastBar.HideStock(owner, hide)
    askers[owner] = hide and true or nil
    local hidden = next(askers) ~= nil
    for _, name in ipairs(STOCK) do
        local frame = _G[name]
        if frame and frame.SetAlpha then
            if not hooked[name] and frame.HookScript then
                hooked[name] = true
                frame:HookScript("OnShow", function(shown)
                    if next(askers) ~= nil then pcall(Conceal, shown) end
                end)
            end
            if hidden then pcall(Conceal, frame) else pcall(frame.SetAlpha, frame, 1) end
        end
    end
end

function CastBar.StockHidden()
    return next(askers) ~= nil
end

-- Rayonnement ---------------------------------------------------------------------------------

local Radiance = {}
Radiance.__index = Radiance

local function NewSun(host, anchor, point, x, fx, light)
    local function Layer(path, sublevel, lit)
        local texture = host:CreateTexture(nil, "ARTWORK", nil, sublevel)
        texture:SetTexture(path)
        if lit then
            texture:SetBlendMode("ADD")
            texture:SetVertexColor(light[1], light[2], light[3])
        end
        texture:SetPoint("CENTER", anchor, point, x, 0)
        return texture
    end
    local sun = { size = fx.size }
    sun.far = Layer(DIR .. "sunrays.tga", 1, true)
    sun.near = Layer(DIR .. "sunrays.tga", 2, true)
    sun.halo = Layer(DIR .. "sunhalo.tga", 3, true)
    sun.medal = Layer(fx.medal, 4, false)
    sun.medal:SetSize(fx.size, fx.size)
    sun.core = Layer(DIR .. "sunhalo.tga", 5, true)
    return sun
end

-- `fx` : { medal = image du médaillon, size = son diamètre, offset = de combien son centre sort de l'ouverture }.
local function BuildRadiance(bar, look, paint)
    local fx, light = look.radiance, look.theme.light
    local host = CreateFrame("Frame", nil, bar.view)
    host:SetAllPoints(bar.view)
    host:SetFrameLevel(bar.bar:GetFrameLevel() + 7) -- au-dessus du cadre peint, sous les textes
    local glow = setmetatable({ host = host, anchor = bar.view, flareAt = -10, power = fx.power or 1 }, Radiance)
    -- Un voile de lumiere sur toute la barre, qui respire (`fx.bloom` : sa force).
    if fx.bloom then
        local bloom = host:CreateTexture(nil, "ARTWORK", nil, -1)
        bloom:SetTexture(DIR .. "sunhalo.tga")
        bloom:SetBlendMode("ADD")
        bloom:SetVertexColor(light[1], light[2], light[3])
        bloom:SetPoint("CENTER", bar.view, "CENTER", 0, 0)
        bloom:SetSize(paint.width + paint.padLeft + paint.padRight + 90, paint.height * 5)
        glow.bloom, glow.bloomForce = bloom, fx.bloom
    end
    glow.suns = {
        NewSun(host, bar.view, "LEFT", -fx.offset, fx, light),
        NewSun(host, bar.view, "RIGHT", fx.offset, fx, light),
    }
    -- Le reflet : une bande claire qui traverse le cadre, découpée à la forme de son métal.
    local band = host:CreateTexture(nil, "ARTWORK", nil, 0)
    band:SetTexture(DIR .. "sweep.tga")
    band:SetBlendMode("ADD")
    band:SetVertexColor(light[1], light[2], light[3])
    band:SetSize(SWEEP_WIDTH, SWEEP_HEIGHT)
    local mask = host:CreateMaskTexture()
    mask:SetTexture(DIR .. look.theme.dir .. "\\frame.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(paint.art)
    band:AddMaskTexture(mask)
    band:Hide()
    glow.band = band
    glow.from, glow.to = -(paint.padLeft + SWEEP_WIDTH), paint.width + paint.padRight + SWEEP_WIDTH
    return glow
end

function Radiance:SetShown(shown)
    self.host:SetShown(shown)
end

function Radiance:Flare()
    self.flareAt = GetTime()
end

-- À chaque image. `cast` : l'incantation en cours, ou rien (barre figée pour la placer).
function Radiance:Animate(now, cast)
    local right = DIM
    if cast then
        if cast.won then
            right = 1
        elseif not cast.secret and type(cast.startMS) == "number" then
            local span = cast.endMS - cast.startMS
            local done = span > 0 and math.max(0, math.min(1, (now * MS - cast.startMS) / span)) or 0
            right = DIM + (CHARGED - DIM) * done * done
        end
    end
    local flare = math.max(0, 1 - (now - self.flareAt) / FLARE_TIME)
    local swell = 1 + 0.5 * flare
    local power = self.power
    if self.bloom then
        self.bloom:SetAlpha(math.min(1, self.bloomForce * (0.8 + 0.2 * math.sin(now * 1.7)) + 0.35 * flare))
    end
    for index, sun in ipairs(self.suns) do
        local level = index == 1 and 1 or right
        local size = sun.size
        local reach = 1 + 0.18 * (power - 1) -- plus de force : des rayons un peu plus longs aussi
        local far, near = size * 2.7 * swell * reach, size * 1.9 * swell * reach
        sun.far:SetRotation(now * 0.12 + index)
        sun.far:SetSize(far, far)
        sun.far:SetAlpha(math.min(1, power * level * (0.26 + 0.08 * math.sin(now * 1.3 + index)) + 0.3 * flare))
        sun.near:SetRotation(-now * 0.21)
        sun.near:SetSize(near, near)
        sun.near:SetAlpha(math.min(1, power * level * (0.42 + 0.12 * math.sin(now * 2.1 + index * 2)) + 0.4 * flare))
        local halo = size * 1.6 * reach * (1 + 0.06 * math.sin(now * 2.6 + index))
        sun.halo:SetSize(halo, halo)
        sun.halo:SetAlpha(math.min(1, power * level * 0.6))
        sun.core:SetSize(size * 0.8, size * 0.8)
        sun.core:SetAlpha(math.min(1, power * level * (0.45 + 0.2 * math.sin(now * 3.1 + index)) + 0.5 * flare))
        local shade = 0.55 + 0.45 * level
        sun.medal:SetVertexColor(shade, shade, shade)
    end
    local phase = (now % SWEEP_EVERY) / SWEEP_TIME
    if phase < 1 then
        self.band:ClearAllPoints()
        self.band:SetPoint("CENTER", self.anchor, "LEFT", self.from + (self.to - self.from) * phase, 0)
        self.band:SetAlpha(0.55 * math.sin(math.pi * phase))
        self.band:Show()
    else
        self.band:Hide()
    end
end

-- Flammes -------------------------------------------------------------------------------------

local Flames = {}
Flames.__index = Flames

local EMBER_COLOR = { 0.84, 0.67, 1 }
local HOT_TINT = { 0.62, 1, 0.62 } -- la copie grise ajoutée par-dessus : un peu de vert, sinon le violet vire au rose

-- `fx` : { sheet = la planche, columns, rows = ses vignettes, fps, cell = le côté d'une vignette en pixels de
-- toile, base = le pied de la flamme dans la vignette (à mi-hauteur), foot = l'abscisse de ce pied sur la toile,
-- shift = le décalage de la flamme de droite dans la boucle, halo = la couleur du halo, grow = de combien la
-- flamme enfle à l'embrasement, motes et burst = étincelles permanentes et de la gerbe, par flamme }.
local function BuildFlames(bar, look)
    local fx, hole = look.flames, look.theme.hole
    local scale = look.theme.width / (hole[3] - hole[1])
    local host = CreateFrame("Frame", nil, bar.view)
    host:SetAllPoints(bar.view)
    host:SetFrameLevel(bar.bar:GetFrameLevel() + 5) -- sous l'image du cadre peint, qui est au niveau + 6
    local set = setmetatable({ host = host, fx = fx, anchor = bar.view, flareAt = -10,
        count = fx.columns * fx.rows,
        cell = fx.cell * scale,                    -- le côté de la vignette à l'écran
        heel = (fx.cell - fx.base[1]) * scale,     -- du pied au bord de la vignette, côté barre
        out = (hole[1] - fx.foot) * scale,         -- du bord de l'ouverture au pied
        sides = {} }, Flames)
    for index = 1, 2 do
        local side = { motes = {}, burst = {} }
        local halo = host:CreateTexture(nil, "ARTWORK", nil, 1)
        halo:SetTexture(DIR .. "sunhalo.tga")
        halo:SetBlendMode("ADD")
        halo:SetVertexColor(fx.halo[1], fx.halo[2], fx.halo[3])
        side.halo = halo
        local flame = host:CreateTexture(nil, "ARTWORK", nil, 2)
        flame:SetTexture(fx.sheet)
        side.flame = flame
        local hot = host:CreateTexture(nil, "ARTWORK", nil, 3)
        hot:SetTexture(fx.sheet)
        hot:SetBlendMode("ADD")
        if hot.SetDesaturated then hot:SetDesaturated(true) end
        hot:SetVertexColor(HOT_TINT[1], HOT_TINT[2], HOT_TINT[3])
        hot:SetAlpha(0)
        side.hot = hot
        for slot = 1, (fx.motes or 0) + (fx.burst or 0) do
            local texture = host:CreateTexture(nil, "ARTWORK", nil, 4)
            texture:SetTexture(DIR .. "mote.tga")
            texture:SetBlendMode("ADD")
            texture:SetVertexColor(EMBER_COLOR[1], EMBER_COLOR[2], EMBER_COLOR[3])
            texture:SetAlpha(0)
            local mote = { texture = texture, age = -math.random() * 1.5, life = 0 }
            if slot <= (fx.motes or 0) then side.motes[#side.motes + 1] = mote else side.burst[#side.burst + 1] = mote end
        end
        set.sides[index] = side
    end
    return set
end

function Flames:SetShown(shown)
    self.host:SetShown(shown)
end

-- L'embrasement : la gerbe repart du pied de chaque flamme.
function Flames:Flare()
    self.flareAt = GetTime()
    for _, side in ipairs(self.sides) do
        for _, mote in ipairs(side.burst) do
            mote.reach = 20 + math.random() * 40
            mote.lift = -18 + math.random() * 39
            local size = 3.5 + math.random() * 3
            mote.texture:SetSize(size, size)
        end
    end
end

-- À chaque image : la vignette suivante, le halo qui respire, les étincelles, et l'embrasement qui retombe.
function Flames:Animate(now, elapsed)
    local fx = self.fx
    local flare = math.max(0, 1 - (now - self.flareAt) / FLARE_TIME)
    local grow = 1 + (fx.grow or 0) * flare
    local size = self.cell * grow
    local step = math.floor(now * fx.fps)
    local inset = 0.5 / (fx.cell * fx.columns) -- un demi-pixel : la vignette voisine ne bave pas
    for index, side in ipairs(self.sides) do
        local way = index == 1 and -1 or 1 -- la flamme de gauche part vers la gauche
        local point, corner = index == 1 and "RIGHT" or "LEFT", index == 1 and "LEFT" or "RIGHT"
        local frame = (step + (index - 1) * (fx.shift or 0)) % self.count
        local column, row = frame % fx.columns, math.floor(frame / fx.columns)
        local left, right = column / fx.columns + inset, (column + 1) / fx.columns - inset
        local top, bottom = row / fx.rows + inset, (row + 1) / fx.rows - inset
        if index == 2 then left, right = right, left end
        local x = way * (self.out - self.heel * grow)
        local flame, hot, halo = side.flame, side.hot, side.halo
        flame:SetTexCoord(left, right, top, bottom)
        flame:SetSize(size, size)
        flame:ClearAllPoints()
        flame:SetPoint(point, self.anchor, corner, x, 0)
        hot:SetTexCoord(left, right, top, bottom)
        hot:SetSize(size, size)
        hot:ClearAllPoints()
        hot:SetPoint(point, self.anchor, corner, x, 0)
        hot:SetAlpha(math.min(1, 1.3 * flare))
        local breath = 1 + 0.06 * math.sin(now * 2.4 + index)
        halo:SetSize(size * 1.25 * breath, size * 0.85 * breath)
        halo:ClearAllPoints()
        halo:SetPoint("CENTER", self.anchor, corner, way * (self.out + self.cell * 0.32 * grow), 0)
        halo:SetAlpha(math.min(1, 0.4 + 0.08 * math.sin(now * 3.1 + index * 2) + 0.5 * flare))
        for _, mote in ipairs(side.motes) do -- les étincelles qui quittent la flamme, vers le bout et vers le haut
            mote.age = mote.age + elapsed
            if mote.age >= mote.life then
                mote.age = 0
                mote.life = 1 + math.random() * 0.9
                mote.x = 10 + math.random() * 16
                mote.y = -6 + math.random() * 12
                mote.peak = 0.5 + math.random() * 0.4
                local dot = 3 + math.random() * 2.5
                mote.texture:SetSize(dot, dot)
            end
            if mote.age < 0 then
                mote.texture:SetAlpha(0)
            else
                local along = mote.age / mote.life
                mote.texture:ClearAllPoints()
                mote.texture:SetPoint("CENTER", self.anchor, corner, way * (self.out + mote.x + 14 * along), mote.y + 10 * along)
                mote.texture:SetAlpha(mote.peak * math.sin(math.pi * along))
            end
        end
        for _, mote in ipairs(side.burst) do -- la gerbe de l'embrasement
            if flare > 0 and mote.reach then
                local away = (1 - flare) ^ 0.6
                mote.texture:ClearAllPoints()
                mote.texture:SetPoint("CENTER", self.anchor, corner, way * (self.out + 10 + mote.reach * away), mote.lift * away)
                mote.texture:SetAlpha(math.min(1, 1.6 * flare))
            else
                mote.texture:SetAlpha(0)
            end
        end
    end
end

-- Barre ---------------------------------------------------------------------------------------

local function Update(self, view, elapsed)
    local now = GetTime()
    if self.paint then self.paint:Animate(elapsed, now) end
    if self.radiance then self.radiance:Animate(now, self.cast) end
    if self.flames then self.flames:Animate(now, elapsed) end
    local cast = self.cast
    if not cast then
        if not self.unlocked then self:Clear() end
        return
    end
    if cast.endAt then
        local since = now - cast.endAt - (cast.won and HOLD or 0)
        if since >= FADE then return self:Clear() end
        view:SetAlpha(since > 0 and 1 - since / FADE or 1)
        return
    end
    local ms = now * MS
    self.bar:SetValue(ms)
    if cast.test then
        if ms >= cast.endMS then return self:Finish(true) end
    else
        cast.checked = cast.checked + elapsed
        if cast.checked >= CHECK then
            cast.checked = 0
            if not CastBar.Casting() then return self:Stopped() end
        end
    end
    if not cast.secret then
        local tenths = math.max(0, math.floor((cast.endMS - ms) / 100 + 0.5))
        if tenths ~= cast.tenths then
            cast.tenths = tenths
            self.time:SetFormattedText("%.1f", tenths / 10)
        end
    end
end

-- `label` : le nom de la barre dans /ljw charge.
function CastBar.New(label)
    local self = setmetatable({ paints = {}, failed = {}, radiances = {}, flameSets = {} }, CastBar)
    local view = CreateFrame("Frame", nil, UIParent)
    view:SetSize(WIDTH, HEIGHT)
    view:SetFrameStrata("MEDIUM")
    view:Hide()
    self.view = view

    local bar = CreateFrame("StatusBar", nil, view)
    bar:SetStatusBarTexture(Style.WHITE)
    bar:SetAllPoints(view)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    self.bar = bar
    local track = bar:CreateTexture(nil, "BACKGROUND") -- le fond de la barre unie, sans habillage
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.6)
    self.track = track

    -- Les textes, par-dessus les cadres peints (le plus haut est à six niveaux de la barre) : le nom au
    -- milieu, le temps restant à droite.
    local over = CreateFrame("Frame", nil, view)
    over:SetAllPoints(view)
    over:SetFrameLevel(bar:GetFrameLevel() + 8)
    local name = Style.Text(over, Style.BOLD, 11)
    name:SetPoint("CENTER", over, "CENTER", 0, 0)
    name:SetTextColor(1, 1, 1)
    local time = Style.Text(over, Style.BOLD, 10)
    time:SetPoint("RIGHT", over, "RIGHT", -6, 0)
    time:SetTextColor(1, 1, 1)
    self.name, self.time = name, time

    ns.OnUpdate(view, label .. " : image", function(shown, elapsed) Update(self, shown, elapsed) end)
    return self
end

function CastBar:Place(x, y)
    self.view:ClearAllPoints()
    self.view:SetPoint("TOP", UIParent, "CENTER", x, y)
end

-- Met la barre à cet habillage. `look` : { key, theme (champs de Art.themes), flat = couleur unie, title }.
function CastBar:Dress(look)
    local key = look.key
    if not self.paints[key] and not self.failed[key] then
        local paint, problem
        if Art then paint, problem = Art.New(self.view, look.theme, self.bar) else problem = "ResourceArt absent" end
        self.paints[key] = paint
        if not paint then
            self.failed[key] = true
            self.lastError = "habillage peint (" .. tostring(look.title or key) .. ") : " .. tostring(problem)
        end
    end
    for other, paint in pairs(self.paints) do paint:SetShown(other == key) end
    local paint = self.paints[key]
    self.paint = paint
    -- Le rayonnement de cet habillage, s'il en a un ; à la première erreur il est abandonné, la barre reste.
    if look.radiance and paint and not self.radiances[key] and not self.failed[key .. " rayonnement"] then
        local ok, result = pcall(BuildRadiance, self, look, paint)
        if ok then
            self.radiances[key] = result
        else
            self.failed[key .. " rayonnement"] = true
            self.lastError = "rayonnement (" .. tostring(look.title or key) .. ") : " .. tostring(result)
        end
    end
    for other, glow in pairs(self.radiances) do glow:SetShown(other == key) end
    self.radiance = self.radiances[key]
    -- Les flammes de cet habillage, de la même façon : à la première erreur elles sont abandonnées.
    if look.flames and paint and not self.flameSets[key] and not self.failed[key .. " flammes"] then
        local ok, result = pcall(BuildFlames, self, look)
        if ok then
            self.flameSets[key] = result
        else
            self.failed[key .. " flammes"] = true
            self.lastError = "flammes (" .. tostring(look.title or key) .. ") : " .. tostring(result)
        end
    end
    for other, set in pairs(self.flameSets) do set:SetShown(other == key) end
    self.flames = self.flameSets[key]
    self.track:SetShown(paint == nil)
    local flat = look.flat
    self.bar:SetStatusBarColor(flat[1], flat[2], flat[3], paint and 0 or 1)
end

-- Une incantation commence (ou reprend après un coup reçu) : la barre va de `startMS` à `endMS`.
-- `info` (facultatif) : { spellID, test, channel }. Rend vrai si la barre est montrée.
function CastBar:Begin(look, name, startMS, endMS, info)
    if type(startMS) ~= "number" or type(endMS) ~= "number" then return false end
    local secret = Secret(startMS) or Secret(endMS)
    if not pcall(self.bar.SetMinMaxValues, self.bar, startMS, endMS) then return false end
    self:Dress(look)
    info = info or {}
    self.cast = { look = look, spellID = info.spellID, test = info.test, channel = info.channel,
        startMS = startMS, endMS = endMS, secret = secret, checked = 0 }
    self.bar:SetValue(GetTime() * MS)
    self.name:SetText(name)
    self.time:SetText("")
    self.view:SetAlpha(1)
    self.view:Show()
    return true
end

-- L'incantation s'arrête. Réussie : la barre se remplit, un éclat, puis elle s'efface ; sinon elle s'efface.
function CastBar:Finish(success)
    local cast = self.cast
    if not cast then return end
    if success and not cast.won then
        cast.won = true
        self.bar:SetMinMaxValues(0, 1)
        self.bar:SetValue(1)
        self.time:SetText("")
        if self.paint then self.paint:Flash() end
        if self.radiance then self.radiance:Flare() end
        if self.flames then self.flames:Flare() end
    end
    if not cast.endAt then cast.endAt = GetTime() end
end

-- Le jeu n'incante plus, sans avoir annoncé de réussite : une canalisation allée au bout compte comme réussie.
function CastBar:Stopped()
    local cast = self.cast
    if not cast then return end
    self:Finish(cast.channel and not cast.secret and GetTime() * MS >= cast.endMS - NEAR_END or false)
end

-- La barre figée à 60 %, pour la placer (/ljw unlock).
function CastBar:Preview(look)
    self.cast = nil
    self.unlocked = true
    self:Dress(look)
    self.bar:SetMinMaxValues(0, 1)
    self.bar:SetValue(0.6)
    self.name:SetText(look.title or "")
    self.time:SetText("1.2")
    self.view:SetAlpha(1)
    self.view:Show()
end

function CastBar:Clear()
    self.cast = nil
    self.unlocked = false
    self.view:Hide()
    if self.onHide then self.onHide() end
end
