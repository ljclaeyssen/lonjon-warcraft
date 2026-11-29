-- SleepingBag.lua : la chaîne de quêtes cachée du Sac de couchage douillet. Chaque étape est un objet
-- du monde à cliquer.
-- Repris le 2026-11-29 de NaowhForever_Discovery/Data/SleepingBag.lua (données du jeu). Quêtes, cartes
-- et coordonnées recopiées telles quelles ; noms d'objets, lieux et indications traduits en français par
-- nos soins. Les noms d'objets sont ceux de Wowhead (base Forever, en français), vérifiés le 2026-11-29 ;
-- `en` garde le nom anglais d'origine.
--
-- Étape : object = ce qu'il faut cliquer, map / x / y = où (en pour cent de la carte), place = le lieu,
--   tip = comment y aller, done = quête cachée terminée quand on a cliqué, started = pour la première
--   étape, la quête que le clic démarre (faite dès qu'elle est terminée ou dans le journal).
local _, ns = ...

local POCKET_LITTER = { object = "Litière de poche", en = "Pocket Litter", map = 1442, x = 40.8, y = 52.6,
    place = "un camp abandonné", done = 79192,
    tip = "Prendre le chemin au nord-est de la retraite de Sun Rock ; c'est posé sur une caisse." }
local MOUND_OF_DIRT = { object = "Monticule de terre", en = "Mound of Dirt", map = 1442, x = 39.6, y = 49.9,
    place = "une corniche au nord du camp", done = 79980,
    tip = "Monter sur la colline plein nord du camp et sauter sur la corniche depuis le bord." }
local CARVED_FIGURINE = { object = "Figurine sculptée", en = "Carved Figurine", map = 1432, x = 49.5, y = 12.8,
    place = "le barrage de Formepierre", done = 79974,
    tip = "Sauter sur les têtes sculptées qui regardent vers les Paluns." }
local MESSENGER_BAG = { object = "Sac de messager", en = "Messenger Bag", map = 1417, x = 22.5, y = 24.2,
    place = "dans le mur de Thoradin", done = 79975,
    tip = "Grimper dans le mur depuis la charrette, côté Hautebrande (contreforts de Hautebrande 87,3 49,6) ; "
        .. "le sac pend à l'extérieur, à droite." }
local SATCHEL = { object = "Besace roulée à la hâte", en = "Hastily Rolled-Up Satchel", map = 1417, x = 22.5, y = 24.2,
    place = "sous le sac de messager", done = 79976,
    tip = "Juste sous le sac de messager. Elle contient le Sac de couchage douillet." }

local WESTFALL = { object = "Restes brûlés", en = "Burned-Out Remains", map = 1436, x = 37.5, y = 50.7,
    place = "ferme des Alexston", tip = "L'épave d'une charrette dans les décombres." }
local BARRENS = { object = "Restes brûlés", en = "Burned-Out Remains", map = 1413, x = 46.4, y = 73.9,
    place = "la tour brûlée au sud du camp Taurajo", tip = "Suivre la route au sud du camp Taurajo." }

-- La même étape pour les deux factions, à la quête près.
local function With(step, field, quest)
    local copy = {}
    for key, value in pairs(step) do copy[key] = value end
    copy[field] = quest
    return copy
end

ns.SleepingBag = {
    level = 14,
    item = 211527, -- Sac de couchage douillet
    steps = {
        A = { With(WESTFALL, "started", 79008), With(BARRENS, "done", 79008),
            POCKET_LITTER, MOUND_OF_DIRT, CARVED_FIGURINE, MESSENGER_BAG, SATCHEL },
        H = { With(BARRENS, "started", 79007), With(WESTFALL, "done", 79007),
            POCKET_LITTER, MOUND_OF_DIRT, CARVED_FIGURINE, MESSENGER_BAG, SATCHEL },
    },
    optional = { object = "Fosse à feu", en = "Firepit", map = 1442, x = 40.6, y = 52.4, place = "le camp abandonné", done = 80001,
        tip = "L'allumer avec le bois simple et le silex et l'amadou de la litière de poche. Pas nécessaire pour le sac." },
}
