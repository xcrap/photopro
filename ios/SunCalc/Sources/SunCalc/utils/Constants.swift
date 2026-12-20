//
//  Constants.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 10/2/14.
//

import Foundation

// swiftlint:disable:next identifier_name
let π = Double.pi // Fix: use full IEEE 754 precision (was truncated to 3.14159265358979)

class Constants {

	class func RAD() -> Double {
		return π / 180.0
	}

	class func PI() -> Double {
		return π
	}
}
