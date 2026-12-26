import AppKit
import SwiftUI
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
}
