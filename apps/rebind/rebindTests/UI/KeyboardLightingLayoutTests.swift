import AppKit
import HIDPP
import SwiftUI
import XCTest

@testable import rebind

/// Full-window fixtures use an initial inventory; no discovery, global input or user data.
@MainActor final class KeyboardLightingLayoutTests: XCTestCase {
    func testLightingFitsFullDevicesWindowInAllLanguagesAndStates() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "RebindLightingLayout-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let policy = RGBEffects.PowerPolicy(payload: [0, 0, 0, 0, 120, 1, 44])
        for mode in 0...9 {
            let device = ConnectedAccessory(
                id: "fixture#1", name: mode < 5 ? "G915 TKL" : (mode == 9 ? "G603" : "RGB Mouse"),
                kind: mode < 5 ? .keyboard : .mouse, vendorID: 0x046D)
            var configuration = Configuration()
            configuration.hasCompletedSetup = true
            configuration.keyboardLighting = [
                KeyboardLightingSettings(
                    deviceKey: device.deviceKey, isEnabled: mode != 1,
                    brightness: 50, color: 0x2080FF, logoColor: mode < 4 ? 0xFFFFFF : nil,
                    lowBattery: mode == 2 ? .blinkingRed : .keepColor,
                    idleTimeout: mode == 0 ? 300 : nil, devicePowerPolicy: mode == 0 ? policy : nil)
            ]
            let store = ConfigurationStore(url: directory.appending(path: "\(mode)/configuration.json"))
            try store.save(configuration)
            let sensor = LogitechDeviceState(
                dpi: 1600, supportedDPI: Array(stride(from: 200, through: 12000, by: 50)), hasOnboardProfiles: true)
            let mouse = ConnectedMouse(
                id: device.id, name: device.name, transport: mode == 9 ? .receiver : .usb,
                vendorID: device.vendorID, hardware: mode == 9 ? sensor : nil)
            let hardware = MouseHardware(
                mice: mode < 5 ? [] : [mouse], accessories: mode < 5 ? [device] : [],
                lighting: mode == 9
                    ? [:]
                    : [
                        device.id: KeyboardLightingState(
                            brightness: mode == 1 ? 0 : 50, supportsBlinking: mode < 7,
                            supportsLogoColor: mode < 5, isExperimental: mode >= 5, brightnessValues: mode >= 6 ? [] : [12, 25, 50, 100],
                            supportsPower: mode != 7, supportsLowBattery: mode != 8, powerPolicy: mode < 5 ? policy : nil)
                    ],
                batteries: mode == 7
                    ? []
                    : [
                        DeviceBattery(
                            id: device.id, name: device.name, kind: device.kind,
                            percentage: mode == 2 ? 8 : 48, isCharging: false, vendorID: device.vendorID)
                    ],
                lightingErrors: mode == 3 ? [device.id] : [],
                reportRates: mode != 7 && mode != 9
                    ? [:]
                    : [
                        device.id: .init(intervals: [1, 2, 4, 8], current: mode == 7 ? nil : 1, failed: mode == 7)
                    ])
            let companion = CompanionAppMonitor(
                executablePaths: { [] },
                initiallyRunning: mode == 4 ? CompanionApp.known.filter { $0.name == "Logitech G HUB" } : [])
            let model = AppModel(
                store: store, readPermissions: { InputPermissions() },
                companionApps: companion, mouseHardware: hardware)
            for language in ["en", "ru", "de", "fr", "es", "zh-Hans"] {
                let content = ContentView(model: model, initialDestination: .devices)
                    .environment(\.locale, Locale(identifier: language))
                let controller = NSHostingController(rootView: content.preferredColorScheme(.light))
                let window = NSWindow(contentViewController: controller)
                window.styleMask.insert(.fullSizeContentView)
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.isReleasedWhenClosed = false
                defer { window.close() }
                for appearance in [ColorScheme.light, .dark] {
                    controller.rootView = content.preferredColorScheme(appearance)
                    window.appearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
                    for size in [NSSize(width: 880, height: 600), NSSize(width: 1080, height: 800)] {
                        window.setFrame(NSRect(origin: .zero, size: size), display: false)
                        controller.view.layoutSubtreeIfNeeded()
                        try await Task.sleep(for: .milliseconds(60))
                        controller.view.layoutSubtreeIfNeeded()
                        let context = "Lighting \(mode) \(language) \(appearance) \(size)"
                        XCTAssertEqual(controller.view.bounds.width, size.width, accuracy: 1, context)
                        XCTAssertEqual(controller.view.bounds.height, size.height, accuracy: 1, context)
                        try MainWindowLayoutAssertions.verifyRegions(in: controller.view, context: context)
                        if size.width == 1080, language == "en" || language == "ru" {
                            let bitmap = try XCTUnwrap(controller.view.bitmapImageRepForCachingDisplay(in: controller.view.bounds))
                            controller.view.cacheDisplay(in: controller.view.bounds, to: bitmap)
                            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                            try png.write(to: URL(filePath: "/private/tmp/rebind-lighting-\(mode)-\(language)-\(appearance).png"))
                        }
                    }
                }
            }
        }
    }
}
