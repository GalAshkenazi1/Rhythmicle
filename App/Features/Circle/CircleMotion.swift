import DrumCore
import SwiftUI

/// The glow at the centre, brighter just after a kick.
struct CenterGlow: View {
    let box: Box
    let flashes: [HitFlash]
    let reduceMotion: Bool

    var body: some View {
        Canvas { context, size in
            let kick = flashes.filter { box.rings[$0.ring].voice == .kick }.map(\.progress).min()
            let pulse = reduceMotion ? 0 : 1 - (kick ?? 1)
            let layout = CircleLayout(size: size, ringCount: box.rings.count)
            context.fillGlow(at: layout.center, radius: 0.28 * layout.radius(forRing: 0),
                             color: Theme.color(for: .kick).opacity(0.25 + 0.25 * pulse))
        }
    }
}

/// What moves over the rings while playing, all of it worked out from the play position: flashes, ripples and the
/// playhead. The step cursor is here too, because it lies between them.
struct CircleMotion: View {
    let box: Box
    let cursor: StepTarget
    /// Nil if this box is not the one that is heard.
    let heard: HeardPosition?
    let flashes: [HitFlash]
    let reduceMotion: Bool

    var body: some View {
        Canvas { context, size in
            let layout = CircleLayout(size: size, ringCount: box.rings.count)
            let sizes = CircleSizes(layout: layout, ringCount: box.rings.count)
            for flash in flashes { draw(flash, in: context, layout: layout, sizes: sizes) }
            drawCursor(in: context, layout: layout, sizes: sizes)
            if let heard { drawPlayhead(heard, in: context, layout: layout, sizes: sizes) }
        }
    }

    private func draw(_ flash: HitFlash, in context: GraphicsContext, layout: CircleLayout, sizes: CircleSizes) {
        let ring = box.rings[flash.ring]
        let point = layout.point(ring: flash.ring, position: box.hitPositions(ring: flash.ring)[flash.hit],
                                 stepCount: ring.stepCount)
        let radius = sizes.hitRadius(ring: flash.ring, stepCount: ring.stepCount, style: ring.style)
        let fading = 1 - flash.progress
        let dot = Path.circle(point, radius * (reduceMotion ? 1 : 1 + 0.3 * fading))
        // Its own colour below, or the part that grows beyond the dot would turn grey as it fades.
        let opacity = CircleSizes.hitOpacity(velocity: ring.hits[flash.hit].velocity)
        context.fill(dot, with: .color(Theme.color(for: ring.voice).opacity(opacity)))
        context.fill(dot, with: .color(Theme.text.opacity(fading)))
        guard !reduceMotion else { return }
        let easedOut = 1 - fading * fading
        context.stroke(.circle(point, radius + 18 * easedOut),
                       with: .color(Theme.color(for: ring.voice).opacity(0.6 * fading)), lineWidth: 1.5)
    }

    private func drawCursor(in context: GraphicsContext, layout: CircleLayout, sizes: CircleSizes) {
        let ring = box.rings[cursor.ring]
        let hit = ring.hits.firstIndex { $0.step == cursor.step }
        let position = hit.map { box.hitPositions(ring: cursor.ring)[$0] } ?? Double(cursor.step)
        let point = layout.point(ring: cursor.ring, position: position, stepCount: ring.stepCount)
        let half = sizes.hitRadius(ring: cursor.ring, stepCount: ring.stepCount, style: ring.style) + 5
        let frame = Path(roundedRect: CGRect(x: point.x - half, y: point.y - half, width: 2 * half, height: 2 * half),
                         cornerRadius: 3)
        context.stroke(frame, with: .color(Theme.ground.opacity(0.8)), lineWidth: 4)
        context.stroke(frame, with: .color(Theme.text), lineWidth: 1.5)
    }

    /// It moves under Reduce Motion too, because it shows where the loop is, but without its tail; question 18e.
    private func drawPlayhead(_ heard: HeardPosition, in context: GraphicsContext, layout: CircleLayout,
                              sizes: CircleSizes) {
        let angle = CircleLayout.angle(beatInBar: heard.beatInBar, barLength: heard.barLength)
        let distance = 1.09 * sizes.radius
        let head = layout.center.moved(distance, towards: angle)
        if !reduceMotion {
            // SwiftUI measures angles from 3 o'clock.
            let end = Angle(radians: angle - .pi / 2), start = end - .degrees(36)
            let tail = Path { $0.addArc(center: layout.center, radius: distance, startAngle: start, endAngle: end,
                                        clockwise: false) }
            let gradient = Gradient(stops: [.init(color: Theme.text.opacity(0), location: 0),
                                            .init(color: Theme.text.opacity(0.7), location: 0.1),
                                            .init(color: Theme.text.opacity(0.7), location: 0.11),
                                            .init(color: Theme.text.opacity(0), location: 0.12)])
            context.stroke(tail, with: .conicGradient(gradient, center: layout.center, angle: start),
                           lineWidth: max(2, 0.05 * sizes.gap))
        }
        let line = Path {
            $0.move(to: layout.center)
            $0.addLine(to: head)
        }
        context.stroke(line, with: .color(Theme.text.opacity(0.5)), lineWidth: max(1.5, 0.02 * sizes.gap))
        context.fillGlow(at: head, radius: 0.11 * sizes.radius, color: Theme.text.opacity(0.7))
        context.fill(.circle(head, 0.035 * sizes.radius), with: .color(Theme.text))
    }
}
