import DrumCore
import SwiftUI

/// Play, tempo, meter, feel and velocity mode.
struct TransportBar: View {
    private enum Sheet: String, Identifiable {
        case tempo, meter, feel
        var id: Self { self }
    }

    let model: AppModel

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: Sheet?
    @State private var tempoDrag: TempoDrag?
    /// The system may break a drag off. Then it has no end, but this still becomes false.
    @GestureState private var isDraggingTempo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("Playback problem")
            }
            if typeSize.isAccessibilitySize {
                HStack(spacing: 8) { playButton; tempoTile; meterTile }
                HStack(spacing: 8) { feelTile; velocityTile }
            } else {
                HStack(spacing: 8) { playButton; tempoTile; meterTile; feelTile; velocityTile }
            }
        }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .tempo: TempoSheet(model: model)
                case .meter: MeterSheet(model: model)
                case .feel: FeelSheet(model: model)
                }
            }
            .presentationBackground(Theme.panel)
        }
    }

    private var playButton: some View {
        Button {
            if model.isPlaying { model.stop() } else { model.play() }
        } label: {
            Image(systemName: model.isPlaying ? "stop.fill" : "play.fill")
                .font(.system(size: 24))
                .foregroundStyle(Theme.ground)
                .frame(width: 60, height: 60)
                .background(Theme.text, in: Circle())
        }
        .buttonStyle(PressStyle())
        .padding(.trailing, 4)
        .accessibilityLabel(model.isPlaying ? "Stop" : "Play")
    }

    /// Tap for the wheel, drag sideways for a little faster or slower.
    private var tempoTile: some View {
        Button { sheet = .tempo } label: {
            TransportTile(isActive: tempoDrag != nil) {
                Text(model.bpm, format: .number.precision(.fractionLength(0))).numeralStyle(size: 34)
            } caption: {
                PlaybackCaption(model: model)
            }
        }
        .buttonStyle(PressStyle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 8)
                .updating($isDraggingTempo) { _, isDragging, _ in isDragging = true }
                .onChanged { value in
                    let drag = tempoDrag ?? TempoDrag(start: model.bpm)
                    tempoDrag = drag
                    model.setBPM(drag.bpm(horizontalTravel: value.translation.width))
                })
        .onChange(of: isDraggingTempo) { if !isDraggingTempo { tempoDrag = nil } }
        .accessibilityLabel("Tempo")
        .accessibilityValue("\(Int(model.bpm.rounded())) BPM")
        .accessibilityAdjustableAction { model.setBPM(model.bpm + ($0 == .increment ? 1 : -1)) }
    }

    private var meterTile: some View {
        Button { sheet = .meter } label: {
            TransportTile {
                Text(model.box.meter.description).numeralStyle(size: 34)
            } caption: {
                Text("Meter")
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Meter")
        .accessibilityValue(model.box.meter.description)
    }

    private var feelTile: some View {
        Button { sheet = .feel } label: {
            TransportTile { Text("Feel").bold() } caption: { Text(model.box.feel.summary) }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Feel")
        .accessibilityValue(model.box.feel.summary)
    }

    private var velocityTile: some View {
        Button { model.velocityMode.toggle() } label: {
            TransportTile(isActive: model.velocityMode) {
                Text("Velocity").bold()
            } caption: {
                Text(model.velocityMode ? "Drag a hit" : "Off")
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Velocity mode")
        .accessibilityValue(model.velocityMode ? "On" : "Off")
        .accessibilityHint("Drag a hit up or down to change how loud it is")
    }
}

/// The position has to be asked for, so while playing this looks ten times a second.
private struct PlaybackCaption: View {
    let model: AppModel

    var body: some View {
        let isPlaying = model.isPlaying
        TimelineView(.animation(minimumInterval: 0.1, paused: !isPlaying)) { _ in
            Text(model.playbackCaption)
                .accessibilityIdentifier("Playback status")
        }
    }
}

private struct TransportTile<Value: View, Caption: View>: View {
    var isActive = false
    @ViewBuilder let value: Value
    @ViewBuilder let caption: Caption

    var body: some View {
        VStack(spacing: 0) {
            value
            caption
                .font(Theme.Typography.caption())
                .foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 64)
        .modifier(PanelStyle(isSelected: true, border: isActive ? Theme.text : nil))
    }
}
