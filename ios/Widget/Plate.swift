import SwiftUI

/// The "engraved plate" home-screen theme, in the app icon's colors: its deep teal tile, a sage
/// frame, brass hairlines, a vermilion pip, bone and muted serif text.
/// These six values are the only colors Sprig still names itself: SharedUI's Sprig theme has no plate extras yet.
enum Plate {
    static let ink = Color(red: 0x0F / 255, green: 0x23 / 255, blue: 0x21 / 255)
    static let brass = Color(red: 0xC9 / 255, green: 0xA8 / 255, blue: 0x5C / 255)
    static let sage = Color(red: 0x6A / 255, green: 0xA8 / 255, blue: 0x9A / 255)
    static let vermilion = Color(red: 0xCF / 255, green: 0x6F / 255, blue: 0x45 / 255)
    static let bone = Color(red: 0xE8 / 255, green: 0xDC / 255, blue: 0xC0 / 255)
    static let muted = Color(red: 0x8D / 255, green: 0x8A / 255, blue: 0x80 / 255)
}
