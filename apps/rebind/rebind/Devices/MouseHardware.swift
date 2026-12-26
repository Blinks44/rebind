import Foundation
import HIDPP
import IOKit.hid
import Synchronization

/// A connected mouse as Settings shows it.
nonisolated struct ConnectedMouse: Identifiable, Equatable, Sendable {
    enum Transport: Equatable, Sendable { case bluetooth, usb, receiver, other }

    /// Unique for this connection: the device's IOKit location plus its receiver slot.
    let id: String
    var name: String
    var manufacturer: String?
    var transport: Transport
    var vendorID: Int
    /// What a supported Logitech mouse reports; nil for every other mouse.
    var hardware: LogitechDeviceState?

    var deviceKey: String { MouseHardwareSettings.deviceKey(vendorID: vendorID, name: name) }
    var accessory: ConnectedAccessory { ConnectedAccessory(id: id, name: name, kind: .mouse, vendorID: vendorID) }
}

/// The charge of a connected mouse, keyboard or trackpad, for the Menu Bar item.
nonisolated struct DeviceBattery: Identifiable, Equatable, Sendable {
    enum Kind: Sendable { case mouse, keyboard, trackpad, other }
    let id: String
    var name: String
    var kind: Kind
    var percentage: Int
    var isCharging: Bool
    var isLow: Bool { !isCharging && (0...15).contains(percentage) }
    var vendorID: Int = 0
    /// All input collections declared by a composite BLE HID Report Map, if known.
    var reportedKinds: Set<Kind>? = nil

    var deviceKey: String { MouseHardwareSettings.deviceKey(vendorID: vendorID, name: name) }
}

/// Discovered keyboards and battery devices that have no mouse settings.
nonisolated struct ConnectedAccessory: Identifiable, Equatable, Sendable {
    let id: String
    var name: String
    var kind: DeviceBattery.Kind
    var vendorID: Int

    var deviceKey: String { MouseHardwareSettings.deviceKey(vendorID: vendorID, name: name) }
}

/// Lists connected mice and keeps supported Logitech mice set as stored. Discovery runs on
/// the main run loop; HID++ requests run one at a time on `queue` because each one waits
/// for the mouse to answer.
@MainActor @Observable final class MouseHardware {

    private(set) var mice: [ConnectedMouse] = []
    struct RateControl {
        let intervals: [Int]
        var current: Int?
        var refreshing = false
        var applying = false
        var failed = false

        nonisolated static func recognizes(name: String?, product: Int, usb: Bool, slot: UInt8?, keyboard: Bool) -> Bool {
            usb && slot == 1 && !keyboard && product == 0xC539 && name == "G603 Wireless Gaming Mouse"
        }
    }

    private(set) var reportRates: [String: RateControl] = [:]
    private(set) var keyboardLighting: [String: KeyboardLightingState] = [:]
    private(set) var lightingErrors: Set<String> = []
    private(set) var lightingApplying: Set<String> = []
    @ObservationIgnored var storedLighting: () -> [KeyboardLightingSettings] = { [] }
    /// Nil until HID discovery is available; independent of capture admission and finger activity.
    private(set) var externalTrackpadConnected: Bool?
    /// Charges of Logitech devices (mice and keyboards) and of devices macOS reports, by name.
    private(set) var batteries: [DeviceBattery] = []

    var logitechCapabilitySummaries: [String] {
        sessions.values.flatMap { $0.mice.compactMap(\.capabilitySummary) }.sorted()
    }
    let bluetoothBattery = BluetoothBatteryMonitor()
    private var logitechAccessories: [String: [ConnectedAccessory]] = [:]
    private var otherInputs: [ConnectedAccessory] = []

    var accessories: [ConnectedAccessory] {
        let listed = logitechAccessories.sorted { $0.key < $1.key }.flatMap(\.value) + otherInputs
        let known = Set(mice.map(\.deviceKey) + listed.map(\.deviceKey))
        // Devices is for input hardware; a macOS battery reading alone does not qualify
        // a headset or an unclassified accessory for a settings card.
        return listed
            + batteries.filter { $0.kind != .other && !known.contains($0.deviceKey) }.map {
                ConnectedAccessory(id: $0.id, name: $0.name, kind: $0.kind, vendorID: $0.vendorID)
            }
    }
    @ObservationIgnored private var logitechBatteries: [String: [DeviceBattery]] = [:]
    @ObservationIgnored private var batteryTimer: Timer?
    @ObservationIgnored private var wakeRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var manager: IOHIDManager?
    @ObservationIgnored private var discoveryAvailable = false
    @ObservationIgnored private var devices: [String: [IOHIDDevice]] = [:]
    /// Open HID++ endpoints and the mice found behind each, by IOKit location.
    @ObservationIgnored private var sessions: [String: Session] = [:]
    @ObservationIgnored private var batterySessions: [String: BatterySession] = [:]
    @ObservationIgnored private var peripheralBatteries: [String: DeviceBattery] = [:]
    @ObservationIgnored private var rebuildScheduled = false
    /// Tells when macOS adds or removes a battery reading of its own (Magic devices).
    @ObservationIgnored private var systemBatteryNotifications: IONotificationPortRef?
    @ObservationIgnored private var systemBatteryIterators: [io_iterator_t] = []
    /// The stored settings, written to a mouse of the same model whenever it connects.
    @ObservationIgnored var storedSettings: () -> [MouseHardwareSettings] = { [] }
    /// Whether Rebind may write to mice of a vendor now (no companion app controls them).
    /// Arguments: vendor, and whether it is a gaming mouse with onboard profiles.
    @ObservationIgnored var canWrite: (Int, Bool) -> Bool = { _, _ in true }
    /// Inventory notification before any newly discovered hardware can receive settings.
    @ObservationIgnored var connectedVendorsChanged: (Set<Int>) -> Void = { _ in }
    /// Receives presses (true) and releases of a diverted gesture button, on the HID report thread.
    @ObservationIgnored var gestureButtonChanged: @Sendable (Bool) -> Void = { _ in }
    @ObservationIgnored private let gestureButtonInput = GestureButtonInput()
    /// Receives smooth scrolling per HID service that sends a mouse's wheel events.
    @ObservationIgnored var smoothScrollingChanged: ([UInt64: SmoothScrollingSettings]) -> Void = { _ in }

    /// One opened HID++ endpoint (a device or a receiver) and the devices found behind it. Its
    /// requests wait for answers, so each endpoint has its own serial queue: a sleeping keyboard
    /// never delays a mouse on another receiver.
    private final class Session {
        let id = UUID()
        let io: HIDReportDevice
        let endpoint: IOHIDDevice
        let endpointEntryID: UInt64
        let queue: DispatchQueue
        let writeAccess = DeviceWriteAccess()
        let gestureOwnership = GestureButtonOwnership()
        let lightingOwnership = KeyboardLightingOwnership()
        var pendingLighting: [String: (KeyboardLightingSettings, @MainActor (Bool) -> Void)] = [:]
        var mice: [LogitechDevice] = []
        var states: [UInt8?: LogitechDeviceState] = [:]
        var probed = false
        var isProbing = false
        var needsProbe = false
        var directProbeRetries = 0
        var probeRetryTask: Task<Void, Never>?
        /// The receiver slot that just reported a connection, asked first by the next probe.
        var firstSlot: UInt8?
        var isReadingBattery = false
        var applying: Set<String> = []
        var pendingSettings: [String: MouseHardwareSettings] = [:]
        init(io: HIDReportDevice, endpoint: IOHIDDevice, endpointEntryID: UInt64, location: String) {
            self.io = io
            self.endpoint = endpoint
            self.endpointEntryID = endpointEntryID
            queue = DispatchQueue(label: "Rebind HID++ \(location)", qos: .utility)
        }
    }

    /// One in-flight read per physical location; late results are rejected by session identity.
    private final class BatterySession {
        let reader: PeripheralBatteryReader
        let queue: DispatchQueue
        let device: ConnectedAccessory
        let interfaceIDs: Set<UInt64>
        var isReading = false
        init(reader: PeripheralBatteryReader, device: ConnectedAccessory, interfaceIDs: Set<UInt64>) {
            self.reader = reader
            self.device = device
            self.interfaceIDs = interfaceIDs
            queue = DispatchQueue(label: "Rebind battery \(device.id)", qos: .utility)
        }
    }

