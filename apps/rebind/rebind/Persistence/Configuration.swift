import Foundation

nonisolated struct Configuration: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 55
    static let maximumProfiles = 20
    static let maximumExcludedApplications = 50
    var schemaVersion: Int
    var isEnabled: Bool
    /// Records an explicit setup dismissal without changing remapping intent.
    var hasCompletedSetup = false
    var languagePreference: AppLanguagePreference = .system
    /// Where Rebind is visible. With both off, opening the app again shows its window.
    var showsDockIcon = true
    var showsMenuBarIcon = true
    /// Whether launching Rebind (including at login) opens its main window.
    var opensWindowAtLaunch = true
    /// Apps in which Rebind skips bindings and/or smooth scrolling while they are in front.
    var excludedApplications: [ExcludedApplication] = []
    var pointerGestureDistance = PointerGestureDistance.standard
    /// Mouse wheels only; trackpad and Magic Mouse scrolling is never changed.
    var reversesMouseWheel = false
    /// Horizontal wheel scrolling (tilt, thumb wheel), reversed on its own since schema 39.
    var reversesHorizontalScrolling = false
    var mouseWheelSpeed = MouseWheelSpeed.standard
    /// The user hid the "macOS may respond too" warning on the trackpad pages.
    var hidesTrackpadGestureWarning = false
    /// Charges of connected mice and keyboards in the Menu Bar item's menu.
    var showsBatteryInMenu = true
    /// Companion apps whose warning on the Mouse page the user hid.
    var dismissedCompanionApps: [String] = []
    /// Wheel and pointer settings Rebind writes to supported mice, one entry per model.
    var mouseHardware: [MouseHardwareSettings] = []
    var keyboardLighting: [KeyboardLightingSettings] = []
    /// Local display names by vendor/model; never sent to the device or used for hardware settings.
    var deviceNames: [String: String] = [:]
    var profiles: [RuleProfile]
    var selectedProfileID: UUID

    init(schemaVersion: Int = Self.currentSchemaVersion, isEnabled: Bool = false, bindings: [Binding] = []) {
        self.schemaVersion = schemaVersion
        self.isEnabled = isEnabled
        profiles = [RuleProfile(id: RuleProfile.defaultID, name: nil, bindings: bindings)]
        selectedProfileID = RuleProfile.defaultID
    }

    var selectedProfile: RuleProfile? { profiles.first { $0.id == selectedProfileID } }

    // Existing rule editing and the engine operate only on the selected profile.
    var bindings: [Binding] {
        get { selectedProfile?.bindings ?? [] }
        set {
            guard let index = profiles.firstIndex(where: { $0.id == selectedProfileID }) else { return }
            profiles[index].bindings = newValue
        }
    }

    func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else { throw ConfigurationError.incompatible }
        guard !profiles.isEmpty, profiles.count <= Self.maximumProfiles,
            Set(profiles.map(\.id)).count == profiles.count, selectedProfile != nil,
            profiles.allSatisfy(\.hasValidName)
        else { throw ConfigurationError.profileInvalid }
        let names = profiles.compactMap(\.nameKey)
        guard Set(names).count == names.count else { throw ConfigurationError.profileInvalid }
        guard excludedApplications.count <= Self.maximumExcludedApplications,
            excludedApplications.allSatisfy(\.target.isSupported), dismissedCompanionApps.count <= 20,
            Set(excludedApplications.map(\.bundleIdentifier)).count == excludedApplications.count
        else {
            throw ConfigurationError.invalid
        }
        guard mouseHardware.count <= MouseHardwareSettings.maximumDevices, mouseHardware.allSatisfy(\.isValid),
            Set(mouseHardware.map(\.deviceKey)).count == mouseHardware.count
        else { throw ConfigurationError.invalid }
        guard keyboardLighting.count <= 50, keyboardLighting.allSatisfy(\.isValid),
            Set(keyboardLighting.map(\.deviceKey)).count == keyboardLighting.count
        else { throw ConfigurationError.invalid }
        guard deviceNames.count <= 100,
            deviceNames.allSatisfy({ key, name in
                !key.isEmpty && key.count <= 200 && Self.isValidDeviceName(name) && !name.isEmpty
            })
        else { throw ConfigurationError.invalid }
        let allBindings = profiles.flatMap(\.bindings)
        guard allBindings.count <= 1000, Set(allBindings.map(\.id)).count == allBindings.count,
            allBindings.allSatisfy(\.isValid)
        else { throw ConfigurationError.invalid }
        for profile in profiles {
            let enabled = profile.bindings.filter(\.isEnabled)
            // A rule for one app overrides a rule for all apps with the same trigger, so each
            // app's effective set is checked, besides the set that applies everywhere else.
            for bundle in [nil] + Set(enabled.compactMap(\.application?.bundleIdentifier)).sorted() {
                let own = enabled.filter { $0.application?.bundleIdentifier == bundle }
                let keys = own.map(\.matchKey)
                guard Set(keys).count == keys.count else { throw ConfigurationError.conflict }
                let general = bundle == nil ? [] : enabled.filter { $0.application == nil && !keys.contains($0.matchKey) }
                let effective = own + general
                let gestures = Set(effective.filter { $0.trigger.holdsButton }.map(\.matchKey.pressSource))
                // A plain press rule may share a button with its gestures (it runs on a click
                // without movement); hold and double press on that button stay ambiguous.
                guard
                    !effective.contains(where: {
                        !$0.trigger.holdsButton && ($0.activation != .press || $0.holdsOutput || $0.action.isRadial)
                            && gestures.contains($0.matchKey.pressSource)
                    })
                else {
                    throw ConfigurationError.conflict
                }
            }
        }
    }

    /// Brings an older file to the current schema in memory. A file that claims an old schema
    /// but carries a newer feature is rejected instead of being silently upgraded.
    func migrated() throws -> Configuration {
        guard (1..<Self.currentSchemaVersion).contains(schemaVersion) else {
            try validate()
            return self
        }
        guard schemaVersion >= 54 || keyboardLighting.allSatisfy({ $0.logoColor == nil && $0.presets == nil && $0.dimsOnBattery == nil }),
            schemaVersion >= 48 || keyboardLighting.allSatisfy({ $0.idleTimeout == nil && $0.devicePowerPolicy == nil }),
            schemaVersion >= 47 || keyboardLighting.allSatisfy({ KeyboardLightingSettings.brightnessValues.contains($0.brightness) }),
            schemaVersion >= 46 || keyboardLighting.isEmpty,
            schemaVersion >= 41 || deviceNames.isEmpty,
            schemaVersion >= 40 || showsBatteryInMenu,
            schemaVersion >= 39
                || (!hidesTrackpadGestureWarning && reversesHorizontalScrolling == reversesMouseWheel
                    && mouseHardware.allSatisfy(\.isSchema38)),
            schemaVersion >= 36
                || (dismissedCompanionApps.isEmpty
                    && excludedApplications.allSatisfy { !$0.allowsBindings && $0.allowsSmoothScrolling }),
            schemaVersion >= 35 || mouseHardware.isEmpty,
            schemaVersion >= 34
                || (excludedApplications.isEmpty && pointerGestureDistance == .standard
                    && !reversesMouseWheel && mouseWheelSpeed == .standard),
            schemaVersion >= 33 || (languagePreference != .es && languagePreference != .zhHans),
            schemaVersion >= 6 || profiles.count == 1,
            profiles.flatMap(\.bindings).allSatisfy({ $0.minimumSchemaVersion <= schemaVersion })
        else {
            throw ConfigurationError.invalid
        }
        var result = self
        if schemaVersion <= 12 {
            // Schemas 11 and 12 stored desktop actions with a shortcut; they are Dock requests now.
            for profile in result.profiles.indices {
                for index in result.profiles[profile].bindings.indices {
                    if case .desktop(let action, let shortcut) = result.profiles[profile].bindings[index].action {
                        guard shortcut.isSupported, schemaVersion == 11 || action.isSpaceNavigation else {
                            throw ConfigurationError.invalid
                        }
                        result.profiles[profile].bindings[index].action = .dock(action)
                    }
                }
            }
        }
        // Existing installations recover through the permission notice, not first-run setup.
        if schemaVersion <= 22 { result.hasCompletedSetup = true }
        result.schemaVersion = Self.currentSchemaVersion
        try result.validate()
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, isEnabled, hasCompletedSetup, languagePreference, bindings, profiles, selectedProfileID
        case showsDockIcon, showsMenuBarIcon, opensWindowAtLaunch, excludedApplications, pointerGestureDistance
        case reversesMouseWheel, mouseWheelSpeed, mouseHardware, dismissedCompanionApps
        case reversesHorizontalScrolling, hidesTrackpadGestureWarning
        case showsBatteryInMenu = "showsBatteryInMenuBar"
        case deviceNames, keyboardLighting
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(Int.self, forKey: .schemaVersion)
        guard (1...Self.currentSchemaVersion).contains(version) else { throw ConfigurationError.incompatible }
        guard version >= 41 || !values.contains(.deviceNames),
            version >= 46 || !values.contains(.keyboardLighting)
        else { throw ConfigurationError.invalid }
        let enabled = try values.decode(Bool.self, forKey: .isEnabled)
        if version < 6 {
            guard !values.contains(.profiles), !values.contains(.selectedProfileID) else { throw ConfigurationError.invalid }
            self.init(
                schemaVersion: version, isEnabled: enabled,
                bindings: try values.decode([Binding].self, forKey: .bindings))
        } else {
            guard !values.contains(.bindings) else { throw ConfigurationError.invalid }
            self.init(schemaVersion: version, isEnabled: enabled)
            profiles = try values.decode([RuleProfile].self, forKey: .profiles)
            selectedProfileID = try values.decode(UUID.self, forKey: .selectedProfileID)
        }
        hasCompletedSetup = version >= 23 ? try values.decode(Bool.self, forKey: .hasCompletedSetup) : true
        languagePreference =
            version >= 24
            ? try values.decode(AppLanguagePreference.self, forKey: .languagePreference) : .system
        if version >= 33 {
            showsDockIcon = try values.decode(Bool.self, forKey: .showsDockIcon)
            showsMenuBarIcon = try values.decode(Bool.self, forKey: .showsMenuBarIcon)
            opensWindowAtLaunch = try values.decode(Bool.self, forKey: .opensWindowAtLaunch)
        }
        if version >= 34 {
            // Before schema 36 an excluded app skipped bindings only; smooth scrolling did not exist.
            excludedApplications =
                version >= 36
                ? try values.decode([ExcludedApplication].self, forKey: .excludedApplications)
                : try values.decode([ApplicationTarget].self, forKey: .excludedApplications)
                    .map { ExcludedApplication(target: $0, allowsBindings: false, allowsSmoothScrolling: true) }
            pointerGestureDistance = try values.decode(PointerGestureDistance.self, forKey: .pointerGestureDistance)
            reversesMouseWheel = try values.decode(Bool.self, forKey: .reversesMouseWheel)
            // Before schema 39 one switch reversed both directions.
            reversesHorizontalScrolling = reversesMouseWheel
            mouseWheelSpeed = try values.decode(MouseWheelSpeed.self, forKey: .mouseWheelSpeed)
        }
        if version >= 35 { mouseHardware = try values.decode([MouseHardwareSettings].self, forKey: .mouseHardware) }
        // Schemas 36–38 also held one smooth scrolling setting for all mice; it moved to each
        // mouse in schema 39 and is not carried over, because it cannot say which mouse it meant.
        if version >= 36 { dismissedCompanionApps = try values.decode([String].self, forKey: .dismissedCompanionApps) }
        if version >= 39 {
            reversesHorizontalScrolling = try values.decode(Bool.self, forKey: .reversesHorizontalScrolling)
            hidesTrackpadGestureWarning = try values.decode(Bool.self, forKey: .hidesTrackpadGestureWarning)
        }
        if version >= 40 { showsBatteryInMenu = try values.decode(Bool.self, forKey: .showsBatteryInMenu) }
        if version >= 41 { deviceNames = try values.decode([String: String].self, forKey: .deviceNames) }
        if version >= 46 { keyboardLighting = try values.decode([KeyboardLightingSettings].self, forKey: .keyboardLighting) }
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(schemaVersion, forKey: .schemaVersion)
        try values.encode(isEnabled, forKey: .isEnabled)
        if schemaVersion >= 23 { try values.encode(hasCompletedSetup, forKey: .hasCompletedSetup) }
        if schemaVersion >= 24 { try values.encode(languagePreference, forKey: .languagePreference) }
        if schemaVersion >= 33 {
            try values.encode(showsDockIcon, forKey: .showsDockIcon)
            try values.encode(showsMenuBarIcon, forKey: .showsMenuBarIcon)
            try values.encode(opensWindowAtLaunch, forKey: .opensWindowAtLaunch)
        }
        if schemaVersion >= 34 {
            if schemaVersion >= 36 {
                try values.encode(excludedApplications, forKey: .excludedApplications)
            } else {
                try values.encode(excludedApplications.map(\.target), forKey: .excludedApplications)
            }
            try values.encode(pointerGestureDistance, forKey: .pointerGestureDistance)
            try values.encode(reversesMouseWheel, forKey: .reversesMouseWheel)
            try values.encode(mouseWheelSpeed, forKey: .mouseWheelSpeed)
        }
        if schemaVersion >= 35 { try values.encode(mouseHardware, forKey: .mouseHardware) }
        if schemaVersion >= 36 { try values.encode(dismissedCompanionApps, forKey: .dismissedCompanionApps) }
        if schemaVersion >= 39 {
            try values.encode(reversesHorizontalScrolling, forKey: .reversesHorizontalScrolling)
            try values.encode(hidesTrackpadGestureWarning, forKey: .hidesTrackpadGestureWarning)
        }
        if schemaVersion >= 40 { try values.encode(showsBatteryInMenu, forKey: .showsBatteryInMenu) }
        if schemaVersion >= 41 { try values.encode(deviceNames, forKey: .deviceNames) }
        if schemaVersion >= 46 { try values.encode(keyboardLighting, forKey: .keyboardLighting) }
        if schemaVersion < 6 {
            guard profiles.count == 1, selectedProfile != nil else { throw ConfigurationError.invalid }
            try values.encode(bindings, forKey: .bindings)
        } else {
            try values.encode(profiles, forKey: .profiles)
            try values.encode(selectedProfileID, forKey: .selectedProfileID)
        }
    }

    static func isValidDeviceName(_ name: String) -> Bool {
        name.count <= 60 && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }

    func deviceName(for key: String, original: String) -> String { deviceNames[key] ?? original }

    mutating func renameDevice(key: String, original: String, name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidDeviceName(trimmed) else { throw ConfigurationError.invalid }
        var updated = self
        updated.deviceNames[key] = trimmed.isEmpty || trimmed == original ? nil : trimmed
        try updated.validate()
        self = updated
    }

    /// One profile as a shareable file: no other profiles, no app preferences, no excluded apps.
    func exportingProfile(_ id: UUID) throws -> Configuration {
        guard let profile = profiles.first(where: { $0.id == id }) else { throw ConfigurationError.profileInvalid }
        var result = Configuration()
        result.profiles = [profile]
        result.selectedProfileID = profile.id
        try result.validate()
        return result
    }

    mutating func selectProfile(_ id: UUID) throws {
        var updated = self
        updated.selectedProfileID = id
        try updated.validate()
        self = updated
    }

    mutating func createProfile(name: String, copying sourceID: UUID? = nil) throws {
        guard profiles.count < Self.maximumProfiles else { throw ConfigurationError.profileLimit }
        var copied: [Binding] = []
        if let sourceID {
            guard let source = profiles.first(where: { $0.id == sourceID }) else { throw ConfigurationError.profileInvalid }
            copied = source.bindings.map { $0.duplicated() }
        }
        let profile = RuleProfile(name: name.trimmingCharacters(in: .whitespacesAndNewlines), bindings: copied)
        var updated = self
        updated.profiles.append(profile)
        updated.selectedProfileID = profile.id
        try updated.validate()
        self = updated
    }

    mutating func renameProfile(_ id: UUID, name: String) throws {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { throw ConfigurationError.profileInvalid }
        var updated = self
        updated.profiles[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try updated.validate()
        self = updated
    }

    mutating func deleteProfile(_ id: UUID) throws {
        guard profiles.count > 1 else { throw ConfigurationError.lastProfile }
        guard profiles.contains(where: { $0.id == id }) else { throw ConfigurationError.profileInvalid }
        var updated = self
        updated.profiles.removeAll { $0.id == id }
        if selectedProfileID == id, let first = updated.profiles.first { updated.selectedProfileID = first.id }
        try updated.validate()
        self = updated
    }
}

