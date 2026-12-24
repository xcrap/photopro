# PhotoPro for iPhone

PhotoPro helps photographers plan shoots around light, weather and celestial events. It uses Swift 6, SwiftUI and MapKit on iOS 26 or later.

## Using PhotoPro

1. **Home** shows the next event over the Sun's path for the day, then whether the coming light is worth going out for, why, and when it gets better. The next sunrise, sunset and night scores and a light timeline follow. Tap the next event or a light event to see it on the map. Expand the Moon row for rise, set and full moon times.
2. **Week** shows the sunrise, sunset and night scores of every day side by side, with the best of the week on top. Tap a score for conditions, trends and a map preview. Overnight windows show the actual date of the shoot.
3. **Sun** shows remaining daylight or time to sunrise, golden and blue hours, twilight, terrain clearance and solar eclipses. On a cliff or a steep slope, choose whether you stand at the top or the bottom.
4. **Moon** shows the Moon as it stands in the sky, its next rise and set with their directions, the coming nights, position, alignments, full moons, lunar eclipses and special events. Each alignment lists the Moon's bearing, both times and the available scores.
5. **Night** opens on tonight: clouds hour by hour, darkness and moonlight, and the moonless dark hours of the next two weeks. The other sections show when the Milky Way core clears your skyline in a dark sky without moonlight, meteor showers and comets.

Open the gear on Home or the location control on the other tabs to change places or select a saved spot. Tap a forecast tile on Home to open its details. Tap the score in the details to see how it was calculated.

Open **Scoring Presets** in Settings or Conditions. Tap the menu next to **PhotoPro** and choose **Edit** to change the default. **Reset to Original** restores all four profiles and unlinks sunset from sunrise. Other presets keep their settings.

New presets start with your current PhotoPro settings. You can also duplicate any preset. Adjust sunrise, sunset, night and event scores separately and compare the example with the original PhotoPro score. In Sunset, turn on **Use sunrise settings** to keep both in sync. Switch it off to restore your separate sunset settings. Your active preset applies across all locations, widgets and good light alerts.

Choose a date in any tab to plan a shoot. Today follows the clock. A selected date stays fixed across tabs and changes of location. Open the map from an event to preview the sky at that instant. The time slider shows the light of the day, so you can drag straight to golden hour. Going back keeps the original date unless you explicitly change the date on the map.

**Alerts** are in Settings and off until you turn them on. They announce a sunset or night with a good score about 3 hours before, a good sunrise the evening before, eclipses, meteor peaks and supermoons the day before and an hour before, and the evening golden hour if you like. Tap one to open its moment on the map. iOS decides when the app may load a forecast in the background, so a weather alert can be missed.

**The golden hour countdown** shows on the Lock Screen and in the Dynamic Island from an hour before golden hour until it ends. Turn it on under the light timeline on Home, or in Settings > Alerts, where you can add the mornings. The app plans it up to 3 days ahead each time you open it. iOS may leave a finished one on screen for a while; swipe it away.

**Widgets** come in small and medium for the Home Screen, with the next changes of light and the scores, and in two shapes for the Lock Screen: a golden hour countdown and the best score.

## Algorithms

[`ALGORITHM.md`](ALGORITHM.md) defines the prediction and scoring rules.

- Weather photo scoring (sunrise, sunset and night profiles, thresholds, weights)
- Milky Way core windows over the real skyline
- Proximity finder (moon/sun alignment detection)
- Next event countdown, alerts, golden hour countdown and widgets
- Full moon detection, special events (supermoon, blue moon, black moon)
- Visibility ratings (altitude-based)
- Meteor shower and comet scoring
- Eclipse visibility

## Data sources

Astronomical positions use the local SunCalc fork and a Meeus chapter 47 lunar ephemeris. The app bundles eclipse, meteor and comet catalogs. Solar eclipse times, type and coverage use local circumstances calculated from [NASA Besselian elements](https://eclipse.gsfc.nasa.gov/SEbeselm/SEbeselm2001/SE2028Jan26Abeselm.html). Eclipse Predictions by Fred Espenak, NASA's GSFC. Comet positions come from [JPL Horizons](https://ssd.jpl.nasa.gov/horizons/) and magnitudes from [Jonathan Shanklin's comet prospects](https://people.ast.cam.ac.uk/~jds/). [Open-Meteo](https://open-meteo.com/) supplies forecasts and a fallback time zone. The skyline uses Mapzen Terrarium elevation tiles, downloaded from [Terrain Tiles on AWS](https://registry.opendata.aws/terrain-tiles/). MapKit supplies the maps, place search, place names and time zones. Estimates omit trees and buildings. Missing terrain is flagged and can be retried.

[`PRIVACY.md`](PRIVACY.md) lists what each service receives. The free Open-Meteo API is for non-commercial use only, which rules out ads, subscriptions and paid versions without one of its API plans.

## Development

Open [PhotoPro.xcodeproj](ios/PhotoPro/PhotoPro.xcodeproj) in Xcode 26 or later, select the PhotoPro scheme and run it on an iPhone with iOS 26 or later. Use Product > Test on an iPhone simulator to run the unit and UI tests. The UI tests set their own location and forecast. One of them checks the live forecast and is skipped when offline.

From the repository root, `./ios/scripts/test.sh` runs the astronomy package tests and the unit tests. For the package alone, use `swift test --package-path ios/SunCalc`.

### TestFlight updates

Commit everything, then run `./ios/scripts/testflight.sh` from the repository root on
this Mac. It stops if there are uncommitted changes or if a SunCalc or unit test fails.
Then it archives the iOS app and uploads an internal TestFlight build using the local
Apple Distribution certificate. Xcode manages the uploaded build number. After the
upload the script tags the commit in this clone, for example `testflight/1.0-6`, and
does not push the tag. No connected iPhone or open Xcode window is needed; the Mac
still needs Xcode, an iPhone simulator, its signed-in Apple account, and the
distribution certificate in the keychain.

After Apple finishes processing, the Personal Testing group receives the build.
On iPhone, open PhotoPro in TestFlight and enable Automatic Updates. Each build
expires after 90 days, so upload a fresh build before then.

The release script validates comet windows and warns when fewer than 90 days of coverage remain.
Release artifacts are saved in the ignored `ios/build/TestFlight/` directory.
Cloud signing is not used because this team's accented name triggered invalid
signatures in Xcode Cloud; see [Apple's signing discussion](https://developer.apple.com/forums/thread/843700).

## License

[MIT](LICENSE). The SunCalc package has [its own notices](ios/SunCalc/LICENSE).
