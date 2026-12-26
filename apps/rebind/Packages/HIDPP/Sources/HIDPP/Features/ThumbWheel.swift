// MIT License
// Copyright (c) 2026 Rebind

/// Read-only access to the dedicated HID++ thumb wheel (0x2150).
public struct ThumbWheel: HIDPPFeature {
    public static let featureID = HIDPPFeatureID.thumbWheel
    private let transport: HIDPPTransport
    private let featureIndex: UInt8

    public init(transport: HIDPPTransport, featureIndex: UInt8) {
        self.transport = transport
        self.featureIndex = featureIndex
    }

    public enum Mode: UInt8, Sendable {
        case native = 0, diverted = 1
    }

    public enum Direction: Sendable {
        case leftOrBack, rightOrFront
    }

    public struct State: Equatable, Sendable {
        public let nativeStepsPerRevolution: UInt16
        public let divertedStepsPerRevolution: UInt16
        public let mode: Mode
        public let positiveDirection: Direction
        public let isInverted: Bool

        /// Interpret signed rotation using the device's orientation and current inversion.
        public func direction(for rotation: Int16) -> Direction? {
            guard rotation != 0 else { return nil }
            let positive = (rotation > 0) != isInverted
            return positive == (positiveDirection == .rightOrFront) ? .rightOrFront : .leftOrBack
        }
    }

    /// Missing replies are inconclusive. Never set reporting mode during discovery.
    public func read() -> State? {
        guard featureIndex != 0,
              let info = transport.request(featureIndex: featureIndex, function: 0, parameters: [])?.payload,
              info.count >= 8,
              let status = transport.request(featureIndex: featureIndex, function: 1, parameters: [])?.payload,
              status.count >= 2, let mode = Mode(rawValue: status[0]) else { return nil }
        return State(nativeStepsPerRevolution: UInt16(info[0]) << 8 | UInt16(info[1]),
                     divertedStepsPerRevolution: UInt16(info[2]) << 8 | UInt16(info[3]),
                     mode: mode, positiveDirection: info[4] & 1 == 0 ? .leftOrBack : .rightOrFront,
                     isInverted: status[1] & 1 != 0)
    }

    /// Only long status notifications from this device carry a complete rotation.
    public func rotation(in report: [UInt8]) -> Int16? {
        guard report.count == HIDPPConstants.longReportLength, report[0] == HIDPPConstants.longReportID,
              featureIndex != 0, report[2] == featureIndex, report[3] == 0 else { return nil }
        if let slot = transport.receiverSlot {
            guard report[1] == slot else { return nil }
        } else if !HIDPPConstants.directReplyIndices.contains(report[1]) {
            return nil
        }
        let delta = Int16(bitPattern: UInt16(report[4]) << 8 | UInt16(report[5]))
        return delta == 0 ? nil : delta
    }
}
