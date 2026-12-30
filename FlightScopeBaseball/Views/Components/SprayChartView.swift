import SwiftUI

/// A ballpark drawn from the hitter's own field dimensions, with a dot for
/// every batted ball where it came down.
///
/// This is the "where am I hitting it" screen, so it is drawn to scale rather
/// than schematically: the fence really is at the distances the hitter entered,
/// and a ball plotted past it really did carry that far.
struct SprayChartView: View {
    let swings: [BaseballSwing]
    let field: FieldDimensions
    let level: HitterLevel
    var highlighted: BaseballSwing.ID?
    var showTrajectory: Bool = false
    var onSelect: ((BaseballSwing) -> Void)?

    /// A little breathing room past the deepest fence so home runs land inside
    /// the view instead of being clipped at the edge.
    private var maxRange: Double { field.maxDistance * 1.18 }

    var body: some View {
        GeometryReader { geometry in
            let layout = Layout(size: geometry.size, maxRange: maxRange)
            ZStack {
                Canvas { context, _ in
                    drawField(context: context, layout: layout)
                    if showTrajectory { drawTrajectories(context: context, layout: layout) }
                    drawSwings(context: context, layout: layout)
                }
                // A transparent tap layer, so dots stay hit-testable without
                // making the Canvas itself interactive.
                if onSelect != nil {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { location in select(at: location, layout: layout) }
                }
            }
        }
        .aspectRatio(1.25, contentMode: .fit)
        .background(Color.black.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Layout

    /// Maps field feet to view points. Home plate sits near the bottom centre
    /// and center field runs straight up.
    private struct Layout {
        let origin: CGPoint
        let scale: Double

        init(size: CGSize, maxRange: Double) {
            // The fair-territory wedge spans ±45°, so it is √2·range wide and
            // one range tall. Fit whichever dimension binds.
            let bottomInset = size.height * 0.06
            let usableHeight = size.height - bottomInset
            let scaleX = size.width / (maxRange * 2 * sin(.pi / 4) * 1.06)
            let scaleY = usableHeight / maxRange
            scale = min(scaleX, scaleY)
            origin = CGPoint(x: size.width / 2, y: size.height - bottomInset)
        }

        func point(x: Double, y: Double) -> CGPoint {
            CGPoint(x: origin.x + x * scale, y: origin.y - y * scale)
        }

        /// Field point at a polar position: distance out along a spray angle.
        func point(distance: Double, angleDeg: Double) -> CGPoint {
            let radians = angleDeg * .pi / 180
            return point(x: distance * sin(radians), y: distance * cos(radians))
        }
    }

    // MARK: - Field

    private func drawField(context: GraphicsContext, layout: Layout) {
        // Fair territory: the wedge between the foul lines, out to the fence.
        var fair = Path()
        fair.move(to: layout.point(x: 0, y: 0))
        for angle in stride(from: -45.0, through: 45.0, by: 1.0) {
            fair.addLine(to: layout.point(distance: field.fenceDistance(atSprayAngle: angle),
                                          angleDeg: angle))
        }
        fair.closeSubpath()
        context.fill(fair, with: .linearGradient(
            Gradient(colors: [Theme.grassLight, Theme.grass]),
            startPoint: layout.point(x: 0, y: maxRange),
            endPoint: layout.point(x: 0, y: 0)
        ))

        // Infield dirt: an arc out to roughly the edge of the skin, plus the
        // diamond itself.
        var infield = Path()
        infield.move(to: layout.point(x: 0, y: 0))
        let dirtRadius = field.basePathFeet * 1.75
        for angle in stride(from: -45.0, through: 45.0, by: 2.0) {
            infield.addLine(to: layout.point(distance: dirtRadius, angleDeg: angle))
        }
        infield.closeSubpath()
        context.fill(infield, with: .color(Theme.dirt.opacity(0.55)))

        // Base paths.
        let base = field.basePathFeet
        let corner = base / 2.0.squareRoot()
        var diamond = Path()
        diamond.move(to: layout.point(x: 0, y: 0))
        diamond.addLine(to: layout.point(x: corner, y: corner))
        diamond.addLine(to: layout.point(x: 0, y: base * 2.0.squareRoot()))
        diamond.addLine(to: layout.point(x: -corner, y: corner))
        diamond.closeSubpath()
        context.stroke(diamond, with: .color(Theme.chalk), lineWidth: 1.5)

        // Distance rings, labelled in feet up the center-field line.
        let ringSpacing = maxRange < 300 ? 50.0 : 100.0
        for distance in stride(from: ringSpacing, through: maxRange, by: ringSpacing) {
            var ring = Path()
            for (index, angle) in stride(from: -45.0, through: 45.0, by: 2.0).enumerated() {
                let point = layout.point(distance: distance, angleDeg: angle)
                index == 0 ? ring.move(to: point) : ring.addLine(to: point)
            }
            context.stroke(ring, with: .color(.white.opacity(0.16)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
            context.draw(
                Text("\(Int(distance))").font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45)),
                at: layout.point(distance: distance, angleDeg: 3), anchor: .leading
            )
        }

        // Foul lines, drawn past the fence so foul balls have somewhere to sit.
        for angle in [-45.0, 45.0] {
            var line = Path()
            line.move(to: layout.point(x: 0, y: 0))
            line.addLine(to: layout.point(distance: maxRange, angleDeg: angle))
            context.stroke(line, with: .color(Theme.chalk), lineWidth: 1.5)
        }

        // The wall.
        var fence = Path()
        for (index, angle) in stride(from: -45.0, through: 45.0, by: 1.0).enumerated() {
            let point = layout.point(distance: field.fenceDistance(atSprayAngle: angle),
                                     angleDeg: angle)
            index == 0 ? fence.move(to: point) : fence.addLine(to: point)
        }
        context.stroke(fence, with: .color(Theme.fence.opacity(0.9)), lineWidth: 2.5)

        // Call out the three distances every hitter knows by heart.
        let callouts: [(Double, Double)] = [
            (-45, field.leftFieldLine), (0, field.centerField), (45, field.rightFieldLine)
        ]
        for (angle, distance) in callouts {
            let anchor: UnitPoint = angle < 0 ? .topLeading : (angle > 0 ? .topTrailing : .top)
            context.draw(
                Text("\(Int(distance))").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7)),
                at: layout.point(distance: distance * 1.04, angleDeg: angle * 0.95),
                anchor: anchor
            )
        }
    }

