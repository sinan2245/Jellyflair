# Jellyflair

**Un thème façon Netflix pour [Jellyfin](https://jellyfin.org)** : grande bannière « à la une », barre d'icônes à gauche (une icône par médiathèque, créée automatiquement), grandes vignettes avec zoom au survol, bannière qui suit la vignette survolée, animations, page « Ma liste », connexion style Netflix.

Tout se règle dans un petit fichier (`theme.conf`) : nom, couleurs, langue, fonctions.
L'image Docker de Jellyfin n'est jamais modifiée : le thème est appliqué sur une *copie* de l'interface web à chaque démarrage, donc il survit aux mises à jour.

> 🇬🇧 English version: [README.md](README.md)

## Aperçu

![Accueil](docs/screenshots/home.png)

![Fiche détaillée](docs/screenshots/details.png)

![Barre de gauche (dépliée)](docs/screenshots/rail.png)

## Fonctions

- Bannière : logo, % de recommandation, classification, badges HD/4K/5.1, accroche, résumé, défilement avec barres de progression
- Survoler (ou sélectionner au clavier) une vignette → la bannière affiche ce titre
- Barre à gauche : Recherche, Accueil, **une icône par médiathèque** (films, séries, musique, livres… ajoutées ou retirées automatiquement), Ma liste
- « Ma liste » = favoris Jellyfin (♥), avec un message clair quand elle est vide
- Fiche détaillée, connexion avec mur d'affiches, couleurs du lecteur
- Animations (zoom, cascade des vignettes), désactivables
- Français et anglais (détection auto) ; autre langue : quelques lignes dans `src/theme.js` (`LANGS`)

## Prérequis

- **Le thème noir de Jellyfin est obligatoire** : Paramètres → Affichage → Thème → **Sombre** (le thème est conçu pour le mode sombre uniquement ; un thème clair rend le texte illisible)
- Jellyfin sous Docker, **image officielle** (`jellyfin/jellyfin`), testé en 12.2
- Docker Compose v2, `sh`, `python3` (nécessaire pour l'étape applis TV)

## Installation (2 minutes)

```sh
git clone https://github.com/sinan2245/jellyflair.git
cd jellyflair
sh install.sh                 # crée theme.conf et jellyflair.compose.yml
nano theme.conf               # nom, couleur, langue… (facultatif)

# démarre Jellyfin avec le thème, à côté de ton compose existant :
docker compose -f /chemin/vers/ton/docker-compose.yml -f jellyflair.compose.yml up -d jellyfin
# ou laisse l'installeur le faire :  sh install.sh --up /dossier/de/ton/compose

sh tools/check.sh             # tout doit afficher OK
```

Recharge la page (Ctrl+F5). Ton service ne s'appelle pas `jellyfin` ? `sh install.sh --service <nom>`.

> **Utilise toujours les mêmes fichiers compose** (`-f … -f jellyflair.compose.yml`) quand tu recrées le conteneur, sinon Jellyfin démarre sans le thème.

## Personnaliser

Modifie `theme.conf`, puis `docker restart jellyfin` (pris en compte à chaque démarrage).
Les réglages (nom, couleur, langue, bannière, barre, animations, vignettes par ligne…) sont décrits ligne par ligne dans [`theme.conf.example`](theme.conf.example).

**Tes fichiers** vont dans `custom/` (ignoré par git) : logo, icônes, image d'aperçu, mur d'affiches : voir [custom/README.md](custom/README.md). Sans logo, `THEME_NAME` est dessiné en texte.

**Plus loin** : `src/theme.css` (tous les styles, par sections) et `src/theme.js`.

### Options

- **Mur d'affiches de la connexion** : `JF_KEY=<clé API temporaire> sh tools/login-wall.sh`
- **Applis TV LG / Samsung** : installées automatiquement par `setup.sh` et `install.sh --up` (`tools/tv-apps.sh`). Cela stocke une *copie* du CSS dans la config de Jellyfin (les applis TV lisent celle-ci, pas l'interface patchée) : **relance `sh tools/tv-apps.sh` après chaque modification du thème ou de `theme.conf`**, sinon d'anciens styles s'affichent.

## Mises à jour

- **Jellyfin** : `docker compose pull jellyfin && docker compose up -d jellyfin` (avec tes `-f`), puis `sh tools/check.sh`. Si une version change la structure de l'interface, le thème se dégrade sans rien casser et `check.sh` te prévient.
- **Le thème** : `git pull` puis `docker restart jellyfin`.

## Désinstaller

Arrête d'utiliser `jellyflair.compose.yml` et recrée le conteneur. Rien d'autre n'a été modifié.

## Dépannage

| Symptôme | Solution |
|---|---|
| Rien ne change | Ctrl+F5 ; `sh tools/check.sh` ; `docker logs jellyfin \| grep Jellyflair` |
| « patch impossible » | `/cache` non inscriptible, ou dépôt non monté sur `/jellyflair` |
| Autre image que l'officielle (LinuxServer…) | Non pris en charge (chemins différents) |
| Barre de gauche absente | Seulement sur écran ≥ 800 px et pages principales |
| « Il n'y a rien ici » juste après un redémarrage | Le serveur démarre encore : attends une minute |

## Avertissement

Projet sans lien avec Netflix ni Jellyfin. « Netflix » est une marque de Netflix, Inc. ; seul un style général est reproduit, aucun élément de Netflix n'est fourni.

## Licence

MIT, voir [LICENSE](LICENSE).
