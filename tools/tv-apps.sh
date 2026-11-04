#!/bin/sh
# Also applies the theme CSS to the LG (webOS) / Samsung (Tizen) TV apps, which read
# Jellyfin's "Custom CSS" instead of the patched web page.
#   sh tools/tv-apps.sh                (container "jellyfin")
#   CONTAINER=jf sh tools/tv-apps.sh
# The container must be running with the theme (the CSS is read from inside it).
# Backs up branding.xml before changing it, then restarts Jellyfin.
# To undo: Dashboard → General → clear "Custom CSS code".
set -e
C=${CONTAINER:-jellyfin}
command -v python3 >/dev/null 2>&1 || { echo "python3 is required"; exit 1; }
# the theme is patched when the container starts: wait for the CSS to exist
i=0; until docker exec "$C" test -f /cache/web-jellyflair/jellyflair.css 2>/dev/null; do
    i=$((i+1)); [ $i -gt 30 ] && { echo "The theme is not active in $C (is jellyflair.compose.yml used?)"; exit 1; }
    sleep 2
done
CFG=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/config"}}{{.Source}}{{end}}{{end}}' "$C")
[ -n "$CFG" ] || { echo "Cannot find the /config folder of container $C"; exit 1; }
B="$CFG/config/branding.xml"
[ -f "$B" ] && cp -p "$B" "$B.bak-$(date +%Y%m%d-%H%M%S)"
TMP=$(mktemp -d)
docker exec "$C" cat /cache/web-jellyflair/jellyflair.css > "$TMP/css"
LOGO=$(grep -o 'jellyflair-logo\.[a-z]*' "$TMP/css" | head -1)
[ -n "$LOGO" ] && docker exec "$C" cat "/cache/web-jellyflair/$LOGO" > "$TMP/logo"
python3 -I - "$TMP" "$B" "$LOGO" <<'PY'
import sys, base64, os, xml.etree.ElementTree as ET
tmp, b, logo = sys.argv[1:4]
css = open(os.path.join(tmp, 'css'), encoding='utf-8').read()
if logo:   # TV apps cannot reach the theme files: embed the logo
    mime = {'svg': 'image/svg+xml', 'png': 'image/png', 'webp': 'image/webp'}[logo.rsplit('.', 1)[1]]
    import re
    data = 'data:%s;base64,%s' % (mime, base64.b64encode(open(os.path.join(tmp, 'logo'), 'rb').read()).decode())
    css = re.sub(re.escape(logo) + r'(\?v=\d+)?', lambda m: data, css)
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
print('CSS applied')
PY
rm -rf "$TMP"
docker restart "$C" >/dev/null && echo "Jellyfin restarted"
