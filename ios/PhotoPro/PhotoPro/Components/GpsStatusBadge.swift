import SwiftUI

struct GpsStatusBadge: View {
    @Environment(LocationStore.self) private var location

    var body: some View {
        let unavailable = location.gpsStatus == .denied || location.gpsStatus == .error
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            Text(location.displayName).font(.headline)
            Label(location.statusDescription, systemImage: unavailable ? "location.slash" : "mappin")
                .font(.subheadline)
                .foregroundStyle(unavailable ? Theme.scoreFair : Theme.primary)
        }
        .accessibilityElement(children: .combine)
    }
}
