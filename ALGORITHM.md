# PhotoPro algorithms for iOS

> **Canonical reference** for all prediction and scoring algorithms.
> The Swift implementation and this document must agree.

## Time Zones & Day Boundaries

All "local" times and calendar days use the **location's** time zone, not the device's.

| Rule | Value |
|------|-------|
| Location time zone | First available: (1) the zone found from the coordinates by reverse geocoding, a searched place's time zone or a saved location's; (2) the IANA `timezone` returned by Open-Meteo (`timezone=auto`) |
| Saved locations | Persist only a zone of kind (1). Saving and renaming use the exact pin coordinates. Nearby pins can share a forecast and time zone while having separate names and skylines. |
| Provisional | After a move of less than 20 km, the zone found for the previous coordinates stays until (1) or (2) is known for the new ones. A provisional zone is not saved with a place and is not kept through a second move. If reverse geocoding finds no zone and no forecast has arrived, the provisional zone stays and Home warns that the time zone is not confirmed. A lookup that found nothing is tried again when the app opens and when the connection returns. |
| Fallback | Device time zone (only until one of the above is known) |
| While resolving | When no zone is known and reverse geocoding is still running, the annual alignment scan waits and Home does not warn about device time |
| Place name | For a GPS position or dropped pin, use the first available name from the city with context, the city, or the map item. After a GPS move the name found within 20 km stays until the new spot has its own. A dropped pin shows coordinates meanwhile. Typed coordinates stay unnamed until the user supplies a name. Save and display user supplied names literally, including “Manual” and “Dropped pin”. |
| Rough GPS position | A fix less accurate than 500 m is shown as “Approximate location”, as with Precise Location off. Keep the warning with the retained GPS position across launches until a good fix arrives or a picked point replaces it. A rough fix beside a good position changes nothing. |
| Same GPS spot | A GPS fix within 150 m of the shown GPS spot, or within the fix's own accuracy if that is larger, leaves the coordinates, name, zone and forecast alone, also on the next launch. A place the user picked, or an explicit "Use GPS", moves to the exact fix |
| GPS refresh | Request the initial fix in the foreground. On return a fix at least ten minutes old, or dated in the future after a clock correction, counts as stale. Background refresh uses the retained position. |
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
- **Each on its own:** the rising time is listed when the Sun is below the altitude at the first lower transit and above it at solar noon, and the setting time when it is above at solar noon and below at the second lower transit. On the solar day when the midnight sun, or a spell of nights that stay brighter than a twilight, begins or ends, the Sun crosses the altitude only once, and that single time is listed: Tromsø's solar day of 18 May 2026 has a sunrise (00:51) and no sunset.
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
  - A local day with no sunrise and no sunset is a polar day when the Sun is above −0.833° at solar noon, and a polar night when it is below. A single crossing inside the local day makes it neither, as on the first and last day of the midnight sun.
  - The Sun tab shows `—` with the reason. For sunrise and sunset that is "Sun stays up all day" or "Sun stays below the horizon"; for twilight and the photographer hours, "The Sun stays above −18° all night" or "The Sun stays below −4° all day", from the altitude at solar noon. When the Sun does cross the altitude but outside that local day, it is "No sunset this day".
  - Countdown and other features skip absent events.
- **Windows the Sun does not leave:** a golden or blue hour lies between a lower and an upper altitude (golden −4° and +6°, blue −6° and −4°). When the Sun misses one of them on a day, the windows follow the table below. The missing crossings stay absent and are never replaced by another time, and an open end is shown as open.

  | Crossings that day | Window |
  |--------------------|--------|
  | Lower and upper | Morning (lower rising → upper rising) and evening (upper setting → lower setting) |
  | Lower only (the Sun never reaches the upper altitude) | **All day:** one window from the lower rising to the lower setting, e.g. golden hour 10:30–16:21 at Reykjavik on 21 December 2026 |
  | Upper only (the Sun never sinks to the lower altitude) | **Through the night:** the morning window runs until the upper rising, and the evening window from the upper setting until the next upper rising, with an open end, e.g. golden hour from 22:06 at Reykjavik on 21 June 2026 |
  | Neither, Sun altitude at solar noon between the two | **All day and night** (only within 5° of the poles) |
  | Neither otherwise | No window |

  - The Sun tab shows an all-day window as one row ("10:30 to 16:21"), and open ends as "Until 04:52" and "From 22:06". On the day a spell begins or ends, any of these windows can have one open end.
  - Home and Sun combine crossings from the previous, selected and following solar days. Keep distinct instants from the start of the selected local day up to the start of the next, sorted by time. On 29 June 2027 Reykjavík has two sunsets. The live dial counts down to the next crossing. A pinned dial totals the illuminated portions of the actual local day.
  - Keep the original solar day pair for each photography window and show dates when its boundaries cross midnight. A live timeline shows up to four upcoming events, advancing to the next day after the last event.

### Light bands

The Sun curve on Home, the time slider on the map and the darkness bar in Night colour a stretch of time by the altitude of the Sun's centre, without refraction:

| Light | Sun altitude |
|-------|--------------|
| **Night** | below −18° |
| **Twilight** | −18° to −6° |
| **Blue** | −6° to −4° |
| **Golden** | −4° to +6° |
| **Day** | +6° and above |

- Sample every 10 minutes from the start to the end of the stretch and place each change on a straight line between two samples. That is within 20 s of the listed times at the latitudes tested (Quito, Sydney, New York), and close enough for a drawing. Listed times never come from here.
- Two lights can change between two samples, such as the blue hour near the equator. Each keeps its own band.
- The Moon counts as up while the apparent altitude of its upper limb is above 0, sampled the same way.
- The dashed line on Home is the Moon's altitude while it is up, on the scale of the Sun's. On a day when the Moon climbs higher than the Sun it has a scale of its own, up to its highest point.

## Terrain Horizon (Real First/Last Light)

Astronomical rise/set assumes a flat horizon. Hills, cliffs and calderas hide the Sun and Moon for longer, so the app also computes when they really clear the skyline. Trees and buildings are not in the data.

### Skyline

- **Elevation data:** Mapzen Terrarium tiles (`https://elevation-tiles-prod.s3.amazonaws.com/terrarium/{z}/{x}/{y}.png`).
  - Keep them in a disk cache of their own (`Caches/TerrainTiles`, 200 MB), apart from the weather requests' shared cache.
  - Decode with `elevation = R·256 + G + B/256 − 32768` metres, with no colour conversion, rounded to whole metres.
  - The tiles hold the sea floor as negative heights. Clamp negative values to 0, except between −500 m and 0 in the dry basins listed in `DryBasins`, which keep their real heights: Death Valley, Salton Trough, Dead Sea and Jordan Valley, Danakil, Lake Assal, Turpan, Qattara with Siwa and Faiyum, and Gran Bajo de San Julián. Each is a latitude and longitude box that contains the whole basin and no sea, since a border through either would add a false cliff. All other land below sea level, such as the Netherlands or the Caspian shore, counts as 0.
- **Mosaics:** zoom 12 within 4.5 km, zoom 10 within 32 km, and zoom 8 within 170 km of the point. Sample them with bilinear interpolation.
  - Bound the three mosaics to 7 × 7, 9 × 9 and 11 × 11 tiles respectively, with up to six tile reads at once per mosaic. Wrap at the antimeridian. Outside Mercator coverage (±85.05112878°) report terrain unavailable. Mark incomplete rays as estimates.
  - For a sample point within 4 km of the observer use zoom 12; within 30 km, zoom 10; otherwise zoom 8.
  - For a missing sample, including the observer's own ground, try the next coarser zoom: 12, then 10, then 8. Missing tiles must stay distinguishable from measured sea level. Indicate incomplete or unavailable coverage and allow a retry.
  - Stop waiting for the network when every tile of a mosaic's first batch fails, or when 30 s pass without a tile arriving. The tiles not yet read, at every zoom, then come only from memory or the disk cache, and the rest count as missing.
  - Keep a skyline with missing tiles on screen. Request its missing tiles again in the background only on Retry, or on a later visit at least 5 minutes after the last request. Replace it only when the new skyline has fewer missing tiles; a complete skyline is final.
