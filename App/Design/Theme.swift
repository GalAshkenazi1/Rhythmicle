import CoreText
import DrumCore
import SwiftUI

/// The app's colours and type. Sizes, the circle's drawing rules and motion are in docs/design/visual-system.md.
enum Theme {
    /// The colours as 0xRRGGBB, for measuring contrast.
    enum RGB {
        static let ground: UInt32 = 0x16132B
        static let panel: UInt32 = 0x211D3D
        static let line: UInt32 = 0x3A3460
        static let text: UInt32 = 0xF1EEFA
        static let muted: UInt32 = 0xA9A3C7
    }

    static let ground = Color(rgb: RGB.ground)
    static let panel = Color(rgb: RGB.panel)
    /// Borders and dividers. Too faint to be the only sign of a state.
    static let line = Color(rgb: RGB.line)
    static let text = Color(rgb: RGB.text)
    static let muted = Color(rgb: RGB.muted)

    /// The smallest touch target, in points.
    static let hitSize: CGFloat = 44

    static func color(for role: VoiceRole) -> Color {
        Color(rgb: rgb(for: role))
    }

    /// One colour per voice family, as 0xRRGGBB.
    static func rgb(for role: VoiceRole) -> UInt32 {
        switch role {
        case .kick, .tomLow, .tomMid, .tomHigh: 0xFF6B4A // coral
        case .snare, .rim: 0xF7D354 // yellow
        case .clap: 0xE879F9 // magenta
        case .closedHat, .openHat, .pedalHat, .ride, .crash, .shaker: 0x6FD3F0 // cyan
        case .cowbell, .clave, .click: 0xA99BFF // lilac
        }
    }

    /// The tints a user can choose for a box, all from the presets.
    static let boxTints: [(name: String, rgb: UInt32)] = [
        ("Navy", 0x12264A), ("Teal", 0x0E2C38), ("Green", 0x10301F), ("Olive", 0x2A2E12),
        ("Amber", 0x3D2A0C), ("Rust", 0x3E1C10), ("Wine", 0x3A1030), ("Purple", 0x2A1640),
    ]

    /// The box's tint at the centre, fading into the ground colour. `radius` is where the fade ends: 600 suits an iPad,
    /// and three quarters of the width an iPhone.
    static func background(tint: UInt32?, radius: CGFloat = 600) -> RadialGradient {
        RadialGradient(colors: [Color(rgb: tint ?? RGB.ground), ground], center: .center, startRadius: 0,
                       endRadius: radius)
    }

    /// Archivo. Its widths are out of SwiftUI's reach: `.width(.condensed)` does nothing to it, without a warning.
    enum Typography {
        static let textFontName = "ArchivoRoman-Regular"
        static let titleFontName = "ArchivoRoman-ExtraBold"

        static func title() -> Font { .custom(titleFontName, size: 34, relativeTo: .largeTitle) }
        static func body() -> Font { .custom(textFontName, size: 17, relativeTo: .body) }
        static func caption() -> Font { .custom(textFontName, size: 13, relativeTo: .caption) }

        /// Bold condensed digits, all equally wide. The size is fixed: in a view use `numeralStyle(size:)`, which
        /// follows the user's text size.
        static func numeral(size: CGFloat) -> Font { Font(numeralFont(size: size)) }

        static func numeralFont(size: CGFloat) -> CTFont {
            let weightAxis = 0x77676874, widthAxis = 0x77647468 // 'wght' and 'wdth'
            let tabularDigits: [CFString: Any] = [kCTFontOpenTypeFeatureTag: "tnum", kCTFontOpenTypeFeatureValue: 1]
            let attributes: [CFString: Any] = [
                kCTFontNameAttribute: textFontName,
                kCTFontVariationAttribute: [weightAxis: 700, widthAxis: 75],
                kCTFontFeatureSettingsAttribute: [tabularDigits],
            ]
            return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attributes as CFDictionary),
                                                  size, nil)
        }
    }
}

extension View {
    /// Condensed numerals that follow Dynamic Type; `size` is the size at the default text size.
    func numeralStyle(size: CGFloat) -> some View {
        modifier(NumeralStyle(size: ScaledMetric(wrappedValue: size, relativeTo: .title)))
    }
}

private struct NumeralStyle: ViewModifier {
    @ScaledMetric var size: CGFloat

    init(size: ScaledMetric<CGFloat>) { _size = size }

    func body(content: Content) -> some View {
        content.font(Theme.Typography.numeral(size: size))
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}
