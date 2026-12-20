//
//  TimeUtils.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

// swiftlint:disable identifier_name

let J0: Double = 0.0009

class TimeUtils {

	/// The day number whose mean-Sun transit is nearest `d` (days of UT since J2000.0).
	class func getJulianCycle(d: Double, lw: Double) -> Double {
		return round(d - J0 - lw / (2 * Constants.PI()))
	}

	/// Mean-Sun estimate of the transit on day `n`, in days since J2000.0: within about 20 minutes of
	/// the real one. `getTimes` only starts its search here.
	class func getApproxTransit(ht: Double, lw: Double, n: Double) -> Double {
		return J0 + (ht + lw) / (2 * Constants.PI()) + n
	}

}

// swiftlint:enable identifier_name