    /// An initial inventory also supports previews and native layout checks without starting discovery.
    init(
        mice: [ConnectedMouse] = [], accessories: [ConnectedAccessory] = [], lighting: [String: KeyboardLightingState] = [:],
        batteries: [DeviceBattery] = [], lightingErrors: Set<String> = [], reportRates: [String: RateControl] = [:]
    ) {
        self.reportRates = reportRates
        self.mice = mice
        otherInputs = accessories
        keyboardLighting = lighting
        self.batteries = batteries
        self.lightingErrors = lightingErrors
    }

    func start() {
        guard manager == nil else { return }
        // Discovery does not open/schedule every matched interface (including vendor-only
        // headset interfaces). Each positively identified reader manages its own device.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
        let matching: [[String: Int]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard],
            [kIOHIDDeviceUsagePageKey: kHIDPage_Digitizer, kIOHIDDeviceUsageKey: kHIDUsage_Dig_TouchPad],
            [kIOHIDVendorIDKey: 0x046D, kIOHIDDeviceUsagePageKey: 0xFF00],
            [kIOHIDVendorIDKey: 0x046D, kIOHIDDeviceUsagePageKey: 0xFF43],
            [kIOHIDVendorIDKey: 0x1532],
            [kIOHIDVendorIDKey: 0x1038],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(
            manager,
            { context, _, _, device in
                guard let context else { return }
                MainActor.assumeIsolated { Unmanaged<MouseHardware>.fromOpaque(context).takeUnretainedValue().added(device) }
            }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(
            manager,
            { context, _, _, device in
                guard let context else { return }
                MainActor.assumeIsolated { Unmanaged<MouseHardware>.fromOpaque(context).takeUnretainedValue().removed(device) }
            }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let discoveryResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
        discoveryAvailable = discoveryResult == kIOReturnSuccess
        if discoveryAvailable {
            // Include the initial inventory before publishing absence, including the zero-device case.
            let initialDevices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
            for device in initialDevices { added(device) }
            scheduleRebuild()
        }
        observeSystemBatteries()
        bluetoothBattery.changed = { [weak self] in self?.publishBatteries() }
        bluetoothBattery.startIfAuthorized()
        // Charges change slowly; a few reads every five minutes are enough for the Menu Bar.
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBatteries() }
        }
        publishBatteries()
    }

    func stop() {
        cancelWakeRefresh()
        gestureButtonInput.removeAll(changed: gestureButtonChanged)
        bluetoothBattery.stop()
        guard let manager else { return }
        batteryTimer?.invalidate()
        batteryTimer = nil
        releaseKeyboardLighting()
        for session in sessions.values { session.writeAccess.update(standard: false, gaming: false) }
        releaseGestureButtons()
        for iterator in systemBatteryIterators { IOObjectRelease(iterator) }
        systemBatteryIterators = []
        if let systemBatteryNotifications { IONotificationPortDestroy(systemBatteryNotifications) }
        systemBatteryNotifications = nil
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
        externalTrackpadConnected = nil
        discoveryAvailable = false
        for session in sessions.values {
            session.probeRetryTask?.cancel()
            session.probeRetryTask = nil
            session.io.close()
        }
        sessions = [:]
        devices = [:]
        connectedVendorsChanged([])
        mice = []
        reportRates = [:]
        keyboardLighting = [:]
        lightingErrors = []
        lightingApplying = []
        logitechAccessories = [:]
        otherInputs = []
        logitechBatteries = [:]
        batterySessions = [:]
        peripheralBatteries = [:]
        batteries = []
    }

    func cancelWakeRefresh() {
        wakeRefreshTask?.cancel()
        wakeRefreshTask = nil
    }

