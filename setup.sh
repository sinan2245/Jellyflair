#!/bin/sh
# Jellyflair: interactive install / uninstall assistant.
#
#   sh setup.sh               menu: install / uninstall
#   sh setup.sh --dry-run     writes nothing, runs nothing: shows what would be done
#   sh setup.sh --advanced    asks every question (colors, features, paths...)
#
# By default the install is QUICK: a single question (the name); everything else is
# detected or defaulted (Jellyfin, compose file, Movies/TV libraries, restart, check,
# LG / Samsung TV apps).
#
# INSTALL     asks questions (name, colors, language, features...), summarizes, then
#             writes theme.conf, generates the docker compose override, restarts
#             Jellyfin, creates the libraries (avoids "There is nothing here") and
#             installs the theme for the TV apps.
# UNINSTALL   puts Jellyfin back to its original state: removes the theme from the
#             container, cleans Jellyfin's custom CSS, deletes generated files.
#             Your movies, shows, libraries and users are never touched.
#
# No password is stored: it is only used to get a temporary token, kept in memory.
set -u
D=$(cd "$(dirname "$0")" && pwd)
DRY=""; QUICK=1
for _a in "$@"; do
    case "$_a" in
        --dry-run) DRY=1 ;;
        --advanced) QUICK="" ;;   # ask every question
        -h|--help) sed -n 2,19p "$0"; exit 0 ;;
    esac
done

# ---------- small UI helpers --------------------------------------------------
B=$(printf '\033[1m'); G=$(printf '\033[32m'); R=$(printf '\033[31m'); Y=$(printf '\033[33m'); N=$(printf '\033[0m')
[ -t 1 ] || { B=""; G=""; R=""; Y=""; N=""; }
title() { printf '\n%s== %s ==%s\n' "$B" "$1" "$N"; }
ok()    { printf '  %s✓%s %s\n' "$G" "$N" "$1"; }
warn()  { printf '  %s!%s %s\n' "$Y" "$N" "$1"; }
die()   { printf '  %s✗ %s%s\n' "$R" "$1" "$N" >&2; exit 1; }
run()   { if [ -n "$DRY" ]; then printf '  [dry-run] %s\n' "$*"; else "$@"; fi; }
eof()   { echo; die "Input closed: script stopped (nothing was left half-done by this step)."; }

# ask "Question" "default"  -> answer in $ANS
ask() {
    if [ -n "$2" ]; then printf '%s? %s%s [%s] ' "$B" "$1" "$N" "$2"; else printf '%s? %s%s ' "$B" "$1" "$N"; fi
    IFS= read -r ANS || eof
    [ -n "$ANS" ] || ANS="$2"
}
# yesno "Question" y|n -> return code 0 if yes
yesno() {
    d="$2"
    [ "$d" = y ] && hint="Y/n" || hint="y/N"
    while :; do
        printf '%s? %s%s [%s] ' "$B" "$1" "$N" "$hint"; IFS= read -r a || eof
        [ -n "$a" ] || a="$d"
        case "$a" in y|Y|yes|Yes|o|O|oui) return 0 ;; n|N|no|No|non) return 1 ;; esac
        echo "  Answer y or n."
    done
}
# askhex "Question" "default" -> $ANS (validated #rrggbb color)
askhex() {
    while :; do
        ask "$1" "$2"
        echo "$ANS" | grep -Eq '^#[0-9a-fA-F]{6}$' && return 0
        echo "  Expected format: #rrggbb"
    done
}
# asknum "Question" "default" "regex" -> $ANS
asknum() {
    while :; do
        ask "$1" "$2"
        echo "$ANS" | grep -Eq "$3" && return 0
        echo "  Numeric value expected."
    done
}
# askpass "Question" -> $ANS (hidden input, or visible if SHOWPASS=1)
# Pasting (right-click / Ctrl+Shift+V) works but nothing is displayed, so we
# announce the number of characters received to show that it went through.
askpass() {
    printf '%s? %s%s ' "$B" "$1" "$N"
    if [ "${SHOWPASS:-0}" = 1 ] || [ ! -t 0 ]; then
        IFS= read -r ANS || eof
    else
        trap 'stty echo 2>/dev/null; echo; exit 130' INT TERM
        stty -echo 2>/dev/null
        IFS= read -r ANS || { stty echo 2>/dev/null; eof; }
        stty echo 2>/dev/null; trap - INT TERM; echo
    fi
    ANS=$(printf '%s' "$ANS" | tr -d '\r\n')
    if [ "${SHOWPASS:-0}" != 1 ] && [ -t 0 ]; then
        printf '  %s%s character(s) received%s\n' "$Y" "$(printf '%s' "$ANS" | wc -m | tr -d ' ')" "$N"
    fi
}
# values that are safe in theme.conf (no quote, $ or backslash)
clean() { printf '%s' "$1" | tr -d '"$`\\'; }
json_esc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
onoff() { if [ "$1" = 1 ]; then echo yes; else echo no; fi; }

