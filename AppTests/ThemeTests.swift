import CoreText
import DrumCore
import SwiftUI
import Testing
@testable import DrumCircle

@Suite struct ThemeColourTests {
    @Test func contrastOfBlackOnWhiteIs21() {
        #expect(abs(Contrast.ratio(0x000000, 0xFFFFFF) - 21) < 0.001)
        #expect(abs(Contrast.ratio(0xFFFFFF, 0x000000) - 21) < 0.001, "The order does not matter")
        #expect(Contrast.ratio(0x808080, 0x808080) == 1)
        // A published pair: #777777 on white just misses the 4.5 for text.
        #expect(abs(Contrast.ratio(0x777777, 0xFFFFFF) - 4.478) < 0.001)
    }

    @Test func everyRoleHasAColour() {
        let families: [(colour: UInt32, roles: Set<VoiceRole>)] = [
            (0xFF6B4A, [.kick, .tomLow, .tomMid, .tomHigh]),
            (0xF7D354, [.snare, .rim]),
            (0xE879F9, [.clap]),
            (0x6FD3F0, [.closedHat, .openHat, .pedalHat, .ride, .crash, .shaker]),
            (0xA99BFF, [.cowbell, .clave, .click]),
        ]
        #expect(families.reduce(0) { $0 + $1.roles.count } == VoiceRole.allCases.count)
        for family in families {
            for role in family.roles { #expect(Theme.rgb(for: role) == family.colour, "\(role)") }
        }
    }

    @Test func surfacesAndTextKeepTheirColours() {
        #expect(Theme.RGB.ground == 0x16132B)
        #expect(Theme.RGB.panel == 0x211D3D)
        #expect(Theme.RGB.line == 0x3A3460)
        #expect(Theme.RGB.text == 0xF1EEFA)
        #expect(Theme.RGB.muted == 0xA9A3C7)
    }

    /// The colour on screen is the one the contrast was measured on.
    @Test func coloursAreDrawnAsMeasured() {
        let drawn = Theme.color(for: .kick).resolve(in: EnvironmentValues())
        #expect(abs(drawn.red - 1) < 0.002)
        #expect(abs(drawn.green - Float(0x6B) / 255) < 0.002)
        #expect(abs(drawn.blue - Float(0x4A) / 255) < 0.002)
        #expect(drawn.opacity == 1)
    }

    @Test func textContrastOnGroundAndPanel() {
        for text in [Theme.RGB.text, Theme.RGB.muted] {
            for surface in [Theme.RGB.ground, Theme.RGB.panel] {
                #expect(Contrast.ratio(text, surface) >= 4.5)
            }
        }
        #expect(Contrast.ratio(Theme.RGB.ground, Theme.RGB.text) >= 4.5, "The play button: ground on text")
    }

    @Test func textAndFamiliesStandOutOnEveryTint() throws {
        let presets = try PresetLibrary.load().map { ($0.id, try #require($0.makeSong().boxes[0].tint)) }
        for (name, tint) in presets + Theme.boxTints {
            #expect(Contrast.ratio(Theme.RGB.muted, tint) >= 4.5, "\(name)")
            for role in VoiceRole.allCases {
                #expect(Contrast.ratio(Theme.rgb(for: role), tint) >= 3, "\(role) on \(name)")
            }
        }
    }

    @Test func familyColoursVisibleOnGround() {
        for role in VoiceRole.allCases {
            #expect(Contrast.ratio(Theme.rgb(for: role), Theme.RGB.ground) >= 3, "\(role)")
        }
    }

    @Test func kickSnareHatDifferInLightness() {
        let kick = Contrast.luminance(Theme.rgb(for: .kick))
        let snare = Contrast.luminance(Theme.rgb(for: .snare))
        let hat = Contrast.luminance(Theme.rgb(for: .closedHat))
        #expect(abs(kick - snare) >= 0.05)
        #expect(abs(kick - hat) >= 0.05)
        #expect(abs(snare - hat) >= 0.05)
    }

    @Test func appIsDarkOnly() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIUserInterfaceStyle") as? String == "Dark")
    }
}

/// A font that can't be found is replaced without a word, so these look at the font that is really used, and at the
/// width of real text.
@MainActor @Suite struct ThemeFontTests {
    private typealias Typography = Theme.Typography

    @Test func archivoIsInTheApp() {
        for name in [Typography.textFontName, Typography.titleFontName] {
            let font = CTFontCreateWithName(name as CFString, 20, nil)
            #expect(CTFontCopyPostScriptName(font) as String == name)
            #expect(CTFontCopyFamilyName(font) as String == "Archivo")
        }
        // The licence travels with the font.
        #expect(Bundle.main.url(forResource: "OFL", withExtension: "txt") != nil)
    }

    @Test func textIsDrawnInArchivo() {
        func expected(_ name: String, _ size: CGFloat) -> CGFloat {
            width(Font(CTFontCreateWithName(name as CFString, size, nil)))
        }
        #expect(width(Typography.title()) == expected(Typography.titleFontName, 34))
        #expect(width(Typography.body()) == expected(Typography.textFontName, 17))
        #expect(width(Typography.caption()) == expected(Typography.textFontName, 13))
        #expect(width(Typography.body()) != width(.system(size: 17)))
    }

    @Test func numeralsAreCondensed() {
        let normal = width(Font(CTFontCreateWithName("ArchivoRoman-Bold" as CFString, 100, nil)))
        let condensed = width(Typography.numeral(size: 100))
        #expect(condensed < normal * 0.85, "\(condensed) against \(normal)")
        let font = Typography.numeralFont(size: 100)
        #expect(CTFontCopyFamilyName(font) as String == "Archivo")
    }

    /// So that the BPM doesn't jitter while it changes.
    @Test func numeralsAreEquallyWide() {
        let font = Typography.numeral(size: 100)
        #expect(width(font, "111") == width(font, "888"))
    }

    @Test func textFollowsDynamicType() {
        for font in [Typography.title(), Typography.body(), Typography.caption()] {
            #expect(width(font, at: .accessibility3) > width(font, at: .large) * 1.2)
        }
    }

    @Test func numeralsFollowDynamicTypeThroughTheModifier() {
        func size(_ type: DynamicTypeSize) -> CGFloat {
            measure(Text("165").numeralStyle(size: 28).dynamicTypeSize(type))
        }
        #expect(size(.large) == measure(Text("165").font(Typography.numeral(size: 28))))
        #expect(size(.accessibility3) > size(.large) * 1.2)
    }

    private func width(_ font: Font, _ text: String = "Amen break 0123456789",
                       at type: DynamicTypeSize = .large) -> CGFloat {
        measure(Text(text).font(font).dynamicTypeSize(type))
    }

    private func measure(_ view: some View) -> CGFloat {
        var width: CGFloat = 0
        ImageRenderer(content: view.fixedSize()).render { size, _ in width = size.width }
        return width
    }
}
