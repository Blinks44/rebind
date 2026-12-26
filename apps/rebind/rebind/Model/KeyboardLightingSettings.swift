import Foundation
import HIDPP

/// User choices for one RGB input-device model. Nil color preserves its onboard colors.
nonisolated struct KeyboardLightingSettings: Codable, Hashable, Sendable {
    enum LowBattery: String, Codable, CaseIterable, Sendable { case keepColor, red, blinkingRed }
    /// Confirmed G915 TKL firmware levels. Zero is represented by the separate lighting switch.
    static let brightnessValues = [12, 25, 50, 100]
    /// Idle-off presets in seconds. Firmware zero is not Never, so Never is not offered.
    static let idleTimeouts = [30, 60, 120, 300, 600]

    var deviceKey: String
    var isEnabled = true
    var brightness = 50
    var color: UInt32?
    /// Nil links the logo to the main key color.
    var logoColor: UInt32?
    var presets: [Int: Preset]?
    var dimsOnBattery: Bool?
    var lowBattery: LowBattery = .keepColor
    /// Seconds without activity before the device's native timer turns lighting off; nil keeps its own policy.
    var idleTimeout: Int?
    /// The device policy captured before the first idle-timeout write; Device default restores it.
    var devicePowerPolicy: RGBEffects.PowerPolicy?

    static let presetSlots = 1...3

    struct Preset: Codable, Hashable, Sendable {
        let color: UInt32
        let logoColor: UInt32?
        let brightness: Int

        var isValid: Bool {
            color <= 0xFFFFFF && (logoColor ?? 0) <= 0xFFFFFF && KeyboardLightingSettings.brightnessValues.contains(brightness)
        }
    }

    var currentPreset: Preset? {
        color.map { Preset(color: $0, logoColor: logoColor, brightness: brightness) }
    }

    func applying(_ preset: Preset) -> Self {
        var result = self
        result.isEnabled = true
        result.color = preset.color
        result.logoColor = preset.logoColor
        result.brightness = preset.brightness
        return result
    }

    var isValid: Bool {
        !deviceKey.isEmpty && deviceKey.count <= 200 && (1...100).contains(brightness)
            && (color ?? 0) <= 0xFFFFFF
            && (presets ?? [:]).allSatisfy { Self.presetSlots.contains($0.key) && $0.value.isValid }
            && (logoColor.map { $0 <= 0xFFFFFF && color != nil } ?? true)
            && (idleTimeout.map { Self.idleTimeouts.contains($0) && devicePowerPolicy != nil } ?? true)
    }

    /// Native policy that turns lighting off after `seconds`. Measured on G915: a zero off delay
    /// switches off when the power-save delay expires, so the dim stage carries the whole wait.
    static func idlePolicy(_ seconds: Int, from policy: RGBEffects.PowerPolicy) -> RGBEffects.PowerPolicy {
        var result = policy
        result.dimSeconds = UInt16(seconds)
        result.offSeconds = 0
        return result
    }

    func brightnessLimit(percentage: Int?, charging: Bool) -> Int? {
        guard dimsOnBattery == true, !charging, let percentage, (0..<20).contains(percentage) else { return nil }
        return percentage < 10 ? 12 : 25
    }

    /// A missing charge is unknown, not an empty battery. Charging and recovery restore the preference.
    func output(percentage: Int?, charging: Bool, supportsBlinking: Bool) -> Output {
        let low = isEnabled && percentage.map { (0..<10).contains($0) } == true && !charging && lowBattery != .keepColor
        let limit = brightnessLimit(percentage: percentage, charging: charging) ?? 100
        return Output(
            brightness: isEnabled ? min(brightness, limit, low ? 25 : 100) : 0,
            color: low ? 0xFF0000 : color,
            logoColor: low ? nil : logoColor,
            breathing: low && lowBattery == .blinkingRed && supportsBlinking)
    }

    struct Output: Equatable, Sendable {
        var brightness: Int
        var color: UInt32?
        var logoColor: UInt32?
        var breathing: Bool

        func color(forLocation location: UInt16) -> UInt32? {
            location == 2 ? logoColor ?? color : color
        }
    }
}