command -v docker >/dev/null 2>&1 || die "docker not found."
docker compose version >/dev/null 2>&1 || die "\"docker compose\" (v2) not found."
command -v curl >/dev/null 2>&1 || die "curl not found."

# ---------- shared steps: compose file, service, container --------------------
# detect_jellyfin: finds the running Jellyfin container by itself (docker + compose labels)
detect_jellyfin() {
    DET_C=""; DET_S=""; DET_F=""; DET_URL=""
    DET_C=$(docker ps --format '{{.Names}} {{.Image}}' 2>/dev/null | awk 'tolower($0) ~ /jellyfin/ {print $1; exit}')
    [ -n "$DET_C" ] || return 1
    DET_S=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' "$DET_C" 2>/dev/null)
    _cf=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' "$DET_C" 2>/dev/null)
    _oldifs=$IFS; IFS=,
    for _f in $_cf; do
        case "$_f" in *jellyflair.compose.yml) ;; *) [ -f "$_f" ] && { DET_F="$_f"; break; } ;; esac
    done
    IFS=$_oldifs
    _p=$(docker port "$DET_C" 8096/tcp 2>/dev/null | head -1 | sed 's/.*://')
    [ -n "$_p" ] && DET_URL="http://localhost:$_p"
    [ -n "$DET_S" ] && [ -n "$DET_F" ]
}

find_compose() {
    if detect_jellyfin; then
        printf '  Jellyfin detected: %s\n' "$B$DET_C$N"
        echo "    service : $DET_S"
        echo "    compose : $DET_F"
        [ -n "$DET_URL" ] && echo "    address : $DET_URL"
        # always ask, even in quick mode
        if yesno "Is this the right Jellyfin?" y; then
            F="$DET_F"; PROJECT=$(dirname "$F"); SERVICE="$DET_S"; CONTAINER="$DET_C"
            ok "compose: $F"
            return 0
        fi
    else
        warn "No running Jellyfin container detected: manual entry."
    fi
    while :; do
        ask "Folder of your docker-compose.yml" "$(dirname "$D")"; PROJECT="$ANS"
        F=""; for n in compose.yaml compose.yml docker-compose.yml docker-compose.yaml; do [ -f "$PROJECT/$n" ] && { F="$PROJECT/$n"; break; }; done
        [ -n "$F" ] && break; echo "  No compose file in \"$PROJECT\"."
    done
    ok "compose: $F"
    SERVICES=$(docker compose -f "$F" config --services 2>/dev/null | tr '\n' ' ')
    [ -n "$SERVICES" ] && echo "  Services found : $SERVICES"
    while :; do
        ask "Jellyfin service name" "jellyfin"; SERVICE="$ANS"
        [ -z "$SERVICES" ] && break
        case " $SERVICES " in *" $SERVICE "*) break ;; esac; echo "  Unknown service."
    done
    CONTAINER=$(docker compose -f "$F" config 2>/dev/null | awk -v s="$SERVICE" '$0 ~ "^  "s":$" {f=1; next} f && /^  [^ ]/ {f=0} f && /container_name:/ {print $2; exit}')
    [ -n "$CONTAINER" ] || CONTAINER="$SERVICE"
    ask "Jellyfin container name" "$CONTAINER"; CONTAINER="$ANS"
}

