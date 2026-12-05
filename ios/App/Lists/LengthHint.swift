import SharedUI
import SprigCore
import SwiftUI

/// The empty state of a list that the time range alone emptied: it says how many stories run another length and
/// shows them in one tap. A saved "Under 5" once left the Videos chip looking broken, as no video was that short.
struct LengthHint: View {
    let hidden: Int
    let kind: Kind?
    @Binding var range: TimeRange

    var body: some View {
        EmptyState(kind == .video ? "No Videos at This Length" : "No Stories at This Length", systemImage: "clock",
                   message: "\(hidden) \(noun) at other lengths.") {
            Button("Show All Lengths") { range = .any }
                .buttonStyle(.secondary)
        }
    }

    private var noun: String {
        switch (kind, hidden) {
        case (.video, 1): "video"
        case (.video, _): "videos"
        case (_, 1): "story"
        default: "stories"
        }
    }
}
