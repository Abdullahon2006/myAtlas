# myatlas

Private, offline-first personal atlas for iOS — download vector map regions before a trip, pin places with field notes, photos, and voice memos, and record GPS walks without accounts or cloud sync.

**iOS 17+** · **Swift 5.9 / SwiftUI** · **MapLibre + OpenFreeMap** · **License:** [GNU AGPL-3.0](LICENSE)

> **Status:** Early pre-release (`0.1.0`), actively developed and built from source. Not yet on the App Store.

![myatlas walkthrough showing the offline Istanbul map, Explore panel, Moda Pier place details with coordinates and field notes, Offline Vault regions, and Travel History in Light and Dark Mode](docs/media/myatlas-launch.gif)

*Preview GIF (`960×540`, 12 fps) · [Download full 1080p launch video (MP4)](docs/media/myatlas-launch.mp4)*

## Why myatlas

Most map apps assume an account, a live connection, and a cloud timeline; most travel journals treat the map as a secondary widget. **myatlas** combines an offline vector map with an on-device place journal you own in portable files:

- **Offline vector maps across 39 built-in regions:** Uses [MapLibre Native](https://github.com/maplibre/maplibre-gl-native-distribution) with [OpenFreeMap](https://openfreemap.org/) vector tiles and 5 bundled offline styles (`Liberty`, `Bright`, `Positron`, `Fiord`, `Dark`), plus `Auto` Light/Dark switching and optional online Apple Satellite imagery.
- **Rich place memories on device:** Save coordinates by tapping the map or using GPS, then attach categories, 1–5 star ratings, field notes, multi-entry journals, downsampled JPEG photos, and `.m4a` voice memos.
- **Opt-in GPS walk tracking:** Record walks with live distance, active duration, pace, and elevation gain. Active walks continue in the background with the system iOS location indicator and recover automatically from `active_walk_draft.json` if the app closes mid-walk.
- **Open exports and full local backups:** Export everything as a complete `.myatlas.json` archive (including embedded photos and voice audio), lightweight JSON, Markdown field journal, or GPX 1.1 tracks and waypoints — and restore by merging or replacing.
- **What myatlas deliberately does not do:** No user accounts, no cloud sync, no analytics, no social feed or friend discovery, and no passive background location history when you are not recording a walk. If you need multi-device cloud sync or turn-by-turn driving navigation, Apple Maps, Google Maps, or a hosted journal is a better fit.

## Build and test

### Set up with an AI agent

Paste this into Claude Code, Codex, Cursor, or another coding agent to check prerequisites, clone, generate the Xcode project, run tests, and walk through iPhone signing:

```text
Read https://raw.githubusercontent.com/Abdullahon2006/myAtlas/main/llms.txt and set up myatlas for me.
```

*(See [`llms.txt`](llms.txt) for the exact step-by-step instructions.)*

### Run core domain tests (macOS or Linux)

`MyAtlasCore` (models, search, local store, GPX/Markdown/JSON exporters, and backup round-trips) has no UIKit dependency and runs natively with Swift 5.9+:

```sh
swift test
```

Expected result: 15 tests in `AtlasStoreTests` pass with 0 failures.

### Build and run the iOS app on macOS

**Requirements:** macOS with Xcode 15+, iOS 17 SDK, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
open myatlas.xcodeproj
```

Select the `myatlas` scheme in Xcode and run on an iOS 17+ simulator or device. To run the Xcode unit and UI test suites from the terminal (substitute an installed simulator name from `xcrun simctl list devices available`):

```sh
xcodebuild test \
  -project myatlas.xcodeproj \
  -scheme myatlas \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Experimental Linux-to-iOS cross-compilation metadata is also included in [`xtool.yml`](xtool.yml) and [`myatlas/xtool-info.plist`](myatlas/xtool-info.plist) for [xtool](https://xtool.sh/) builds (`xtool dev build`).

## Screenshots

### Light mode

| Atlas | Explore | Selected place |
| :---: | :---: | :---: |
| ![Atlas tab showing an offline map of Istanbul with category filter chips, pins, Walk, and Save place controls](docs/screenshots/01-atlas-light.png) | ![Atlas tab with the Explore drawer listing a downloaded Istanbul region and recent saved places](docs/screenshots/02-explore-light.png) | ![Selected Moda Pier pin preview card with category badge, note excerpt, favorite star, and View details button](docs/screenshots/03-preview-light.png) |

| Place detail | History | Offline vault |
| :---: | :---: | :---: |
| ![Place detail screen for Moda Pier with mini-map preview, Open in map button, coordinates, field note, Photos, and Voice notes sections](docs/screenshots/04-place-light.png) | ![History tab showing place, favorite, and distance totals, Places and Routes segments, media filters, and monthly timeline](docs/screenshots/05-history-light.png) | ![Offline tab showing a downloaded Istanbul region pack with storage size and catalog regions ready to download](docs/screenshots/06-offline-light.png) |

### Dark mode

| Atlas (Dark) | Place detail (Dark) | History (Dark) |
| :---: | :---: | :---: |
| ![Atlas tab in Dark Mode showing dark floating controls and tab bar over the Istanbul map](docs/screenshots/07-atlas-dark.png) | ![Moda Pier place detail screen in Dark Mode with dark card surfaces and warm ivory typography](docs/screenshots/08-place-dark.png) | ![History tab in Dark Mode with dark slate-forest surfaces, stat cards, and monthly timeline](docs/screenshots/09-history-dark.png) |

*Note: These real iOS Simulator captures precede the latest map overhaul (which added bundled dark-mode vector map tiles for `Auto`/`Dark`/`Fiord`, the map-style picker menu, the custom north-reset compass button, and active walk HUD controls). On-device dark-mode maps now render with dark vector tiles by default.*

## Privacy and on-device storage

All atlas data lives locally in your device's `Application Support` directory (`atlas.json`, `active_walk_draft.json`, and `Media/{Photos,Thumbnails,Voice}`) with iOS file protection (`completeFileProtectionUntilFirstUserAuthentication`) and `isExcludedFromBackup = true` so your private memories are kept out of iCloud backups. Downloaded map tiles are stored locally by MapLibre Native (`MLNOfflineStorage`).

Permissions are requested only when you trigger the corresponding action:

- **Location (When In Use / Always):** Pin your current coordinates or record a walk. Background location (`UIBackgroundModes: location`) is active only while you have an active walk running and displays the standard iOS location indicator until you stop.
- **Camera:** Capture a photo directly into a place entry. Picking existing photos uses the system out-of-process `PhotosPicker` and does not request broad Photo Library access.
- **Microphone:** Record `.m4a` voice notes attached to a place.

## Map data and attribution

Offline vector map downloads use [MapLibre Native](https://maplibre.org/) with [OpenFreeMap](https://openfreemap.org/) vector tiles (`tiles.openfreemap.org`) and five bundled OpenMapTiles-compatible style JSONs in [`myatlas/Resources/MapStyles/`](myatlas/Resources/MapStyles/). The app displays map attribution (`Offline vector maps by OpenFreeMap · © OpenMapTiles · © OpenStreetMap contributors.`) inside the Offline vault and map views.

Optional **Satellite** mode uses Apple MapKit aerial imagery and requires an internet connection. If you fork or ship a modified build with high download volume, configure your own tile endpoint rather than relying on public community infrastructure, and keep any private API credentials out of Git.

## Project layout

```text
myatlas/                     SwiftUI app, views, MapLibre/Location/Media infrastructure
  Resources/MapStyles/       5 bundled offline vector map styles (liberty, bright, positron, fiord, dark)
Sources/MyAtlasCore/         Cross-platform domain models, actor store, JSON/Markdown/GPX exporters
Sources/MyAtlasCoreTests/    Swift Package unit tests (runs on macOS and Linux)
myatlasTests/                Xcode iOS app unit tests
myatlasUITests/              Xcode UI smoke tests
docs/screenshots/            Real iOS Light & Dark screenshots
docs/media/                  Launch promo video (1080p MP4) and README GIF
video/                       Remotion source project and grounded facts.md for re-rendering media
project.yml                  XcodeGen project definition (iOS 17+, Swift 5.9)
Package.swift                Swift Package manifest (MyAtlasCore + myatlas)
xtool.yml                    Experimental Linux-to-iOS xtool packaging config
llms.txt                     Machine-readable setup guide for AI coding agents
LICENSE                      GNU Affero General Public License v3.0
```

## License

**myatlas** is free software licensed under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE). If you modify and redistribute or operate a modified version over a network, you must make the corresponding source code available under AGPL-3.0.
