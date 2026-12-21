import Foundation
import SunCalc

/// What one place sees of a lunar eclipse, over a level horizon. A partial or total eclipse counts
/// from its partial phase on: the penumbral phases around it are too faint to plan a photo for.
struct LunarEclipse {
    /// The deepest phase with the Moon up.
    let type: EclipseType
    /// The moment nearest greatest eclipse with the Moon up.
    let peak: Date
    /// The stretch around `peak` with the Moon up.
    let start: Date
    let end: Date
    /// Percentage of the partial and total phases with the Moon up, or of the whole eclipse when
    /// it is penumbral.
    let visibility: Double
}

extension EclipseEvent {
    /// The phases are symmetric around greatest eclipse to within a minute.
    private func phase(minutes: Double) -> DateInterval {
        DateInterval(start: date.addingTimeInterval(-minutes * 30), duration: minutes * 60)
    }

    /// From the first to the last partial phase of a lunar eclipse, totality included.
    var partialPhase: DateInterval? { partialMinutes.map(phase(minutes:)) }

    var totalPhase: DateInterval? { totalMinutes.map(phase(minutes:)) }

    /// Nil when the Moon stays below the horizon.
    func lunarCircumstances(latitude: Double, longitude: Double) -> LunarEclipse? {
        let span = partialPhase ?? phase(minutes: EclipseCalculator.parseDurationToMinutes(duration))
        // The upper limb, so the times agree with the listed moonrise and moonset.
        func isUp(_ time: Date) -> Bool {
            SunCalc.getMoonPosition(timeAndDate: time, latitude: latitude, longitude: longitude).upperLimbAltitude > 0
        }

        var visible: [DateInterval] = []
        var time = span.start
        var rise = isUp(time) ? time : nil
        while time < span.end {
            let next = min(time.addingTimeInterval(300), span.end)
            if isUp(next) != (rise != nil) {
                var (low, high) = (time, next)
                while high.timeIntervalSince(low) > 1 {
                    let middle = low.addingTimeInterval(high.timeIntervalSince(low) / 2)
                    if isUp(middle) == (rise != nil) { low = middle } else { high = middle }
                }
                if let start = rise {
                    visible.append(DateInterval(start: start, end: low))
                    rise = nil
                } else {
                    rise = high
                }
            }
            time = next
        }
        if let rise { visible.append(DateInterval(start: rise, end: span.end)) }

        func nearestToGreatest(_ interval: DateInterval) -> Date { min(max(date, interval.start), interval.end) }
        guard let best = visible.min(by: {
            abs(nearestToGreatest($0).timeIntervalSince(date)) < abs(nearestToGreatest($1).timeIntervalSince(date))
        }) else { return nil }
        let peak = nearestToGreatest(best)
        let up = visible.reduce(0) { $0 + $1.duration }
        return LunarEclipse(
            type: totalPhase?.contains(peak) == true ? .total : (partialPhase == nil ? .penumbral : .partial),
            peak: peak, start: best.start, end: best.end, visibility: up / span.duration * 100
        )
    }
}
