import SharedUI
import SwiftUI

/// The widget's type beside SharedUI's `PlateInk` colours. Its fonts are fixed sizes: the widget is one drawing on a
/// design grid.
enum Plate {
    static func title(_ size: CGFloat) -> Font { .drawing(size: size, weight: .semibold, design: .serif) }
    static let meta = Font.drawing(size: 11, design: .serif).italic()
}
