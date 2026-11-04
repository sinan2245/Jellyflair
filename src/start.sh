#!/bin/sh
# Jellyflair: starts Jellyfin on a themed copy of its web interface.
#
# Used as the entrypoint of the Jellyfin container (see README). On every
# start, the image's original web UI is copied to /cache/web-jellyflair and the
# theme is added to the copy. The Docker image is never modified: after a
# Jellyfin update the copy is rebuilt from the new version.
#
# If any step fails, Jellyfin still starts, on the original interface.

SRC="${JELLYFLAIR_SRC:-/jellyflair}"   # repository folder, mounted in the container
DEST="${JELLYFLAIR_DEST:-/cache/web-jellyflair}"
CUSTOM="$SRC/custom"

# ---- Settings: defaults, then the user's theme.conf ---------------------------
THEME_NAME="MyFlix"; ACCENT="#e50914"; BACKGROUND="#000000"; LANGUAGE="auto"
DESCRIPTION=""; PUBLIC_URL=""
HERO="1"; HERO_COUNT="6"; HERO_DELAY="10"; SIDE_RAIL="1"; HOVER_PREVIEW="1"
ANIMATIONS="1"; CARD_BADGE="1"; CARDS_PER_ROW="5.25"
[ -f "$SRC/theme.conf.example" ] && . "$SRC/theme.conf.example"
[ -f "$SRC/theme.conf" ] && . "$SRC/theme.conf"

# Invalid values: fall back to the default instead of breaking the CSS
hex_ok() { echo "$1" | grep -Eq '^#[0-9a-fA-F]{6}$'; }
hex_ok "$ACCENT" || ACCENT="#e50914"
hex_ok "$BACKGROUND" || BACKGROUND="#000000"
echo "$HERO_COUNT" | grep -Eq '^[0-9]+$' || HERO_COUNT=6
echo "$HERO_DELAY" | grep -Eq '^[0-9]+$' || HERO_DELAY=10
echo "$CARDS_PER_ROW" | grep -Eq '^[0-9]+(\.[0-9]+)?$' || CARDS_PER_ROW=5.25
case "$LANGUAGE" in auto|fr|en) ;; *) LANGUAGE=auto ;; esac
[ -n "$THEME_NAME" ] || THEME_NAME="MyFlix"
PUBLIC_URL="${JELLYFLAIR_URL:-$PUBLIC_URL}"; PUBLIC_URL="${PUBLIC_URL%/}"
[ -n "$DESCRIPTION" ] || DESCRIPTION="$THEME_NAME"

