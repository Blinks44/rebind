import Foundation
import Testing

@testable import rebind

struct DeviceNamesTests {
    private let original = "G915 TKL LIGHTSPEED Wireless RGB Mechanical Gaming Keyboard"
    private var key: String { MouseHardwareSettings.deviceKey(vendorID: 0x046D, name: original) }

    @Test func localNamesSurviveFullBackupWithoutChangingHardwareIdentity() throws {
        var configuration = Configuration(isEnabled: true)
        configuration.mouseHardware = [MouseHardwareSettings(deviceKey: key, dpi: 1450)]
        let hardware = configuration.mouseHardware
        try configuration.renameDevice(key: key, original: original, name: "  G915  ")
        let restored = try ConfigurationBackup(data: ConfigurationBackup(configuration: configuration).encoded()).configuration
        let reconnected = DeviceBattery(
            id: "different-port#1", name: original, kind: .keyboard,
            percentage: 48, isCharging: false, vendorID: 0x046D)
        #expect(restored.deviceName(for: reconnected.deviceKey, original: reconnected.name) == "G915")
        #expect(restored.mouseHardware == hardware && restored.isEnabled)
        #expect(try restored.exportingProfile(restored.selectedProfileID).deviceNames.isEmpty)
        #expect(restored.deviceName(for: "another-model", original: "Other") == "Other")
    }

    @Test(arguments: ["", "  \n  ", "G915 TKL LIGHTSPEED Wireless RGB Mechanical Gaming Keyboard"])
    func clearingOrUsingOriginalNameRemovesOverride(_ name: String) throws {
        var configuration = Configuration()
        try configuration.renameDevice(key: key, original: original, name: "G915")
        try configuration.renameDevice(key: key, original: original, name: name)
        #expect(configuration.deviceNames.isEmpty)
        #expect(configuration.deviceName(for: key, original: original) == original)
    }

    @Test(arguments: [String(repeating: "x", count: 61), "Keyboard\nMouse", "G\u{0}915"])
    func invalidNamesLeaveConfigurationUnchanged(_ name: String) throws {
        var configuration = Configuration()
        let before = configuration
        #expect(throws: ConfigurationError.invalid) { try configuration.renameDevice(key: key, original: original, name: name) }
        #expect(configuration == before)
    }

    @Test func unicodeNamesAndSchema40Migration() throws {
        var configuration = Configuration()
        try configuration.renameDevice(key: key, original: original, name: "Клавиатура 键盘 ⌨️")
        #expect(try ConfigurationBackup(data: ConfigurationBackup(configuration: configuration).encoded()).configuration == configuration)
        configuration.schemaVersion = 40
        #expect(throws: ConfigurationError.invalid) { try configuration.migrated() }
        configuration.deviceNames = [:]
        let data = try JSONEncoder().encode(configuration)
        let migrated = try JSONDecoder().decode(Configuration.self, from: data).migrated()
        #expect(migrated.schemaVersion == Configuration.currentSchemaVersion && migrated.deviceNames.isEmpty)
    }
}

struct DeviceClassificationTests {
    @Test func theConnectedG435IsNotAHIDPPInputDevice() {
        // Agent-observed descriptors: vendor FF00/1 plus Consumer 0C/1, no GD mouse/keyboard.
        #expect(MouseHardware.allowsHIDPP(vendorID: 0x046D, usages: [(0xFF00, 1), (0x0C, 1)]) == false)
        #expect(MouseHardware.allowsHIDPP(vendorID: 0x046D, usages: [(0xFF00, 1)]) == false)
        #expect(MouseHardware.allowsHIDPP(vendorID: 0x046D, usages: []) == false)
    }

    @Test func receiverInputInterfacesQualifyButOtherVendorsDoNot() {
        #expect(MouseHardware.allowsHIDPP(vendorID: 0x046D, usages: [(1, 2), (1, 6), (0xFF00, 1)]))
        #expect(MouseHardware.allowsHIDPP(vendorID: 0x046D, usages: [(1, 6), (0xFF00, 1)]))
        #expect(MouseHardware.allowsHIDPP(vendorID: 0x1234, usages: [(1, 2), (0xFF00, 1)]) == false)
    }

    @Test func batteryKindUsesHIDUsagesInsteadOfProductName() {
        #expect(MouseHardware.batteryKind(page: 1, usage: 6) == .keyboard)
        #expect(MouseHardware.batteryKind(page: 1, usage: 2) == .mouse)
        #expect(MouseHardware.batteryKind(page: 0x0D, usage: 5) == .trackpad)
        #expect(MouseHardware.batteryKind(page: 0x0C, usage: 1) == nil)
        #expect(MouseHardware.batteryKind(page: 0xFF00, usage: 1) == nil)
    }

