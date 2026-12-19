import DrumCore
import SwiftUI

/// Swing and humanize of the box on screen.
struct FeelSheet: View {
    let model: AppModel

    var body: some View {
        SheetFrame(title: "Feel") {
            VStack(spacing: 16) {
                row("Swing", \.swing, in: Limits.swing)
                row("Humanize timing", \.humanizeTiming, in: Limits.humanize)
                row("Humanize velocity", \.humanizeVelocity, in: Limits.humanize)
            }
        }
    }

    private func row(_ title: String, _ value: WritableKeyPath<Feel, Double>, in range: ClosedRange<Double>) -> some View {
        let percent = "\(Int((model.box.feel[keyPath: value] * 100).rounded()))%"
        return VStack(spacing: 4) {
            HStack {
                Text(title).bold()
                Spacer()
                Text(percent).monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: Binding { model.box.feel[keyPath: value] } set: {
                var feel = model.box.feel
                // Whole percents. With `step:` the slider would draw a hundred marks.
                feel[keyPath: value] = ($0 * 100).rounded() / 100
                model.setFeel(feel)
            }, in: range) { Text(title) }
                .tint(Theme.color(for: .closedHat))
                .accessibilityValue(percent)
        }
    }
}

struct MeterSheet: View {
    let model: AppModel

    var body: some View {
        SheetFrame(title: "Meter") {
            HStack(spacing: 8) {
                Picker("Beats", selection: part(\.beats)) {
                    ForEach(Limits.meterBeats, id: \.self) { Text("\($0)").tag($0) }
                }
                Text("/").accessibilityHidden(true)
                Picker("Unit", selection: part(\.unit)) {
                    ForEach([2, 4, 8, 16], id: \.self) { Text("\($0)").tag($0) }
                }
            }
            .numberWheel()
        }
    }

    private func part(_ part: WritableKeyPath<Meter, Int>) -> Binding<Int> {
        Binding { model.box.meter[keyPath: part] } set: {
            var meter = model.box.meter
            meter[keyPath: part] = $0
            model.setMeter(meter)
        }
    }
}

struct TempoSheet: View {
    let model: AppModel

    var body: some View {
        SheetFrame(title: "Tempo") {
            Picker("BPM", selection: Binding { Int(model.bpm.rounded()) } set: { model.setBPM(Double($0)) }) {
                ForEach(Int(Limits.bpm.lowerBound)...Int(Limits.bpm.upperBound), id: \.self) { Text("\($0)").tag($0) }
            }
            .numberWheel()
        }
    }
}

/// A title, a way out, and no more height than needed.
private struct SheetFrame<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(title).font(Theme.Typography.title())
                Spacer()
                Button("Done") { dismiss() }
                    .bold()
                    .frame(minWidth: Theme.hitSize, minHeight: Theme.hitSize)
            }
            content
        }
        .padding(24)
        .frame(idealWidth: 400)
        .presentationSizing(.fitted)
    }
}

private extension View {
    /// The Mac has no wheels.
    @ViewBuilder func numberWheel() -> some View {
        #if os(iOS)
        pickerStyle(.wheel)
        #else
        pickerStyle(.menu)
        #endif
    }
}
