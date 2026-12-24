# PhotoPro iOS

> **CLAUDE.md** is a symlink to this file.

## Tech Stack
- Swift 6 / SwiftUI (iPhone only, iOS 26+) / Xcode 26+
- Timac/SunCalc — local fork at `SunCalc/` (precision fix: `π = Double.pi`; Sun = Meeus ch. 25 with aberration and nutation, and `getTimes` solves every time on that position, so the Sun is at the event's altitude at the listed instant; Moon = Meeus ch. 47 at TT with nutation and topocentric parallax, shared with `MoonEphemeris` via `getMoonEclipticPosition`; refraction = the JS suncalc 1.9 `astroRefraction` formula scaled to 34′ on the apparent horizon and not clamped at 0; moonrise/moonset = upper limb on the horizon, USNO convention; `upperLimbAltitude` on both positions is 0 at the listed rise and set; `MoonPosition.parallacticAngle`)
- `@Observable` + UserDefaults persistence
- Network, with no account or key: URLSession async/await for the Open-Meteo forecast and the terrain tiles on Amazon S3; MapKit for maps, place search and reverse geocoding. A new host, or more data sent to one, also goes into `PRIVACY.md`, `PrivacyInfo.xcprivacy` and the Privacy section of Settings
- CoreLocation for GPS

## Architecture
- Models: `PhotoPro/PhotoPro/Models/` — Swift structs
- Stores: `PhotoPro/PhotoPro/Stores/` — `@Observable` classes, injected via `.environment()`
- Lib: `PhotoPro/PhotoPro/Lib/`
  - `Astronomy/`, `Terrain/` and `Weather/` — calculations (must match `ALGORITHM.md`), plus the tile download and cache (`TerrainTiles.swift`) and the Open-Meteo client (`WeatherService.swift`)
  - `Location/` — MapKit place search; `Formatting/` — dates, times and units
  - `Alerts/` — `AlertPlanner` decides what to send (pure, matches `ALGORITHM.md`), `AlertCenter` talks to iOS, `GoldenHourCountdown` plans the Live Activity, `AlertSync` plans again on changes; `Widgets/` — what the app hands to its widgets and what a widget shows
- Components: `PhotoPro/PhotoPro/Components/` — views shared by the screens. Drawings of a day or a night (`SkyCurve`, `LightBar`) take a `DaySky`; labels under them go in a `TimeAxis`
- Views: `PhotoPro/PhotoPro/Views/` — feature screens (Home, Weather, Sun, Moon, Night, Map, Settings)
- Theme: `PhotoPro/PhotoPro/Theme/` — colors, fonts, spacing, surface modifiers
- Widgets: `PhotoPro/PhotoProWidgets/` — the widget extension, with the widgets and the golden hour Live Activity. It shares single files of the app through their target membership, so a type it uses must not depend on the stores, MapKit or the terrain
- Data: `PhotoPro/PhotoPro/Data/` — bundled JSON (eclipses, meteors, comets). Supermoons are computed (Meeus ephemeris), not bundled

## ⚠️ Time Zones & SunCalc Date Normalization (CRITICAL)

All local days and displayed times use the **location's** time zone (`LocationStore.timeZone`: the zone from a place or reverse geocoding,
then the Open-Meteo forecast, falling back to the device's). Never use `Calendar.current`,
`TimeZone.current` or an unpinned `DateFormatter` — use `AstroDateHelper.calendar(for:)` and
`Formatting.*(…, timeZone:)` (en_US_POSIX, Gregorian, explicit time zone).

| SunCalc method | Date to pass | Helper |
|---|---|---|
| `getTimes()` | 12:00 local (location tz) | `AstroDateHelper.localNoon(for:in:)` |
| `getMoonTimes()` | Local day start and next day boundary | `AstroDateHelper.localMidnight(for:in:)` |
| `getSunPosition()` | Exact timestamp | — |
| `getMoonPosition()` | Exact timestamp | — |
| `getMoonIllumination()` | Exact timestamp | — |

Polar day/night events are `nil` — never substitute another time. Moon distance and full/new moon
instants come from `MoonEphemeris`, which reads the Meeus ch. 47 longitude and distance from the
SunCalc fork (`SunCalc.getMoonEclipticPosition`), not from `getMoonPosition()`.

## App Group

`group.com.cesarcouto.PhotoPro` holds a copy of the current place, its forecast and the active scoring rules for the widgets (`WidgetData`). Saved places and the scoring preset library stay in the app's own `UserDefaults`.

## Key Patterns
- `enum` for namespace-like groupings (e.g., `SunCalculator`, `Formatting`)
- Models are `struct`, stores are `@MainActor @Observable final class` (Swift 6 language mode)
- Prefer computed properties over stored state for derived data
- `.surfaceCard(accent:)` modifier for glassmorphism cards
- A page opened by a `NavigationLink` or a `navigationDestination` gets the stores from the screen that opens it: `.environment(stores)` with `private var stores = AppStores()`. While the tab is still changing, SwiftUI can evaluate the new page before it has the environment of its stack, and a missing store ends the app
- `Theme.` constants for all colors, spacing, and fonts
- JSON data loaded from `Bundle.main` with caching
- Dark theme forced via `UIUserInterfaceStyle` in the build settings (launch screen and system views) and `.preferredColorScheme(.dark)`
- 5-tab `TabView` + NavigationStack per tab
- SF Symbols for all icons


## Build and verification

Open `PhotoPro/PhotoPro.xcodeproj` with the shared PhotoPro scheme. Its synchronized groups include new Swift files inside the application, PhotoProTests and PhotoProUITests folders. Run `./ios/scripts/test.sh` from the repository root for the SunCalc and unit tests and Product > Test in Xcode for the UI tests too.

UI tests start the app with `launchApp()`, which passes `-uiTesting`. That mode (`UITestLaunch.swift`, DEBUG builds only) starts empty in New York with GPS off and a canned forecast and skyline, so the simulator's location and stored data do not matter. `LiveForecastTests` alone uses the network and is skipped without it.

Use `PlanningStore` to share Today or a selected calendar day across tabs. Open exact event previews with `ShotMap`. Alerts and golden hour countdowns never reach iOS in UI tests, and `-openAlert` starts the app as a tap on one does. Keep scans keyed by the location, time zone and local day. A live clock update should not trigger another annual scan or terrain download. Keep a `DaySky`, a `NightSky` or a map track in a `Memo`, so the clock and the time slider redraw without calculating it again.