nonisolated extension Binding {
    /// The first schema whose files may contain this rule.
    fileprivate var minimumSchemaVersion: Int {
        var version = 1
        func introduced(in schema: Int, _ applies: Bool) { if applies { version = max(version, schema) } }

        introduced(in: 55, name != nil || group != nil)
        introduced(in: 2, trigger.isScroll)
        introduced(in: 3, activation != .press)
        introduced(in: 4, activation == .hold)
        introduced(in: 5, trigger.isPointerGesture)
        introduced(in: 22, trigger.isTrackpad)
        introduced(in: 25, trigger == .threeFingerTap)
        introduced(in: 26, trigger.isTrackpadDoubleTap)
        introduced(in: 27, trigger == .twoFingerDoubleTap)
        introduced(in: 30, trigger.isTrackpad && action.shortcut == nil)
        introduced(in: 32, scope == .magicTrackpad)
        introduced(in: 34, holdsOutput || note != nil || tapShortcut != nil || (trigger.isTrackpad && !modifiers.isEmpty))
        introduced(in: 39, application != nil)
        introduced(in: 42, scope == .magicMouse || trigger.isMagicMouse)
        introduced(in: 43, trigger == .magicMouseTap(fingers: 3))
        introduced(in: 51, trigger == .magicMouseClick(fingers: 2))
        switch trigger {
        case .magicMouseClick, .magicMouseScroll: introduced(in: 44, true)
        case .magicMouseSideTap: introduced(in: 49, true)
        case .magicMouseThreeFingerScroll: introduced(in: 52, true)
        case .cornerTap: introduced(in: 28, true)
        case .trackpadClick: introduced(in: 29, true)
        case .buttonScroll: introduced(in: 34, true)
        default: break
        }
        switch action {
        case .shortcut: break
        case .system(let system): introduced(in: system == .toggleMicrophoneMute ? 45 : 7, true)
        case .window: introduced(in: 8, true)
        case .workspace(let workspace):
            switch workspace {
            case .openApps: introduced(in: 45, true)
            case .quitApplication, .openSystemSettings: introduced(in: 17, true)
            case .previousApplication: introduced(in: 21, true)
            default: introduced(in: 9, true)
            }
        case .appleShortcut: introduced(in: 10, true)
        case .desktop: introduced(in: 11, true)
        case .dock(let desktop): introduced(in: desktop.isSpaceNavigation ? 13 : 12, true)
        case .mouse(let mouse): introduced(in: mouse.isNewInSchema31 ? 31 : 14, true)
        case .media(let media): introduced(in: [.fastForward, .rewind].contains(media) ? 45 : (media.isBrightness ? 30 : 15), true)
        case .windowLayout(let layout):
            let schema =
                switch layout {
                case .undoLayout: 53
                case .fillCentered: 50
                case .fillWithStageManager: 45
                default: layout.isNewInSchema34 ? 34 : 16
                }
            introduced(in: schema, true)
        case .sleepSystem: introduced(in: 18, true)
        case .lockScreen: introduced(in: 19, true)
        case .windowCycle: introduced(in: 20, true)
        case .control(let action): introduced(in: action.lightingSlot == nil ? 34 : 54, true)
        case .radial, .sequence: introduced(in: 55, true)
        case .doNothing, .text, .modifier: introduced(in: 34, true)
        }
        return version
    }
}