# jf_login: asks for the address + admin credentials, fills JF_URL and TOKEN
jf_login() {
    if [ -n "$QUICK" ]; then JF_URL="${DET_URL:-http://localhost:8096}"
    else ask "Jellyfin address" "${DET_URL:-http://localhost:8096}"; JF_URL="${ANS%/}"; fi
    if [ -z "$DRY" ]; then
        printf '  Waiting for Jellyfin'
        i=0; until curl -sf -m 3 "$JF_URL/System/Info/Public" >/dev/null 2>&1; do
            i=$((i+1)); [ $i -gt 30 ] && { echo; die "Jellyfin does not answer at $JF_URL"; }
            printf '.'; sleep 2
        done; echo
        curl -s "$JF_URL/System/Info/Public" | grep -q '"StartupWizardCompleted":false' &&
            die "The first-run wizard is not finished: open $JF_URL, create your admin account, then run setup.sh again."
    fi
    echo "  Signing in as administrator (the password is not saved)."
    echo "  (Ctrl+C to quit at any time)"
    TRIES=0; SHOWPASS=0
    while :; do
        ask "Admin username" "${JF_USER:-}"; JF_USER="$ANS"
        askpass "Password (paste with right-click or Ctrl+Shift+V)"; JF_PASS="$ANS"
        if [ -n "$DRY" ]; then echo "  [dry-run] would sign in to $JF_URL as $JF_USER"; TOKEN=dry; break; fi
        AUTH_ID='Client="Jellyflair setup", Device="setup.sh", DeviceId="jellyflair-setup", Version="1.0"'
        _body=$(mktemp)
        _code=$(curl -s -m 15 -o "$_body" -w '%{http_code}' -X POST "$JF_URL/Users/AuthenticateByName" \
            -H "Authorization: MediaBrowser $AUTH_ID" -H 'Content-Type: application/json' \
            -d "{\"Username\":\"$(json_esc "$JF_USER")\",\"Pw\":\"$(json_esc "$JF_PASS")\"}")
        TOKEN=$(sed -n 's/.*"AccessToken":"\([^"]*\)".*/\1/p' "$_body"); rm -f "$_body"
        JF_PASS=""
        if [ -n "$TOKEN" ]; then ok "signed in"; break; fi
        TRIES=$((TRIES+1))
        case "$_code" in
            401) warn "Credentials refused by Jellyfin (wrong name or password)." ;;
            000) warn "Cannot reach $JF_URL." ;;
            *)   warn "Unexpected answer from Jellyfin (HTTP $_code)." ;;
        esac
        if [ "$SHOWPASS" != 1 ] && yesno "Show the password while typing next time?" n; then SHOWPASS=1; fi
        echo "  Attempt $((TRIES+1))..."
    done
    SHOWPASS=0
}

