#!/bin/sh
# Jellyflair : assistant interactif d'installation et de désinstallation.
#
#   sh setup.sh               menu : installer / désinstaller
#   sh setup.sh --dry-run     n'écrit rien, ne lance rien : affiche ce qui serait fait
#   sh setup.sh --advanced    pose toutes les questions (couleurs, fonctions, chemins…)
#
# Par défaut l'installation est RAPIDE : une seule question (le nom), le reste est
# détecté ou pris par défaut (Jellyfin, compose, médiathèques Films/Séries, relance, contrôle).
#
# INSTALLER   pose des questions (nom, couleurs, langue, fonctions…), récapitule,
#             puis écrit theme.conf, génère l'override docker compose, relance
#             Jellyfin et crée les médiathèques (évite « Il n'y a rien ici »).
# DÉSINSTALLER remet Jellyfin à l'état d'origine : retire le thème du conteneur,
#             nettoie le CSS de Jellyfin, supprime les fichiers générés.
#             Tes films, séries, médiathèques et utilisateurs ne sont jamais touchés.
#
# Aucun mot de passe n'est stocké : il sert à obtenir un jeton temporaire, en mémoire.
set -u
D=$(cd "$(dirname "$0")" && pwd)
DRY=""; QUICK=1
for _a in "$@"; do
    case "$_a" in
        --dry-run) DRY=1 ;;
        --advanced|--avance|--avancé) QUICK="" ;;   # pose toutes les questions
        -h|--help) sed -n 2,17p "$0"; exit 0 ;;
    esac
done

# ---------- langue du script (fr / en) ---------------------------------------
# T "français" "english" : renvoie le texte dans la langue choisie
LG=""
case "${JELLYFLAIR_LANG:-}" in fr|en) LG="$JELLYFLAIR_LANG" ;; esac
T() { if [ "$LG" = en ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

# ---------- petites fonctions d'interface ------------------------------------
B=$(printf '\033[1m'); G=$(printf '\033[32m'); R=$(printf '\033[31m'); Y=$(printf '\033[33m'); N=$(printf '\033[0m')
[ -t 1 ] || { B=""; G=""; R=""; Y=""; N=""; }
title() { printf '\n%s== %s ==%s\n' "$B" "$1" "$N"; }
ok()    { printf '  %s✓%s %s\n' "$G" "$N" "$1"; }
warn()  { printf '  %s!%s %s\n' "$Y" "$N" "$1"; }
die()   { printf '  %s✗ %s%s\n' "$R" "$1" "$N" >&2; exit 1; }
run()   { if [ -n "$DRY" ]; then printf '  [dry-run] %s\n' "$*"; else "$@"; fi; }
eof()   { echo; die "$(T "Entrée fermée : arrêt du script (rien n'a été laissé à moitié fait par cette étape)." "Input closed: script stopped (nothing was left half-done by this step).")"; }

# ask "Question" "défaut"  → réponse dans $ANS
ask() {
    if [ -n "$2" ]; then printf '%s? %s%s [%s] ' "$B" "$1" "$N" "$2"; else printf '%s? %s%s ' "$B" "$1" "$N"; fi
    IFS= read -r ANS || eof
    [ -n "$ANS" ] || ANS="$2"
}
# yesno "Question" o|n → code retour 0 si oui
yesno() {
    d="$2"
    if [ "$LG" = en ]; then [ "$d" = o ] && hint="Y/n" || hint="y/N"; else [ "$d" = o ] && hint="O/n" || hint="o/N"; fi
    while :; do
        printf '%s? %s%s [%s] ' "$B" "$1" "$N" "$hint"; IFS= read -r a || eof
        [ -n "$a" ] || a="$d"
        case "$a" in o|O|y|Y|oui|yes) return 0 ;; n|N|non|no) return 1 ;; esac
        echo "  $(T "Réponds par o ou n." "Answer y or n.")"
    done
}
# askhex "Question" "défaut" → $ANS (couleur #rrggbb validée)
askhex() {
    while :; do
        ask "$1" "$2"
        echo "$ANS" | grep -Eq '^#[0-9a-fA-F]{6}$' && return 0
        echo "  $(T "Format attendu : #rrggbb" "Expected format: #rrggbb")"
    done
}
# asknum "Question" "défaut" "regex" → $ANS
asknum() {
    while :; do
        ask "$1" "$2"
        echo "$ANS" | grep -Eq "$3" && return 0
        echo "  $(T "Valeur numérique attendue." "Numeric value expected.")"
    done
}
# askpass "Question" → $ANS (saisie masquée, ou visible si SHOWPASS=1)
# Le collage (clic droit / Ctrl+Maj+V) fonctionne mais rien ne s'affiche : on
# annonce donc le nombre de caractères reçus pour que tu saches que c'est passé.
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
        printf '  %s%s%s\n' "$Y" "$(T "$(printf '%s' "$ANS" | wc -m | tr -d ' ') caractère(s) reçu(s)" "$(printf '%s' "$ANS" | wc -m | tr -d ' ') character(s) received")" "$N"
    fi
}
# valeurs sûres pour theme.conf (pas de guillemet, de $ ni d'antislash)
clean() { printf '%s' "$1" | tr -d '"$`\\'; }
json_esc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
onoff() { if [ "$1" = 1 ]; then T "oui" "yes"; else T "non" "no"; fi; }

# ---------- choix de la langue au démarrage ----------------------------------
if [ -z "$LG" ]; then
    case "${LANG:-}" in en*) _d=2 ;; *) _d=1 ;; esac
    printf '\n%s  Langue / Language%s\n    1) Français\n    2) English\n' "$B" "$N"
    while :; do
        printf '%s? %s%s [%s] ' "$B" "Choix / Choice" "$N" "$_d"; IFS= read -r _a || { echo; exit 1; }
        [ -n "$_a" ] || _a="$_d"
        case "$_a" in 1|fr|FR|f|F) LG=fr; break ;; 2|en|EN|e|E) LG=en; break ;; esac
        echo "  1 / 2"
    done
