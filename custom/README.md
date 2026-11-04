# custom/ : tes fichiers personnels

Tout ce qui est ici (sauf ce fichier) est ignoré par git. Tous les fichiers sont optionnels.

| Fichier | Rôle |
|---|---|
| `logo.svg` / `logo.png` / `logo.webp` | Ton logo (barre du haut, écran de démarrage). Fond transparent, ~ 3:1 de large. Sans lui, le nom (`THEME_NAME`) est dessiné en texte. |
| `icones/` | `favicon.ico` + `touchicon72/114/144/180/192/512.png` (onglet, écran d'accueil du téléphone). Sans eux : favicon SVG avec l'initiale. |
| `og.png` | Image d'aperçu de lien, 1200×630 (demande aussi `PUBLIC_URL` dans `theme.conf`). |
| `login-wall.json` | Mur d'affiches de la page de connexion (généré par `tools/login-wall.sh`). |

Après modification : `docker restart jellyfin`.