    // MARK: - Swings

    private func drawTrajectories(context: GraphicsContext, layout: Layout) {
        for swing in swings where swing.id == highlighted {
            var path = Path()
            for (index, point) in swing.flight.path.enumerated() {
                let viewPoint = layout.point(x: point.x, y: point.y)
                index == 0 ? path.move(to: viewPoint) : path.addLine(to: viewPoint)
            }
            context.stroke(path, with: .color(Theme.exitVelocityColor(swing.exitVelocityMPH, for: level)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 3]))
        }
    }

    private func drawSwings(context: GraphicsContext, layout: Layout) {
        for swing in swings {
            let point = layout.point(x: swing.flight.landingX, y: swing.flight.landingY)
            let isHighlighted = swing.id == highlighted
            let radius: Double = isHighlighted ? 7 : 4.5
            let color = Theme.exitVelocityColor(swing.exitVelocityMPH, for: level)
            let rect = CGRect(x: point.x - radius, y: point.y - radius,
                              width: radius * 2, height: radius * 2)

            if swing.flight.isHomeRun {
                // Home runs get a ring so they read at a glance in a busy chart.
                context.stroke(Path(ellipseIn: rect.insetBy(dx: -3, dy: -3)),
                               with: .color(.white.opacity(0.9)), lineWidth: 1.5)
            }
            context.fill(Path(ellipseIn: rect),
                         with: .color(swing.flight.isFoul ? color.opacity(0.35) : color))
            context.stroke(Path(ellipseIn: rect),
                           with: .color(.black.opacity(0.5)), lineWidth: 0.75)

            if isHighlighted {
                context.stroke(Path(ellipseIn: rect.insetBy(dx: -6, dy: -6)),
                               with: .color(.white), lineWidth: 2)
            }
        }
    }

    private func select(at location: CGPoint, layout: Layout) {
        guard let onSelect else { return }
        let hits = swings.compactMap { swing -> (BaseballSwing, Double)? in
            let point = layout.point(x: swing.flight.landingX, y: swing.flight.landingY)
            let distance = Double(hypot(point.x - location.x, point.y - location.y))
            return distance < 22 ? (swing, distance) : nil
        }
        if let closest = hits.min(by: { $0.1 < $1.1 })?.0 { onSelect(closest) }
    }
}

/// Legend for the exit-velocity colour ramp.
struct ExitVelocityLegend: View {
    let level: HitterLevel

    var body: some View {
        HStack(spacing: 8) {
            Text("\(Int(level.hardHitMPH * 0.55)) mph").font(.caption2).foregroundStyle(.secondary)
            LinearGradient(
                colors: [0.55, 0.78, 0.92, 1, 1.1, 1.2].map { Theme.exitVelocityColor(level.hardHitMPH * $0, for: level) },
                startPoint: .leading, endPoint: .trailing
            )
            .frame(height: 6)
            .clipShape(Capsule())
            Text("\(Int(level.hardHitMPH * 1.2))+").font(.caption2).foregroundStyle(.secondary)
        }
    }
}
