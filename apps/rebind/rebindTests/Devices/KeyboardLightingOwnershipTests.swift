import Foundation
import HIDPP
import Testing

@testable import rebind

private final class LightingKeyboard: HIDPPDeviceIO {
    let maxOutputReportSize: Int? = 20
    var flags: UInt8 = 0
    var events: UInt8 = 0x80
    var brightness: UInt16 = 50
    var powerMode: UInt8 = 1
    var failedZone: UInt8?
    var rejectsWake = false
    var brightnessInfo: [UInt8] = [0, 100, 5, 3, 0, 0, 0]
    var illumination = true
    var locations: [UInt8] = [1, 1]
    var supportsDisabled = false
    var supportsPowerModes = true
    var rejectsPolicyRead = false
    /// Native policy bytes: flags, power-save seconds and off seconds, each big-endian.
    var policy: [UInt8] = [0, 0xA5, 0, 120, 1, 44]
    var writeObserved: (() -> Void)?
    private(set) var writes: [[UInt8]] = []

    func performSynchronousOutputReportRequest(
        _ report: Data, timeout: TimeInterval,
        matching: @escaping (Data) -> Bool
    ) -> Data? {
        let b = Array(report)
        let function = b[3] >> 4
        var payload: [UInt8]
        switch (b[2], function) {
        case (20, 0): payload = brightnessInfo
        case (20, 1): payload = [UInt8(brightness >> 8), UInt8(brightness & 255)]
        case (20, 2):
            brightness = UInt16(b[4]) << 8 | UInt16(b[5])
            payload = []
        case (20, 3): payload = [illumination ? 1 : 0]
        case (20, 4):
            illumination = b[4] != 0
            payload = []
        case (10, 0):
            if b[4] == 255 {
                payload = [255, 0, 2, 0, 0, 0, 0, 0]
            } else if b[5] == 255 {
                payload = [b[4], 0, 0, locations[Int(b[4])], supportsDisabled ? 2 : 1, 0, 0, 0]
            } else {
                payload = [b[4], b[5], 0, supportsDisabled && b[5] == 1 ? 0 : 1, 0, 0, 0, 0]
            }
        case (10, 1):
            writes.append(b)
            writeObserved?()
            guard b[4] != failedZone else { return nil }
            payload = []
        case (10, 5):
            if b[4] == 1 {
                flags = b[5]
                events = b[6]
            }
            payload = [b[4], flags, events]
        case (10, 7):
            if b[4] == 0, rejectsPolicyRead { return nil }
            if b[4] == 1 {
                policy = Array(b[5...10])
                writes.append(b)
            }
            payload = [0] + policy
        case (10, 8):
            guard supportsPowerModes else { return nil }
            if b[4] == 1 {
                guard !rejectsWake else { return nil }
                powerMode = b[5]
                writes.append(b)
            }
            payload = [b[4], powerMode]
        default: return nil
        }
        if (b[2] == 20 && function == 2) || (b[2] == 10 && function == 5 && b[4] == 1) {
            writes.append(b)
            writeObserved?()
        }
        let reply = Data(Array(b.prefix(4)) + payload + Array(repeating: 0, count: max(0, 16 - payload.count)))
        return matching(reply) ? reply : nil
    }
}

