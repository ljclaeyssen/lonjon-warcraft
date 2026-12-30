# lonjon-warcraft

Addon de confort personnel pour **WoW Forever** (interface 16001), en français. Une collection de petits modules indépendants, tous au même style : fond sombre, filet cyan, police Oxanium.

Tout se règle dans une fenêtre, ouverte par `/ljw` ou par le bouton « LJ » de la minicarte. Chaque module se coupe séparément.

## Installation

1. Télécharger le dépôt.
2. Le placer dans `World of Warcraft\_forever_\Interface\AddOns\` sous le nom de dossier **`LJ-MDR`** : le fichier `LJ-MDR.toc` doit porter le nom du dossier, sinon le jeu ne charge pas l'addon.
3. Dans le jeu, `/reload`.

## Modules

**Affichages**
- **Stats en combat** : les variations de tes statistiques, à l'écran.
- **Absorption** : une pile de segments pour l'absorption totale.
- **Barre de ressource** : selon le personnage, le mana (régénération, règle des cinq secondes), l'énergie (points de combo en cinq segments) ou la rage, à la même place. Barre peinte au thème de la classe, de même taille pour les neuf classes (cadre, remplissage qui coule, lueur, particules). Le thème du prêtre, barre et cadre du joueur, passe à l'ombre en forme d'ombre.
- **Litanie de Lumière** : pour le prêtre qui a ce talent, les soins qui l'ont déclenché et la mana rendue (estimée).
- **Minuteur de fabrication** : le temps restant d'une série de fabrications.
- **Minuteur de vol** : temps restant et arrêts d'un vol, durée sur la carte de vol.

**Alertes**
- **Réparation** : l'équipement réparé de lui-même chez un marchand, et un rappel en ville quand il est usé.
- **Crafts à recharge** : étoffe lunaire, tamis à sel, barre d'arcanite, pour tous tes personnages.
- **Buffs reçus** : un son et une carte quand un buff arrive.
- **Réals de Terremine** : en capitale, les donjons qu'il reste à faire aujourd'hui pour les réals ternis.
- **Barre d'incantation** : la barre d'incantation du joueur, habillée selon l'école de magie du sort (arcanes, feu, givre, nature, ombre, sacré, neutre), sans ornement au-dessus ni au-dessous ; la barre du jeu est cachée.
- **Barre de récolte** : une barre d'incantation peinte qui ne vient que pendant une récolte, avec un habillage par métier : plantes (feuilles et fleurs), minerai (roche et pépites), peaux (cuir et fourrure).
- **IPS max. à Zul'Farrak** : dans ce donjon seulement, une petite fenêtre pour cocher ou décocher l'option graphique « IPS max. à l'avant-plan ».

**Métiers**
- **Coûts de fabrication** : le coût complet à côté de chaque recette, coloré selon la rentabilité.
- **Caisses détournées** : le coût de la faveur marchande, caisse par caisse.
- **Commissions d'artisan** : ce que coûte chaque commission à l'hôtel des ventes (objet demandé plus commission), de la moins chère à la plus chère ; où les livrer, et lesquelles sont déjà faites.
- **Rouleaux d'étoffe** : rouleau acheté ou étoffes à tisser.
- **Fenêtre de métier** : la fenêtre du jeu rhabillée, avec la chance de monter en compétence.
- **Recettes à apprendre** : les recettes qui te manquent dans le métier ouvert, et où les obtenir (entraîneur, marchand, butin, quête).

**Interface** (les fenêtres du jeu rhabillées, pas remplacées)
- Cadre du joueur façon cadre d'origine (portrait du jeu dans un anneau, nom, vie, ressource), peint au thème de la classe, aux mêmes dimensions pour toutes les classes ; petit cadre du familier. La cible et le focus gardent le cadre du jeu.
- Micro-menu, barre des sacs, compteur de dégâts, infobulles, fenêtre de discussion.
- **Camelote** : les objets gris vendus d'eux-mêmes dès qu'un marchand s'ouvre.
- **Favoris** : des objets marqués d'un Alt + clic droit (cadre et étoile sur l'icône), verrouillés chez un marchand et pendant un désenchantement, rachetés s'ils partent quand même.

**Découverte**
- **Livres de bibliothèque** : où ils sont, lesquels te manquent, à qui les rendre.
- **Sac de couchage** : la chaîne cachée en sept étapes.
- **Entraînement** : les sorts de ta classe, quand les apprendre et pour combien.

## Commandes

`/ljw` ouvre la fenêtre de réglages. `/ljw aide` liste toutes les commandes : chaque réglage de la fenêtre a aussi la sienne.

## Addons facultatifs

- **Auctionator** : fournit les prix de l'hôtel des ventes aux modules de métiers. Sans lui, seuls les prix des marchands sont connus.
- **WeakAuras_SharedMedia** : fournit les sons des alertes, joués depuis son dossier. Sans lui, les alertes sont muettes ou utilisent un son du jeu.

## État du projet

Addon personnel, écrit pour un seul joueur et testé sur son seul client. Il n'y a pas de tests automatiques ; certaines parties n'ont été vérifiées que par relecture. À utiliser en connaissance de cause.

## Licences et origine des données

- **Code** : licence MIT, voir [LICENSE](LICENSE).
- **Polices** : Oxanium, sous licence SIL Open Font License, voir [Fonts/OFL.txt](Fonts/OFL.txt).
- **Données du jeu** (dossier `Data` et quelques tables dans le code) : seuils de recettes, longueurs des trajets de vol, prix des marchands, livres de bibliothèque, étapes du sac de couchage, sorts de classe, recettes de métier et leurs sources. Elles ont été reprises de l'addon [NaowhForever](https://github.com/naowh-gaming/NaowhForever), qui les tient lui-même du jeu et, pour les prix des sorts, de What's Training (licence MIT, Sveng). Les noms français ont été vérifiés sur Wowhead. Ces données décrivent le jeu ; la licence MIT ci-dessus ne porte que sur le code de ce dépôt.
- Plusieurs modules reprennent des idées de NaowhForever (minuteur de vol, planificateur d'entraînement, livres, sac de couchage) de PriestShieldVisual (pile d'absorption) et de LitanyOfLightTracker (Cheytac Heals, licence MIT : suivi de la Litanie de Lumière). Le code a été réécrit.

World of Warcraft est une marque de Blizzard Entertainment. Ce projet n'est affilié ni à Blizzard ni aux auteurs des addons cités.