rgb() { printf '%d %d %d' "0x$(echo "$1" | cut -c2-3)" "0x$(echo "$1" | cut -c4-5)" "0x$(echo "$1" | cut -c6-7)"; }
ACCENT_RGB=$(rgb "$ACCENT"); BG_RGB=$(rgb "$BACKGROUND")
INITIAL=$(printf '%s' "$THEME_NAME" | cut -c1 | tr '[:lower:]' '[:upper:]')
# Escaping helpers: XML (SVG), JavaScript/JSON, sed (| and &)
xml() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }
js()  { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
sedr() { printf '%s' "$1" | sed -e 's/[\\|&]/\\&/g'; }
bool() { [ "$1" = "1" ] && echo true || echo false; }

# Original web UI folder
ORIG=""
for d in "${JELLYFIN_WEB_DIR:-}" /jellyfin/jellyfin-web /usr/share/jellyfin/web /usr/lib/jellyfin/bin/jellyfin-web; do
    [ -n "$d" ] && [ -f "$d/index.html" ] && { ORIG="$d"; break; }
done
[ -n "$ORIG" ] || ORIG=/jellyfin/jellyfin-web

# Logo: custom/logo.(png|svg|webp) if present, otherwise a generated text logo
make_logo() {
    LOGOFILE=""
    for e in svg png webp; do
        if [ -f "$CUSTOM/logo.$e" ]; then
            cp "$CUSTOM/logo.$e" "$DEST.tmp/jellyflair-logo.$e" || return 1
            LOGOFILE="jellyflair-logo.$e"; break
        fi
    done
    if [ -z "$LOGOFILE" ]; then
        up=$(printf '%s' "$THEME_NAME" | tr '[:lower:]' '[:upper:]')
        n=$(printf '%s' "$up" | wc -m | tr -d ' ')
        w=$((n * 46 + 8))
        printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %s 100"><text x="4" y="82" textLength="%s" lengthAdjust="spacingAndGlyphs" fill="%s" font-family="Impact,Haettenschweiler,Anton,&quot;Arial Narrow Bold&quot;,sans-serif" font-size="96" font-weight="900">%s</text></svg>\n' \
            "$w" "$((w - 8))" "$ACCENT" "$(xml "$up")" > "$DEST.tmp/jellyflair-logo.svg" || return 1
        LOGOFILE="jellyflair-logo.svg"
    fi
}

patch_web() {
    [ -f "$ORIG/index.html" ] || return 1
    [ -f "$SRC/src/theme.js" ] && [ -f "$SRC/src/theme.css" ] || return 1
    rm -rf "$DEST.tmp" || return 1
    cp -R "$ORIG" "$DEST.tmp" || return 1
    make_logo || return 1
    # Cache-busting: the logo URL carries a checksum, so browsers reload it when it changes
    LOGOURL="$LOGOFILE?v=$(cksum "$DEST.tmp/$LOGOFILE" | cut -d' ' -f1)"

    # Configuration read by theme.js
    printf 'window.JELLYFLAIR_CONFIG={"name":"%s","initial":"%s","language":%s,"hero":%s,"heroCount":%s,"heroDelay":%s,"rail":%s,"preview":%s,"animations":%s,"badge":%s,"perRow":%s};\n' \
        "$(js "$THEME_NAME")" "$(js "$INITIAL")" \
        "$([ "$LANGUAGE" = auto ] && echo null || echo "\"$LANGUAGE\"")" \
        "$(bool "$HERO")" "$HERO_COUNT" "$HERO_DELAY" "$(bool "$SIDE_RAIL")" "$(bool "$HOVER_PREVIEW")" \
        "$(bool "$ANIMATIONS")" "$(bool "$CARD_BADGE")" "$CARDS_PER_ROW" > "$DEST.tmp/jellyflair-config.js" || return 1
    cp "$SRC/src/theme.js" "$DEST.tmp/jellyflair.js" || return 1
    [ -f "$CUSTOM/login-wall.json" ] && cp "$CUSTOM/login-wall.json" "$DEST.tmp/jellyflair-fond.json"

    # The CSS: colors, logo, initial. (#b20710 = original dark red, replaced too)
    sed -e "s|#e50914|$ACCENT|gI" -e "s|#b20710|$ACCENT|gI" -e "s|229 9 20|$ACCENT_RGB|g" \
        -e "s|@@BG_RGB@@|$BG_RGB|g" -e "s|@@BG@@|$BACKGROUND|g" \
        -e "s|data:@@LOGOMIME@@;base64,@@LOGO@@|$LOGOURL|g" -e "s|@@LOGOFILE@@|$LOGOURL|g" \
        -e "s|@@INITIAL@@|$(sedr "$INITIAL")|g" \
        "$SRC/src/theme.css" > "$DEST.tmp/jellyflair.css" || return 1

    vj=$(cksum "$DEST.tmp/jellyflair.js" | cut -d' ' -f1)
    vc=$(cksum "$DEST.tmp/jellyflair.css" | cut -d' ' -f1)
    vk=$(cksum "$DEST.tmp/jellyflair-config.js" | cut -d' ' -f1)
    f="$DEST.tmp/index.html"
    grep -q '</head>' "$f" && grep -q '</body>' "$f" || return 1
    sed -i "s#</head>#<link rel=\"stylesheet\" href=\"jellyflair.css?v=$vc\"></head>#" "$f" || return 1
    sed -i "s#</body>#<script src=\"jellyflair-config.js?v=$vk\"></script><script defer src=\"jellyflair.js?v=$vj\"></script></body>#" "$f" || return 1
    grep -q 'jellyflair.js' "$f" || return 1
    add_meta || return 1
    patch_icons || return 1
    rm -rf "$DEST" && mv "$DEST.tmp" "$DEST"
}

