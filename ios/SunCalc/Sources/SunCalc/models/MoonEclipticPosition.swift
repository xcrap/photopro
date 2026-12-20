//
//  MoonEclipticPosition.swift
//

import Foundation

/// Geometric geocentric ecliptic coordinates of the Moon (Meeus ch. 47), mean equinox of date, without nutation.
public class MoonEclipticPosition {
	/// Ecliptic longitude in degrees, 0–360.
	public var longitude: Double
	/// Ecliptic latitude in degrees.
	public var latitude: Double
	/// Earth–Moon distance (centre to centre) in km.
	public var distance: Double

	init(longitude: Double, latitude: Double, distance: Double) {
		self.longitude = longitude
		self.latitude = latitude
		self.distance = distance
	}
}
