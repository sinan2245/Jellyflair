#!/bin/sh
# Jellyflair : préparation de l'installation (ne modifie PAS ton docker-compose.yml).
#
#   sh install.sh                      crée theme.conf + jellyflair.compose.yml
#   sh install.sh --service jf         si ton service Jellyfin ne s'appelle pas « jellyfin »
#   sh install.sh --up /chemin/compose lance aussi « docker compose up -d » avec le thème
#
# Le thème s'ajoute AU-DESSUS de ton compose via un fichier « override » généré ici :
# pour le retirer, il suffit de ne plus l'utiliser.
set -e
D=$(cd "$(dirname "$0")" && pwd)
SERVICE=jellyfin; UP=""; PROJECT=""
while [ $# -gt 0 ]; do
    case "$1" in
        --service) SERVICE="$2"; shift 2 ;;
        --up) UP=1; PROJECT="$2"; shift 2 ;;
        -h|--help) sed -n 2,9p "$0"; exit 0 ;;
        *) echo "Option inconnue : $1 (voir --help)"; exit 1 ;;
    esac
done

[ -f "$D/theme.conf" ] || { cp "$D/theme.conf.example" "$D/theme.conf"; echo "✓ theme.conf créé : à personnaliser (nom, couleur, langue…)"; }
mkdir -p "$D/custom"

OUT="$D/jellyflair.compose.yml"
cat > "$OUT" <<YML
# Généré par install.sh : à ajouter à ta commande docker compose (voir README).
services:
  $SERVICE:
    entrypoint: ["/bin/sh", "/jellyflair/src/start.sh"]
    volumes:
      - $D:/jellyflair:ro
YML
echo "✓ $OUT créé"

if [ -n "$UP" ]; then
    [ -d "$PROJECT" ] || { echo "Dossier compose introuvable : « $PROJECT »"; exit 1; }
    F=""; for n in compose.yaml compose.yml docker-compose.yml docker-compose.yaml; do [ -f "$PROJECT/$n" ] && { F="$PROJECT/$n"; break; }; done
    [ -n "$F" ] || { echo "Aucun fichier compose dans $PROJECT"; exit 1; }
    docker compose -f "$F" -f "$OUT" up -d "$SERVICE"
    echo "✓ $SERVICE relancé avec le thème. Recharge la page (Ctrl+F5)."
    if command -v python3 >/dev/null 2>&1; then
        CONTAINER=$(docker compose -f "$F" -f "$OUT" ps -q "$SERVICE" 2>/dev/null | head -1)
        if CONTAINER="${CONTAINER:-$SERVICE}" sh "$D/tools/tv-apps.sh"; then echo "✓ thème appliqué aux applis TV LG / Samsung"
        else echo "! applis TV : échec, relance « sh tools/tv-apps.sh » plus tard"; fi
    else
        echo "! python3 introuvable : applis TV ignorées (puis : sh tools/tv-apps.sh)"
    fi
else
    cat <<TXT

Dernière étape : démarre Jellyfin avec le thème.

  docker compose -f docker-compose.yml -f $OUT up -d $SERVICE

(ou relance install.sh avec --up /dossier/de/ton/compose)
Ensuite : sh tools/check.sh
Applis TV LG / Samsung : sh tools/tv-apps.sh   (après le démarrage avec le thème)
TXT
fi