# =============================================================================
#  INSTALL
# =============================================================================
do_install() {
    printf '%s\n  Jellyflair: installation%s\n' "$B" "$N"

    # ---------- 1. Theme questions --------------------------------------------
    title "1/5  Appearance"
    KEEP_CONF=""
    if [ -f "$D/theme.conf" ]; then
        if [ -n "$QUICK" ]; then KEEP_CONF=1; ok "existing theme.conf kept"
        else
            warn "theme.conf already exists."
            yesno "Keep it as is?" y && KEEP_CONF=1
        fi
    fi

    if [ -z "$KEEP_CONF" ] && [ -n "$QUICK" ]; then
        ask "Name of your service (logo, tab, installed app)" "Jellyflair"; THEME_NAME=$(clean "$ANS")
        [ -n "$THEME_NAME" ] || THEME_NAME="Jellyflair"
        ACCENT="#e50914"; BACKGROUND="#000000"; LANGUAGE="auto"; DESCRIPTION=""; PUBLIC_URL=""
        HERO=1; HERO_COUNT=6; HERO_DELAY=10; HOVER_PREVIEW=1; SIDE_RAIL=1; ANIMATIONS=1; CARD_BADGE=1; CARDS_PER_ROW=5.25
        WRITE_CONF=1
    elif [ -z "$KEEP_CONF" ]; then
        echo "  Identity"
        ask "Name of your service (logo, tab, installed app)" "Jellyflair"; THEME_NAME=$(clean "$ANS")
        [ -n "$THEME_NAME" ] || THEME_NAME="Jellyflair"
        askhex "Main color (e.g. #e50914 red, #1db954 green, #3b82f6 blue)" "#e50914"; ACCENT="$ANS"
        askhex "Background color (#000000 black, #141414 Netflix grey)" "#000000"; BACKGROUND="$ANS"
        while :; do
            ask "Interface language (auto = browser language / fr / en)" "auto"; LANGUAGE="$ANS"
            case "$LANGUAGE" in auto|fr|en) break ;; esac; echo "  auto, fr or en."
        done
        ask "Tagline (Discord/WhatsApp link preview, empty = the name)" ""; DESCRIPTION=$(clean "$ANS")
        ask "Public address if you have one (e.g. https://movies.example.com, empty otherwise)" ""; PUBLIC_URL=$(clean "${ANS%/}")

        echo "  Features"
        if yesno "Featured banner at the top of the home page?" y; then HERO=1; else HERO=0; fi
        HERO_COUNT=6; HERO_DELAY=10; HOVER_PREVIEW=1
        if [ "$HERO" = 1 ]; then
            asknum "  Number of titles cycling in the banner" "6" '^[0-9]+$'; HERO_COUNT="$ANS"
            asknum "  Seconds between two titles" "10" '^[0-9]+$'; HERO_DELAY="$ANS"
            if yesno "  Hovering a thumbnail updates the banner?" y; then HOVER_PREVIEW=1; else HOVER_PREVIEW=0; fi
        fi
        if yesno "Icon bar on the left (desktop)?" y; then SIDE_RAIL=1; else SIDE_RAIL=0; fi
        if yesno "Animations (zoom, fade-ins)?" y; then ANIMATIONS=1; else ANIMATIONS=0; fi
        if yesno "Badge (initial of the name) on each thumbnail?" y; then CARD_BADGE=1; else CARD_BADGE=0; fi
        asknum "Thumbnails per screen (5.25 = the 6th peeks out)" "5.25" '^[0-9]+(\.[0-9]+)?$'; CARDS_PER_ROW="$ANS"

        title "Summary"
        printf '  %s %s\n  %s %s\n  %s %s\n  %s %s\n' "Name ..............." "$THEME_NAME" "Main color ........" "$ACCENT" "Background ........" "$BACKGROUND" "Language .........." "$LANGUAGE"
        printf '  %s %s\n  %s %s\n' "Tagline ..........." "${DESCRIPTION:-(the name)}" "Public address ...." "${PUBLIC_URL:-(none)}"
        printf '  %s %s (%s titles, %s s, hover: %s)\n' "Banner ............." "$(onoff $HERO)" "$HERO_COUNT" "$HERO_DELAY" "$(onoff $HOVER_PREVIEW)"
        printf '  %s %s\n  %s %s\n  %s %s\n  %s %s\n' "Side bar .........." "$(onoff $SIDE_RAIL)" "Animations ........." "$(onoff $ANIMATIONS)" "Badges ............" "$(onoff $CARD_BADGE)" "Thumbs/screen ....." "$CARDS_PER_ROW"
        yesno "All good, continue?" y || { echo "  Cancelled: nothing was changed."; exit 0; }
        WRITE_CONF=1
    fi

    if [ -n "${WRITE_CONF:-}" ]; then
        if [ -n "$DRY" ]; then echo "  [dry-run] would write $D/theme.conf"; else
            {
                echo "# Generated by setup.sh: see theme.conf.example for every option."
                printf 'THEME_NAME="%s"\nACCENT="%s"\nBACKGROUND="%s"\nLANGUAGE="%s"\n' "$THEME_NAME" "$ACCENT" "$BACKGROUND" "$LANGUAGE"
                printf 'DESCRIPTION="%s"\nPUBLIC_URL="%s"\n' "$DESCRIPTION" "$PUBLIC_URL"
                printf 'HERO="%s"\nHERO_COUNT="%s"\nHERO_DELAY="%s"\nHOVER_PREVIEW="%s"\n' "$HERO" "$HERO_COUNT" "$HERO_DELAY" "$HOVER_PREVIEW"
                printf 'SIDE_RAIL="%s"\nANIMATIONS="%s"\nCARD_BADGE="%s"\nCARDS_PER_ROW="%s"\n' "$SIDE_RAIL" "$ANIMATIONS" "$CARD_BADGE" "$CARDS_PER_ROW"
            } > "$D/theme.conf"
            ok "theme.conf written"
        fi
    fi
    run mkdir -p "$D/custom"

    # Logo: a custom/logo.* (the Jellyflair one shipped with the repo) wins over the logo
    # generated from the name. If the name changed, set it aside so the logo follows the name.
    NAME_NOW="${THEME_NAME:-}"
    [ -n "$NAME_NOW" ] || NAME_NOW=$(sed -n 's/^THEME_NAME="\(.*\)"/\1/p' "$D/theme.conf" 2>/dev/null)
    if [ -n "$NAME_NOW" ] && [ "$NAME_NOW" != "Jellyflair" ]; then
        for e in svg png webp; do
            [ -f "$D/custom/logo.$e" ] || continue
            warn "custom/logo.$e exists: it would replace the \"$NAME_NOW\" logo (it keeps the old name)."
            if [ -n "$QUICK" ] || yesno "Set it aside and generate the logo from the name \"$NAME_NOW\"?" y; then
                run mv "$D/custom/logo.$e" "$D/custom/logo-old.$e.bak" && ok "logo set aside: custom/logo-old.$e.bak (rename it to logo.$e to restore)"
            fi
        done
    fi

    # ---------- 2. Docker -----------------------------------------------------
    title "2/5  Docker"
    find_compose

    OUT="$D/jellyflair.compose.yml"
    if [ -n "$DRY" ]; then echo "  [dry-run] would write $OUT (service $SERVICE)"; else
        cat > "$OUT" <<YML
