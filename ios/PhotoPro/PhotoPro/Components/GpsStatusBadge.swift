import SwiftUI

struct GpsStatusBadge: View {
    @Environment(LocationStore.self) private var location

    var body: some View {
        let unavailable = location.gpsStatus == .denied || location.gpsStatus == .error
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            Text(location.displayName).font(.headline)
            Label(location.statusDescription,
                  systemImage: unavailable ? "location.slash" : location.isApproximate ? "location.circle" : "mappin")
                .font(.subheadline)
                .foregroundStyle(unavailable || location.isApproximate ? Theme.scoreFair : Theme.primary)
        }
        .accessibilityElement(children: .combine)
    }
}
