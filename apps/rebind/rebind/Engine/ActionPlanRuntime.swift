import Foundation

nonisolated struct SequenceRun: Sendable {
    let steps: [ActionStep]
    var index = 0
    var deadline: UInt64
    var inFlight: UUID?
    var expectedApp: String?

    init(_ steps: [ActionStep], at now: UInt64, app: String?) {
        self.steps = steps
        deadline = now &+ UInt64(steps[0].delayMilliseconds) * 1_000_000
        expectedApp = app
    }
}

nonisolated struct RadialSession: Sendable {
    let id: UInt64
    let menu: RadialMenu
    var button: InputTrigger?
    var origin: CGPoint?
    var drag: CGPoint?
    var release: CGPoint?
    var displayCenter: CGPoint?
    var selection: Int?
    var keyboard = false
    var confirm = false
}

nonisolated extension EngineMailbox.State {
    func isLaunchingSequenceTarget(_ bundleID: String?) -> Bool {
        guard workspaceClaimed, let request = workspaceRequest,
            sequence?.inFlight == request.dispatch.id,
            case .application(let target, _) = request.target
        else { return false }
        return target.bundleIdentifier == bundleID
    }

    mutating func openMenu(_ menu: RadialMenu, button: InputTrigger? = nil, origin: CGPoint? = nil) {
        planID &+= 1
        sequence = nil
        radial = RadialSession(id: planID, menu: menu, button: button, origin: origin)
    }

    mutating func chooseDirection(_ index: Int?, id: UInt64) {
        guard let session = radial, session.id == id else { return }
        radial = nil
        guard canDispatch, let index, session.menu.directions.contains(index), let action = session.menu.slots[index] else { return }
        guard audioCapabilities.supports(action) else {
            actionFailed = action
            return
        }
        menuChoice = ActionDispatch(action: action, revision: actionRevision, deviceID: audioCapabilities.deviceID(for: action), planID: id)
    }

    mutating func handleMenuInput(_ event: InputEvent) -> Bool {
        if event.trigger == .key(53), event.modifiers.isEmpty {
            sequence = nil
            radial = nil
            matcher.consume(event)
            return true
        }
        guard var session = radial, !session.confirm else { return false }
        // Leave system shortcuts such as Command-Tab and Control-Arrow alone.
        guard event.modifiers.intersection([.command, .control, .option]).isEmpty else {
            radial = nil
            return false
        }
        switch event.trigger {
        case .key(123): session.selection = 6
        case .key(124): session.selection = 2
        case .key(125): session.selection = 4
        case .key(126): session.selection = 0
        case .key(48):
            let options = session.menu.directions.filter { session.menu.slots[$0] != nil }
            guard !options.isEmpty else { return false }
            let backwards = event.modifiers.contains(.shift)
            let current = session.selection.flatMap { options.firstIndex(of: $0) } ?? (backwards ? 0 : -1)
            session.selection = options[(current + (backwards ? -1 : 1) + options.count) % options.count]
        case .key(36), .key(76): session.confirm = true
        case .mouseButton(0):
            if let center = session.displayCenter, let point = event.location,
                hypot(center.x - point.x, center.y - point.y) > session.menu.radius
            {
                radial = nil
            }
            return false
        default:
            radial = nil
            return false
        }
        session.keyboard = true
        radial = session
        matcher.consume(event)
        return true
    }

    mutating func nextStep(at now: UInt64) -> ActionDispatch? {
        guard let run = sequence, run.inFlight == nil, now >= run.deadline else { return nil }
        let action = run.steps[run.index].action
        guard foregroundBundleID == run.expectedApp, audioCapabilities.supports(action) else {
            sequence = nil
            actionFailed = action
            return nil
        }
        let dispatch = ActionDispatch(
            action: action, revision: actionRevision, deviceID: audioCapabilities.deviceID(for: action), isStep: true)
        sequence?.inFlight = dispatch.id
        return dispatch
    }

    mutating func finishStep(_ dispatch: ActionDispatch, success: Bool, now: UInt64) {
        guard var run = sequence, run.inFlight == dispatch.id else { return }
        run.index += 1
        guard success, run.index < run.steps.count else {
            sequence = nil
            return
        }
        if case .workspace(let action) = dispatch.action {
            switch action {
            case .openApplication(let app), .activateApplication(let app): run.expectedApp = app.bundleIdentifier
            default: break
            }
        }
        run.inFlight = nil
        run.deadline = now &+ UInt64(run.steps[run.index].delayMilliseconds) * 1_000_000
        sequence = run
    }
}
