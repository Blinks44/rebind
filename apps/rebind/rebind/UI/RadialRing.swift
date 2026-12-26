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

    private var size: CGFloat { preview ? 300 : menu.radius * 2 }
    private var inner: CGFloat { preview ? 46 : menu.diagonals ? 62 : 54 }
    private var focus: RebindAction? { selected.flatMap { menu.slots[$0] } }

    var body: some View {
        ZStack {
            Circle().fill(Theme.sheetSurface).overlay(Circle().fill(Theme.insetSurface))
            ForEach(menu.directions, id: \.self) { i in
                let sector = Sector(index: i, diagonals: menu.diagonals, inner: inner)
                let action = menu.slots[i]
                let angle = CGFloat(i) * .pi / 4
                let distance = preview ? 99.0 : menu.diagonals ? 119.0 : 99.0
                let active = selected == i && (preview || action != nil)
                Button {
                    choose(i)
                } label: {
                    sector.fill(active ? Theme.accentFill : Theme.sheetSurface)
                        .overlay(sector.stroke(Theme.borderSubtle, lineWidth: 1))
                        .overlay {
                            VStack(spacing: 4) {
                                Image(systemName: action.map { ActionKind(action: $0).symbol } ?? (preview ? "plus" : "minus.circle"))
                                    .font(.system(size: preview ? 21 : 24, weight: .medium))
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
                    Image(systemName: focus.map { ActionKind(action: $0).symbol } ?? (preview ? "plus" : "xmark"))
                        .font(.title3).foregroundStyle(Theme.accent)
                    Text(focus?.label ?? AppLocalization.string(preview || selected != nil ? .planEmpty : .cancel))
                        .font(.caption).lineLimit(2).multilineTextAlignment(.center)
                }.frame(width: inner * 2 - 12, height: inner * 2 - 12)
                    .background(Theme.sheetSurface, in: Circle()).contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel(Text(.cancel)).allowsHitTesting(!preview).accessibilityHidden(preview)
        }.frame(width: size, height: size).compositingGroup().shadow(color: .black.opacity(0.12), radius: preview ? 6 : 12, y: 4)
    }

    static func direction(_ i: Int) -> String { ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"][i] }
}
