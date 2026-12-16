# Party — jeu de mini-jeux multijoueur (Godot 4.7 + GodotSteam)

## Démarrage rapide

1. Ouvrir le projet avec **Godot 4.7.2** (le client **Steam** doit être lancé pour le jeu en ligne).
2. `F5` : menu principal.
3. **Tester seul sur un PC** (sans Steam) : *Débogage ▸ Personnaliser l'exécution des instances ▸ 2 instances*,
   puis « Héberger (local) » dans l'une et « Rejoindre (local) » dans l'autre (bloc visible uniquement en build de debug).

Extensions installées dans `addons/` : **GodotSteam 4.15 (GDExtension)** et **SteamMultiplayerPeer** (expressobits).
L'App ID utilisé est **480 (Spacewar)** : remplacez-le dans `src/core/game_config.gd` quand vous aurez le vôtre.

Git : `.godot/` (cache d'import), `executable/` (exports) et `tests/` ne sont pas versionnés. Les
binaires GodotSteam d'`addons/` le sont (le projet s'ouvre directement après un clone).

## Architecture

```
src/
├─ autoloads/            Singletons (ordre de chargement = project.godot)
│  ├─ settings.gd          Paramètres (user://settings.cfg), application immédiate
│  ├─ steam_service.gd     Init Steam, pseudo, avatars
│  ├─ network.gd           Session P2P (Steam ou ENet), handshake + mot de passe, liste des joueurs
│  ├─ match_manager.tscn   Déroulement d'une partie (machine à états répliquée)
│  ├─ lobby_service.gd     Lobbies Steam : création, recherche, invitations
│  ├─ reactions.gd         Réactions (émotes) en partie : relais serveur + bots
│  ├─ dialogs.tscn         Messages, saisie de mot de passe, écran « connexion… »
│  ├─ scene_router.tscn    Navigation entre écrans (fondu) + réactions aux évènements de session
│  └─ achievements.gd      Succès Steam du joueur local (+ sauvegarde locale, cosmétiques possédés)
├─ core/
│  ├─ state_machine/       StateMachine + State génériques (nœuds)
│  ├─ settings/            InputBindings : actions, remappage, sauvegarde
│  ├─ net/                 PlayerInfo, LobbyConfig, LobbyListing
│  ├─ cosmetics.gd         Catalogue des cosmétiques (chapeaux, traînées, montures)
│  └─ game_config.gd       Constantes (App ID, couleurs, limites…)
├─ match/states/         États de MatchManager : Idle, Vote, Intro, Playing, RoundResult, MatchEnd
├─ minigames/
│  ├─ minigame.gd          Classe de base de tous les mini-jeux
│  ├─ minigame_catalog.tres  Liste des mini-jeux tirés au sort
│  ├─ common/player_input.gd Commandes joueur répliquées (réutilisable)
│  ├─ common/character_model.gd Personnage animé partagé (héros KayKit selon l'emplacement du joueur)
│  ├─ common/ghost/         Fantôme farceur (joueurs éliminés), activé par mini-jeu
│  ├─ common/cosmetics/     Chapeaux (HatFactory) et traînées (CosmeticTrail)
│  ├─ sumo_joust/          « Joute sur la banquise » : faire tomber les autres de l'iceberg (glace glissante)
│  ├─ marble_guard/        « Gardiens des billes » : protéger son but, renvoyer les billes aux autres
│  ├─ freeze_race/         « Un, deux, trois… soleil ! » : courir quand la statue compte, se figer sinon
│  ├─ slot_race/           « Course sur rails » : voitures sur rail, doser accélérateur et frein
│  ├─ absurd_quiz/         « Quiz absurde » : questions pièges et symboles à retrouver, le plus rapide fait perdre une vie
│  ├─ spin_sweeper/        « Le Tourniquet » : se déplacer, se bousculer, sauter / se baisser face aux bras qui tournent
│  ├─ rising_tide/         « Marée montante » : grimper une tour de plateformes (vue de côté) avant que l'eau monte
│  ├─ paint_hop/           « Saute-Peinture » : sauter de case en case pour les peindre, encaisser avec les pots d'or
│  ├─ blast_maze/          « Labyrinthe explosif » : bombes en croix, caisses, bonus, dernier survivant
│  ├─ echo_loop/           « Échos » : chaque joueur laisse un fantôme qui rejoue son trajet en boucle
│  ├─ rope_pit/            « Tire-Corde » : tir à la corde à plusieurs autour d'une fosse de lave
│  ├─ pursuit_ring/        « Course-poursuite » : piste circulaire, alterner deux touches pour rattraper le coureur de devant
│  ├─ bumper_race/         « Autos tamponneuses » : course de 3 tours sur un circuit flottant sans rambarde, éjecter les autres
│  └─ sky_golf/            « Golf des nuages » : tous sur le même trou en même temps, éjecter les balles des autres
└─ ui/                   Menus, salon, paramètres, garde-robe, scène de jeu, thème
localization/translations.csv   FR / EN / ES / DE (clés en MAJUSCULES)
assets/                         Modèles, sons, police (voir assets/CREDITS.md)
```

### Principes

