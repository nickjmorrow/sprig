import SharedUI
import SwiftUI

/// The plate's type, and the one colour it takes from the Sprig theme beside SharedUI's `PlateInk`: the vermilion pip
/// at the end of a progress rule. Its fonts are fixed sizes: the widget is one drawing on a design grid.
enum Plate {
    static let vermilion = ThemeExtra("ember")

    static func title(_ size: CGFloat) -> Font { .drawing(size: size, weight: .semibold, design: .serif) }
    static let meta = Font.drawing(size: 11, design: .serif).italic()
}
