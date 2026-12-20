# PhotoPro algorithms for iOS

> **Canonical reference** for all prediction and scoring algorithms.
> The Swift implementation and this document must agree.

## Time Zones & Day Boundaries

All "local" times and calendar days use the **location's** time zone, not the device's.

| Rule | Value |
|------|-------|
| Location time zone | First available: (1) the zone found from the coordinates by reverse geocoding, a searched place's time zone or a saved location's; (2) the IANA `timezone` returned by Open-Meteo (`timezone=auto`) |
| Saved locations | Persist only a zone of kind (1); the forecast's zone is never copied onto a saved location |
| Provisional | After a move of less than 20 km, the zone found for the previous coordinates stays until (1) or (2) is known for the new ones. A provisional zone is not saved with a place and is not kept through a second move. If reverse geocoding finds no zone and no forecast has arrived, the provisional zone stays and Home warns that the time zone is not confirmed |
| Fallback | Device time zone (only until one of the above is known) |
| While resolving | When no zone is known and reverse geocoding is still running, the annual alignment scan waits and Home does not warn about device time |
| Display | Every time and date shown in the UI is formatted in the location time zone |

Day-dependent calculations all use location-local days:

- Selected day / "Today" / "Tomorrow" (calendar-day difference, not 24 h periods)
- Sun times, moonrise/moonset, proximity scan
- Daily weather grouping and candidate hours
- Calendar month for folk names, blue moons and black moons

A live selection follows the clock: it refreshes on foreground and every 30 seconds while the app is active, with one refresh timed just after local midnight in the location time zone, so no screen shows yesterday as today. Choosing today's local date, with the arrows or the date picker, returns to the live selection; only a map event preview pins today. A pinned date keeps its year, month and day in the location time zone. Moonrise, moonset, terrain and sky path scans, and the map planner's sunrise and sunset, use the interval from the start of the selected local day up to the next start of day. A change to daylight saving can shorten or lengthen that interval.

Day differences compare local noons to handle days that begin at 01:00. A pinned date uses local noon for positions and the beginning of the day for event searches. The map slider measures elapsed minutes from the first valid instant of the local date. An event preview retains the exact instant until the user moves the slider.

## Sun Times

- Call SunCalc `getTimes` with the instant of **12:00 local time** (location time zone) on the selected date. SunCalc returns the solar day nearest the given instant, so passing local midnight or an arbitrary time can return the previous or next day.

### Sun position

The SunCalc fork computes the Sun with the low-accuracy method of Meeus ch. 25, at TT = UT + 69 s (the ΔT of the Moon Ephemeris). T is in Julian centuries from J2000.0.

- **Geometric mean longitude** `L0 = 280.46646° + 36000.76983°·T + 0.0003032°·T²`
- **Mean anomaly** `M = 357.52911° + 35999.05029°·T − 0.0001537°·T²`
- **Eccentricity** `e = 0.016708634 − 0.000042037·T − 0.0000001267·T²`
- **Equation of the centre** `C = (1.914602° − 0.004817°·T − 0.000014°·T²)·sin M + (0.019993° − 0.000101°·T)·sin 2M + 0.000289°·sin 3M`
- **Distance** `R = 1.000001018 × (1 − e²) / (1 + e·cos(M + C))` AU, with 1 AU = 149,597,870.7 km.
- **Apparent longitude** `λ = L0 + C − 20.4898″ / R + Δψ`: aberration, and the nutation Δψ of the Moon Ephemeris. The obliquity is ε = ε₀ + Δε.
- **Right ascension and declination** `α = atan2(cos ε · sin λ, cos λ)`, `δ = asin(sin ε · sin λ)`.
- **Hour angle** = Greenwich mean sidereal time + Δψ·cos ε + east longitude − α, as for the Moon. Altitude and azimuth are geocentric: the Sun's parallax (0.002°) is left out, as in the −0.833° of sunrise and sunset.
- `getSunPosition`: `altitude` is this geometric (airless) altitude of the centre. `apparentAltitude` adds `R` (Moon Ephemeris → Refraction). `upperLimbAltitude` is the apparent altitude of the top edge, 0 at sunrise and sunset (First and last light).
- The Moon's illumination uses the same Sun. Solar Longitude (below) is a separate, J2000 longitude for meteor showers.

### Solving the times

`getTimes` finds every time on that position, so the Sun is at an event's altitude at the listed instant, and the terrain and the map read the same Sun as the Sun tab.

- **Solar noon** is the upper transit (hour angle 0) of the day whose mean-Sun transit is nearest the given instant; called at local noon, that is the day's own. The search starts at the mean Sun's transit, `J2000 + 0.0009 + (round(d − 0.0009 − lw/2π) + lw/2π)` days with `lw` the west longitude, and corrects it by `−H / 2π` days four times.
- **The solar day** runs from the lower transit before solar noon (`nadir`) to the lower transit after it, both found the same way from half a day either side.
- **Each altitude** has a rising time between the first lower transit and solar noon and a setting time between solar noon and the second lower transit, each bisected to half a second.
- **Both or neither:** the pair is listed only when the Sun is below the altitude at both lower transits and above it at solar noon. On the one solar day a year when a spell without that crossing begins or ends at a place (the first or last day of the midnight sun, or of nights that stay brighter than a twilight), the Sun crosses the altitude once; that single crossing is not listed and the day counts with the spell.
- **Altitudes:** sunrise and sunset −0.833°, `sunriseEnd` and `sunsetStart` −0.3°, civil −6°, nautical −12°, astronomical −18°, and the photographer hours below.

### Sun accuracy

- Meeus example 25.a (1992-10-13 0h TD) is reproduced: apparent α = 198.38083°, δ = −7.78507° (within 0.001°), R = 0.99766.
- JPL Horizons, 271 instants at nine sites from the equator to Longyearbyen, 2025–2031: altitude and azimuth are within 0.01°.
- JPL Horizons, the instants at which the Sun crosses each listed altitude, and its transits: within 3 s at Kyiv, and within 6 s at Reykjavik, Nuuk and Fairbanks near the midnight sun, where SunCalc's original hour-angle formula was up to 4 minutes late.
- USNO, 112 sunrises and sunsets, 110 civil twilights and 121 transits at the same sites, 2026–2031: all within USNO's rounding to the minute (at most 35 s from the rounded value). Polar day and polar night agree: no rise or set is listed where USNO has none.

### Photographer hours (Sun altitude)

| Window | Morning | Evening |
|--------|---------|---------|
| **Blue hour** | −6° (civil dawn) → −4° | −4° → −6° (civil dusk) |
| **Golden hour** | −4° → +6° | +6° → −4° |

- The −4° crossings are an extra SunCalc time (`addTime(-4, …)`).
- Sunrise and sunset (−0.833°) fall inside the golden hours.
- Countdown events start at these boundaries:
  - Blue hour AM = −6° rising
  - Golden hour AM = −4° rising
  - Golden hour PM = +6° setting
  - Blue hour PM = −4° setting
