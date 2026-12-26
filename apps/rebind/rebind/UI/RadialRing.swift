import SwiftUI

nonisolated private struct Sector: Shape {
    let index: Int
    let diagonals: Bool
    let inner: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let angle = Double(index) * 45 - 90
        let half = diagonals ? 22.5 : 45
        var path = Path()
        path.addArc(
            center: center, radius: rect.width / 2 - 6, startAngle: .degrees(angle - half + 1), endAngle: .degrees(angle + half - 1),
            clockwise: false)
        path.addArc(
            center: center, radius: inner, startAngle: .degrees(angle + half - 2), endAngle: .degrees(angle - half + 2), clockwise: true)
        path.closeSubpath()
        return path
    }
}

struct RadialRing: View {
    let menu: RadialMenu
    let selected: Int?
    var preview = false
    let choose: (Int?) -> Void

    @State private var hovered: Int?
    private var highlighted: Int? { preview ? hovered ?? selected : selected }
    private var iconSize: CGFloat { preview ? 21 : 24 }
    private var size: CGFloat { preview ? 300 : menu.radius * 2 }
    private var inner: CGFloat { preview ? 46 : menu.diagonals ? 62 : 54 }
    private var focus: RebindAction? { highlighted.flatMap { menu.slots[$0] } }

    var body: some View {
        ZStack {
            Circle().fill(Theme.sheetSurface)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                .overlay(Circle().fill(Theme.insetSurface))
            ForEach(menu.directions, id: \.self) { i in
                let sector = Sector(index: i, diagonals: menu.diagonals, inner: inner)
                let action = menu.slots[i]
                let angle = CGFloat(i) * .pi / 4
                let distance = preview ? 99.0 : menu.diagonals ? 119.0 : 99.0
                let active = highlighted == i && (preview || action != nil)
                Button {
                    choose(i)
                } label: {
                    sector.fill(active ? Theme.accentFill : Theme.sheetSurface)
                        .overlay(sector.stroke(Theme.borderSubtle, lineWidth: 1))
                        .overlay {
                            VStack(spacing: 4) {
                                icon(action, fallback: preview ? "plus" : "minus.circle")
                                    .foregroundStyle(active ? Color.white : action == nil ? Theme.textSecondary : Theme.accent)
                                if !preview {
                                    Text(action?.label ?? AppLocalization.string(.planEmpty))
                                        .font(.system(size: menu.diagonals ? 11 : 13, weight: .medium))
                                        .foregroundStyle(active ? Color.white : Theme.textPrimary)
                                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                                }
                            }.frame(width: menu.diagonals ? 77 : 88)
                                .offset(x: sin(angle) * distance, y: -cos(angle) * distance)
                        }.contentShape(sector)
                }.buttonStyle(.plain)
                    .accessibilityLabel(RadialRing.direction(i) + " · " + (action?.label ?? AppLocalization.string(.planEmpty)))
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
            Button {
                choose(nil)
            } label: {
                VStack(spacing: 4) {
                    icon(focus, fallback: preview ? "plus" : "xmark")
                        .foregroundStyle(Theme.accent)
                    Text(focus?.label ?? AppLocalization.string(preview || selected != nil ? .planEmpty : .cancel))
                        .font(.caption).lineLimit(2).multilineTextAlignment(.center)
                }.frame(width: inner * 2 - 12, height: inner * 2 - 12)
                    .background(Theme.sheetSurface, in: Circle()).contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel(Text(.cancel)).allowsHitTesting(!preview).accessibilityHidden(preview)
        }.frame(width: size, height: size)
            .onContinuousHover { phase in
                guard preview else { return }
                if case .active(let point) = phase {
                    let dx = point.x - size / 2
                    let dy = point.y - size / 2
                    hovered = (inner...size / 2 - 6).contains(hypot(dx, dy)) ? menu.direction(dx: dx, dy: dy) : nil
                } else {
                    hovered = nil
                }
            }
            .onChange(of: menu.diagonals) { hovered = nil }
    }

    private func icon(_ action: RebindAction?, fallback: String) -> some View {
        let symbol = action.map { ActionKind(action: $0).symbol } ?? fallback
        return Image(systemName: symbol)
            .resizable().scaledToFit().fontWeight(.medium)
            .frame(width: iconSize, height: iconSize)
            .frame(height: iconSize + 4)
    }

    static func direction(_ i: Int) -> String { ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"][i] }
}
