import Foundation

// Run from the iOS directory before archiving. The release warning tracks
// today's date without making the unit tests depend on the machine clock.
struct Window: Decodable {
    let peakStart, peakDate, peakEnd: Date
}

let catalogue = URL(fileURLWithPath: "PhotoPro/PhotoPro/Data/comets.json")
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
let windows = try decoder.decode([Window].self, from: Data(contentsOf: catalogue))
guard let end = windows.map(\.peakEnd).max(),
      windows.allSatisfy({ $0.peakStart <= $0.peakDate && $0.peakDate <= $0.peakEnd }) else {
    print("error: Comet catalogue is empty or contains an invalid interval.")
    exit(1)
}
print("Comet observing windows through \(end.ISO8601Format()).")
if end.timeIntervalSinceNow < 90 * 86_400 {
    print("warning: Less than 90 days of comet coverage remain. Refresh the catalogue.")
}
