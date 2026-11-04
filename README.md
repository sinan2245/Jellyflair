# Jellyflair

**A Netflix-style theme for [Jellyfin](https://jellyfin.org)**: full-screen featured banner, icon rail on the left (one icon per library, created automatically), big landscape tiles with a zoom-on-hover, banner that follows what you hover, smooth animations, a "My List" page, Netflix-like login screen.

Everything is configurable from one small file (`theme.conf`): name, colors, language, features.
It never modifies the Jellyfin image: it patches a *copy* of the web UI at each start, so it survives Jellyfin updates.

## Screenshots

![Home](docs/screenshots/home.png)

![Details page](docs/screenshots/details.png)

![Left rail (expanded)](docs/screenshots/rail.png)


## Features

- Featured banner with logo, match %, rating, HD/4K/5.1 badges, tagline, synopsis, auto-rotation with progress bars
- Hover (or keyboard-focus) a tile → the banner switches to that title
- Left icon rail: Search, Home, **one icon per library** (movies, shows, music, books… added/removed automatically), My List
- "My List" = Jellyfin favorites (♥), with a friendly empty state
- Netflix-like details page, login screen with poster wall, player colors
- Animations (zoom, staggered tiles) – can be turned off
- English and French (auto-detected); other languages: add a few lines in `src/theme.js` (`LANGS`)
- Works in browsers, Android/iOS apps and Jellyfin Media Player. LG/Samsung TV apps are set up by the installer

## Requirements

- **Jellyfin's dark theme is mandatory**: Settings → Display → Theme → **Dark** (the theme is designed for dark mode only; a light theme will give unreadable text)
- Jellyfin in Docker, **official image** (`jellyfin/jellyfin`), tested on 12.2 (UI built on MUI; 10.9+ should mostly work)
- Docker Compose v2, `sh`, `python3` (needed for the TV-app step)

## Install (2 minutes)

```sh
git clone https://github.com/sinan2245/jellyflair.git
cd jellyflair
sh install.sh                 # creates theme.conf and jellyflair.compose.yml
nano theme.conf               # name, accent color, language… (optional)

# start Jellyfin with the theme, next to your existing compose file:
docker compose -f /path/to/your/docker-compose.yml -f jellyflair.compose.yml up -d jellyfin
# or let the installer do it:  sh install.sh --up /path/to/your/compose/folder

sh tools/check.sh             # everything should say OK
```

Then reload the page (Ctrl+F5). Your service isn't called `jellyfin`? `sh install.sh --service <name>`.

Prefer editing your compose by hand? Add to the Jellyfin service (see `docker-compose.example.yml`):

```yaml
entrypoint: ["/bin/sh", "/jellyflair/src/start.sh"]
volumes:
  - /absolute/path/to/jellyflair:/jellyflair:ro
```
and make sure `/cache` is a persistent, writable volume.

> **Always use the same compose files** (`-f … -f jellyflair.compose.yml`) when you recreate the container, otherwise Jellyfin starts without the theme.

## Customize

Edit `theme.conf`, then `docker restart jellyfin` (changes apply on every start; no rebuild).

| Setting | Default | Meaning |
|---|---|---|
| `THEME_NAME` | `MyFlix` | Name shown in logo, tab title, installed app |
| `ACCENT` | `#e50914` | Main color (buttons, bars, logo) |
| `BACKGROUND` | `#000000` | Background (`#141414` = Netflix web) |
| `LANGUAGE` | `auto` | `auto`, `fr`, `en` |
| `HERO`, `HERO_COUNT`, `HERO_DELAY` | `1`, `6`, `10` | Banner on/off, number of titles, seconds between titles |
| `SIDE_RAIL` | `1` | Left icon rail |
| `HOVER_PREVIEW` | `1` | Hover a tile → banner follows |
| `ANIMATIONS` | `1` | Animations |
| `CARD_BADGE` | `1` | Initial badge on tiles |
| `CARDS_PER_ROW` | `5.25` | Landscape tiles per screen |
| `PUBLIC_URL` | — | Public address, for link previews (+ `custom/og.png`) |

**Your own files** go in `custom/` (git-ignored): `logo.svg|png|webp`, `icones/`, `og.png`, `login-wall.json` — see [custom/README.md](custom/README.md). Without a logo, `THEME_NAME` is drawn as a text wordmark.

**Deeper changes**: `src/theme.css` (all styles, commented by section) and `src/theme.js`. Edit, then `docker restart jellyfin`.

### Optional extras

- **Login poster wall**: `JF_KEY=<temporary API key> sh tools/login-wall.sh` (see the script header)
- **LG / Samsung TV apps**: installed automatically by `setup.sh` and `install.sh --up` (`tools/tv-apps.sh`). It stores a *copy* of the CSS in Jellyfin's config (TV apps read it instead of the patched web UI): **re-run `sh tools/tv-apps.sh` after every theme/config change**, or you'll see stale styles.

## Updating

**Jellyfin** (always with both compose files, otherwise the container restarts without the theme):

```sh
C="-f /path/to/your/docker-compose.yml -f /path/to/jellyflair/jellyflair.compose.yml"
docker compose $C pull jellyfin      # downloads the new image only (nothing changes yet)
docker compose $C up -d jellyfin     # recreates the container: start.sh re-patches the NEW web UI
sh tools/check.sh                    # everything should say OK
sh tools/tv-apps.sh                  # only if you use the LG / Samsung TV apps
```

The theme lives outside the image (mounted folder + entrypoint), so it survives updates.
If a Jellyfin release changes its UI structure, the theme degrades gracefully (never a broken screen) and `check.sh` warns you.

**The theme**: `git pull`, then `docker restart jellyfin` (and `sh tools/tv-apps.sh` for the TV apps).

## Uninstall

Stop using `jellyflair.compose.yml` and recreate the container: `docker compose up -d jellyfin`. Nothing else was changed (TV apps: Dashboard → General → clear "Custom CSS").

## Troubleshooting

| Symptom | Fix |
|---|---|
| Nothing changed | Ctrl+F5; `sh tools/check.sh`; `docker logs jellyfin \| grep Jellyflair` |
| "patch impossible" in logs | `/cache` not writable, or the repo isn't mounted at `/jellyflair` |
| Not on the official image (LinuxServer…) | Unsupported: paths differ (`/jellyfin/jellyfin`, `/jellyfin/jellyfin-web`) |
| Rail missing | Only on screens ≥ 800 px wide and on main pages (not login, player, dashboard) |
| "Nothing here / no libraries" right after a restart | Server still starting; wait a minute and reload |

## Disclaimer

Not affiliated with Netflix or Jellyfin. "Netflix" is a trademark of Netflix, Inc.; this project only reproduces a general look and ships no Netflix assets.

## License

MIT, see [LICENSE](LICENSE).
