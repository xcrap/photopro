//
//  SunCalcTests.swift
//
//  Created by Alexandre Colucci on 09.05.22
//

import XCTest
@testable import SunCalc

final class SunCalcTests: XCTestCase {

	var date: Date = Date()
	var LAT: Double = 50.5
	var LNG: Double = 30.5

	override func setUpWithError() throws {
		var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
		calendar.timeZone = TimeZone(abbreviation: "GMT")!
        let components: DateComponents = DateComponents(year: 2013, month: 3, day: 5)

        self.date = calendar.date(from: components)!
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func test_sun_getTimes() throws {
        // JPL Horizons, Sun (10) from 50.5° N 30.5° E at sea level, airless azimuth and elevation at each
        // minute from 2013-03-04 21:00 to 2013-03-05 23:30 UT: the instants at which the elevation crosses
        // each altitude and the azimuth crosses 180° and 0°, by linear interpolation. USNO lists the day as
        // civil twilight 04:01, rise 04:34, transit 10:09, set 15:46, civil twilight 16:19.
        let sunCalc = SunCalc.getTimes(date: date, latitude: LAT, longitude: LNG)
        let references: [(Date?, String)] = [
            (sunCalc.solarNoon, "2013-03-05T10:09:26Z"),
            (sunCalc.nadir, "2013-03-04T22:09:33Z"),
            (sunCalc.sunrise, "2013-03-05T04:33:30Z"),
            (sunCalc.sunset, "2013-03-05T15:46:16Z"),
            (sunCalc.sunriseEnd, "2013-03-05T04:36:54Z"),
            (sunCalc.sunsetStart, "2013-03-05T15:42:52Z"),
            (sunCalc.dawn, "2013-03-05T04:00:54Z"),
            (sunCalc.dusk, "2013-03-05T16:18:56Z"),
            (sunCalc.nauticalDawn, "2013-03-05T03:23:11Z"),
            (sunCalc.nauticalDusk, "2013-03-05T16:56:45Z"),
            (sunCalc.nightEnd, "2013-03-05T02:45:02Z"),
            (sunCalc.night, "2013-03-05T17:35:03Z"),
            (sunCalc.goldenHourEnd, "2013-03-05T05:17:32Z"),
            (sunCalc.goldenHour, "2013-03-05T15:02:10Z"),
            (sunCalc.blueHourEnd, "2013-03-05T04:13:29Z"),
            (sunCalc.blueHour, "2013-03-05T16:06:19Z")
        ]
        for (time, reference) in references {
            let expected = try Date(reference, strategy: .iso8601)
            XCTAssertEqual(try XCTUnwrap(time).timeIntervalSince(expected), 0, accuracy: 6, reference)
        }
	}

	func test_sun_getTimes_invalid() {
		let sunCalc = SunCalc.getTimes(date: date, latitude: 84.0, longitude: 111.0)

		XCTAssertNotEqual(sunCalc.sunrise, nil)
		XCTAssertNotEqual(sunCalc.sunriseEnd, nil)
		XCTAssertNotEqual(sunCalc.sunset, nil)
		XCTAssertNotEqual(sunCalc.sunsetStart, nil)

		XCTAssertEqual(sunCalc.goldenHourEnd, nil)
		XCTAssertEqual(sunCalc.goldenHour, nil)
		XCTAssertEqual(sunCalc.night, nil)
		XCTAssertEqual(sunCalc.nightEnd, nil)
	}

	func test_sun_getPosition() {
        // JPL Horizons, Sun (10) from 50.5° N 30.5° E at sea level, 2013-03-05 00:00 UTC: airless azimuth
        // 36.960279° from north, elevation −39.949452°. SunCalc counts the azimuth from south.
        let sunPos: SunPosition = SunCalc.getSunPosition(timeAndDate: date, latitude: LAT, longitude: LNG)
        let degree = Constants.PI() / 180
        XCTAssertEqual(sunPos.azimuth, (36.960279 - 180) * degree, accuracy: 0.015 * degree)
        XCTAssertEqual(sunPos.altitude, -39.949452 * degree, accuracy: 0.01 * degree)
	}

	func test_getMoonPosition() {
        // JPL Horizons, Moon (301) from 50.5° N 30.5° E at sea level, 2013-03-05 00:00 UTC: airless azimuth
        // 124.641918°, elevation −0.023068°, geocentric range 370,158.7 km. The fork adds its refraction,
        // 28.9′ (0.481°) just below 0°. Meeus ch. 47 distances are within about 45 km of JPL's.
        let moonPos: MoonPosition = SunCalc.getMoonPosition(timeAndDate: date, latitude: LAT, longitude: LNG)
        let degree = Constants.PI() / 180
        XCTAssertEqual(moonPos.azimuth, (124.641918 - 180) * degree, accuracy: 0.01 * degree)
        XCTAssertEqual(moonPos.geometricAltitude, -0.023068 * degree, accuracy: 0.01 * degree)
        XCTAssertEqual(moonPos.altitude, (-0.023068 + 0.481) * degree, accuracy: 0.01 * degree)
        XCTAssertEqual(moonPos.distance, 370158.7, accuracy: 50)
        // Semi-diameter = 0.2725 × the horizontal parallax; at JPL's range the parallax is
        // asin(6378.14 / 370158.7) = 0.9873°, so 0.2690°.
        XCTAssertEqual(moonPos.semiDiameter, 0.2690 * degree, accuracy: 0.0005 * degree)
	}

	func test_getMoonIllumination() {
        // JPL Horizons, geocentric, 2013-03-05 00:00 UTC: 49.1151% illuminated, Sun–Moon–Earth angle 91.0139°
        // (waning, so phase = 0.5 + 91.0139 / 360), bright limb position angle 276.127° − 180° = 96.127°.
        // The Sun and the Moon are both within 0.01° of JPL's, which is 0.0002 of the fraction at a quarter.
        let moonIllum: MoonIllumination = SunCalc.getMoonIllumination(timeAndDate: date)
        let degree = Constants.PI() / 180
        XCTAssertEqual(moonIllum.fraction, 0.491151, accuracy: 0.0002)
        XCTAssertEqual(moonIllum.phase, 0.752816, accuracy: 0.0002)
        XCTAssertEqual(moonIllum.angle, 96.127 * degree, accuracy: 0.2 * degree)
	}

    func test_getMoonTimes() {
        var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
        calendar.timeZone = TimeZone(abbreviation: "GMT")!
        let components: DateComponents = DateComponents(year: 2013, month: 3, day: 4, hour: 0, minute: 0, second: 0)

        let moonTimes: MoonTimes = SunCalc.getMoonTimes(date: calendar.date(from: components)!, latitude: LAT, longitude: LNG)
        let formatter: DateFormatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "E, d MMM yyyy HH:mm:ss zzz"
        formatter.timeZone = TimeZone(abbreviation: "GMT")
        // USNO (aa.usno.navy.mil/api/rstt/oneday, 2013-03-04, 50.5° N 30.5° E): set 07:42, rise 23:54 UTC.
        let rise: Date = formatter.date(from: "Mon, 04 Mar 2013 23:54:00 GMT")!
        let set: Date = formatter.date(from: "Mon, 04 Mar 2013 07:42:00 GMT")!
        let moonRise: Date = moonTimes.rise ?? Date()
        let moonSet: Date = moonTimes.set  ?? Date()
        let slop: Double = 60  // USNO rounds to the minute

        XCTAssertTrue((moonRise >= rise.addingTimeInterval(-1 * slop)) && (moonRise <= rise.addingTimeInterval(slop)))
        XCTAssertTrue((moonSet >= set.addingTimeInterval(-1 * slop)) && (moonSet <= set.addingTimeInterval(slop)))
    }

	/// The README's London example on 20 March 2026: every time is present and in the order of the
	/// day, and its bearing formula gives due south at solar noon.
	func test_README_example() throws {
		let date = try Date("2026-03-20T12:00:00Z", strategy: .iso8601)
		let times = SunCalc.getTimes(date: date, latitude: 51.5, longitude: -0.1)
		let listed = [
			times.nadir, times.nightEnd, times.nauticalDawn, times.dawn, times.blueHourEnd, times.sunrise,
			times.sunriseEnd, times.goldenHourEnd, times.solarNoon, times.goldenHour, times.sunsetStart,
			times.sunset, times.blueHour, times.dusk, times.nauticalDusk, times.night
		]
		let present = listed.compactMap { $0 }
		XCTAssertEqual(present.count, listed.count)
		XCTAssertEqual(present, present.sorted())

		let noon = try XCTUnwrap(times.solarNoon)
		let sunPos = SunCalc.getSunPosition(timeAndDate: noon, latitude: 51.5, longitude: -0.1)
		let bearing = (sunPos.azimuth * 180 / Double.pi + 180).truncatingRemainder(dividingBy: 360)
		XCTAssertEqual(bearing, 180, accuracy: 0.05)
	}
}
