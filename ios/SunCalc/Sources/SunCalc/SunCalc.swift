//
//  suncalc.swift
//  suncalc
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

// swiftlint:disable identifier_name

public class SunCalc {
	/// Geometric altitude of the Sun's centre at sunrise and sunset, in degrees: the upper limb on the
	/// horizon with 34′ of refraction.
	public static let sunriseAltitude: Double = -0.833

	public var sunrise: Date?
	public var sunriseEnd: Date?
	public var goldenHourEnd: Date?
	public var solarNoon: Date?
	public var goldenHour: Date?
	public var sunsetStart: Date?
	public var sunset: Date?
	public var dusk: Date?
	public var nauticalDusk: Date?
	public var night: Date?
	public var nadir: Date?
	public var nightEnd: Date?
	public var nauticalDawn: Date?
	public var dawn: Date?
	/// Sun at −4° rising (end of the morning blue hour, start of the morning golden hour).
	public var blueHourEnd: Date?
	/// Sun at −4° setting (end of the evening golden hour, start of the evening blue hour).
	public var blueHour: Date?

	/// The Sun's times for the solar day around `date` (see `init`). Pass 12:00 local time.
	public class func getTimes(date: Date, latitude: Double, longitude: Double) -> SunCalc {
		return SunCalc(date: date, latitude: latitude, longitude: longitude)
	}

	/// Geocentric position of the Sun's centre (see `SunPosition`): Meeus ch. 25 with aberration and
	/// nutation, and apparent sidereal time. The Sun's parallax (0.002°) is left out, as in the
	/// −0.833° of sunrise and sunset.
	public class func getSunPosition(timeAndDate: Date, latitude: Double, longitude: Double) -> SunPosition {
		let lw: Double = Constants.RAD() * -longitude
		let phi: Double = Constants.RAD() * latitude
        let d: Double = DateUtils.toDays(date: timeAndDate)

        let c: GeocentricCoordinates = SunUtils.getSunCoords(d: d)
        let H: Double = MoonUtils.getSiderealTime(d: d, lw: lw, equationOfEquinoxes: c.equationOfEquinoxes) - c.rightAscension

		let azimuth = PositionUtils.getAzimuth(h: H, phi: phi, dec: c.declination)
		let altitude = PositionUtils.getAltitude(h: H, phi: phi, dec: c.declination)
		return SunPosition(azimuth: azimuth, altitude: altitude)
	}

	/// Topocentric position of the Moon's centre (see `MoonPosition`): Meeus ch. 47 with nutation,
	/// apparent sidereal time, parallax (Meeus ch. 40) and then refraction.
	public class func getMoonPosition(timeAndDate: Date, latitude: Double, longitude: Double) -> MoonPosition {
		let lw: Double = Constants.RAD() * -longitude
		let phi: Double = Constants.RAD() * latitude
        let d: Double = DateUtils.toDays(date: timeAndDate)

        let c: GeocentricCoordinates = MoonUtils.getMoonCoords(d: d)
        let geocentricH: Double = MoonUtils.getSiderealTime(d: d, lw: lw, equationOfEquinoxes: c.equationOfEquinoxes) - c.rightAscension
        let topocentric = MoonUtils.getTopocentric(
            hourAngle: geocentricH, declination: c.declination, distance: c.distance, observer: MoonUtils.getObserver(phi: phi))
        let H: Double = topocentric.hourAngle
        let dec: Double = topocentric.declination
        let h: Double = PositionUtils.getAltitude(h: H, phi: phi, dec: dec)

		// formula 14.1 of "Astronomical Algorithms" 2nd edition by Jean Meeus (Willmann-Bell, Richmond) 1998.
		let pa: Double = atan2(sin(H), tan(phi) * cos(dec) - sin(dec) * cos(H))

		// The same semi-diameter as `MoonTrack.upperLimb`, so the upper limb is on the horizon at rise and set.
		let semiDiameter: Double = MoonUtils.k * asin(MoonUtils.earthRadius / c.distance)

		let azimuth = PositionUtils.getAzimuth(h: H, phi: phi, dec: dec)
		return MoonPosition(
			azimuth: azimuth, geometricAltitude: h, semiDiameter: semiDiameter, distance: c.distance, parallacticAngle: pa)
	}

	/// Geocentric ecliptic longitude, latitude and distance of the Moon (Meeus ch. 47, mean equinox of
	/// date, no nutation), evaluated at TT = UT + ΔT.
	public class func getMoonEclipticPosition(timeAndDate: Date) -> MoonEclipticPosition {
		let T: Double = MoonUtils.getCenturies(d: DateUtils.toDays(date: timeAndDate))
		let c = MoonUtils.getEclipticCoords(T: T)
		return MoonEclipticPosition(longitude: c.longitude, latitude: c.latitude, distance: c.distance)
	}

	public class func getMoonIllumination(timeAndDate: Date) -> MoonIllumination {
        let d: Double = DateUtils.toDays(date: timeAndDate)
        let s: GeocentricCoordinates = SunUtils.getSunCoords(d: d)
        let m: GeocentricCoordinates = MoonUtils.getMoonCoords(d: d)

		let sdist: Double = s.distance // distance from Earth to Sun in km

		let phi = acos(sin(s.declination) * sin(m.declination)
					   + cos(s.declination) * cos(m.declination) * cos(s.rightAscension - m.rightAscension))
		let inc = atan2(sdist * sin(phi), m.distance - sdist * cos(phi))
		let angle = atan2(
			cos(s.declination) * sin(s.rightAscension - m.rightAscension),
			sin(s.declination) * cos(m.declination)
				- cos(s.declination) * sin(m.declination) * cos(s.rightAscension - m.rightAscension))

