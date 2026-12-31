-- CraftWindows.lua : le gabarit des fenêtres peintes de métier et, par métier, la place de l'anneau.
-- Écrit par tasks/barres/outils/fenetres.py à partir des images générées : ne pas modifier à la main.
--
-- Tout est en unités d'écran, depuis le coin haut gauche de la toile du cadre (canvas).
--   window : la fenêtre du gabarit (gauche, haut, largeur, hauteur) ; son bord gauche, sa largeur et sa
--   ligne médiane sont les mêmes pour tous les métiers
--   [ligne de compétence] : dir, le dossier de Textures/crafts ; window, la fenêtre de ce métier (sa hauteur
--   lui est propre) ; ring, l'ouverture de l'anneau ; box, l'emprise du cadre peint ; light, la couleur des
--   textes et des segments
local _, ns = ...

ns.CraftWindows = {
    canvas = { 512, 256 },
    window = { 280, 113, 190, 30 },
    [171] = { dir = "alchemy", window = { 280.0, 113.0, 190.0, 30.0 }, ring = { 181.5, 90.9, 74.3, 74.0 }, box = { 95, 46, 398, 152 }, light = { 0.56, 0.95, 0.42 } }, -- Alchimie
    [164] = { dir = "blacksmithing", window = { 280.0, 112.5, 190.0, 31.0 }, ring = { 194.6, 95.3, 64.4, 65.0 }, box = { 110, 58, 381, 137 }, light = { 1.00, 0.62, 0.26 } }, -- Forge
    [185] = { dir = "cooking", window = { 280.0, 112.5, 190.0, 31.0 }, ring = { 205.0, 96.4, 60.0, 61.1 }, box = { 127, 61, 361, 121 }, light = { 1.00, 0.72, 0.36 } }, -- Cuisine
    [333] = { dir = "enchanting", window = { 280.0, 110.0, 190.0, 36.0 }, ring = { 193.1, 93.1, 69.0, 69.7 }, box = { 106, 64, 380, 122 }, light = { 0.72, 0.62, 1.00 } }, -- Enchantement
    [202] = { dir = "engineering", window = { 280.0, 110.5, 190.0, 35.0 }, ring = { 198.1, 95.5, 61.0, 62.6 }, box = { 110, 48, 383, 141 }, light = { 0.45, 0.82, 1.00 } }, -- Ingénierie
    [129] = { dir = "firstaid", window = { 280.0, 113.0, 190.0, 30.0 }, ring = { 195.7, 93.6, 68.8, 67.7 }, box = { 130, 74, 353, 121 }, light = { 1.00, 0.52, 0.48 } }, -- Secourisme
    [165] = { dir = "leatherworking", window = { 280.0, 113.0, 190.0, 30.0 }, ring = { 188.3, 91.0, 72.8, 73.5 }, box = { 108, 48, 386, 157 }, light = { 1.00, 0.78, 0.48 } }, -- Travail du cuir
    [186] = { dir = "mining", window = { 280.0, 110.5, 190.0, 35.0 }, ring = { 188.2, 93.1, 68.6, 67.8 }, box = { 119, 52, 371, 148 }, light = { 1.00, 0.80, 0.34 } }, -- Minage
    [197] = { dir = "tailoring", window = { 280.0, 113.0, 190.0, 30.0 }, ring = { 188.4, 91.6, 71.1, 71.3 }, box = { 106, 43, 381, 144 }, light = { 1.00, 0.82, 0.38 } }, -- Couture
    [182] = { dir = "herbalism", window = { 280.0, 115.0, 190.0, 26.0 }, ring = { 191.7, 90.6, 70.8, 72.2 }, box = { 115, 60, 381, 133 }, light = { 0.62, 0.95, 0.40 } }, -- Herboristerie
    [393] = { dir = "skinning", window = { 280.0, 110.5, 190.0, 35.0 }, ring = { 180.7, 88.0, 79.6, 80.1 }, box = { 86, 46, 404, 170 }, light = { 1.00, 0.74, 0.50 } }, -- Dépeçage
}