struct KeyboardLightingOwnershipTests {
    @Test(arguments: [[UInt8(2), 1], [1, 2]])
    func colorsFollowLocationsAndChargingRestoresThePreset(locations: [UInt8]) throws {
        let io = LightingKeyboard()
        io.locations = locations
        let feature = try lighting(io, ownership: KeyboardLightingOwnership())
        #expect(feature.read()?.supportsLogoColor == true)
        let settings = KeyboardLightingSettings(
            deviceKey: "test", brightness: 100, color: 0x112233,
            logoColor: 0x445566, dimsOnBattery: true, lowBattery: .red)
        #expect(feature.apply(settings, percentage: 9, charging: false, canWrite: { true }))
        #expect(io.brightness == 12)
        #expect(feature.apply(settings, percentage: 9, charging: true, background: true, canWrite: { true }))
        #expect(io.brightness == 100)
        let effects = io.writes.filter { $0[2] == 10 && $0[3] >> 4 == 1 }
        #expect(effects.count == 4)
        for write in effects.prefix(2) { #expect(Array(write[6...8]) == [255, 0, 0]) }
        for write in effects.suffix(2) {
            let expected: [UInt8] = locations[Int(write[4])] == 2 ? [0x44, 0x55, 0x66] : [0x11, 0x22, 0x33]
            #expect(Array(write[6...8]) == expected)
        }
    }

    @Test func ambiguousZoneLocationsNeverAcceptSeparateColors() throws {
        let io = LightingKeyboard()
        let feature = try lighting(io, ownership: KeyboardLightingOwnership())
        #expect(feature.read()?.supportsLogoColor == false)
        let settings = KeyboardLightingSettings(deviceKey: "test", color: 1, logoColor: 2)
        #expect(!feature.apply(settings, percentage: 100, charging: false, canWrite: { true }))
        #expect(io.writes.isEmpty)
    }

    @Test func idleTimeoutUsesNativeTimerAndDeviceDefaultRestoresCapturedPolicy() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        let original = try #require(feature.read()?.powerPolicy)
        #expect(original.dimSeconds == 120 && original.offSeconds == 300)
        var settings = KeyboardLightingSettings(deviceKey: "keyboard", idleTimeout: 60, devicePowerPolicy: original)
        #expect(settings.isValid)
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        // Flags stay; the power-save stage carries the whole wait and off follows at once.
        #expect(io.policy == [0, 0xA5, 0, 60, 0, 0])
        let writes = io.writes.count
        #expect(feature.apply(settings, percentage: 50, charging: false, background: true, canWrite: { true }))
        #expect(io.writes.count == writes)
        settings.idleTimeout = nil
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        #expect(io.policy == [0, 0xA5, 0, 120, 1, 44])
    }

    @Test func idleTimeoutRequiresPresetAndCapturedPolicy() {
        #expect(!KeyboardLightingSettings(deviceKey: "keyboard", idleTimeout: 60).isValid)
        let policy = RGBEffects.PowerPolicy(payload: [0, 0, 0, 0, 120, 1, 44])
        #expect(!KeyboardLightingSettings(deviceKey: "keyboard", idleTimeout: 45, devicePowerPolicy: policy).isValid)
        #expect(KeyboardLightingSettings(deviceKey: "keyboard", idleTimeout: 600, devicePowerPolicy: policy).isValid)
    }

    @Test func wakeRestoresUnchangedColorOnceAcrossBothZones() throws {
        let io = LightingKeyboard()
        let feature = try lighting(io, ownership: KeyboardLightingOwnership())
        let policy = try #require(feature.read()?.powerPolicy)
        let settings = KeyboardLightingSettings(
            deviceKey: "keyboard", color: 0xFCFFFC, idleTimeout: 300, devicePowerPolicy: policy)
        #expect(feature.apply(settings, percentage: 80, charging: false, canWrite: { true }))
        #expect(feature.handleActivity(.idle, canWrite: { true }))
        io.flags = 0
        #expect(feature.handleActivity(.active, canWrite: { true }))
        let before = io.writes.count
        #expect(feature.apply(settings, percentage: 80, charging: false, background: true, canWrite: { true }))
        let colors = io.writes.dropFirst(before).filter { $0[2] == 10 && $0[3] >> 4 == 1 }
        #expect(colors.map { $0[4] } == [0, 1])
        #expect(colors.allSatisfy { Array($0[6...8]) == [0xFC, 0xFF, 0xFC] })
        #expect(io.flags == 3)
        let restored = io.writes.count
        #expect(feature.handleActivity(.active, canWrite: { true }))
        #expect(feature.apply(settings, percentage: 80, charging: false, background: true, canWrite: { true }))
        #expect(io.writes.count == restored)
    }

