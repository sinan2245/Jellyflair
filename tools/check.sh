#!/bin/sh
# Vérifie que le thème est actif sur le Jellyfin qui tourne.
#   sh tools/check.sh                       (conteneur « jellyfin », http://localhost:8096)
#   CONTAINER=jf JELLYFIN_URL=http://nas:8096 sh tools/check.sh
U=${JELLYFIN_URL:-http://localhost:8096}; C=${CONTAINER:-jellyfin}
bad=0
ok() { echo "  OK        $1"; }
ko() { echo "  PROBLÈME  $1"; bad=1; }

echo "Jellyfin $(curl -s "$U/System/Info/Public" | sed -n 's/.*"Version":"\([^"]*\)".*/\1/p')"
L=$(docker logs "$C" 2>&1 | grep '\[Jellyflair\]' | tail -4)
echo "$L" | grep -q 'interface web patchée' && ok "interface web patchée" || ko "patch impossible : docker logs $C | grep Jellyflair"
echo "$L" | grep -q 'ATTENTION' && ko "repères manquants (mise à jour de Jellyfin ?) : le thème peut être dégradé" || ok "repères de l'interface présents"
for f in jellyflair.js jellyflair.css jellyflair-config.js; do
    [ "$(curl -s -o /dev/null -w '%{http_code}' "$U/web/$f")" = 200 ] && ok "$f servi" || ko "$f introuvable"
done
curl -s "$U/web/index.html" | grep -q 'jellyflair.css' && ok "index.html référence le thème" || ko "index.html non patché"
exit $bad
