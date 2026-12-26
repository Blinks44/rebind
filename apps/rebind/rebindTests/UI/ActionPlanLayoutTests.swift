import AppKit
import SwiftUI
import Synchronization
import XCTest

@testable import rebind

@MainActor final class ActionPlanLayoutTests: XCTestCase {
    func testEditorsInEveryLanguageAndAppearance() {
        let original = AppLocalization.language
        defer { AppLocalization.configureAtLaunch(original) }
        let model = AppModel(loadConfiguration: false)
        let actions: [ActionKind] = [.newTab, .find, .nextTab, .reload, .reopenTab, .paste, .previousTab, .copy]
        let menu = RadialMenu(diagonals: true, slots: actions.map { $0.configuredAction(shortcut: nil) })
        let steps = menu.slots.compactMap { $0 }.map { ActionStep(action: $0, delayMilliseconds: 100) }
        for language in AppLanguage.allCases {
            AppLocalization.configureAtLaunch(language)
            for scheme in [ColorScheme.light, .dark] {
                for radial in [true, false] {
                    let editor = ActionPlanEditor(model: model, radial: radial, menu: menu, steps: steps) { _, _ in }
                    let view = NSHostingView(rootView: editor.environment(\.locale, language.locale).preferredColorScheme(scheme))
                    view.frame = CGRect(x: 0, y: 0, width: 760, height: 560)
                    view.layoutSubtreeIfNeeded()
                    XCTAssertLessThanOrEqual(view.fittingSize.width, 760)
                    XCTAssertLessThanOrEqual(view.fittingSize.height, 560)
                    XCTAssertGreaterThan(view.fittingSize.height, 0)
                }
            }
        }
    }

    func testPointerChangesLivePanelFill() async throws {
        let display = try XCTUnwrap(NSScreen.screens.first)
        let center = CGPoint(x: display.visibleFrame.midX, y: display.visibleFrame.midY)
        let mailbox = EngineMailbox()
        let panel = RadialPanel(mailbox: mailbox, hardware: MouseHardware())
        defer { panel.close() }
        let menu = RadialMenu(slots: Array(repeating: .doNothing, count: 8))
        let trigger = InputTrigger.mouseButton(4)
        let binding = rebind.Binding(scope: .allMice, trigger: trigger, modifiers: [], action: .radial(menu))
        mailbox.configure(Configuration(isEnabled: true, bindings: [binding]))
        mailbox.state.withLock { $0.status = .active }
        let origin = CGPoint(x: center.x, y: display.frame.maxY - center.y)
        XCTAssertTrue(mailbox.handle(InputEvent(trigger: trigger, phase: .down, location: origin), secureInput: false))
        _ = mailbox.handle(InputEvent(trigger: trigger, phase: .drag, location: origin), secureInput: false)
        panel.refresh()
        let view = try XCTUnwrap(panel.panel?.contentView)
        for offset in [0, 100, -100, 0] {
            let drag = CGPoint(x: origin.x + CGFloat(offset), y: origin.y)
            _ = mailbox.handle(InputEvent(trigger: trigger, phase: .drag, location: drag), secureInput: false)
            try await Task.sleep(for: .milliseconds(100))
            let selection = mailbox.state.withLock { $0.radial?.selection }
            XCTAssertEqual(selection, offset == 0 ? nil : offset > 0 ? 2 : 6)
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / view.bounds.width
            let x = Int((view.bounds.midX + menu.radius - 24) * scale)
            let y = Int((menu.radius + 16) * scale)
            let color = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            XCTAssertEqual(color.blueComponent - color.redComponent > 0.4, offset > 0, "offset \(offset)")
        }
        XCTAssertTrue(mailbox.handle(InputEvent(trigger: trigger, phase: .up, location: origin), secureInput: false))
        panel.refresh()
        XCTAssertNil(panel.panel)
        XCTAssertNil(mailbox.nextAction())
    }

    func testRingOnWhiteBackground() throws {
        let actions: [ActionKind] = [.copy, .find, .nextTab, .reload, .undo, .paste, .previousTab, .cut]
        for diagonals in [false, true] {
            let menu = RadialMenu(diagonals: diagonals, slots: actions.map { $0.configuredAction(shortcut: nil) })
            for direction: Int? in [nil, 2] {
                let content = RadialPanelContent(menu: menu, direction: direction, holding: false, showHint: true) { _ in
                    XCTFail("Rendering must not activate a sector")
                }
                let view = NSHostingView(rootView: content.background(Color.white).environment(\.colorScheme, .light))
                let window = NSWindow(
                    contentRect: CGRect(origin: .zero, size: view.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = view
                window.isReleasedWhenClosed = false
                defer { window.close() }
                view.layoutSubtreeIfNeeded()
                XCTAssertEqual(view.bounds.width, 424)
                XCTAssertEqual(view.bounds.height, menu.radius * 2 + 80)
                let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: rep)
                // Sample the right sector clear of its icon, label and border at either backing scale.
                let scale = CGFloat(rep.pixelsWide) / view.bounds.width
                let x = Int((view.bounds.midX + menu.radius - 24) * scale)
                let y = Int((menu.radius + 16) * scale)
                let color = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                if direction == nil {
                    XCTAssertGreaterThan(color.redComponent, 0.8)
                } else {
                    XCTAssertGreaterThan(color.blueComponent - color.redComponent, 0.4)
                }
            }
        }
    }
}
