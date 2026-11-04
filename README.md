# Jellyflair

**A Netflix-style theme for [Jellyfin](https://jellyfin.org).**
Full-screen featured banner, icon rail on the left (one icon per library, created automatically), big landscape tiles with zoom-on-hover, a banner that follows what you hover, smooth animations, a "My List" page and a Netflix-like login screen.

- **One small config file** (`theme.conf`): name, colors, language, features.
- **Never modifies the Jellyfin image.** It patches a *copy* of the web UI at each start, so it survives Jellyfin updates.
- **Easy to remove**: stop using one extra compose file and recreate the container.

![Home](docs/screenshots/home.png)

<details>
<summary>More screenshots</summary>

![Details page](docs/screenshots/details.png)

![Left rail (expanded)](docs/screenshots/rail.png)

</details>

## Contents

[Features](#features) · [Requirements](#requirements) · [Install](#install) · [Customize](#customize) · [Optional extras](#optional-extras) · [Updating](#updating) · [Uninstall](#uninstall) · [Troubleshooting](#troubleshooting) · [FAQ](#faq) · [How it works](#how-it-works) · [Repository layout](#repository-layout)

## Features

- Featured banner with logo, match %, rating, HD/4K/5.1 badges, tagline, synopsis and auto-rotation with progress bars
- Hover (or keyboard-focus) a tile and the banner switches to that title
- Left icon rail: Search, Home, **one icon per library** (movies, shows, music, books… added and removed automatically), My List
- "My List" = Jellyfin favorites (♥), with a friendly empty state
- Netflix-like details page, login screen with poster wall, player colors
- Animations (zoom, staggered tiles), can be turned off
- English and French (auto-detected). Other languages: add a few lines in `src/theme.js` (`LANGS`)
- Works in browsers, Android/iOS apps and Jellyfin Media Player. LG/Samsung TV apps are set up by the installer (see [Optional extras](#optional-extras))

## Requirements

| Need | Details |
|---|---|
| **Jellyfin in Docker, official image** | `jellyfin/jellyfin`. Tested on 12.2 (UI built on MUI); 10.9+ should mostly work. Other images (LinuxServer…) are **not supported**: their paths differ. |
| **Dark theme in Jellyfin** | Settings → Display → Theme → **Dark**. The theme is designed for dark mode only; a light theme gives unreadable text. |
| **Docker Compose v2**, `sh` | To start Jellyfin with the theme. |
| `python3` | Only for the TV-app step and the setup assistant. |
| `/cache` writable and persistent | The patched copy of the web UI is written there. The standard Jellyfin compose already mounts it. |

## Install

### Option A: guided assistant (easiest)

```sh
git clone https://github.com/sinan2245/jellyflair.git
cd jellyflair
sh setup.sh
```

The assistant asks one question (the theme name) and detects the rest: your Jellyfin, your compose file, your libraries. It then writes `theme.conf`, generates the compose override, restarts Jellyfin, creates the Movies/TV libraries if none exist (avoids "There is nothing here") and installs the theme for the TV apps.

- `sh setup.sh --dry-run`: writes and runs nothing, only shows what would be done.
- `sh setup.sh --advanced`: asks every question (colors, features, paths…).
- The menu also offers **uninstall**.
- No password is stored: it is only used to get a temporary token, kept in memory.

### Option B: manual (2 minutes)

```sh
git clone https://github.com/sinan2245/jellyflair.git
cd jellyflair
sh install.sh                 # creates theme.conf and jellyflair.compose.yml
nano theme.conf               # name, accent color, language… (optional)

# start Jellyfin with the theme, next to your existing compose file:
docker compose -f /path/to/your/docker-compose.yml -f jellyflair.compose.yml up -d jellyfin
# or let the installer do it:  sh install.sh --up /path/to/your/compose/folder

sh tools/check.sh             # every line should say OK
```

Then reload the page with **Ctrl+F5**.

`install.sh` options:

| Option | Meaning |
|---|---|
| `--service <name>` | Your Jellyfin service isn't called `jellyfin` |
| `--up <compose folder>` | Also runs `docker compose up -d` with the theme, then installs the theme for the TV apps |

### Option C: edit your compose by hand

Add this to the Jellyfin service (see `docker-compose.example.yml`):

```yaml
entrypoint: ["/bin/sh", "/jellyflair/src/start.sh"]
volumes:
  - /absolute/path/to/jellyflair:/jellyflair:ro
```

and make sure `/cache` is a persistent, writable volume.

> **Always use the same compose files** (`-f … -f jellyflair.compose.yml`) when you recreate the container, otherwise Jellyfin starts without the theme.

## Customize

Edit `theme.conf`, then `docker restart jellyfin`. Changes apply on every start, no rebuild needed. Only the lines present in `theme.conf` override the defaults.

| Setting | Default | Meaning |
|---|---|---|
| `THEME_NAME` | `MyFlix` | Name shown in the logo, tab title and installed app |
| `ACCENT` | `#e50914` | Main color (buttons, bars, logo), 6 hex digits |
| `BACKGROUND` | `#000000` | Background (`#141414` = Netflix web grey) |
| `LANGUAGE` | `auto` | `auto` (browser language), `fr`, `en` |
| `DESCRIPTION` | empty | Link preview text (empty = the name) |
| `HERO` | `1` | Featured banner on the home page (1 = on, 0 = off) |
| `HERO_COUNT` | `6` | Number of titles cycling in the banner |
| `HERO_DELAY` | `10` | Seconds between two titles |
| `SIDE_RAIL` | `1` | Left icon rail (desktop) |
| `HOVER_PREVIEW` | `1` | Hover a tile and the banner follows |
| `ANIMATIONS` | `1` | Zoom, fade-ins, staggered tiles |
| `CARD_BADGE` | `1` | Initial badge on tiles |
| `CARDS_PER_ROW` | `5.25` | Landscape tiles per screen (5.25 = the 6th peeks out) |
| `PUBLIC_URL` | empty | Public address, for link previews (Discord, WhatsApp…). Also needs `custom/og.png` |

Syntax: `NAME="value"`, no spaces around the `=`. See [theme.conf.example](theme.conf.example).

**Your own files** go in `custom/` (git-ignored): `logo.svg|png|webp`, `icones/`, `og.png`, `login-wall.json`. See [custom/README.md](custom/README.md). Without a logo, `THEME_NAME` is drawn as a text wordmark.

**Deeper changes**: edit `src/theme.css` (all styles, commented by section) and `src/theme.js`, then `docker restart jellyfin`.

## Optional extras

### Login poster wall

Shows a wall of your posters behind the login page.

1. Jellyfin → Dashboard → Advanced → API Keys → **+** (temporary key).
2. `JF_KEY=<key> sh tools/login-wall.sh` (set `JELLYFIN_URL` if Jellyfin isn't on `http://localhost:8096`).
3. `docker restart jellyfin`, then delete the key.

The file only contains image IDs from **your** library (no API key), but the posters are visible to anyone who can reach the login page. To disable: delete `custom/login-wall.json`.

### LG (webOS) / Samsung (Tizen) TV apps

The TV apps read Jellyfin's "Custom CSS" instead of the patched web UI, so the theme must be stored there too. `setup.sh` and `install.sh --up` do it automatically via `tools/tv-apps.sh`; it backs up `branding.xml` first and restarts Jellyfin.

> **Re-run `sh tools/tv-apps.sh` after every theme or config change**, or the TV apps keep stale styles.

Use `CONTAINER=<name> sh tools/tv-apps.sh` if your container isn't called `jellyfin`. The container must be running with the theme.

### Health check

`sh tools/check.sh` verifies that the theme is active (also: `CONTAINER=<name> JELLYFIN_URL=http://host:8096 sh tools/check.sh`).

## Updating

**Jellyfin** (always with both compose files, otherwise the container restarts without the theme):

```sh
C="-f /path/to/your/docker-compose.yml -f /path/to/jellyflair/jellyflair.compose.yml"
docker compose $C pull jellyfin      # downloads the new image only, nothing changes yet
docker compose $C up -d jellyfin     # recreates the container: start.sh re-patches the NEW web UI
sh tools/check.sh                    # every line should say OK
sh tools/tv-apps.sh                  # only if you use the LG / Samsung TV apps
```

The theme lives outside the image (mounted folder + entrypoint), so it survives updates. If a Jellyfin release changes its UI structure, the theme degrades gracefully (never a broken screen) and `check.sh` warns you.

**The theme**: `git pull`, then `docker restart jellyfin` (and `sh tools/tv-apps.sh` for the TV apps).

## Uninstall

Easiest: `sh setup.sh` and choose **uninstall**. It removes the theme from the container, cleans Jellyfin's custom CSS and deletes the generated files. Your movies, shows, libraries and users are never touched.

By hand: stop using `jellyflair.compose.yml` and recreate the container:

```sh
docker compose -f /path/to/your/docker-compose.yml up -d jellyfin
```

Nothing else was changed. If you used the TV apps: Dashboard → General → clear "Custom CSS code".

## Troubleshooting

| Symptom | Fix |
|---|---|
| Nothing changed | Ctrl+F5, then `sh tools/check.sh`, then `docker logs jellyfin \| grep Jellyflair` |
| "patch impossible" in the logs | `/cache` isn't writable, or the repo isn't mounted at `/jellyflair` |
| Theme gone after recreating the container | You forgot `-f jellyflair.compose.yml`. Always use both compose files |
| Not on the official image (LinuxServer…) | Unsupported: paths differ (`/jellyfin/jellyfin`, `/jellyfin/jellyfin-web`) |
| Unreadable text, white backgrounds | Switch Jellyfin to the **Dark** theme (Settings → Display) |
| Rail missing | It only shows on screens ≥ 800 px wide and on main pages (not login, player, dashboard) |
| "Nothing here / no libraries" right after a restart | Server still starting: wait a minute and reload |
| Old styles on the TV app | Re-run `sh tools/tv-apps.sh` |
| Config change has no effect | `docker restart jellyfin`, then Ctrl+F5 |
| Your Jellyfin service isn't called `jellyfin` | `sh install.sh --service <name>` and `CONTAINER=<name>` for the tools |

## FAQ

**Does it work with Jellyfin installed without Docker?** No, only the official Docker image is supported.

**Does it break when Jellyfin updates?** No. It re-patches the new web UI at each start. If a release changes the UI structure, parts of the theme may stop applying but nothing breaks, and `check.sh` warns you.

**Does it change my media, users or settings?** No. The only thing written outside the theme folder is, if you use the TV apps, Jellyfin's custom CSS (backed up first).

**Can I use my own logo and name?** Yes: set `THEME_NAME` and drop a logo in `custom/`.

**Can I add a language?** Yes: add a few lines to `LANGS` in `src/theme.js`.

## How it works

`src/start.sh` is the container entrypoint. At each start it copies Jellyfin's web UI to `/cache/web-jellyflair`, injects `src/theme.css` and `src/theme.js` with your `theme.conf` settings, points Jellyfin at the patched copy, then launches Jellyfin normally. The original image is never modified, which is why removing the compose override is enough to go back.

## Repository layout

| Path | Role |
|---|---|
| `setup.sh` | Interactive install / uninstall assistant |
| `install.sh` | Non-interactive install preparation (generates the compose override) |
| `theme.conf.example` | All settings with comments (copied to `theme.conf`) |
| `docker-compose.example.yml` | Example of a hand-edited compose |
| `src/start.sh`, `theme.css`, `theme.js` | Entrypoint, styles, behavior |
| `tools/check.sh`, `tv-apps.sh`, `login-wall.sh` | Health check, TV-app install, login poster wall |
| `custom/` | Your logo, icons and personal files (git-ignored) |
| `docs/screenshots/` | Screenshots used in this README |

## Contributing

Issues and pull requests are welcome. If something doesn't look right on your Jellyfin version, please open an issue with your Jellyfin version and the output of `sh tools/check.sh`.

## Disclaimer

Not affiliated with Netflix or Jellyfin. "Netflix" is a trademark of Netflix, Inc.; this project only reproduces a general look and ships no Netflix assets.

## License

MIT, see [LICENSE](LICENSE).