fi

command -v docker >/dev/null 2>&1 || die "$(T "docker est introuvable." "docker not found.")"
docker compose version >/dev/null 2>&1 || die "$(T "« docker compose » (v2) est introuvable." "\"docker compose\" (v2) not found.")"
command -v curl >/dev/null 2>&1 || die "$(T "curl est introuvable." "curl not found.")"

# ---------- étapes communes : compose, service, conteneur --------------------
# detect_jellyfin : repère tout seul le conteneur Jellyfin qui tourne (via docker + labels compose)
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
        printf '  %s %s\n' "$(T "Jellyfin détecté :" "Jellyfin detected:")" "$B$DET_C$N"
        echo "    $(T "service" "service") : $DET_S"
        echo "    compose : $DET_F"
        [ -n "$DET_URL" ] && echo "    $(T "adresse" "address") : $DET_URL"
        if yesno "$(T "C'est bien ce Jellyfin ?" "Is this the right Jellyfin?")" o; then
            F="$DET_F"; PROJECT=$(dirname "$F"); SERVICE="$DET_S"; CONTAINER="$DET_C"
            ok "compose: $F"
            return 0
        fi
    else
        warn "$(T "Aucun conteneur Jellyfin détecté en cours d'exécution : saisie manuelle." "No running Jellyfin container detected: manual entry.")"
    fi
    while :; do
        ask "$(T "Dossier de ton docker-compose.yml" "Folder of your docker-compose.yml")" "$(dirname "$D")"; PROJECT="$ANS"
        F=""; for n in compose.yaml compose.yml docker-compose.yml docker-compose.yaml; do [ -f "$PROJECT/$n" ] && { F="$PROJECT/$n"; break; }; done
        [ -n "$F" ] && break; echo "  $(T "Aucun fichier compose dans « $PROJECT »." "No compose file in \"$PROJECT\".")"
    done
    ok "compose: $F"
    SERVICES=$(docker compose -f "$F" config --services 2>/dev/null | tr '\n' ' ')
    [ -n "$SERVICES" ] && echo "  $(T "Services trouvés" "Services found") : $SERVICES"
    while :; do
        ask "$(T "Nom du service Jellyfin" "Jellyfin service name")" "jellyfin"; SERVICE="$ANS"
        [ -z "$SERVICES" ] && break
        case " $SERVICES " in *" $SERVICE "*) break ;; esac; echo "  $(T "Service inconnu." "Unknown service.")"
    done
    CONTAINER=$(docker compose -f "$F" config 2>/dev/null | awk -v s="$SERVICE" '$0 ~ "^  "s":$" {f=1; next} f && /^  [^ ]/ {f=0} f && /container_name:/ {print $2; exit}')
    [ -n "$CONTAINER" ] || CONTAINER="$SERVICE"
    ask "$(T "Nom du conteneur Jellyfin" "Jellyfin container name")" "$CONTAINER"; CONTAINER="$ANS"
}

