import SwiftUI

/// The colors of a kind of file: four fish of the icon. They color the dial, the Compress button, the stage
/// and everything selected.
struct Theme: Equatable {
    /// The highlight, the color itself and its shade.
    let light: Color
    let base: Color
    let deep: Color
    /// For text on the window's background, where `base` may be too bright to read.
    let text: Color
    /// The tiles a file is made of while it's compressed, light and saturated; three shades of each.
    let pale: [RGB]
    let strong: [RGB]

    var gradient: [Color] { [light, base, deep] }

    struct RGB: Equatable {
        let red: Double, green: Double, blue: Double

        init(_ red: Double, _ green: Double, _ blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        var color: Color { Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255) }

        /// "#7A3FE4"
        var hex: String { String(format: "#%02X%02X%02X", Int(red), Int(green), Int(blue)) }

        /// The color `amount` (0 to 1) of the way to another one.
        func mixed(with other: RGB, _ amount: Double) -> RGB {
            RGB(
                red + (other.red - red) * amount, green + (other.green - green) * amount, blue + (other.blue - blue) * amount
            )
        }
    }

    init(light: RGB, base: RGB, deep: RGB, pale: [RGB], strong: [RGB]) {
        self.light = light.color
        self.base = base.color
        self.deep = deep.color
        self.pale = pale
        self.strong = strong
        text = Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor((isDark ? light : deep).color)
        })
    }

    static let purple = Theme(
        light: RGB(199, 143, 255), base: RGB(148, 84, 242), deep: RGB(107, 51, 209),
        pale: [RGB(232, 222, 251), RGB(222, 208, 249), RGB(212, 195, 247)],
        strong: [RGB(149, 102, 238), RGB(122, 63, 228), RGB(101, 48, 204)]
    )
    static let green = Theme(
        light: RGB(84, 214, 148), base: RGB(22, 168, 106), deep: RGB(8, 122, 78),
        pale: [RGB(214, 244, 227), RGB(197, 238, 215), RGB(180, 231, 204)],
        strong: [RGB(56, 189, 128), RGB(22, 160, 101), RGB(8, 128, 82)]
    )
    static let amber = Theme(
        light: RGB(255, 196, 64), base: RGB(232, 144, 10), deep: RGB(204, 112, 0),
        pale: [RGB(255, 239, 204), RGB(254, 230, 180), RGB(252, 221, 158)],
        strong: [RGB(247, 178, 45), RGB(235, 150, 14), RGB(211, 120, 0)]
    )
    static let red = Theme(
        light: RGB(255, 130, 116), base: RGB(232, 64, 74), deep: RGB(190, 24, 50),
        pale: [RGB(253, 222, 220), RGB(252, 207, 205), RGB(249, 191, 190)],
        strong: [RGB(240, 101, 99), RGB(228, 63, 72), RGB(196, 34, 56)]
    )
}

extension EnvironmentValues {
    /// The colors of the kind of file that is shown.
    @Entry var theme = Theme.purple
}
