import Foundation
import HIDPP
import Testing

struct LogitechDiscoveryTests {
    private func reader(info: [UInt8], status: [UInt8]?) -> MockHIDPPDevice {
        let io = MockHIDPPDevice()
        io.responseProvider = { report in
            let payload: [UInt8]?
            switch report[3] >> 4 {
            case 0: payload = info
            case 1: payload = status
            default: return nil
            }
            guard let payload else { return nil }
            return Data(report.prefix(4)) + Data(payload) + Data(repeating: 0, count: 16 - payload.count)
        }
        return io
    }

    @Test(arguments: [false, true], [false, true])
    func directionUsesBothOrientationAndInversion(forward: Bool, inverted: Bool) throws {
        let io = reader(info: [0, 20, 1, 44, forward ? 1 : 0, 0, 0, 0], status: [0, inverted ? 7 : 6])
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: 3))
        let wheel = ThumbWheel(transport: transport, featureIndex: 12)
        let state = try #require(wheel.read())
        #expect(state.nativeStepsPerRevolution == 20)
        #expect(state.divertedStepsPerRevolution == 300)
        #expect(state.mode == .native)
        #expect(state.direction(for: 0) == nil)
        #expect(state.direction(for: 1) == (forward != inverted ? .rightOrFront : .leftOrBack))
        #expect(state.direction(for: .min) == (forward != inverted ? .leftOrBack : .rightOrFront))
        #expect(io.reports.map { Array($0[1...3]) } == [[3, 12, 8], [3, 12, 24]])
        #expect(io.reports.allSatisfy { $0.dropFirst(4).allSatisfy { $0 == 0 } })
    }

    @Test func incompleteOrUnknownWheelStateIsNotNative() throws {
        for status: [UInt8]? in [nil, [2, 0], [1, 0]] {
            let io = reader(info: [0, 12, 0, 48, 0, 0, 0, 0], status: status)
            let transport = try #require(HIDPPTransport(device: io, deviceIndex: nil))
            let wheel = ThumbWheel(transport: transport, featureIndex: 9)
            #expect(wheel.read()?.mode == (status?.first == 1 ? .diverted : nil))
            #expect(io.reports.count == 2)
        }
    }

    @Test(arguments: [UInt8?(nil), 2])
    func decodeOnlyDedicatedWheelNotifications(slot: UInt8?) throws {
        let transport = try #require(HIDPPTransport(device: MockHIDPPDevice(), deviceIndex: slot))
        let wheel = ThumbWheel(transport: transport, featureIndex: 12)
        var report: [UInt8] = [0x11, slot ?? 0xFF, 12, 0, 0xFF, 0xFE] + Array(repeating: 0, count: 14)
        #expect(wheel.rotation(in: report) == -2)
        #expect(wheel.rotation(in: Array(report.prefix(7))) == nil)
        for (index, value): (Int, UInt8) in [(0, 0x10), (1, 3), (2, 11), (3, 8), (3, 0x10)] {
            var unrelated = report
            unrelated[index] = value
            #expect(wheel.rotation(in: unrelated) == nil)
        }
        report[4] = 0
        #expect(wheel.rotation(in: report) == 254)
        report[5] = 0
        #expect(wheel.rotation(in: report) == nil)
    }

    @Test(arguments: [0, 1, 8, 9])
    func standardReportRateIsReadOnly(_ interval: UInt8) throws {
        let io = reader(info: [0x8B], status: [interval])
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: nil))
        let state = ReportRate(transport: transport, featureIndex: 6).read()
        if (1...8).contains(interval) {
            #expect(state?.supportedMilliseconds == [1, 2, 4, 8])
            #expect(state?.currentMilliseconds == Int(interval))
        } else {
            #expect(state == nil)
        }
        #expect(io.reports.map { $0[3] >> 4 } == [0, 1])
    }

    @Test(arguments: [true, false])
    func verifyRateEvenAfterLostAcknowledgment(changed: Bool) throws {
        let io = MockHIDPPDevice()
        var interval: UInt8 = 1
        io.responseProvider = { report in
            if report[3] >> 4 == 2 {
                if changed { interval = report[4] }
                return nil
            }
            return Data(report.prefix(4)) + Data([report[3] >> 4 == 0 ? 0x8B : interval]) + Data(repeating: 0, count: 15)
        }
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: 1))
        let feature = ReportRate(transport: transport, featureIndex: 6)
        let actual = feature.set(milliseconds: 2) { true }
        #expect(actual?.currentMilliseconds == (changed ? 2 : 1))
        #expect(io.reports.map { $0[3] >> 4 } == [0, 1, 2, 0, 1])
        #expect(Array(io.reports[2][1...4]) == [1, 6, 0x28, 2])
    }

    @Test func rateRequiresCurrentPermissionAndSupportedInterval() throws {
        let io = reader(info: [0x8B], status: [1])
        let transport = try #require(HIDPPTransport(device: io, deviceIndex: 1))
        let feature = ReportRate(transport: transport, featureIndex: 6)
        #expect(feature.set(milliseconds: 3) { true } == nil)
        #expect(feature.set(milliseconds: 1) { true }?.currentMilliseconds == 1)
        _ = feature.set(milliseconds: 2) { io.reports.count < 6 }
        #expect(!io.reports.contains { $0[3] >> 4 == 2 })
    }
}
