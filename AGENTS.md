# PhotoPro for iOS

`CLAUDE.md` is a symlink to this file.

PhotoPro is a native iPhone app for iOS 26+ using Swift 6 and SwiftUI. Read
[`ios/AGENTS.md`](ios/AGENTS.md) for conventions and build instructions.

## Structure

1. `ios/PhotoPro/PhotoPro/` contains the application and `ios/PhotoPro/PhotoProWidgets/` its widgets.
2. `ios/SunCalc/` contains the local SunCalc package and tests.
3. `ALGORITHM.md` defines astronomy, terrain and scoring behavior.

## Algorithm consistency

Keep `ALGORITHM.md` and the Swift implementation in sync. For prediction changes
check `Lib/Astronomy/`, `Lib/Terrain/`, `Lib/Weather/`, `Lib/Alerts/` and the local SunCalc
package as appropriate. Verify calendar boundaries in the location's time zone.
