import AppKit
import SwiftUI
import Synchronization

@MainActor final class RadialPanel: NSObject {
    private let mailbox: EngineMailbox
    private var panel: NSPanel?
    private var timer: Timer?
    private var current: UInt64?
    private var center = CGPoint.zero
    private var shifted = false
    private var showHint = false
    private var firstPointer = CGPoint.zero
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
        guard let session = mailbox.state.withLock({ $0.radial }) else {
            close()
            return
        }
        guard let primary = NSScreen.screens.first else {
            finish(nil, id: session.id)
            return
        }
        let pointer = NSEvent.mouseLocation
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
        guard fresh || direction != selected || holding != held else { return }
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
        window.hidesOnDeactivate = false
        window.ignoresMouseEvents = holding
        let ring = VStack(spacing: 12) {
            RadialRing(menu: session.menu, selected: direction) { [weak self] choice in
                self?.finish(choice, id: session.id)
            }
            if showHint {
                Text(holding ? LocalizedStringResource.planHold : .planKeys)
                    .font(Theme.caption).lineLimit(1).minimumScaleFactor(0.85)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(Theme.sheetSurface, in: Capsule()).shadow(color: .black.opacity(0.14), radius: 5, y: 2)
            }
        }.frame(width: width - 32).padding(16).environment(\.locale, AppLocalization.language.locale)
        window.contentView = NSHostingView(rootView: ring)
        window.setFrame(frame, display: true)
        if fresh {
            panel = window
            window.orderFrontRegardless()
            timer = Timer.scheduledTimer(timeInterval: 1.0 / 60, target: self, selector: #selector(update), userInfo: nil, repeats: true)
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
