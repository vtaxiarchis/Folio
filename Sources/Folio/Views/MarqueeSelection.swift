import Combine
import SwiftUI

enum FileAreaCoordinateSpace {
    static let name = "folio.fileArea"
}

/// Collects the on-screen frame of every visible file row / icon cell in the file area's
/// coordinate space so rubber-band selection can hit-test against them.
struct ItemFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [URL: CGRect] { [:] }

    static func reduce(value: inout [URL: CGRect], nextValue: () -> [URL: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Mutable state for an in-progress rubber-band (marquee) selection drag.
final class MarqueeState: ObservableObject {
    /// Current selection rectangle in file-area coordinates; publishing it draws the overlay.
    @Published var rect: CGRect?

    var startPoint: CGPoint?
    var isActive = false
    var additive = false
    var baseSelection: Set<URL> = []

    func reset() {
        rect = nil
        startPoint = nil
        isActive = false
        additive = false
        baseSelection = []
    }
}
