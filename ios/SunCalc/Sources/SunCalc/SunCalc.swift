//
//  suncalc.swift
//  suncalc
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

// swiftlint:disable identifier_name

public class SunCalc {
	let J0: Double = 0.0009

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

	// swiftlint:disable:next function_parameter_count
	class func getSetJ(h: Double, phi: Double, dec: Double, lw: Double, n: Double, M: Double, L: Double) -> Double {
        let w: Double = TimeUtils.getHourAngle(h: h, phi: phi, d: dec)
        let a: Double = TimeUtils.getApproxTransit(ht: w, lw: lw, n: n)

        return TimeUtils.getSolarTransitJ(ds: a, M: M, L: L)
	}

	public class func getTimes(date: Date, latitude: Double, longitude: Double) -> SunCalc {
		return SunCalc(date: date, latitude: latitude, longitude: longitude)
	}

	public class func getSunPosition(timeAndDate: Date, latitude: Double, longitude: Double) -> SunPosition {
		let lw: Double = Constants.RAD() * -longitude
		let phi: Double = Constants.RAD() * latitude
        let d: Double = DateUtils.toDays(date: timeAndDate)

        let c: EquatorialCoordinates = SunUtils.getSunCoords(d: d)
        let H: Double = PositionUtils.getSiderealTime(d: d, lw: lw) - c.rightAscension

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
        let s: EquatorialCoordinates = SunUtils.getSunCoords(d: d)
        let m: GeocentricCoordinates = MoonUtils.getMoonCoords(d: d)

		let sdist: Double = 149598000 // distance from Earth to Sun in km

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
    public class func getMoonTimes(
        date: Date, latitude: Double, longitude: Double, until end: Date? = nil
    ) -> MoonTimes {
        let limit = end ?? date.addingTimeInterval(DAY_SECONDS)
        let span = limit.timeIntervalSince(date)
        guard span > 0 else { return MoonTimes(rise: nil, set: nil, alwaysUp: false, alwaysDown: false) }
        let track = MoonTrack(start: date, seconds: span, latitude: latitude, longitude: longitude)

        var rise: Date?
        var set: Date?
        var start = 0.0
        var h0 = track.upperLimb(seconds: 0)
        let startsAbove = h0 > 0

        // The last interval is shortened to end exactly at the day boundary.
        while start < span && (rise == nil || set == nil) {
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
                    if up, rise == nil { rise = time }
                    if !up, set == nil { set = time }
                }
            }
            start = stop
            h0 = h1
        }

        let noCrossing = rise == nil && set == nil
        return MoonTimes(rise: rise, set: set, alwaysUp: noCrossing && startsAbove, alwaysDown: noCrossing && !startsAbove)
    }

	init(date: Date, latitude: Double, longitude: Double) {
		let lw: Double = Constants.RAD() * -longitude
		let phi: Double = Constants.RAD() * latitude
        let d: Double = DateUtils.toDays(date: date)

        let n: Double = TimeUtils.getJulianCycle(d: d, lw: lw)
        let ds: Double = TimeUtils.getApproxTransit(ht: 0, lw: lw, n: n)

        let M: Double = SunUtils.getSolarMeanAnomaly(d: ds)
        let L: Double = SunUtils.getEclipticLongitudeM(M: M)
        let dec: Double = PositionUtils.getDeclination(l: L, b: 0)

        let Jnoon: Double = TimeUtils.getSolarTransitJ(ds: ds, M: M, L: L)

        self.solarNoon = DateUtils.fromJulian(j: Jnoon)
        self.nadir = DateUtils.fromJulian(j: Jnoon - 0.5)

		// sun times configuration (angle, morning name, evening name)
		// unrolled the loop working on this data:
		// var times = [
		//             [-0.833, 'sunrise',       'sunset'      ],
		//             [ -0.3, 'sunriseEnd',    'sunsetStart' ],
		//             [   -6, 'dawn',          'dusk'        ],
		//             [  -12, 'nauticalDawn',  'nauticalDusk'],
		//             [  -18, 'nightEnd',      'night'       ],
		//             [    6, 'goldenHourEnd', 'goldenHour'  ]
		//             ];

		var h: Double = SunCalc.sunriseAltitude
        var Jset: Double = SunCalc.getSetJ(h: h * Constants.RAD(), phi: phi, dec: dec, lw: lw, n: n, M: M, L: L)
		var Jrise: Double = Jnoon - (Jset - Jnoon)

        self.sunrise = DateUtils.fromJulian(j: Jrise)
        self.sunset = DateUtils.fromJulian(j: Jset)

		h = -0.3
        Jset = SunCalc.getSetJ(h: h * Constants.RAD(), phi: phi, dec: dec, lw: lw, n: n, M: M, L: L)
		Jrise = Jnoon - (Jset - Jnoon)
        self.sunriseEnd = DateUtils.fromJulian(j: Jrise)
        self.sunsetStart = DateUtils.fromJulian(j: Jset)

		h = -6
        Jset = SunCalc.getSetJ(h: h * Constants.RAD(), phi: phi, dec: dec, lw: lw, n: n, M: M, L: L)
		Jrise = Jnoon - (Jset - Jnoon)
        self.dawn = DateUtils.fromJulian(j: Jrise)
        self.dusk = DateUtils.fromJulian(j: Jset)

		h = -12
        Jset = SunCalc.getSetJ(h: h * Constants.RAD(), phi: phi, dec: dec, lw: lw, n: n, M: M, L: L)
		Jrise = Jnoon - (Jset - Jnoon)
        self.nauticalDawn = DateUtils.fromJulian(j: Jrise)
        self.nauticalDusk = DateUtils.fromJulian(j: Jset)

		h = -18
        Jset = SunCalc.getSetJ(h: h * Constants.RAD(), phi: phi, dec: dec, lw: lw, n: n, M: M, L: L)
		Jrise = Jnoon - (Jset - Jnoon)
        self.nightEnd = DateUtils.fromJulian(j: Jrise)
        self.night = DateUtils.fromJulian(j: Jset)

		h = 6
        Jset = SunCalc.getSetJ(h: h * Constants.RAD(), phi: phi, dec: dec, lw: lw, n: n, M: M, L: L)
		Jrise = Jnoon - (Jset - Jnoon)
        self.goldenHourEnd = DateUtils.fromJulian(j: Jrise)
        self.goldenHour = DateUtils.fromJulian(j: Jset)

		// Photographers' light: blue hour −6°…−4°, golden hour −4°…+6° (JS: addTime(-4, 'blueHourEnd', 'blueHour'))
		h = -4
        Jset = SunCalc.getSetJ(h: h * Constants.RAD(), phi: phi, dec: dec, lw: lw, n: n, M: M, L: L)
		Jrise = Jnoon - (Jset - Jnoon)
        self.blueHourEnd = DateUtils.fromJulian(j: Jrise)
        self.blueHour = DateUtils.fromJulian(j: Jset)

	}
}

// swiftlint:enable identifier_name