    @Test func bluetoothLogitechCompositeMouseWithKeyboardPrimaryUsageIsClassifiedAsMouse() {
        let mxMaster2SBLE = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 6,
            usages: [.init(page: 1, usage: 6), .init(page: 1, usage: 2), .init(page: 0xFF43, usage: 0x0202)],
            builtIn: false, vendorID: 0x046D, interfaceNumber: nil, interfaceProtocol: nil)
        #expect(MouseHardware.pointerInterfaceIndex(in: [mxMaster2SBLE], hasHIDPP: true) == 0)
        #expect(MouseHardware.pointerInterfaceIndex(in: [mxMaster2SBLE], hasHIDPP: false) == 0)
        #expect(MouseHardware.pointerInterfaceIndex(in: [mxMaster2SBLE], hasHIDPP: true, knownLogitechKeyboards: [false]) == 0)
        #expect(MouseHardware.pointerInterfaceIndex(in: [mxMaster2SBLE], hasHIDPP: true, knownLogitechKeyboards: [true]) == nil)
    }

    @Test func usbKeyboardWithSecondaryMouseInterfaceIsNotClassifiedAsMouse() {
        let bootKeyboard = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 6, usages: [.init(page: 1, usage: 6)],
            builtIn: false, vendorID: 0x19F5, interfaceNumber: 0, interfaceProtocol: 1)
        let mouseKeys = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 2,
            usages: [.init(page: 1, usage: 2), .init(page: 0x0C, usage: 1)],
            builtIn: false, vendorID: 0x19F5, interfaceNumber: 1, interfaceProtocol: 0)
        let bootMouseKeys = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 2, usages: [.init(page: 1, usage: 2)],
            builtIn: false, vendorID: 0x1532, interfaceNumber: 2, interfaceProtocol: 2)

        // Order of HID matching callbacks is nondeterministic; keyboard must win in both orders.
        #expect(MouseHardware.pointerInterfaceIndex(in: [bootKeyboard, mouseKeys], hasHIDPP: false) == nil)
        #expect(MouseHardware.pointerInterfaceIndex(in: [mouseKeys, bootKeyboard], hasHIDPP: false) == nil)
        #expect(MouseHardware.pointerInterfaceIndex(in: [bootMouseKeys, bootKeyboard], hasHIDPP: false) == nil)
        #expect(MouseHardware.accessoryInputIndex(in: [mouseKeys, bootKeyboard]) == 1)
        #expect(MouseHardware.accessoryInputIndex(in: [bootKeyboard, mouseKeys]) == 0)

        // Non-Logitech single-endpoint QMK keyboard with shared mouse keys stays a keyboard.
        let sharedQMK = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 6,
            usages: [.init(page: 1, usage: 6), .init(page: 1, usage: 2)],
            builtIn: false, vendorID: 0xFEED, interfaceNumber: 0, interfaceProtocol: 1)
        #expect(MouseHardware.pointerInterfaceIndex(in: [sharedQMK], hasHIDPP: false) == nil)
    }

    @Test func gamingMiceWithMacroKeyboardInterfacesRemainMice() {
        let razerMouse = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 2, usages: [.init(page: 1, usage: 2)],
            builtIn: false, vendorID: 0x1532, interfaceNumber: 0, interfaceProtocol: 2)
        let razerMacros = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 6, usages: [.init(page: 1, usage: 6)],
            builtIn: false, vendorID: 0x1532, interfaceNumber: 2, interfaceProtocol: 1)
        #expect(MouseHardware.pointerInterfaceIndex(in: [razerMacros, razerMouse], hasHIDPP: false) == 1)

        let rivalControl = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 0xFFC0, primaryUsage: 1, usages: [.init(page: 0xFFC0, usage: 1)],
            builtIn: false, vendorID: 0x1038, interfaceNumber: 0, interfaceProtocol: 0)
        let rivalMouse = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 2, usages: [.init(page: 1, usage: 2)],
            builtIn: false, vendorID: 0x1038, interfaceNumber: 1, interfaceProtocol: 2)
        let rivalMacros = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 6, usages: [.init(page: 1, usage: 6)],
            builtIn: false, vendorID: 0x1038, interfaceNumber: 2, interfaceProtocol: 1)
        #expect(MouseHardware.pointerInterfaceIndex(in: [rivalMacros, rivalControl, rivalMouse], hasHIDPP: false) == 2)
    }

    @Test func logitechReceiverDefersToHIDPPKindsDespiteKeyboardOnInterfaceZero() {
        let receiverKeyboard = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 6, usages: [.init(page: 1, usage: 6)],
            builtIn: false, vendorID: 0x046D, interfaceNumber: 0, interfaceProtocol: 1)
        let receiverMouse = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 1, primaryUsage: 2, usages: [.init(page: 1, usage: 2)],
            builtIn: false, vendorID: 0x046D, interfaceNumber: 1, interfaceProtocol: 2)
        let receiverHIDPP = MouseHardware.HIDInterfaceInfo(
            primaryUsagePage: 0xFF00, primaryUsage: 1, usages: [.init(page: 0xFF00, usage: 1)],
            builtIn: false, vendorID: 0x046D, interfaceNumber: 2, interfaceProtocol: 0)
        let receiver = [receiverKeyboard, receiverMouse, receiverHIDPP]

        #expect(MouseHardware.pointerInterfaceIndex(in: receiver, hasHIDPP: true) == 1)
        #expect(MouseHardware.pointerInterfaceIndex(in: receiver, hasHIDPP: true, knownLogitechKeyboards: [false, true]) == 1)
        #expect(MouseHardware.pointerInterfaceIndex(in: receiver, hasHIDPP: true, knownLogitechKeyboards: [true]) == nil)
    }

    @Test func directHIDPPNotificationsAcceptBothDirectReplyIndices() {
        #expect(MouseHardware.matchesHIDPPDeviceIndex(0xFF, slot: nil))
        #expect(MouseHardware.matchesHIDPPDeviceIndex(0x00, slot: nil))
        #expect(MouseHardware.matchesHIDPPDeviceIndex(0x01, slot: nil) == false)
        #expect(MouseHardware.matchesHIDPPDeviceIndex(0x02, slot: 2))
        #expect(MouseHardware.matchesHIDPPDeviceIndex(0xFF, slot: 2) == false)
        #expect(MouseHardware.matchesHIDPPDeviceIndex(0x00, slot: 2) == false)
    }

    @Test func bluetoothBatteryDoesNotDuplicateDirectHIDPPDeviceWithDifferentProductName() {
        let bleMouse = DeviceBattery(id: "bt-1", name: "MX Master 2S", kind: .keyboard, percentage: 50, isCharging: false)
        let bleKeyboard = DeviceBattery(id: "bt-2", name: "Keychron K2", kind: .keyboard, percentage: 80, isCharging: false)
        let inputs = [
            ConnectedAccessory(id: "service-1#direct", name: "Wireless Mouse MX Master 2S", kind: .mouse, vendorID: 0x046D)
        ]
        let filtered = MouseHardware.bluetoothBatteries(
            [bleMouse, bleKeyboard], matching: inputs, excludingNames: ["MX Master 2S"])
        #expect(filtered == [bleKeyboard])
    }
}

