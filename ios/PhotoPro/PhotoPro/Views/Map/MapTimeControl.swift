import SwiftUI

/// The scrubber changes only the preview ray and its readout. Day scans stay fixed.
struct MapTimeControl: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(HorizonStore.self) private var horizon
    @Environment(LocationStore.self) private var location
    @Environment(\.dynamicTypeSize) private var typeSize

    let day: PlannerDay
    let ray: PlannerEvent
    let isLive: Bool
    let isDraggingPin: Bool
    let bodyType: SkyPath.Body
    let events: [PlannerEvent]
    let preview: (Date) -> Void
    let resume: () -> Void

    private var minute: Double { day.minute(at: ray.time) }

    private var clock: String {
        Formatting.formatTime(ray.time, format: settings.timeFormat, timeZone: day.timeZone)
    }

    private var zoneLabel: String {
        Formatting.repeatedTimeOffset(at: ray.time, in: day.timeZone)
            ?? Formatting.timeZoneAbbreviation(day.timeZone, at: ray.time)
    }

    var body: some View {
        let clockLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
            : AnyLayout(HStackLayout(spacing: Theme.spacingSM))
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            clockLayout {
                Text(clock)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.foreground)
                Text(zoneLabel)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.mutedForeground)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button(action: resume) {
                    Label(isLive ? "Live" : "Now", systemImage: isLive ? "waveform" : "clock.arrow.circlepath")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .tint(isLive ? Theme.scoreExcellent : Theme.primary)
                .accessibilityLabel(isLive ? "Showing the current time" : "Return to the current date and time")
                .disabled(isLive)
            }

            HStack(alignment: .top, spacing: Theme.spacingXS) {
                stepButton(-1)
                LightTrack(day: day, events: events, minute: minute, spoken: "\(clock) \(zoneLabel)") { preview(day.time(at: $0)) }
                stepButton(1)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.spacingLG) { position }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: Theme.spacingXS) { position }
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(Theme.foreground)
            .accessibilityElement(children: .combine)

            terrainStatus
                .font(Theme.captionFont.monospacedDigit())
                .fixedSize(horizontal: false, vertical: true)
            if location.timeZoneIdentifier == nil {
                Text("Using device time until the local time zone is available.")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.scoreFair)
            }
        }
    }

    private func stepButton(_ delta: Double) -> some View {
        Button {
            preview(day.time(at: minute + delta))
        } label: {
            Image(systemName: delta < 0 ? "minus" : "plus")
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(delta < 0 ? "One minute earlier" : "One minute later")
        .disabled(!(0...day.lastMinute).contains(minute + delta))
    }

    @ViewBuilder private var position: some View {
        HStack(spacing: Theme.spacingSM) {
            LegendSwatch(color: PlannerColors.color(for: ray.kind), dashed: ray.isDashed)
            Text("Azimuth \(Formatting.formatAzimuth(ray.azimuth))")
        }
        // The centre's apparent altitude. The ray's own altitude is the upper limb's, like the clearance below.
        if let altitude = ray.apparentAltitude {
            Text("Apparent altitude \(Formatting.formatDegrees(altitude))")
        }
    }

    /// The skyline readout rounds to tenths of a degree. Preserve the signed clearance in calculations.
    static func skylineStatus(_ clearance: Double) -> String {
        guard abs(clearance) >= 0.05 else { return "At the skyline" }
        let amount = Formatting.formatDegrees(abs(clearance))
        return clearance > 0 ? "\(amount) above the skyline" : "\(amount) below the skyline"
    }

    @ViewBuilder private var terrainStatus: some View {
        if isDraggingPin {
            Text("Release the pin to read the terrain.")
                .foregroundStyle(Theme.mutedForeground)
        } else if let profile = horizon.profile(for: location.terrainKey) {
            let clearance = PlannerRays.clearance(bodyType, at: ray.time, profile: profile)
            let status = Self.skylineStatus(clearance)
            Label(profile.isPartial ? "Estimated " + status.lowercased() : status, systemImage: "mountain.2.fill")
                .foregroundStyle(abs(clearance) < 0.05 ? Theme.primary : (clearance > 0 ? Theme.scoreExcellent : Theme.scoreFair))
                .accessibilityLabel("\(ray.label) upper edge, \(profile.isPartial ? "estimated " : "")\(status)")
        } else {
            Text(ray.onHorizon ? "On the flat horizon" : (ray.isDashed ? "Below the flat horizon" : "Above the flat horizon"))
                .foregroundStyle(Theme.mutedForeground)
        }
    }
}
