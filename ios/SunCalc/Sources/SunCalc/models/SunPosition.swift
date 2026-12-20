//
//  SunPosition.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

public class SunPosition {
	/// Azimuth of the Sun's centre in radians, measured from south, positive westward.
	public var azimuth: Double
	/// Geometric (airless) altitude of the Sun's centre in radians.
	public var altitude: Double

	/// The semi-diameter inside the sunrise and sunset altitude, in radians: 0.833° less the 34′ of
	/// refraction at the horizon (0.2663°).
	public static let semiDiameter: Double = -SunCalc.sunriseAltitude * Constants.RAD() - PositionUtils.horizonRefraction

	/// Apparent altitude of the Sun's centre in radians: `altitude` plus refraction.
	public var apparentAltitude: Double {
		altitude + PositionUtils.getAstroRefraction(h: altitude)
	}

	/// Apparent altitude of the upper limb in radians: the limb's geometric altitude plus the refraction
	/// there. It is 0 when the centre is at the −0.833° of sunrise and sunset.
	public var upperLimbAltitude: Double {
		let limb = altitude + SunPosition.semiDiameter
		return limb + PositionUtils.getAstroRefraction(h: limb)
	}

	init(azimuth: Double, altitude: Double) {
		self.azimuth = azimuth
		self.altitude = altitude
	}
}
