# Docky

**A standalone dock for macOS – with widgets, a full-screen launcher and a notch.**

Docky replaces or complements the Apple Dock with a freely configurable bar: apps, folders,
files, system items and live widgets sit side by side, either on a screen edge or floating. It
also brings a full-screen launcher, an interactive notch, a clipboard history and music controls.
Docky runs as a menu bar app, locally and without accounts, licenses or telemetry.

![Platform](https://img.shields.io/badge/macOS-15%2B-black) ![Swift](https://img.shields.io/badge/Swift-6-orange) ![Distribution](https://img.shields.io/badge/distribution-local-lightgrey)

https://github.com/user-attachments/assets/c87c3114-ddf5-4ce5-9d82-6f698ec6f47c

---

## Contents
- [Features](#features)
- [Installation](#installation)
- [Getting started](#getting-started)
- [Settings overview](#settings-overview)
- [Updating](#updating)
- [Privacy and network access](#privacy-and-network-access)
- [Permissions](#permissions)
- [Data and safety](#data-and-safety)
- [Limitations](#limitations)
- [Development](#development)

## Features

| Area | What Docky offers |
|---|---|
| **Dock** | Apps, Finder folders with preview, app folders, files, separators and system items (Finder, Downloads, Applications, clipboard, Trash). On an edge (bottom, left, right, top) or floating, remembered per monitor. Several bars, each with its own screen and orientation. |
| **Apple Dock** | Run alongside it, hide it automatically or suppress it; adopt pinned apps. Every change is backed up and fully reverted when switched off, on quit and after a crash. |
| **Widgets** | Clock, weather, system (CPU, RAM, temperature), music, calendar, Pomodoro, GIF (your own file or a search on Giphy), wallpaper, tool bar, public transport departures (Berlin/Brandenburg), Dispatch (GitHub issues and PRs, coming soon), battery, prices (stocks and crypto watchlist in EUR or USD, optionally the value of your own Kraken portfolio). Two widths, two designs. |
| **Launcher** | Full-screen grid with folders and categories, search across apps, files, clipboard and emoji, built-in calculator, custom backgrounds up to video and live weather. |
| **Notch** | At the camera cutout or as a pill: widgets, shelf with AirDrop, clipboard, timer, music and notices (battery, Bluetooth, events). |
| **Clipboard** | Searchable history with an exclusion list for apps and a screenshot folder; off by default. |
| **Music** | Control Spotify and Apple Music, full-screen player with a glow edge that follows the beat. |
| **Appearance** | Light, dark or system-wide; backgrounds, color palettes (also generated from a photo), presets and desktop picture. |

### Widget designs
Under **Settings → Appearance**, one design applies to all widgets and dock tiles:

- **Classic** (default): colored rings, gradients, rounded type.
- **Instrument**: calm, matte surfaces, one dominant value per widget in narrow tabular figures
  and themed displays (segment bars, cells, departure board). A single signal color (amber)
  appears only when it means something – for example under high load or with stale data.

Both respect “Increase contrast” and “Reduce motion”. Widgets are square or wide so that they
also line up flush in a vertical dock.

## Installation

Requirements: macOS 15 or later, Swift 6 (Xcode or just the Command Line Tools).

```sh
git clone https://github.com/FabianBittner/Docky.git && cd Docky
scripts/build-app.sh            # creates build/Docky.app (release, ad-hoc signed)
open build/Docky.app
```

`scripts/build-app.sh ~/Applications/Docky.app` puts the app somewhere else. To start Docky at
login, turn it on under **Settings → General**.

## Getting started

- **Showing the dock:** move the pointer to the screen edge where the dock sits (the bottom at
  first), or press <kbd>⌃⌥⌘D</kbd>. Opening the running app again shows the settings.
- **Items:** drag apps from the Finder into the dock or add them from the context menu; reorder
  by dragging. Dropping an app onto another creates an app folder; dropping a file onto an app
  opens it with that app.
- **Widgets:** context menu → “Widgets…” opens the gallery; “Edit widget…” changes style and
  options. You can have several of every kind.
- **Context menu:** also contains system items, the dock settings, “Hide dock” and “Quit Docky”.
- **Shortcuts:** launcher <kbd>⌘4</kbd>, clipboard <kbd>⌃⌥⌘V</kbd>; all of them can be changed.

## Settings overview

| Tab | Contents |
|---|---|
| General | Dock on/off, start at login, keyboard shortcuts |
| Dock | Mode (on a screen edge with a choice of edge and “Always show”, floating with horizontal/vertical orientation, or aligned with the Apple Dock), size, maximum length, running apps, names under icons |
| Appearance | Appearance, widget design, backgrounds, palettes, presets, desktop picture |
| Apple Dock | Behavior of the Apple Dock, adopt apps |
| Music | Connect players, full-screen player, glow edge |
| Clipboard | History, shortcut, limit, excluded apps, screenshot folder |
| Launcher | Shortcut, screen corner, appearance, folder grid, additional app folders |
| Notch | Behavior per screen, idle display, notices, home page |
| GitHub | Token for the Dispatch widget (keychain only) |
| Info | Version, state of the data file, updating |

## Updating

When building, Docky remembers its source folder and commit. At launch, hourly and after sleep it
checks `origin/main`. If there is something new, **Settings → Info** shows “Update and restart”.
Installation happens only on click: Docky fast-forwards `main` in the source folder, builds to
`build/update/Docky.app`, checks the result and replaces the running app. If a step fails, the
current app stays in place.

Requirements: the source folder is a clean Git checkout on `main`, `git fetch` succeeds without
prompting, and the app's folder is writable. Docky never discards, stashes or overwrites anything
and never switches branches.

## Privacy and network access

Docky sends only what an enabled feature needs:

| Service | Purpose | What is sent |
|---|---|---|
| [Open-Meteo](https://open-meteo.com) | Weather | Search term, coordinates of the chosen place |
| [v6.bvg.transport.rest](https://v6.bvg.transport.rest), alternatively [v6.vbb.transport.rest](https://v6.vbb.transport.rest) | Departures | Search term, chosen stop (unofficial services) |
| `api.github.com` | Dispatch widget | Read-only queries for the chosen repos, using a fine-grained token from the keychain |
| `api.giphy.com` and Giphy image servers | GIF search | Search term and your API key (from the keychain); the chosen GIF is downloaded and stored locally |
| `api.kraken.com` | Prices widget | Public price queries (no key). Optional portfolio: only `POST /0/private/Balance` with a read-only key (“Query Funds”) from the keychain; nothing else is ever called |
| `query1.finance.yahoo.com`, `query2.finance.yahoo.com` | Prices widget (stocks, exchange rates) | The symbols of your watchlist (unofficial interface) |
| Spotify | Cover art | Image address of the current track |
| `origin` of the source folder | Updating | `git fetch`, hourly |

No telemetry, no accounts, no analytics.

## Permissions

Docky asks only when a feature needs a permission. If it is missing, the feature stays visible
and shows a note. Because the bundle is ad-hoc signed, macOS may ask for approvals again after a
rebuild.

| Permission | Purpose |
|---|---|
| Files and folders | Folder contents, Downloads, screenshots |
| Full disk access | Viewing and restoring items in the Trash |
| Accessibility | Safari windows, locking the screen, the Activity Monitor view |
| System audio recording | Glow edge that follows the beat (level only, off by default) |
| Bluetooth | Device notices and battery widget (off by default) |
| Calendar | Calendar widget, event notices |
| Automation | Spotify, Apple Music, dark mode |
| Paste from other apps | Clipboard history |

## Data and safety

Everything lives in `~/Library/Application Support/Docky/`:

- `docky.json` – bars, items and settings. A damaged file is kept as
  `docky.corrupt-<time>.json` and never deleted; a backup is made before a schema migration. If
  the file comes from a newer version, Docky writes nothing.
- `apple-dock-backup.json`, `wallpaper-backup.json` – backups of system settings, kept until
  they are provably restored.
- `launcher.json`, `shelf.json`, `pomodoro.json`, `countdown.json` – further state.
- `weather.json`, `transit.json`, `dispatch.json`, `ticker.json` – caches (Dispatch contains issue
  titles, `ticker.json` only public prices; never a token or key, never portfolio balances).
- `Icons/`, `Backgrounds/`, `GIFs/`, `LauncherBackgrounds/`, `Wallpapers/`, `Clipboard/` – files
  you chose yourself and the clipboard history.

Files are never permanently deleted without confirmation.

## Limitations

- **Private APIs:** only one, with a reason: the chip temperature comes via
  `IOHIDEventSystemClient`, because macOS otherwise only exposes it with administrator rights. If
  it stops working after an update, the widget shows the thermal state instead.
- **Therefore not possible:** pinch gesture, screen brightness, Focus status and messages in the
  notch.
- **Accessory batteries:** Apple mouse, keyboard and trackpad via the (undocumented) IORegistry;
  other Bluetooth devices, especially headphones, without a value. iPhone, iPad and Watch are
  missing.
- **Desktop picture** only for the visible Space; not all capture tools respect “Hide when
  recording”.

## Development

```sh
swift build                                   # debug build
swift test                                    # tests (Swift Testing)
swift test --filter TransitTests              # one suite
scripts/build-app.sh                          # build the app bundle
build/Docky.app/Contents/MacOS/Docky --render-widgets <folder>   # all widgets as PNG
```

**Structure:** the Swift package separates the logic in the library target `DockyCore` (no UI,
with unit tests) from the app in the executable target `Docky` (SwiftUI, AppKit for windows such
as `NSPanel`). All persistent state is one `DockyDocument`, which is decoded tolerantly and
migrated by version. Changes to the Apple Dock go exclusively through `AppleDockManager`
(back up → write → provably restore).

**Workflow:** tasks are GitHub issues, worked through in the order of their numbers, one pull
request per issue. Architecture, conventions and rules for extensions are in
[`CLAUDE.md`](CLAUDE.md) (in German). The interface is bilingual (German, English).

Docky has its own name, its own design and its own graphics; it does not reuse assets or texts
from other apps.

**Support:** Docky is a hobby project. If you like it, you can buy me a coffee on [Ko-fi](https://ko-fi.com/fabianbittner).
