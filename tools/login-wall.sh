#!/bin/sh
# Generates the poster wall behind the login page (custom/login-wall.json).
# It only contains image IDs from YOUR library (no API key).
#   1. Jellyfin → Dashboard → Advanced → API Keys → "+" (temporary key)
#   2. JF_KEY=<key> sh tools/login-wall.sh
#   3. docker restart jellyfin   then delete the key.
# Note: visible to anyone who can reach the login page.
# To disable it: delete custom/login-wall.json.
set -e
D=$(cd "$(dirname "$0")/.." && pwd)
U=${JELLYFIN_URL:-http://localhost:8096}
[ -n "$JF_KEY" ] || { echo "JF_KEY=<API key> is required"; exit 1; }
mkdir -p "$D/custom"
curl -sf -H "Authorization: MediaBrowser Token=\"$JF_KEY\"" \
  "$U/Items?Recursive=true&IncludeItemTypes=Movie,Series&ImageTypes=Primary&SortBy=Random&Limit=40&Fields=" |
python3 -I -c '
import sys, json
items = json.load(sys.stdin)["Items"]
out = [{"i": x["Id"], "t": x["ImageTags"]["Primary"]} for x in items if x.get("ImageTags", {}).get("Primary")]
json.dump(out, open(sys.argv[1], "w"))
print(len(out), "posters")
' "$D/custom/login-wall.json"
echo "Applied at next start: docker restart jellyfin"