# Generated by setup.sh: add it to your docker compose command.
services:
  $SERVICE:
    entrypoint: ["/bin/sh", "/jellyflair/src/start.sh"]
    volumes:
      - $D:/jellyflair:ro
YML
        ok "$OUT written"
    fi
    if grep -q ':/jellyflair' "$F" 2>/dev/null; then
        ok "Your compose already references Jellyflair: the override is optional."
        COMPOSE_ARGS="-f $F"
    else
        COMPOSE_ARGS="-f $F -f $OUT"
    fi

    if [ -n "$QUICK" ] || yesno "(Re)start Jellyfin now with the theme?" y; then
        # shellcheck disable=SC2086
        run docker compose $COMPOSE_ARGS up -d "$SERVICE" && ok "Jellyfin restarted"
    else
        echo "  Command to run later :  docker compose $COMPOSE_ARGS up -d $SERVICE"
    fi

    # ---------- 3. Libraries --------------------------------------------------
    title "3/5  Jellyfin libraries"
    echo "  Without a library, the home page shows \"There is nothing here\"."
    JF_URL=""; TOKEN=""
    if [ -n "$QUICK" ] || yesno "Create / check the libraries now?" y; then
        jf_login

        EXISTING=""
        [ -z "$DRY" ] && EXISTING=$(curl -s -m 10 -H "Authorization: MediaBrowser Token=\"$TOKEN\"" "$JF_URL/Library/VirtualFolders" | grep -o '"Name":"[^"]*","Locations":\[[^]]*\]' )
        [ -n "$EXISTING" ] && { echo "  Libraries already present :"; echo "$EXISTING" | sed 's/^/    /'; }

        add_library() {  # name type path
            _n="$1"; _t="$2"; _p="$3"
            if [ -z "$DRY" ]; then
                docker exec "$CONTAINER" test -d "$_p" 2>/dev/null ||
                    { warn "\"$_p\" not found INSIDE container $CONTAINER: add the volume to the compose file (e.g. /data/media:/data/media:ro)."; return 1; }
                printf '%s' "$EXISTING" | grep -q "\"Name\":\"$_n\"" && { warn "\"$_n\" already exists: skipped."; return 0; }
                _nq=$(printf '%s' "$_n" | sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/&/%26/g')
                _pq=$(printf '%s' "$_p" | sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/&/%26/g')
                _c=$(curl -s -m 30 -o /dev/null -w '%{http_code}' -X POST -H "Authorization: MediaBrowser Token=\"$TOKEN\"" -H 'Content-Type: application/json' \
                    -d "{\"LibraryOptions\":{\"PathInfos\":[{\"Path\":\"$(json_esc "$_p")\"}]}}" \
                    "$JF_URL/Library/VirtualFolders?name=$_nq&collectionType=$_t&refreshLibrary=true&paths=$_pq")
                case "$_c" in 2??) ok "\"$_n\" created ($_t → $_p), scan started" ;; *) warn "failed for \"$_n\" (HTTP $_c)" ;; esac
            else echo "  [dry-run] would create \"$_n\" ($_t → $_p)"; fi
        }

        if [ -n "$QUICK" ]; then
            # Movies / TV shows: take the first usual folder that exists in the container
            for _c in /data/media/movies /data/movies /media/movies /movies /data/films; do
                docker exec "$CONTAINER" test -d "$_c" 2>/dev/null && { add_library "Movies" movies "$_c"; break; }
            done
            for _c in /data/media/tv /data/tv /data/tvshows /media/tv /tv /data/series; do
                docker exec "$CONTAINER" test -d "$_c" 2>/dev/null && { add_library "TV shows" tvshows "$_c"; break; }
            done
        fi
        while [ -z "$QUICK" ] && yesno "Add a library?" y; do
            echo "  Types:  1) Movies   2) TV shows   3) Music   4) Books   5) Videos/other"
            ask "Type" "1"
            case "$ANS" in 1) LT=movies; DN="Movies" ;; 2) LT=tvshows; DN="TV shows" ;; 3) LT=music; DN="Music" ;; 4) LT=books; DN="Books" ;; *) LT=homevideos; DN="Videos" ;; esac
            ask "Library name" "$DN"; LN="$ANS"
            ask "Path as seen FROM INSIDE the Jellyfin container" "/data/media/$( [ "$LT" = movies ] && echo movies || echo tv )"; LP="$ANS"
            add_library "$LN" "$LT" "$LP"
        done
    fi

    # ---------- 4. Options ----------------------------------------------------
    title "4/5  Options"
    if [ -z "$QUICK" ] && [ -n "$TOKEN" ] && yesno "Generate the poster wall for the login page?" n; then
        if [ -n "$DRY" ]; then echo "  [dry-run] JF_KEY=<temporary key> sh tools/login-wall.sh"; else
            JELLYFIN_URL="$JF_URL" JF_KEY="$TOKEN" sh "$D/tools/login-wall.sh" && ok "poster wall generated"
        fi
    fi
    # LG / Samsung TV apps: they read Jellyfin's "custom CSS" (branding.xml).
    # Installed by default; in --advanced mode we ask for confirmation.
    if [ -n "$QUICK" ] || yesno "Also install the theme for the LG / Samsung TV apps?" y; then
        if ! command -v python3 >/dev/null 2>&1; then
            warn "python3 not found: TV apps skipped (install python3 then run: sh tools/tv-apps.sh)."
        else
            warn "Run tools/tv-apps.sh again after every theme change."
            if [ -n "$DRY" ]; then echo "  [dry-run] CONTAINER=$CONTAINER sh tools/tv-apps.sh"; else
                CONTAINER="$CONTAINER" sh "$D/tools/tv-apps.sh" && ok "theme applied to the TV apps (Jellyfin restarted)" ||
                    warn "TV apps step failed: run \"sh tools/tv-apps.sh\" later."
            fi
        fi
    fi

    # ---------- 5. Check ------------------------------------------------------
    title "5/5  Check"
    if [ -z "$DRY" ] && { [ -n "$QUICK" ] || yesno "Run the check?" y; }; then
        sleep 8
        CONTAINER="$CONTAINER" JELLYFIN_URL="${JF_URL:-http://localhost:8096}" sh "$D/tools/check.sh"
    fi

    printf '\n%sDone.%s Reload the page with Ctrl+F5.\n' "$B" "$N"
    echo "  Reminder: Jellyfin → Settings → Display → Theme → Dark."
    echo "  To recreate the container later, always use:"
    echo "    docker compose $COMPOSE_ARGS up -d $SERVICE"
    echo "  To remove everything:  sh setup.sh  → Uninstall"
}

