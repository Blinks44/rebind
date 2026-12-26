/// Actions that change Rebind itself rather than send input.
nonisolated enum ControlAction: String, Codable, CaseIterable, Hashable, Sendable {
    case pause, nextProfile, previousProfile
    case lightingPreset1, lightingPreset2, lightingPreset3, restoreLighting

    var lightingSlot: Int? {
        switch self {
        case .lightingPreset1: 1
        case .lightingPreset2: 2
        case .lightingPreset3: 3
        case .restoreLighting: 0
        default: nil
        }
    }
}
