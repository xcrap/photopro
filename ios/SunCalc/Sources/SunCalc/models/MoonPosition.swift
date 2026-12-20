//
//  MoonPosition.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

public class MoonPosition {
	/// Topocentric azimuth of the Moon's centre in radians, measured from south, positive westward.
	public var azimuth: Double
	/// Topocentric apparent altitude of the Moon's centre in radians: `geometricAltitude` plus
	/// refraction (see `PositionUtils.getAstroRefraction`).
	public var altitude: Double
	/// Topocentric geometric (airless) altitude of the Moon's centre in radians: Meeus ch. 47
	/// position with parallax for an observer at sea level.
	public var geometricAltitude: Double
	/// Semi-diameter in radians, 0.2725 × the horizontal parallax, as moonrise and moonset use it.
	public var semiDiameter: Double
	/// Geocentric Earth–Moon distance in km.
	public var distance: Double
	/// Parallactic angle in radians (angle from zenith to celestial north at the moon's position).
	public var parallacticAngle: Double

	/// Apparent altitude of the upper limb in radians: the limb's geometric altitude plus the refraction
	/// there. It is 0 at moonrise and moonset, when the limb's geometric altitude is −34′.
	public var upperLimbAltitude: Double {
		let limb = geometricAltitude + semiDiameter
		return limb + PositionUtils.getAstroRefraction(h: limb)
	}

	init(azimuth: Double, geometricAltitude: Double, semiDiameter: Double, distance: Double, parallacticAngle: Double = 0) {
		self.azimuth = azimuth
		self.geometricAltitude = geometricAltitude
		self.altitude = geometricAltitude + PositionUtils.getAstroRefraction(h: geometricAltitude)
		self.semiDiameter = semiDiameter
		self.distance = distance
		self.parallacticAngle = parallacticAngle
	}
}
