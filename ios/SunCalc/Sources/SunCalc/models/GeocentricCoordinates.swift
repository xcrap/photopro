//
//  GeocentricCoordinates.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

class GeocentricCoordinates {
	var rightAscension: Double
	var declination: Double
	var distance: Double
	/// Δψ cos ε in radians: apparent minus mean sidereal time, matching an apparent right ascension.
	var equationOfEquinoxes: Double

	init(rightAscension: Double, declination: Double, distance: Double, equationOfEquinoxes: Double = 0) {
		self.rightAscension = rightAscension
		self.declination = declination
		self.distance = distance
		self.equationOfEquinoxes = equationOfEquinoxes
	}
}
