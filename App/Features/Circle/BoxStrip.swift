import DrumCore
import SwiftUI

/// The song's boxes as small circles. A solid border marks the box that is heard, a dashed one the box that comes next.
struct BoxStrip: View {
    let model: AppModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let boxes = model.song.boxes, shown = model.selectedBoxID, isPlaying = model.isPlaying
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying)) { _ in
                    let playback = model.playback
                    HStack(spacing: 8) {
                        ForEach(boxes) { box in
                            BoxTile(box: box, state: playback.state(of: box.id, shown: shown), isShown: box.id == shown) {
                                model.tapBox(box.id)
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: shown) { _, id in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { scroll.scrollTo(id) }
            }
        }
    }
}

private struct BoxTile: View {
    let box: Box
    let state: Playback.BoxState
    let isShown: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                CircleCanvas(box: box, detail: .thumbnail)
                    .equatable()
                    .frame(width: 52, height: 52)
                HStack(spacing: 4) {
                    Text(box.name).bold().lineLimit(1)
                    // Otherwise the border says it already.
                    if isShown, state == .plain { Image(systemName: "eye") }
                }
                .font(Theme.Typography.caption())
                .foregroundStyle(isShown || state == .current ? Theme.text : Theme.muted)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .modifier(PanelStyle(isSelected: isShown, border: border, isDashed: state == .next))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Box \(box.name)")
        .accessibilityValue([state == .current ? "Current" : state == .next ? "Next" : nil, isShown ? "on screen" : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }

    private var border: Color? {
        switch state {
        case .plain: nil
        case .current: Theme.text
        case .next: Theme.color(for: .snare)
        }
    }
}

/// The precise way to a step, when steps are too close for a finger: back, toggle, forward on the selected ring.
struct StepButtons: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            IconButton("Previous step", systemImage: "chevron.left") { model.moveCursor(by: -1) }
                .buttonRepeatBehavior(.enabled)
            IconButton("Toggle step", systemImage: model.ring.hit(at: model.cursorStep) == nil ? "plus.square" : "minus.square") {
                model.toggleCursorStep()
            }
            .accessibilityValue("\(model.ring.voice.displayName), \(model.ring.spokenStep(model.cursorStep))")
            IconButton("Next step", systemImage: "chevron.right") { model.moveCursor(by: 1) }
                .buttonRepeatBehavior(.enabled)
        }
        .font(.title3)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) // Larger icons would fill their buttons.
        .padding(.horizontal, 4)
        .modifier(PanelStyle(isSelected: true, radius: 12))
    }
}
