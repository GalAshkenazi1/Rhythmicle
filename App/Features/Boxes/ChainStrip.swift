import DrumCore
import SwiftUI

/// Jam or Chain, and the chain itself. The entry that is heard is filled, and one with a play sign is where the chain
/// starts.
struct ChainStrip: View {
    let model: AppModel
    let playback: Playback

    var body: some View {
        let place = playback.chainPlace(in: model.song), first = model.firstChainEntry(playback)
        VStack(alignment: .leading, spacing: 12) {
            Picker("Play mode", selection: Binding { model.playMode } set: { model.setPlayMode($0) }) {
                Text("Jam").tag(PlayMode.jam)
                Text("Chain").tag(PlayMode.chain)
            }
            .pickerStyle(.segmented)
            HStack(alignment: .firstTextBaseline) {
                Text("Chain").bold().accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(model.song.chain.isEmpty ? "Add the boxes to play" : "Loops back to the start")
                    .font(Theme.Typography.caption())
                    .foregroundStyle(Theme.muted)
            }
            FlowLayout(spacing: 8) {
                ForEach(Array(model.song.chain.enumerated()), id: \.element.id) { index, entry in
                    ChainPill(model: model, index: index, entry: entry, isFirst: entry.id == first,
                              place: entry.id == place?.entryID ? place : nil)
                }
                addButton
            }
        }
    }

    private var addButton: some View {
        Menu {
            ForEach(model.song.boxes) { box in
                Button("\(box.name), \(box.meter.description)") {
                    model.edit { $0.appendChainEntry(boxID: box.id, repeats: 1) }
                }
            }
        } label: {
            Image(systemName: "plus")
                .frame(minWidth: Theme.hitSize, minHeight: Theme.hitSize)
                .modifier(AddStyle(radius: 12))
        }
        .accessibilityLabel("Add to chain")
    }
}

/// Tap to change it, drag onto another to move it there. No context menu: it would compete with the drag for a long press.
private struct ChainPill: View {
    let model: AppModel
    let index: Int
    let entry: ChainEntry
    let isFirst: Bool
    /// Only while this entry is heard.
    let place: ChainPlace?

    @State private var isEditing = false
    @State private var isTargeted = false

    private var name: String { model.song.box(entry.boxID)?.name ?? "" }
    private var isPlaying: Bool { place != nil }

    var body: some View {
        Button { isEditing = true } label: { label }
            .buttonStyle(PressStyle())
            .popover(isPresented: $isEditing) { editor }
            .draggable(entry.id.uuidString)
            .dropDestination(for: String.self) { items, _ in
                guard let from = model.song.chain.firstIndex(where: { $0.id.uuidString == items.first }) else { return false }
                model.edit { $0.moveChainEntry(from: from, to: index) }
                return true
            } isTargeted: { isTargeted = $0 }
            .accessibilityIdentifier("Chain \(index + 1)")
            .accessibilityLabel("\(name), \(entry.repeats == 1 ? "once" : "\(entry.repeats) times")")
            .accessibilityValue(place.map { "Playing, bar \($0.bar) of \($0.bars)" } ?? (isFirst ? "Plays first" : ""))
            .accessibilityActions { actions }
    }

    private var label: some View {
        HStack(spacing: 4) {
            if isFirst { Image(systemName: "play.fill").font(Theme.Typography.caption()) }
            Text(name).bold().lineLimit(1)
            Text("×\(entry.repeats)").font(Theme.Typography.caption()).monospacedDigit()
        }
        .foregroundStyle(isPlaying ? Theme.ground : Theme.text)
        .padding(.horizontal, 12)
        .frame(minHeight: Theme.hitSize)
        .background(isPlaying ? Theme.text : .clear, in: RoundedRectangle(cornerRadius: 12))
        .modifier(PanelStyle(isSelected: true, border: isFirst || isTargeted ? Theme.text : nil, radius: 12))
    }

    private var editor: some View {
        VStack(spacing: 8) {
            StepperRow(title: "Repeats", value: "\(entry.repeats)", canDecrease: entry.repeats > Limits.repeats.lowerBound,
                       canIncrease: entry.repeats < Limits.repeats.upperBound) { step in
                model.edit { $0.setRepeats(entry.repeats + step, at: index) }
            }
            // The way without dragging.
            HStack(spacing: 8) {
                IconButton("Move earlier", systemImage: "arrow.left") { move(by: -1) }
                    .disabled(index == 0)
                IconButton("Move later", systemImage: "arrow.right") { move(by: 1) }
                    .disabled(index == model.song.chain.count - 1)
                Spacer()
                Button("Remove", systemImage: "trash", role: .destructive, action: remove)
                    .frame(minHeight: Theme.hitSize)
            }
        }
        .padding(16)
        .frame(width: 280)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(Theme.panel)
    }

    @ViewBuilder private var actions: some View {
        if index > 0 { Button("Move earlier") { move(by: -1) } }
        if index < model.song.chain.count - 1 { Button("Move later") { move(by: 1) } }
        Button("Remove", action: remove)
    }

    private func remove() { model.edit { $0.removeChainEntry(at: index) } }
    private func move(by steps: Int) { model.edit { $0.moveChainEntry(from: index, to: index + steps) } }
}

/// Rows from the leading edge, as many as it takes.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(of: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(of: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(of subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = [], origin = CGPoint.zero, rowHeight: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing)
                rowHeight = 0
            }
            frames.append(CGRect(origin: origin, size: size))
            origin.x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }
}
