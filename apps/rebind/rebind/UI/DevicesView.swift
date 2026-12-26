import CoreBluetooth
import SwiftUI

/// Main-window page: settings for all mice, then connected mice with settings, discovered keyboards
/// and system battery devices.
struct DevicesView: View {
    let model: AppModel

    @State private var renaming: ConnectedAccessory?

    private var mice: [ConnectedMouse] { model.mouseHardware.mice }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(.settingsDevices).font(Theme.largeTitle).foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).frame(height: 36).accessibilityAddTraits(.isHeader)
                // Compressible like the Settings header, so localized copy cannot grow the window.
                Text(.devicesDescription).font(Theme.body).foregroundStyle(Theme.textSecondary).lineLimit(2)
            }
            .detailMargins().padding(.top, 56).padding(.bottom, 24)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle(.settingsDevices)
        .onAppear { model.mouseHardware.refresh() }
        .sheet(item: $renaming) { device in
            DeviceNameEditor(model: model, deviceKey: device.deviceKey, original: device.name)
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AllMiceCard(model: model)
                if model.mouseHardware.bluetoothBattery.authorization != .allowedAlways {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(
                            model.mouseHardware.bluetoothBattery.authorization == .restricted
                                ? LocalizedStringResource.bluetoothBatteryRestricted : .bluetoothBatteryDescription
                        )
                        .font(Theme.caption).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        Button(
                            model.mouseHardware.bluetoothBattery.authorization == .denied
                                ? LocalizedStringResource.bluetoothBatterySettings : .bluetoothBatteryAllow
                        ) {
                            model.mouseHardware.bluetoothBattery.requestAccess()
                        }.secondaryButton()
                            .disabled(model.mouseHardware.bluetoothBattery.authorization == .restricted)
                    }
                }
                // Only an app that rewrites these settings affects this tab (it also disables the controls).
                let inputs = model.mouseHardware.accessories + mice.map(\.accessory)
                let keyboardControllers = inputs.filter {
                    model.mouseHardware.keyboardLighting[$0.id] != nil
                }.compactMap { model.companionApps.controller(ofVendor: $0.vendorID, gaming: true) }
                let controllers = Set(mice.compactMap { controller(of: $0) } + keyboardControllers)
                if !controllers.isEmpty {
                    CompanionBanner(
                        apps: CompanionApp.known.filter(controllers.contains),
                        message: keyboardControllers.isEmpty ? .companionRunningMessage : .lightingCompanionMessage)
                }
                if !mice.isEmpty || !model.mouseHardware.accessories.isEmpty {
                    ForEach(mice) { mouse in
                        let lighting = model.mouseHardware.keyboardLighting[mouse.id]
                        MouseCard(
                            mouse: mouse, hardwareService: model.mouseHardware,
                            stored: model.configuration.mouseHardware.first { $0.deviceKey == mouse.deviceKey },
                            hardwareLocked: controller(of: mouse) != nil,
                            name: model.configuration.deviceName(for: mouse.deviceKey, original: mouse.name),
                            battery: model.mouseHardware.batteries.first { $0.id == mouse.id },
                            rename: {
                                renaming = mouse.accessory
                            }, save: model.setMouseHardware,
                            lighting: lighting,
                            lightingSettings: lighting.map { lightingSettings(for: mouse.accessory, state: $0) },
                            lightingLocked: model.companionApps.controller(ofVendor: mouse.vendorID, gaming: true) != nil,
                            lightingFailed: model.mouseHardware.lightingErrors.contains(mouse.id),
                            saveLighting: model.setKeyboardLighting
                        )
                        .disabled(model.storageLocked)
                    }
                    ForEach(model.mouseHardware.accessories) { device in
                        Card {
                            VStack(alignment: .leading, spacing: 0) {
                                DeviceIdentityView(
                                    name: model.configuration.deviceName(for: device.deviceKey, original: device.name),
                                    original: device.name, subtitle: "", kind: device.kind,
                                    battery: model.mouseHardware.batteries.first { $0.id == device.id },
                                    rename: { renaming = device })
                                if let lighting = model.mouseHardware.keyboardLighting[device.id] {
                                    Theme.separator.frame(height: 1).padding(.vertical, 16)
                                    KeyboardLightingControls(
                                        state: lighting,
                                        settings: lightingSettings(for: device, state: lighting),
                                        battery: model.mouseHardware.batteries.first { $0.id == device.id },
                                        failed: model.mouseHardware.lightingErrors.contains(device.id),
                                        save: model.setKeyboardLighting,
                                        saved: model.configuration.keyboardLighting.first { $0.deviceKey == device.deviceKey },
                                        storePreset: { preset, slot in
                                            model.storeLightingPreset(preset, slot: slot, deviceKey: device.deviceKey)
                                        }
                                    )
                                    .disabled(model.companionApps.controller(ofVendor: device.vendorID, gaming: true) != nil)
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .disabled(model.storageLocked)
                    }
                } else {
                    emptyState.frame(maxWidth: .infinity).padding(.vertical, 48)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .detailMargins().padding(.bottom, 32)
        }
    }

    private func controller(of mouse: ConnectedMouse) -> CompanionApp? {
        model.companionApps.controller(ofVendor: mouse.vendorID, gaming: mouse.hardware?.hasOnboardProfiles ?? false)
    }

    private func lightingSettings(for device: ConnectedAccessory, state: KeyboardLightingState) -> KeyboardLightingSettings {
        var settings =
            model.configuration.keyboardLighting.first { $0.deviceKey == device.deviceKey }
            ?? KeyboardLightingSettings(deviceKey: device.deviceKey)
        settings.isEnabled = state.isEnabled
        let battery = model.mouseHardware.batteries.first { $0.id == device.id }
        let overridden = settings.lowBattery != .keepColor && battery.map { $0.percentage < 10 && !$0.isCharging } == true
        if state.brightness > 0, !overridden, settings.dimsOnBattery != true { settings.brightness = state.brightness }
        return settings
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            Image(systemName: "computermouse").font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: 56, height: 56)
                .background(Theme.accentTint, in: .rect(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            Text(.devicesEmptyTitle).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                .padding(.top, 20)
            Text(.devicesEmptyDescription).font(Theme.body).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).frame(maxWidth: 420).padding(.top, 8)
        }
    }
}

