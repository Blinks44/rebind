import AppKit
import SwiftUI

/// Lighting rows use the device card and selectors from Sketch 66–69.
struct KeyboardLightingControls: View {
    let state: KeyboardLightingState
    let settings: KeyboardLightingSettings
    let battery: DeviceBattery?
    let failed: Bool
    let save: (KeyboardLightingSettings) -> Void

    var saved: KeyboardLightingSettings?
    var storePreset: ((KeyboardLightingSettings.Preset?, Int) -> Void)?

    private var lowBatteryActive: Bool {
        settings.isEnabled && settings.lowBattery != .keepColor
            && battery.map { $0.percentage < 10 && !$0.isCharging } == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if state.isExperimental {
                Text(.lightingExperimental).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.supportsPower {
                Toggle(
                    isOn: SwiftUI.Binding(
                        get: { settings.isEnabled },
                        set: { value in
                            var updated = settings
                            updated.isEnabled = value
                            save(updated)
                        })
                ) { label(.lightingTitle, state.isExperimental ? .lightingDeviceDescription : .lightingDescription) }
                .toggleStyle(ThemeSwitchStyle())
            }

            if settings.isEnabled || !state.supportsPower {
                if !state.brightnessValues.isEmpty {
                    SettingSlider(
                        title: .lightingBrightness,
                        description: state.isExperimental ? .lightingDeviceBrightnessDescription : .lightingBrightnessDescription,
                        value: lowBatteryActive
                            || settings.brightnessLimit(percentage: battery?.percentage, charging: battery?.isCharging ?? false) != nil
                            ? settings.brightness : max(1, state.brightness),
                        values: state.brightnessValues, valueLabel: { .lightingPercentValue($0) }
                    ) { value in
                        var updated = settings
                        updated.brightness = value
                        save(updated)
                    }
                }
                if state.supportsLogoColor, !state.brightnessValues.isEmpty {
                    Toggle(
                        isOn: SwiftUI.Binding(
                            get: { settings.dimsOnBattery == true },
                            set: { enabled in
                                var updated = settings
                                updated.dimsOnBattery = enabled ? true : nil
                                save(updated)
                            })
                    ) { label(.lightingDim, .lightingDimHint) }
                    .toggleStyle(ThemeSwitchStyle())
                }
                colorRow(logo: false)
                if state.supportsLogoColor, let color = settings.color {
                    Toggle(
                        isOn: SwiftUI.Binding(
                            get: { settings.logoColor != nil },
                            set: { separate in
                                var updated = settings
                                updated.logoColor = separate ? color : nil
                                save(updated)
                            })
                    ) { Text(.lightingSeparateLogo).font(Theme.body).frame(maxWidth: .infinity, alignment: .leading) }
                    .toggleStyle(ThemeSwitchStyle())
                    if settings.logoColor != nil { colorRow(logo: true) }
                }
                if let policy = state.powerPolicy {
                    HStack {
                        label(.lightingIdleTitle, .lightingIdleDescription)
                        MenuSelector(
                            selection: SwiftUI.Binding(
                                get: { settings.idleTimeout },
                                set: { value in
                                    var updated = settings
                                    updated.idleTimeout = value
                                    // Capture the device's own policy once, so Device default can restore it.
                                    if value != nil, updated.devicePowerPolicy == nil { updated.devicePowerPolicy = policy }
                                    save(updated)
                                }), title: .lightingIdleTitle, choices: [nil] + KeyboardLightingSettings.idleTimeouts,
                            label: Self.idleLabel
                        )
                        .fixedSize()
                    }
                }
            }

            if battery != nil, state.supportsLowBattery {
                Theme.separator.frame(height: 1).padding(.vertical, 1)
                VStack(alignment: .leading, spacing: 12) {
                    label(.lightingLowBattery, lowBatteryActive ? .lightingLowBatteryActive : .lightingLowBatteryDescription)
                    SegmentedPicker(
                        selection: SwiftUI.Binding(
                            get: { settings.lowBattery },
                            set: { value in
                                var updated = settings
                                updated.lowBattery = value
                                save(updated)
                            }), title: .lightingLowBattery,
                        options: state.supportsBlinking ? KeyboardLightingSettings.LowBattery.allCases : [.keepColor, .red],
                        label: \.label, fillsWidth: true)
                }
            }
            if let saved {
                HStack {
                    if state.supportsLogoColor, let storePreset {
                        Menu {
                            ForEach(KeyboardLightingSettings.presetSlots, id: \.self) { slot in
                                let preset = saved.presets?[slot]
                                Menu {
                                    if let preset {
                                        Button(.lightingUsePreset) { save(settings.applying(preset)) }
                                    }
                                    if let current = settings.currentPreset, settings.isEnabled {
                                        Button(preset == nil ? LocalizedStringResource.lightingSavePreset : .lightingReplacePreset) {
                                            storePreset(current, slot)
                                        }
                                    }
                                    if preset != nil {
                                        Button(.lightingRemovePreset, role: .destructive) { storePreset(nil, slot) }
                                    }
                                } label: {
                                    Text(.lightingSlot(slot))
                                }
                            }
                        } label: {
                            Text(.lightingFavorites)
                        }
                        .fixedSize().disabled((settings.currentPreset == nil || !settings.isEnabled) && saved.presets == nil)
                    }
                    Spacer()
                    Button(.lightingReapply) { save(saved) }.secondaryButton()
                }
            }
            if failed {
                Label(.lightingWriteFailed, systemImage: "exclamationmark.triangle")
                    .font(Theme.caption).foregroundStyle(Theme.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func colorRow(logo: Bool) -> some View {
        let title: LocalizedStringResource = logo ? .lightingLogo : (settings.logoColor == nil ? .lightingColor : .lightingKeys)
        let hint: LocalizedStringResource =
            logo
            ? .lightingLogoHint
            : (settings.logoColor != nil
                ? .lightingKeysHint : (state.isExperimental ? .lightingDeviceColorDescription : .lightingColorDescription))
        let value = SwiftUI.Binding<UInt32?>(
            get: { logo ? settings.logoColor : settings.color },
            set: { rgb in
                var updated = settings
                if logo { updated.logoColor = rgb } else { updated.color = rgb }
                save(updated)
            })
        return HStack {
            label(title, hint)
            if !state.isExperimental {
                MenuSelector(selection: value, title: title, choices: [0xFFFFFF, 0xFFD8A8, 0x5599FF, 0xFF8844], label: Self.presetName)
                    .fixedSize()
            }
            ColorPicker(
                selection: SwiftUI.Binding(
                    get: { Self.color(value.wrappedValue ?? 0x2CC7E7) },
                    set: { if let rgb = Self.rgb($0) { value.wrappedValue = rgb } }
                ), supportsOpacity: false
            ) { Text(title) }
            .labelsHidden().accessibilityLabel(Text(title))
            .accessibilityValue(value.wrappedValue.map { String(format: "#%06X", $0) } ?? "")
            .help(Text(hint)).frame(width: 44)
        }
    }

    private func label(_ title: LocalizedStringResource, _ description: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.body).foregroundStyle(Theme.textPrimary)
            Text(description).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func presetName(_ color: UInt32?) -> LocalizedStringResource {
        switch color {
        case 0xFFFFFF: .lightingWhite
        case 0xFFD8A8: .lightingWarmWhite
        case 0x5599FF: .lightingBlue
        case 0xFF8844: .lightingAmber
        default: .lightingPresets
        }
    }

    static func idleLabel(_ seconds: Int?) -> LocalizedStringResource {
        guard let seconds else { return .lightingIdleDeviceDefault }
        return seconds < 60 ? .lightingIdleSeconds(seconds) : .durationMinutes(seconds / 60)
    }

    static func color(_ rgb: UInt32) -> Color {
        Color(
            .sRGB, red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255, opacity: 1)
    }

    static func rgb(_ color: Color) -> UInt32? {
        guard let value = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = UInt32((min(max(value.redComponent, 0), 1) * 255).rounded())
        let g = UInt32((min(max(value.greenComponent, 0), 1) * 255).rounded())
        let b = UInt32((min(max(value.blueComponent, 0), 1) * 255).rounded())
        return r << 16 | g << 8 | b
    }
}

extension KeyboardLightingSettings.LowBattery {
    var label: LocalizedStringResource {
        switch self {
        case .keepColor: .lightingKeepColor
        case .red: .lightingRed
        case .blinkingRed: .lightingBlinkingRed
        }
    }
}