# jf_login : demande l'adresse + identifiants admin, remplit JF_URL et TOKEN
jf_login() {
    if [ -n "$QUICK" ]; then JF_URL="${DET_URL:-http://localhost:8096}"
    else ask "$(T "Adresse de Jellyfin" "Jellyfin address")" "${DET_URL:-http://localhost:8096}"; JF_URL="${ANS%/}"; fi
    if [ -z "$DRY" ]; then
        printf '  %s' "$(T "Attente de Jellyfin" "Waiting for Jellyfin")"
        i=0; until curl -sf -m 3 "$JF_URL/System/Info/Public" >/dev/null 2>&1; do
            i=$((i+1)); [ $i -gt 30 ] && { echo; die "$(T "Jellyfin ne répond pas sur $JF_URL" "Jellyfin does not answer at $JF_URL")"; }
            printf '.'; sleep 2
        done; echo
        curl -s "$JF_URL/System/Info/Public" | grep -q '"StartupWizardCompleted":false' &&
            die "$(T "L'assistant de premier démarrage n'est pas terminé : ouvre $JF_URL, crée ton compte admin, puis relance setup.sh." "The first-run wizard is not finished: open $JF_URL, create your admin account, then run setup.sh again.")"
    fi
    echo "  $(T "Connexion en administrateur (le mot de passe n'est pas enregistré)." "Signing in as administrator (the password is not saved).")"
    echo "  $(T "(Ctrl+C pour quitter à tout moment)" "(Ctrl+C to quit at any time)")"
    TRIES=0; SHOWPASS=0
    while :; do
        ask "$(T "Utilisateur admin" "Admin username")" "${JF_USER:-}"; JF_USER="$ANS"
        askpass "$(T "Mot de passe (colle-le avec clic droit ou Ctrl+Maj+V)" "Password (paste with right-click or Ctrl+Shift+V)")"; JF_PASS="$ANS"
        if [ -n "$DRY" ]; then echo "  [dry-run] $(T "se connecterait à $JF_URL en tant que $JF_USER" "would sign in to $JF_URL as $JF_USER")"; TOKEN=dry; break; fi
        AUTH_ID='Client="Jellyflair setup", Device="setup.sh", DeviceId="jellyflair-setup", Version="1.0"'
        _body=$(mktemp)
        _code=$(curl -s -m 15 -o "$_body" -w '%{http_code}' -X POST "$JF_URL/Users/AuthenticateByName" \
            -H "Authorization: MediaBrowser $AUTH_ID" -H 'Content-Type: application/json' \
            -d "{\"Username\":\"$(json_esc "$JF_USER")\",\"Pw\":\"$(json_esc "$JF_PASS")\"}")
        TOKEN=$(sed -n 's/.*"AccessToken":"\([^"]*\)".*/\1/p' "$_body"); rm -f "$_body"
        JF_PASS=""
        if [ -n "$TOKEN" ]; then ok "$(T "connecté" "signed in")"; break; fi
        TRIES=$((TRIES+1))
        case "$_code" in
            401) warn "$(T "Identifiants refusés par Jellyfin (nom ou mot de passe incorrect)." "Credentials refused by Jellyfin (wrong name or password).")" ;;
            000) warn "$(T "Impossible de joindre $JF_URL." "Cannot reach $JF_URL.")" ;;
            *)   warn "$(T "Réponse inattendue de Jellyfin (HTTP $_code)." "Unexpected answer from Jellyfin (HTTP $_code).")" ;;
        esac
        if [ "$SHOWPASS" != 1 ] && yesno "$(T "Afficher le mot de passe pendant la frappe au prochain essai ?" "Show the password while typing next time?")" n; then SHOWPASS=1; fi
        echo "  $(T "Essai $((TRIES+1))…" "Attempt $((TRIES+1))…")"
    done
    SHOWPASS=0
}

