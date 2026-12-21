//
//  MoonTimes.swift
//  suncalc-example
//
//  Created by Shaun Meredith on 7/16/19.
//

import Foundation

public class MoonTimes {
    /// Every rise and every set in the window, in time order.
    public var rises: [Date]
    public var sets: [Date]
    public var alwaysUp: Bool
    public var alwaysDown: Bool

    /// The first rise and the first set in the window.
    public var rise: Date? { rises.first }
    public var set: Date? { sets.first }

    init(rises: [Date], sets: [Date], alwaysUp: Bool, alwaysDown: Bool) {
        self.rises = rises
        self.sets = sets
        self.alwaysUp = alwaysUp
        self.alwaysDown = alwaysDown
    }
}