		let fraction: Double = (1 + cos(inc)) / 2
		let phase: Double = 0.5 + 0.5 * inc * (angle < 0 ? -1 : 1) / Constants.PI()

		return MoonIllumination(fraction: fraction, phase: phase, angle: angle)
	}

    /// Scan [date, end). Supply the next local midnight for a civil day of any length.
    /// Omitting end preserves the original 24 hour window.
    ///
    /// Rise and set are when the Moon's upper limb touches the apparent horizon: the topocentric
    /// geometric altitude of its centre is −(semi-diameter + 34′), the USNO convention. The window is
    /// sampled every 5 minutes and each sign change is bisected on that altitude to under a second.
    /// Above about 60° of latitude one day can hold two rises or two sets, and all are returned.
    public class func getMoonTimes(
        date: Date, latitude: Double, longitude: Double, until end: Date? = nil
    ) -> MoonTimes {
        let limit = end ?? date.addingTimeInterval(DAY_SECONDS)
        let span = limit.timeIntervalSince(date)
        guard span > 0 else { return MoonTimes(rises: [], sets: [], alwaysUp: false, alwaysDown: false) }
        let track = MoonTrack(start: date, seconds: span, latitude: latitude, longitude: longitude)

        var rises: [Date] = []
        var sets: [Date] = []
        var start = 0.0
        var h0 = track.upperLimb(seconds: 0)
        let startsAbove = h0 > 0

        // The last interval is shortened to end exactly at the day boundary.
        while start < span {
            let stop = min(start + 300, span)
            let h1 = track.upperLimb(seconds: stop)
            let up = h1 > 0
            if up != (h0 > 0) {
                var lo = start
                var hi = stop
                while hi - lo > 0.5 {
                    let mid = (lo + hi) / 2
                    if (track.upperLimb(seconds: mid) > 0) == up { hi = mid } else { lo = mid }
                }
                let time = date.addingTimeInterval((lo + hi) / 2)
                if time < limit {
                    if up { rises.append(time) } else { sets.append(time) }
                }
            }
            start = stop
            h0 = h1
        }

        let noCrossing = rises.isEmpty && sets.isEmpty
        return MoonTimes(rises: rises, sets: sets, alwaysUp: noCrossing && startsAbove, alwaysDown: noCrossing && !startsAbove)
    }

	/// Times for one solar day: from the lower transit before its solar noon to the lower transit
	/// after it. The day is the one whose mean-Sun transit is nearest `date`, which within a quarter
	/// of an hour of the midpoint between two solar noons can be the farther of the two.
	///
	/// Each time is found on the same position as `getSunPosition`: the transits by the hour angle,
	/// the altitude crossings by bisection to half a second, the morning one between the first lower
	/// transit and noon and the evening one between noon and the second lower transit. An altitude
	/// can have one of its two times without the other: on the solar day when the midnight sun, or a
	/// spell of nights brighter than a twilight, begins or ends, the Sun crosses it only once.
	init(date: Date, latitude: Double, longitude: Double) {
		let lw: Double = Constants.RAD() * -longitude
		let phi: Double = Constants.RAD() * latitude
        let d: Double = DateUtils.toDays(date: date)

		// The mean Sun picks the day, as in suncalc; the transits themselves come from the position.
        let n: Double = TimeUtils.getJulianCycle(d: d, lw: lw)
		let track = SunTrack(lw: lw, phi: phi)
		let noon: Double = track.transit(near: TimeUtils.getApproxTransit(ht: 0, lw: lw, n: n), hourAngle: 0)
		let before: Double = track.transit(near: noon - 0.5, hourAngle: Constants.PI())
		let after: Double = track.transit(near: noon + 0.5, hourAngle: Constants.PI())

        self.solarNoon = DateUtils.fromJulian(j: J2000 + noon)
        self.nadir = DateUtils.fromJulian(j: J2000 + before)

		let lowBefore: Double = track.altitude(d: before)
		let high: Double = track.altitude(d: noon)
		let lowAfter: Double = track.altitude(d: after)

		func crossings(_ degrees: Double) -> (rise: Date?, set: Date?) {
			let h = degrees * Constants.RAD()
			guard high > h else { return (nil, nil) }
			func time(from a: Double, to b: Double) -> Date? {
				DateUtils.fromJulian(j: J2000 + track.crossing(altitude: h, from: a, to: b))
			}
			return (lowBefore < h ? time(from: before, to: noon) : nil,
					lowAfter < h ? time(from: noon, to: after) : nil)
		}

		// suncalc's times (angle, morning name, evening name):
		//   [-0.833, 'sunrise',       'sunset'      ]
		//   [  -0.3, 'sunriseEnd',    'sunsetStart' ]
		//   [    -6, 'dawn',          'dusk'        ]
		//   [   -12, 'nauticalDawn',  'nauticalDusk']
		//   [   -18, 'nightEnd',      'night'       ]
		//   [     6, 'goldenHourEnd', 'goldenHour'  ]
		(self.sunrise, self.sunset) = crossings(SunCalc.sunriseAltitude)
		(self.sunriseEnd, self.sunsetStart) = crossings(-0.3)
		(self.dawn, self.dusk) = crossings(-6)
		(self.nauticalDawn, self.nauticalDusk) = crossings(-12)
		(self.nightEnd, self.night) = crossings(-18)
		(self.goldenHourEnd, self.goldenHour) = crossings(6)
		// Photographers' light: blue hour −6°…−4°, golden hour −4°…+6° (JS: addTime(-4, 'blueHourEnd', 'blueHour'))
		(self.blueHourEnd, self.blueHour) = crossings(-4)
	}
}

// swiftlint:enable identifier_name
