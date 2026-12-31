-- Écrit par tasks/barres/outils/fenetre_commune.py : ne pas retoucher à la main.
-- Les cadres peints des fenêtres : pour chaque cadre, l'épaisseur de ses bords et la taille de ses
-- morceaux, en unités d'écran, avec la part de la texture qu'occupe chaque morceau.
local _, ns = ...

ns.Windows = {
    common = {
        dir = "common",
        left = 11.0, top = 38.0, right = 11.0, bottom = 12.0, into = 1.5,
        ornament = 30.0, bar = 1.5,
        tl = { 54.0, 61.0, 0.84375, 0.95312 },
        tr = { 62.0, 61.0, 0.96875, 0.95312 },
        bl = { 55.5, 46.0, 0.86719, 0.71875 },
        br = { 55.0, 45.5, 0.85938, 0.71094 },
        edgeTop = { 39.5, 0.61719 },
        edgeBottom = { 13.5, 0.84375 },
        edgeLeft = { 12.5, 0.78125 },
        edgeRight = { 12.5, 0.78125 },
        socket = { 28.3, 19.8 }, cross = false,
        panel = { 0.078, 0.063, 0.051 },
    },
    tracker = {
        dir = "tracker",
        left = 13.0, top = 38.0, right = 13.5, bottom = 12.5, into = 1.5,
        ornament = 35.0, bar = 1.0,
        tl = { 59.0, 54.5, 0.92188, 0.85156 },
        tr = { 75.5, 54.5, 0.58984, 0.85156 },
        bl = { 56.5, 44.0, 0.88281, 0.68750 },
        br = { 57.0, 44.0, 0.89062, 0.68750 },
        edgeTop = { 39.5, 0.61719 },
        edgeBottom = { 14.0, 0.87500 },
        edgeLeft = { 14.5, 0.90625 },
        edgeRight = { 15.0, 0.93750 },
        socket = { 39.8, 19.0 }, cross = true,
        panel = { 0.047, 0.059, 0.078 },
    },
    trade = {
        dir = "trade",
        left = 15.5, top = 35.5, right = 13.5, bottom = 13.0, into = 1.5,
        ornament = 44.5, bar = 8.0,
        ring = { 20.5, 20.2, 29.2 },
        tl = { 68.5, 61.5, 0.53516, 0.96094 },
        tr = { 48.5, 60.5, 0.75781, 0.94531 },
        bl = { 56.0, 40.5, 0.87500, 0.63281 },
        br = { 54.5, 40.5, 0.85156, 0.63281 },
        edgeTop = { 37.0, 0.57812 },
        edgeBottom = { 14.5, 0.90625 },
        edgeLeft = { 17.0, 0.53125 },
        edgeRight = { 15.0, 0.93750 },
        panel = { 0.071, 0.059, 0.051 },
    },
}
