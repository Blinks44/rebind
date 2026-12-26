import AppKit
import SwiftUI
import Synchronization

@MainActor final class RadialPanel: NSObject {
    private let mailbox: EngineMailbox
    private(set) var panel: NSPanel?
    private var timer: Timer?
    private var current: UInt64?
    private var center = CGPoint.zero
    private var shifted = false
    private var showHint = false
    private var firstPointer = CGPoint.zero
    private var lastPointer = CGPoint.zero
    private var selected: Int?
    private var held = false
    private var pid: pid_t?
    private var devices: Set<String> = []
    private let hardware: MouseHardware

    init(mailbox: EngineMailbox, hardware: MouseHardware) {
        self.mailbox = mailbox
        self.hardware = hardware
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
        timer?.invalidate()
        timer = nil
        current = nil
    }

    private var inputIDs: Set<String> {
        Set(hardware.mice.map(\.id)).union(hardware.accessories.map(\.id))
    }

    // Inventory is refreshed on the model timer. Pointer tracking needs no device enumeration.
    func refresh() {
        if let current, !devices.isSubset(of: inputIDs) { finish(nil, id: current) }
        update()
    }

    @objc private func update() {
        guard var session = mailbox.state.withLock({ $0.radial }) else {
            close()
            return
        }
        guard let primary = NSScreen.screens.first else {
            finish(nil, id: session.id)
            return
        }
        // A held trigger reports Quartz coordinates even when the panel ignores mouse events.
        let point = session.drag ?? CGEvent(source: nil)?.location
        guard let point else {
            finish(nil, id: session.id)
            return
        }
        let pointer = CGPoint(x: point.x, y: primary.frame.maxY - point.y)
        if session.id == current, session.keyboard, pointer != lastPointer, !session.confirm {
            mailbox.state.withLock { state in
                guard state.radial?.id == session.id, state.radial?.confirm == false else { return }
                state.radial?.keyboard = false
                session.keyboard = false
            }
        }
        lastPointer = pointer
        let origin = session.origin.map { CGPoint(x: $0.x, y: primary.frame.maxY - $0.y) } ?? pointer
        let radius = session.menu.radius
        let fresh = current != session.id
        if fresh {
            close()
            guard let display = NSScreen.screens.first(where: { $0.frame.contains(origin) }) ?? NSScreen.main else {
                finish(nil, id: session.id)
                return
            }
            center = session.menu.center(at: origin, in: display.visibleFrame)
            shifted = center != origin
            firstPointer = pointer
            showHint =
                center.y - radius - 64 >= display.visibleFrame.minY
                && center.x - 212 >= display.visibleFrame.minX && center.x + 212 <= display.visibleFrame.maxX
            pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            devices = inputIDs
            current = session.id
        }
        guard pid == NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            finish(nil, id: session.id)
            return
        }
        let release = session.release.map { CGPoint(x: $0.x, y: primary.frame.maxY - $0.y) }
        let location = shifted ? pointer : release ?? pointer
        let dx = location.x - center.x
        let dy = center.y - location.y
        let inside = hypot(dx, dy) <= radius && (!shifted || pointer != firstPointer)
        let pointing = inside || (!shifted && (release != nil || session.button != nil))
        let direction = session.keyboard ? session.selection : (pointing ? session.menu.direction(dx: dx, dy: dy) : nil)
        if session.confirm || (session.release != nil && !shifted && !session.keyboard) {
            finish(direction, id: session.id)
            return
        }
        let holding = session.button != nil && !shifted && !session.keyboard
        guard fresh || session.selection != direction || direction != selected || holding != held else { return }
        let quartzCenter = CGPoint(x: center.x, y: primary.frame.maxY - center.y)
        mailbox.state.withLock { state in
            guard state.radial?.id == session.id else { return }
            state.radial?.displayCenter = quartzCenter
            if state.radial?.keyboard == false { state.radial?.selection = direction }
        }
        selected = direction
        held = holding
        let width = showHint ? 424 : radius * 2 + 32
        let bottom = radius + (showHint ? 64 : 16)
        let frame = CGRect(x: center.x - width / 2, y: center.y - bottom, width: width, height: bottom + radius + 16)
        let window = panel ?? NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.backgroundColor = .clear
        window.isOpaque = false
        // Only the circle and capsule cast shadows. A panel shadow traces their combined alpha.
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.ignoresMouseEvents = holding
        let content = RadialPanelContent(menu: session.menu, direction: direction, holding: holding, showHint: showHint) {
            [weak self] choice in
            self?.finish(choice, id: session.id)
        }
        if let host = window.contentView as? NSHostingView<RadialPanelContent> {
            host.rootView = content
        } else {
            window.contentView = NSHostingView(rootView: content)
        }
        window.setFrame(frame, display: true)
        if fresh {
            panel = window
            window.orderFrontRegardless()
            let tracking = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(update), userInfo: nil, repeats: true)
            RunLoop.main.add(tracking, forMode: .common)
            timer = tracking
            AccessibilityNotification.Announcement(AppLocalization.string(holding ? .planHold : .planKeys)).post()
        }
        if let direction {
            let name = session.menu.slots[direction]?.label ?? AppLocalization.string(.planEmpty)
            AccessibilityNotification.Announcement(RadialRing.direction(direction) + " " + name).post()
        }
    }

    private func finish(_ index: Int?, id: UInt64) {
        guard current == nil || current == id else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let bundleID = front?.bundleIdentifier
        let sameProcess = front?.processIdentifier == pid && devices.isSubset(of: inputIDs)
        mailbox.state.withLock { state in
            let valid = sameProcess && bundleID == state.foregroundBundleID
            state.chooseDirection(valid ? index : nil, id: id)
        }
        close()
        mailbox.signalWork()
    }
}

struct RadialPanelContent: View {
    let menu: RadialMenu
    let direction: Int?
    let holding: Bool
    let showHint: Bool
    let choose: (Int?) -> Void

    var body: some View {
        let width = showHint ? 424 : menu.radius * 2 + 32
        VStack(spacing: 12) {
            RadialRing(menu: menu, selected: direction, choose: choose)
            if showHint {
                Text(holding ? LocalizedStringResource.planHold : .planKeys)
                    .font(Theme.caption).lineLimit(1).minimumScaleFactor(0.85)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background {
                        Capsule().fill(Theme.sheetSurface).shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                    }
            }
        }.frame(width: width - 32).padding(16).environment(\.locale, AppLocalization.language.locale)
    }
}