- **Le serveur (l'hôte, peer 1) fait autorité.** Les clients envoient leurs commandes ; l'hôte simule
  et réplique (MultiplayerSpawner / MultiplayerSynchronizer). Les changements de phase passent par RPC.
- **Signaux partout** : l'interface n'a aucune règle de jeu, elle écoute `Network`, `MatchManager`, etc.
- **Machines à états** : déroulement de la partie (`MatchManager`) et comportement des cavaliers
  (`Move`, `Dash`, `Stunned`, `Eliminated`).
- **Textes** : toujours une clé de traduction (`"MENU_PLAY"`), jamais de texte en dur.

### Flux de connexion

1. L'hôte crée un lobby Steam → `Network.host_steam()`.
2. Un joueur rejoint le lobby (liste, invitation Steam, ou `+connect_lobby`), se connecte en P2P au propriétaire.
3. Il envoie un *handshake* (version, mot de passe, pseudo) ; l'hôte l'accepte ou le refuse avec une raison.
4. L'hôte diffuse la liste des joueurs à tous.


## Jouer seul / bots

- **Menu ▸ Jouer en solo** : session sans réseau (fonctionne même sans Steam) avec 3 bots « Normal ».
- **Menu ▸ Tester un mini-jeu** : choix d'un mini-jeu, du nombre de bots et de leur difficulté ; lance
  directement une partie solo où ce mini-jeu est joué à chaque manche (`MatchManager.forced_minigame_id`).
- Dans le salon, l'hôte peut aussi choisir « Mini-jeux aléatoires » ou imposer un mini-jeu précis.
- Dans n'importe quel salon, l'hôte peut **ajouter des bots** (Facile / Normal / Difficile) et les retirer.
  Si un humain rejoint un salon plein, un bot lui cède automatiquement sa place.
- Un bot est un `PlayerInfo` avec un `peer_id` négatif, simulé par l'hôte. Il utilise le même
  `PlayerInput` qu'un joueur : une IA propre à chaque mini-jeu écrit `move_direction` et appelle
  `press_action()` (ou maintient une action avec `set_held()`). Joute : `src/minigames/sumo_joust/rider/sumo_bot_brain.gd` ;
  Gardiens des billes : `src/minigames/marble_guard/paddle/marble_bot_brain.gd` ;
  Un, deux, trois… soleil ! : `src/minigames/freeze_race/runner/freeze_bot_brain.gd`
  Course sur rails : `src/minigames/slot_race/car/slot_bot_brain.gd`
  Quiz absurde : `src/minigames/absurd_quiz/quiz_bot_brain.gd`
  Le Tourniquet : `src/minigames/spin_sweeper/jumper/sweep_bot_brain.gd`
  Marée montante : `src/minigames/rising_tide/climber/tide_bot_brain.gd`
  Saute-Peinture : `src/minigames/paint_hop/hopper/paint_bot_brain.gd`
  Labyrinthe explosif : `src/minigames/blast_maze/runner/blast_bot_brain.gd`
  Échos : `src/minigames/echo_loop/runner/echo_bot_brain.gd`
  Tire-Corde : `src/minigames/rope_pit/puller/rope_bot_brain.gd`
  (profils de difficulté en haut du fichier).

## Interface (style arcade cartoon)
- Thème global : `src/ui/theme/main_theme.tres`, **généré** par `tools/build_theme.gd` (palette en
  haut du script, icônes — interrupteurs, curseurs, flèches — dessinées par le script et intégrées
  au thème). Après modification : `godot --headless --path . -s tools/build_theme.gd`.
- Variations utilisables via `theme_type_variation` : boutons `ButtonOrange`, `ButtonGreen`,
  `ButtonCyan`, `ButtonPink`, `ButtonRed`, `ButtonBig` (violet par défaut) ; textes `TitleLabel`,
  `HeaderLarge/Medium/Small`, `HintLabel`, `RibbonLabel` (ruban de titre), `BubbleLabel` (bulle
  d'aide), `ChipLabel` (pastille) ; panneaux `CardPanel`, `EmptySlot`.
- `src/ui/common/ui_juice.gd` : animations des boutons (survol / focus / clic) et apparitions en
  cascade ; `UiJuice.attach(écran)` dans le `_ready` d'un écran. `menu_confetti.gd` : confettis
  décoratifs ; `menu_background.gdshader` : fond à rayons et trame de points.
- Salon : la colonne « Comment jouer / Mini-jeux » est dans un `ScrollContainer` (la liste des
  mini-jeux grandit avec le catalogue) ; les pastilles sont créées dans `lobby_room.gd`.
- Menu principal interactif (`src/ui/main_menu/`, construit par `MainMenu._build_toys`) :
  - `bouncy_title.gd` (`BouncyTitle`) : une étiquette par lettre ; survol = petit saut, clic = écrasement
    gélatineux + son. **Secret** : cliquer toutes les lettres dans l'ordre (moins de 1,6 s entre deux
    clics) → `secret_found` → « mode fête » (pluie de confettis, vague du titre, héros qui danse).
  - `menu_hero.gd` (`MenuHero`) : le héros du joueur (avec son chapeau) sur une île flottante
    (`SubViewport`). Il suit la souris du regard, s'occupe tout seul, saute et parle quand on clique ;
    4 clics rapides font s'envoler son chapeau (ou lui donnent le tournis). Flèches ‹ › = changer de
    héros (enregistré dans `general/character`) ; `refresh()` après la garde-robe.
  - `click_confetti.gd` (`ClickConfetti`) : clic dans le vide = explosion de confettis avec compteur de
    combo « xN ». Chaque explosion compte pour le succès secret `ACH_CONFETTI` (100).


## Réactions (émotes)
- Pendant une partie, chaque joueur peut envoyer une réaction : **1** rire, **2** colère, **3** larmes,
  **4** cœur « GG » (pavé numérique aussi ; manette : croix directionnelle ↑ → ↓ ←). Remappables dans
  Paramètres ▸ Contrôles (actions `emote_1` à `emote_4`). Rappel affiché dans l'écran d'intro de chaque manche.
- `src/autoloads/reactions.gd` (autoload `Reactions`) : le client demande au serveur, qui limite la
  cadence (0,7 s) puis diffuse ; signal `reaction_shown(peer_id, reaction)`. Les bots réagissent
  parfois aux fins de manche (le gagnant se moque ou dit GG, les autres râlent).
- Affichage : `src/ui/game/game.gd` fait apparaître une bulle sous la pastille du joueur dans le
  tableau des scores (rebond, dandinement, puis envol), avec un petit son. Les icônes sont dessinées
  en code (`src/ui/common/reaction_icon.gd`, pas d'emoji : la police n'en a pas).

## Décors
Chaque mini-jeu a un décor purement visuel (graine fixe, identique sur tous les pairs), construit
au chargement par un nœud `Scenery` dont le mini-jeu appelle `build()`. Les nouveaux décors étendent
`src/minigames/common/scenery_kit.gd` (`SceneryKit` : formes simples colorées + cache de matériaux).
- Joute sur la banquise : `sumo_joust/environment/sumo_joust_scenery.gd` — neige qui tombe, manchots qui se dandinent, igloo (en plus des banquises et icebergs de la scène).
- Gardiens des billes : bureau d'enfant géant (voir plus bas).
- Un, deux, trois… soleil ! : `freeze_race/environment/freeze_race_scenery.gd` — fête de village : fanions, moulin, village, montgolfière, pique-nique, ballons, fleurs.
- Course sur rails : `slot_race/environment/slot_race_scenery.gd` + `mowed_grass.gdshader` — pelouse tondue, tribunes et public qui sautille, drapeaux, pneus, étang, podium (placés d'après `get_bounds()` du circuit).
- Quiz absurde : `absurd_quiz/environment/absurd_quiz_scenery.gd` + `stage_floor.gdshader` + `led_wall.gdshader` — plateau télé : sol néon, mur LED, ampoules en chenillard, projecteurs qui balaient, public avec bâtons lumineux.
- Le Tourniquet : `spin_sweeper/environment/spin_sweeper_scenery.gd` + `pool_water.gdshader` — piscine de parc aquatique : carrelage et reflets, bouées, canard, ballon, toboggan, transats, parasols, palmiers.
- Marée montante : `rising_tide/environment/rising_tide_scenery.gd` — la mer du fond monte avec la marée (`follow(camera_y, water_level)`) et engloutit falaise, phare et îles ; nuages, montgolfières et mouettes en parallaxe infinie pendant l'ascension.
- Saute-Peinture : `paint_hop/environment/paint_hop_scenery.gd` + `paint_cloth.gdshader` — atelier de peintre : bâche tachée, tube qui coule, pot et pinceaux, palette, ruban de masquage.
- Labyrinthe explosif, Échos, Tire-Corde : carrière, espace, volcan tropical (voir leurs sections).
- Course-poursuite : `pursuit_ring/environment/pursuit_ring_scenery.gd` — chapiteau de cirque : bordures rayées, podium au ballon étoilé, gradins de spectateurs qui sautillent, toile rayée, fanions, projecteurs qui balaient.
- Autos tamponneuses : `bumper_race/environment/bumper_race_scenery.gd` — fête foraine de nuit loin sous le circuit : grande roue et manège qui tournent, stands aux toits rayés, guirlandes d'ampoules ; lanternes qui flottent autour de la piste (bords en néon rose / cyan dans `bumper_track.gd`).
- Golf des nuages : `sky_golf/environment/sky_golf_scenery.gd` — coucher de soleil rose au-dessus d'une mer de nuages qui dérivent, dessous rocheux sous chaque dalle de green, îlots avec arbres et cascades, oiseaux.

## Vote du mini-jeu
Avant chaque manche, `MatchManager.server_next_round()` tire `GameConfig.VOTE_CHOICES` (3) mini-jeux dans
le sac (`MinigameCatalog.pick_candidates`, le dernier joué n'est proposé qu'en dernier recours) et passe
à l'état **Vote** (`src/match/states/match_vote_state.gd`) :
- L'interface `VoteScreen` (`src/ui/game/vote_screen.gd`, construite en code, sous le tableau des scores)
  montre une carte par proposition (titre, description, avatars des votants). ←/→ ou la souris pour
  choisir, Espace / A ou clic pour voter ; on peut changer d'avis.
- Les voix passent par le serveur (`MatchManager.cast_vote` → `server_register_vote` → `_rpc_set_votes`).
  Les bots votent au hasard après 1,5 à 6 s.
- Clôture au bout de `GameConfig.VOTE_DURATION` (12 s), ou 1,2 s après que tout le monde a voté. Égalité
  (ou aucun vote) : tirage au sort parmi les ex æquo, montré par une roulette ; puis le gagnant sort du
  sac (`mark_played`) et l'introduction commence.
- Dans le salon, l'hôte choisit le mode : « Vote des joueurs » (par défaut, `MatchManager.vote_enabled`),
  « Mini-jeux aléatoires » (tirage direct) ou un mini-jeu imposé.

## Fantômes farceurs
Dans tous les mini-jeux à élimination, un joueur éliminé revient en **fantôme**
(`src/minigames/common/ghost/party_ghost.gd` + `.tscn`) : il se déplace avec les commandes habituelles et,
toutes les 4,5 s, **souffle** (action principale) sur la zone visée (anneau = portée). Panneau d'aide à
gauche pour le joueur local (texte propre au mini-jeu : `ghost_hint_key()`) ; les bots éliminés ont une
petite IA (suivent une cible et soufflent dès qu'une cible passe dans la zone).
- La classe `Minigame` gère tout (nœud `Ghosts` — variable `_ghost_layer` — + `MultiplayerSpawner` créés
  au `setup`, nettoyage au despawn / départ d'un joueur). Un mini-jeu active les fantômes en redéfinissant
  `ghosts_enabled()`, appelle `server_make_ghost(peer_id, position)` à l'élimination et définit l'effet dans
  `_server_ghost_blast(peer, point)` ; au besoin `ghost_bounds()`, `ghost_height()`, `ghost_blast_radius()`,
  `ghost_targets()` (cibles des IA), `ghost_hint_key()`.
- **Vue de côté** (`ghost_side_view()` → true) : le fantôme se déplace dans le plan (x, y) face à la
  caméra, `ghost_bounds()` décrit alors une zone (x, y), et le souffle part du fantôme lui-même.
- Effets :
  - Joute = cavaliers repoussés et sonnés (`GHOST_PUSH` 6) ; Autos = voitures poussées de côté (7) ;
    Tourniquet = joueurs bousculés (5,5, apparition 1,2 s après le dernier plouf) ; Golf = coup de vent sur
    les balles (4,5 m/s, ne compte pas comme un choc).
  - Course-poursuite = les coureurs sous le fantôme trébuchent (`GHOST_STUMBLE` 0,6 s, perdent leur élan).
  - Tire-Corde = les tireurs proches perdent 45 d'endurance (`GHOST_STAMINA_DRAIN`, épuisés à 0).
  - Échos = coureurs projetés (`GHOST_PUSH` 11, peut-être sur un écho).
  - Gardiens des billes = billes déviées loin du fantôme et accélérées de 15 % (`GHOST_DEFLECT` 0,8) ; le
    fantôme devient le dernier « tireur » de la bille.
  - Labyrinthe explosif = coureurs étourdis 0,9 s (`stun_left` du coureur) et mèche des bombes voisines
    raccourcie à 0,7 s (`GHOST_FUSE`).
  - Marée montante (vue de côté) = grimpeurs proches sonnés (`get_stomped()`) ; la zone va de l'eau + 1 m
    à 5 m au-dessus du premier grimpeur, et la caméra du joueur local suit son fantôme.
  - Quiz absurde (vue de côté, fantômes flottant devant le décor, plan z = −18) = le souffle **tache
    d'encre** les quatre réponses du joueur en tête (au hasard entre ex æquo) pendant 3 s (`INK_TIME`,
    classe interne `InkSplat`) ; hors question, l'encre attend la question suivante. Un bot taché répond
    3 s plus tard (`QuizBotBrain.on_ink`).
- Pas de fantômes dans les jeux sans élimination (Soleil, Course sur rails, Saute-Peinture).

## Succès Steam
Autoload `Achievements` (`src/autoloads/achievements.gd`, chargé en dernier). Chaque pair détecte **ses**
succès à partir d'évènements déjà diffusés à tous (fins de manche de `MatchManager`, RPC `call_local` des
mini-jeux) : aucun échange réseau en plus, et les bots sont naturellement ignorés.
- `unlock(id)` : mémorise dans `user://achievements.cfg` puis `Steam.setAchievement` + `storeStats` ; sans
  Steam, petite notification en jeu (en haut à droite) à la place de celle de l'overlay. Au démarrage,
  les succès gagnés hors ligne sont reportés sur Steam.
- `add_progress(stat, n, objectif, id)` : compteur permanent (dans le même fichier, pas de stats Steam à
  configurer), avec `indicateAchievementProgress` tous les 20 %. `bump_round(clé)` : compteur de la manche
  (remis à zéro à chaque `minigame_began`).
- **À créer à l'identique dans Steamworks** (App Admin ▸ Stats & Achievements, puis publier) — noms et
  descriptions traduits dans `translations.csv` (`<ID>_NAME` / `<ID>_DESC`) :

  | Nom d'API | Condition | Détection |
  |---|---|---|
  | `ACH_FIRST_WIN` | Gagner un mini-jeu | `round_finished` |
  | `ACH_CHAMPION` | Gagner une partie | `match_ended` |
  | `ACH_PARTY_ANIMAL` | Jouer 50 mini-jeux | `minigame_began` (compteur) |
  | `ACH_TOURIST` | Jouer à chaque mini-jeu du catalogue | `minigame_began` (section `played`) |
  | `ACH_POLTERGEIST` | Souffler 25 fois en fantôme | `PartyGhost._rpc_blast` (local) |
  | `ACH_GOLF_SNIPER` | Éjecter 3 balles dans une partie de Golf des nuages | `SkyGolf._rpc_knocked_out` |
  | `ACH_JOUST_UNTOUCHED` | Gagner la Joute sans être touché | `SumoRider._rpc_hit_feedback` + fin de manche |
  | `ACH_BOMBER` | Faire exploser 3 joueurs dans une partie du Labyrinthe | `BlastMaze._rpc_eliminated` |
  | `ACH_TIDE_CLIMBER` | Grimper à 40 m à la Marée montante | HUD local de `RisingTide` |
  | `ACH_QUIZ_BRAIN` | 5 bonnes réponses dans un même quiz | `AbsurdQuiz._rpc_answer_result` |
  | `ACH_CONFETTI` (secret) | 100 explosions de confettis dans le menu | `MainMenu._input` |
- Les succès de `Achievements.SECRET` sont à marquer **cachés** dans Steamworks ; la garde-robe
  n'affiche pas leur condition tant qu'ils sont verrouillés.
- Avec l'App ID de test 480 (Spacewar), ces succès n'existent pas : les appels Steam échouent sans
  conséquence (le fichier local, lui, est à jour).
- Ajouter un succès : une constante + entrée dans `LIST`, les deux clés de traduction, l'appel à
  `unlock` / `bump_round` / `add_progress` au bon endroit, et le créer dans Steamworks.
## Cosmétiques (garde-robe)
Chapeaux, traînées et montures de joute, débloqués par les succès Steam. Bouton **Garde-robe** dans le
menu principal et dans le salon.
- Catalogue : `src/core/cosmetics.gd` (`Cosmetics` : enums `Kind` / `Hat` / `Trail` / `Mount`, listes
  `HATS`, `TRAILS`, `MOUNTS` avec clé de traduction et succès qui débloque — `&""` = offert).
  `Achievements.owns(kind, index)` / `owned_or_default()` disent ce que le joueur local possède ; la
  notification de succès liste aussi les objets débloqués (`Cosmetics.rewards_of`).
- Réseau : `PlayerInfo.hat / trail / mount` (dans `to_dict`, bornés par `Cosmetics.clamp_index`). Choix
  retenus dans les paramètres (`general/hat`, `trail`, `mount`), envoyés dans le handshake
  (`Network.local_cosmetics()`, ramenés à ce qui est possédé) et modifiables en salon
  (`Network.set_local_cosmetic` → `server_set_cosmetics`). Les bots s'habillent au hasard (y compris avec
  des objets verrouillés : ça donne envie).
- Rendu, automatique partout où `CharacterModel.set_player(info)` est appelé (jeux, portraits, podium…) :
  - Chapeaux : `src/minigames/common/cosmetics/hat_factory.gd` (`HatFactory.build`, formes simples en
    code, sur un `BoneAttachment3D` « HatSlot » de l'os `head` ; repère : sommet du crâne `TOP`, visage
    vers −z). Les couvre-chefs d'origine (casque du chevalier, chapeau du mage, bonnet d'ours du
    barbare : `CharacterModel.HEADWEAR`) sont masqués quand un chapeau est porté.
  - Traînées : `cosmetic_trail.gd` (`CosmeticTrail`, `CPUParticles3D` en coordonnées globales, émet
    au-delà de 1,2 m/s d'après sa propre position : rien à faire dans les mini-jeux).
  - Montures : `PolarBear.species` (ours polaire, panda = même ours recoloré, manchot géant couché sur le
    ventre), réglé par `SumoRider.configure` depuis `info.mount`.
- Interface : `src/ui/wardrobe/wardrobe_panel.gd` (`WardrobePanel.open_in(parent, on_closed)`, onglets,
  cartes Équipé / Verrouillé, encadré « comment le débloquer », Échap pour fermer, PageHaut/Bas pour
  changer d'onglet) et `wardrobe_preview.gd` (aperçu 3D : socle tournant, course en rond pour les
  traînées, cavalier sur sa monture ; le survol fait essayer, même un objet verrouillé).

| Objet | Succès |
|---|---|
| Chapeau de fête, Bonnet à pompon, Poussière, Ours polaire | offerts |
| Haut-de-forme, Confettis, Panda | `ACH_FIRST_WIN` |
| Couronne, Arc-en-ciel | `ACH_CHAMPION` |
| Casquette à hélice, Étincelles | `ACH_PARTY_ANIMAL` |
| Casque viking | `ACH_BOMBER` |
| Auréole, Feux follets | `ACH_POLTERGEIST` |
| Toque de chef | `ACH_QUIZ_BRAIN` |
| Casquette de marin, Bulles | `ACH_TIDE_CLIMBER` |
| Fleur | `ACH_TOURIST` |
| Casquette de golf | `ACH_GOLF_SNIPER` |
| Manchot géant | `ACH_JOUST_UNTOUCHED` |
| Chapeau de bouffon | `ACH_CONFETTI` (secret) |

Ajouter un objet : une entrée dans l'enum et la liste de `Cosmetics`, son rendu (`HatFactory` /
`CosmeticTrail._build` / `PolarBear`), et la clé de traduction.

