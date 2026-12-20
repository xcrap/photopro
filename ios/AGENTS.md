# PhotoPro iOS

> **CLAUDE.md** is a symlink to this file.

## Tech Stack
- Swift 6 / SwiftUI (iPhone only, iOS 26+) / Xcode 26+
- Timac/SunCalc — local fork at `SunCalc/` (precision fix: `π = Double.pi`; Sun = Meeus ch. 25 with aberration and nutation, and `getTimes` solves every time on that position, so the Sun is at the event's altitude at the listed instant; Moon = Meeus ch. 47 at TT with nutation and topocentric parallax, shared with `MoonEphemeris` via `getMoonEclipticPosition`; refraction = the JS suncalc 1.9 `astroRefraction` formula scaled to 34′ on the apparent horizon and not clamped at 0; moonrise/moonset = upper limb on the horizon, USNO convention; `upperLimbAltitude` on both positions is 0 at the listed rise and set; `MoonPosition.parallacticAngle`)
- `@Observable` + UserDefaults persistence
- URLSession async/await (Open-Meteo weather API)
- CoreLocation for GPS

## Architecture
- Models: `PhotoPro/PhotoPro/Models/` — Swift structs
- Stores: `PhotoPro/PhotoPro/Stores/` — `@Observable` classes, injected via `.environment()`
- Lib: `PhotoPro/PhotoPro/Lib/Astronomy/` and `Lib/Weather/` — pure calculations (must match `ALGORITHM.md`)
- Views: `PhotoPro/PhotoPro/Views/` — feature screens (Home, Weather, Sun, Moon, Night, Map, Settings)
- Theme: `PhotoPro/PhotoPro/Theme/` — colors, fonts, spacing, surface modifiers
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

## Key Patterns
- `enum` for namespace-like groupings (e.g., `SunCalculator`, `Formatting`)
- Models are `struct`, stores are `@MainActor @Observable final class` (Swift 6 language mode)
- Prefer computed properties over stored state for derived data
- `.surfaceCard(accent:)` modifier for glassmorphism cards
- `Theme.` constants for all colors, spacing, and fonts
- JSON data loaded from `Bundle.main` with caching
- Dark theme forced via `.preferredColorScheme(.dark)`
- 5-tab `TabView` + NavigationStack per tab
- SF Symbols for all icons


## Build and verification

Open `PhotoPro/PhotoPro.xcodeproj` with the shared PhotoPro scheme. Its synchronized groups include new Swift files inside the application, PhotoProTests and PhotoProUITests folders. Run Product > Test on a simulator, then run `swift test --package-path ios/SunCalc` from the repository root for the local package. Use an iPhone simulator at New York or Ponta Delgada for the planning flow.

Use `PlanningStore` to share Today or a selected calendar day across tabs. Open exact event previews with `ShotMap`. Keep scans keyed by the location, time zone and local day. A live clock update should not trigger another annual scan or terrain download.
