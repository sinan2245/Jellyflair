#!/bin/sh
# Génère le mur d'affiches du fond de la page de connexion (custom/login-wall.json).
# Il ne contient que des identifiants d'images de TA bibliothèque (pas de clé API).
#   1. Jellyfin → Tableau de bord → Avancé → Clés API → « + » (clé temporaire)
#   2. JF_KEY=<clé> sh tools/login-wall.sh
#   3. docker restart jellyfin   puis supprime la clé.
# Attention : visible par toute personne qui atteint la page de connexion.
# Pour le désactiver : supprime custom/login-wall.json.
set -e
D=$(cd "$(dirname "$0")/.." && pwd)
U=${JELLYFIN_URL:-http://localhost:8096}
[ -n "$JF_KEY" ] || { echo "Il faut JF_KEY=<clé API>"; exit 1; }
mkdir -p "$D/custom"
curl -sf -H "Authorization: MediaBrowser Token=\"$JF_KEY\"" \
  "$U/Items?Recursive=true&IncludeItemTypes=Movie,Series&ImageTypes=Primary&SortBy=Random&Limit=40&Fields=" |
python3 -I -c '
import sys, json
items = json.load(sys.stdin)["Items"]
out = [{"i": x["Id"], "t": x["ImageTags"]["Primary"]} for x in items if x.get("ImageTags", {}).get("Primary")]
json.dump(out, open(sys.argv[1], "w"))
print(len(out), "affiches")
' "$D/custom/login-wall.json"
echo "Pris en compte au prochain démarrage : docker restart jellyfin"