# =============================================================================
#  UNINSTALL
# =============================================================================
do_uninstall() {
    printf '%s\n  Jellyflair: uninstallation%s\n' "$B" "$N"
    [ -n "$DRY" ] && warn "--dry-run mode: nothing will be changed"
    echo "  This removes the theme. Your movies, shows, libraries and users are not touched."
    yesno "Continue?" n || { echo "  Cancelled: nothing was changed."; exit 0; }

    title "1/4  Docker"
    find_compose
    TS=$(date +%Y%m%d-%H%M%S)

    # Compose edited directly (Jellyflair entrypoint / volume) -> remove them, with a backup
    if grep -q 'jellyflair' "$F" 2>/dev/null; then
        warn "Your compose references Jellyflair (entrypoint and/or volume):"
        grep -n 'jellyflair' "$F" | sed 's/^/    /'
        if yesno "Remove these lines (backup: $F.bak-jellyflair-$TS)?" y; then
            if [ -n "$DRY" ]; then echo "  [dry-run] would remove the entrypoint …/start.sh and :/jellyflair volume lines"; else
                cp -p "$F" "$F.bak-jellyflair-$TS"
                sed -i -e '/\/jellyflair\/src\/start\.sh/d' -e '/:\/jellyflair\(:ro\)\?[[:space:]]*$/d' "$F"
                if grep -q 'jellyflair' "$F"; then
                    warn "Some mentions are left to remove by hand:"; grep -n 'jellyflair' "$F" | sed 's/^/    /'
                else ok "compose cleaned"; fi
            fi
        fi
    else
        ok "Your compose does not reference Jellyflair: nothing to remove."
    fi

    if yesno "Restart Jellyfin WITHOUT the theme now?" y; then
        run docker compose -f "$F" up -d "$SERVICE" && ok "Jellyfin restarted without the theme"
        # patched copy of the web UI, in the container's cache
        [ -z "$DRY" ] && docker exec "$CONTAINER" rm -rf /cache/web-jellyflair 2>/dev/null
    else
        echo "  To do later :  docker compose -f $F up -d $SERVICE"
    fi

    title "2/4  Jellyfin CSS"
    echo "  Older Jellyflair versions and the TV-apps step store their CSS in Dashboard → General."
    TOKEN=""
    if yesno "Check and clean this custom CSS?" y; then
        jf_login
        if [ -n "$DRY" ]; then echo "  [dry-run] would empty the custom CSS if it contains \"Jellyflair\""; else
            CSS=$(curl -s -m 10 "$JF_URL/Branding/Css" 2>/dev/null)
            if printf '%s' "$CSS" | grep -qi 'jellyflair'; then
                BK="$D/branding-css-before-uninstall-$TS.css"
                printf '%s' "$CSS" > "$BK"; ok "Current CSS saved : $BK"
                c=$(curl -s -m 15 -o /dev/null -w '%{http_code}' -X POST -H "Authorization: MediaBrowser Token=\"$TOKEN\"" -H 'Content-Type: application/json' \
                    -d '{"LoginDisclaimer":"","CustomCss":"","SplashscreenEnabled":false}' "$JF_URL/System/Configuration/branding")
                case "$c" in 2??) ok "custom CSS emptied" ;; *) warn "failed (HTTP $c): empty it by hand in Dashboard → General" ;; esac
            else ok "No Jellyflair CSS in Jellyfin."; fi
        fi
    fi

    title "3/4  Generated files"
    for f in "$D/jellyflair.compose.yml"; do
        [ -f "$f" ] && { yesno "Delete $(basename "$f") ?" y && run rm -f "$f" && ok "deleted"; }
    done
    [ -f "$D/theme.conf" ] && { yesno "Delete theme.conf (your settings)?" n && run rm -f "$D/theme.conf" && ok "deleted"; }
    if [ -n "$(ls -A "$D/custom" 2>/dev/null | grep -v '^README.md$')" ]; then
        yesno "Delete your own files in custom/ (logo, icons, preview...)?" n &&
            { [ -n "$DRY" ] && echo "  [dry-run] would empty custom/ (except README.md)" || { find "$D/custom" -mindepth 1 ! -name README.md -exec rm -rf {} + ; ok "custom/ emptied"; }; }
    fi

    title "4/4  Repository folder"
    echo "  The folder $D itself is not deleted."
    echo "  If you no longer need it :  rm -rf $D"

    printf '\n%sDone.%s Jellyfin is back to its original interface. Reload the page with Ctrl+F5.\n' "$B" "$N"
}

# =============================================================================
#  MENU
# =============================================================================
printf '%s\n  Jellyflair%s\n' "$B" "$N"
[ -n "$DRY" ] && warn "--dry-run mode: nothing will be changed"
echo "  What do you want to do?"
echo "    1) Install"
echo "    2) Uninstall"
echo "    3) Quit"
while :; do
    ask "Your choice" "1"
    case "$ANS" in
        1|i|I|install)            do_install;   break ;;
        2|u|U|d|D|uninstall)      do_uninstall; break ;;
        3|q|Q|quit)               echo "  See you soon."; break ;;
        *) echo "  Answer 1, 2 or 3." ;;
    esac
done