    /// Refreshes immediately after system wake and once more after Bluetooth links finish
    /// re-enumerating, so devices whose HID interfaces settle shortly after wake still recover.
    func handleWake() {
        guard manager != nil else { return }
        refresh()
        wakeRefreshTask?.cancel()
        wakeRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.wakeRefreshTask = nil
            self.refresh()
        }
    }

    /// Reads every supported mouse again and writes its stored settings: when Devices opens,
    /// after a configuration restore and when a companion app quits. A mouse behind a receiver
    /// that wakes from sleep is not noticed; it keeps its own settings anyway.
    func refresh() {
        guard manager != nil else { return }
        let existing = sessions.mapValues(\.id)
        rebuild()
        for (location, id) in existing {
            guard let session = sessions[location], session.id == id else { continue }
            session.directProbeRetries = 0
            session.writeAccess.invalidate()
            session.pendingSettings = [:]
            session.pendingLighting = [:]
            probe(location)
        }
        refreshBatteries()
    }

    func setReportInterval(_ milliseconds: Int, for id: String) {
        guard let control = reportRates[id], !control.applying, control.intervals.contains(milliseconds),
            let location = id.split(separator: "#").first.map(String.init),
            let session = sessions[location], !session.isProbing, canWrite(0x046D, true),
            let device = session.mice.first(where: { $0.slot == Self.slot(of: id) })
        else { return }
        let access = session.writeAccess
        let revision = access.revision
        reportRates[id]?.applying = true
        session.queue.async { [weak self] in
            let result = device.setReportInterval(milliseconds) { access.allows(gaming: true, revision: revision) }
            Task { @MainActor in
                guard let self, self.sessions[location]?.mice.contains(where: { $0 === device }) == true else { return }
                self.reportRates[id]?.applying = false
                self.reportRates[id]?.current = result?.currentMilliseconds
                self.reportRates[id]?.failed = result?.currentMilliseconds != milliseconds
            }
        }
    }

    /// Writes new settings to every connected mouse of this model.
    func apply(_ settings: MouseHardwareSettings) {
        for (location, session) in sessions where session.probed {
            var matched = false
            for mouse in mice
            where mouse.deviceKey == settings.deviceKey && mouse.hardware != nil
                && mouse.id.hasPrefix(location + "#")
                && canWrite(mouse.vendorID, mouse.hardware?.hasOnboardProfiles ?? false)
            {
                matched = true
                apply(settings, to: mouse, at: location, session: session)
            }
            if matched { listen(to: session, at: location) }
        }
    }

    private func apply(_ settings: MouseHardwareSettings, to mouse: ConnectedMouse, at location: String, session: Session) {
        let gaming = mouse.hardware?.hasOnboardProfiles ?? false
        session.writeAccess.update(standard: canWrite(mouse.vendorID, false), gaming: canWrite(mouse.vendorID, true))
        guard session.writeAccess.allows(gaming: gaming), let found = session.mice.first(where: { $0.slot == Self.slot(of: mouse.id) })
        else { return }
        update(id: mouse.id, state: Self.expected(mouse.hardware, after: settings))
        guard session.applying.insert(mouse.id).inserted else {
            session.pendingSettings[mouse.id] = settings
            return
        }
        let io = session.io
        let access = session.writeAccess
        let revision = access.revision
        session.queue.async { [weak self] in
            let state = found.apply(settings, canWrite: { access.allows(gaming: gaming, revision: revision) })
            Task { @MainActor in
                guard let self, let current = self.sessions[location], current.io === io else { return }
                current.applying.remove(mouse.id)
                if let pending = current.pendingSettings.removeValue(forKey: mouse.id),
                    let mouse = self.mice.first(where: { $0.id == mouse.id })
                {
                    self.apply(pending, to: mouse, at: location, session: current)
                } else if access.revision == revision {
                    self.update(id: mouse.id, state: state)
                }
            }
        }
    }

    /// Coalesces color-panel changes; only the latest confirmed transaction reaches persistence.
    func applyLighting(_ settings: KeyboardLightingSettings, completion: @escaping @MainActor (Bool) -> Void) {
        let inputs = Dictionary(
            (accessories + mice.map(\.accessory)).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        ).values
        for (location, session) in sessions where session.probed {
            for device in inputs where device.deviceKey == settings.deviceKey && device.id.hasPrefix(location + "#") {
                guard let keyboard = session.mice.first(where: { $0.slot == Self.slot(of: device.id) }),
                    keyboard.lighting != nil
                else { continue }
                if lightingApplying.contains(device.id) {
                    session.pendingLighting[device.id] = (settings, completion)
                } else {
                    applyLighting(settings, to: device, keyboard: keyboard, at: location, session: session, completion: completion)
                }
            }
        }
    }

    private func applyLighting(
        _ settings: KeyboardLightingSettings, to device: ConnectedAccessory, keyboard: LogitechDevice,
        at location: String, session: Session, completion: @escaping @MainActor (Bool) -> Void
    ) {
        guard canWrite(device.vendorID, true) else {
            completion(false)
            return
        }
        session.writeAccess.update(standard: canWrite(device.vendorID, false), gaming: canWrite(device.vendorID, true))
        lightingApplying.insert(device.id)
        let io = session.io
        let access = session.writeAccess
        let revision = access.revision
        let battery = batteries.first { $0.id == device.id }
        let previous = storedLighting().first { $0.deviceKey == device.deviceKey }
        session.queue.async { [weak self] in
            let allowed = { access.allows(gaming: true, revision: revision) }
            let success =
                keyboard.lighting?.apply(
                    settings, percentage: battery?.percentage,
                    charging: battery?.isCharging ?? false, canWrite: allowed) == true
            if !success, let previous, allowed() {
                _ = keyboard.lighting?.apply(
                    previous, percentage: battery?.percentage,
                    charging: battery?.isCharging ?? false, canWrite: allowed)
            }
            let state = keyboard.lighting?.read()
            Task { @MainActor in
                guard let self, let current = self.sessions[location], current.io === io else { return }
                self.lightingApplying.remove(device.id)
                if let pending = current.pendingLighting.removeValue(forKey: device.id) {
                    self.applyLighting(pending.0, to: device, keyboard: keyboard, at: location, session: current, completion: pending.1)
                } else if access.revision == revision {
                    if let state { self.keyboardLighting[device.id] = state }
                    if success { self.lightingErrors.remove(device.id) } else { self.lightingErrors.insert(device.id) }
                    completion(success)
                }
            }
        }
    }

    /// Called before revoking connection writes during orderly shutdown. Never competes with G HUB.
    private func releaseKeyboardLighting() {
        let done = DispatchGroup()
        for session in sessions.values {
            session.pendingLighting = [:]
            let allowed = canWrite(0x046D, true)
            let ownership = session.lightingOwnership
            session.queue.async(group: done) { ownership.releaseAll(canWrite: { allowed }) }
        }
        _ = done.wait(timeout: .now() + 1.5)
    }

    private func added(_ device: IOHIDDevice) {
        let location = Self.location(of: device)
        guard devices[location]?.contains(device) != true else { return }
        // IOHIDManagerSetDeviceMatchingMultiple delivers one IOHIDDevice wrapper per matching
        // dictionary for the same composite Bluetooth IOHIDUserDevice. Keep one handle per
        // registry entry so disconnect empties the location cleanly.
        let entryID = Self.registryEntryID(of: device)
        if entryID != 0,
            devices[location]?.contains(where: { Self.registryEntryID(of: $0) == entryID }) == true
        {
            return
        }
        devices[location, default: []].append(device)
        scheduleRebuild()
    }

    private func removed(_ device: IOHIDDevice) {
        // A device that is going away may no longer report the properties its location was
        // derived from; find it where it was filed when it arrived. Match by IORegistryEntryID
        // too: IOHIDManagerSetDeviceMatchingMultiple creates one wrapper per matching dictionary
        // for a composite Bluetooth device, and IOHIDManager's removal callback can deliver only a
        // sibling wrapper rather than the one retained in `devices`.
        let entryID = Self.registryEntryID(of: device)
        let matches: (IOHIDDevice) -> Bool = {
            $0 == device || (entryID != 0 && Self.registryEntryID(of: $0) == entryID)
        }
        guard let location = devices.first(where: { $0.value.contains(where: matches) })?.key else { return }
        devices[location]?.removeAll(where: matches)
        if let session = sessions[location],
            session.endpoint == device || (entryID != 0 && session.endpointEntryID == entryID)
        {
            closeSession(at: location)
        }
        if devices[location]?.isEmpty == true { clearLocation(location) }
        scheduleRebuild()
    }

    private func clearLocation(_ location: String) {
        devices[location] = nil
        closeSession(at: location)
        batterySessions[location] = nil
        peripheralBatteries[location] = nil
        bluetoothBattery.refresh()
        publishBatteries()
    }

    private func closeSession(at location: String) {
        guard let session = sessions.removeValue(forKey: location) else { return }
        // The HID++ endpoint can disappear while sibling HID interfaces stay connected.
        // Old completions are discarded by IO identity, so clear in-flight flags here too.
        mice.removeAll { $0.id.hasPrefix(location + "#") }
        logitechBatteries[location] = nil
        logitechAccessories[location] = nil
        reportRates = reportRates.filter { !$0.key.hasPrefix(location + "#") }
        keyboardLighting = keyboardLighting.filter { !$0.key.hasPrefix(location + "#") }
        lightingErrors = lightingErrors.filter { !$0.hasPrefix(location + "#") }
        lightingApplying = lightingApplying.filter { !$0.hasPrefix(location + "#") }
        session.probeRetryTask?.cancel()
        session.probeRetryTask = nil
        gestureButtonInput.remove(connection: session.id, changed: gestureButtonChanged)
        session.writeAccess.update(standard: false, gaming: false)
        session.io.close()
    }

    /// Drops terminated IOKit services and their sessions even if a removal callback was skipped
    /// or arrived after a reconnected Bluetooth device with the same LocationID.
    private func pruneDeadDevices() {
        for location in Array(devices.keys) {
            devices[location]?.removeAll { !Self.isAlive($0) }
            if let session = sessions[location],
                !Self.isAlive(session.endpoint) || devices[location]?.contains(session.endpoint) != true
            {
                closeSession(at: location)
            }
            if devices[location]?.isEmpty == true { clearLocation(location) }
        }
    }

    /// Devices arrive one interface at a time; list them once the burst is over.
    private func scheduleRebuild() {
        guard !rebuildScheduled else { return }
        rebuildScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            rebuildScheduled = false
            rebuild()
        }
    }

    private func rebuild() {
        pruneDeadDevices()
        connectedVendorsChanged(
            Set(
                devices.values.joined().compactMap {
                    Self.property($0, kIOHIDVendorIDKey) as Int?
                }))
        if discoveryAvailable {
            externalTrackpadConnected = devices.values.joined().contains { Self.inputKind(of: $0) == .trackpad }
        }
        var list: [ConnectedMouse] = []
        var accessories: [ConnectedAccessory] = []
        for (location, interfaces) in devices.sorted(by: { $0.key < $1.key }) {
            let descriptors = interfaces.map(Self.interfaceInfo)
            // A Logitech keyboard has no mouse interface but still reports its battery over HID++.
            let vendorID = descriptors.first(where: { $0.vendorID != 0 })?.vendorID ?? 0
            // Only mice, keyboards and their receivers: a Logitech headset has a vendor interface too,
            // and asking it for HID++ devices only kept the queue waiting for seconds.
            if sessions[location] == nil,
                Self.allowsHIDPP(vendorID: vendorID, usages: interfaces.flatMap(Self.usagePairs)),
                let endpoint = interfaces.first(where: Self.carriesHIDPP),
                let io = HIDReportDevice(endpoint)
            {
                sessions[location] = Session(
                    io: io, endpoint: endpoint, endpointEntryID: Self.registryEntryID(of: endpoint), location: location)
                probe(location)
            }
            let pointerIndex = Self.pointerInterfaceIndex(
                in: descriptors, hasHIDPP: sessions[location] != nil,
                knownLogitechKeyboards: sessions[location]?.mice.map(\.isKeyboard))
            let pointer = pointerIndex.map { interfaces[$0] }
            let inputs = interfaces.filter { Self.inputKind(of: $0) != nil }
            let primaryInputIndex = pointerIndex ?? Self.accessoryInputIndex(in: descriptors)
            if let primaryInputIndex,
                let kind = pointerIndex != nil ? DeviceBattery.Kind.mouse : descriptors[primaryInputIndex].inputKind
            {
                let input = interfaces[primaryInputIndex]
                let identity = ConnectedAccessory(
                    id: location, name: Self.property(input, kIOHIDProductKey) ?? "",
                    kind: kind, vendorID: vendorID)
                let interfaceIDs = Set(interfaces.map(Self.registryEntryID))
                if batterySessions[location]?.interfaceIDs != interfaceIDs {
                    let productID: Int = Self.property(input, kIOHIDProductIDKey) ?? 0
                    let isUSB = (Self.property(input, kIOHIDTransportKey) as String?) == kIOHIDTransportUSBValue
                    let profile =
                        kind == .mouse && isUSB
                        ? VendorBatteryProtocol.profile(vendorID: vendorID, productID: productID) : nil
                    let endpoint = profile.flatMap { profile in
                        interfaces.first {
                            let usages = Self.usagePairs($0)
                            // No raw input callback is ever installed on a keyboard control interface.
                            return profile.acceptsInterface(
                                number: PeripheralBatteryReader.interfaceNumber($0), usages: usages,
                                featureSize: Self.property($0, kIOHIDMaxFeatureReportSizeKey) ?? 0,
                                outputSize: Self.property($0, kIOHIDMaxOutputReportSizeKey) ?? 0)
                        }
                    }
                    batterySessions[location] = BatterySession(
                        reader: PeripheralBatteryReader(
                            inputs: inputs,
                            vendorDevice: endpoint, profile: profile), device: identity, interfaceIDs: interfaceIDs)
                    readPeripheralBattery(at: location)
                }
                // Receiver keyboard interfaces can represent the mouse's macros. A named HID++
                // device replaces that placeholder; only genuine non-mouse inputs need a card.
                if pointer == nil, sessions[location]?.mice.isEmpty != false { accessories.append(identity) }
            }
            guard let pointer else { continue }
            if let known = sessions[location]?.mice, !known.isEmpty, known.allSatisfy(\.isKeyboard) { continue }
            let base = ConnectedMouse(
                id: location, name: Self.property(pointer, kIOHIDProductKey) ?? "",
                manufacturer: Self.property(pointer, kIOHIDManufacturerKey),
                transport: Self.transport(of: pointer), vendorID: vendorID)
            let found = mice.filter { $0.id.hasPrefix(location + "#") }
            list += found.isEmpty ? [base] : found
        }
        if list != mice { mice = list }
        if accessories != otherInputs { otherInputs = accessories }
        publishSmoothScrolling()
    }

    /// Tells the event tap which mouse glides: a wheel event names the HID service that sent it,
    /// which sits below the mouse's device in the I/O Registry. Mice behind one receiver share
    /// its services, so the first of them with smooth scrolling on decides for all.
    func publishSmoothScrolling() {
        let stored = Dictionary(storedSettings().map { ($0.deviceKey, $0) }, uniquingKeysWith: { first, _ in first })
        var bySender: [UInt64: SmoothScrollingSettings] = [:]
        for (location, interfaces) in devices {
            let located = mice.filter { $0.id == location || $0.id.hasPrefix(location + "#") }
            guard let settings = located.lazy.compactMap({ stored[$0.deviceKey]?.smoothScrollingSettings }).first else { continue }
            for sender in interfaces.flatMap(Self.serviceIDs) { bySender[sender] = settings }
        }
        smoothScrollingChanged(bySender)
    }

    /// Finds the HID++ mice at a location: the device itself, or each paired receiver slot.
    /// Each mouse gets its stored settings as soon as it is found, before the next slot is asked,
    /// and `firstSlot` (a mouse that just connected) is asked before the others.
    private func probe(_ location: String, firstSlot: UInt8? = nil, retrySlot: UInt8? = nil) {
        guard let session = sessions[location] else { return }
        session.probeRetryTask?.cancel()
        session.probeRetryTask = nil
        session.writeAccess.update(standard: canWrite(0x046D, false), gaming: canWrite(0x046D, true))
        if let firstSlot { session.firstSlot = firstSlot }
        guard !session.isProbing else {
            session.needsProbe = true
            return
        }
        session.isProbing = true
        for id in reportRates.keys where id.hasPrefix(location + "#") { reportRates[id]?.refreshing = true }
        let announcedSlot = session.firstSlot
        let slots = retrySlot.map { [$0] } ?? Self.probeOrder(first: announcedSlot)
        session.firstSlot = nil
        let io = session.io
        let gestureOwnership = session.gestureOwnership
        let lightingOwnership = session.lightingOwnership
        let lightingSettings = Dictionary(storedLighting().map { ($0.deviceKey, $0) }, uniquingKeysWith: { first, _ in first })
        let stored = Dictionary(storedSettings().map { ($0.deviceKey, $0) }, uniquingKeysWith: { first, _ in first })
        let base = mice.first { $0.id == location || $0.id.hasPrefix(location + "#") }
        let vendorID = base?.vendorID ?? 0x046D
        let access = session.writeAccess
        let revision = access.revision
        let fallbackName = base?.name ?? ""
        session.queue.async { [weak self] in
            var found: [LogitechDevice] = []
            var states: [(UInt8?, LogitechDeviceState)] = []
            var hadIncompleteProbe = false
            func settled(_ mouse: LogitechDevice) -> LogitechDeviceState {
                let key = MouseHardwareSettings.deviceKey(vendorID: vendorID, name: mouse.name ?? fallbackName)
                let gaming = mouse.hasOnboardProfiles
                // Applying reads the state back, so a stored mouse is not read twice.
                var state =
                    stored[key].map { mouse.apply($0, canWrite: { access.allows(gaming: gaming, revision: revision) }) }
                    ?? mouse.read()
                if let settings = lightingSettings[key], let lighting = mouse.lighting {
                    state.lightingWriteFailed = !lighting.apply(
                        settings, percentage: state.batteryPercentage,
                        charging: state.batteryCharging, deferIdleNotifications: true,
                        canWrite: { access.allows(gaming: true, revision: revision) })
                    state.lighting = lighting.read()
                } else {
                    _ = lightingOwnership.release(
                        slot: mouse.slot ?? HIDPPConstants.receiverIndex,
                        canWrite: { access.allows(gaming: true, revision: revision) })
                }
                return state
            }
            if retrySlot == nil,
                let direct = LogitechDevice(io: io, slot: nil, gestureOwnership: gestureOwnership, lightingOwnership: lightingOwnership)
            {
                let state = settled(direct)
                hadIncompleteProbe = direct.hasIncompleteRead(in: state)
                found = [direct]
                states = [(nil, state)]
            } else if retrySlot != nil || ReceiverNotifications.enable(on: io) != .silent {
                // A receiver: it now reports devices that connect again, and its slots are asked.
                for slot in slots {
                    guard
                        let mouse = LogitechDevice(
                            io: io, slot: slot, gestureOwnership: gestureOwnership,
                            lightingOwnership: lightingOwnership)
                    else { continue }
                    let state = settled(mouse)
                    if slot == announcedSlot {
                        hadIncompleteProbe = mouse.hasIncompleteRead(in: state) || state.lightingWriteFailed
                    }
                    found.append(mouse)
                    states.append((slot, state))
                }
            }
            Task { @MainActor in
                self?.probed(
                    location, io: io, found: found, states: states, hadIncompleteProbe: hadIncompleteProbe, announcedSlot: announcedSlot)
            }
        }
    }

    nonisolated static let maxDirectBluetoothProbeRetries = 2

    /// A direct Bluetooth HID++ device can appear in IOKit before its GATT link settles, causing
    /// the first probe to get no answer or miss a feature lookup/read. Retry a bounded number of
    /// times until discovery and reads complete.
    nonisolated static func shouldRetryDirectBluetoothProbe(
        isDirectBluetooth: Bool,
        foundStates: [LogitechDeviceState],
        hadIncompleteProbe: Bool,
        retriesUsed: Int
    ) -> Bool {
        guard isDirectBluetooth, retriesUsed < maxDirectBluetoothProbeRetries else { return false }
        if foundStates.isEmpty { return true }
        return hadIncompleteProbe
    }

    /// Receiver slots 1–6, the one that just connected first.
    nonisolated static func probeOrder(first: UInt8?) -> [UInt8] {
        guard let first, (1...6).contains(first) else { return Array(1...6) }
        return [first] + (1...6).filter { $0 != first }
    }

    /// Only a receiver link-up requests a retry. Sleeping slots and the retry itself never do.
    nonisolated static func receiverRetrySlot(
        announced: UInt8?, answered: Set<UInt8?>, incomplete: Bool
    ) -> UInt8? {
        guard let announced, (1...6).contains(announced), !answered.contains(nil),
            !answered.contains(announced) || incomplete
        else { return nil }
        return announced
    }

    private func probed(
        _ location: String, io: HIDReportDevice, found logitech: [LogitechDevice],
        states: [(UInt8?, LogitechDeviceState)], hadIncompleteProbe: Bool, announcedSlot: UInt8?
    ) {
        guard let session = sessions[location], session.io === io else { return }
        session.isProbing = false
        for id in reportRates.keys where id.hasPrefix(location + "#") { reportRates[id]?.refreshing = false }
        defer {
            if session.needsProbe {
                session.needsProbe = false
                probe(location)
            }
        }
        // A device that went to sleep does not answer; it keeps its place, its last battery reading
        // and its card until the receiver reports it again or the receiver goes away.
        let answered = Set(logitech.map(\.slot))
        session.mice = logitech + session.mice.filter { !answered.contains($0.slot) }
        for (slot, state) in states {
            session.states[slot] = state.merging(previous: session.states[slot])
            let id = "\(location)#\(slot.map(String.init) ?? "direct")"
            reportRates[id] = nil
            if let device = logitech.first(where: { $0.slot == slot }), let rate = device.reportRate,
                RateControl.recognizes(
                    name: device.name, product: Self.property(session.endpoint, kIOHIDProductIDKey) ?? 0,
                    usb: Self.transport(of: session.endpoint) == .usb, slot: slot, keyboard: device.isKeyboard),
                rate.supportedMilliseconds.contains(rate.currentMilliseconds),
                rate.supportedMilliseconds.allSatisfy({ [1, 2, 4, 8].contains($0) })
            {
                reportRates[id] = RateControl(
                    intervals: rate.supportedMilliseconds, current: rate.currentMilliseconds)
            }
            keyboardLighting[id] = state.lighting
            if state.lightingWriteFailed { lightingErrors.insert(id) } else { lightingErrors.remove(id) }
        }
        session.probed = true
        listen(to: session, at: location, arming: logitech)
        let interfaces = devices[location] ?? []
        let descriptors = interfaces.map(Self.interfaceInfo)
        let pointer = Self.pointerInterfaceIndex(
            in: descriptors, hasHIDPP: true,
            knownLogitechKeyboards: session.mice.map(\.isKeyboard)
        ).map { interfaces[$0] }
        let batteryOnly = pointer == nil
        let inputs = states.map { slot, state in
            ConnectedAccessory(
                id: "\(location)#\(slot.map(String.init) ?? "direct")", name: session.states[slot]?.name ?? "",
                kind: state.isKeyboard ? .keyboard : .mouse, vendorID: 0x046D)
        }
        let freshAccessories = inputs.filter { $0.kind == .keyboard || batteryOnly }
        let answeredIDs = Set(inputs.map(\.id))
        logitechAccessories[location] = freshAccessories + (logitechAccessories[location] ?? []).filter { !answeredIDs.contains($0.id) }
        let readings = zip(inputs, states).map { input, result in
            (id: input.id, percentage: result.1.batteryPercentage, charging: result.1.batteryCharging)
        }
        logitechBatteries[location] = Self.refreshedBatteries(logitechBatteries[location] ?? [], inputs: inputs, readings: readings)
        publishBatteries()
        if let pointer {
            let vendorID = Self.property(pointer, kIOHIDVendorIDKey) as Int? ?? 0
            let name = Self.property(pointer, kIOHIDProductKey) ?? ""
            let previousHardware = Dictionary(
                mice.filter { $0.id.hasPrefix(location + "#") }.compactMap { mouse in
                    mouse.hardware.map { (mouse.id, $0) }
                },
                uniquingKeysWith: { first, _ in first }
            )
            let found = states.filter { !$0.1.isKeyboard }.map { slot, state in
                let id = "\(location)#\(slot.map(String.init) ?? "direct")"
                let merged = state.merging(previous: previousHardware[id])
                return ConnectedMouse(
                    id: id, name: merged.name ?? name,
                    manufacturer: Self.property(pointer, kIOHIDManufacturerKey),
                    transport: slot == nil ? Self.transport(of: pointer) : .receiver, vendorID: vendorID,
                    hardware: merged.hasSettings ? merged : nil)
            }
            let asleep = mice.filter { $0.id.hasPrefix(location + "#") && !answeredIDs.contains($0.id) }
            var list = mice.filter { $0.id != location && !$0.id.hasPrefix(location + "#") }
            list +=
                found.isEmpty && asleep.isEmpty && !states.contains(where: { $0.1.isKeyboard })
                ? [
                    ConnectedMouse(
                        id: location, name: name, manufacturer: Self.property(pointer, kIOHIDManufacturerKey),
                        transport: Self.transport(of: pointer), vendorID: vendorID)
                ]
                : found + asleep
            list.sort { $0.id < $1.id }
            if list != mice { mice = list }
        }
        let isDirectBluetooth =
            Self.transport(of: session.endpoint) == .bluetooth
            && !logitech.contains(where: { $0.slot != nil })
        let retrySlot = Self.receiverRetrySlot(announced: announcedSlot, answered: answered, incomplete: hadIncompleteProbe)
        if !session.needsProbe,
            retrySlot != nil
                || Self.shouldRetryDirectBluetoothProbe(
                    isDirectBluetooth: isDirectBluetooth,
                    foundStates: states.map(\.1),
                    hadIncompleteProbe: hadIncompleteProbe,
                    retriesUsed: session.directProbeRetries
                )
        {
            if retrySlot == nil { session.directProbeRetries += 1 }
            let delay = retrySlot == nil ? TimeInterval(session.directProbeRetries) * 1.5 : 1.5
            session.probeRetryTask?.cancel()
            session.probeRetryTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, self.sessions[location]?.io === io else { return }
                self.sessions[location]?.probeRetryTask = nil
                self.probe(location, retrySlot: retrySlot)
            }
        } else if !hadIncompleteProbe && !states.isEmpty {
            session.directProbeRetries = 0
        }
        rebuild()
    }

    /// Reads the charge of every device again: Logitech devices over HID++, others from macOS.
    func refreshBatteries() {
        guard manager != nil else { return }
        bluetoothBattery.startIfAuthorized()
        bluetoothBattery.refresh()
        for location in batterySessions.keys { readPeripheralBattery(at: location) }
        // Discovery already reads batteries. Never queue work against the previous slot occupants.
        for (location, session) in sessions where session.probed && !session.isProbing && !session.isReadingBattery {
            session.isReadingBattery = true
            let devices = session.mice
            let applying = lightingApplying
            let io = session.io
            let settings = Dictionary(storedLighting().map { ($0.deviceKey, $0) }, uniquingKeysWith: { first, _ in first })
            let access = session.writeAccess
            let revision = access.revision
            session.queue.async { [weak self] in
                let charges = devices.map { device in
                    let charge = device.readBattery()
                    let key = MouseHardwareSettings.deviceKey(vendorID: 0x046D, name: device.name ?? "")
                    let id = "\(location)#\(device.slot.map(String.init) ?? "direct")"
                    if !applying.contains(id), let preference = settings[key], let lighting = device.lighting {
                        _ = lighting.apply(
                            preference, percentage: charge.percentage, charging: charge.charging,
                            background: true, canWrite: { access.allows(gaming: true, revision: revision) })
                    }
                    return (slot: device.slot, battery: charge)
                }
                Task { @MainActor in self?.updateBatteries(at: location, io: io, charges: charges) }
            }
        }
        publishBatteries()
    }

    private func readPeripheralBattery(at location: String) {
        guard let session = batterySessions[location], !session.isReading else { return }
        session.isReading = true
        let reader = session.reader
        let device = session.device
        session.queue.async { [weak self, weak session] in
            let reading = reader.read()
            Task { @MainActor in
                guard let self, let session, self.batterySessions[location] === session else { return }
                session.isReading = false
                if let reading {
                    self.peripheralBatteries[location] = DeviceBattery(
                        id: device.id, name: device.name, kind: device.kind,
                        percentage: reading.percentage, isCharging: reading.isCharging, vendorID: device.vendorID)
                    self.publishBatteries()
                }
            }
        }
    }

    private func updateBatteries(
        at location: String, io: HIDReportDevice,
        charges: [(slot: UInt8?, battery: (percentage: Int?, charging: Bool))]
    ) {
        guard sessions[location]?.io === io else { return }
        sessions[location]?.isReadingBattery = false
        let inputs =
            mice.map(\.accessory)
            + (logitechAccessories[location] ?? [])
        let readings = charges.map { charge in
            (
                id: "\(location)#\(charge.slot.map(String.init) ?? "direct")",
                percentage: charge.battery.percentage, charging: charge.battery.charging
            )
        }
        logitechBatteries[location] = Self.refreshedBatteries(logitechBatteries[location] ?? [], inputs: inputs, readings: readings)
        publishBatteries()
    }

    nonisolated static func refreshedBatteries(
        _ previous: [DeviceBattery], inputs: [ConnectedAccessory],
        readings: [(id: String, percentage: Int?, charging: Bool)]
    ) -> [DeviceBattery] {
        // A sleeping device keeps its reading, but a different device can reuse its receiver slot.
        var known = previous.filter { battery in
            guard let input = inputs.first(where: { $0.id == battery.id }) else { return true }
            return input.kind == battery.kind && (input.name.isEmpty || input.name == battery.name)
        }
        for reading in readings {
            guard let percentage = reading.percentage, (0...100).contains(percentage),
                let input = inputs.first(where: { $0.id == reading.id })
            else { continue }
            let battery = DeviceBattery(
                id: input.id, name: input.name, kind: input.kind,
                percentage: percentage, isCharging: reading.charging, vendorID: input.vendorID)
            if let index = known.firstIndex(where: { $0.id == input.id }) { known[index] = battery } else { known.append(battery) }
        }
        return known
    }

    private func publishBatteries() {
        let logitech = logitechBatteries.sorted { $0.key < $1.key }.flatMap(\.value)
        let peripheral = peripheralBatteries.sorted { $0.key < $1.key }.filter { location, _ in
            !(logitechBatteries[location]?.isEmpty == false)
        }.map(\.value)
        let preferred = logitech + peripheral
        let inputs =
            mice.map(\.accessory)
            + logitechAccessories.sorted { $0.key < $1.key }.flatMap(\.value) + otherInputs
        // Direct Bluetooth/USB HID++ devices can report a firmware name (e.g. "Wireless Mouse MX Master 2S")
        // that differs from the OS product name ("MX Master 2S"); do not emit a duplicate BLE/system battery.
        let coveredNames = Set(
            logitechBatteries.filter { !$0.value.isEmpty }.keys.flatMap { location -> [String] in
                guard sessions[location]?.mice.contains(where: { $0.slot == nil }) == true else { return [] }
                return (devices[location] ?? []).compactMap { Self.property($0, kIOHIDProductKey) as String? }
            }
        )
        let bluetooth = Self.bluetoothBatteries(
            bluetoothBattery.batteries, matching: inputs, excludingNames: coveredNames)
        let preferredIDs = Set(preferred.map(\.id))
        let combined = preferred + bluetooth.filter { !preferredIDs.contains($0.id) }
        let names = Set(combined.map(\.name)).union(coveredNames)
        let list = combined + Self.systemBatteries().filter { !names.contains($0.name) }
        if list != batteries { batteries = list }
    }

    /// Match only a unique known input identity. Never attribute one BLE reading to two
    /// identically named devices; the existing alias key and card ID stay unchanged.
    nonisolated static func bluetoothBatteries(
        _ batteries: [DeviceBattery], matching inputs: [ConnectedAccessory],
        excludingNames: Set<String> = []
    ) -> [DeviceBattery] {
        batteries.compactMap { battery in
            guard battery.kind != .other else { return nil }
            let acceptedKinds = battery.reportedKinds ?? [battery.kind]
            let matches = inputs.filter { $0.name == battery.name && acceptedKinds.contains($0.kind) }
            if matches.count > 1 { return nil }
            guard let input = matches.first else {
                return excludingNames.contains(battery.name) ? nil : battery
            }
            let matched = DeviceBattery(
                id: input.id, name: input.name, kind: input.kind, percentage: battery.percentage,
                isCharging: battery.isCharging, vendorID: input.vendorID)
            return matched
        }
    }

    /// The service holding macOS's own reading appears and goes away with the device,
    /// independently of its HID interfaces; republish whenever it does.
    private func observeSystemBatteries() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, .main)
        systemBatteryNotifications = port
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { context, iterator in
            // Draining the iterator re-arms the notification.
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            guard let context else { return }
            MainActor.assumeIsolated {
                let hardware = Unmanaged<MouseHardware>.fromOpaque(context).takeUnretainedValue()
                hardware.bluetoothBattery.refresh()
                hardware.publishBatteries()
            }
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            guard
                IOServiceAddMatchingNotification(
                    port, type, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                    callback, context, &iterator) == KERN_SUCCESS
            else { continue }
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            systemBatteryIterators.append(iterator)
        }
    }

    /// Devices whose charge macOS itself reports (Magic Mouse, Keyboard and Trackpad, and other
    /// Bluetooth devices handled by Apple's device management service).
    private nonisolated static func systemBatteries() -> [DeviceBattery] {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var list: [DeviceBattery] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func value<T>(_ key: String) -> T? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? T
            }
            guard let percentage: Int = value("BatteryPercent"), (0...100).contains(percentage),
                let name: String = value("Product")
            else { continue }
            var entry: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &entry)
            // Classify by HID usages, never by an editable Bluetooth product name. Unknown
            // services (including headsets) do not become mice just because they have a battery.
            let page: Int = value(kIOHIDPrimaryUsagePageKey) ?? 0
            let usage: Int = value(kIOHIDPrimaryUsageKey) ?? 0
            let kind = Self.batteryKind(page: page, usage: usage) ?? .other
            // Whether it charges is not read: the flags are undocumented.
            list.append(
                DeviceBattery(
                    id: "system-\(entry)", name: name, kind: kind, percentage: percentage,
                    isCharging: false, vendorID: value(kIOHIDVendorIDKey) ?? 0))
        }
        return list
    }

    /// Routes the mouse's own reports: gesture button presses of mice that divert it, and a
    /// receiver's notice that a mouse connected again, which needs the settings and the
    /// diversion once more (both reset when a mouse reconnects).
    private func listen(to session: Session, at location: String, arming: [LogitechDevice] = []) {
        let io = session.io
        guard sessions[location]?.io === io else { return }
        let stored = Dictionary(storedSettings().map { ($0.deviceKey, $0) }, uniquingKeysWith: { first, _ in first })
        let vendorID = mice.first { $0.id.hasPrefix(location + "#") }?.vendorID ?? 0x046D
        let diverted: [(slot: UInt8?, index: UInt8, feature: UInt8)] = session.mice.compactMap { mouse in
            guard let state = session.states[mouse.slot] else { return nil }
            let key = MouseHardwareSettings.deviceKey(vendorID: vendorID, name: state.name ?? mouse.name ?? "")
            guard state.hasGestureButton, stored[key]?.usesGestureButton == true,
                canWrite(vendorID, state.hasOnboardProfiles),
                let feature = mouse.controls?.featureIndex
            else { return nil }
            return (mouse.slot, mouse.slot ?? HIDPPConstants.receiverIndex, feature)
        }
        let lightingFeatures = session.mice.compactMap { keyboard -> (slot: UInt8?, feature: UInt8, id: String)? in
            guard let lighting = keyboard.lighting, let feature = lighting.brightnessFeature else { return nil }
            return (
                keyboard.slot, feature,
                "\(location)#\(keyboard.slot.map(String.init) ?? "direct")"
            )
        }
        let rgbFeatures = session.mice.compactMap { keyboard -> (slot: UInt8?, feature: UInt8, id: String)? in
            guard let lighting = keyboard.lighting else { return nil }
            return (
                keyboard.slot, lighting.rgb.featureIndex,
                "\(location)#\(keyboard.slot.map(String.init) ?? "direct")"
            )
        }
        let changed = gestureButtonChanged
        let input = gestureButtonInput
        let connection = session.id
        let generation = input.configure(connection: connection, indices: Set(diverted.map(\.index)), changed: changed)
        io.setNotificationHandler { [weak self, weak io] report in
            if ReceiverNotifications.isConnectionNotification(report) {
                // Bit 6 of the flags is set while the link is down.
                if report[4] & 0x40 == 0 {
                    Task { @MainActor in
                        guard let self, let io, self.sessions[location]?.io === io else { return }
                        self.probe(location, firstSlot: report[1])
                    }
                } else {
                    Task { @MainActor in
                        guard let self, let io, self.sessions[location]?.io === io else { return }
                        self.reportRates["\(location)#\(report[1])"] = nil
                    }
                    input.receive(connection: connection, generation: generation, index: report[1], down: false, changed: changed)
                }
                return
            }
            for entry in rgbFeatures
            where report.count >= HIDPPConstants.shortReportLength && Self.matchesHIDPPDeviceIndex(report[1], slot: entry.slot) {
                guard let activity = RGBEffects.activity(in: report, featureIndex: entry.feature) else { continue }
                Task { @MainActor in
                    guard let self, let io, let session = self.sessions[location], session.io === io,
                        let keyboard = session.mice.first(where: { $0.slot == Self.slot(of: entry.id) })
                    else { return }
                    let access = session.writeAccess
                    let revision = access.revision
                    let key = MouseHardwareSettings.deviceKey(vendorID: vendorID, name: keyboard.name ?? "")
                    let settings = self.storedLighting().first { $0.deviceKey == key }
                    let battery = self.batteries.first { $0.id == entry.id }
                    session.queue.async { [weak self] in
                        guard let lighting = keyboard.lighting, lighting.usesIdleNotifications else { return }
                        let allowed = { access.allows(gaming: true, revision: revision) }
                        var success = lighting.handleActivity(activity, canWrite: allowed)
                        if success, activity == .active, let settings {
                            success =
                                keyboard.lighting?.apply(
                                    settings, percentage: battery?.percentage,
                                    charging: battery?.isCharging ?? false, background: true, canWrite: allowed) == true
                        }
                        if !success {
                            Task { @MainActor in
                                guard let self, self.sessions[location]?.io === io else { return }
                                self.lightingErrors.insert(entry.id)
                            }
                        }
                    }
                }
            }
            for entry in lightingFeatures
            where report.count >= 6 && Self.matchesHIDPPDeviceIndex(report[1], slot: entry.slot)
                && report[2] == entry.feature && report[3] == 0
            {
                Task { @MainActor in
                    guard let self, let io, let session = self.sessions[location], session.io === io,
                        !self.lightingApplying.contains(entry.id),
                        let keyboard = session.mice.first(where: { $0.slot == Self.slot(of: entry.id) })
                    else { return }
                    session.queue.async { [weak self] in
                        let state = keyboard.lighting?.read()
                        Task { @MainActor in
                            guard let self, self.sessions[location]?.io === io, let state else { return }
                            self.keyboardLighting[entry.id] = state
                        }
                    }
                }
            }
            for entry in diverted where Self.matchesHIDPPDeviceIndex(report[1], slot: entry.slot) {
                guard let controls = ReprogControls.pressedControls(in: report, featureIndex: entry.feature) else { continue }
                let down = controls.contains(ReprogControls.gestureButton)
                input.receive(connection: connection, generation: generation, index: entry.index, down: down, changed: changed)
            }
        }
        // Applying preferences during discovery precedes this handler. Re-arm now so an
        // immediate native idle notification cannot disappear during startup/reconnect.
        if !arming.isEmpty {
            let access = session.writeAccess
            let revision = access.revision
            session.queue.async { [weak self] in
                for keyboard in arming {
                    if keyboard.lighting?.armIdleNotifications(canWrite: { access.allows(gaming: true, revision: revision) }) == false {
                        let id = "\(location)#\(keyboard.slot.map(String.init) ?? "direct")"
                        Task { @MainActor in
                            guard let self, self.sessions[location]?.io === io else { return }
                            self.lightingErrors.insert(id)
                        }
                    }
                }
            }
        }
    }

    /// Gives every diverted gesture button back to its mouse, for example when Rebind quits.
    func releaseGestureButtons() {
        let done = DispatchGroup()
        for session in sessions.values {
            let ownership = session.gestureOwnership
            session.queue.async(group: done) {
                ownership.releaseAll()
            }
        }
        // Quitting never waits long for a busy queue or a mouse that does not answer; a button
        // left diverted is restored by the mouse itself when it next reconnects.
        _ = done.wait(timeout: .now() + 1.5)
    }

    /// A read that got no answer (a mouse going to sleep or away) keeps the last known state;
    /// removal of the device clears it.
    private func update(id: String, state: LogitechDeviceState?) {
        guard let state, let index = mice.firstIndex(where: { $0.id == id }) else { return }
        let merged = state.merging(previous: mice[index].hardware)
        if let location = id.split(separator: "#", maxSplits: 1).first.map(String.init),
            let session = sessions[location]
        {
            let slot = Self.slot(of: id)
            session.states[slot] = merged.merging(previous: session.states[slot])
        }
        guard merged.hasSettings, mice[index].hardware != merged else { return }
        mice[index].hardware = merged
    }

    /// What a mouse should report once these settings are written.
    nonisolated static func expected(_ state: LogitechDeviceState?, after settings: MouseHardwareSettings) -> LogitechDeviceState? {
        guard var state else { return nil }
        if state.wheelMode != nil, let mode = LogitechDevice.mode(for: settings) {
            (state.wheelMode, state.smartShiftSensitivity) = LogitechDevice.settings(for: mode, sensitivity: state.smartShiftSensitivity)
        }
        if state.highResolutionWheel != nil, let enabled = settings.highResolutionWheel {
            state.highResolutionWheel = enabled
        }
        if state.dpi != nil, let dpi = settings.dpi {
            state.dpi = state.supportedDPI.min { abs($0 - dpi) < abs($1 - dpi) } ?? dpi
        }
        return state
    }

    // MARK: IOKit properties

    nonisolated static func slot(of id: String) -> UInt8? {
        id.split(separator: "#").last.flatMap { UInt8($0) }
    }

    private nonisolated static func property<T>(_ device: IOHIDDevice, _ key: String) -> T? {
        IOHIDDeviceGetProperty(device, key as CFString) as? T
    }

    private nonisolated static func registryEntryID(of device: IOHIDDevice) -> UInt64 {
        var entry: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &entry)
        return entry
    }

    private nonisolated static func isAlive(_ device: IOHIDDevice) -> Bool {
        let service = IOHIDDeviceGetService(device)
        return service == 0 || IORegistryEntryInPlane(service, kIOServicePlane) != 0
    }

    /// Interfaces of one physical device share a location; a Bluetooth device has one interface.
    private nonisolated static func location(of device: IOHIDDevice) -> String {
        if let location: Int = property(device, kIOHIDLocationIDKey), location != 0 { return String(location, radix: 16) }
        return "service-" + String(registryEntryID(of: device), radix: 16)
    }

    /// The registry IDs of a device and every service below it, such as its HID event service.
    private nonisolated static func serviceIDs(of device: IOHIDDevice) -> [UInt64] {
        let service = IOHIDDeviceGetService(device)
        var ids: [UInt64] = []
        var entry: UInt64 = 0
        if IORegistryEntryGetRegistryEntryID(service, &entry) == KERN_SUCCESS { ids.append(entry) }
        var iterator: io_iterator_t = 0
        guard
            IORegistryEntryCreateIterator(
                service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                &iterator) == KERN_SUCCESS
        else { return ids }
        defer { IOObjectRelease(iterator) }
        while case let child = IOIteratorNext(iterator), child != 0 {
            if IORegistryEntryGetRegistryEntryID(child, &entry) == KERN_SUCCESS { ids.append(entry) }
            IOObjectRelease(child)
        }
        return ids
    }

    nonisolated struct HIDUsagePair: Equatable, Sendable {
        let page: Int
        let usage: Int
    }

    nonisolated struct HIDInterfaceInfo: Equatable, Sendable {
        let primaryUsagePage: Int
        let primaryUsage: Int
        let usages: [HIDUsagePair]
        let builtIn: Bool
        let vendorID: Int
        let interfaceNumber: Int?
        let interfaceProtocol: Int?

        var isDigitizer: Bool { usages.contains { $0.page == kHIDPage_Digitizer } }

        var isExternalTrackpad: Bool {
            !builtIn && usages.contains { $0.page == kHIDPage_Digitizer && $0.usage == kHIDUsage_Dig_TouchPad }
        }

        var isPrimaryMouse: Bool {
            !builtIn && !isDigitizer
                && primaryUsagePage == kHIDPage_GenericDesktop && primaryUsage == kHIDUsage_GD_Mouse
        }

        var declaresMouse: Bool {
            !builtIn && !isDigitizer
                && (isPrimaryMouse
                    || usages.contains { $0.page == kHIDPage_GenericDesktop && $0.usage == kHIDUsage_GD_Mouse })
        }

        var isPrimaryKeyboard: Bool {
            !builtIn && primaryUsagePage == kHIDPage_GenericDesktop && primaryUsage == kHIDUsage_GD_Keyboard
        }

        var inputKind: DeviceBattery.Kind? {
            guard !builtIn else { return nil }
            if isExternalTrackpad { return .trackpad }
            return MouseHardware.batteryKind(page: primaryUsagePage, usage: primaryUsage)
        }
    }

    private nonisolated static func usagePairs(_ device: IOHIDDevice) -> [(page: Int, usage: Int)] {
        (property(device, kIOHIDDeviceUsagePairsKey) as [[String: Int]]? ?? []).map {
            ($0[kIOHIDDeviceUsagePageKey] ?? 0, $0[kIOHIDDeviceUsageKey] ?? 0)
        }
    }

    private nonisolated static func interfaceProtocol(_ device: IOHIDDevice) -> Int? {
        IORegistryEntrySearchCFProperty(
            IOHIDDeviceGetService(device), kIOServicePlane, "bInterfaceProtocol" as CFString,
            kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
            as? Int
    }

    private nonisolated static func interfaceInfo(of device: IOHIDDevice) -> HIDInterfaceInfo {
        HIDInterfaceInfo(
            primaryUsagePage: property(device, kIOHIDPrimaryUsagePageKey) ?? 0,
            primaryUsage: property(device, kIOHIDPrimaryUsageKey) ?? 0,
            usages: usagePairs(device).map { HIDUsagePair(page: $0.page, usage: $0.usage) },
            builtIn: property(device, kIOHIDBuiltInKey) == true,
            vendorID: property(device, kIOHIDVendorIDKey) ?? 0,
            interfaceNumber: PeripheralBatteryReader.interfaceNumber(device),
            interfaceProtocol: interfaceProtocol(device))
    }

    /// Picks the interface representing a physical mouse at a location, or nil when the location
    /// is a keyboard (including QMK/2.4G keyboards with a secondary mouse-keys interface) or a
    /// Logitech HID++ location whose devices are all keyboards.
    nonisolated static func pointerInterfaceIndex(
        in interfaces: [HIDInterfaceInfo], hasHIDPP: Bool, knownLogitechKeyboards: [Bool]? = nil
    ) -> Int? {
        if let knownLogitechKeyboards, !knownLogitechKeyboards.isEmpty {
            if knownLogitechKeyboards.allSatisfy({ $0 }) { return nil }
            return interfaces.firstIndex(where: \.isPrimaryMouse)
                ?? interfaces.firstIndex(where: \.declaresMouse)
                ?? interfaces.indices.first
        }
        if interfaces.contains(where: \.isExternalTrackpad) { return nil }
        let primaryMouseIndices = interfaces.indices.filter { interfaces[$0].isPrimaryMouse }
        if !primaryMouseIndices.isEmpty {
            if !hasHIDPP {
                let keyboardIndices = interfaces.indices.filter { interfaces[$0].isPrimaryKeyboard }
                if !keyboardIndices.isEmpty {
                    let firstKeyboard = keyboardIndices.compactMap { interfaces[$0].interfaceNumber }.min()
                    let firstMouse = primaryMouseIndices.compactMap { interfaces[$0].interfaceNumber }.min()
                    if let firstKeyboard, let firstMouse, firstKeyboard != firstMouse {
                        if firstKeyboard < firstMouse { return nil }
                    } else {
                        let hasBootKeyboard = keyboardIndices.contains { interfaces[$0].interfaceProtocol == 1 }
                        let hasBootMouse = primaryMouseIndices.contains { interfaces[$0].interfaceProtocol == 2 }
                        if hasBootKeyboard && !hasBootMouse { return nil }
                    }
                }
            }
            return primaryMouseIndices.min {
                (interfaces[$0].interfaceNumber ?? Int.max) < (interfaces[$1].interfaceNumber ?? Int.max)
            }
        }
        // Logitech Bluetooth LE mice (such as MX Master 2S) expose one composite HID device whose
        // first collection is Keyboard (for default gesture shortcuts) alongside Mouse and HID++.
        if let index = interfaces.firstIndex(where: {
            $0.vendorID == HIDPPConstants.vendorID && $0.interfaceNumber == nil && $0.declaresMouse
        }) {
            return index
        }
        return nil
    }

    /// Picks the primary non-mouse input interface for a location that was not classified as a mouse,
    /// avoiding nondeterministic callback order when a keyboard also exposes a mouse-keys interface.
    nonisolated static func accessoryInputIndex(in interfaces: [HIDInterfaceInfo]) -> Int? {
        if let trackpad = interfaces.firstIndex(where: \.isExternalTrackpad) { return trackpad }
        let keyboards = interfaces.indices.filter { interfaces[$0].isPrimaryKeyboard }
        if let keyboard = keyboards.min(by: {
            (interfaces[$0].interfaceNumber ?? Int.max) < (interfaces[$1].interfaceNumber ?? Int.max)
        }) {
            return keyboard
        }
        return interfaces.indices.filter { interfaces[$0].inputKind != nil }.min {
            (interfaces[$0].interfaceNumber ?? Int.max) < (interfaces[$1].interfaceNumber ?? Int.max)
        }
    }

    /// Direct Bluetooth/USB HID++ devices may report notifications with device index 0x00 or 0xFF,
    /// while receiver-routed devices always report their paired slot index.
    nonisolated static func matchesHIDPPDeviceIndex(_ reported: UInt8, slot: UInt8?) -> Bool {
        if let slot { return reported == slot }
        return HIDPPConstants.directReplyIndices.contains(reported)
    }

    private nonisolated static func inputKind(of device: IOHIDDevice) -> DeviceBattery.Kind? {
        let page: Int = property(device, kIOHIDPrimaryUsagePageKey) ?? 0
        let usage: Int = property(device, kIOHIDPrimaryUsageKey) ?? 0
        return inputKind(
            page: page, usage: usage, usages: usagePairs(device),
            builtIn: property(device, kIOHIDBuiltInKey) == true)
    }

    nonisolated static func inputKind(
        page: Int, usage: Int, usages: [(page: Int, usage: Int)],
        builtIn: Bool
    ) -> DeviceBattery.Kind? {
        guard !builtIn else { return nil }
        if usages.contains(where: { $0.page == kHIDPage_Digitizer && $0.usage == kHIDUsage_Dig_TouchPad }) { return .trackpad }
        return batteryKind(page: page, usage: usage)
    }

    nonisolated static func allowsHIDPP(vendorID: Int, usages: [(page: Int, usage: Int)]) -> Bool {
        vendorID == 0x046D
            && usages.contains {
                $0.page == kHIDPage_GenericDesktop && ($0.usage == kHIDUsage_GD_Mouse || $0.usage == kHIDUsage_GD_Keyboard)
            }
    }

    nonisolated static func batteryKind(page: Int, usage: Int) -> DeviceBattery.Kind? {
        if page == kHIDPage_GenericDesktop {
            if usage == kHIDUsage_GD_Keyboard { return .keyboard }
            if usage == kHIDUsage_GD_Mouse { return .mouse }
        }
        if page == kHIDPage_Digitizer && usage == kHIDUsage_Dig_TouchPad { return .trackpad }
        return nil
    }

    /// The interface that can take HID++ output reports: a vendor-defined usage and room for one.
    private nonisolated static func carriesHIDPP(_ device: IOHIDDevice) -> Bool {
        (property(device, kIOHIDMaxOutputReportSizeKey) as Int? ?? 0) >= 7
            && usagePairs(device).contains { $0.page >= 0xFF00 }
    }

    private nonisolated static func transport(of device: IOHIDDevice) -> ConnectedMouse.Transport {
        let value: String = property(device, kIOHIDTransportKey) ?? ""
        if value.localizedStandardContains("Bluetooth") { return .bluetooth }
        if value == kIOHIDTransportUSBValue { return .usb }
        return .other
    }
}