- **Polar day/night:** when the Sun never reaches an event's altitude on that day, the event is **absent** (`null` / `nil`). Never substitute another time.
  - UI shows `—`, plus "Sun stays up all day" (sun altitude > 0 at solar noon and no sunset) or "Sun stays below the horizon" (no sunrise and altitude < 0 at solar noon). `getTimes` lists the rising and setting at each altitude as a pair, both or neither (Solving the times), so a day with a sunrise but no sunset does not occur.
  - Countdown and other features skip absent events.
- **Windows the Sun does not leave:** a golden or blue hour lies between a lower and an upper altitude (golden −4° and +6°, blue −6° and −4°). When the Sun misses one of them on a day, the windows follow the table below. The missing crossings stay absent and are never replaced by another time, and an open end is shown as open.

  | Crossings that day | Window |
  |--------------------|--------|
  | Lower and upper | Morning (lower rising → upper rising) and evening (upper setting → lower setting) |
  | Lower only (the Sun never reaches the upper altitude) | **All day:** one window from the lower rising to the lower setting, e.g. golden hour 10:30–16:21 at Reykjavik on 21 December 2026 |
  | Upper only (the Sun never sinks to the lower altitude) | **Through the night:** the morning window runs until the upper rising, and the evening window from the upper setting until the next upper rising, with an open end, e.g. golden hour from 22:06 at Reykjavik on 21 June 2026 |
  | Neither, Sun altitude at solar noon between the two | **All day and night** (only within 5° of the poles) |
  | Neither otherwise | No window |

  - The Sun tab shows an all-day window as one row ("10:31 to 16:22"), and open ends as "Until 04:53" and "From 22:08".
  - Home and Sun combine crossings from the previous, selected and following solar days. Keep distinct instants from the start of the selected local day up to the start of the next, sorted by time. On 29 June 2027 Reykjavík has two sunsets. The live dial counts down to the next crossing. A pinned dial totals the illuminated portions of the actual local day.
  - Keep the original solar day pair for each photography window and show dates when its boundaries cross midnight. A live timeline shows up to four upcoming events, advancing to the next day after the last event.

## Terrain Horizon (Real First/Last Light)

Astronomical rise/set assumes a flat horizon. Hills, cliffs and calderas hide the Sun and Moon for longer, so the app also computes when they really clear the skyline. Trees and buildings are not in the data.

### Skyline

- **Elevation data:** Mapzen Terrarium tiles (`https://elevation-tiles-prod.s3.amazonaws.com/terrarium/{z}/{x}/{y}.png`).
  - Keep them in a disk cache of their own (`Caches/TerrainTiles`, 200 MB), apart from the weather requests' shared cache.
  - Decode with `elevation = R·256 + G + B/256 − 32768` metres, with no colour conversion.
  - Clamp negative values (sea) to 0.
- **Mosaics:** zoom 12 within 4.5 km, zoom 10 within 32 km, and zoom 8 within 170 km of the point. Sample them with bilinear interpolation.
  - Bound the three mosaics to 7 × 7, 9 × 9 and 11 × 11 tiles respectively, with up to six tile reads at once per mosaic. Wrap at the antimeridian. Outside Mercator coverage (±85.05112878°) report terrain unavailable. Mark incomplete rays as estimates.
  - For a sample point within 4 km of the observer use zoom 12; within 30 km, zoom 10; otherwise zoom 8.
  - For a missing sample, including the observer's own ground, try the next coarser zoom: 12, then 10, then 8. Missing tiles must stay distinguishable from measured sea level. Indicate incomplete or unavailable coverage and allow a retry.
  - Keep a skyline with missing tiles on screen. Request its missing tiles again in the background only on Retry, or on a later visit at least 5 minutes after the last request. Replace it only when the new skyline has fewer missing tiles; a complete skyline is final.
