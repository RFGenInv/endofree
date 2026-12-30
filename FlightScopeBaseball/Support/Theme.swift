import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// One place for the colours, so the field, the charts and the stat tiles agree.
enum Theme {
    static let grass = Color(red: 0.13, green: 0.32, blue: 0.16)
    static let grassLight = Color(red: 0.17, green: 0.40, blue: 0.20)
    static let dirt = Color(red: 0.55, green: 0.38, blue: 0.24)
    static let chalk = Color.white.opacity(0.75)
    static let fence = Color(red: 0.85, green: 0.86, blue: 0.88)

    /// Exit-velocity colour ramp: cool for soft contact, hot for hard. It is
    /// scaled to the hitter's level, so a hard hit looks hot at any age.
    static func exitVelocityColor(_ mph: Double, for level: HitterLevel) -> Color {
        let hard = level.hardHitMPH
        let stops: [(Double, Color)] = [
            (hard * 0.55, Color(red: 0.35, green: 0.55, blue: 0.85)),
            (hard * 0.78, Color(red: 0.35, green: 0.78, blue: 0.72)),
            (hard * 0.92, Color(red: 0.95, green: 0.80, blue: 0.30)),
            (hard,        Color(red: 0.96, green: 0.55, blue: 0.20)),
            (hard * 1.10, Color(red: 0.90, green: 0.22, blue: 0.20)),
            (hard * 1.20, Color(red: 0.72, green: 0.10, blue: 0.35))
        ]
        guard let first = stops.first, let last = stops.last else { return .gray }
        if mph <= first.0 { return first.1 }
        if mph >= last.0 { return last.1 }
        for index in 0..<(stops.count - 1) {
            let (lowValue, lowColor) = stops[index]
            let (highValue, highColor) = stops[index + 1]
            if mph >= lowValue && mph <= highValue {
                let t = (mph - lowValue) / (highValue - lowValue)
                return blend(lowColor, highColor, t)
            }
        }
        return last.1
    }

    private static func blend(_ a: Color, _ b: Color, _ t: Double) -> Color {
        #if canImport(UIKit)
        let ua = UIColor(a), ub = UIColor(b)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        ua.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        ub.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let f = CGFloat(t)
        return Color(red: r1 + (r2 - r1) * f, green: g1 + (g2 - g1) * f, blue: b1 + (b2 - b1) * f)
        #else
        return t < 0.5 ? a : b
        #endif
    }

    static func color(for type: BattedBallType) -> Color {
        switch type {
        case .groundBall: Color(red: 0.60, green: 0.45, blue: 0.30)
        case .lineDrive:  Color(red: 0.90, green: 0.30, blue: 0.25)
        case .flyBall:    Color(red: 0.30, green: 0.60, blue: 0.90)
        case .popup:      Color(red: 0.65, green: 0.65, blue: 0.72)
        }
    }
}

extension Double {
    func formatted(decimals: Int) -> String {
        String(format: "%.\(decimals)f", self)
    }
    var asPercent: String { "\((self * 100).rounded().formatted(decimals: 0))%" }
}
