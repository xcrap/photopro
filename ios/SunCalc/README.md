# SunCalc

Swift package to calculate the Sun and Moon positions


# Description

SunCalc is a Swift package to calculate the sun position, sunlight phases (times for sunrise, sunset, dusk, etc.), moon position and lunar phase for the given location and time.

Most calculations are based on the formulas given in the excellent Astronomy Answers articles
about [position of the sun](http://aa.quae.nl/en/reken/zonpositie.html)
and [the planets](http://aa.quae.nl/en/reken/hemelpositie.html).
You can read about different twilight phases calculated by SunCalc
in the [Twilight article on Wikipedia](http://en.wikipedia.org/wiki/Twilight).


# Usage


```swift
// get today's sunlight times for London

let date = Date()

let sunCalc = SunCalc.getTimes(date: date, latitude: 51.5, longitude: -0.1)
if let sunrise = sunCalc.sunrise {
	debugPrint("sunrise: \(sunrise.formatted())")
}

if let sunset = sunCalc.sunset {
	debugPrint("sunset: \(sunset.formatted())")
}

let sunPos = SunCalc.getSunPosition(timeAndDate: date, latitude: 51.5, longitude: -0.1)
let bearing = (sunPos.azimuth * 180 / Double.pi + 180).truncatingRemainder(dividingBy: 360)
debugPrint("bearing: \(bearing)")
```

# Reference

## Sunlight times

```swift
SunCalc.getTimes(date: localNoon, latitude: latitude, longitude: longitude)
```

Each crossing is optional. For example, sunrise can be absent at high latitudes.

In this fork every time is solved on the position that `getSunPosition` returns: solar noon and `nadir` are
the upper transit and the lower transit before it, and each altitude's two times are found by bisection
between the lower transits and solar noon. Usually an altitude has both its times or neither. It has only one
on the solar day when a spell without that crossing begins or ends, such as the midnight sun: the morning
time needs the Sun below the altitude at the lower transit before noon, the evening time at the one after it.

| Property        | Description                                                              |
| --------------- | ------------------------------------------------------------------------ |
| `sunrise`       | sunrise (top edge of the sun appears on the horizon)                     |
| `sunriseEnd`    | sunrise ends (bottom edge of the sun touches the horizon)                |
| `goldenHourEnd` | morning golden hour (soft light, best time for photography) ends         |
| `solarNoon`     | solar noon (sun is in the highest position)                              |
| `goldenHour`    | evening golden hour starts                                               |
| `sunsetStart`   | sunset starts (bottom edge of the sun touches the horizon)               |
| `sunset`        | sunset (sun disappears below the horizon, evening civil twilight starts) |
| `dusk`          | dusk (evening nautical twilight starts)                                  |
| `nauticalDusk`  | nautical dusk (evening astronomical twilight starts)                     |
| `night`         | night starts (dark enough for astronomical observations)                 |
| `nadir`         | nadir (darkest moment of the night, sun is in the lowest position)       |
| `nightEnd`      | night ends (morning astronomical twilight starts)                        |
| `nauticalDawn`  | nautical dawn (morning nautical twilight starts)                         |
| `dawn`          | dawn (morning nautical twilight ends, morning civil twilight starts)     |

The additional crossings at −4° are named `blueHourEnd` in the morning and `blueHour` in the evening.

## Sun position

```swift
SunCalc.getSunPosition(timeAndDate: date, latitude: latitude, longitude: longitude)
```

Returns an object with the following properties:

 * `altitude`: geometric (airless) altitude of the sun's centre above the horizon in radians,
 e.g. `0` at the horizon and `PI/2` at the zenith (straight over your head)
 * `apparentAltitude`: the same with refraction
 * `upperLimbAltitude`: apparent altitude of the sun's top edge, `0` at sunrise and sunset
 * `azimuth`: sun azimuth in radians (direction along the horizon, measured from south to west),
 e.g. `0` is south and `Double.pi * 3/4` is northwest

In this fork the Sun follows Meeus, "Astronomical Algorithms" (2nd ed.), chapter 25 (low accuracy, 0.01°)
at TT = UT + 69 s, with aberration, the nutation of chapter 22 and apparent sidereal time. Refraction is the
suncalc formula scaled to 34′ on the apparent horizon, the value that sunrise, sunset, moonrise and moonset
assume, and it continues below the horizon.


## Moon position

```swift
SunCalc.getMoonPosition(timeAndDate: date, latitude: latitude, longitude: longitude)
```

Returns an object with the following properties:

 * `altitude`: topocentric apparent altitude of the centre of the moon above the horizon in radians, refraction included
 * `geometricAltitude`: the same without refraction
 * `semiDiameter`: the moon's angular semi-diameter in radians, as moonrise and moonset use it
 * `upperLimbAltitude`: apparent altitude of the moon's top edge, `0` at moonrise and moonset
 * `azimuth`: moon azimuth in radians (from south, positive westward, like the sun's)
 * `distance`: geocentric distance to moon in kilometers
 * `parallacticAngle`: parallactic angle of the moon in radians

In this fork the Moon follows Meeus, "Astronomical Algorithms" (2nd ed.): chapter 47 for longitude, latitude
and distance (evaluated at TT = UT + 69 s), chapter 22 for nutation, apparent sidereal time, and chapter 40
for the parallax of an observer at sea level. `getMoonEclipticPosition(timeAndDate:)` returns the chapter 47
longitude, latitude (degrees, mean equinox of date) and distance.


## Moon illumination

```swift
SunCalc.getMoonIllumination(timeAndDate: date)
```

Returns an object with the following properties:

 * `fraction`: illuminated fraction of the moon; varies from `0.0` (new moon) to `1.0` (full moon)
 * `phase`: moon phase; varies from `0.0` to `1.0`, described below
 * `angle`: midpoint angle in radians of the illuminated limb of the moon reckoned eastward from the north point of the disk;
 the moon is waxing if the angle is negative, and waning if positive

Moon phase value should be interpreted like this:

| Phase | Name            |
| -----:| --------------- |
| 0     | New Moon        |
|       | Waxing Crescent |
| 0.25  | First Quarter   |
|       | Waxing Gibbous  |
| 0.5   | Full Moon       |
|       | Waning Gibbous  |
| 0.75  | Last Quarter    |
|       | Waning Crescent |

By subtracting the `parallacticAngle` from the `angle` one can get the zenith angle of the moons bright limb (anticlockwise).
The zenith angle can be used do draw the moon shape from the observers perspective (e.g. moon lying on its back).

## Moon rise and set times

```swift
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = locationTimeZone
if let day = calendar.dateInterval(of: .day, for: selectedDate) {
    let times = SunCalc.getMoonTimes(
        date: day.start, latitude: latitude, longitude: longitude, until: day.end
    )
}
```

The scan includes the start and excludes the end. Passing the next local midnight handles both short and long daylight saving days. Omitting `until` scans 24 elapsed hours from the supplied instant.

`rises` and `sets` give every crossing in time order: at high latitudes two of a kind can fall in one day. `rise` and `set` are the first of each, or `nil`. If neither crossing occurs, `alwaysUp` and `alwaysDown` distinguish continuous visibility from continuous absence.

Rise and set are when the upper limb touches the apparent horizon (the USNO convention: the centre's topocentric geometric altitude is −(semi-diameter + 34′)). The window is sampled every 5 minutes and each crossing is bisected to under a second.

# License

This project is based on the source code [https://github.com/shanus/suncalc-swift](https://github.com/shanus/suncalc-swift) written by Shaun Meredith, which is based on the original Javascript suncalc by Vladimir Agafonkin ("mourner") available at [https://github.com/mourner/suncalc](https://github.com/mourner/suncalc)

