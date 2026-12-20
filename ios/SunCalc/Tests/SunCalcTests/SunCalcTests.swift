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
	let NEARNESS = 1e-9

	override func setUpWithError() throws {
		var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
		calendar.timeZone = TimeZone(abbreviation: "GMT")!
        let components: DateComponents = DateComponents(year: 2013, month: 3, day: 5)

        self.date = calendar.date(from: components)!
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func test_sun_getTimes() {
        let sunCalc = SunCalc.getTimes(date: date, latitude: LAT, longitude: LNG)

		let formatter: DateFormatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
		formatter.timeZone = TimeZone(abbreviation: "GMT")

        XCTAssertEqual(formatter.string(from: sunCalc.solarNoon!), "2013-03-05T10:10:57Z")
		XCTAssertEqual(formatter.string(from: sunCalc.nadir!), "2013-03-04T22:10:57Z")
		XCTAssertEqual(formatter.string(from: sunCalc.sunrise!), "2013-03-05T04:34:56Z")
		XCTAssertEqual(formatter.string(from: sunCalc.sunset!), "2013-03-05T15:46:57Z")
		XCTAssertEqual(formatter.string(from: sunCalc.sunriseEnd!), "2013-03-05T04:38:19Z")
		XCTAssertEqual(formatter.string(from: sunCalc.sunsetStart!), "2013-03-05T15:43:34Z")
		XCTAssertEqual(formatter.string(from: sunCalc.dawn!), "2013-03-05T04:02:17Z")
		XCTAssertEqual(formatter.string(from: sunCalc.dusk!), "2013-03-05T16:19:36Z")
		XCTAssertEqual(formatter.string(from: sunCalc.nauticalDawn!), "2013-03-05T03:24:31Z")
		XCTAssertEqual(formatter.string(from: sunCalc.nauticalDusk!), "2013-03-05T16:57:22Z")
		XCTAssertEqual(formatter.string(from: sunCalc.nightEnd!), "2013-03-05T02:46:17Z")
		XCTAssertEqual(formatter.string(from: sunCalc.night!), "2013-03-05T17:35:36Z")
		XCTAssertEqual(formatter.string(from: sunCalc.goldenHourEnd!), "2013-03-05T05:19:01Z")
		XCTAssertEqual(formatter.string(from: sunCalc.goldenHour!), "2013-03-05T15:02:52Z")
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
        let sunPos: SunPosition = SunCalc.getSunPosition(timeAndDate: date, latitude: LAT, longitude: LNG)
        XCTAssertEqual(sunPos.azimuth, -2.5003175907168385, accuracy: NEARNESS)
        XCTAssertEqual(sunPos.altitude, -0.7000406838781611, accuracy: NEARNESS)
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
        // SunCalc's own Sun trails the equinox of date by a few tenths of a degree, hence the tolerances.
        let moonIllum: MoonIllumination = SunCalc.getMoonIllumination(timeAndDate: date)
        let degree = Constants.PI() / 180
        XCTAssertEqual(moonIllum.fraction, 0.491151, accuracy: 0.005)
        XCTAssertEqual(moonIllum.phase, 0.752816, accuracy: 0.002)
        XCTAssertEqual(moonIllum.angle, 96.127 * degree, accuracy: 0.5 * degree)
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

	func test_README_example() {
		let date = Date()

		let sunCalc = SunCalc.getTimes(date: date, latitude: 51.5, longitude: -0.1)
		if let sunrise = sunCalc.sunrise {
			debugPrint("sunrise: \(sunrise.formatted())")
		}

		if let sunset = sunCalc.sunset {
			debugPrint("sunset: \(sunset.formatted())")
		}

		let sunPos = SunCalc.getSunPosition(timeAndDate: date, latitude: 51.5, longitude: -0.1)
		let sunriseAzimuth = sunPos.azimuth * 180 / Constants.PI()
		debugPrint("sunriseAzimuth: \(sunriseAzimuth)")
	}
}
