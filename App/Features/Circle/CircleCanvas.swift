import DrumCore
import SwiftUI

/// A box's rings: everything that changes only with an edit. `CircleEditor` draws what moves on top.
///
/// Sizes and opacities are those of docs/design/visual-system.md.
struct CircleCanvas: View, Equatable {
    enum Detail: Equatable {
        case editor(selectedRing: Int, isPlaying: Bool)
        case thumbnail
    }

    let box: Box
    let detail: Detail

    nonisolated static func == (a: Self, b: Self) -> Bool { a.box == b.box && a.detail == b.detail }

    var body: some View {
        Canvas { context, size in
            let layout = CircleLayout(size: size, ringCount: box.rings.count, outerInset: detail == .thumbnail ? 4 : nil)
            let sizes = CircleSizes(layout: layout, ringCount: box.rings.count)
            if detail != .thumbnail { drawBezel(in: context, layout: layout, radius: sizes.radius) }
            for ring in box.rings.indices {
                var context = context
                context.opacity = box.isAudible(ring: ring) ? 1 : 0.35
                switch detail {
                case .editor(let selected, let isPlaying):
                    drawRing(ring, in: context, layout: layout, sizes: sizes, isSelected: ring == selected,
                             isPlaying: isPlaying)
                case .thumbnail:
                    drawSmallRing(ring, in: context, layout: layout, sizes: sizes)
                }
            }
        }
    }

    private func drawBezel(in context: GraphicsContext, layout: CircleLayout, radius: CGFloat) {
        let ticks = box.meter.bezelTicks
        for tick in 0..<ticks.count {
            let isBeat = tick % ticks.perBeat == 0
            let angle = CircleLayout.angle(beatInBar: Double(tick), barLength: Double(ticks.count))
            let inner = 1.09 * radius, length = (isBeat ? 0.05 : 0.025) * radius
            let line = Path {
                $0.move(to: layout.center.moved(inner, towards: angle))
                $0.addLine(to: layout.center.moved(inner + length, towards: angle))
            }
            context.stroke(line, with: .color(Theme.text.opacity(isBeat ? 0.6 : 0.3)), lineWidth: 1)
        }
    }

    private func drawRing(_ index: Int, in context: GraphicsContext, layout: CircleLayout, sizes: CircleSizes,
                          isSelected: Bool, isPlaying: Bool) {
        let ring = box.rings[index], color = Theme.color(for: ring.voice), gap = sizes.gap
        context.stroke(.circle(layout.center, layout.radius(forRing: index)),
                       with: .color(color.opacity(isSelected ? 0.5 : 0.3)), lineWidth: isSelected ? 1.5 : 1)

        var emptySteps = Path()
        for step in 0..<ring.stepCount where ring.hit(at: step) == nil {
            emptySteps.addPath(.circle(layout.point(ring: index, position: Double(step), stepCount: ring.stepCount),
                                       max(isSelected ? 2 : 1.5, 0.03 * gap)))
        }
        context.fill(emptySteps, with: .color(color.opacity((isPlaying ? 0.15 : 0.25) + (isSelected ? 0.15 : 0))))

        let points = box.hitPoints(ring: index, layout: layout)
        if ring.style == .shape {
            drawShape(points, in: context, color: color, lineWidth: max(1.5, 0.03 * gap))
        }
        let radius = sizes.hitRadius(ring: index, stepCount: ring.stepCount, style: ring.style)
        for (hit, point) in zip(ring.hits, points) {
            let opacity = CircleSizes.hitOpacity(velocity: hit.velocity)
            context.fillGlow(at: point, radius: 2.4 * radius, color: color.opacity(0.45 * opacity))
            context.fill(.circle(point, radius), with: .color(color.opacity(opacity)))
        }
    }

    private func drawSmallRing(_ index: Int, in context: GraphicsContext, layout: CircleLayout, sizes: CircleSizes) {
        let ring = box.rings[index], color = Theme.color(for: ring.voice)
        context.stroke(.circle(layout.center, layout.radius(forRing: index)), with: .color(color.opacity(0.3)),
                       lineWidth: 1)
        let points = box.hitPoints(ring: index, layout: layout)
        if ring.style == .shape { drawShape(points, in: context, color: color, lineWidth: 0.05 * sizes.radius) }
        let radius = sizes.thumbnailDotRadius(ring: index, stepCount: ring.stepCount)
        for (hit, point) in zip(ring.hits, points) {
            context.fill(.circle(point, 2 * radius), with: .color(color.opacity(0.18)))
            context.fill(.circle(point, radius),
                         with: .color(color.opacity(CircleSizes.hitOpacity(velocity: hit.velocity))))
        }
    }

    /// Two hits make a line, one hit only its dot.
    private func drawShape(_ points: [CGPoint], in context: GraphicsContext, color: Color, lineWidth: CGFloat) {
        guard points.count > 1 else { return }
        let path = Path {
            $0.addLines(points)
            if points.count > 2 { $0.closeSubpath() }
        }
        if points.count > 2 { context.fill(path, with: .color(color.opacity(0.12))) }
        context.stroke(path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
    }
}

extension CGPoint {
    /// Clockwise from 12 o'clock, like `CircleLayout.angle`.
    func moved(_ distance: CGFloat, towards angle: Double) -> CGPoint {
        CGPoint(x: x + distance * sin(angle), y: y - distance * cos(angle))
    }
}

extension Path {
    static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }
}

extension GraphicsContext {
    /// Fades to nothing at `radius`. A gradient, because blurring every dot would be too slow.
    func fillGlow(at center: CGPoint, radius: CGFloat, color: Color) {
        fill(.circle(center, radius), with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: center,
                                                            startRadius: 0, endRadius: radius))
    }
}
