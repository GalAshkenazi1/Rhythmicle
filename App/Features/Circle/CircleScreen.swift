import DrumCore
import SwiftUI

/// The editor: title, circle, the song's boxes with the step buttons, and the transport. The circle gets all the height
/// that the others leave.
struct CircleScreen: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            SongTitle(name: model.song.name, genre: model.genre, boxName: model.box.name)
                .padding(.horizontal, 24)
            CircleEditor(model: model)
                .frame(minHeight: 200)
                .background { BoxBackground(tint: model.box.tint) }
                .zIndex(-1) // The background reaches behind the others.
            HStack(spacing: 8) {
                BoxStrip(model: model)
                StepButtons(model: model)
            }
            .padding(.horizontal, 24)
            TransportBar(model: model)
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Theme.ground.ignoresSafeArea() }
    }
}

private struct SongTitle: View {
    let name: String
    let genre: String?
    let boxName: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // As in the mock-ups. Question 18d: `.textCase(.uppercase)` here for capitals, as in the videos.
            Text(name)
                .font(Theme.Typography.title())
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text(genre.map { "\($0), box \(boxName)" } ?? "Box \(boxName)")
                .font(Theme.Typography.caption())
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The box's tint around the circle's centre. As large as its fade, whatever the size of the circle.
private struct BoxBackground: View {
    let tint: UInt32?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Theme.background(tint: tint)
            .id(tint)
            .transition(.opacity)
            .frame(width: 1_200, height: 1_200)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: tint)
            .allowsHitTesting(false)
    }
}
