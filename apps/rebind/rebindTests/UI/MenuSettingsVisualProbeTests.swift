import AppKit
import Testing

@testable import rebind

@MainActor @Suite(.serialized) struct MenuSettingsVisualProbeTests {
    @Test func keycapTemplatesPreserveTransparentCutouts() throws {
        for name in ["RebindMenuBar", "RebindMenuBarPaused"] {
            let image = try #require(NSImage(named: name))
            #expect(image.isTemplate)
            #expect(image.size == NSSize(width: 18, height: 18))
            let data = try #require(image.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: data))
            func alpha(_ x: Int, _ y: Int) throws -> CGFloat {
                let color = bitmap.colorAt(x: x * bitmap.pixelsWide / 18, y: y * bitmap.pixelsHigh / 18)
                return try #require(color).alphaComponent
            }
            #expect(try alpha(0, 0) < 0.1)
            #expect(try alpha(9, 3) > 0.9)
            if name == "RebindMenuBar" {
                #expect(try alpha(8, 6) < 0.3)
                #expect(try alpha(8, 11) < 0.3)
            } else {
                #expect(try alpha(6, 9) < 0.1)
                #expect(try alpha(9, 9) > 0.9)
                #expect(try alpha(11, 9) < 0.1)
            }
        }
    }

    @Test func pauseUsesOneSubmenuAndResumeNeedsOneClick() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "RebindPauseMenu-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigurationStore(url: directory.appending(path: "configuration.json"))
        try store.save(Configuration(isEnabled: true))
        let model = AppModel(store: store, readPermissions: { InputPermissions() }, preferredLanguages: ["ru"])
        let controller = MenuBarController(model: model)
        let menu = NSMenu()
        menu.autoenablesItems = false
        controller.menuNeedsUpdate(menu)
        let rows = menu.items.filter { $0.title.hasPrefix("Приостановить") }
        #expect(rows.count == 1)
        let choices = try #require(rows.first?.submenu)
        #expect(
            choices.items.filter { !$0.isSeparatorItem }.map(\.title) == [
                "5 минут", "15 минут", "30 минут", "60 минут", "До ручного включения",
            ])
        #expect(choices.items.prefix(4).map(\.tag) == [5, 15, 30, 60])
        #expect(choices.items[4].isSeparatorItem)
        choices.performActionForItem(at: 0)
        #expect(!model.configuration.isEnabled)
        controller.menuNeedsUpdate(menu)
        let resume = try #require(menu.items.firstIndex { $0.title == "Возобновить" })
        #expect(menu.items[resume].submenu == nil)
        menu.performActionForItem(at: resume)
        #expect(model.configuration.isEnabled)
        controller.menuNeedsUpdate(menu)
        let manual = try #require(menu.item(withTitle: "Приостановить")?.submenu)
        manual.performActionForItem(at: manual.items.count - 1)
        model.resumeIfDue(now: .now + .seconds(7200))
        #expect(!model.configuration.isEnabled)
    }

    @Test func renderActualMenuWithBatteryAndPointerSpeed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "RebindMenuProbe-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(
            store: ConfigurationStore(url: directory.appending(path: "configuration.json")),
            loadConfiguration: false, readPermissions: { InputPermissions() })
        let controller = MenuBarController(model: model)
        let menu = NSMenu()
        menu.autoenablesItems = false
        controller.menuNeedsUpdate(menu)
        let insertion = menu.items.count - 3
        menu.insertItem(.separator(), at: insertion)
        menu.insertItem(.sectionHeader(title: "Battery"), at: insertion + 1)
        let battery = DeviceBattery(id: "fixture", name: "MX Master 3S", kind: .mouse, percentage: 20, isCharging: false)
        let row = try #require(MenuBarController.batteryItems([(battery: battery, name: battery.name)], language: .en).first)
        menu.insertItem(row, at: insertion + 2)
        menu.insertItem(.separator(), at: insertion + 3)
        menu.insertItem(.sectionHeader(title: "Pointer speed"), at: insertion + 4)
        let speed = NSMenuItem()
        speed.view = MenuPointerSpeedView(
            name: "MX Master 3S", dpi: 1000, values: [400, 1000, 1600], enabled: true,
            accessibilityLabel: "Pointer speed", valueText: { "\($0) DPI" }, commit: { _ in })
        menu.insertItem(speed, at: insertion + 5)
        let settings = try #require(menu.items.first { $0.keyEquivalent == "," })
        #expect(settings.image != nil)
        if #available(macOS 27, *) { #expect(settings.preferredImageVisibility == .visible) }
    }
}