## Fin de partie
Quand un joueur atteint le nombre de victoires, la scène de jeu remplace le dernier mini-jeu par un podium 3D
(`src/ui/game/podium_stage.gd`, `PodiumStage` étend `SceneryKit`) et superpose `MatchEndScreen`
(`src/ui/game/match_end_screen.gd`, construit en code).
- Podium sur une scène ronde avec rayons qui tournent : révélation du 3e, du 2e puis du gagnant (pop + confettis), couronne flottante, projecteur et pluie de confettis ; les autres attendent au pied du podium, le dernier s'effondre.
- Distinctions humoristiques (`src/match/match_awards.gd`, max 4) : Premier sang, Inarrêtable (série), Spécialiste (même mini-jeu gagné plusieurs fois), Moulin à paroles (réactions), Touriste (aucune manche), Éternel second. Calculées sur chaque pair à partir de `MatchManager.round_history` et `Reactions.counts`.
- Hôte : « Revanche ! » (`MatchManager.server_rematch()` → signal `match_restarted`, scores à zéro, manche 1 sans repasser par le salon) ou « Retour au salon ». Retour automatique après `MatchManager.MATCH_END_DURATION` (30 s, compte à rebours affiché).

## Assets

Modèles, sons et police : voir `assets/CREDITS.md` (Kenney, CC0 ; police Lilita One, OFL).

