// MIT License
// Copyright (c) 2026 Rebind

/// Standard HID++ 0x8060 intervals. Extended 0x8061 uses a different encoding.
public struct ReportRate: HIDPPFeature {
    public static let featureID = HIDPPFeatureID.reportRate
    private let transport: HIDPPTransport
    private let featureIndex: UInt8

    public init(transport: HIDPPTransport, featureIndex: UInt8) {
        self.transport = transport
        self.featureIndex = featureIndex
    }

    public struct State: Equatable, Sendable {
        public let supportedMilliseconds: [Int]
        public let currentMilliseconds: Int
    }

    public func read() -> State? {
        guard featureIndex != 0,
              let mask = transport.request(featureIndex: featureIndex, function: 0, parameters: [])?.payload.first,
              mask != 0,
              let current = transport.request(featureIndex: featureIndex, function: 1, parameters: [])?.payload.first,
              (1...8).contains(current) else { return nil }
        let supported = (1...8).filter { mask & (1 << ($0 - 1)) != 0 }
        return State(supportedMilliseconds: supported, currentMilliseconds: Int(current))
    }

    /// Request a volatile interval once. Only a fresh read can confirm the result.
    /// Never change onboard profile mode to force the device to accept a rate.
    public func set(milliseconds: Int, canWrite: @escaping () -> Bool) -> State? {
        guard canWrite(), let before = read(),
              before.supportedMilliseconds.contains(milliseconds) else { return nil }
        if before.currentMilliseconds == milliseconds { return before }
        _ = transport.requestOnce(featureIndex: featureIndex, function: 2,
                                  parameters: [UInt8(milliseconds)], until: canWrite)
        return read()
    }
}
