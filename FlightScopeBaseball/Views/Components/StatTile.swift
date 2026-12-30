import SwiftUI

struct StatTile: View {
    let label: String
    let value: String
    var unit: String?
    var accent: Color = .primary
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(accent)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let caption {
                Text(caption).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The big exit-velocity readout on the live screen. Sized to be legible from
/// wherever the iPad is propped up in the cage.
struct HeroMetric: View {
    let value: Double?
    let label: String
    let unit: String
    let level: HitterLevel

    var body: some View {
        VStack(spacing: 0) {
            Text(label.uppercased())
                .font(.subheadline.weight(.bold))
                .tracking(2)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value.map { $0.formatted(decimals: 1) } ?? "—")
                    .font(.system(size: 88, weight: .heavy, design: .rounded))
                    .foregroundStyle(value.map { Theme.exitVelocityColor($0, for: level) } ?? .secondary)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(unit).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }
}

/// Horizontal bar for a 0–1 share, used for the pull/center/oppo split.
struct ShareBar: View {
    struct Segment: Identifiable {
        let id = UUID()
        let label: String
        let value: Double
        let color: Color

        init(_ label: String, _ value: Double, _ color: Color) {
            self.label = label
            self.value = value
            self.color = color
        }
    }

    let segments: [Segment]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: max(0, geometry.size.width * segment.value))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())

            HStack(spacing: 12) {
                ForEach(segments) { segment in
                    HStack(spacing: 4) {
                        Circle().fill(segment.color).frame(width: 7, height: 7)
                        Text("\(segment.label) \(segment.value.asPercent)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Small badge, e.g. "GREAT HIT" or "HOME RUN".
struct Badge: View {
    let text: String
    var color: Color = .accentColor

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