## Ajouter un mini-jeu

1. Créer `src/minigames/mon_jeu/` avec une scène dont le script **étend `Minigame`**.
2. Surcharger `_on_setup`, `_on_server_spawn`, `_on_begin`, `_on_stop`, `_on_server_player_left`, `_on_server_despawn`.
3. Appeler `server_finish(peer_id_du_gagnant)` (ou `server_finish(DRAW)`) côté serveur.
4. Créer une `MinigameDefinition` (.tres) et l'ajouter à `minigame_catalog.tres`.
5. Ajouter les clés de texte (titre, description, commandes) dans `translations.csv`.
6. Pour les bots : ajouter un nœud « cerveau » côté serveur qui pilote le `PlayerInput` des joueurs bots.
7. Mini-jeu à élimination : activer les fantômes farceurs (voir plus haut, `ghosts_enabled()`…).

## Mini-jeux

### Joute sur la banquise (`sumo_joust`)
Cavaliers sur un iceberg qui fond. La glace glisse : `acceleration` / `friction` faibles dans
`sumo_rider.gd` (l'IA anticipe sa glissade avec la distance de freinage v² / 2a).
Montures : des **ours polaires** construits en code (`rider/polar_bear.gd`, aucun modèle externe) —
couverture de selle drapée et collier à la couleur du joueur, sangle dorée ; les pattes marchent en
diagonale selon la vitesse (calculée depuis la position, donc aussi chez les clients), la tête
dodeline et l'ours respire à l'arrêt.

### Gardiens des billes (`marble_guard`)
Arène polygonale (un côté par joueur, minimum 4 ; les côtés libres sont des murs). Chaque joueur
voit l'arène depuis son but et déplace son vaisseau à gauche / droite ; l'action « Frapper »
renvoie la bille plus vite. L'angle de renvoi dépend du point d'impact sur le vaisseau (on peut viser).
4 vies, dernier gardien en lice gagnant ; après 30 s, des billes supplémentaires entrent en jeu.
- `marble_arena.gd` : géométrie (normales / tangentes des côtés) et visuels générés par code.
- `marble_guard.gd` : simulation des billes par le serveur (cercle contre segments/capsules),
  billes et vaisseaux répliqués par `MultiplayerSpawner` + `MultiplayerSynchronizer`.
- `paddle/` : vaisseau (états Move / Smash / Out) et IA (prédit le point d'arrivée, rebonds compris,
  et vise un adversaire ; en difficile elle cible le joueur le plus faible).
- `environment/marble_guard_scenery.gd` + `table_wood.gdshader` : décor purement visuel : l'arène est un jeu
  posé sur un bureau de salle de jeux, vu en géant (tour de cubes, crayons, sac de billes renversé, dés,
  livres, toupie qui tourne, camion, lampe de bureau). Les jouets s'écartent si l'arène grandit.

### Un, deux, trois… soleil ! (`freeze_race`)
Pendant que la statue compte (dos tourné), on avance en **alternant** les deux touches d'action
(appuyer deux fois sur la même ne fait pas avancer). Au « Soleil ! », la statue se retourne :
tout appui après un court délai de grâce renvoie 7 m en arrière, et chacun doit taper une
combinaison de 3 touches (lettres au clavier, croix directionnelle à la manette) avant 2 s.
- Phases de la statue : `StateMachine` serveur (`phases/` : Idle, Counting, Watching) ; les
  règles de chaque phase sont dans son état, les clients suivent via `_rpc_phase`.
- La combinaison n'est envoyée qu'au joueur concerné (`rpc_id`) ; les lettres sont lues avec
  `key_label` (indépendant de la disposition AZERTY / QWERTY) et validées par le serveur.
  Les lettres servant à avancer (si on a remappé les actions sur des lettres) sont exclues.
- Les IA estiment la durée du décompte avec une erreur, comme un humain : elles se font
  parfois surprendre.

### Course sur rails (`slot_race`)
Voitures sur rail : on ne gère que l'accélérateur (action principale / ↑) et le frein (action
secondaire / ↓), **maintenus**. Dans un virage, l'accélération latérale v²/R au-delà de
l'adhérence remplit une jauge de dérapage ; pleine, la voiture sort de la piste et repart
arrêtée 2 s plus tard. Premier à boucler 4 tours gagnant (au temps limite : le plus avancé).
- `slot_track.gd` : tracé généré par segments (droites + arcs, avec une chicane) suivis par une
  « tortue », échantillonné tous les 25 cm (position, direction, courbure) ; maillage par code.
  Toutes les voitures roulent physiquement sur la ligne centrale : les couloirs ne sont qu'un
  décalage visuel, la course est donc équitable quel que soit le couloir.
