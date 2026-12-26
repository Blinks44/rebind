import Foundation
import HIDPP
import IOKit.hid

/// One inventory pass. No receiver notification enable, capture, diversion or settings writes.
@main
struct LogitechProbe {
    static func main() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: HIDPPConstants.vendorID] as CFDictionary)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else {
            print("HID inventory unavailable")
            return
        }
        defer { IOHIDManagerClose(manager, 0) }
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        let receivers: Set<Int> = [0xC52B, 0xC532, 0xC539, 0xC53A, 0xC53D, 0xC53F, 0xC541, 0xC545, 0xC547, 0xC548, 0xC54D]
        var foundEndpoint = false
        for device in devices {
            func property(_ key: String) -> Any? { IOHIDDeviceGetProperty(device, key as CFString) }
            guard let product = property(kIOHIDProductIDKey) as? Int,
                let link = property(kIOHIDTransportKey) as? String,
                let pairs = property(kIOHIDDeviceUsagePairsKey) as? [[String: Int]],
                pairs.contains(where: { [0xFF00, 0xFF43].contains($0[kIOHIDDeviceUsagePageKey] ?? 0) }),
                (property(kIOHIDMaxOutputReportSizeKey) as? Int ?? 0) >= HIDPPConstants.shortReportLength
            else { continue }
            let receiver = link == kIOHIDTransportUSBValue && receivers.contains(product)
            let location = property(kIOHIDLocationIDKey) as? Int ?? 0
            let input = devices.contains { other in
                guard
                    other == device || (location != 0 && IOHIDDeviceGetProperty(other, kIOHIDLocationIDKey as CFString) as? Int == location)
                else { return false }
                guard IOHIDDeviceGetProperty(other, kIOHIDProductIDKey as CFString) as? Int == product,
                    let usages = IOHIDDeviceGetProperty(other, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Int]]
                else { return false }
                return usages.contains {
                    $0[kIOHIDDeviceUsagePageKey] == kHIDPage_GenericDesktop
                        && [kHIDUsage_GD_Mouse, kHIDUsage_GD_Keyboard].contains($0[kIOHIDDeviceUsageKey] ?? 0)
                }
            }
            guard input else { continue }
            foundEndpoint = true
            var answered = false
            print(String(format: "%@ %04X", link, product))
            guard let io = HIDReportDevice(device) else {
                print("  Interface unavailable")
                continue
            }
            defer { io.close() }
            let slots: [UInt8?] = receiver ? Array(1...6) : [nil]
            for slot in slots {
                guard let transport = HIDPPTransport(device: io, deviceIndex: slot, requestTimeout: 1.5),
                    let index = transport.featureIndex(for: .deviceName)
                else { continue }
                let deviceName = DeviceName(transport: transport, featureIndex: index)
                guard let kind = deviceName.kind(), [.mouse, .trackball, .keyboard].contains(kind) else { continue }
                print("  \(slot.map { "slot \($0)" } ?? "direct"): \(deviceName.name() ?? String(describing: kind))")
                inspect(transport, keyboard: kind == .keyboard)
                answered = true
            }
            if !answered { print("  No identified HID++ input. Wake the device and retry.") }
        }
        if !foundEndpoint { print("No compatible Logitech HID interface found.") }
    }

    static func inspect(_ transport: HIDPPTransport, keyboard: Bool) {
        let features: [HIDPPFeatureID] =
            keyboard
            ? [.fnInversion, .fnInversionWithDefault, .multiHostFnInversion]
            : [.thumbWheel, .smartShift, .smartShiftEnhanced, .adjustableDPI, .extendedAdjustableDPI]
        for feature in features + [.reportRate, .extendedReportRate, .reprogControlsV4] {
            let label = String(format: "    %04X", feature.rawValue) + " \(feature)"
            guard let index = transport.request(featureIndex: 0, function: 0, parameters: feature.bytes)?.payload.first else {
                print(label, "no reply")
                continue
            }
            guard index != 0 else {
                print(label, "absent")
                continue
            }
            print(label, "present")
            switch feature {
            case .reportRate:
                if let rate = ReportRate(transport: transport, featureIndex: index).read() {
                    print("      Intervals (ms): \(rate.supportedMilliseconds), current: \(rate.currentMilliseconds)")
                } else {
                    print("      Report interval unavailable")
                }
            case .smartShiftEnhanced:
                if let info = transport.request(featureIndex: index, function: 0, parameters: [])?.payload, info.count >= 4 {
                    print("      Adjustable force: \(info[0] & 1 != 0)")
                }
            case .adjustableDPI:
                let dpi = AdjustableDPI(transport: transport, featureIndex: index)
                if let min = dpi.supportedDPI.min(), let max = dpi.supportedDPI.max() {
                    print("      DPI range: \(min)...\(max), choices: \(dpi.supportedDPI.count)")
                }
                print("      Current DPI: \(dpi.currentDPI().map(String.init) ?? "unknown")")
            case .reprogControlsV4:
                if let count = transport.request(featureIndex: index, function: 0, parameters: [])?.payload.first {
                    print("      Advertised controls: \(count)")
                    for offset in 0..<min(count, 32) {
                        guard let info = transport.request(featureIndex: index, function: 1, parameters: [offset])?.payload,
                            info.count >= 5 else { continue }
                        print(String(format: "      Control %02X%02X, flags %02X", info[0], info[1], info[4]))
                    }
                    if !keyboard {
                        let controls = ReprogControls(transport: transport, featureIndex: index)
                        if let gesture = controls.canDivertStatus(ReprogControls.gestureButton) {
                            print("      Gesture button divertible: \(gesture)")
                        }
                    }
                }
            case .thumbWheel:
                guard let state = ThumbWheel(transport: transport, featureIndex: index).read() else {
                    print("      Wheel state unavailable")
                    continue
                }
                print(
                    "      \(state.mode), native \(state.nativeStepsPerRevolution), diverted \(state.divertedStepsPerRevolution), positive \(state.positiveDirection), inverted \(state.isInverted)"
                )
            default: break
            }
        }
    }
}
