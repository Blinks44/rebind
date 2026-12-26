import Foundation
import HIDPP
import Testing

@testable import rebind

struct KeyboardLightingTests {
    @Test func dimmingNeverRaisesBrightnessOrChangesColors() {
        var settings = KeyboardLightingSettings(deviceKey: "test", brightness: 100, color: 1, logoColor: 2, dimsOnBattery: true)
        for (percentage, brightness) in [(0, 12), (9, 12), (10, 25), (19, 25), (20, 100), (100, 100)] {
            let output = settings.output(percentage: percentage, charging: false, supportsBlinking: true)
            #expect(output.brightness == brightness && output.logoColor == 2 && output.color == 1)
        }
        #expect(settings.output(percentage: 1, charging: true, supportsBlinking: false).brightness == 100)
        #expect(settings.output(percentage: nil, charging: false, supportsBlinking: false).brightness == 100)
        settings.brightness = 12
        #expect(settings.output(percentage: 15, charging: false, supportsBlinking: false).brightness == 12)
    }

    @Test func logoFollowsKeysUntilSeparatedAndRestoresAfterLowBattery() {
        var settings = KeyboardLightingSettings(deviceKey: "test", color: 0x123456, lowBattery: .red)
        #expect(settings.output(percentage: nil, charging: false, supportsBlinking: false).color(forLocation: 2) == settings.color)
        settings.logoColor = 0xFEDCBA
        let low = settings.output(percentage: 4, charging: false, supportsBlinking: false)
        #expect(low.color(forLocation: 1) == 0xFF0000 && low.color(forLocation: 2) == 0xFF0000)
        let recovered = settings.output(percentage: 4, charging: true, supportsBlinking: true)
        #expect(recovered.color(forLocation: 1) == 0x123456)
        #expect(recovered.color(forLocation: 2) == 0xFEDCBA)
    }