- `car/` : voiture (états Racing / Off / Finished), seules `distance`, `speed`, `slip`, `is_off`
  sont répliquées ; les clients extrapolent la position. L'IA calcule la vitesse maximale
  permettant de freiner à temps pour chaque virage à venir et en vise une fraction (« audace »).
- Les actions maintenues passent par `PlayerInput.held_actions` (masque de bits répliqué) :
  un mini-jeu qui s'en sert l'ajoute à son `MultiplayerSynchronizer` de commandes.

### Quiz absurde (`absurd_quiz`)
Questions dont la réponse est dans l'énoncé (« De quelle couleur était le cheval blanc
d'Henri IV ? ») ou symbole à retrouver parmi quatre presque identiques. Réponses en losange
(↑ → ↓ ←, croix ou Y B A X, ou clic). Le premier à répondre juste choisit qui perd une vie ;
une mauvaise réponse bloque jusqu'à la question suivante. 3 vies (2 au-delà de 4 joueurs),
dernier en vie gagnant ; après 25 questions, le plus de vies l'emporte.
- Phases serveur (`phases/` : Idle, Ready, Question, Target, Reveal) ; tout passe par RPC.
  Ready = décompte « 3, 2, 1 » avant chaque question (sauf la première, déjà précédée du
  « Partez ! » général). Durées réglables dans l'inspecteur : `ready_time`, `question_time`, `reveal_time`.
- `quiz_questions.gd` : 20 questions (`QUIZ_Qnn` / `QUIZ_Ann` / `QUIZ_Rnn` dans translations.csv).
  Les mauvaises réponses sont générées **sur chaque pair dans sa langue** à partir d'une graine
  commune : rimes écrites à la main (`QUIZ_Rnn`, « - » si aucune) ou fautes d'orthographe
  automatiques (lettre doublée, voyelle changée, pluriel, inversion…). Le serveur ne connaît
  que l'emplacement de la bonne réponse. Ajouter une question = 3 lignes dans le CSV + `COUNT`.
- `quiz_glyph.gd` / `quiz_glyph_view.gd` : symboles abstraits (4 formes sur une grille 3 × 3),
  chaque intrus diffère du modèle par un seul détail (couleur voisine, forme proche, rotation,
  déplacement ou échange de deux formes).