- **Observer eye:** ground elevation at the point + 1.7 m.
- **Rays:** 720 rays, one every 0.5° of azimuth from north.
  - Along each ray, sample from d = 25 m outward with step `max(15 m, 0.008·d)`, up to 160 km.
  - Each sample is the great-circle destination at distance d along the ray's initial bearing, on a sphere of radius R (below). Keep its longitude continuous across ±180°, as the mosaics are.
  - At each sample: `drop = d² / (2R) · (1 − 0.13)` with R = 6,371,008.8 m (Earth's curvature minus terrestrial refraction), and angle = `atan((h − drop − eye) / d)`.
  - Skyline angle for the ray = the maximum angle, in degrees. Keep its distance, and whether that point is sea (`h < 1`).
- **Skyline at any azimuth:** linear interpolation between the two neighbouring rays.
- Compute each skyline in the background using the exact pin coordinates as its key. Nearby points can share raw elevation tiles and the rounded forecast key. Changing only the clock or date reuses the computed profile.

### First and last light

The test follows the top edge of the disc with the conventions of the listed rise and set, so that both agree where the ground is level.

- **Upper limb:** its geometric (airless) altitude is the centre's plus the semi-diameter that rise and set use.
  - Sun: SunCalc's geometric altitude + 0.2663°, the 0.833° of sunrise and sunset less 34′ (`SunPosition.semiDiameter`).
  - Moon: the topocentric geometric altitude + 0.2725 × the horizontal parallax, 0.245° to 0.279° (`MoonPosition.semiDiameter`).
- **Apparent altitude of the limb** (`upperLimbAltitude`) = that altitude + `R` of that altitude (Moon Ephemeris → Refraction). The refraction is taken at the limb and not at the centre: at rise and set the limb is at −34′, where `R` is exactly 34′, so its apparent altitude is 0. The centre is a semi-diameter lower, where `R` is about 37′; refracting the centre and adding the semi-diameter would lift the limb 0.04° too high.
- **Level-ground horizon:** the listed rise and set put the horizon at 0°. From an eye 1.7 m up, level ground or open sea lies 0.039° below that, `sqrt(2 × 1.7 × (1 − 0.13) / R)`, which is the skyline the ray march finds there. The skyline is measured from this level-ground horizon.
- **Visible** when `upperLimbAltitude > skyline(azimuth) + 0.039°`.
  - Over level ground or open sea, first and last light are the listed rise and set, at every latitude, to within the scan's 5 s. A Moon that grazes the horizon for half an hour in the Arctic clears the terrain for the same half hour.
  - Two kinds of day keep a difference, because the scan and the listed times do not pick the same event. When the Moon sets twice in one local day, the listed moonset is the first and "drops behind the terrain" is the last. On the day the midnight sun begins or ends, the Sun's single crossing is found by the scan and not listed (Sun Times → Solving the times).
  - Terrain moves the times by what the limb takes between the level-ground horizon and the skyline. A ridge at 3° is cleared with the refraction of its own altitude, about 14′.
  - Only the dip of the eye's own 1.7 m is left out. Higher ground keeps its dip: from a 100 m cliff the sea skyline is at −0.30° and the limb shows from −0.26°.
- Scan the local day from local midnight every 2 minutes, then bisect each visibility change to within 5 s.
  - **First light** = the first hidden → visible change.
  - **Last light** = the last visible → hidden change.
  - Compare first light with the first local sunrise and last light with the last local sunset, including crossings from adjacent solar days. Omit a difference when its reference crossing is absent.
  - The same scan for the Moon gives "Moon clears the terrain" and "Moon drops behind the terrain".
- If the body is never visible that day, both are absent. If it stays visible all day, both are also absent. Distinguish the two cases using the initial visibility.

## Map planner

The map draws the Sun's or the Moon's path over the selected local day like a sun-path diagram: the sky dome seen from above, centred on the spot.

- **Planner horizon:** the path's altitude is the apparent altitude of the upper limb (`upperLimbAltitude`, as in First and last light). It is 0 at the listed rise and set of either body, whatever the Moon's distance, so the path meets the horizon at the rise and set rays and the moving ray is solid from the listed rise to the listed set.
- **Projection:** the horizon is a circle around the spot. A sky point at azimuth A and altitude h above the planner horizon lies on the great circle from the spot with initial bearing A, at ground distance `radius × cos h`, with h clamped to 0–90° so a point at or just past the zenith stays on the spot.
- **Path:** sample from the start of the local day to the next start of day every 5 minutes. Keep the runs above the planner horizon and end each run on the circle at the crossing found by linear interpolation between samples, unless a day boundary cuts it.
- **Radius:** 0.42 × the shorter side of the map, converted to ground metres with the scale along the screen line through the camera's centre, which pitch does not change. Round it to a quarter octave, `2^(round(4·log2 r)/4)`, so that pans and small zooms keep the same geometry. Until the map reports its camera, estimate the scale from the region shown on opening, or use 5 km.
- **Rise and set:** one sunrise and one sunset inside the local day. `getTimes` returns a solar day whose sunset can fall after local midnight (Iceland, Alaska and northern Scandinavia in summer), so call it at local noon on the day, the day before and the day after. Keep the day's own sunrise and sunset when they fall inside the interval. Otherwise keep the one inside the interval from the day before, then from the day after. Two sunsets can fall inside one local day (Reykjavik on 29 June 2027, at 00:00 and at 23:59): the day's own, the later one, is kept. A local day can also have a sunrise and no sunset, when the day's own sunset falls after midnight and the previous one fell before it (Reykjavik on 16 June 2027); the sunset row is then absent on both Map and Sun. For the Moon, the first rise and first set from `getMoonTimes` over the same interval. Absent events stay absent. Each rise or set ray runs the full radius along the event's azimuth.
- **Selected time:** a ray at the body's azimuth ends on the path; it is dashed while the body is below the planner horizon. The readout shows the apparent altitude of the centre (its geometric altitude + `R`) and the clearance of the upper limb, `upperLimbAltitude − (skyline(azimuth) + 0.039°)`, the same test as First and last light.
  - A crossing within half a second of the selected instant keeps the solid ray and the disc on the flat horizon. The separate terrain readout shows “At the skyline” for absolute clearance below 0.05°, preserving the signed value for calculations.
- **Time and day:** the slider covers the local day in elapsed minutes. Showing an event, moving the slider or stepping a minute changes only the selected instant, never the selected day. An event opened from another screen on a different day uses a private day, so the day under Back stays. Only the date navigator, Today and Now change the shared day. A time chosen while the day follows the clock belongs to that day: when local midnight passes, the planner keeps it as a private day instead of moving the chosen time to the new day.

## Moon Ephemeris

The Moon comes from Meeus, *Astronomical Algorithms* (2nd ed.), implemented once in the SunCalc fork (`MoonUtils`; periodic terms in the appendices). Every Moon call uses it: `getMoonPosition`, `getMoonTimes` and `getMoonIllumination`. `MoonEphemeris` (distance, full and new moon instants) reads the same series through `getMoonEclipticPosition`.

- **Time:** the series take Terrestrial Time, TT = UT + ΔT, with ΔT = 69 s. App timestamps are UTC and TT − UTC is 69.184 s while no leap second is added, so the constant is within 0.2 s. A 10 s error in ΔT moves the Moon by less than 0.002°.
- **Ecliptic position** (ch. 47), with the fundamental arguments of the appendix plus `A3 = 313.45 + 481266.484 T`:
  - Longitude λ☾ = `L′ + Σl / 1,000,000` degrees. Σl is Table 47.A plus `3958·sin A1 + 1962·sin(L′ − F) + 318·sin A2`.
  - Latitude β = `Σb / 1,000,000` degrees. Σb is Table 47.B plus `−2235·sin L′ + 382·sin A3 + 175·sin(A1 − F) + 175·sin(A1 + F) + 127·sin(L′ − M′) − 115·sin(L′ + M′)`.
  - Distance Δ = `385000.56 + Σr / 1000` km (geocentric, Table 47.A).
  - λ☾ and β are geometric, for the mean equinox of date (no nutation).
- **Apparent place:** nutation Δψ and Δε from the short series of ch. 22 (terms in Ω, 2L☉, 2L☾ and 2Ω). The obliquity is ε = ε₀ (22.2) + Δε. RA and Dec come from λ☾ + Δψ, β and ε.
- **Hour angle** = Greenwich mean sidereal time (12.4, from UT) + Δψ·cos ε + east longitude − RA.
- **Topocentric place** (ch. 40): parallax for an observer at sea level on the ellipsoid (ρ sin φ′ and ρ cos φ′ from ch. 11, sin π = 6378.14 km / Δ). Altitude and azimuth use the topocentric hour angle and declination with the geodetic latitude. So does the parallactic angle (14.1), which the phase icon uses to tilt the lit side.
- **Refraction:** `R(h) = k / tan(h + 0.00312536 / (h + 0.08901179))` radians for a true (airless) altitude h in radians. This is formula 16.4 of Meeus with the constants of JS suncalc 1.9 `astroRefraction` (10.26 and 5.10 in degrees).
  - `k = 34′ × tan(−34′ + 0.00312536 / (0.08901179 − 34′))` = 0.00029294 (1.007′), where suncalc has 0.0002967 (1.02′). It makes `R(−34′) = 34′` exactly: a point on the apparent horizon is refracted by the standard 34′ that sunrise, sunset, moonrise and moonset assume. From the horizon up the curve stays within 0.5′ of Bennett's formula (Meeus 16.3).
  - h is clamped at −1.897°, where the formula peaks at 0.736°, so the apparent altitude always rises with the true altitude. JS suncalc clamps h at 0, which leaves only 29′ below the horizon and puts the limb 0.08° under the horizon at rise.
  - The Sun's apparent altitudes use the same `R`.
- `getMoonPosition`:
  - `geometricAltitude` is the topocentric airless altitude of the centre of the disc, and `altitude` is the apparent one, `geometricAltitude + R`.
  - `semiDiameter` = 0.2725 × the horizontal parallax, as moonrise and moonset use it.
  - `upperLimbAltitude` = `limb + R(limb)` with `limb = geometricAltitude + semiDiameter`: the apparent altitude of the top edge, which is 0 at moonrise and moonset.
  - `azimuth` keeps SunCalc's convention (from south, positive westward); callers convert it to from north. `distance` is geocentric.

### Moonrise and moonset

- Rise or set happens when the upper limb is on the apparent horizon (USNO convention). At that moment the centre's topocentric geometric altitude is −(SD + 34′), with SD = 0.2725 × the horizontal parallax and 34′ of standard horizontal refraction.
- `getMoonTimes` searches the interval from the start of the local day to the next start of day (23 or 25 hours on clock-change days, 24 hours if no end is given).
  - It samples every 5 minutes and bisects each sign change on that altitude to under 1 s.
  - Between full evaluations of the series every 4 hours, the geocentric position is interpolated with 4-point Lagrange polynomials (error below 0.00001°).
  - The first rise and the first set inside the interval are kept. An instant equal to the end belongs to the next day.
  - A spell above or below the horizon shorter than 5 minutes can be missed.
- **No crossing that day:** `alwaysUp` if the Moon is up at the start, otherwise `alwaysDown`. Moonrise and moonset stay absent (never substituted). The Moon tab shows `—` with "Moon stays up all day" or "Moon stays below the horizon".
- At rise and set `upperLimbAltitude` is 0. The centre's apparent altitude is then about −0.22° (−0.83° + 37′), because refraction grows towards the horizon. The terrain test and the map's sky path follow the limb, so both meet the listed times.

### Distance, phases and illumination

- **Moon distance** = Δ. It is used for supermoons and the displayed distance. Below 362,000 km the Moon tab labels it "Supermoon distance" inside the Full Moon phase window (phase 0.475–0.525, about 18 h either side of full), otherwise "Near perigee".
- **Sun apparent longitude** λ☉ = Solar Longitude (below) − 0.00569°.
- **Elongation** = `(λ☾ − λ☉)` normalised to 0–360°. 0° = new moon, 180° = full moon. Both longitudes leave out nutation, so it cancels.
- **Illumination** (fraction, phase, bright limb angle) comes from SunCalc's `getMoonIllumination`: the Moon's apparent geocentric place above, against the Sun's apparent place and distance (Sun Times → Sun position). Both are within 0.01° of JPL's, so the fraction is within 0.02%. Waxing and waning swap with the sign of the bright limb angle, which changes at conjunction or opposition in right ascension, not in ecliptic longitude: the phase value can stay on the wrong side for up to about 4 hours after a new or full moon.
- **Moon age** is elapsed time since the most recent new moon in ecliptic longitude. Cache surrounding conjunctions on a common UTC search grid. Show a duration during the first 24 hours, then days of 86,400 seconds.

### Accuracy

- Meeus example 47.a (1992-04-12 0h TD) is reproduced: λ☾ = 133.162655°, β = −3.229126°, Δ = 368,409.7 km, apparent α = 134.68847° and δ = 13.76837° (within 0.0001°).
- JPL Horizons and USNO, New York, Lisbon, Edinburgh and Tromsø, 2026–2027:
  - Altitude and azimuth are within 0.003°.
  - Rise and set are within 2 s at mid latitudes and 11 s at Tromsø, with no phantom or missing events.
  - USNO's published rise and set times agree to their rounding to the minute.
  - Distance is within 50 km (the series is truncated).
  - New and full moon instants are within 1.4 min of USNO's published times (median 0.5 min).

## Full & New Moon Detection

1. Sample the elongation once per day across the range.
2. **Full moon:** elongation goes from `< 180°` to `≥ 180°` between two consecutive samples.
3. **New moon:** elongation wraps around, from `> 300°` to `< 60°`.
4. Bisect inside that one-day interval on the side of the target (before or after) until the interval is under 1 s. The result is the exact instant.
5. Folk name = the full moon's calendar month, in location-local time.

## Special Moon Events

| Event | Rule |
|-------|------|
| **Supermoon** | Full moon with Meeus distance < 362,000 km. Mark `isSupermoon` on the full moon itself, too. |
| **Blue moon** | Second full moon in the same calendar month (location time zone) |
| **Black moon** | Second new moon in the same calendar month (location time zone) |

Sanity check (2024–2026): supermoons on 2024-08-19, 2024-09-18, 2024-10-17, 2024-11-15, 2025-10-07, 2025-11-05, 2025-12-04, 2026-11-24 and 2026-12-24.

## Weather Scoring

### Sub-scores

| Sub-score | Formula | Notes |
|-----------|---------|-------|
| **Wind** | `100 - ((speed - ideal) / (max - ideal)) * 100`, clamped 0–100 | Ideal/max differ per profile |
| **High cloud** | `100 - abs(cloudCoverHigh - 55) * 2` | Best around ~55% high cloud for color |
| **Blocking cloud** | `100 - max(lowCloud, midCloud)` | Low/mid clouds block the sun |
| **Clear sky** | `100 - totalCloudCover` | |
| **Humidity** | `100 - ((humidity - 65) / (95 - 65)) * 100`, clamped 0–100 | Ideal ≤ 65%, max ≥ 95% |
| **Moon** | `100 - moonIlluminationPercent` | Illumination at the scored hour (SunCalc fraction × 100) |

The night profile **always** includes the moon sub-score. If a caller doesn't pass an illumination, compute it for the scored hour. Never default it to 100.

### Sunset profile

| Component | Weight | Thresholds |
|-----------|--------|------------|
| Wind | 40% | Ideal ≤ 9 km/h, max ≥ 14 km/h |
| High clouds | 30% | Best at ~55% |
| Blocking clouds | 30% | — |

**Final** = `0.4 × wind + 0.3 × highCloud + 0.3 × blockingCloud`

### Night profile

| Component | Weight | Thresholds |
|-----------|--------|------------|
| Clear sky | 40% | — |
| Wind | 30% | Ideal ≤ 8 km/h, max ≥ 12 km/h |
| Humidity | 15% | Ideal ≤ 65%, max ≥ 95% |
| Moon | 15% | — |

**Final** = `0.4 × clearSky + 0.3 × wind + 0.15 × humidity + 0.15 × moon`

### Clear-sky profile

Use this profile for solar eclipses at the local visible maximum, lunar eclipses at greatest eclipse, and full moons at 22:00 local on the full moon’s date. All cloud layers affect the score. Moon brightness is irrelevant.

| Component | Weight | Formula / thresholds |
|-----------|--------|----------------------|
| Clear sky | 50% | `100 − totalCloudCover` |
| All layers clear | 20% | `100 − max(lowCloud, midCloud, highCloud)` |
| Wind | 20% | Ideal ≤ 8 km/h, max ≥ 12 km/h |
| Humidity | 10% | Ideal ≤ 65%, max ≥ 95% |

**Final** = `0.5 × clearSky + 0.2 × allLayersClear + 0.2 × wind + 0.1 × humidity`

There is no moon sub-score. A cloudless, calm hour at ≤ 65% humidity scores 100. With 55% high cloud and nothing else it scores 62, where the sunset profile gives 100.

Summary, first match: clear sky or all layers clear below 55 → "Clouds may hide the view"; wind below 55 → "Wind may shake a long lens"; humidity below 50 → "Humidity may add haze"; clear sky below 80 → "Look for gaps in the clouds"; otherwise "Clear sky with light wind".

### Score labels

| Label | Threshold |
|-------|-----------|
| Excellent | ≥ 85 |
| Good | ≥ 70 |
| Fair | ≥ 50 |
| Poor | < 50 |

The summary describes the forecast independently of its numeric score. At night, prioritize warnings for clear sky or wind scores below 55 and humidity scores below 50, then describe gaps in the clouds for clear sky scores below 80. For sunsets, first warn about lower clouds when the blocking cloud score is below 45. Then mention favorable high clouds only when the high cloud score is at least 75 and both wind and blocking cloud scores are at least 70. Otherwise warn about wind when the wind score is below 50.

### Daily photo score

Each local date D in the forecast is scored from the **real sun times of D**, as computed by the Sun Times rules with the forecast's coordinates and the location time zone. Hours after midnight belong to the *previous* evening's night ("tonight").

| Profile | Candidate hours (forecast points `h`) | When absent |
|---------|----------------------------------------|-------------|
| **Sunset** | `sunset(D) − 90 min ≤ h ≤ sunset(D) + 60 min` | No sunset that day (polar) → no sunset candidates |
| **Night** | `dusk(D) ≤ h < dawn(D + 1)` (civil twilight, sun at −6°) | `dusk(D)` absent: if the Sun at solar noon is below −6° (deep polar night), start at 18:00 D local; otherwise (white night) there are no night candidates. `dawn(D + 1)` absent: end at 06:00 D+1 local |

- Night windows bound the search. Every candidate must also have geometric solar altitude ≤ −6° at the forecast instant. Omit the night option if none qualifies.
- For a repeated local time show the UTC offset at the exact forecast instant, including the spoken label and map preview.
- Skip candidate hours that are already in the past (before the start of the current hour).
- Also evaluate the date *before* the first forecast date. That way the rest of tonight is scored when the forecast starts after midnight.
- Daily score = the highest-scoring candidate. Keep its hour as the observation time and its profile. Also keep the best candidate for each available profile for comparison. Show the observation date whenever it differs from the evening date.
- A date with no remaining candidates is omitted.
- Show at most 7 days, in date order.

### Trend indicator

- Compare the day's score with the score for the **same profile at the same time 24 h later** (observation time + 24 h). Omit the trend if the exact hour is missing or the night comparison would be above −6°.
- Delta ≥ +10 → `↗ improving`. Delta ≤ −10 → `↘ getting worse`. Otherwise `→ steady`.

### Opportunity ranking (combined score)

- Astronomy score = `0.6 × azimuthAlignment + 0.4 × timingAlignment`
  - azimuthAlignment = `100 − (azimuthDiff / 30) × 100`, clamped
  - timingAlignment = `100 − (timeDiffMinutes / 30) × 100`, clamped
- Combined score = `0.5 × astronomy + 0.5 × weather` (astronomy only if no forecast covers the event)
- Weather for an opportunity = sunset profile at the Sun event time. Label a score without weather as astronomy only.
- Event weather for opportunities (at the Sun event) and eclipses (at the visible solar maximum or greatest lunar eclipse) uses the forecast hour nearest that instant, and only within 2 hours of it. Otherwise the event has no weather score. Full moons are scored at 22:00 local on their date (see Clear-sky profile), and meteor showers and comets at the nearest dark hour within 12 hours of the peak (see Meteor Showers and Comets).

## Proximity Finder (Moon/Sun Photo Opportunities)

Detects moon and sun rise/set events that happen close together in time, with the moon in a photogenic position.

### Thresholds

| Parameter | Value |
|-----------|-------|
| Max time difference | 30 minutes |
| Max azimuth deviation | 30 degrees |
| Min moon illumination | 5% |

### Logic

1. For each local day D in the scan range, pair D's moonrise and moonset (moon times for the local day) with the sunrise and sunset of the Sun-times days D − 1, D and D + 1 (each from `getTimes` at local noon):
   - (moonrise, sunrise)
   - (moonrise, sunset)
   - (moonset, sunrise)
   - (moonset, sunset)

   Around midsummer at high latitudes, sunset falls near local midnight. A moonrise just after midnight then pairs with the sunset of the previous Sun-times day, which can fall either side of midnight. Examples: Reykjavik on 28 June 2029 (moonrise 00:02, sunset 00:03 from 27 June's Sun times) and Fairbanks on 17 July 2027 (sunset 23:56, moonrise 00:08 on 18 July).
2. Keep pairs whose time difference is ≤ 30 min. Remove duplicates by (moon time, Sun time).
3. A pair belongs to the local day of its **earlier** event. A scan returns only pairs that belong to its days, so a pair is never listed on two days. To find a pair that belongs to the last day but whose moon event falls after the final midnight, the scan also reads the moon times of the following day.
4. At the midpoint of the two events, compute the azimuth deviation using circular math, `circ(a, b) = min(|a − b|, 360 − |a − b|)`:
   - **Same-event pairs** (moonrise+sunrise, moonset+sunset), where the moon is beside the Sun: deviation = `circ(moonAz, sunAz)`.
   - **Cross pairs** (moonrise+sunset, moonset+sunrise), where the moon is opposite the Sun (the full-moon shot): deviation = `circ(moonAz, sunAz + 180)`.
5. Keep pairs with deviation ≤ 30° **and** moon illumination ≥ 5% at the midpoint. A moon fainter than that is invisible next to the Sun.
6. `azimuthDiff` = that deviation. Use the original deviation, interval and illumination for grading and scoring. Round only the displayed values.

Display same side deviations as angular separation. Display opposite side deviations as the angle from opposition. The direction to face is the Moon’s bearing at moonrise or moonset.

### Quality

| Quality | Rule |
|---------|------|
| Excellent | `azimuthDiff` ≤ 5° **and** time difference ≤ 10 min |
| Good | `azimuthDiff` ≤ 10° **and** time difference ≤ 20 min |
| Fair | Any other pair that passed the thresholds |

### Listing

- The annual scan is keyed by location, time zone and local day. It covers 365 days from the selected day and also the day before, so an alignment that straddles midnight is still found after midnight. The 30-second clock update never starts a scan.
- A pinned day lists alignments whose earlier event is at or after the start of that day.
- Live mode keeps an alignment until 15 minutes after its later event, so it stays listed while it happens.
- Until the scan for a new local day finishes, show the most recent finished scan for the same location and time zone, filtered by the new start. Use it only if that scan starts on or before the new day and at most 7 days before it. An older scan covers too little of the year after the new day, so the list waits for its own scan instead of reporting no alignments.
- A pair can straddle local midnight. The card carries the date of the earlier event, and a time on another local day shows its own date under it. "Plan on map" opens the planner on the Moon event's day, at that event.

## Countdown (Next Photography Event)

### Considered events

**Sun:** Blue hour AM, Sunrise, Golden hour AM, Golden hour PM, Sunset, Blue hour PM (absent events skipped).
**Moon:** Moonrise, Moonset.
**Meteors:** Peak intensity showers (ZHR ≥ 50) within 30 days.

### Logic

1. Collect all candidate event times for today and tomorrow (location-local days), plus yesterday's Sun events. At high latitudes an evening event of yesterday's Sun times can fall after local midnight, e.g. Reykjavik's sunset at 00:05 on 22 June 2026 belongs to 21 June.
2. Filter for future events only (`time > now`).
3. Sort chronologically.
4. Return the nearest event with `secondsUntil`.
5. Updates every 30 seconds.

## Visibility Rating (Altitude-Based)

The rating is used for meteor-shower radiants. Comets use only the max-altitude formula, as a ≥ 10° cut-off (see Comets). Eclipses do not use it (see Eclipse Visibility).

**Max altitude** = `90 - abs(userLatitude - objectDeclination)`

| Rating | Altitude threshold |
|--------|-------------------|
| Excellent | ≥ 45° |
| Good | ≥ 25° |
| Poor | ≥ 10° |
| Not visible | < 10° |

## Meteor Showers

### Dates

- Peak and activity dates come from the solar longitudes (J2000.0, see Solar Longitude) in `meteor-showers.json`.
- Compute each shower for years **Y − 1, Y and Y + 1**, where Y is the reference date's year in the location time zone. Showers that cross New Year (Quadrantids) are then found in early January.
- `isActive` is relative to the reference date, not the wall clock.
- The Night tab and Home's sky calendar keep a shower until **12 hours after its peak**, the end of the forecast window below. The countdown only targets peaks that are still ahead.
- Peak label, in the location time zone: in live mode a peak less than 24 hours ahead shows a countdown and the local time ("Peak in 4h 0m, at 02:00"). Otherwise use calendar days: "Peak at …" the same day, "Peak tomorrow at …" (live) or "Peak in 1 day" (pinned date), and "Peak in N days". After the peak: "Peaked at …".

### ZHR star ratings

| Stars | ZHR threshold |
|-------|---------------|
| ★★★ | ≥ 100 |
| ★★ | ≥ 40 |
| ★ | < 40 |

### Visibility

The visibility label describes the maximum altitude of the radiant and is shown under it. For a meteor forecast, use the nearest remaining hour within 12 hours of the peak during the active period when the local Sun is at or below −6°. Show the actual forecast date and time. Omit the score if there is no such hour.

## Comets

### Magnitude ratings

| Rating | Magnitude |
|--------|-----------|
| Spectacular (very bright) | ≤ 0 |
| Naked eye visible | ≤ 2 |
| Visible with binoculars | ≤ 4 |
| Requires telescope | ≤ 6 |
| Faint | > 6 |

### Visibility rules

1. Hemisphere check: northern-only comets not visible from southern latitudes and vice versa.
2. Minimum latitude check (if defined).
3. Declination range check: average declination must yield max altitude ≥ 10°.

### Weather and data coverage

- A comet's `peakDate` is a nominal instant that can be daytime locally. Score the **night profile** at the forecast hour nearest the peak within 12 hours of it, not before the current hour, with the local Sun at or below −6°. Show that hour's date and time. Omit the score if there is no such hour.
- A comet is listed while it is active or upcoming. The bundled list covers through the end of the last comet's peak window (`peakEnd`); the empty state names that date.
- The observing windows are planning estimates. For 45P, 104P, 22P and 19P the nominal peak is the brightest daily geocentric total magnitude in the selected window from [JPL Horizons](https://ssd.jpl.nasa.gov/horizons/) in December 2026. Use the latest apparition with `DES=<designation>;CAP;`, centre `500@399`, quantities 1, 9 and 23. Declination bounds are approximate. Comet brightness can change substantially. Observing context comes from the Cambridge [2027](https://people.ast.cam.ac.uk/~jds/preds27.pdf) and [2028](https://people.ast.cam.ac.uk/~jds/preds28.pdf) comet previews.
- Check every peak against its observing window before archiving and warn when fewer than 90 days remain.

## Eclipse Visibility

- **Solar eclipses.** Eclipse Predictions by Fred Espenak, NASA's GSFC. Each event stores the polynomial [Besselian elements](https://eclipse.gsfc.nasa.gov/SEbeselm/SEbeselm2001/SE2028Jan26Abeselm.html) for its date. The reference epoch in UTC is the table hour in terrestrial time minus the tabulated ΔT in seconds. Use hours from that epoch as the polynomial argument.
- Project the observer onto the fundamental plane using reduced latitude, Earth axis ratio 0.99664719 and hour angle `μ + east longitude − ΔT / 239.346` in degrees. Correct the cone radii by subtracting `ζ tan f` for the two cones. The distance from the projected observer to the shadow axis is `r`.
- Find daylight segments over the six table hours with a five minute grid and bisection at −0.833°. Minimise `r` over each segment. Outside the corrected penumbral radius L1 there is no overlap. For `r < |L2|`, negative L2 gives totality and positive L2 gives annularity. Other overlap is partial. Flag locations within 0.001 equatorial Earth radii of the central path limit.
- **Coverage** uses the intersection area of two discs with radii `(L1 + L2) / 2` and `(L1 − L2) / 2`, divided by the solar disc area. The UI gives estimates over a level horizon. Visibility starts and ends at overlap or the local horizon, whichever limits the interval. Only the outer contacts may extend up to 30 minutes beyond the table, as occurs in Madeira in January 2028.
- **Lunar eclipses:** sample the moon's altitude every 5 minutes across the eclipse duration, centred on the peak. Visibility score = percentage of samples with the moon above the horizon, shown as "Moon above the horizon for N% of the eclipse". Region boxes aren't used for lunar eclipses.
- **Shallow penumbral eclipses:** a penumbral eclipse with magnitude below 0.6 is flagged as too slight to notice with the eye.
- **Local times.** Solar cards, weather and map previews share the estimated visible peak in the selected zone. An invisible solar event in the worldwide list gives the global peak with no weather score. Lunar events use their global greatest eclipse instant.
- **Global facts:** duration and magnitude describe the whole eclipse. For a total, annular or hybrid solar eclipse the duration is the maximum on the centre line; for a partial solar eclipse it is the span worldwide.
- **Listing:** a lunar eclipse stays listed until `date + duration / 2`. The local solar list uses the end of visibility at the pin. The worldwide list keeps solar eclipses for at least 3 hours after greatest eclipse and through the local end if later.
- **Data coverage:** the bundled data ends with the last eclipse in each file (currently 2030). When the chosen range reaches past it, the list says the data covers through that date, and the empty state says so instead of suggesting a longer range.
- **Weather:** use the clear sky profile at the observing instant above, only for events visible here.

## Zodiac Signs

Tropical zodiac: the ecliptic longitude for the equinox of date, in 30° segments starting from Aries (0°).

- **Sun:** with d = days since J2000.0 (UT), `L = 280.460° + 0.9856474°·d`, `g = 357.528° + 0.9856003°·d` and `λ = L + 1.915°·sin g + 0.020°·sin 2g`.
- **Moon:** the Meeus longitude λ☾ (Moon Ephemeris).

## Solar Longitude

Calculated from Julian centuries T since J2000.0 using:
- Mean longitude (L₀)
- Mean anomaly (M)
- Equation of center (C)

λ = L₀ + C is referred to the **mean equinox of date**. Moon Ephemeris uses this value.

The solar longitudes in `meteor-showers.json` are IMO values, referred to the **equinox of J2000.0**. The shower date search compares the target with `λ_J2000 = λ − 1.3969713° × T` (general precession, about 0.377° or 9 hours of the Sun's motion in 2027). It starts from March 20 + λ/360 × 365.25 days in UTC, bisects within ±10 days of that estimate until the interval is under 1 s, and falls back to the estimate when the target is not in the window. The estimate assumes uniform motion and runs up to about 5 days early in autumn (the Orionids), so a narrower window loses those dates; every bundled longitude must be found inside the window for 2024–2045.

Check against IMO's published peaks: Perseids 2024 (140.0°) 2024-08-12 13:43 UTC (IMO 13 h), Geminids 2024 (262.2°) 2024-12-14 01:23 UTC (IMO 01 h), Quadrantids 2025 (283.15°) 2025-01-03 15:03 UTC (IMO 15 h).

## Weather Data Source

- **API:** Open-Meteo hourly forecast (free, no API key).
  - Request `timezone=auto` and `timeformat=unixtime`. Hourly `time` values are then absolute instants, and `timezone` gives the location's IANA zone.
  - Never parse offset-less local timestamps as device time.
  - Prefer `forecast_days=7`, which starts at the location's local today. If you send explicit `start_date` / `end_date` instead, they must be location-local dates formatted with a fixed Gregorian / POSIX locale.
  - Send `latitude` and `longitude` rounded to 3 decimals, the cache key's precision. The forecast keeps the requested coordinates.
- **Requests:** a dedicated session with a 15 s request timeout.
  - Make up to 3 attempts, 0.5 s and 1 s apart. Retry only a timed-out, lost or refused connection and HTTP 408 or 5xx. Any other failure, such as being offline or HTTP 404, fails at once.
  - Honour `Retry-After` (seconds or an HTTP date) by waiting at least that long before the next attempt, and retry a 429 only when it carries one. A `Retry-After` above 10 s fails at once.
  - A body that cannot be decoded, or that has no complete hour, means no forecast ("Weather forecast is unavailable").
- **Cache:** UserDefaults, 3-hour TTL.
  - Key = the **requested** coordinates rounded to 3 decimals. Open-Meteo snaps responses to its grid, so the coordinates it returns never match.
  - Keep at most the 10 most recent locations.
- **Refetch** whenever the current location changes. Ignore responses for a location that is no longer current.
- **Saved weather:** show the retrieval date and time in the location zone when stale or after a failed refresh, including on event scores and their breakdowns.
- **Failed refresh:** with a cached forecast, warn that it is shown instead of live weather. The next automatic check clears the warning if the cache is still fresh; a new fetch also clears it. After a failed automatic fetch the next check comes within 30 minutes. A failed manual refresh does not reschedule the check already waiting, which comes at the next local hour or cache expiry, at most an hour later.

## Appendix — Meeus Table 47.A (Moon longitude and distance)

Argument = `D·D + M·M + M′·M′ + F·F`, with these fundamental arguments (degrees, T = Julian centuries of TT since J2000.0):

```
L′ = 218.3164477 + 481267.88123421 T − 0.0015786 T² + T³/538841 − T⁴/65194000
D  = 297.8501921 + 445267.1114034 T − 0.0018819 T² + T³/545868 − T⁴/113065000
M  = 357.5291092 + 35999.0502909 T − 0.0001536 T² + T³/24490000
M′ = 134.9633964 + 477198.8675055 T + 0.0087414 T² + T³/69699 − T⁴/14712000
F  = 93.2720950 + 483202.0175233 T − 0.0036539 T² − T³/3526000 + T⁴/863310000
A1 = 119.75 + 131.849 T
A2 = 53.09 + 479264.290 T
E  = 1 − 0.002516 T − 0.0000074 T²
```

- Σl = Σ coefficient × sin(argument).
- Σr = Σ coefficient × cos(argument).
- Multiply a term by `E` when |M| = 1, and by `E²` when |M| = 2.
- Σl is in 10⁻⁶ degrees; Σr is in 10⁻³ km.

| D | M | M′ | F | Σl | Σr |
|---|---|----|---|----|----|
| 0 | 0 | 1 | 0 | 6288774 | -20905355 |
| 2 | 0 | -1 | 0 | 1274027 | -3699111 |
| 2 | 0 | 0 | 0 | 658314 | -2955968 |
| 0 | 0 | 2 | 0 | 213618 | -569925 |
| 0 | 1 | 0 | 0 | -185116 | 48888 |
| 0 | 0 | 0 | 2 | -114332 | -3149 |
| 2 | 0 | -2 | 0 | 58793 | 246158 |
| 2 | -1 | -1 | 0 | 57066 | -152138 |
| 2 | 0 | 1 | 0 | 53322 | -170733 |
| 2 | -1 | 0 | 0 | 45758 | -204586 |
| 0 | 1 | -1 | 0 | -40923 | -129620 |
| 1 | 0 | 0 | 0 | -34720 | 108743 |
| 0 | 1 | 1 | 0 | -30383 | 104755 |
| 2 | 0 | 0 | -2 | 15327 | 10321 |
| 0 | 0 | 1 | 2 | -12528 | 0 |
| 0 | 0 | 1 | -2 | 10980 | 79661 |
| 4 | 0 | -1 | 0 | 10675 | -34782 |
| 0 | 0 | 3 | 0 | 10034 | -23210 |
| 4 | 0 | -2 | 0 | 8548 | -21636 |
| 2 | 1 | -1 | 0 | -7888 | 24208 |
| 2 | 1 | 0 | 0 | -6766 | 30824 |
| 1 | 0 | -1 | 0 | -5163 | -8379 |
| 1 | 1 | 0 | 0 | 4987 | -16675 |
| 2 | -1 | 1 | 0 | 4036 | -12831 |
| 2 | 0 | 2 | 0 | 3994 | -10445 |
| 4 | 0 | 0 | 0 | 3861 | -11650 |
| 2 | 0 | -3 | 0 | 3665 | 14403 |
| 0 | 1 | -2 | 0 | -2689 | -7003 |
| 2 | 0 | -1 | 2 | -2602 | 0 |
| 2 | -1 | -2 | 0 | 2390 | 10056 |
| 1 | 0 | 1 | 0 | -2348 | 6322 |
| 2 | -2 | 0 | 0 | 2236 | -9884 |
| 0 | 1 | 2 | 0 | -2120 | 5751 |
| 0 | 2 | 0 | 0 | -2069 | 0 |
| 2 | -2 | -1 | 0 | 2048 | -4950 |
| 2 | 0 | 1 | -2 | -1773 | 4130 |
| 2 | 0 | 0 | 2 | -1595 | 0 |
| 4 | -1 | -1 | 0 | 1215 | -3958 |
| 0 | 0 | 2 | 2 | -1110 | 0 |
| 3 | 0 | -1 | 0 | -892 | 3258 |
| 2 | 1 | 1 | 0 | -810 | 2616 |
| 4 | -1 | -2 | 0 | 759 | -1897 |
| 0 | 2 | -1 | 0 | -713 | -2117 |
| 2 | 2 | -1 | 0 | -700 | 2354 |
| 2 | 1 | -2 | 0 | 691 | 0 |
| 2 | -1 | 0 | -2 | 596 | 0 |
| 4 | 0 | 1 | 0 | 549 | -1423 |
| 0 | 0 | 4 | 0 | 537 | -1117 |
| 4 | -1 | 0 | 0 | 520 | -1571 |
| 1 | 0 | -2 | 0 | -487 | -1739 |
| 2 | 1 | 0 | -2 | -399 | 0 |
| 0 | 0 | 2 | -2 | -381 | -4421 |
| 1 | 1 | 1 | 0 | 351 | 0 |
| 3 | 0 | -2 | 0 | -340 | 0 |
| 4 | 0 | -3 | 0 | 330 | 0 |
| 2 | -1 | 2 | 0 | 327 | 0 |
| 0 | 2 | 1 | 0 | -323 | 1165 |
| 1 | 1 | -1 | 0 | 299 | 0 |
| 2 | 0 | 3 | 0 | 294 | 0 |
| 2 | 0 | -1 | -2 | 0 | 8752 |

## Appendix — Meeus Table 47.B (Moon latitude)

Same arguments and fundamental arguments as Table 47.A (plus `A3 = 313.45 + 481266.484 T`).

- Σb = Σ coefficient × sin(argument), in 10⁻⁶ degrees, plus the additive terms listed under Moon Ephemeris.
- Multiply a term by `E` when |M| = 1, and by `E²` when |M| = 2.

| D | M | M′ | F | Σb |
|---|---|----|---|----|
| 0 | 0 | 0 | 1 | 5128122 |
| 0 | 0 | 1 | 1 | 280602 |
| 0 | 0 | 1 | -1 | 277693 |
| 2 | 0 | 0 | -1 | 173237 |
| 2 | 0 | -1 | 1 | 55413 |
| 2 | 0 | -1 | -1 | 46271 |
| 2 | 0 | 0 | 1 | 32573 |
| 0 | 0 | 2 | 1 | 17198 |
| 2 | 0 | 1 | -1 | 9266 |
| 0 | 0 | 2 | -1 | 8822 |
| 2 | -1 | 0 | -1 | 8216 |
| 2 | 0 | -2 | -1 | 4324 |
| 2 | 0 | 1 | 1 | 4200 |
| 2 | 1 | 0 | -1 | -3359 |
| 2 | -1 | -1 | 1 | 2463 |
| 2 | -1 | 0 | 1 | 2211 |
| 2 | -1 | -1 | -1 | 2065 |
| 0 | 1 | -1 | -1 | -1870 |
| 4 | 0 | -1 | -1 | 1828 |
| 0 | 1 | 0 | 1 | -1794 |
| 0 | 0 | 0 | 3 | -1749 |
| 0 | 1 | -1 | 1 | -1565 |
| 1 | 0 | 0 | 1 | -1491 |
| 0 | 1 | 1 | 1 | -1475 |
| 0 | 1 | 1 | -1 | -1410 |
| 0 | 1 | 0 | -1 | -1344 |
| 1 | 0 | 0 | -1 | -1335 |
| 0 | 0 | 3 | 1 | 1107 |
| 4 | 0 | 0 | -1 | 1021 |
| 4 | 0 | -1 | 1 | 833 |
| 0 | 0 | 1 | -3 | 777 |
| 4 | 0 | -2 | 1 | 671 |
| 2 | 0 | 0 | -3 | 607 |
| 2 | 0 | 2 | -1 | 596 |
| 2 | -1 | 1 | -1 | 491 |
| 2 | 0 | -2 | 1 | -451 |
| 0 | 0 | 3 | -1 | 439 |
| 2 | 0 | 2 | 1 | 422 |
| 2 | 0 | -3 | -1 | 421 |
| 2 | 1 | -1 | 1 | -366 |
| 2 | 1 | 0 | 1 | -351 |
| 4 | 0 | 0 | 1 | 331 |
| 2 | -1 | 1 | 1 | 315 |
| 2 | -2 | 0 | -1 | 302 |
| 0 | 0 | 1 | 3 | -283 |
| 2 | 1 | 1 | -1 | -229 |
| 1 | 1 | 0 | -1 | 223 |
| 1 | 1 | 0 | 1 | 223 |
| 0 | 1 | -2 | -1 | -220 |
| 2 | 1 | -1 | -1 | -220 |
| 1 | 0 | 1 | 1 | -185 |
| 2 | -1 | -2 | -1 | 181 |
| 0 | 1 | 2 | 1 | -177 |
| 4 | 0 | -2 | -1 | 176 |
| 4 | -1 | -1 | -1 | 166 |
| 1 | 0 | 1 | -1 | -164 |
| 4 | 0 | 1 | -1 | 132 |
| 1 | 0 | -1 | -1 | -119 |
| 4 | -1 | 0 | -1 | 115 |
| 2 | -2 | 0 | 1 | 107 |
