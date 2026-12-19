import SwiftUI

struct DateNavigator: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingPicker = false

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
            : AnyLayout(HStackLayout(spacing: Theme.spacingXS))
        layout {
            Button {
                showingPicker = true
            } label: {
                HStack(spacing: Theme.spacingSM) {
                    Text(dateLabel)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                    Image(systemName: "calendar").font(.subheadline)
                        .foregroundStyle(Theme.primary)
                }
                .foregroundStyle(Theme.foreground)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Choose date, \(dateLabel)")
            .accessibilityIdentifier("planningDate")
            if typeSize < .xxLarge { Spacer(minLength: 0) }
            HStack(spacing: 0) {
                if !plan.isLive {
                    Button("Today") { plan.today() }
                        .font(.subheadline.weight(.medium))
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.trailing, Theme.spacingXS)
                }
                arrow(-1)
                arrow(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                DatePicker("Select date", selection: Binding(
                    get: { plan.date(in: zone) },
                    set: { plan.select($0, in: zone) }
                ), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, zone)
                .environment(\.calendar, AstroDateHelper.calendar(for: zone))
                .padding()
                .navigationTitle("Select date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingPicker = false }
                    }
                }
            }
            .presentationDetents([.large])
        }
    }

    private func arrow(_ step: Int) -> some View {
        Button {
            plan.move(by: step, in: zone)
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.body.weight(.medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(step < 0 ? "Previous day" : "Next day")
    }

    private var dateLabel: String {
        if plan.isLive { return "Today, \(Formatting.formatDateShort(plan.now, timeZone: zone))" }
        return Formatting.formatDate(plan.date(in: zone), timeZone: zone)
    }
}

private struct PlanningSubtitle: ViewModifier {
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan

    func body(content: Content) -> some View {
        let zone = location.timeZone
        let date = plan.date(in: zone)
        content.navigationSubtitle("\(location.displayName) · \(Formatting.timeZoneAbbreviation(zone, at: date))")
    }
}

extension View {
    func planningSubtitle() -> some View {
        modifier(PlanningSubtitle())
    }
}