    @Test(arguments: [8, 80]) func wakeWithoutBatterySampleRestoresLastConfirmedOutputOnce(_ level: Int) throws {
        let io = LightingKeyboard()
        io.locations = [1, 2]
        let feature = try lighting(io, ownership: KeyboardLightingOwnership())
        let policy = try #require(feature.read()?.powerPolicy)
        let settings = KeyboardLightingSettings(
            deviceKey: "keyboard", color: 0xFFFFFF, logoColor: 0x0000FF,
            dimsOnBattery: true, lowBattery: .red, idleTimeout: 60, devicePowerPolicy: policy)
        #expect(feature.apply(settings, percentage: level, charging: false, canWrite: { true }))
        let original = io.writes.filter { $0[2] == 10 && $0[3] >> 4 == 1 }.map { Array($0[4...8]) }
        #expect(original.count == 2)
        #expect(feature.handleActivity(.idle, canWrite: { true }))
        io.flags = 0
        #expect(feature.handleActivity(.active, canWrite: { true }))
        let before = io.writes.count
        #expect(feature.apply(settings, percentage: nil, charging: false, background: true, canWrite: { true }))
        let restored = io.writes.dropFirst(before).filter { $0[2] == 10 && $0[3] >> 4 == 1 }.map { Array($0[4...8]) }
        #expect(restored == original)
        #expect(io.brightness == (level == 8 ? 12 : 50))
        let count = io.writes.count
        #expect(feature.apply(settings, percentage: nil, charging: false, background: true, canWrite: { true }))
        #expect(io.writes.count == count)
    }

