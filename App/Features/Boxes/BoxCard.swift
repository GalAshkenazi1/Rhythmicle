import DrumCore
import SwiftUI

/// A box of the song. Marked as in the strip under the circle: a solid border is heard, a dashed one comes next, and the
/// eye is on the box on screen when that is not the one that is heard. A long press opens its menu.
struct BoxCard: View {
    private enum Sheet: String, Identifiable {
        case tempo, colour
        var id: Self { self }
    }

    let model: AppModel
    let box: Box
    let playback: Playback

    @State private var sheet: Sheet?
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var isDeleting = false

    private var state: Playback.BoxState { playback.state(of: box.id, shown: model.selectedBoxID) }
    private var isShown: Bool { box.id == model.selectedBoxID }
    private var tempo: String { "\(box.meter), \(Int((box.bpmOverride ?? model.song.bpm).rounded())) BPM" }

    var body: some View {
        Button { model.tapBox(box.id) } label: { label }
            .buttonStyle(PressStyle())
            .contextMenu { menu }
            .accessibilityIdentifier("Card \(box.name)")
            .accessibilityLabel("Box \(box.name)")
            .accessibilityValue([tempo, status, isShown ? "on screen" : nil].compactMap { $0 }.joined(separator: ", "))
            .alert("Rename box \(box.name)", isPresented: $isRenaming) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { model.edit { $0.renameBox(box.id, to: newName) } }
            }
            .confirmationDialog("Delete box \(box.name)?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { model.edit { $0.deleteBox(box.id) } }
            } message: {
                if model.song.chain.contains(where: { $0.boxID == box.id }) { Text("It is also taken out of the chain.") }
            }
            .sheet(item: $sheet) { sheet in
                Group {
                    switch sheet {
                    case .tempo: BoxTempoSheet(model: model, box: model.song.box(box.id) ?? box)
                    case .colour: BoxColourSheet(model: model, box: model.song.box(box.id) ?? box)
                    }
                }
                .presentationBackground(Theme.panel)
            }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                Text(box.name)
                    .font(Theme.Typography.title())
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                Spacer(minLength: 0)
                CircleCanvas(box: box, detail: .thumbnail)
                    .equatable()
                    .frame(width: 64, height: 64)
            }
            Text(tempo)
                .bold()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            statusLine
                .font(Theme.Typography.caption())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(PanelStyle(isSelected: true, border: border, isDashed: state == .next))
    }

    @ViewBuilder private var statusLine: some View {
        if let status {
            Text(status).foregroundStyle(state == .next ? Theme.color(for: .snare) : Theme.text)
        } else if isShown, state == .plain {
            Label("On screen", systemImage: "eye").labelStyle(CloseLabelStyle())
        } else {
            Text(box.feel.summary).foregroundStyle(Theme.muted)
        }
    }

    /// Nil unless the box is heard or comes next.
    private var status: String? {
        switch state {
        case .plain: return nil
        case .next: return "Next, at bar end"
        case .current:
            guard let heard = playback.heard else { return nil }
            if heard.isCountIn { return "Count-in" }
            guard let place = playback.chainPlace(in: model.song), place.bars > 1 else { return "Playing" }
            return "Playing · bar \(place.bar) of \(place.bars)"
        }
    }

    private var border: Color? {
        switch state {
        case .plain: nil
        case .current: Theme.text
        case .next: Theme.color(for: .snare)
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Duplicate", systemImage: "plus.square.on.square") { model.addBox(duplicating: box.id) }
            .disabled(!model.canAddBox)
        Button("Rename…", systemImage: "pencil") {
            newName = box.name
            isRenaming = true
        }
        Button("Tempo…", systemImage: "metronome") { sheet = .tempo }
        Button("Colour…", systemImage: "paintpalette") { sheet = .colour }
        // A song keeps at least one box.
        Button("Delete…", systemImage: "trash", role: .destructive) { isDeleting = true }
            .disabled(model.song.boxes.count == 1)
    }
}

/// The icon as close to its text as in the box strip.
private struct CloseLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}

/// Whether the box has a tempo of its own, and which. Without one it plays at the song's.
private struct BoxTempoSheet: View {
    let model: AppModel
    let box: Box

    var body: some View {
        SheetFrame(title: "Tempo of \(box.name)") {
            VStack(spacing: 16) {
                Toggle("Own tempo", isOn: Binding { box.bpmOverride != nil } set: { isOn in
                    model.edit { $0.setBPMOverride(isOn ? $0.bpm : nil, boxID: box.id) }
                })
                .toggleStyle(CheckToggleStyle())
                // Always there, because the sheet keeps the height it opened with.
                Picker("BPM", selection: Binding { Int((box.bpmOverride ?? model.song.bpm).rounded()) } set: { bpm in
                    model.edit { $0.setBPMOverride(Double(bpm), boxID: box.id) }
                }) {
                    ForEach(Int(Limits.bpm.lowerBound)...Int(Limits.bpm.upperBound), id: \.self) { Text("\($0)").tag($0) }
                }
                .numberWheel()
                .disabled(box.bpmOverride == nil)
                .opacity(box.bpmOverride == nil ? 0.35 : 1)
            }
        }
    }
}

/// The tint around the circle.
private struct BoxColourSheet: View {
    let model: AppModel
    let box: Box

    var body: some View {
        SheetFrame(title: "Colour of \(box.name)") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                swatch("None", nil)
                ForEach(Theme.boxTints, id: \.rgb) { swatch($0.name, $0.rgb) }
            }
        }
    }

    private func swatch(_ name: String, _ tint: UInt32?) -> some View {
        let isChosen = box.tint == tint
        return Button { model.edit { $0.setTint(tint, boxID: box.id) } } label: {
            Text(name)
                .font(Theme.Typography.caption())
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Color(rgb: tint ?? Theme.RGB.ground), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(isChosen ? Theme.text : Theme.line, lineWidth: isChosen ? 2 : 1)
                }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