# Icons: custom/icones/ (favicon.ico, touchicon72/114/144/180/192/512.png) if present,
# otherwise an SVG favicon (initial on a dark background).
patch_icons() {
    f="$DEST.tmp/index.html"
    if [ -d "$CUSTOM/icones" ] && [ -f "$CUSTOM/icones/favicon.ico" ] && [ -f "$CUSTOM/icones/touchicon180.png" ]; then
        cp "$CUSTOM/icones/favicon.ico" "$DEST.tmp/favicon-jellyflair.ico" || return 1
        cp "$CUSTOM/icones/touchicon180.png" "$DEST.tmp/touchicon-jellyflair.png" || return 1
        mkdir -p "$DEST.tmp/favicons"
        for n in 72 114 144 192 512; do [ -f "$CUSTOM/icones/touchicon$n.png" ] && cp "$CUSTOM/icones/touchicon$n.png" "$DEST.tmp/favicons/touchicon$n.png"; done
        sed -i -e 's|href="favicon[^"]*\.ico"|href="favicon-jellyflair.ico"|' \
               -e 's|href="touchicon[^"]*\.png"|href="touchicon-jellyflair.png"|' "$f"
    else
        printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" rx="18" fill="%s"/><text x="50" y="76" text-anchor="middle" fill="%s" font-family="Impact,Haettenschweiler,Arial Narrow Bold,sans-serif" font-size="80" font-weight="900">%s</text></svg>\n' \
            "$BACKGROUND" "$ACCENT" "$(xml "$INITIAL")" > "$DEST.tmp/jellyflair-favicon.svg" || return 1
        fv=$(cksum "$DEST.tmp/jellyflair-favicon.svg" | cut -d' ' -f1)
        sed -i "s#</head>#<link rel=\"icon\" type=\"image/svg+xml\" href=\"jellyflair-favicon.svg?v=$fv\"></head>#" "$f" || return 1
    fi
    if [ -f "$DEST.tmp/manifest.json" ]; then
        n=$(sedr "$(js "$THEME_NAME")")
        sed -i -e "s|\"name\": \"Jellyfin\"|\"name\": \"$n\"|" -e "s|\"short_name\": \"Jellyfin\"|\"short_name\": \"$n\"|" \
               -e "s|\"description\": \"[^\"]*\"|\"description\": \"$(sedr "$(js "$DESCRIPTION")")\"|" \
               -e "s|#101010|$BACKGROUND|g" "$DEST.tmp/manifest.json"
    fi
}

# Tab title, browser color, link preview (Discord, WhatsApp...).
# The preview image requires PUBLIC_URL (full public address) and custom/og.png.
add_meta() {
    f="$DEST.tmp/index.html"
    nm=$(xml "$THEME_NAME"); ds=$(xml "$DESCRIPTION")
    m='<meta property="og:site_name" content="'"$nm"'"><meta property="og:type" content="website"><meta property="og:title" content="'"$nm"'"><meta property="og:description" content="'"$ds"'"><meta name="description" content="'"$ds"'"><meta name="twitter:title" content="'"$nm"'"><meta name="twitter:description" content="'"$ds"'">'
    if [ -n "$PUBLIC_URL" ] && [ -f "$CUSTOM/og.png" ]; then
        cp "$CUSTOM/og.png" "$DEST.tmp/jellyflair-og.png" || return 1
        m="$m"'<meta property="og:url" content="'"$PUBLIC_URL"'/"><meta property="og:image" content="'"$PUBLIC_URL"'/web/jellyflair-og.png"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta name="twitter:card" content="summary_large_image"><meta name="twitter:image" content="'"$PUBLIC_URL"'/web/jellyflair-og.png">'
    else
        m="$m"'<meta name="twitter:card" content="summary">'
    fi
    sed -i -e "s|<title>Jellyfin</title>|<title>$(sedr "$nm")</title>|" \
           -e "s|name=\"application-name\" content=\"Jellyfin\"|name=\"application-name\" content=\"$(sedr "$nm")\"|" \
           -e "s|id=\"themeColor\" name=\"theme-color\" content=\"#202020\"|id=\"themeColor\" name=\"theme-color\" content=\"$ACCENT\"|" \
           -e "s|</head>|$(sedr "$m")</head>|" "$f"
}

# Check: the theme relies on these markers of Jellyfin's interface.
check_markers() {
    ok=1
    for m in homePage itemDetailPage backdropContainer skinHeader emby-scroller; do
        if ! grep -rqs --include='*.js' --include='*.html' "$m" "$DEST"; then
            echo "[Jellyflair] WARNING: marker \"$m\" not found in this Jellyfin version"
            ok=0
        fi
    done
    [ "$ok" = 1 ] && echo "[Jellyflair] marker check: OK"
}

if patch_web; then
    echo "[Jellyflair] web UI patched: $DEST"
    check_markers
    export JELLYFIN_WEB_DIR="$DEST"
else
    echo "[Jellyflair] patch failed, starting on the original interface"
    rm -rf "$DEST.tmp"
    export JELLYFIN_WEB_DIR="$ORIG"
fi

[ -n "$JELLYFLAIR_DRYRUN" ] && exit 0   # (tests)
exec /jellyfin/jellyfin "$@"