/// One mouse: its name and battery, the hardware settings it reports, then smooth scrolling.
private struct MouseCard: View {
    let mouse: ConnectedMouse
    let hardwareService: MouseHardware
    let stored: MouseHardwareSettings?
    /// A companion app rewrites the hardware settings; smooth scrolling is Rebind's own.
    let hardwareLocked: Bool
    let name: String
    let battery: DeviceBattery?
    let rename: () -> Void
    let save: (MouseHardwareSettings) -> Void
    let lighting: KeyboardLightingState?
    let lightingSettings: KeyboardLightingSettings?
    let lightingLocked: Bool
    let lightingFailed: Bool
    let saveLighting: (KeyboardLightingSettings) -> Void

    private var settings: MouseHardwareSettings { stored ?? MouseHardwareSettings(deviceKey: mouse.deviceKey) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                identity
                if let hardware = mouse.hardware {
                    Group {
                        if let mode = hardware.wheelMode {
                            separator
                            wheel(mode: mode, sensitivity: hardware.smartShiftSensitivity)
                        }
                        if let enabled = hardware.highResolutionWheel {
                            separator
                            toggle(.devicesHighResolutionWheel, .devicesHighResolutionWheelDescription, isOn: enabled) {
                                var updated = settings
                                updated.highResolutionWheel = $0
                                save(updated)
                            }
                        }
                        if let dpi = hardware.dpi {
                            separator
                            pointerSpeed(dpi: dpi, supported: hardware.supportedDPI)
                            let presets = hardware.dpiPresets
                            if presets.count > 1 {
                                HStack {
                                    Text(.devicesDPIPresets).font(Theme.body)
                                    Spacer()
                                    MenuSelector(
                                        selection: SwiftUI.Binding(get: { dpi }, set: saveDPI),
                                        title: .devicesDPIPresets, choices: presets, label: { .devicesDPIValue($0) }
                                    )
                                    .fixedSize()
                                }.padding(.top, 12)
                            }
                        }
                        if hardware.hasGestureButton {
                            separator
                            toggle(
                                .devicesGestureButton, .devicesGestureButtonDescription,
                                isOn: settings.usesGestureButton == true
                            ) {
                                var updated = settings
                                updated.usesGestureButton = $0
                                save(updated)
                            }
                        }
                    }
                    .disabled(hardwareLocked)
                }
                PollingRateRow(hardware: hardwareService, id: mouse.id).disabled(lightingLocked)
                separator
                smoothScrolling
                if let lighting, let lightingSettings {
                    separator
                    KeyboardLightingControls(
                        state: lighting, settings: lightingSettings,
                        battery: battery, failed: lightingFailed, save: saveLighting
                    )
                    .disabled(lightingLocked)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var separator: some View { Theme.separator.frame(height: 1).padding(.vertical, 16) }

    private var identity: some View {
        DeviceIdentityView(
            name: name, original: mouse.name, subtitle: subtitle, kind: .mouse,
            battery: battery, rename: rename)
    }

    private var subtitle: String {
        let transport: LocalizedStringResource? =
            switch mouse.transport {
            case .bluetooth: .devicesTransportBluetooth
            case .usb: .devicesTransportUSB
            case .receiver: .devicesTransportReceiver
            case .other: nil
            }
        return [mouse.manufacturer, transport.map { AppLocalization.string($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var smoothScrolling: some View {
        toggle(.smoothScrollingTitle, .smoothScrollingDescription, isOn: settings.smoothScrolling == true) {
            var updated = settings
            updated.smoothScrolling = $0
            save(updated)
        }
        if settings.smoothScrolling == true {
            SettingSlider(
                title: .smoothScrollingDistance,
                description: .smoothScrollingDistanceDescription(SmoothScrollingDistance.standard),
                value: settings.smoothScrollingDistance ?? SmoothScrollingDistance.standard,
                values: Array(
                    stride(
                        from: SmoothScrollingDistance.range.lowerBound,
                        through: SmoothScrollingDistance.range.upperBound,
                        by: SmoothScrollingDistance.step)),
                valueLabel: { .smoothScrollingDistanceValue($0) }
            ) { value in
                var updated = settings
                updated.smoothScrollingDistance = value
                save(updated)
            }
            .padding(.top, 16)
            VStack(alignment: .leading, spacing: 8) {
                Text(.smoothScrollingGlide).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                SegmentedPicker(
                    selection: SwiftUI.Binding(
                        get: { settings.smoothScrollingGlide ?? .standard },
                        set: {
                            var updated = settings
                            updated.smoothScrollingGlide = $0
                            save(updated)
                        }),
                    title: .smoothScrollingGlide, options: SmoothScrollingGlide.allCases, label: \.label,
                    fillsWidth: true)
            }
            .padding(.top, 16)
        }
    }

    @ViewBuilder private func wheel(mode: WheelMode, sensitivity: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            label(.devicesScrollWheel, .devicesScrollWheelDescription)
            SegmentedPicker(
                selection: SwiftUI.Binding(
                    get: { mode },
                    set: { mode in
                        var updated = settings
                        updated.wheelMode = mode
                        updated.smartShiftSensitivity = updated.smartShiftSensitivity ?? sensitivity
                        save(updated)
                    }),
                title: .devicesScrollWheel, options: WheelMode.allCases, label: \.label, fillsWidth: true)
        }
        if mode == .smartShift {
            SettingSlider(
                title: .devicesSmartShiftSensitivity, description: .devicesSmartShiftSensitivityDescription,
                value: sensitivity, values: Array(MouseHardwareSettings.sensitivityRange)
            ) { value in
                var updated = settings
                updated.wheelMode = .smartShift
                updated.smartShiftSensitivity = value
                save(updated)
            }
            .padding(.top, 16)
        }
    }

    private func pointerSpeed(dpi: Int, supported: [Int]) -> some View {
        SettingSlider(
            title: .devicesPointerSpeed, description: .devicesPointerSpeedDescription, value: dpi,
            values: supported, valueLabel: { .devicesDPIValue($0) },
            commit: saveDPI)
    }

    private func saveDPI(_ value: Int) {
        var updated = settings
        updated.dpi = value
        save(updated)
    }

    private func toggle(
        _ title: LocalizedStringResource, _ description: LocalizedStringResource, isOn: Bool,
        set: @escaping @MainActor @Sendable (Bool) -> Void
    ) -> some View {
        Toggle(isOn: SwiftUI.Binding(get: { isOn }, set: set)) { label(title, description) }
            .toggleStyle(ThemeSwitchStyle())
    }

    private func label(_ title: LocalizedStringResource, _ description: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.body).foregroundStyle(Theme.textPrimary)
            Text(description).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension SmoothScrollingGlide {
    var label: LocalizedStringResource {
        switch self {
        case .short: .glideShort
        case .standard: .glideStandard
        case .long: .glideLong
        }
    }
}

extension WheelMode {
    var label: LocalizedStringResource {
        switch self {
        case .smartShift: .wheelModeSmartShift
        case .alwaysClick: .wheelModeAlwaysClick
        case .alwaysFreeSpin: .wheelModeAlwaysFreeSpin
        }
    }
}

private struct PollingRateRow: View {
    let hardware: MouseHardware
    let id: String

    var body: some View {
        if let rate = hardware.reportRates[id] {
            Theme.separator.frame(height: 1).padding(.vertical, 16)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(.devicesPollingRate).font(Theme.body).foregroundStyle(Theme.textPrimary)
                    Text(
                        rate.failed ? LocalizedStringResource.devicesRateFailed : .devicesRateHint
                    )
                    .font(Theme.caption).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                MenuSelector(
                    selection: SwiftUI.Binding(
                        get: { rate.current },
                        set: { value in
                            if let value { hardware.setReportInterval(value, for: id) }
                        }), title: .devicesPollingRate, choices: rate.intervals.map(Optional.some),
                    label: Self.label
                )
                .fixedSize().disabled(rate.applying || rate.refreshing)
            }
        }
    }

    private static func label(_ milliseconds: Int?) -> LocalizedStringResource {
        guard let milliseconds, milliseconds > 0 else { return .devicesRateUnknown }
        return .devicesRateValue(1000 / milliseconds)
    }
}
