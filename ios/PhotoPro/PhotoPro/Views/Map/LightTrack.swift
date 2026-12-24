import SwiftUI
import UIKit

/// The time slider of the map. Its track is the light of the day, so a drag can go straight to a
/// golden hour, with the rise and set of the shown body marked on it.
struct LightTrack: View {
    let day: PlannerDay
    /// Rise and set, or none while the pin moves.
    let events: [PlannerEvent]
    let minute: Double
    /// The time as VoiceOver says it.
    let spoken: String
    /// Takes minutes from the start of the day.
    let change: (Double) -> Void
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @State private var skies = Memo<DaySky.Key, DaySky>()

    var body: some View {
        let sky = skies.value(for: DaySky.Key(start: day.start, end: day.end, latitude: location.latitude, longitude: location.longitude), make: DaySky.init)
        VStack(spacing: 0) {
            TimeSlider(minute: minute, lastMinute: day.lastMinute, spoken: spoken, change: change)
                .frame(height: 44)
                .background {
                    LightBar(sky: sky, height: 18)
                    GeometryReader { geometry in
                        ForEach(events) { event in
                            Capsule().fill(.white)
                                .frame(width: 2, height: 26)
                                .position(x: geometry.size.width * sky.share(event.time), y: geometry.size.height / 2)
                        }
                        // The slider's own thumb can stay behind the last touch, so this one is drawn from the time.
                        Capsule().fill(.white)
                            .frame(width: TimeSliderControl.thumbSize.width, height: TimeSliderControl.thumbSize.height)
                            .shadow(color: .black.opacity(0.7), radius: 3)
                            .position(x: geometry.size.width * minute / max(1, day.lastMinute), y: geometry.size.height / 2)
                    }
                }
            // The rows below the slider say the same with a direction.
            TimeAxis(spacing: 6) {
                ForEach(events.sorted { $0.time < $1.time }) { event in
                    HStack(spacing: 3) {
                        Image(systemName: event.kind.symbol)
                        Text(Formatting.formatTime(event.time, format: settings.timeFormat, timeZone: day.timeZone))
                    }
                    .foregroundStyle(PlannerColors.color(for: event.kind))
                    .timeShare(sky.share(event.time))
                }
            }
            .font(.caption.weight(.medium).monospacedDigit())
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.bottom, Theme.spacingSM)
            .accessibilityHidden(true)
        }
    }
}

extension PlannerEvent.Kind {
    var symbol: String {
        switch self {
        case .sunrise: "sunrise.fill"
        case .sunset: "sunset.fill"
        case .moonrise: "moonrise.fill"
        case .moonset: "moonset.fill"
        case .sunNow, .sunBelow: "sun.max.fill"
        case .moonNow, .moonBelow: "moon.fill"
        }
    }
}

/// A system slider, so that it scrolls with the panel and speaks like one. It draws nothing itself.
private struct TimeSlider: UIViewRepresentable {
    let minute: Double
    let lastMinute: Double
    let spoken: String
    let change: (Double) -> Void

    func makeUIView(context: Context) -> TimeSliderControl {
        TimeSliderControl()
    }

    func updateUIView(_ slider: TimeSliderControl, context: Context) {
        slider.change = change
        slider.spoken = spoken
        slider.maximumValue = Float(max(1, lastMinute))
        slider.minute = minute
    }
}

/// What a touch on the track means. The time waits until the finger lifts or moves along the track,
/// because a finger that rests on the track may be about to scroll the page.
struct TrackTouch {
    private static let slop: CGFloat = 4

    private let start: CGPoint
    private let thumb: CGFloat
    private var grip: CGFloat?
    private var isTap = true

    /// - Parameter thumb: the middle of the thumb when the touch began.
    init(at start: CGPoint, thumb: CGFloat) {
        self.start = start
        self.thumb = thumb
    }

    /// Where the thumb goes now, or `nil` while this is no drag.
    mutating func move(to point: CGPoint) -> CGFloat? {
        let x = point.x - start.x, y = abs(point.y - start.y)
        if grip == nil, abs(x) >= Self.slop, abs(x) > y {
            // A finger on the thumb takes it from where it stands. From elsewhere the thumb comes to the finger.
            grip = abs(start.x - thumb) <= 22 ? start.x - thumb + (x > 0 ? Self.slop : -Self.slop) : 0
        }
        if grip != nil || y > 10 { isTap = false }
        return grip.map { point.x - $0 }
    }

    /// Where the thumb goes when the finger lifts, or `nil` if this was no tap.
    var tap: CGFloat? { isTap ? start.x : nil }
}

final class TimeSliderControl: UISlider {
    var change: (Double) -> Void = { _ in }
    var spoken = ""
    /// The time on the page. Not `value`, which UISlider also moves by itself during and after a touch.
    var minute = 0.0
    private var touch: TrackTouch?

    static let thumbSize = CGSize(width: 10, height: 32)
    private static let voiceOverStep = 10.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        minimumTrackTintColor = .clear
        maximumTrackTintColor = .clear
        setThumbImage(UIImage(), for: .normal)
        accessibilityIdentifier = "mapTimeSlider"
        accessibilityLabel = "Preview time"
    }

    required init?(coder: NSCoder) { nil }

    private var thumbCenter: CGFloat { bounds.width * minute / Double(maximumValue) }

    // The track spans the whole width, so that the thumb stands exactly on its time.
    override func trackRect(forBounds bounds: CGRect) -> CGRect { bounds }

    override func thumbRect(forBounds bounds: CGRect, trackRect rect: CGRect, value: Float) -> CGRect {
        let size = Self.thumbSize
        return CGRect(x: thumbCenter - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: - Touch anywhere on the track

    // Not through UISlider's tracking, which leaves out touches beside the thumb and may never end one.

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        touch = touches.first.map { TrackTouch(at: $0.location(in: self), thumb: thumbCenter) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let point = touches.first?.location(in: self), let x = touch?.move(to: point) { move(to: x) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let x = touch?.tap { move(to: x) }
        touch = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touch = nil
    }

    private func move(to x: CGFloat) {
        minute = (min(max(x / max(1, bounds.width), 0), 1) * Double(maximumValue)).rounded()
        change(minute)
    }

    // MARK: - VoiceOver

    override var accessibilityValue: String? {
        get { spoken }
        set {}
    }

    /// A swipe moves to the next whole 10 minutes; the step buttons keep single minutes.
    override func accessibilityIncrement() {
        change((floor(minute / Self.voiceOverStep) + 1) * Self.voiceOverStep)
    }

    override func accessibilityDecrement() {
        change((ceil(minute / Self.voiceOverStep) - 1) * Self.voiceOverStep)
    }
}