# =============================================================================
#  INSTALLATION
# =============================================================================
do_install() {
    printf '%s\n  Jellyflair : %s%s\n' "$B" "$(T "installation" "installation")" "$N"

    # ---------- 1. Questions sur le thème -------------------------------------
    title "1/5  $(T "Apparence" "Appearance")"
    KEEP_CONF=""
    if [ -f "$D/theme.conf" ]; then
        if [ -n "$QUICK" ]; then KEEP_CONF=1; ok "$(T "theme.conf existant conservé" "existing theme.conf kept")"
        else
            warn "$(T "theme.conf existe déjà." "theme.conf already exists.")"
            yesno "$(T "Le garder tel quel ?" "Keep it as is?")" o && KEEP_CONF=1
        fi
    fi

    if [ -z "$KEEP_CONF" ] && [ -n "$QUICK" ]; then
        ask "$(T "Nom de ton service (logo, onglet, appli installée)" "Name of your service (logo, tab, installed app)")" "Jellyflair"; THEME_NAME=$(clean "$ANS")
        [ -n "$THEME_NAME" ] || THEME_NAME="Jellyflair"
        ACCENT="#e50914"; BACKGROUND="#000000"; LANGUAGE="$LG"; DESCRIPTION=""; PUBLIC_URL=""
        HERO=1; HERO_COUNT=6; HERO_DELAY=10; HOVER_PREVIEW=1; SIDE_RAIL=1; ANIMATIONS=1; CARD_BADGE=1; CARDS_PER_ROW=5.25
        WRITE_CONF=1
    elif [ -z "$KEEP_CONF" ]; then
        echo "  $(T "Identité" "Identity")"
        ask "$(T "Nom de ton service (logo, onglet, appli installée)" "Name of your service (logo, tab, installed app)")" "Jellyflair"; THEME_NAME=$(clean "$ANS")
        [ -n "$THEME_NAME" ] || THEME_NAME="Jellyflair"
        askhex "$(T "Couleur principale (ex. #e50914 rouge, #1db954 vert, #3b82f6 bleu)" "Main color (e.g. #e50914 red, #1db954 green, #3b82f6 blue)")" "#e50914"; ACCENT="$ANS"
        askhex "$(T "Couleur de fond (#000000 noir, #141414 gris Netflix)" "Background color (#000000 black, #141414 Netflix grey)")" "#000000"; BACKGROUND="$ANS"
        while :; do
            ask "$(T "Langue de l'interface (auto = celle du navigateur / fr / en)" "Interface language (auto = browser language / fr / en)")" "$LG"; LANGUAGE="$ANS"
            case "$LANGUAGE" in auto|fr|en) break ;; esac; echo "  $(T "auto, fr ou en." "auto, fr or en.")"
        done
        ask "$(T "Phrase de présentation (aperçu des liens Discord/WhatsApp, vide = le nom)" "Tagline (Discord/WhatsApp link preview, empty = the name)")" ""; DESCRIPTION=$(clean "$ANS")
        ask "$(T "Adresse publique si tu en as une (ex. https://films.exemple.fr, vide sinon)" "Public address if you have one (e.g. https://movies.example.com, empty otherwise)")" ""; PUBLIC_URL=$(clean "${ANS%/}")

        echo "  $(T "Fonctions" "Features")"
        if yesno "$(T "Bannière « à la une » en haut de l'accueil ?" "Featured banner at the top of the home page?")" o; then HERO=1; else HERO=0; fi
        HERO_COUNT=6; HERO_DELAY=10; HOVER_PREVIEW=1
        if [ "$HERO" = 1 ]; then
            asknum "  $(T "Nombre de titres qui défilent dans la bannière" "Number of titles cycling in the banner")" "6" '^[0-9]+$'; HERO_COUNT="$ANS"
            asknum "  $(T "Secondes entre deux titres" "Seconds between two titles")" "10" '^[0-9]+$'; HERO_DELAY="$ANS"
            if yesno "  $(T "Survoler une vignette met la bannière à jour ?" "Hovering a thumbnail updates the banner?")" o; then HOVER_PREVIEW=1; else HOVER_PREVIEW=0; fi
        fi
        if yesno "$(T "Barre d'icônes à gauche (ordinateur) ?" "Icon bar on the left (desktop)?")" o; then SIDE_RAIL=1; else SIDE_RAIL=0; fi
        if yesno "$(T "Animations (zoom, apparitions) ?" "Animations (zoom, fade-ins)?")" o; then ANIMATIONS=1; else ANIMATIONS=0; fi
        if yesno "$(T "Pastille (initiale du nom) sur chaque vignette ?" "Badge (initial of the name) on each thumbnail?")" o; then CARD_BADGE=1; else CARD_BADGE=0; fi
        asknum "$(T "Vignettes par écran (5.25 = la 6e dépasse un peu)" "Thumbnails per screen (5.25 = the 6th peeks out)")" "5.25" '^[0-9]+(\.[0-9]+)?$'; CARDS_PER_ROW="$ANS"

        title "$(T "Récapitulatif" "Summary")"
        printf '  %s %s\n  %s %s\n  %s %s\n  %s %s\n' "$(T "Nom ................" "Name ...............")" "$THEME_NAME" "$(T "Couleur principale ." "Main color ........")" "$ACCENT" "$(T "Fond ..............." "Background ........")" "$BACKGROUND" "$(T "Langue ............." "Language ..........")" "$LANGUAGE"
        printf '  %s %s\n  %s %s\n' "$(T "Présentation ......." "Tagline ...........")" "${DESCRIPTION:-$(T "(le nom)" "(the name)")}" "$(T "Adresse publique ..." "Public address ....")" "${PUBLIC_URL:-$(T "(aucune)" "(none)")}"
        printf '  %s %s (%s %s, %s s, %s : %s)\n' "$(T "Bannière ..........." "Banner .............")" "$(onoff $HERO)" "$HERO_COUNT" "$(T "titres" "titles")" "$HERO_DELAY" "$(T "survol" "hover")" "$(onoff $HOVER_PREVIEW)"
        printf '  %s %s\n  %s %s\n  %s %s\n  %s %s\n' "$(T "Barre latérale ....." "Side bar ..........")" "$(onoff $SIDE_RAIL)" "Animations ........." "$(onoff $ANIMATIONS)" "$(T "Pastilles .........." "Badges ............")" "$(onoff $CARD_BADGE)" "$(T "Vignettes/écran ...." "Thumbs/screen .....")" "$CARDS_PER_ROW"
        yesno "$(T "C'est bon, on continue ?" "All good, continue?")" o || { echo "  $(T "Annulé : rien n'a été modifié." "Cancelled: nothing was changed.")"; exit 0; }
        WRITE_CONF=1
    fi

    if [ -n "${WRITE_CONF:-}" ]; then
        if [ -n "$DRY" ]; then echo "  [dry-run] $(T "écrirait" "would write") $D/theme.conf"; else
            {
                echo "# Généré par setup.sh : voir theme.conf.example pour toutes les options."
                printf 'THEME_NAME="%s"\nACCENT="%s"\nBACKGROUND="%s"\nLANGUAGE="%s"\n' "$THEME_NAME" "$ACCENT" "$BACKGROUND" "$LANGUAGE"
                printf 'DESCRIPTION="%s"\nPUBLIC_URL="%s"\n' "$DESCRIPTION" "$PUBLIC_URL"
                printf 'HERO="%s"\nHERO_COUNT="%s"\nHERO_DELAY="%s"\nHOVER_PREVIEW="%s"\n' "$HERO" "$HERO_COUNT" "$HERO_DELAY" "$HOVER_PREVIEW"
                printf 'SIDE_RAIL="%s"\nANIMATIONS="%s"\nCARD_BADGE="%s"\nCARDS_PER_ROW="%s"\n' "$SIDE_RAIL" "$ANIMATIONS" "$CARD_BADGE" "$CARDS_PER_ROW"
            } > "$D/theme.conf"
            ok "$(T "theme.conf écrit" "theme.conf written")"
        fi
    fi
    run mkdir -p "$D/custom"

    # Logo : un custom/logo.* (celui de Jellyflair fourni avec le dépôt) passe avant le logo
    # généré depuis le nom. Si le nom a changé, on le met de côté pour que le logo suive le nom.
    NAME_NOW="${THEME_NAME:-}"
    [ -n "$NAME_NOW" ] || NAME_NOW=$(sed -n 's/^THEME_NAME="\(.*\)"/\1/p' "$D/theme.conf" 2>/dev/null)
    if [ -n "$NAME_NOW" ] && [ "$NAME_NOW" != "Jellyflair" ]; then
        for e in svg png webp; do
            [ -f "$D/custom/logo.$e" ] || continue
            warn "$(T "custom/logo.$e existe : il remplacerait le logo « $NAME_NOW » (il garde l'ancien nom)." "custom/logo.$e exists: it would replace the \"$NAME_NOW\" logo (it keeps the old name).")"
            if [ -n "$QUICK" ] || yesno "$(T "Le mettre de côté et générer le logo à partir du nom « $NAME_NOW » ?" "Set it aside and generate the logo from the name \"$NAME_NOW\"?")" o; then
                run mv "$D/custom/logo.$e" "$D/custom/logo-ancien.$e.bak" && ok "$(T "logo mis de côté : custom/logo-ancien.$e.bak (renomme-le en logo.$e pour le restaurer)" "logo set aside: custom/logo-ancien.$e.bak (rename it to logo.$e to restore)")"
            fi
        done
    fi

    # ---------- 2. Docker -----------------------------------------------------
    title "2/5  Docker"
    find_compose

    OUT="$D/jellyflair.compose.yml"
    if [ -n "$DRY" ]; then echo "  [dry-run] $(T "écrirait" "would write") $OUT (service $SERVICE)"; else
        cat > "$OUT" <<YML
# Généré par setup.sh : à ajouter à ta commande docker compose.
services:
  $SERVICE:
    entrypoint: ["/bin/sh", "/jellyflair/src/start.sh"]
    volumes:
      - $D:/jellyflair:ro
YML
        ok "$OUT $(T "écrit" "written")"
    fi
    if grep -q ':/jellyflair' "$F" 2>/dev/null; then
        ok "$(T "Ton compose référence déjà Jellyflair : l'override est facultatif." "Your compose already references Jellyflair: the override is optional.")"
        COMPOSE_ARGS="-f $F"
    else
        COMPOSE_ARGS="-f $F -f $OUT"
    fi

    if [ -n "$QUICK" ] || yesno "$(T "(Re)lancer Jellyfin maintenant avec le thème ?" "(Re)start Jellyfin now with the theme?")" o; then
        # shellcheck disable=SC2086
        run docker compose $COMPOSE_ARGS up -d "$SERVICE" && ok "$(T "Jellyfin relancé" "Jellyfin restarted")"
    else
        echo "  $(T "Commande à lancer plus tard" "Command to run later") :  docker compose $COMPOSE_ARGS up -d $SERVICE"
    fi

    # ---------- 3. Médiathèques -----------------------------------------------
    title "3/5  $(T "Médiathèques Jellyfin" "Jellyfin libraries")"
    echo "  $(T "Sans médiathèque, l'accueil affiche « Il n'y a rien ici »." "Without a library, the home page shows \"There is nothing here\".")"
    JF_URL=""; TOKEN=""
    if [ -n "$QUICK" ] || yesno "$(T "Créer / vérifier les médiathèques maintenant ?" "Create / check the libraries now?")" o; then
        jf_login

        EXISTING=""
        [ -z "$DRY" ] && EXISTING=$(curl -s -m 10 -H "Authorization: MediaBrowser Token=\"$TOKEN\"" "$JF_URL/Library/VirtualFolders" | grep -o '"Name":"[^"]*","Locations":\[[^]]*\]' )
        [ -n "$EXISTING" ] && { echo "  $(T "Médiathèques déjà présentes" "Libraries already present") :"; echo "$EXISTING" | sed 's/^/    /'; }

        add_library() {  # nom type chemin
            _n="$1"; _t="$2"; _p="$3"
            if [ -z "$DRY" ]; then
                docker exec "$CONTAINER" test -d "$_p" 2>/dev/null ||
                    { warn "$(T "« $_p » est introuvable DANS le conteneur $CONTAINER : ajoute le volume au compose (ex. /data/media:/data/media:ro)." "\"$_p\" not found INSIDE container $CONTAINER: add the volume to the compose file (e.g. /data/media:/data/media:ro).")"; return 1; }
                printf '%s' "$EXISTING" | grep -q "\"Name\":\"$_n\"" && { warn "$(T "« $_n » existe déjà : ignorée." "\"$_n\" already exists: skipped.")"; return 0; }
                _nq=$(printf '%s' "$_n" | sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/&/%26/g')
                _pq=$(printf '%s' "$_p" | sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/&/%26/g')
                _c=$(curl -s -m 30 -o /dev/null -w '%{http_code}' -X POST -H "Authorization: MediaBrowser Token=\"$TOKEN\"" -H 'Content-Type: application/json' \
                    -d "{\"LibraryOptions\":{\"PathInfos\":[{\"Path\":\"$(json_esc "$_p")\"}]}}" \
                    "$JF_URL/Library/VirtualFolders?name=$_nq&collectionType=$_t&refreshLibrary=true&paths=$_pq")
                case "$_c" in 2??) ok "$(T "« $_n » créée ($_t → $_p), analyse lancée" "\"$_n\" created ($_t → $_p), scan started")" ;; *) warn "$(T "échec pour « $_n » (HTTP $_c)" "failed for \"$_n\" (HTTP $_c)")" ;; esac
            else echo "  [dry-run] $(T "créerait" "would create") \"$_n\" ($_t → $_p)"; fi
        }

        if [ -n "$QUICK" ]; then
            # Films / Séries : on prend le premier dossier usuel qui existe dans le conteneur
            for _c in /data/media/movies /data/movies /media/movies /movies /data/films; do
                docker exec "$CONTAINER" test -d "$_c" 2>/dev/null && { add_library "$(T "Films" "Movies")" movies "$_c"; break; }
            done
            for _c in /data/media/tv /data/tv /data/tvshows /media/tv /tv /data/series; do
                docker exec "$CONTAINER" test -d "$_c" 2>/dev/null && { add_library "$(T "Séries" "TV shows")" tvshows "$_c"; break; }
            done
        fi
        while [ -z "$QUICK" ] && yesno "$(T "Ajouter une médiathèque ?" "Add a library?")" o; do
            echo "  $(T "Types :  1) Films   2) Séries   3) Musique   4) Livres   5) Vidéos/divers" "Types:  1) Movies   2) TV shows   3) Music   4) Books   5) Videos/other")"
            ask "Type" "1"
            case "$ANS" in 1) T=movies; DN=$(T "Films" "Movies") ;; 2) T=tvshows; DN=$(T "Séries" "TV shows") ;; 3) T=music; DN=$(T "Musique" "Music") ;; 4) T=books; DN=$(T "Livres" "Books") ;; *) T=homevideos; DN=$(T "Vidéos" "Videos") ;; esac
            ask "$(T "Nom de la médiathèque" "Library name")" "$DN"; LN="$ANS"
            ask "$(T "Chemin vu DEPUIS le conteneur Jellyfin" "Path as seen FROM INSIDE the Jellyfin container")" "/data/media/$( [ "$T" = movies ] && echo movies || echo tv )"; LP="$ANS"
            add_library "$LN" "$T" "$LP"
        done
    fi

    # ---------- 4. Options ----------------------------------------------------
    title "4/5  Options"
    if [ -z "$QUICK" ] && [ -n "$TOKEN" ] && yesno "$(T "Générer le mur d'affiches de la page de connexion ?" "Generate the poster wall for the login page?")" n; then
        if [ -n "$DRY" ]; then echo "  [dry-run] JF_KEY=<clé temporaire> sh tools/login-wall.sh"; else
            JELLYFIN_URL="$JF_URL" JF_KEY="$TOKEN" sh "$D/tools/login-wall.sh" && ok "$(T "mur d'affiches généré" "poster wall generated")"
        fi
    fi
    # Applis TV LG / Samsung : elles lisent le « CSS personnalisé » de Jellyfin (branding.xml).
    # Installé par défaut ; en mode --advanced on demande confirmation.
    if [ -n "$QUICK" ] || yesno "$(T "Installer aussi le thème pour les applis TV LG / Samsung ?" "Also install the theme for the LG / Samsung TV apps?")" o; then
        if ! command -v python3 >/dev/null 2>&1; then
            warn "$(T "python3 est introuvable : applis TV ignorées (installe python3 puis lance : sh tools/tv-apps.sh)." "python3 not found: TV apps skipped (install python3 then run: sh tools/tv-apps.sh).")"
        else
            warn "$(T "Relance tools/tv-apps.sh après chaque modification du thème." "Run tools/tv-apps.sh again after every theme change.")"
            if [ -n "$DRY" ]; then echo "  [dry-run] CONTAINER=$CONTAINER sh tools/tv-apps.sh"; else
                CONTAINER="$CONTAINER" sh "$D/tools/tv-apps.sh" && ok "$(T "thème appliqué aux applis TV (Jellyfin redémarré)" "theme applied to the TV apps (Jellyfin restarted)")" ||
                    warn "$(T "échec pour les applis TV : relance « sh tools/tv-apps.sh » plus tard." "TV apps step failed: run \"sh tools/tv-apps.sh\" later.")"
            fi
        fi
    fi

    # ---------- 5. Vérification -----------------------------------------------
    title "5/5  $(T "Vérification" "Check")"
    if [ -z "$DRY" ] && { [ -n "$QUICK" ] || yesno "$(T "Lancer la vérification ?" "Run the check?")" o; }; then
        sleep 8
        CONTAINER="$CONTAINER" JELLYFIN_URL="${JF_URL:-http://localhost:8096}" sh "$D/tools/check.sh"
    fi

    printf '\n%s%s%s %s\n' "$B" "$(T "Terminé." "Done.")" "$N" "$(T "Recharge la page avec Ctrl+F5." "Reload the page with Ctrl+F5.")"
    echo "  $(T "Rappel : Jellyfin → Paramètres → Affichage → Thème → Sombre." "Reminder: Jellyfin → Settings → Display → Theme → Dark.")"
    echo "  $(T "Pour recréer le conteneur plus tard, utilise toujours :" "To recreate the container later, always use:")"
    echo "    docker compose $COMPOSE_ARGS up -d $SERVICE"
    echo "  $(T "Pour tout retirer :  sh setup.sh  → Désinstaller" "To remove everything:  sh setup.sh  → Uninstall")"
}