    @Test func nativeIdleEventsExplicitlySwitchPowerAndWakeWithoutChangingBrightness() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        let policy = try #require(feature.read()?.powerPolicy)
        let settings = KeyboardLightingSettings(
            deviceKey: "keyboard", color: 0xFFFFFF,
            lowBattery: .red, idleTimeout: 30, devicePowerPolicy: policy)
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        #expect(io.flags == 3 && io.events == 0x84)
        let activeWrites = io.writes.count
        #expect(feature.handleActivity(.active, canWrite: { true }))
        #expect(io.writes.count == activeWrites)
        #expect(feature.handleActivity(.idle, canWrite: { true }))
        #expect(io.powerMode == 3 && io.events == 0x82 && io.brightness == 50)
        let offWrites = io.writes.count
        #expect(feature.handleActivity(.idle, canWrite: { true }))
        // Even a stale FullRGB reading cannot let battery updates wake a managed idle-off.
        io.powerMode = 1
        #expect(feature.apply(settings, percentage: 8, charging: false, background: true, canWrite: { true }))
        #expect(io.writes.count == offWrites)
        io.powerMode = 3
        #expect(feature.handleActivity(.active, canWrite: { true }))
        #expect(io.powerMode == 1 && io.events == 0x84 && io.brightness == 50)
        #expect(feature.apply(settings, percentage: 8, charging: false, background: true, canWrite: { true }))
        #expect(io.brightness == 25 && io.flags == 3 && io.events == 0x84)
        ownership.releaseAll(canWrite: { true })
        #expect(io.flags == 0 && io.events == 0x80)
    }

    @Test func deviceDefaultAndManualOffReleasePowerAndRestoreOriginalEventBits() throws {
        for manualOff in [false, true] {
            let io = LightingKeyboard()
            let ownership = KeyboardLightingOwnership()
            io.events = 0x82
            let feature = try lighting(io, ownership: ownership)
            let policy = try #require(feature.read()?.powerPolicy)
            var settings = KeyboardLightingSettings(
                deviceKey: "keyboard", color: 0x123456,
                idleTimeout: 30, devicePowerPolicy: policy)
            #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
            #expect(feature.armIdleNotifications(canWrite: { true }))
            io.events |= 0x40  // An unrelated notification bit changed after our claim.
            if manualOff { settings.isEnabled = false } else { settings.idleTimeout = nil }
            #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
            #expect(feature.usesIdleNotifications == false)
            #expect(io.flags == 1 && io.events == 0xC2)
            let writes = io.writes.count
            #expect(feature.handleActivity(.idle, canWrite: { true }))
            #expect(feature.handleActivity(.active, canWrite: { true }))
            #expect(io.writes.count == writes)
            ownership.releaseAll(canWrite: { true })
            #expect(io.flags == 0 && io.events == 0xC2)
        }
    }

    @Test func revokedAccessAndFailedPowerCommandsDoNotLeaveEventOwnershipBehind() throws {
        for revoked in [false, true] {
            let io = LightingKeyboard()
            let ownership = KeyboardLightingOwnership()
            let feature = try lighting(io, ownership: ownership)
            let settings = KeyboardLightingSettings(
                deviceKey: "keyboard", idleTimeout: 30,
                devicePowerPolicy: try #require(feature.read()?.powerPolicy))
            #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
            let writes = io.writes.count
            io.rejectsWake = true
            #expect(feature.handleActivity(.idle, canWrite: { !revoked }) == false)
            #expect(feature.usesIdleNotifications == false)
            if revoked { #expect(io.writes.count == writes) }
            ownership.releaseAll(canWrite: { true })
            #expect(io.flags == 0 && io.events == 0x80)
        }
    }

    @Test func discoveryDefersIdleEventsUntilTheConnectionHandlerIsReady() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        let settings = KeyboardLightingSettings(
            deviceKey: "keyboard", idleTimeout: 30,
            devicePowerPolicy: try #require(feature.read()?.powerPolicy))
        #expect(feature.apply(settings, percentage: 50, charging: false, deferIdleNotifications: true, canWrite: { true }))
        #expect(io.flags == 2 && io.events == 0x80)
        #expect(feature.armIdleNotifications(canWrite: { true }))
        #expect(io.flags == 2 && io.events == 0x84)
        #expect(feature.handleActivity(.idle, canWrite: { true }))
        #expect(io.powerMode == 3 && io.events == 0x82)
    }

    @Test func batteryColorRecoveryKeepsTheIdleSubscriptionWithoutASelectedColor() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        let settings = KeyboardLightingSettings(
            deviceKey: "keyboard", lowBattery: .red, idleTimeout: 30,
            devicePowerPolicy: try #require(feature.read()?.powerPolicy))
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        #expect(io.flags == 2 && io.events == 0x84)
        #expect(feature.apply(settings, percentage: 8, charging: false, background: true, canWrite: { true }))
        #expect(io.flags == 3 && io.events == 0x84)
        #expect(feature.apply(settings, percentage: 50, charging: true, background: true, canWrite: { true }))
        #expect(io.flags == 2 && io.events == 0x84)
        #expect(feature.handleActivity(.idle, canWrite: { true }))
        #expect(io.powerMode == 3 && io.events == 0x82)
    }

    @Test func missingPolicyReadbackCannotConfirmASavedTimeout() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        let settings = KeyboardLightingSettings(
            deviceKey: "keyboard", idleTimeout: 30,
            devicePowerPolicy: try #require(feature.read()?.powerPolicy))
        io.rejectsPolicyRead = true
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }) == false)
        #expect(feature.usesIdleNotifications == false && io.flags == 0 && io.events == 0x80)
    }

    private func lighting(_ io: LightingKeyboard, ownership: KeyboardLightingOwnership) throws -> KeyboardLighting {
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: 1))
        return try #require(KeyboardLighting(transport: transport, brightnessIndex: 20, rgbIndex: 10, ownership: ownership, slot: 1))
    }

    @Test func refreshRetainsClaimAndCleanupPreservesUnrelatedEventFlags() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let first = try lighting(io, ownership: ownership)
        let settings = KeyboardLightingSettings(deviceKey: "keyboard", color: 0x2080FF)
        #expect(first.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        #expect(io.flags == 1 && io.events == 0x80)
        let refreshed = try lighting(io, ownership: ownership)
        #expect(refreshed.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        ownership.releaseAll(canWrite: { true })
        #expect(io.flags == 0 && io.events == 0x80)
    }

    @Test func companionOwnershipAndRevokedWritesDoNotSendAnotherZone() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        let settings = KeyboardLightingSettings(deviceKey: "keyboard", color: 0x123456)
        io.flags = 1  // Someone else owns lighting; no Rebind claim exists.
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }) == false)
        #expect(io.writes.isEmpty)
        io.flags = 0
        var allowed = true
        io.writeObserved = {
            if let last = io.writes.last, last[2] == 10, last[3] >> 4 == 1 { allowed = false }
        }
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { allowed }) == false)
        #expect(io.writes.filter { $0[2] == 10 && $0[3] >> 4 == 1 }.count == 1)
    }

    @Test func failedFirstColorReturnsFirmwareOwnershipAndIdleBatteryRefreshWritesNothing() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        let settings = KeyboardLightingSettings(deviceKey: "keyboard", color: 0x123456, lowBattery: .red)
        io.failedZone = 1
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }) == false)
        #expect(io.flags == 0 && io.brightness == 50)
        let count = io.writes.count
        io.powerMode = 3
        #expect(feature.apply(settings, percentage: 8, charging: false, background: true, canWrite: { true }))
        #expect(io.writes.count == count)
        io.powerMode = 1
        #expect(feature.apply(settings, percentage: nil, charging: false, background: true, canWrite: { true }))
        #expect(io.writes.count == count)
    }

    @Test func explicitOnWakesNativeIdleAndReleasesOnlyItsTemporaryPowerLease() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        let feature = try lighting(io, ownership: ownership)
        io.powerMode = 3
        let settings = KeyboardLightingSettings(deviceKey: "keyboard")
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        #expect(io.powerMode == 1 && io.flags == 0 && io.events == 0x80)
        #expect(io.writes.contains { $0[2] == 10 && $0[3] >> 4 == 5 && $0[5] == 2 })
        #expect(io.writes.contains { $0[2] == 10 && $0[3] >> 4 == 8 && $0[4] == 1 && $0[5] == 1 })
        io.powerMode = 3
        io.rejectsWake = true
        #expect(feature.apply(settings, percentage: 50, charging: false, canWrite: { true }) == false)
        #expect(io.flags == 0 && io.events == 0x80)
    }

    @Test func experimentalRGBWithoutBrightnessUsesAdvertisedDisabledEffectsOnly() throws {
        let io = LightingKeyboard()
        let ownership = KeyboardLightingOwnership()
        io.supportsDisabled = true
        io.supportsPowerModes = false
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: 1))
        let rgb = try #require(
            KeyboardLighting(
                transport: transport, brightnessIndex: nil, rgbIndex: 10,
                ownership: ownership, slot: 1, isExperimental: true))
        let state = try #require(rgb.read())
        #expect(state.isExperimental && state.brightnessValues.isEmpty && state.supportsPower)
        var settings = KeyboardLightingSettings(deviceKey: "mouse", color: 0x112233)
        #expect(rgb.apply(settings, percentage: nil, charging: false, canWrite: { true }))
        #expect(io.writes.filter { $0[2] == 10 && $0[3] >> 4 == 1 }.count == 2)
        settings.isEnabled = false
        #expect(rgb.apply(settings, percentage: nil, charging: false, canWrite: { true }))
        #expect(io.writes.last?[5] == 1)  // Disabled is ordinal 1, not an assumed zero.
        #expect(rgb.read()?.isEnabled == false)
        #expect(io.writes.contains { $0[2] == 20 } == false)
    }

    @Test func missingDisabledEffectHidesSwitchAndDoesNotInventAnOffCommand() throws {
        let io = LightingKeyboard()
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: 1))
        let rgb = try #require(
            KeyboardLighting(
                transport: transport, brightnessIndex: nil, rgbIndex: 10,
                ownership: KeyboardLightingOwnership(), slot: 1, isExperimental: true))
        #expect(rgb.read()?.supportsPower == false)
        #expect(
            rgb.apply(
                KeyboardLightingSettings(deviceKey: "mouse", isEnabled: false),
                percentage: nil, charging: false, canWrite: { true }) == false)
        #expect(io.writes.isEmpty)
    }

    @Test func experimentalBrightnessMapsAdvertisedRangeAndSeparateIllumination() throws {
        let io = LightingKeyboard()
        io.brightnessInfo = [0, 200, 5, 7, 0, 10, 0]
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: 1))
        let rgb = try #require(
            KeyboardLighting(
                transport: transport, brightnessIndex: 20, rgbIndex: 10,
                ownership: KeyboardLightingOwnership(), slot: 1, isExperimental: true))
        #expect(rgb.read()?.brightnessValues == [13, 25, 50, 100])
        var settings = KeyboardLightingSettings(deviceKey: "keyboard", brightness: 13, color: 0x123456)
        #expect(rgb.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        #expect(io.brightness == 25)
        settings.isEnabled = false
        #expect(rgb.apply(settings, percentage: 50, charging: false, canWrite: { true }))
        #expect(io.illumination == false && io.brightness == 25)
        #expect(rgb.read()?.brightness == 0)
    }
}
