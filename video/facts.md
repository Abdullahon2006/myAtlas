# MyAtlas Launch Video — Grounded Facts

Every string, number, and visual asset appearing in the launch video is sourced directly from the repository. Zero invented metrics, user counts, or unsupported claims.

## Identity & Positioning
- App name: `myatlas` (`project.yml:1`, `myatlas/Info.plist:10`, `README.md:1`)
- Tagline / positioning: "private, offline-first personal atlas" (`README.md:3`)
- Platforms & language: `iOS 17+` (`project.yml:5`, `Package.swift:7`), `SwiftUI` (`myatlas/ContentView.swift:5`)
- License: `AGPL-3.0` (`LICENSE:1-2`, GNU Affero General Public License v3.0)
- Repository URL: `github.com/Abdullahon2006/myAtlas` (`git remote -v` -> `https://github.com/Abdullahon2006/myAtlas.git`, default branch `main`)
- AI agent setup guide & prompt: `Read https://raw.githubusercontent.com/Abdullahon2006/myAtlas/main/llms.txt and set up myatlas.` (`llms.txt`, `README.md:29-31`)
- Build project command: `xcodegen generate` (`README.md:56`, `project.yml`)
- Core test command: `swift test` (`Package.swift:32-35`, verified 15 passing tests in `Sources/MyAtlasCoreTests/AtlasStoreTests.swift`)

## Verified Features & Screen Copy
- Offline map engine & tiles: MapLibre Native (`Package.swift:15-18`) + OpenFreeMap vector tiles (`myatlas/Infrastructure/Maps/MapProvider.swift:100,204`)
- Bundled offline styles: 5 bundled vector styles (`liberty`, `bright`, `positron`, `fiord`, `dark`) + Auto Light/Dark + online Satellite (`myatlas/Infrastructure/Maps/MapProvider.swift:18-92`, `xtool.yml:5-10`)
- Catalog regions: 39 offline map regions (`Sources/MyAtlasCore/Models.swift:752-1071`, 39 `AtlasRegion` definitions)
- Place attachments & journaling: text notes, journal entries, photos, voice notes (`myatlas/Features/Places/PlaceDetailView.swift:66-70`, `Sources/MyAtlasCore/Models.swift:369-372`)
- Seeded / screenshot coordinate shown on screen: `40.9794° N, 29.0251° E` (`docs/screenshots/04-place-light.png`, `Sources/MyAtlasCore/Models.swift:1098`)
- Travel history subtitle: "A quiet record of where life took you" (`myatlas/Features/History/HistoryView.swift:61`)
- Privacy guarantee: "No accounts, no cloud sync, no analytics" (`myatlas/Features/Offline/OfflineVaultView.swift:324`)
- Local backups & exports: Full backup with media, Markdown, JSON, GPX (`myatlas/Features/Offline/OfflineVaultView.swift:287-315`, `Sources/MyAtlasCore/AtlasExporter.swift`)
- Walk tracking: Opt-in GPS walk recording (`myatlas/Infrastructure/Location/LocationService.swift:92`, `myatlas/Info.plist:19-25`)
- Light & Dark adaptive palette ("Cartographer's Field Journal"):
  - Light canvas `#F5F2E8`, ink `#141F1C`, clay `#AB3D21`, moss `#295733`, amber `#945905` (`myatlas/Design/Colors.swift:13-70`)
  - Dark canvas `#121714`, ink `#F0EDE3`, clay `#F08A6B`, moss `#73C785`, amber `#F5BF42` (`myatlas/Design/Colors.swift:13-70`)

## Visual Assets (All Real iOS Captures)
All 9 screenshots are authentic `804 × 1748` iOS Simulator screenshots from `docs/screenshots/`:
- `docs/screenshots/01-atlas-light.png` — Atlas tab (light)
- `docs/screenshots/02-explore-light.png` — Explore sheet with offline regions & recent places (light)
- `docs/screenshots/03-preview-light.png` — Selected Moda Pier pin preview card (light)
- `docs/screenshots/04-place-light.png` — Place detail with map preview, coordinates, field note, photos & voice sections (light)
- `docs/screenshots/05-history-light.png` — History timeline with totals & filters (light)
- `docs/screenshots/06-offline-light.png` — Offline vault with downloaded & available regions (light)
- `docs/screenshots/07-atlas-dark.png` — Atlas tab (dark chrome)
- `docs/screenshots/08-place-dark.png` — Place detail (dark chrome)
- `docs/screenshots/09-history-dark.png` — History tab (dark)