# =============================================================================
#  DÉSINSTALLATION
# =============================================================================
do_uninstall() {
    printf '%s\n  Jellyflair : %s%s\n' "$B" "$(T "désinstallation" "uninstallation")" "$N"
    [ -n "$DRY" ] && warn "$(T "mode --dry-run : rien ne sera modifié" "--dry-run mode: nothing will be changed")"
    echo "  $(T "Ceci retire le thème. Tes films, séries, médiathèques et utilisateurs ne sont pas touchés." "This removes the theme. Your movies, shows, libraries and users are not touched.")"
    yesno "$(T "Continuer ?" "Continue?")" n || { echo "  $(T "Annulé : rien n'a été modifié." "Cancelled: nothing was changed.")"; exit 0; }

    title "1/4  Docker"
    find_compose
    TS=$(date +%Y%m%d-%H%M%S)

    # Compose modifié directement (entrypoint / volume Jellyflair) → on les retire, avec sauvegarde
    if grep -q 'jellyflair' "$F" 2>/dev/null; then
        warn "$(T "Ton compose référence Jellyflair (entrypoint et/ou volume) :" "Your compose references Jellyflair (entrypoint and/or volume):")"
        grep -n 'jellyflair' "$F" | sed 's/^/    /'
        if yesno "$(T "Retirer ces lignes (sauvegarde : $F.bak-jellyflair-$TS) ?" "Remove these lines (backup: $F.bak-jellyflair-$TS)?")" o; then
            if [ -n "$DRY" ]; then echo "  [dry-run] $(T "retirerait les lignes entrypoint …/start.sh et volume :/jellyflair" "would remove the entrypoint …/start.sh and :/jellyflair volume lines")"; else
                cp -p "$F" "$F.bak-jellyflair-$TS"
                sed -i -e '/\/jellyflair\/src\/start\.sh/d' -e '/:\/jellyflair\(:ro\)\?[[:space:]]*$/d' "$F"
                if grep -q 'jellyflair' "$F"; then
                    warn "$(T "Il reste des mentions à retirer à la main :" "Some mentions are left to remove by hand:")"; grep -n 'jellyflair' "$F" | sed 's/^/    /'
                else ok "$(T "compose nettoyé" "compose cleaned")"; fi
            fi
        fi
    else
        ok "$(T "Ton compose ne référence pas Jellyflair : rien à y retirer." "Your compose does not reference Jellyflair: nothing to remove.")"
    fi

    if yesno "$(T "Relancer Jellyfin SANS le thème maintenant ?" "Restart Jellyfin WITHOUT the theme now?")" o; then
        run docker compose -f "$F" up -d "$SERVICE" && ok "$(T "Jellyfin relancé sans le thème" "Jellyfin restarted without the theme")"
        # copie de l'interface patchée, dans le cache du conteneur
        [ -z "$DRY" ] && docker exec "$CONTAINER" rm -rf /cache/web-jellyflair 2>/dev/null
    else
        echo "  $(T "À faire plus tard" "To do later") :  docker compose -f $F up -d $SERVICE"
    fi

    title "2/4  $(T "CSS de Jellyfin" "Jellyfin CSS")"
    echo "  $(T "Les anciennes versions de Jellyflair collaient leur CSS dans Tableau de bord → Général." "Older Jellyflair versions pasted their CSS in Dashboard → General.")"
    TOKEN=""
    if yesno "$(T "Vérifier et nettoyer ce CSS personnalisé ?" "Check and clean this custom CSS?")" o; then
        jf_login
        if [ -n "$DRY" ]; then echo "  [dry-run] $(T "viderait le CSS personnalisé s'il contient « Jellyflair »" "would empty the custom CSS if it contains \"Jellyflair\"")"; else
            CSS=$(curl -s -m 10 "$JF_URL/Branding/Css" 2>/dev/null)
            if printf '%s' "$CSS" | grep -qi 'jellyflair'; then
                BK="$D/branding-css-avant-desinstallation-$TS.css"
                printf '%s' "$CSS" > "$BK"; ok "$(T "CSS actuel sauvegardé" "Current CSS saved") : $BK"
                c=$(curl -s -m 15 -o /dev/null -w '%{http_code}' -X POST -H "Authorization: MediaBrowser Token=\"$TOKEN\"" -H 'Content-Type: application/json' \
                    -d '{"LoginDisclaimer":"","CustomCss":"","SplashscreenEnabled":false}' "$JF_URL/System/Configuration/branding")
                case "$c" in 2??) ok "$(T "CSS personnalisé vidé" "custom CSS emptied")" ;; *) warn "$(T "échec (HTTP $c) : vide-le à la main dans Tableau de bord → Général" "failed (HTTP $c): empty it by hand in Dashboard → General")" ;; esac
            else ok "$(T "Aucun CSS Jellyflair dans Jellyfin." "No Jellyflair CSS in Jellyfin.")"; fi
        fi
    fi

    title "3/4  $(T "Fichiers générés" "Generated files")"
    for f in "$D/jellyflair.compose.yml"; do
        [ -f "$f" ] && { yesno "$(T "Supprimer" "Delete") $(basename "$f") ?" o && run rm -f "$f" && ok "$(T "supprimé" "deleted")"; }
    done
    [ -f "$D/theme.conf" ] && { yesno "$(T "Supprimer theme.conf (tes réglages) ?" "Delete theme.conf (your settings)?")" n && run rm -f "$D/theme.conf" && ok "$(T "supprimé" "deleted")"; }
    if [ -n "$(ls -A "$D/custom" 2>/dev/null | grep -v '^README.md$')" ]; then
        yesno "$(T "Supprimer tes fichiers perso de custom/ (logo, icônes, aperçu…) ?" "Delete your own files in custom/ (logo, icons, preview…)?")" n &&
            { [ -n "$DRY" ] && echo "  [dry-run] $(T "viderait custom/ (sauf README.md)" "would empty custom/ (except README.md)")" || { find "$D/custom" -mindepth 1 ! -name README.md -exec rm -rf {} + ; ok "$(T "custom/ vidé" "custom/ emptied")"; }; }
    fi

    title "4/4  $(T "Dossier du dépôt" "Repository folder")"
    echo "  $(T "Le dossier $D lui-même n'est pas supprimé." "The folder $D itself is not deleted.")"
    echo "  $(T "Si tu n'en as plus besoin" "If you no longer need it") :  rm -rf $D"

    printf '\n%s%s%s %s %s\n' "$B" "$(T "Terminé." "Done.")" "$N" "$(T "Jellyfin est revenu à son interface d'origine." "Jellyfin is back to its original interface.")" "$(T "Recharge la page avec Ctrl+F5." "Reload the page with Ctrl+F5.")"
}

# =============================================================================
#  MENU
# =============================================================================
printf '%s\n  Jellyflair%s\n' "$B" "$N"
[ -n "$DRY" ] && warn "$(T "mode --dry-run : rien ne sera modifié" "--dry-run mode: nothing will be changed")"
echo "  $(T "Que veux-tu faire ?" "What do you want to do?")"
echo "    1) $(T "Installer" "Install")"
echo "    2) $(T "Désinstaller" "Uninstall")"
echo "    3) $(T "Quitter" "Quit")"
while :; do
    ask "$(T "Ton choix" "Your choice")" "1"
    case "$ANS" in
        1|i|I|installer|install)   do_install;   break ;;
        2|d|D|u|U|desinstaller|désinstaller|uninstall) do_uninstall; break ;;
        3|q|Q|quitter|quit)     echo "  $(T "À bientôt." "See you soon.")"; break ;;
        *) echo "  $(T "Réponds 1, 2 ou 3." "Answer 1, 2 or 3.")" ;;
    esac
done
