import DrumCore
import SwiftUI

/// One lane per ring of the box on screen, the outermost first.
struct RingLaneList: View {
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(model.box.rings.enumerated()), id: \.element.id) { index, ring in
                    RingLane(model: model, index: index, ring: ring)
                }
                if model.canAddRing { addButton }
            }
            .padding(12)
        }
    }

    private var addButton: some View {
        Menu {
            VoiceButtons { model.addRing(voice: $0) }
        } label: {
            Label("Add ring", systemImage: "plus")
                .frame(maxWidth: .infinity, minHeight: Theme.hitSize)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.muted)
    }
}

private struct RingLane: View {
    let model: AppModel
    let index: Int
    let ring: Ring

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isSelected = index == model.selectedRingIndex
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            name
            controls
        }
        .padding(.leading, 12)
        .padding(.vertical, 8)
        .modifier(PanelStyle(isSelected: isSelected, border: isSelected ? Theme.color(for: ring.voice) : nil))
        .onTapGesture { model.selectedRingIndex = index }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("Lane \(index + 1)")
    }

    private var name: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Theme.color(for: ring.voice))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(ring.voice.displayName)
                    .bold()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(ring.isSoloed ? "Solo, \(ring.summary)" : ring.summary)
                    .font(Theme.Typography.caption())
                    .foregroundStyle(Theme.muted)
            }
        }
        .opacity(model.box.isAudible(ring: index) ? 1 : 0.6)
        .frame(maxWidth: .infinity, minHeight: Theme.hitSize, alignment: .leading)
        .contentShape(Rectangle())
        // Not on the whole lane: there a held − or + would open it, instead of repeating.
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(index == model.selectedRingIndex ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.selectedRingIndex = index }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            IconButton("Fewer steps", systemImage: "minus") { model.changeStepCount(ofRing: index, by: -1) }
                .buttonRepeatBehavior(.enabled)
                .disabled(ring.stepCount <= Limits.stepCount.lowerBound)
            Text("\(ring.stepCount)")
                .bold()
                .monospacedDigit()
                .frame(minWidth: 24)
                .accessibilityLabel("\(ring.stepCount) steps")
            IconButton("More steps", systemImage: "plus") { model.changeStepCount(ofRing: index, by: 1) }
                .buttonRepeatBehavior(.enabled)
                .disabled(ring.stepCount >= Limits.stepCount.upperBound)
            IconButton(ring.isMuted ? "Unmute" : "Mute", systemImage: ring.isMuted ? "speaker.slash" : "speaker.wave.2") {
                model.toggleMute(ofRing: index)
            }
            .foregroundStyle(ring.isMuted ? Theme.text : Theme.muted)
        }
    }

    @ViewBuilder private var menu: some View {
        Menu("Voice", systemImage: "music.note") {
            VoiceButtons(current: ring.voice) { model.setVoice($0, ofRing: index) }
        }
        Picker("Style", systemImage: "hexagon", selection: Binding { ring.style } set: { model.setStyle($0, ofRing: index) }) {
            Text("Shape").tag(RingStyle.shape)
            Text("Dots").tag(RingStyle.dots)
        }
        .pickerStyle(.menu)
        Toggle("Solo", systemImage: "headphones", isOn: Binding { ring.isSoloed } set: { _ in
            model.toggleSolo(ofRing: index)
        })
        // A box keeps at least one ring.
        Button("Delete ring", systemImage: "trash", role: .destructive) { model.deleteRing(index) }
            .disabled(model.box.rings.count == 1)
    }
}

private struct VoiceButtons: View {
    var current: VoiceRole?
    let choose: (VoiceRole) -> Void

    var body: some View {
        ForEach(VoiceRole.allCases, id: \.self) { voice in
            Button { choose(voice) } label: {
                if voice == current { Label(voice.displayName, systemImage: "checkmark") } else { Text(voice.displayName) }
            }
        }
    }
}
