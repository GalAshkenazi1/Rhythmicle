import DrumCore
import SwiftUI

/// The song's boxes as cards, the chain they can be played in, the tempo trainer and the count-in.
struct BoxesScreen: View {
    let model: AppModel

    /// What is heard, without the clock. The screen reads this, and is therefore built again only when something happens, not
    /// for each frame: menus and drags would not survive that.
    @State private var playback = Playback.stopped

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(hint)
                        .font(Theme.Typography.caption())
                        .foregroundStyle(Theme.muted)
                        // So that the cards stay where they are when it changes.
                        .lineLimit(2, reservesSpace: true)
                    BoxGrid(model: model, playback: playback)
                }
                ChainStrip(model: model, playback: playback)
                TempoTrainerCard(model: model, playback: playback)
                CountInPicker(model: model)
            }
            .padding([.horizontal, .bottom], 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { PlaybackWatcher(model: model, playback: $playback) }
    }

    private var hint: String {
        if !model.isPlaying { return "Tap a box to start with it. Hold it to rename, copy or delete it." }
        return model.playMode == .jam ? "Tap a box to play it next. It starts when the current bar ends."
            : "Tap a box to leave the chain and play it next."
    }
}

/// Looks at playback for each frame while playing, and tells when something has happened.
private struct PlaybackWatcher: View {
    let model: AppModel
    @Binding var playback: Playback

    var body: some View {
        let isPlaying = model.isPlaying
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying)) { _ in
            Color.clear.onChange(of: model.playback.withoutClock, initial: true) { _, new in playback = new }
        }
    }
}

private struct BoxGrid: View {
    let model: AppModel
    let playback: Playback

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(model.song.boxes) { BoxCard(model: model, box: $0, playback: playback) }
            if model.canAddBox { addButton }
        }
    }

    private var addButton: some View {
        Button { model.addBox() } label: {
            Image(systemName: "plus")
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 64, maxHeight: .infinity)
                .modifier(AddStyle(radius: 16))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Add box")
    }
}

/// The dashed outline of a place where something can be added.
struct AddStyle: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .foregroundStyle(Theme.muted)
            .overlay { shape.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
            .contentShape(shape)
    }
}

private struct CountInPicker: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Count-in").bold()
            Picker("Count-in", selection: Binding { model.song.countInBars } set: { bars in
                model.edit { $0.setCountInBars(bars) }
            }) {
                ForEach(Limits.countInBars, id: \.self) { Text($0 == 0 ? "Off" : $0 == 1 ? "1 bar" : "\($0) bars") }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// A setting with a button to either side of its value. They repeat while held.
struct StepperRow: View {
    let title: String
    let value: String
    let canDecrease: Bool
    let canIncrease: Bool
    /// The quick way, for a long range: what a tap on the value opens.
    var open: (() -> Void)?
    /// Gets −1 or 1.
    let change: (Int) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                controls
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 0)
                controls
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            IconButton("\(title), less", systemImage: "minus") { change(-1) }
                .buttonRepeatBehavior(.enabled)
                .disabled(!canDecrease)
            if let open {
                Button(action: open) {
                    valueText
                        .frame(minHeight: 32)
                        .modifier(PanelStyle(isSelected: true, radius: 8))
                        .frame(minHeight: Theme.hitSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(title) \(value)")
            } else {
                valueText.accessibilityLabel("\(title) \(value)")
            }
            IconButton("\(title), more", systemImage: "plus") { change(1) }
                .buttonRepeatBehavior(.enabled)
                .disabled(!canIncrease)
        }
    }
    private var valueText: some View {
        Text(value)
            .bold()
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 4)
            .frame(minWidth: 80)
    }
}