### Le Tourniquet (`spin_sweeper`)
Les joueurs se déplacent librement sur une plateforme ronde ; au centre, des bras en mousse tournent :
les bras **bas** (orange) se sautent (action principale), les bras **hauts** (violets) s'esquivent
en se baissant (action secondaire maintenue ; on avance alors au ralenti). Foncer sur un autre joueur
le bouscule (pas de touche dédiée) ; baissé, on est plus stable. La vitesse augmente, des bras
s'ajoutent (`ARM_SCHEDULE`) et le sens s'inverse parfois, annoncé 1,2 s avant. **Un bras ne coûte pas de
vie : il projette** le joueur dans le sens de la rotation (un peu vers l'extérieur), avec une force =
vitesse du bras à cet endroit × `ARM_PUSH_GAIN` (bornée par `ARM_PUSH_MIN` / `ARM_PUSH_MAX`) : près du
centre on encaisse, près du bord on vole. Éjecté de la plateforme (par un bras ou une bousculade)
= plouf, une vie en moins, retour 2 s plus tard sur un point libre (invulnérable 1,2 s) ; 3 vies, dernier
en lice gagnant (au bout de 120 s : le plus de vies).
- Tout est simulé par le serveur (position, saut, bousculades) ; position, hauteur et états des
  joueurs sont répliqués. Le premier bras laisse 1,5 s de répit au départ.
- Collisions bras / joueur : distance entre les pieds et le segment du bras (± rayon du bras + du
  corps), puis hauteur des pieds (bras bas) ou de la tête (bras haut). Près du centre, les bras
  passent plus lentement : on reste plus longtemps exposé.
- Bousculade : les deux joueurs sont séparés et chacun transmet à l'autre sa vitesse d'approche
  (× `BUMP_GAIN`), avec un court instant de contrôle réduit pour la victime.
- `jumper/` : joueur (états Stand / Jump / Duck / Knocked / Out).
- La rotation est intégrée sur chaque pair et recalée par RPC toutes les 0,2 s.
- L'IA garde une bonne distance du bord et des autres, calcule l'arrivée de chaque bras à sa position
  réelle pour sauter / se baisser, et charge parfois un adversaire proche du bord (réflexes,
  précision et agressivité selon la difficulté).

### Marée montante (`rising_tide`)
Vue de côté (déplacement dans le plan XY) : les joueurs grimpent une tour de plateformes pendant
que l'eau monte. Plateformes traversables par le dessous, saut plus haut en maintenant la touche
(« coyote time » et saut mémorisé un court instant), ↓ pour se laisser tomber à travers une
plateforme. Atterrir sur la tête d'un adversaire le sonne 0,6 s (pas de ré-écrasement tant qu'il
est sonné). Englouti = éliminé ; le dernier hors de l'eau gagne (si les derniers coulent ensemble :
le plus haut). L'eau accélère (`base_speed`, `speed_gain`, `max_speed`) et monte plus vite si tout
le monde est à plus de `catch_up_gap` m au-dessus d'elle. Manches de ~1 min entre bots.
- `tide_tower.gd` : génération à partir d'une graine envoyée par l'hôte (même tour partout) ;
  un chemin de plateformes fixes, espacées d'au plus 1,2 m bord à bord, garantit qu'on peut grimper ;
  plateformes mobiles (sombres, « « » ») au-delà de 22 m.
- `climber/` : grimpeur (états Ground / Air / Out), simulé par l'hôte ; position, vitesse et
  états répliqués. Chaque joueur a sa propre caméra qui le suit (spectateur : le plus haut).
- L'IA vise une plateforme accessible au-dessus d'elle, reste sur sa plateforme jusqu'au saut,
  pilote à chaque image et ne « réfléchit » (cible, saut) qu'au rythme de ses réflexes.

### Saute-Peinture (`paint_hop`)
Grille de 11 × 11 cases vue de dessus. On bondit de case en case (une direction à la fois, en
continu tant qu'on la maintient) et chaque atterrissage peint la case à sa couleur, y compris
celles des autres. Des pots d'or apparaissent (1 à la fois, 2 au-delà de 3 joueurs) loin des
joueurs : en ramasser un « encaisse » toutes ses cases (1 point chacune, elles redeviennent
neutres et donc impossibles à voler). Éclaboussure (Espace / A, recharge 4 s) : peint les 3 × 3
cases autour de soi et sonne 1 s les joueurs dedans. Fin au bout de 60 s : points encaissés +
cases encore à sa couleur, le plus gros total gagne (égalité = match nul).
- `paint_board.gd` : données des cases (propriétaire par case, compteurs) + rendu en un seul
  MultiMesh coloré ; l'hôte décide, les cases et les pots sont transmis par RPC fiables.
- `hopper/` : joueur (états Idle / Hop / Stunned), simulé par l'hôte ; l'éclaboussure demandée
  pendant un bond part à l'atterrissage.
- L'IA vise la zone la plus rentable (cases neutres, ou adverses quand l'adversaire a beaucoup
  à perdre), file vers un pot au-delà d'un seuil de cases, et le bot Difficile dispute les pots
  dont il est le plus proche. Réglages : `first_pickup`, `pickup_delay_min/max` dans
  `paint_hop.gd`, `hop_time`, `splash_cooldown`, `stun_time` dans `hopper/paint_hopper.gd`.

### Labyrinthe explosif (`blast_maze`)
Labyrinthe de 13 × 11 cases (piliers fixes, caisses aléatoires) vu de dessus, jusqu'à 8 joueurs
partant des coins et des bords. Déplacement case par case avec aide aux virages ; Espace / A pose
une bombe (mèche 2,4 s) qui souffle en croix, casse la première caisse rencontrée et fait sauter les
autres bombes en chaîne. Une caisse sur trois environ lâche un bonus : bombe en plus, portée +1 ou
vitesse. Être dans les flammes élimine. Mort subite à 60 s : toutes les 6 s, l'anneau extérieur
clignote en rouge 2 s puis se mure (écrase ceux qui y restent). Dernier survivant = vainqueur
(personne = match nul).
- `blast_grid.gd` : données des cases + rendu (MultiMesh sol/piliers, caisses), génération
  identique sur tous les pairs à partir d'une graine envoyée par RPC.
- `blast_props.gd` : visuels des bombes, flammes et bonus.
- `blast_maze_scenery.gd` + `blast_ground.gdshader` : décor purement visuel : l'arène est au fond d'une
  carrière à ciel ouvert (gradins de roche en strates, voie ferrée avec un wagonnet qui va et vient,
  caisses de dynamite, barils, lanternes, entrée de mine, camion, pépites de minerai).
- `blast_maze.gd` : bombes, explosions en chaîne, flammes, bonus et mort subite gérés par l'hôte,
  diffusés par RPC fiables ; `danger_times()` donne pour chaque case l'instant où elle va brûler
  (chaînes et anneau de mort subite compris).
- `runner/` : joueur (états Alive / Out), simulé par l'hôte.
- L'IA cherche un chemin sûr dans le temps (une case est franchissable si on en sort avant
  l'explosion ou si on y arrive après les flammes), ne pose une bombe que si une issue existe
  ensuite, et vise caisses, bonus puis adversaires (Difficile plus agressif et plus prudent).
  Réglages : `FUSE_TIME`, `SUDDEN_DEATH_AT`, `RING_INTERVAL`, `BONUS_CHANCE` dans `blast_maze.gd`,
  vitesses / limites dans `runner/blast_runner.gd`.

