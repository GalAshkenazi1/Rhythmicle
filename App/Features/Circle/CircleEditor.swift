import DrumCore
import SwiftUI

/// The large circle: shows the box on screen with its playhead, and takes taps and drags.
struct CircleEditor: View {
    let model: AppModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Told apart by where it began, because a drag that the system breaks off has no end.
    @State private var drag: (start: CGPoint, hit: AppModel.HitDrag?)?

    var body: some View {
        let box = model.box
        GeometryReader { geometry in
            let layout = CircleLayout(size: geometry.size, ringCount: box.rings.count)
            picture(of: box)
                .contentShape(Rectangle())
                // Only one of the two can happen. The drag also takes part outside velocity mode, so that a finger that
                // slides does not toggle anything.
                .gesture(velocityDrag(layout).exclusively(before: tap(layout)))
                .accessibilityChildren { rings(of: box, layout: layout) }
        }
    }

    private func picture(of box: Box) -> some View {
        let cursor = StepTarget(ring: model.selectedRingIndex, step: model.cursorStep)
        let isPlaying = model.isPlaying
        return TimelineView(.animation(paused: !isPlaying)) { _ in
            let playback = model.playback
            let heard = playback.heard.flatMap { $0.boxID == box.id ? $0 : nil }
            let flashes = heard.map { box.flashes(at: $0, loops: playback.position.repeatsBox($0)) } ?? []
            ZStack {
                CenterGlow(box: box, flashes: flashes, reduceMotion: reduceMotion)
                // Equal from one frame to the next, so it is not drawn again.
                CircleCanvas(box: box, detail: .editor(selectedRing: cursor.ring, isPlaying: isPlaying)).equatable()
                CircleMotion(box: box, cursor: cursor, heard: heard, flashes: flashes, reduceMotion: reduceMotion)
            }
        }
    }

    private func tap(_ layout: CircleLayout) -> some Gesture {
        SpatialTapGesture().onEnded { model.tapCircle(at: $0.location, layout: layout) }
    }

    private func velocityDrag(_ layout: CircleLayout) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if drag?.start != value.startLocation {
                    drag = (value.startLocation, model.velocityDrag(from: value.startLocation, layout: layout))
                }
                if let hit = drag?.hit { model.drag(hit, verticalTravel: value.translation.height) }
            }
            .onEnded { _ in drag = nil }
    }

    /// For VoiceOver: one element per ring. Swiping up and down moves the step cursor, a double tap toggles the step.
    private func rings(of box: Box, layout: CircleLayout) -> some View {
        ZStack {
            ForEach(Array(box.rings.enumerated()), id: \.element.id) { index, ring in
                let isSelected = index == model.selectedRingIndex
                let diameter = 2 * layout.radius(forRing: index)
                Circle()
                    .frame(width: diameter, height: diameter)
                    .accessibilityElement()
                    .accessibilityIdentifier("Circle ring \(index + 1)")
                    .accessibilityLabel(ring.voice.displayName)
                    .accessibilityValue((isSelected ? ring.spokenStep(model.cursorStep) + ". " : "") + ring.spokenHits)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityAdjustableAction { direction in
                        model.selectedRingIndex = index
                        model.moveCursor(by: direction == .increment ? 1 : -1)
                    }
                    .accessibilityAction { onStep(of: index) { model.toggleCursorStep() } }
                    .accessibilityAction(named: "Louder") { onStep(of: index) { model.changeCursorVelocity(by: 0.1) } }
                    .accessibilityAction(named: "Softer") { onStep(of: index) { model.changeCursorVelocity(by: -0.1) } }
            }
        }
        .frame(width: 2 * layout.center.x, height: 2 * layout.center.y)
    }

    private func onStep(of ring: Int, _ action: () -> Void) {
        model.selectedRingIndex = ring
        action()
    }
}
