import CoreGraphics
import Foundation

nonisolated extension RebindAction {
    var isSingleAction: Bool {
        switch self {
        case .radial, .sequence, .modifier, .desktop: false
        default: isSupported
        }
    }
}

nonisolated struct ActionStep: Codable, Equatable, Sendable {
    var action: RebindAction
    var delayMilliseconds = 0

    var isValid: Bool {
        guard action.isSingleAction, (0...60_000).contains(delayMilliseconds) else { return false }
        switch action {
        case .control, .lockScreen, .sleepSystem: return false
        default: return true
        }
    }
}

nonisolated struct RadialMenu: Codable, Equatable, Sendable {
    var diagonals = false
    var slots: [RebindAction?] = Array(repeating: nil, count: 8)
    var directions: [Int] { diagonals ? Array(0..<8) : [0, 2, 4, 6] }
    var isValid: Bool {
        slots.count == 8 && directions.contains { slots[$0] != nil }
            && slots.allSatisfy { $0?.isSingleAction ?? true }
    }

    var radius: CGFloat { diagonals ? 178 : 151 }

    func center(at point: CGPoint, in visibleFrame: CGRect) -> CGPoint {
        let bounds = visibleFrame.insetBy(dx: radius + 8, dy: radius + 8)
        return CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
    }

    // Clockwise from north in display coordinates with a downward y-axis.
    func direction(dx: CGFloat, dy: CGFloat) -> Int? {
        guard dx.isFinite, dy.isFinite, hypot(dx, dy) >= (diagonals ? 60 : 52) else { return nil }
        let count = diagonals ? 8 : 4
        let index = Int((atan2(dx, -dy) * CGFloat(count) / (2 * .pi)).rounded())
        return (index + count) % count * (8 / count)
    }
}