@MainActor struct DeviceNameSaveTests {
    @Test func savingANameDoesNotCancelPendingInputOrWriteHardwareSettings() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "RebindNameSave-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigurationStore(url: directory.appending(path: "configuration.json"))
        var configuration = Configuration(isEnabled: true)
        configuration.mouseHardware = [MouseHardwareSettings(deviceKey: "046d:G603", dpi: 1450)]
        try store.save(configuration)
        let model = AppModel(store: store, readPermissions: { InputPermissions() })
        let shortcut = KeyboardShortcut(keyCode: 0, modifiers: .command)
        model.mailbox.state.withLock {
            $0.status = .active
            $0.pending = [.shortcut(shortcut)]
        }
        model.refreshActionError(.windowLayoutFailed)
        #expect(model.renameDevice(key: "046d:G603", original: "G603", name: "Mouse"))
        // A display-only save does not resolve an unrelated action failure.
        #expect(model.error == .windowLayoutFailed)
        #expect(model.mailbox.state.withLock { $0.status } == .active)
        #expect(model.mailbox.state.withLock { $0.pending } == [.shortcut(shortcut)])
        #expect(model.configuration.mouseHardware == configuration.mouseHardware)
        #expect(try store.load().deviceNames == ["046d:G603": "Mouse"])
    }

    @Test func protectedStorageRefusesARename() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "RebindNameLocked-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "configuration.json")
        let original = Data("invalid protected original".utf8)
        try original.write(to: url)
        let model = AppModel(store: ConfigurationStore(url: url), readPermissions: { InputPermissions() })
        #expect(model.renameDevice(key: "046d:G915", original: "G915", name: "Keyboard") == false)
        #expect(try Data(contentsOf: url) == original)
    }
}