### Échos (`echo_loop`)
Arène rectangulaire (16 × 11 m) vue de dessus, déplacement libre + dash (Espace / A, recharge
2,2 s). Toutes les 8 s, chaque joueur encore en jeu laisse un **écho** : un fantôme qui rejoue en
boucle son trajet des 8 dernières secondes. Toucher un écho, même le sien, élimine. À chaque
boucle, tous les échos repartent de leur point de départ : ces points sont annoncés 1,5 s avant
(cercles, colonne de lumière pour les nouveaux) et les échos restent inoffensifs 0,6 s. Rester
immobile ou tourner en rond est donc puni par son propre écho. Des orbes apparaissent loin des
dangers : en ramasser un efface son plus vieil écho. Après 64 s, plus d'orbes et les échos
grossissent. Dernier en jeu = vainqueur (personne = match nul).
- `echo_loop.gd` : l'hôte enregistre les trajets (15 échantillons/s), crée les échos, détecte
  les contacts et gère les orbes. Chaque écho est envoyé **une seule fois** par RPC (ses
  120 positions) puis rejoué localement par chaque pair à partir du temps de la manche.
  `danger_points(t)` donne les échos dangereux à n'importe quel instant futur, y compris ceux
  de la prochaine boucle (leur trajet est déjà enregistré).
- `echo_ghost.gd` : visuel d'un écho (silhouette translucide + anneau de contact) ;
  `echo_dial.gd` : cadran de boucle du HUD ; `echo_floor.gdshader` : sol quadrillé.
- `echo_loop_scenery.gd` + `echo_space.gdshader` : décor purement visuel : l'arène flotte dans l'espace
  (ciel étoilé et nébuleuses, dessous rocheux avec cristaux, astéroïdes qui dérivent, planète à
  anneau, poussière d'étoiles) ; les anneaux lumineux sous l'arène pulsent à chaque nouvelle boucle.
- `runner/` : joueur (états Move / Dash / Out), simulé par l'hôte.
- L'IA connaît le futur : elle simule 16 directions (et l'arrêt) sur un court horizon, garde la
  plus sûre qui va vers son objectif (orbe ou point de balade dégagé) et tente un dash si tout
  est bloqué. Difficile = horizon plus long, plus de marge, réflexes plus rapides.
  Réglages : `LOOP_TIME`, `WARN_TIME`, `ARM_TIME`, `HIT_DISTANCE`, `OVERTIME_AT`, `ORB_DELAY`
  dans `echo_loop.gd`, vitesse et dash dans `runner/echo_runner.gd`.

