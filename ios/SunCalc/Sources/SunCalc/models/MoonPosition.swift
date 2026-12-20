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
	/// Topocentric apparent altitude of the Moon's centre in radians: Meeus ch. 47 position, parallax
	/// for an observer at sea level, plus refraction as JS suncalc 1.9 `astroRefraction` (the true
	/// altitude is clamped at 0, so refraction is 0.484° at and below the horizon).
	public var altitude: Double
	/// Geocentric Earth–Moon distance in km.
	public var distance: Double
	/// Parallactic angle in radians (angle from zenith to celestial north at the moon's position).
	public var parallacticAngle: Double

	init(azimuth: Double, altitude: Double, distance: Double, parallacticAngle: Double = 0) {
		self.azimuth = azimuth
		self.altitude = altitude
		self.distance = distance
		self.parallacticAngle = parallacticAngle
	}
}