    @Test func schema53PreservesSharedColorAndRejectsFutureFields() throws {
        var old = Configuration(schemaVersion: 53)
        old.keyboardLighting = [.init(deviceKey: "test", color: 0xAAEEFF)]
        let migrated = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(old)).migrated()
        #expect(migrated.keyboardLighting == old.keyboardLighting)
        old.keyboardLighting[0].logoColor = 1
        #expect(throws: ConfigurationError.invalid) { try old.migrated() }
    }

    @Test func presetsPreservePoliciesAndValidateRanges() throws {
        var settings = KeyboardLightingSettings(deviceKey: "test", brightness: 25, color: 1, logoColor: 2, lowBattery: .red)
        let preset = try #require(settings.currentPreset)
        settings.presets = [1: preset]
        var config = Configuration()
        config.keyboardLighting = [settings]
        try config.validate()
        #expect(try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config)) == config)
        settings.isEnabled = false
        settings.color = 3
        settings.brightness = 100
        let applied = settings.applying(preset)
        #expect(applied.isEnabled && applied.currentPreset == preset && applied.lowBattery == .red)
        settings.presets = [4: preset]
        #expect(!settings.isValid)
        settings.presets = nil
        settings.color = nil
        #expect(!settings.isValid)
        #expect(!KeyboardLightingSettings.Preset(color: 1, logoColor: 0xFFFFFF + 1, brightness: 50).isValid)
    }

    @Test(arguments: [nil, 0, 9, 10, 100] as [Int?], [true, false])
    func batteryTransitionsRestoreSavedColorAndBrightness(percentage: Int?, charging: Bool) {
        let settings = KeyboardLightingSettings(
            deviceKey: "046d:Test keyboard", brightness: 100,
            color: 0x123456, lowBattery: .blinkingRed)
        let output = settings.output(percentage: percentage, charging: charging, supportsBlinking: true)
        let low = percentage.map { $0 < 10 } == true && !charging
        #expect(output.color == (low ? 0xFF0000 : 0x123456))
        #expect(output.brightness == (low ? 25 : 100))
        #expect(output.breathing == low)
    }

    @Test func offAndKeepColorNeverActivateBatteryOverride() {
        var settings = KeyboardLightingSettings(
            deviceKey: "046d:Test keyboard", isEnabled: false,
            brightness: 100, color: 0x010203, lowBattery: .red)
        #expect(settings.output(percentage: 1, charging: false, supportsBlinking: true).brightness == 0)
        #expect(settings.output(percentage: 1, charging: false, supportsBlinking: true).color == 0x010203)
        settings.isEnabled = true
        settings.lowBattery = .keepColor
        #expect(settings.output(percentage: 1, charging: false, supportsBlinking: true).brightness == 100)
        #expect(settings.output(percentage: 1, charging: false, supportsBlinking: true).color == 0x010203)
    }

    @Test func configurationRoundTripAndLegacyMigrationPreserveRules() throws {
        var configuration = Configuration()
        configuration.keyboardLighting = [KeyboardLightingSettings(deviceKey: "046d:Test keyboard", color: 0xABCDEF)]
        try configuration.validate()
        #expect(try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(configuration)) == configuration)
        let legacy = Configuration(schemaVersion: 45)
        let migrated = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(legacy)).migrated()
        #expect(migrated.keyboardLighting.isEmpty)
        #expect(migrated.profiles == legacy.profiles)
        configuration.schemaVersion = 45
        #expect(throws: ConfigurationError.invalid) { try configuration.migrated() }
    }

    @Test func rejectsDuplicateAndInvalidSettings() throws {
        var configuration = Configuration()
        let settings = KeyboardLightingSettings(deviceKey: "046d:Test keyboard")
        configuration.keyboardLighting = [settings, settings]
        #expect(throws: ConfigurationError.invalid) { try configuration.validate() }
        configuration.keyboardLighting = [KeyboardLightingSettings(deviceKey: "", brightness: 0, color: 0x1000000)]
        #expect(throws: ConfigurationError.invalid) { try configuration.validate() }
    }

    @Test func schema46MigratesLightingButRejectsNewBrightnessValues() throws {
        var legacy = Configuration(schemaVersion: 46)
        legacy.keyboardLighting = [KeyboardLightingSettings(deviceKey: "keyboard", brightness: 25, color: 0x112233)]
        let migrated = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(legacy)).migrated()
        #expect(migrated.schemaVersion == Configuration.currentSchemaVersion)
        #expect(migrated.keyboardLighting == legacy.keyboardLighting)
        legacy.keyboardLighting[0].brightness = 13
        #expect(throws: ConfigurationError.invalid) { try legacy.migrated() }
    }

    @Test func schema47MigratesLightingButRejectsIdleTimeout() throws {
        var legacy = Configuration(schemaVersion: 47)
        legacy.keyboardLighting = [KeyboardLightingSettings(deviceKey: "keyboard", brightness: 30)]
        let migrated = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(legacy)).migrated()
        #expect(migrated.keyboardLighting == legacy.keyboardLighting)
        legacy.keyboardLighting[0].idleTimeout = 60
        legacy.keyboardLighting[0].devicePowerPolicy = RGBEffects.PowerPolicy(payload: [0, 0, 0, 0, 120, 1, 44])
        #expect(throws: ConfigurationError.invalid) { try legacy.migrated() }
    }

    @MainActor @Test func idleMenuLabelsMinutesAndDeviceDefault() {
        #expect(KeyboardLightingControls.idleLabel(nil) == .lightingIdleDeviceDefault)
        #expect(KeyboardLightingControls.idleLabel(30) == .lightingIdleSeconds(30))
        #expect(KeyboardLightingControls.idleLabel(300) == .durationMinutes(5))
    }

    @MainActor @Test func colorWellConvertsSRGBWithoutAlpha() throws {
        let value: UInt32 = 0x2080FF
        #expect(KeyboardLightingControls.rgb(KeyboardLightingControls.color(value)) == value)
    }

    @Test func measuredModelAndPortableBrightnessRangeAreIdentified() {
        #expect(KeyboardLighting.supportsDevice(named: "G915 TKL LIGHTSPEED Wireless RGB Mechanical Gaming Keyboard"))
        #expect(KeyboardLighting.supportsDevice(named: "G915 X LIGHTSPEED") == false)
        #expect(KeyboardLighting.supportsDevice(named: nil) == false)
        for value in KeyboardLightingSettings.brightnessValues {
            #expect(KeyboardLightingSettings(deviceKey: "keyboard", brightness: value).isValid)
        }
        for value in [0, 101] {
            #expect(KeyboardLightingSettings(deviceKey: "keyboard", brightness: value).isValid == false)
        }
    }
}