### Tire-Corde (`rope_pit`)
Tir à la corde à plusieurs autour d'une fosse de lave, sur une plateforme ronde. Tout le monde est
attaché au même anneau ; chacun tire sur son rayon (stick à l'opposé de l'anneau) et peut faire des
**pas de côté** dans sa zone (arc à sa couleur au sol, un quart de l'écart avec ses voisins de chaque
côté) : pour se placer face à sa cible, ou se mettre de biais quand l'anneau vous entraîne. L'anneau suit
la somme des tractions : s'il s'éloigne de vous, vous êtes entraîné vers le centre, et celui qui
passe au-dessus de la fosse tombe. Tirer use l'endurance ; à zéro on est **épuisé** et on ne peut
plus tirer du tout tant qu'on n'a pas récupéré (fenêtre à exploiter pour les autres). Coup sec
(Espace / A) : grosse secousse de l'anneau, coûte de l'endurance. Après une chute, court temps mort :
l'anneau revient au centre et les survivants se répartissent de nouveau autour de la fosse (les deux
derniers se retrouvent face à face). Le bord de la fosse s'effrite dès 12 s (des morceaux tombent dans la
lave) : la fosse s'agrandit doucement, puis de plus en plus vite après 50 s, jusqu'à ce qu'il ne reste
qu'un joueur.
- `rope_pit.gd` : simulation de l'anneau (somme des tractions + léger rappel au centre + impulsions)
  et des rayons (chaque joueur reste à une longueur de corde de l'anneau sur son rayon ; la
  barrière retient l'anneau), chutes, répartition, plateforme / fosse générées (SurfaceTool).
  L'anneau est répliqué par un MultiplayerSynchronizer posé dans la scène.
- `rope_visual.gd` : corde en tronçons (MultiMesh) qui pend légèrement.
- `rope_pit_scenery.gd` + `rope_water.gdshader` : décor purement visuel généré au chargement (graine fixe) :
  la plateforme est une île-pilier rocheuse dans une mer tropicale animée (écume autour des îles),
  entourée d'îlots (arbres, ruines avec statue, rochers) et d'un volcan qui fume. Les îlots sont
  listés dans `ISLANDS` ; garder les coins de l'écran libres (HUD).
- `puller/` : joueur (états Active / Yank / Out), endurance et épuisement.
- L'IA décide *quand* tirer : en danger ou pour achever un adversaire au bord, elle tire et donne
  des coups secs ; sinon elle gère sa réserve et se place face à l'adversaire le plus proche de la
  fosse (pas de côté), ou s'esquive de biais en danger. Difficile : réflexes rapides, petites pauses pour ne
  jamais s'épuiser, attaque un adversaire épuisé placé en face. Facile : tire jusqu'à l'épuisement
  et décroche parfois. Réglages : `ROPE_START`, `GROW_AT/SPEED`, `FAST_AT/SPEED`, `KNOT_GAIN`,
  `CENTER_SPRING`, `YANK_IMPULSE`, `SECTOR_SHARE` dans `rope_pit.gd`, endurance et `side_speed`
  dans `puller/rope_puller.gd`.

### Course-poursuite (`pursuit_ring`)
Les coureurs partent à égale distance autour d'une piste circulaire (chapiteau de cirque) et courent
tous dans le même sens. Chaque appui **alterné** sur les deux touches d'action (Espace / Maj, A / B)
ajoute de la vitesse, qui retombe d'elle-même (freinage exponentiel) : il faut marteler sans arrêt.
La même touche deux fois de suite = **faux pas** (on trébuche, la vitesse chute, appuis ignorés un
court instant). Petite **aspiration** quand la cible est proche. Rattraper le coureur de devant l'éjecte
de la piste (culbute vers les gradins) ; la cible devient alors le suivant. Dernier en course = vainqueur ;
au bout de 60 s, celui qui a parcouru le plus de distance gagne.
- `pursuit_ring.gd` : simulation serveur (vitesses, distances, captures), écarts cible / poursuivant
  (`gap_to_target`, `gap_to_chaser`, aussi utilisés par l'IA), panneau du joueur local en bas à droite
  (touche suivante en surbrillance, jauge de vitesse, distances cible / poursuivant).
  Réglages : `step_gain`, `drag`, `max_speed`, `stumble_time`, `catch_gap`, `draft_range/bonus`, `TIME_LIMIT`.
- `runner/pursuit_runner.gd` : coureur répliqué (`distance`, `speed`, `stumbling`, `is_out`), position
  déduite sur le cercle et lissée, animation de course à la vitesse du coureur.
- `runner/pursuit_bot_brain.gd` : l'IA alterne à sa cadence, accélère quand la cible ou le poursuivant
  est à moins de 6 m, a des coups de mou et fait parfois un faux pas (plus souvent en Facile).

### Autos tamponneuses (`bumper_race`)
Course de 3 tours sur un petit circuit qui flotte dans la nuit, **sans rambarde**. Deux façons de
gagner : franchir la ligne en premier au 3e tour, ou être la dernière voiture encore sur la piste.
Au bout de 90 s, la voiture la plus avancée gagne. La voiture tourne vers la direction du stick
(flèches) et accélère d'autant plus qu'on le pousse ; l'adhérence est faible, ça glisse.
**Coup de boutoir** (Espace / A, recharge 1,6 s) : accélération brutale, le choc qui suit est bien plus
fort. Les chocs se font par impulsions (part fixe + vitesse d'impact) et font perdre le contrôle un
court instant ; qui sort de la piste tombe dans le vide.
- `bumper_track.gd` : tracé (lignes droites + arcs, une bosse sur chaque grand côté, longue ligne
  droite de départ pour la grille), maillage de la dalle, néons des bords, collision (surface seule).
  `nearest_index` / `lateral_offset` servent à la progression des tours et aux IA.
- `car/bumper_car.gd` : CharacterBody3D simulé par le serveur (conduite, coup de boutoir, chocs,
  progression `progress` = tours × longueur + position), visuel construit en code (socle, boudin en
  caoutchouc, siège, volant, perche à étincelle, pilote assis).
  Réglages : `max_speed`, `grip`, `turn_speed`, `boost_*`, `bump_base`, `bump_transfer`, `boost_hit`, `stun_time`.
- `car/bumper_bot_brain.gd` : l'IA vise un point devant elle sur la ligne centrale, ralentit avant les
  virages, se recentre près du bord et attaque un adversaire proche (surtout s'il est près du vide).
  Elle ne lance un coup de boutoir que si sa trajectoire reste sur la piste, et n'attaque pas pendant
  les 4 premières secondes (le peloton s'étire).
- `bumper_race.gd` : grille de départ, règles, classement en direct (à gauche) et panneau du joueur
  (tour, recharge du coup de boutoir).

### Golf des nuages (`sky_golf`)
Tout le monde joue **le même trou en même temps** sur un parcours qui flotte au-dessus des nuages au
coucher du soleil. On vise avec ←/→ (Maj / B maintenu = visée fine), on maintient Espace / A pour
charger la jauge (elle fait l'aller-retour) et on relâche pour tirer ; on ne peut tirer que quand sa
balle est arrêtée. Les balles sont physiques et se percutent : une balle qui tombe dans le vide moins
de 4 s après avoir été frappée par une autre est **éjectée** (éliminée) ; une balle tombée toute seule
revient à son dernier point de tir. Victoire : première balle dans le trou, ou dernière balle en jeu.
Au bout de 100 s, la balle la plus proche du trou gagne.
- `golf_course.gd` : dalles de green (`FLOORS`), bandes (`WALLS`, Vector4), plots, trou + drapeau et
  **balai tournant** qui pivote sur un pylône au nord du pont étroit (il ne le barre qu'une partie du
  tour et repousse vers le départ). Un détour plus large passe par le bas. `is_on_course(point, marge)`
  traite les dalles qui se touchent comme une seule surface ; `spinner_over_bridge(t)` sert aux IA.
- `ball/golf_ball.gd` : RigidBody3D simulé par le serveur (figé chez les clients, position répliquée).
  La balle n'est « prête » que posée sur le green ; coincée hors du green 2 s = chute. Le frappeur
  d'un choc est la balle la plus rapide juste avant l'impact (l'attaquant qui tombe avec sa cible est
  « tombé tout seul »). La réapparition passe par `_integrate_forces` (déplacer un RigidBody gelé
  est écrasé par le moteur). Réglages : `MIN_SHOT`, `MAX_SHOT`, `DAMPING`, `STOP_SPEED`, `CHARGE_PERIOD`.
- `ball/golf_bot_brain.gd` : l'IA vise le point le plus lointain du chemin `ROUTE` atteignable en
  ligne droite, dose la puissance d'après l'amortissement, attend que le balai soit dégagé (5 s max)
  et, selon son agressivité, tire à travers une balle adverse qui a du vide derrière elle (pas pendant
  les 6 premières secondes).
- `sky_golf.gd` : règles (trou, chutes, éjections, survivant, temps), caméra, panneau du joueur
  (état, jauge, coups) ; `environment/sky_golf_scenery.gd` : dessous rocheux des dalles, mer de
  nuages, îlots avec arbres et cascades, oiseaux.

## Personnages
Tous les mini-jeux à personnage (scène `Visual/Soldier`) utilisent `CharacterModel`
(`src/minigames/common/character_model.gd`) : un héros du pack KayKit Adventurers (chevalier, mage,
barbare, rôdeuse, voleuse, ombre) donné par `PlayerInfo.character`, avec sa cape (le chapeau d'ours
du barbare) teinte à la couleur du joueur (`character_tint.gdshader`). `set_player(info)` règle les deux ;
`attach(scène, os)` accroche un accessoire du pack à une main (`handslot.l` / `handslot.r`), par exemple
le bouclier des cavaliers de la Joute.
- **Choix du héros** : dans le salon, chaque carte montre un portrait 3D animé (`src/ui/common/hero_portrait.gd`)
  entre deux flèches (le joueur local pour lui-même, l'hôte pour ses bots). Le client envoie sa demande
  à l'hôte (`Network.set_local_character`), qui valide et rediffuse la liste des joueurs ; le choix est
  retenu dans les paramètres (`general/character`) et envoyé dans la poignée de main à la connexion
  suivante. Sans préférence, chacun reçoit le premier héros libre.
- Les animations KayKit (bibliothèques `Rig_Medium` partagées) sont renommées avec les noms courts
  utilisés par les jeux (`idle`, `walk`, `sprint`, `jump`, `fall`, `crouch`, `die`,
  `attack-melee-right`) ; `drive` (assis, sumo) est fabriquée à partir de `Idle_A` en pliant les jambes.
- Pour changer de pack : modifier `MODELS`, `HERO_KEYS`, `ANIMATIONS`, `MODEL_SCALE` dans ce fichier et
  `GameConfig.CHARACTER_COUNT`. Les versions FBX / OBJ et les aperçus du pack sont ignorés par Godot
  (`.gdignore`) ; les accessoires glTF (`Assets/gltf`) restent importés.

## Remarque : égalité
`Minigame.DRAW` vaut `0` (aucun pair n'a cet identifiant : hôte = 1, clients > 1, bots < 0).
