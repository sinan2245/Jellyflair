#!/bin/sh
# OPTIONNEL : applique aussi le CSS du thème aux applis TV LG (webOS) / Samsung (Tizen),
# qui lisent le « CSS personnalisé » de Jellyfin au lieu de la page web patchée.
#   sh tools/tv-apps.sh                (conteneur « jellyfin »)
#   CONTAINER=jf sh tools/tv-apps.sh
# Le conteneur doit tourner avec le thème (le CSS est lu dans le conteneur).
# Sauvegarde branding.xml avant de le modifier, puis redémarre Jellyfin.
# Pour annuler : Tableau de bord → Général → vider « Code CSS personnalisé ».
set -e
C=${CONTAINER:-jellyfin}
command -v python3 >/dev/null 2>&1 || { echo "python3 est requis"; exit 1; }
# le thème est patché au démarrage du conteneur : on attend que le CSS existe
i=0; until docker exec "$C" test -f /cache/web-jellyflair/jellyflair.css 2>/dev/null; do
    i=$((i+1)); [ $i -gt 30 ] && { echo "Le thème n'est pas actif dans $C (jellyflair.compose.yml utilisé ?)"; exit 1; }
    sleep 2
done
CFG=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/config"}}{{.Source}}{{end}}{{end}}' "$C")
[ -n "$CFG" ] || { echo "Impossible de trouver le dossier /config du conteneur $C"; exit 1; }
B="$CFG/config/branding.xml"
[ -f "$B" ] && cp -p "$B" "$B.bak-$(date +%Y%m%d-%H%M%S)"
TMP=$(mktemp -d)
docker exec "$C" cat /cache/web-jellyflair/jellyflair.css > "$TMP/css"
LOGO=$(sed -n 's/.*url(\(jellyflair-logo\.[a-z]*\)).*/\1/p' "$TMP/css" | head -1)
[ -n "$LOGO" ] && docker exec "$C" cat "/cache/web-jellyflair/$LOGO" > "$TMP/logo"
python3 -I - "$TMP" "$B" "$LOGO" <<'PY'
import sys, base64, os, xml.etree.ElementTree as ET
tmp, b, logo = sys.argv[1:4]
css = open(os.path.join(tmp, 'css'), encoding='utf-8').read()
if logo:   # les applis TV n'ont pas accès aux fichiers du thème : logo intégré
    mime = {'svg': 'image/svg+xml', 'png': 'image/png', 'webp': 'image/webp'}[logo.rsplit('.', 1)[1]]
    css = css.replace(logo, 'data:%s;base64,%s' % (mime, base64.b64encode(open(os.path.join(tmp, 'logo'), 'rb').read()).decode()))
ET.register_namespace('xsi', 'http://www.w3.org/2001/XMLSchema-instance')
ET.register_namespace('xsd', 'http://www.w3.org/2001/XMLSchema')
if os.path.exists(b):
    t = ET.parse(b); root = t.getroot()
else:
    root = ET.Element('BrandingOptions'); t = ET.ElementTree(root)
c = root.find('CustomCss')
if c is None:
    c = ET.SubElement(root, 'CustomCss')
c.text = css
t.write(b, encoding='utf-8', xml_declaration=True)
print('CSS appliqué')
PY
rm -rf "$TMP"
docker restart "$C" >/dev/null && echo "Jellyfin redémarré"
