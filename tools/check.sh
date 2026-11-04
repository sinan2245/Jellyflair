#!/bin/sh
# Checks that the theme is active on the running Jellyfin.
#   sh tools/check.sh                       (container "jellyfin", http://localhost:8096)
#   CONTAINER=jf JELLYFIN_URL=http://nas:8096 sh tools/check.sh
U=${JELLYFIN_URL:-http://localhost:8096}; C=${CONTAINER:-jellyfin}
bad=0
ok() { echo "  OK        $1"; }
ko() { echo "  PROBLEM  $1"; bad=1; }

echo "Jellyfin $(curl -s "$U/System/Info/Public" | sed -n 's/.*"Version":"\([^"]*\)".*/\1/p')"
L=$(docker logs "$C" 2>&1 | grep '\[Jellyflair\]' | tail -4)
echo "$L" | grep -q 'web UI patched' && ok "web UI patched" || ko "patch failed: docker logs $C | grep Jellyflair"
echo "$L" | grep -q 'WARNING' && ko "UI markers missing (Jellyfin update?): the theme may be degraded" || ok "UI markers present"
for f in jellyflair.js jellyflair.css jellyflair-config.js; do
    [ "$(curl -s -o /dev/null -w '%{http_code}' "$U/web/$f")" = 200 ] && ok "$f served" || ko "$f not found"
done
curl -s "$U/web/index.html" | grep -q 'jellyflair.css' && ok "index.html references the theme" || ko "index.html not patched"
exit $bad