- **Observer eye:** ground elevation at the point + 1.7 m.
- **Rays:** 720 rays, one every 0.5° of azimuth from north.
  - Along each ray, sample from d = 25 m outward with step `max(15 m, 0.008·d)`, up to 160 km.
  - Each sample is the great-circle destination at distance d along the ray's initial bearing, on a sphere of radius R (below). Keep its longitude continuous across ±180°, as the mosaics are.
  - At each sample: `drop = d² / (2R) · (1 − 0.13)` with R = 6,371,008.8 m (Earth's curvature minus terrestrial refraction), and angle = `atan((h − drop − eye) / d)`.
  - Skyline angle for the ray = the maximum angle, in degrees. Keep its distance, and whether that point is sea (`h < 1`, and not in a dry basin).
- **Skyline at any azimuth:** linear interpolation between the two neighbouring rays.
- Compute each skyline in the background using the exact pin coordinates as its key. Nearby points can share raw elevation tiles and the rounded forecast key. Changing only the clock or date reuses the computed profile.

### Standing on steep ground

The data has one height every 20 to 40 m. A viewpoint at the edge of a cliff can come out halfway down its face, with the top of the cliff as a wall in front of the view.

1. Find the highest and the lowest ground within 75 m of the pin, in zoom 12: rings every 5 m, a point every 15° of bearing.
2. The ground is steep when the highest is at least 4 m above the pin and the skyline from there is at least 6° lower on some ray. Otherwise the skyline is that of the pin.
3. A pin in the lowest 30% of that height range is at the foot, as on a beach or a valley floor: its own skyline counts. Any other pin counts as on top: use the skyline from the highest ground, with the lowest as the other level.
4. The Sun, Map and Milky Way pages then ask "Where do you stand?" and offer both levels with their heights. The choice is kept for that pin, for the last 50 pins.

### First and last light

The test follows the top edge of the disc with the conventions of the listed rise and set, so that both agree where the ground is level.

- **Upper limb:** its geometric (airless) altitude is the centre's plus the semi-diameter that rise and set use.
  - Sun: SunCalc's geometric altitude + 0.2663°, the 0.833° of sunrise and sunset less 34′ (`SunPosition.semiDiameter`).
  - Moon: the topocentric geometric altitude + 0.2725 × the horizontal parallax, 0.245° to 0.279° (`MoonPosition.semiDiameter`).
- **Apparent altitude of the limb** (`upperLimbAltitude`) = that altitude + `R` of that altitude (Moon Ephemeris → Refraction). The refraction is taken at the limb and not at the centre: at rise and set the limb is at −34′, where `R` is exactly 34′, so its apparent altitude is 0. The centre is a semi-diameter lower, where `R` is about 37′; refracting the centre and adding the semi-diameter would lift the limb 0.04° too high.
- **Level-ground horizon:** the listed rise and set put the horizon at 0°. From an eye 1.7 m up, level ground or open sea lies 0.039° below that, `sqrt(2 × 1.7 × (1 − 0.13) / R)`, which is the skyline the ray march finds there. The skyline is measured from this level-ground horizon.
- **Visible** when `upperLimbAltitude > skyline(azimuth) + 0.039°`.
  - Over level ground or open sea, first and last light are the listed rise and set, at every latitude, to within the scan's 5 s. A Moon that grazes the horizon for half an hour in the Arctic clears the terrain for the same half hour.
  - When the Moon rises or sets twice in one local day, "clears the terrain" goes with the first moonrise and "drops behind the terrain" with the last moonset.
  - Terrain moves the times by what the limb takes between the level-ground horizon and the skyline. A ridge at 3° is cleared with the refraction of its own altitude, about 14′.
  - Only the dip of the eye's own 1.7 m is left out. Higher ground keeps its dip: from a 100 m cliff the sea skyline is at −0.30° and the limb shows from −0.26°.
- Scan the local day from local midnight every 2 minutes, then bisect each visibility change to within 5 s.
  - **First light** = the first hidden → visible change.
  - **Last light** = the last visible → hidden change.
  - Compare first light with the nearest sunrise and last light with the nearest sunset on a level horizon, including crossings from adjacent solar days. Omit a difference unless that crossing lies less than 12 hours from the terrain event. The skyline angle and distance shown beside it are those at the Sun's azimuth at first or last light.
  - The same scan for the Moon gives "Moon clears the terrain" and "Moon drops behind the terrain".
- If the body is never visible that day, both are absent. If it stays visible all day, both are also absent. Distinguish the two cases using the initial visibility.

## Map planner

The map draws the Sun's or the Moon's path over the selected local day like a sun-path diagram: the sky dome seen from above, centred on the spot.

- **Planner horizon:** the path's altitude is the apparent altitude of the upper limb (`upperLimbAltitude`, as in First and last light). It is 0 at the listed rise and set of either body, whatever the Moon's distance, so the path meets the horizon at the rise and set rays and the moving ray is solid from the listed rise to the listed set.
- **Projection:** the horizon is a circle around the spot. A sky point at azimuth A and altitude h above the planner horizon lies on the great circle from the spot with initial bearing A, at ground distance `radius × cos h`, with h clamped to 0–90° so a point at or just past the zenith stays on the spot.
- **Path:** sample from the start of the local day to the next start of day every 5 minutes. Keep the runs above the planner horizon and end each run on the circle at the crossing found by linear interpolation between samples, unless a day boundary cuts it.
- **Radius:** 0.42 × the shorter side of the map, converted to ground metres with the scale along the screen line through the camera's centre, which pitch does not change. Round it to a quarter octave, `2^(round(4·log2 r)/4)`, so that pans and small zooms keep the same geometry. Until the map reports its camera, estimate the scale from the region shown on opening, or use 5 km.
- **Rise and set:** one sunrise and one sunset inside the local day. `getTimes` returns a solar day whose sunset can fall after local midnight (Iceland, Alaska and northern Scandinavia in summer), so call it at local noon on the day, the day before and the day after. Keep the day's own sunrise and sunset when they fall inside the interval. Otherwise keep the one inside the interval from the day before, then from the day after. Two sunsets can fall inside one local day (Reykjavik on 29 June 2027, at 00:00 and at 23:59): the day's own, the later one, is kept. A local day can also have a sunrise and no sunset, when the day's own sunset falls after midnight and the previous one fell before it (Reykjavik on 16 June 2027); the sunset row is then absent on both Map and Sun. For the Moon, every rise and set from `getMoonTimes` over the same interval. Absent events stay absent. Each rise or set ray runs the full radius along the event's azimuth.
- **Selected time:** a ray at the body's azimuth ends on the path; it is dashed while the body is below the planner horizon. The readout shows the apparent altitude of the centre (its geometric altitude + `R`) and the clearance of the upper limb, `upperLimbAltitude − (skyline(azimuth) + 0.039°)`, the same test as First and last light.
  - A crossing within half a second of the selected instant keeps the solid ray and the disc on the flat horizon. The separate terrain readout shows “At the skyline” for absolute clearance below 0.05°, preserving the signed value for calculations.
- **Time and day:** the slider covers the local day in elapsed minutes. Showing an event, moving the slider or stepping a minute changes only the selected instant, never the selected day. An event opened from another screen on a different day uses a private day, so the day under Back stays. Only the date navigator, Today and Now change the shared day. A time chosen while the day follows the clock belongs to that day: when local midnight passes, the planner keeps it as a private day instead of moving the chosen time to the new day. When the time zone of the place becomes known after a time was chosen there, the instant stays and its day follows the zone. After a move of the pin the clock time stays.
- **Slider track:** the light of the selected local day (see Light bands), with a line at each rise and set of the shown body. The thumb stands at its share of the day, so it is over the light of the selected time. A tap anywhere on the track selects that minute when the finger lifts, and a drag along the track moves the time with it: from the thumb if it starts there, otherwise at the finger. While a finger rests, or when it moves across the track, the time stays. With VoiceOver a swipe moves to the next whole 10 minutes.
- **Labels:** each rise and set ray carries its local time at 0.6 of its length. Where that would cover a time already placed, as on the nearly parallel rays of the far north, it is the first of 0.35, 0.85, 0.3 and 0.9 that stands clear of the other times and the pin, or else the one with the most room. A time counts as 0.9 × 0.26 of the radius, on a map with north up.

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
  - Every rise and set inside the interval is kept. Above about 60° of latitude a day can have two of a kind (Fairbanks on 28 July 2026: moonrise at 00:38 and 23:41). The Moon tab of a chosen day, the map, the countdown and the Proximity Finder use them all. Live, the Moon tab shows the next moonrise and the next moonset up to the end of tomorrow. An instant equal to the end belongs to the next day.
  - A spell above or below the horizon shorter than 5 minutes can be missed.
- **No crossing that day:** `alwaysUp` if the Moon is up at the start, otherwise `alwaysDown`. Moonrise and moonset stay absent (never substituted). The Moon tab says "Moon stays up all day", "Moon stays below the horizon", or which of the two is missing "this day" or, live, "before tomorrow ends".
- At rise and set `upperLimbAltitude` is 0. The centre's apparent altitude is then about −0.22° (−0.83° + 37′), because refraction grows towards the horizon. The terrain test and the map's sky path follow the limb, so both meet the listed times.

### Distance, phases and illumination

- **Moon distance** = Δ. It is used for supermoons and the displayed distance. Below 362,000 km the Moon tab labels it "Supermoon distance" inside the Full Moon phase window (phase 0.475–0.525, about 18 h either side of full), otherwise "Near perigee".
- **Sun apparent longitude** λ☉ = Solar Longitude (below) − 0.00569°.
- **Elongation** = `(λ☾ − λ☉)` normalised to 0–360°. 0° = new moon, 180° = full moon. Both longitudes leave out nutation, so it cancels.
- **Illumination** (fraction, phase, bright limb angle) comes from SunCalc's `getMoonIllumination`: the Moon's apparent geocentric place above, against the Sun's apparent place and distance (Sun Times → Sun position). Both are within 0.01° of JPL's, so the fraction is within 0.02%. Waxing and waning swap with the sign of the bright limb angle, which changes at conjunction or opposition in right ascension, not in ecliptic longitude: the phase value can stay on the wrong side for up to about 4 hours after a new or full moon.
- **Moon age** is elapsed time since the most recent new moon in ecliptic longitude. Cache surrounding conjunctions on a common UTC search grid. Show a duration during the first 24 hours, then days of 86,400 seconds.

### The Moon's face

- **Lit side:** the terminator is half an ellipse whose short radius is `|cos(2π × phase)|` of the disc's, so the lit part of the equator is the illuminated fraction. The disc is turned by the bright limb angle minus the parallactic angle, as the observer sees it.
- **Markings:** the maria turn with the Moon's axis. Its tilt is the parallactic angle plus the angle between celestial north and the Moon's north pole at the Moon's place. The pole is taken as ecliptic north, which is at most 1.6° off, and libration is left out.
- The small discs of the coming nights show the phase with north up, or south up from the southern hemisphere.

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

### Listing full and special moons

- The lists of full and special moons, and the next full moon on Home and the Moon tab, start at the beginning of the local day. Before local noon, live mode starts them a day earlier. So a moon stays listed through the night after its local date, until noon, although its instant has passed. A pinned day starts at its own beginning.
- Once the instant has passed, live mode names it in the past: "Full at 01:28 today" or "Full at 20:28 yesterday" ("New at …" for a black moon), and the row "Next full moon" reads "Full moon".
- **Weather evening:** a full moon is scored at the 22:00 local nearest its instant, which is on the evening before when the moon is full before 10:00. When that hour is over, it is scored at 22:00 on its own date if that is still ahead, and otherwise has no weather score. The card names the date when the evening is not the full moon's own.

### The night of a full moon

The Moon counts as up while its upper limb is above the apparent horizon, matching the listed moonrise and moonset. Position readouts use the centre.

- A full moon belongs to the night that holds the 22:00 local nearest its instant, named by the date on which that night starts. The full moon of 24 December 2026, 01:28 UTC, belongs to the evening of the 23rd in New York.
- Home and the Moon tab say "Full moon tonight" or "Supermoon tonight" on that date, if the Moon is above the horizon at any time between its noon and the next. Far north a summer full moon can stay down, and then they name the phase as on any other day. Home names the time of moonrise instead while it is still ahead. Live, they keep saying so after midnight until the Moon sets, also when it only rises after midnight, and at the latest until noon. The moonrise is the one between the noon that starts the night and the next. The Moon tab gives the time of the exact full moon while it is ahead, with the weekday when that is another date.
- **Moonrise against sunset:** inside the Full Moon phase window, when the moonrise nearest sunset on that local day is within 60 minutes of it, show the difference in minutes ("Rises 35 min before sunset"). The Moon and the landscape can then be in the same light. Live, the line waits until the Moon of the night before has set.

## Special Moon Events

| Event | Rule |
|-------|------|
| **Supermoon** | Full moon with Meeus distance < 362,000 km. Mark `isSupermoon` on the full moon itself, too. |
| **Blue moon** | Second full moon in the same calendar month (location time zone) |
| **Black moon** | Second new moon in the same calendar month (location time zone) |

Sanity check (2024–2026): supermoons on 2024-08-19, 2024-09-18, 2024-10-17, 2024-11-15, 2025-10-07, 2025-11-05, 2025-12-04, 2026-11-24 and 2026-12-24.

### Home's sky calendar

The next full moon, meteor shower and comet, in the order of their nights. A full moon goes by the evening its night starts on, and a shower by the evening of the night nearest its peak. Live, that evening reads "Tonight", "Tomorrow night" or "Last night" against the night that counts now (see Tonight), otherwise its date. Once the night is over, the next full moon or shower takes its place.

## Weather Scoring

### Scoring presets

PhotoPro is the editable default. Its name and identifier are fixed and it cannot be deleted. **Reset to Original** restores the four original profiles documented below, including the three hour night window and independent sunset settings. Resetting PhotoPro leaves other presets and the active selection intact. Missing or invalid default rules fall back to the original rules.

Settings and Conditions open the same list of presets. A new preset copies the current PhotoPro rules. A duplicate copies its source. These copies are independent. Edits take effect only on save. Each preset has a stable identifier and a unique name of 1 to 40 characters after trimming, ignoring case for comparisons. Saving a new preset selects it unless the user switches off that option. Deleting the selected preset returns to the current PhotoPro default. Existing installs without a selection and invalid selections use PhotoPro.

The selected preset applies to all locations. It changes weather scores only. Astronomical positions, terrain, event eligibility, darkness thresholds, score labels, alert thresholds and the balance of astronomy and weather for alignments stay the same. Switching or editing the active rules recalculates the saved forecast immediately, including trends and the winning windows, and triggers widget and alert updates. A change does not require another weather request.

Each preset has separate rules for sunrise, sunset, night and clear sky (Events). With **Use sunrise settings** on, the sunset score uses all the sunrise weights, wind thresholds, high cloud target and rain penalty, including later edits. The time, weather and description still belong to sunset. Turning the option off restores the separate sunset rule. Older data without the option keeps it off. New presets and duplicates retain both rules and the choice from their source.

A rule uses the same factors as its PhotoPro counterpart, with these adjustments.

1. Each weight is a whole percentage from 0 to 100. When one moves, divide the remaining percentage among the others in their proportions at the start of the drag, equally if they were all zero. Round cumulative shares to whole points in display order, so the weights sum to 100.
2. The high cloud target for sunrise and sunset can be any whole percent from 0 to 100 instead of 55. The two points per percent slope stays the same.
3. Wind uses the chosen full and zero point speeds, in whole km/h from 0 to 100, with the full point speed strictly below the zero point speed. The gust rule is unchanged.
4. The rain penalty can be 0 to 40 percent per mm. Replace 0.32 in the rain factor by the selected penalty divided by 100. The 2.5 mm maximum still applies.
5. The cloud limit can be disabled for night and clear sky. The moonlight limit can be disabled independently for night. Disabled cloud limits start at 100 and disabled moonlight limits use a multiplier of 1. Enabled limits apply even with a zero weight for that factor.
6. The maximum length of a night window can be 1 to 6 consecutive hours. Ranking, the local evening and the physical darkness test stay the same.
7. For a changed rule, the summary identifies the largest single loss in points among the factors, the sky limit and rain. A loss below half a point counts as matching the preferences. An unchanged rule keeps its standard summary. The editor compares one fixed example hour against the original PhotoPro rules. It never uses that example as forecast data.
8. Sum whole component scores multiplied by their integer weights, then divide by 100. Round exact half points up, including at the alert threshold. Whenever clouds or moonlight set a ceiling below 100, include the sky limit in the breakdown for original and edited profiles.

### Sub-scores

| Sub-score | Formula | Notes |
|-----------|---------|-------|
| **Wind** | `100 - ((speed - ideal) / (max - ideal)) * 100`, clamped 0–100, with `speed = max(windSpeed, windGusts / 2.5)` | Ideal/max differ per profile. Gusts usually reach about twice the mean wind over land, so only unusual ones count |
| **High cloud** | `100 - abs(cloudCoverHigh - 55) * 2` | Best around ~55% high cloud for color |
| **Blocking cloud** | `100 - max(lowCloud, midCloud)` | Low/mid clouds block the sun |
| **Clear sky** | `100 - totalCloudCover` | |
| **Humidity** | `100 - ((humidity - 65) / (95 - 65)) * 100`, clamped 0–100 | Ideal ≤ 65%, max ≥ 95% |
| **Moon** | `100 - moonlight`, with `moonlight = moonIlluminationPercent × moonlightShare` | Illumination at the scored time (SunCalc fraction × 100). `moonlightShare = upperLimbAltitude / 10°`, clamped 0–1: 0 until moonrise and after moonset, 1 from 10° up |

Round each sub-score to a whole number. The night profile **always** includes the moon sub-score. If a caller doesn't pass the moonlight, compute it for the scored time. Never default it to 100. Without coordinates for the hour, the share is 1.

### Sky limit and rain

In the night and clear-sky profiles a weighted sum alone lets calm, dry air outvote a blocked or moonlit sky, so they also have a sky limit. The weights for a sunrise or sunset keep a blocked sky low by themselves, so their limit is 100. Rain and snow then reduce what is left:

**Total** = `min(weighted sum, sky limit) × rainFactor`, rounded

| Profile | Sky limit | Below Good when |
|---------|-------------|-----------------|
| Sunrise, sunset | None | Blocking cloud score ≤ 49 |
| Night | `min(100, 20 + 0.9 × clearSky) × (1 − 0.5 × moonlight / 100)` | Clear sky score ≤ 54, or moon score ≤ 38 |
| Clear sky | `30 + 0.7 × min(clearSky, allLayersClear)` | The lower of the two ≤ 56 |

- A blocking cloud warning or at least 1 mm of rain prevents a Good rating. The bright moonlight warning begins at a moon score below 50, which can still be Good through a moon score of 39.
- A full Moon high in a clear sky halves a night's score to 50. Excellent needs a moon score of at least 69.
- `rainFactor = 1 − 0.32 × min(precipitation, 2.5)`, with precipitation in mm for the hour. 0.2 mm leaves 94% of the score, 1 mm 68%, and 2.5 mm or more 20%.
- A missing gust or precipitation value changes nothing. Saved forecasts from before they were requested have neither.
- The limits are slopes: 1% more cloud, 0.1 km/h more wind or 1 km/h more gust, or 0.1 mm more rain costs at most 4 points.

### Sunrise and sunset profiles

Both use the same formula. Only the texts differ.

| Component | Weight | Thresholds |
|-----------|--------|------------|
| Blocking clouds | 60% | — |
| High clouds | 30% | Best at ~55% |
| Wind | 10% | Ideal ≤ 10 km/h, max ≥ 40 km/h |

**Weighted sum** = `0.6 × blockingCloud + 0.3 × highCloud + 0.1 × wind`

The sky decides. Wind makes a long lens harder to hold still but does not change the light, so it costs at most 10 points and no overcast evening beats a clear one for being calm. A calm sunset with 55% high cloud scores 100, a cloudless one 70, and one behind full low cloud at most 40.

### Weather at a moment

Every score uses the weather at its own time, not that of a whole hour near it: a sunrise, a sunset, an eclipse, a Moon alignment at its Sun event, and each hour of a night.

- Wind, clouds and humidity: linear between the forecast hours on either side, clouds and humidity rounded to whole percents.
- Gusts and precipitation: Open-Meteo gives the highest gust and the total of the hour **before** each time. Use the values at the first forecast hour after the moment, which cover the hour that contains it. For the night hour that starts at 01:00 they are those listed at 02:00.
- If one of the two hours is missing, use the closest forecast hour, and only within 2 hours.

### Night profile

A night is scored over its best hours in a row (see Daily photo score), with the mean of their wind, clouds, humidity, precipitation and moonlight, and their highest gust. The moonlight of an hour is the mean of its start and its end (or the end of the night), because a rising Moon can go from no light to all of it within the hour.

| Component | Weight | Thresholds |
|-----------|--------|------------|
| Clear sky | 40% | — |
| Wind | 30% | Ideal ≤ 8 km/h, max ≥ 12 km/h |
| Humidity | 15% | Ideal ≤ 65%, max ≥ 95% |
| Moon | 15% | — |

**Weighted sum** = `0.4 × clearSky + 0.3 × wind + 0.15 × humidity + 0.15 × moon`

### Clear-sky profile

Use this profile for solar eclipses at the local visible maximum, lunar eclipses at the best moment with the Moon up, Moon alignments at their Sun event, and full moons at the 22:00 local nearest the full moon (see Listing full and special moons). All cloud layers affect the score. Moon brightness is irrelevant.

| Component | Weight | Formula / thresholds |
|-----------|--------|----------------------|
| Clear sky | 50% | `100 − totalCloudCover` |
| All layers clear | 20% | `100 − max(lowCloud, midCloud, highCloud)` |
| Wind | 20% | Ideal ≤ 8 km/h, max ≥ 12 km/h |
| Humidity | 10% | Ideal ≤ 65%, max ≥ 95% |

**Weighted sum** = `0.5 × clearSky + 0.2 × allLayersClear + 0.2 × wind + 0.1 × humidity`

There is no moon sub-score. A cloudless, calm hour at ≤ 65% humidity scores 100. With 55% high cloud and nothing else it scores 62, where the sunset profile gives 100.

Summary, first match: 1 mm of rain or more → "Rain or snow may spoil the shoot"; clear sky or all layers clear below 55 → "Clouds may hide the view"; wind below 55 → "Wind may shake a long lens"; humidity below 50 → "Humidity may add haze"; 0.2 mm of rain or more → "Light rain or snow is possible"; clear sky below 80 → "Look for gaps in the clouds"; otherwise "Clear sky with light wind".

### Score labels

| Label | Threshold |
|-------|-----------|
| Excellent | ≥ 85 |
| Good | ≥ 70 |
| Fair | ≥ 50 |
| Poor | < 50 |

The summary names the main condition, not the numeric score, and never contradicts it. Every profile first warns about rain or snow from 1 mm.

- **Night:** warn about clouds when the clear sky score is below 55, then about "Bright moonlight" when the moon score is below 50. Next come warnings for wind scores below 55 and humidity scores below 50. Then mention light rain or snow from 0.2 mm, and gaps in the clouds for clear sky scores below 80.
- **Sunrise and sunset**, first match ("sunrise" for a sunrise). The points lost are `0.6 × (100 − blockingCloud)` to lower clouds, `0.3 × (100 − highCloud)` to the high clouds and `0.1 × (100 − wind)` to the wind.

  | Condition | Summary |
  |-----------|---------|
  | Blocking cloud score below 45 | Lower clouds may block sunset color |
  | 0.2 mm of rain or more | Light rain or snow is possible |
  | Wind score below 50 (over 25 km/h), and the wind costs the most points | Wind may shake a long lens |
  | High cloud score ≥ 75, blocking cloud score ≥ 70 and at most 30 points lost in all; or at most 15 points lost | Light wind and high clouds favor sunset color; without "Light wind and" when the wind score is below 70 (over 19 km/h) |
  | At most 15% high cloud and a blocking cloud score ≥ 85 | Clear sky with little sunset color |
  | Lower clouds cost at least as much as the high clouds | Lower clouds may hide some sunset color |
  | Less than 55% high cloud | Few high clouds to catch sunset color |
  | Otherwise | Dense high clouds may mute sunset color |

### Daily photo score

Each local date D in the forecast is scored from the **real sun times of D**, as computed by the Sun Times rules with the forecast's coordinates and the location time zone. Hours after midnight belong to the *previous* evening's night ("tonight").

| Profile | What is scored | When absent |
|---------|----------------------------------------|-------------|
| **Sunrise** | `sunrise(D)` itself (see Weather at a moment), until the morning golden hour ends or 60 min after it, whichever is first | No sunrise that day (polar) → no sunrise score |
| **Sunset** | `sunset(D)` itself, until `dusk(D)` or 60 min after it, whichever is first | No sunset that day (polar) → no sunset score |
| **Night** | The best forecast hours in a row, up to three, with `dusk(D) ≤ h < dawn(D + 1)` (civil twilight, sun at −6°) | `dusk(D)` absent: if the Sun at solar noon is below −6° (deep polar night), start at 18:00 D local; otherwise (white night) there are no night candidates. `dawn(D + 1)` absent: end at `sunrise(D + 1)`, or at 06:00 D+1 local when the Sun stays down |

- Night windows bound the search. Every candidate must also have geometric solar altitude ≤ −6° at the forecast instant. Omit the night option if none qualifies.
- **The best hours of a night** are up to three forecast hours in a row, so a single clear hour does not make a good night. Of all such stretches left, prefer in this order: the most hours at the darkest level (Sun at or below −18° if any hour left is, otherwise −12°, otherwise −6°), the longest, the highest score, the earliest. The time of the score is the start of the first hour. It lasts until the end of the last one, and at most until the night ends.
- For a repeated local time show the UTC offset at the exact forecast instant, including the spoken label, map preview and good light alert.
- Skip night hours that are already in the past (before the start of the forecast hour that contains the current time). The app works the scores out again when the next forecast hour starts and when a sunrise or sunset is over.
- Also evaluate the date *before* the first forecast date. That way the rest of tonight is scored when the forecast starts after midnight.
- Daily score = the highest of the three, and the earliest on a tie. Keep its time as the observation time and its profile. Also keep the best candidate for each available profile for comparison. Show the observation date whenever it differs from the evening date.
- A date with no remaining candidates is omitted.
- Home shows the next sunrise, sunset and night in the order they come, which can belong to different days. A pinned date keeps to its own.
- Week shows all three for each date. The best of the week is the highest daily score, and the earliest on a tie. The third day after today and later ones are marked as less certain.
- Show at most 7 days, in date order.

### The verdict on Home

- The verdict is the highest of the scores Home shows, and the earliest on a tie. From 50 up the headline names its label and its moment: "Good light for today's sunset", "Fair sky tonight". The line below it is the summary of that score.
- If the winning rule is customized, use "score" in place of "light" or "sky", since the user may have chosen to ignore clouds. Below 50 this applies if any of the displayed rules is customized.
- Below 50 the headline covers all of the scores shown: "Poor light today" while a sunrise or sunset is still to come today, "Poor light tonight and tomorrow" when the next one is tomorrow ("Poor light tomorrow" in a white night), "Poor sky tonight" when it is later than that, and "Poor light on this day" for a pinned date. While a sunrise or sunset is still to come today, the summary below is that of the better one of them, since the headline is about them.
- A night goes by the date on which it starts, so after midnight it is still "tonight". The night after it then goes by its weekday, on Home and in Week. A sunrise or sunset goes by its own date: far north in June, a sunset at 00:03 is "tomorrow's sunset" on the afternoon before.
- When the best daily score of the forecast is at least 10 points higher, Home links to it.

### Trend indicator

- Delta = the **next local day's best score for the same profile** minus this day's. Omit the trend if that day has no score for the profile, or for a night if the forecast ends before the night does. The forecast's eighth day gives the seventh row a sunrise and a sunset trend. Its night is cut off at midnight, so the seventh night has none.
- Delta ≥ +10 → `↗ improving`. Delta ≤ −10 → `↘ getting worse`. Otherwise `→ steady`.

### Opportunity ranking (combined score)

- Astronomy score = `0.6 × azimuthAlignment + 0.4 × timingAlignment`
  - azimuthAlignment = `100 − (azimuthDiff / 30) × 100`, clamped
  - timingAlignment = `100 − (timeDiffMinutes / 30) × 100`, clamped
- Combined score = `0.5 × astronomy + 0.5 × weather` (astronomy only if no forecast covers the event)
- Weather for an opportunity = the clear-sky profile at the Sun event time, because the Moon has to be seen through the clouds that would color a sunset. Label a score without weather as astronomy only.
- Event weather follows Weather at a moment: opportunities at the Sun event, and eclipses at the local best moment (see Eclipse Visibility). Without a forecast hour within 2 hours the event has no weather score. Full moons are scored at the 22:00 local nearest them (see Listing full and special moons), and meteor showers and comets at the nearest dark hour within 12 hours of the peak (see Meteor Showers and Comets).

## Proximity Finder (Moon/Sun Photo Opportunities)

Detects moon and sun rise/set events that happen close together in time, with the moon in a photogenic position.

### Thresholds

| Parameter | Value |
|-----------|-------|
| Max time difference | 30 minutes |
| Max azimuth deviation | 30 degrees |
| Min moon illumination | 5% |

### Logic

1. For each local day D in the scan range, pair every moonrise and moonset of D (moon times for the local day) with the sunrise and sunset of the Sun-times days D − 1, D and D + 1 (each from `getTimes` at local noon):
   - (moonrise, sunrise)
   - (moonrise, sunset)
   - (moonset, sunrise)
   - (moonset, sunset)

   Around midsummer at high latitudes, sunset falls near local midnight. A moonrise just after midnight then pairs with the sunset of the previous Sun-times day, which can fall either side of midnight. Examples: Reykjavik on 27 June 2029 (moonrise 23:58, sunset 00:01 on 28 June, from 27 June's Sun times) and Fairbanks on 17 July 2027 (sunset 23:52, moonrise 00:13 on 18 July).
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

- The annual scan is keyed by the exact latitude and longitude, time zone and local day. It covers 365 days from the selected day and also the day before, so an alignment that straddles midnight is still found after midnight. The 30-second clock update never starts a scan.
- A pinned day lists alignments whose earlier event is at or after the start of that day.
- Live mode keeps an alignment until 15 minutes after its later event, so it stays listed while it happens.
- Until the scan for a new local day finishes, show the most recent finished scan for the same exact coordinates and time zone, filtered by the new start. Use it only if that scan starts on or before the new day and at most 7 days before it. An older scan covers too little of the year after the new day, so the list waits for its own scan instead of reporting no alignments.
- A pair can straddle local midnight. The card carries the date of the earlier event, and a time on another local day shows its own date under it. "Plan on map" opens the planner on the Moon event's day, at that event.

## Countdown (Next Photography Event)

### Considered events

**Sun:** Blue hour AM, Sunrise, Golden hour AM, Golden hour PM, Sunset, Blue hour PM (absent events skipped).
**Moon:** Moonrise, Moonset.
**Meteors:** Peak intensity showers (ZHR ≥ 50) within 30 days. Showers whose peak night does not get dark here are skipped (see Meteor Showers).

### Logic

1. Collect all candidate event times for today and tomorrow (location-local days), plus yesterday's Sun events. At high latitudes an evening event of yesterday's Sun times can fall after local midnight, e.g. Reykjavik's sunset at 00:04 on 22 June 2026 belongs to 21 June.
2. Filter for future events only (`time > now`).
3. Sort chronologically.
4. Return the nearest event with `secondsUntil`.
5. Updates every 30 seconds.
6. Home shows the time left by calendar day in the location time zone: "In 5h 12m" today, "Tomorrow, in 9h 3m", then whole days ("Dec 14, in 23 days").

## Alerts

The app plans local notifications and iOS sends them. Every plan replaces the one before, so a worse forecast takes back an alert not sent yet. Plan again when the app opens, when the place, a setting or the forecast changes, and when iOS runs the app in the background (asked for every 3 hours with the good light alerts on, otherwise once a week, at a time iOS chooses). iOS keeps at most 64 waiting alerts of an app.

- When two plans overlap, a late result cannot overwrite the delivery history of a newer accepted plan. A cancelled replacement keeps the previous plan until iOS changes the pending alerts.
- The app, alerts and widgets prefer a zone verified at the coordinates, then the forecast’s zone for the pin, then a previous forecast or provisional nearby zone. A new forecast can replace a provisional zone in the same refresh.
- Background refresh loads forecasts for selected saved places while a current pin lookup runs. Check the latest lookup after loading. If no zone is available, wait up to two more seconds for a pending lookup. Refresh independent saved places even if the lookup fails. Keep enabled calendar reminders for the same pin, remove obsolete reminders even when no saved places are watched, and avoid new current reminders in the phone’s time zone.
- Notifications, Live Activities and widgets show an unnamed place as “Selected location” or “Current location”. Keep generated coordinate labels inside the app, including those saved by earlier versions. A notification retains the destination independently of the visible label.
- Do not hand iOS an alert more than 1 minute past its time. Only one that iOS has taken counts as sent.
- After a golden hour or rare event alert was sent, leave out the same one planned less than 30 minutes later, as after a small move of the place.
- A tapped alert opens the exact pin it names, even if a nearby pin shares its forecast. An alert for a saved place switches off GPS even when the last fix is identical. A removed place uses the coordinates in the alert. For a current location alert with GPS on, a position less than 20 km from it stays. Sunrise and sunset scores open the Sun track on the map. A night score opens the Moon track at the start of the selected window. A meteor alert opens the Night tab, on the day of its evening once that is past. Remember the evening’s time zone for this decision even when it came from the forecast.

### Good light

1. Take the daily photo scores of the current place and of each saved place the user chose, with their sunrise, sunset and night windows. Leave the sunrises out when the user turned them off.
2. Keep the windows with at least the lowest score chosen (80 at first, 50 to 95).
3. For each evening keep only the best sunset or night of all places, the earlier one on a tie, and for each morning the best sunrise. Never send a second alert for the same evening or morning.
4. A sunrise or sunset counts from the start of its golden hour, or from the event itself when there is none; the text then gives the time of the sunrise or sunset. A night counts from the first of its best hours.
5. Send it 3 hours before. For a night, no later than 20:00 on its evening. For a sunrise, no later than 20:00 on the evening before.
6. Do not plan an alert whose forecast would be more than 24 hours old when it is sent.
7. When a background refresh finds good light after its time has passed, send the alert at once if at least 1 hour is left (for a night or a sunrise, until 21:00). With the app open the score is already on screen, so send nothing.
8. Load the forecasts that are more than 3 hours old first, at most 4 at once and for at most 20 seconds. Before loading, plan with the saved ones, so that an alert that was just switched off does not come meanwhile. When loading ends, use the newest forecast for each place, including forecasts saved while waiting. A superseded plan discards its downloads.
9. Take a sent alert out of Notification Center 6 hours after the moment it was for, at the next plan.

### Rare events

For the current place, over the next 12 months, at most the next 30 alerts. Each event is announced at 10:00 on the day before and again 1 hour before it starts. A meteor shower or supermoon belongs to the evening of its night, also when it starts after midnight.

| Event | Included | Starts at |
|---|---|---|
| Eclipse | Visible here and not penumbral only | Its first visible phase |
| Meteor shower | ZHR ≥ 50 and a usable dark sky on the night nearest the peak | Use nautical dusk, then civil dusk. With neither, use the true peak and its local date only if solar noon is below −6°, otherwise skip the alert. |
| Supermoon | See Special Moon Events | The moonrise of its night, from noon to noon (see The night of a full moon). No alert when there is none, far north |

### Golden hour

30 minutes before the evening golden hour of each of the next 30 days, at the current place, and of yesterday's when that starts after midnight. Days without one are skipped.

## Golden hour countdown

A Live Activity on the Lock Screen and in the Dynamic Island, for the current place. It is off until the user turns it on, needs no notification permission, and has a separate switch for the mornings.

1. Plan the evening golden hours of today and the next 2 days, and the morning ones if chosen. Include one of yesterday's that still runs after midnight. Skip golden hours without a start or an end.
2. Show each from 1 hour before its start, or at once when that has passed. iOS plays its alert then.
3. Count down to the start, then to the end. The bar runs from 1 hour before to the end, with the golden hour as its brighter part.
4. iOS draws it again only when its content goes stale: at the start of the golden hour, and at the end if the app ran in between.
5. Plan again when the app opens and when the place or a setting changes. If refreshes overlap, finish any removal already in progress before applying the latest plan. iOS accepts new ones only while the app is open. Starts less than 1 minute apart count as the same one, so a small move of the GPS position changes nothing. Until a new place's time zone is known, keep those already planned.
   - In the background, and while the new place's name is still being looked up, a planned one stays when it starts less than 5 minutes from that of the new place: an old name is better than no countdown.
   - Plan the new one before removing the one it replaces. If iOS refuses it because there are too many, remove the old one first and try again.
6. Remove one that is over when the app opens or iOS runs it in the background, which the app asks for at the end of the golden hour. Until then a finished one can stay on screen.
7. One that the user swiped away does not come back, unless the countdown is turned off and on. One that made way for another place comes back when its place is shown again. If a location change is interrupted, keep the start times of the countdowns that remain on the phone so a later swipe still counts.

## Widgets

- Show the place the app showed last. The app hands it over with its forecast and a copy of the active scoring rules, including edits to PhotoPro. Widget data with missing or unreadable rules uses the original PhotoPro rules and keeps the place. The preset names and library stay in the app. A widget loads a forecast itself, before it draws, when that one is more than 3 hours old. The app and its alerts adopt a newer forecast from the widget even if their own forecast is fresh. A background refresh hands its forecast to the widget.
- The Lock Screen shows the next golden hour, or the one running. A window that runs all day or through the night counts with its own start and end (see Photographer hours): "Golden hour now, until 16:21" at Reykjavik on 21 December 2026. When it never ends, say "Golden hour all day". If an evening +6° descent has no −4° exit, pair it with the next +6° ascent less than 24 hours later, even when that morning had a −4° crossing.
- The changes of light are those of the Home timeline, today's and then tomorrow's.
- The sunset and night scores are the daily photo scores of today's evening, or of last evening until its night ends. The sunrise score is that of the next sunrise, today or tomorrow. The best score is the highest of the three, the sunset and then the night on a tie. Show none from a forecast more than 24 hours old.
- Draw again at each change of light, when a golden hour ends, at each of the next 12 hours and as soon as the forecast is over 24 hours old.

## Visibility Rating (Altitude-Based)

The rating is used for meteor-shower radiants, at their highest altitude in the dark (see Meteor Showers). Comets use only the max-altitude formula, as a ≥ 10° cut-off (see Comets). Eclipses do not use it (see Eclipse Visibility).

**Max altitude** = `90 - abs(userLatitude - objectDeclination)`

| Rating | Altitude threshold |
|--------|-------------------|
| Excellent | ≥ 45° |
| Good | ≥ 25° |
| Poor | ≥ 10° |
| Not visible | < 10° |

## Tonight

- **The night** runs from the sunset of the chosen local day to the next sunrise. While the Sun stays below the horizon it runs from noon to noon. When the Sun does not set there is no night to show. Live, last evening's night counts until civil dawn, when its scored hours end on Home and in Week too: until sunrise in a white night, and until 06:00 when the Sun stays below −6° all day.
- **Fully dark** is the time with the Sun at or below −18°. **Dark without the Moon** is the part of it with the Moon below the horizon (see Light bands). Less than 15 minutes of either counts as none in the headline.
- **Clouds** are the total cloud cover of each forecast hour of the night. The highlighted hours are those the night score uses. A night with a forecast but no score says why: it is too bright (no whole hour with the Sun below −6°), over, almost over, past its scored hours (in a polar night they end at 06:00), or too far ahead (scores cover seven nights).
- **Headline:** the original rule gives "Good night for stars". A custom rule may ignore clouds or moonlight, so it gives "Good night score". From 50 up, when the sky does not get fully dark, the two versions read "Good weather, bright sky" and "Good score, bright sky". Twilight is outside the weather score.
- **Moonless dark sky** lists the dark hours without the Moon for this night and the 13 after it. It needs no forecast.

## Milky Way Core

When the bright core of the Milky Way can be photographed from a place: high enough, clear of the real skyline, in a dark sky and without moonlight.

### Position of the core

1. Start from Sagittarius A*: right ascension 266.4168°, declination −29.0078° (J2000.0).
2. Precess it to the date with the angles ζ, z and θ (Meeus 21.2 to 21.4). It moves about 0.014° a year.
3. Take the mean sidereal time at Greenwich (Meeus 12.4) and the hour angle, then the altitude and azimuth.
4. Add refraction (Meeus 16.4) above −1°.

Nutation and aberration are left out: together they are at most about 0.01°.

### The window of a night

A night runs from local noon to local noon and is named after its evening. Check it every 5 minutes. The core can be photographed while all of these hold:

| Condition | Rule |
|---|---|
| High enough | Apparent altitude ≥ 5° |
| Dark | Sun at or below −18°. When it stays there less than 1 hour that night, at or below −12°, and say "in twilight" |
| Clear of the skyline | Above the terrain skyline at its azimuth, measured from the level-ground horizon (see First and last light). A level horizon until the terrain is loaded |
| No moonlight | `illumination % × moonlightShare ≤ 20` (see Sub-scores for the share) |

- The window is the longest unbroken stretch, if it lasts at least 30 minutes, with its ends to within 10 seconds. Without one, drop the moonlight rule and say "with moonlight".
- The best view is when the core stands highest inside the window: on the meridian, or at one of its ends.
- Say what starts and ends the window: the core's altitude, the Sun, the skyline or the Moon. Describe a change at the moonlight threshold as moonlight fading or becoming too bright. Moonrise and moonset are separate horizon crossings.
- In live mode keep last night's window until it ends.

Without a window give the reason, first match: the core never gets 5° up at this latitude; the Sun does not get 12° down; the skyline hides the core while it is high and dark; or it is not up long enough in the dark.

### The nights ahead

List the next 3 periods of consecutive nights with a window without moonlight, searching up to 366 nights. Show the longest window of each. When tonight has none, feature the longest window of the first period.

The night score at the best view comes from the night profile, within the forecast.

## Meteor Showers

### Dates

- Peak and activity dates come from the solar longitudes (J2000.0, see Solar Longitude) in `meteor-showers.json`.
- A list covers calendar months from its start and holds the next peak of each shower once.
- Compute each shower for years **Y − 1, Y and Y + 1**, where Y is the reference date's year in the location time zone. Showers that cross New Year (Quadrantids) are then found in early January.
- `isActive` is relative to the reference date, not the wall clock.
- The Night tab and Home's sky calendar keep a shower until **12 hours after its peak**, the end of the forecast window below. The countdown only targets peaks that are still ahead.
- Peak label, in the location time zone: in live mode a peak less than 24 hours ahead shows a countdown and the local time ("Peak in 4h 0m, at 02:00"). Otherwise use calendar days: "Peak at …" the same day, "Peak tomorrow at …" (live) or "Peak in 1 day" (pinned date), and "Peak in N days". After the peak: "Peaked at …".
- The Night tab dates a shower by the night nearest its peak, e.g. "Aug 12–13" for a peak at 04:09 on Aug 13. That night is the one around the mean solar midnight (from the longitude) nearest the peak. Its two dates are the local dates 6 hours before and after that midnight. If that night does not get dark, use the peak's date.

### ZHR star ratings

| Stars | ZHR threshold |
|-------|---------------|
| ★★★ | ≥ 100 |
| ★★ | ≥ 40 |
| ★ | < 40 |

### Visibility

Rate a shower by the highest altitude its radiant reaches **in the dark** in the night around the peak, and show the rating under that altitude.

1. Take the Sun's right ascension and declination δ☉ at the peak. The night is dark while the Sun's hour angle is at least `H₀` from noon, with `cos H₀ = (sin(−12°) − sin φ sin δ☉) / (cos φ cos δ☉)`.
2. The radiant is highest when the Sun's hour angle is `RA(radiant) − RA(Sun)`. If that is in the dark part of the night, use the max altitude above. Otherwise use the radiant's altitude at dusk or dawn, whichever is nearer in hour angle.
3. If the Sun does not go below −12°, repeat with −6° and show "Twilight all night, only bright meteors show" instead of the rating.
4. If the Sun does not go below −6° either, the peak has no usable darkness. Meteors keeps the shower with an explanation and omits the forecast. Tonight, Home, the countdown and alerts skip it. Tonight and Meteors feature the same next visible shower. Earlier bright peaks remain available in the list. When none are visible, Meteors explains the earliest one.

Showers whose radiant stays below 10°, in the dark or at any time, are not listed. When the peak estimate of the Sun’s minimum altitude is within 0.5° of −6° or −12°, repeat the visibility calculation with the Sun at the lower transit of the nearest night. Use the observing longitude and local calendar to identify this transit, so a short twilight that begins after midnight still counts.

For a meteor forecast, use the nearest remaining hour within 12 hours of the peak during the active period when the local Sun is at or below −6°. Show the actual forecast date and time. Omit the score if there is no such hour.

## Comets

### Magnitude ratings

| Rating | Magnitude |
|--------|-----------|
| Spectacular (very bright) | ≤ 0 |
| Naked eye visible | ≤ 2 |
| Naked eye in a dark sky | ≤ 5 |
| Visible with binoculars | ≤ 9 |
| Requires telescope | > 9 |

### Visibility rules

1. Hemisphere check: northern-only comets not visible from southern latitudes and vice versa.
2. Minimum latitude check (if defined).
3. Declination range check: average declination must yield max altitude ≥ 10°.
4. Darkness check: at the nominal peak the Sun must go below −12° at solar midnight, `|φ + δ☉| − 90° ≤ −12°`.

A comet that northern and southern observers see at different times has one entry per hemisphere, each with its own `id`, window and peak (Encke in 2027, C/2026 C1 in 2028).

### Weather and data coverage

- A comet's `peakDate` is a nominal instant that can be daytime locally. Score the **night profile** at the forecast hour nearest the peak within 12 hours of it, not before the current hour, with the local Sun at or below −6°. Show that hour's date and time. Omit the score if there is no such hour.
- A comet is listed while it is active or upcoming. From the local day after its nominal peak, Home's sky calendar labels it "Peaked …" with that date. The bundled list covers through the end of the last comet's peak window (`peakEnd`); the empty state names that date.
- The observing windows are planning estimates. Magnitudes come from Jonathan Shanklin's comet prospects for [2027](https://people.ast.cam.ac.uk/~jds/preds27.pdf) and [2028](https://people.ast.cam.ac.uk/~jds/preds28.pdf) (Cambridge), either the listed peak or `m = H1 + 5 log₁₀ Δ + K1 log₁₀ r` with their H1 and K1 on the nominal peak date. The distances Δ and r and the declinations come from [JPL Horizons](https://ssd.jpl.nasa.gov/horizons/) in December 2026 (latest apparition with `DES=<designation>;CAP;`, centre `500@399`). Do not use the Horizons total magnitude: it is about 5 magnitudes fainter for 104P and 4 for 22P.
- The nominal peak is the brightest date in the window. For the windows that open or close in the Sun's glare (both Encke entries, 96P, and C/2026 C1 in the north) it is a date that weighs brightness against altitude in the dark. Declination bounds are approximate. Comet brightness can change substantially.
- Check every peak against its observing window before archiving and warn when fewer than 90 days remain.

## Eclipse Visibility

- **Solar eclipses.** Eclipse Predictions by Fred Espenak, NASA's GSFC. Each event stores the polynomial [Besselian elements](https://eclipse.gsfc.nasa.gov/SEbeselm/SEbeselm2001/SE2028Jan26Abeselm.html) for its date. The reference epoch in UTC is the table hour in terrestrial time minus the tabulated ΔT in seconds. Use hours from that epoch as the polynomial argument.
- Project the observer onto the fundamental plane using reduced latitude, Earth axis ratio 0.99664719 and hour angle `μ + east longitude − ΔT / 239.346` in degrees. Correct the cone radii by subtracting `ζ tan f` for the two cones. The distance from the projected observer to the shadow axis is `r`.
- Find daylight segments over the six table hours with a five minute grid and bisection at −0.833°. Minimise `r` over each segment. Outside the corrected penumbral radius L1 there is no overlap. For `r < |L2|`, negative L2 gives totality and positive L2 gives annularity. Other overlap is partial. Flag locations within 0.001 equatorial Earth radii of the central path limit.
- **Coverage** uses the intersection area of two discs with radii `(L1 + L2) / 2` and `(L1 − L2) / 2`, divided by the solar disc area. The UI gives estimates over a level horizon. Visibility starts and ends at overlap or the local horizon, whichever limits the interval. Only the outer contacts may extend up to 30 minutes beyond the table, as occurs in Madeira in January 2028.
- **Lunar eclipses:** each event stores NASA's durations of the partial phase (totality included) and the total phase, in minutes. Centre each phase on greatest eclipse. A partial or total eclipse is visible here if the Moon is up during some of its partial phase; its penumbral phases don't count. A penumbral eclipse uses its whole duration.
- Find when the Moon's upper limb is above the horizon in that span with a five minute grid and bisection. Visibility score = percentage of the span with the Moon up, shown as "Moon above the horizon for N% of the partial phase", "… of the partial and total phases" or "… of the eclipse". Region boxes aren't used for lunar eclipses.
- The local best moment is the visible one nearest greatest eclipse: greatest eclipse itself, moonrise or moonset. The card names the phase seen at that moment, so a total eclipse whose totality is below the horizon is "Partial lunar eclipse here". Show the partial and total phase times of the eclipse as well.
- **Shallow penumbral eclipses:** a penumbral eclipse with magnitude below 0.6 is flagged as too slight to notice with the eye.
- **Local times.** Cards, weather and map previews share the estimated visible peak (solar) or the local best moment (lunar) in the selected zone. An event that is not visible here gives the global peak in the worldwide list, with no weather score.
- **Global facts:** duration and magnitude describe the whole eclipse. The duration of a lunar eclipse includes its penumbral phases. For a total, annular or hybrid solar eclipse the duration is the maximum on the centre line; for a partial solar eclipse it is the span worldwide.
- **Listing:** a lunar eclipse stays listed until `date + duration / 2`. The local solar list uses the end of visibility at the pin. The worldwide list keeps solar eclipses for at least 3 hours after greatest eclipse and through the local end if later.
- **Data coverage:** the bundled data ends with the last eclipse in each file (currently 2031). When the chosen range reaches past it, the list says the data covers through that date, and the empty state says so instead of suggesting a longer range.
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
  - Request `timezone=auto` and `timeformat=unixtime`. Hourly `time` values are then Unix times from local midnight on, and `timezone` gives the location's IANA zone.
  - The values are those of whole hours in UTC. Where the zone's offset is not a whole number of hours, the times sent are up to 45 minutes off. Add the remainder of `utc_offset_seconds` divided by 3600, with the sign of the offset, to each time that is not a whole hour in UTC: +30 min in India, +45 min in Nepal, −30 min in Newfoundland. Forecast hours there start at half past or a quarter to the local hour.
  - Never parse offset-less local timestamps as device time.
  - Request `forecast_days=8`, which starts at the location's local today. The list shows 7 days; the eighth completes the last night. If you send explicit `start_date` / `end_date` instead, they must be location-local dates formatted with a fixed Gregorian / POSIX locale.
  - Send `latitude` and `longitude` rounded to 2 decimals, about 1 km, so the exact spot stays on the device. The forecast keeps the requested coordinates.
  - An hour needs wind, the four cloud covers and humidity. `precipitation` and `wind_gusts_10m` are optional.
  - Link to Open-Meteo wherever its data is shown and say that PhotoPro calculates the scores: under the Home tiles, on Week and Conditions, and in the breakdown behind each event score.
- **Requests:** a dedicated session with a 15 s request timeout.
  - Make up to 3 attempts, 0.5 s and 1 s apart. Retry only a timed-out, lost or refused connection and HTTP 408 or 5xx. Any other failure, such as being offline or HTTP 404, fails at once.
  - Honour `Retry-After` (seconds or an HTTP date) by waiting at least that long before the next attempt, and retry a 429 only when it carries one. A `Retry-After` above 10 s fails at once.
  - A body that cannot be decoded, or that has no complete hour, means no forecast ("Weather forecast is unavailable").
- **Cache:** UserDefaults, 3-hour TTL.
  - Key = the **requested** coordinates rounded to 3 decimals. Open-Meteo snaps responses to its grid, so the coordinates it returns never match.
  - Keep every forecast of the last 24 hours, and older ones only among the 20 most recent. The alerts share this cache, so a place is loaded once, and one they loaded in the background shows as soon as the app opens.
  - After a clock correction, ignore forecasts with a retrieval time in the future. A valid forecast can replace one immediately in the app or widget. Good light alerts check the forecast age both when planning and at the scheduled delivery time.
  - A location without an entry borrows the nearest saved forecast within 5 km that still has hours ahead. A borrowed forecast always counts as stale, says how far away its spot is, and is replaced as soon as a live one arrives. Its time zone is not used for the new location.
- **Refetch** whenever the current location changes. Ignore responses for a location that is no longer current. Every successful refresh resets the next check to account for the new forecast's expiry and the end of each shooting window.
- **Connection back:** when the network returns while the app is active, run the automatic check 2 s later, and not within 30 s of the last request. It joins a request already in progress.
- **Saved weather:** show the retrieval date and time in the location zone when stale or after a failed refresh, including on event scores and their breakdowns.
- **Failed refresh:** with a cached forecast, warn that it is shown instead of live weather. The next automatic check clears the warning if the cache is still fresh; a new fetch also clears it. After a failed automatic fetch the next check comes within 30 minutes. A failed manual refresh does not reschedule the check already waiting, which comes when the scores change or the cache expires, at most an hour later.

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
