import CoreGraphics
import Foundation
import Synchronization
import Testing

@testable import rebind

struct ActionPlanTests {
    private var menu: RadialMenu {
        var menu = RadialMenu()
        menu.slots[2] = .windowLayout(.rightHalf)
        menu.slots[7] = .doNothing
        return menu
    }

    private var binding: rebind.Binding {
        rebind.Binding(scope: .allMice, trigger: .mouseButton(4), modifiers: [], action: .radial(menu))
    }

    @Test func cornerAndSecondaryDisplayStayInsideVisibleBounds() {
        let frame = CGRect(x: -1600, y: 300, width: 1600, height: 900)
        let origin = CGPoint(x: -1599, y: 1199)
        let center = menu.center(at: origin, in: frame)
        #expect(center != origin)
        #expect(
            frame.contains(CGRect(x: center.x - menu.radius, y: center.y - menu.radius, width: menu.radius * 2, height: menu.radius * 2)))
        #expect(menu.center(at: center, in: frame) == center)
    }

    @Test func radialGeometry() {
        var ring = menu
        #expect(ring.direction(dx: 0, dy: 0) == nil)
        #expect(ring.direction(dx: 51, dy: 0) == nil)
        #expect(ring.direction(dx: 900, dy: 200) == 2)
        #expect(ring.direction(dx: 0, dy: 99) == 4)
        #expect(ring.direction(dx: -200, dy: 0) == 6)
        ring.diagonals = true
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4
            #expect(ring.direction(dx: 130 * sin(angle), dy: -130 * cos(angle)) == i)
        }
        ring.diagonals = false
        ring.slots[2] = nil
        #expect(!ring.isValid)
        ring.diagonals = true
        #expect(ring.isValid)
    }

    @Test func rejectsInvalidPlansAndAmbiguousTriggers() {
        var ring = menu
        ring.slots[1] = .radial(menu)
        #expect(!ring.isValid)
        #expect(!RadialMenu(slots: []).isValid)
        #expect(!RebindAction.sequence([]).isSupported)
        #expect(!RebindAction.sequence([ActionStep(action: .radial(menu))]).isSupported)
        #expect(!ActionStep(action: .modifier(.command)).isValid)
        #expect(!ActionStep(action: .doNothing, delayMilliseconds: 60001).isValid)
        var gesture = binding.duplicated()
        gesture.trigger = .mouseGesture(button: 4, direction: .left)
        gesture.action = .doNothing
        #expect(throws: ConfigurationError.conflict) { try Configuration(bindings: [binding, gesture]).validate() }
        #expect(InputMatcher.compile([binding, gesture]).isEmpty)
    }

    @Test func roundTripAndMigration() throws {
        var rule = binding
        rule.name = "Arrange"
        rule.group = "Windows"
        let config = Configuration(bindings: [rule])
        try config.validate()
        let data = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(Configuration.self, from: data) == config)
        for version in [53, 54] {
            let old = Configuration(schemaVersion: version, bindings: [rule])
            #expect(throws: ConfigurationError.invalid) { try old.migrated() }
        }
    }

    @Test(arguments: [53, 54]) func upgradePreservesRulesAndLighting(_ version: Int) throws {
        var rule = binding
        rule.action = .doNothing
        var old = Configuration(schemaVersion: version, isEnabled: true, bindings: [rule])
        var lighting = KeyboardLightingSettings(deviceKey: "test", brightness: 25, color: 0xFFFFFF)
        if version == 54 {
            lighting.logoColor = 0xAAEEFF
            lighting.presets = [1: try #require(lighting.currentPreset)]
        }
        old.keyboardLighting = [lighting]
        let upgraded = try ConfigurationBackup(data: JSONEncoder().encode(old)).configuration
        old.schemaVersion = 55
        #expect(upgraded == old)
    }

    @Test func quickReleaseAndCancellationKeepOwnership() {
        let mailbox = EngineMailbox()
        mailbox.configure(Configuration(isEnabled: true, bindings: [binding]))
        mailbox.state.withLock { $0.status = .active }
        #expect(mailbox.handle(InputEvent(trigger: .mouseButton(4), phase: .down, location: CGPoint(x: 100, y: 100)), secureInput: false))
        #expect(mailbox.handle(InputEvent(trigger: .mouseButton(4), phase: .up, location: CGPoint(x: 200, y: 100)), secureInput: false))
        #expect(mailbox.state.withLock { $0.radial?.release?.x } == 200)
        #expect(mailbox.handle(InputEvent(trigger: .key(53), phase: .down), secureInput: false))
        #expect(mailbox.handle(InputEvent(trigger: .key(53), phase: .up), secureInput: false))
        #expect(mailbox.state.withLock { $0.radial == nil })
        #expect(mailbox.nextAction() == nil)
    }

    @Test func keyboardSelectionDoesNotCommitAnOldMouseRelease() {
        let mailbox = EngineMailbox()
        mailbox.configure(Configuration(isEnabled: true, bindings: [binding]))
        mailbox.state.withLock { $0.status = .active }
        #expect(mailbox.handle(InputEvent(trigger: .mouseButton(4), phase: .down, location: .zero), secureInput: false))
        #expect(mailbox.handle(InputEvent(trigger: .key(124), phase: .down), secureInput: false))
        #expect(mailbox.handle(InputEvent(trigger: .mouseButton(4), phase: .up, location: CGPoint(x: 120, y: 0)), secureInput: false))
        let session = mailbox.state.withLock { $0.radial }
        #expect(session?.selection == 2)
        #expect(session?.release == nil)
        #expect(session?.button == nil)
        #expect(mailbox.nextAction() == nil)
    }

    @Test func sequenceWaitsForSuccessAndDelay() throws {
        var state = EngineMailbox.State()
        state.sequence = SequenceRun(
            [ActionStep(action: .doNothing), ActionStep(action: .doNothing, delayMilliseconds: 200)], at: 10, app: nil)
        let firstResult = state.nextStep(at: 10)
        let first = try #require(firstResult)
        #expect(state.nextStep(at: 500) == nil)
        state.finishStep(first, success: true, now: 100)
        #expect(state.nextStep(at: 200_000_099) == nil)
        let secondResult = state.nextStep(at: 200_000_100)
        let second = try #require(secondResult)
        state.finishStep(second, success: true, now: 200_000_101)
        #expect(state.sequence == nil)
        state.sequence = SequenceRun([ActionStep(action: .doNothing), ActionStep(action: .doNothing)], at: 10, app: nil)
        let failedResult = state.nextStep(at: 10)
        let failed = try #require(failedResult)
        state.finishStep(failed, success: false, now: 20)
        #expect(state.nextStep(at: 21) == nil)
    }

    @MainActor @Test func batchChangesUndoAndSearch() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(store: ConfigurationStore(url: directory.appending(path: "configuration.json")), loadConfiguration: false)
        var first = binding
        first.group = "Windows"
        first.name = "Arrange"
        #expect(BindingList.matches(first, search: "windows"))
        #expect(BindingList.matches(first, search: "arrange"))
        #expect(model.saveBinding(first))
        var second = first.duplicated()
        second.isEnabled = false
        #expect(model.saveBinding(second))
        let ids: Set<UUID> = [first.id, second.id]
        model.setBindings(ids, enabled: true)
        #expect(model.configuration.bindings == [first, second])
        model.setBindings(ids, enabled: false)
        #expect(model.configuration.bindings.allSatisfy { !$0.isEnabled })
        model.restoreBindings(redo: false)
        #expect(model.configuration.bindings == [first, second])
        model.restoreBindings(redo: true)
        #expect(model.configuration.bindings.allSatisfy { !$0.isEnabled })
    }
}

extension ActionPlanTests {
    @Test func keyboardSelectionRunsOnceAndChecksFocus() throws {
        let mailbox = EngineMailbox()
        mailbox.setForegroundApplication("org.example.first")
        let ring = menu
        mailbox.state.withLock {
            $0.enabled = true
            $0.status = .active
            $0.openMenu(ring)
        }
        for key: UInt16 in [48, 36] {
            #expect(mailbox.handle(InputEvent(trigger: .key(key), phase: .down), secureInput: false))
            #expect(mailbox.handle(InputEvent(trigger: .key(key), phase: .up), secureInput: false))
        }
        let session = try #require(mailbox.state.withLock { $0.radial })
        #expect(session.confirm && session.selection == 2)
        mailbox.state.withLock {
            $0.chooseDirection(session.selection, id: session.id)
            $0.chooseDirection(session.selection, id: session.id)
        }
        let choice = try #require(mailbox.nextAction())
        #expect(choice.action == ring.slots[2])
        #expect(mailbox.nextAction() == nil)
        mailbox.setForegroundApplication("org.example.second")
        #expect(!mailbox.dispatchIsCurrent(choice))
    }

    @Test func touchOpensWithoutDispatchingAndCaptureLossCancels() throws {
        let mailbox = EngineMailbox()
        let worker = ActionWorker(
            mailbox: mailbox, capabilities: { AudioOutputCapabilities() }, secureInput: { false }, postingAllowed: { true })
        worker.service(at: 1)
        let rule = rebind.Binding(scope: .builtInTrackpad, trigger: .fourFingerTap, modifiers: [], action: .radial(menu))
        mailbox.configure(Configuration(isEnabled: true, bindings: [rule]))
        mailbox.state.withLock { $0.status = .active }
        mailbox.updateTrackpadForeground(42)
        let runtime = try #require(mailbox.trackpadRuntime())
        #expect(mailbox.submitTrackpad(runtime, pid: 42, at: 2))
        worker.service(at: 3)
        #expect(mailbox.state.withLock { $0.radial?.button == nil && $0.radial != nil })
        mailbox.captureLost(status: .secureInput)
        #expect(mailbox.state.withLock { $0.radial == nil })
        #expect(mailbox.nextAction() == nil)
    }

    @Test func sequenceStopsOnEscapeOrUnexpectedFocus() {
        let mailbox = EngineMailbox()
        let steps = [ActionStep(action: .doNothing, delayMilliseconds: 100)]
        mailbox.setForegroundApplication("org.example.first")
        mailbox.state.withLock {
            $0.status = .active
            $0.enabled = true
            $0.sequence = SequenceRun(steps, at: 0, app: $0.foregroundBundleID)
        }
        #expect(mailbox.handle(InputEvent(trigger: .key(53), phase: .down), secureInput: false))
        #expect(mailbox.handle(InputEvent(trigger: .key(53), phase: .up), secureInput: false))
        #expect(mailbox.nextAction(at: 200_000_000) == nil)
        mailbox.state.withLock { $0.sequence = SequenceRun(steps, at: 0, app: $0.foregroundBundleID) }
        mailbox.setForegroundApplication("org.example.second")
        #expect(mailbox.nextAction(at: 200_000_000) == nil)
    }

    @Test func findingByTriggerDoesNotExecuteTheRule() {
        let mailbox = EngineMailbox()
        mailbox.configure(Configuration(isEnabled: true, bindings: [binding]))
        mailbox.state.withLock { $0.status = .active }
        mailbox.record(RecordingRequest(target: .mouseTrigger))
        #expect(mailbox.handle(InputEvent(trigger: .mouseButton(4), phase: .down), secureInput: false))
        #expect(mailbox.handle(InputEvent(trigger: .mouseButton(4), phase: .up), secureInput: false))
        #expect(mailbox.state.withLock { $0.recorded?.input } == binding.matchKey)
        #expect(mailbox.state.withLock { $0.radial == nil })
        #expect(mailbox.nextAction() == nil)
    }
}

extension ActionPlanTests {
    @Test func systemShortcutsDismissTheRingWithoutBeingConsumed() {
        let mailbox = EngineMailbox()
        let ring = menu
        mailbox.state.withLock {
            $0.enabled = true
            $0.status = .active
            $0.openMenu(ring)
        }
        let tab = InputEvent(trigger: .key(48), modifiers: .command, phase: .down)
        #expect(!mailbox.handle(tab, secureInput: false))
        #expect(!mailbox.handle(InputEvent(trigger: .key(48), phase: .up), secureInput: false))
        #expect(mailbox.state.withLock { $0.radial == nil })
        #expect(mailbox.nextAction() == nil)
    }

    @Test func escapeCancelsBeforeWorkerDequeuesPlan() {
        let mailbox = EngineMailbox()
        let plan = RebindAction.sequence([ActionStep(action: .doNothing)])
        mailbox.state.withLock {
            $0.status = .active
            $0.enabled = true
            $0.pending = [.doNothing, plan]
        }
        #expect(mailbox.handle(InputEvent(trigger: .key(53), phase: .down), secureInput: false))
        #expect(mailbox.handle(InputEvent(trigger: .key(53), phase: .up), secureInput: false))
        #expect(mailbox.nextAction()?.action == .doNothing)
        #expect(mailbox.nextAction() == nil)
    }

    @Test(arguments: [true, false])
    func contextChangeBetweenDequeueAndStartCancelsPlan(switchApp: Bool) throws {
        let mailbox = EngineMailbox()
        mailbox.setForegroundApplication("org.example.source")
        mailbox.state.withLock {
            $0.enabled = true
            $0.status = .active
            $0.pending = [.sequence([ActionStep(action: .doNothing)])]
        }
        let dispatch = try #require(mailbox.nextAction())
        #expect(mailbox.dispatchIsCurrent(dispatch))
        if switchApp {
            mailbox.setForegroundApplication("org.example.other")
        } else {
            _ = mailbox.handle(InputEvent(trigger: .key(53), phase: .down), secureInput: false)
        }
        #expect(!mailbox.dispatchIsCurrent(dispatch))
    }

    @Test(arguments: [true, false], [true, false])
    func claimedLaunchRequiresExpectedAndAllowedTarget(direct: Bool, excluded: Bool) throws {
        let target = ApplicationTarget(url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.target")
        let mailbox = EngineMailbox()
        var scoped = binding
        scoped.application = target
        var configuration = Configuration(isEnabled: true, bindings: [scoped])
        if excluded { configuration.excludedApplications = [ExcludedApplication(target: target)] }
        mailbox.configure(configuration)
        mailbox.setForegroundApplication("org.example.source")
        let steps = [ActionStep(action: .workspace(.openApplication(target))), ActionStep(action: .doNothing)]
        mailbox.state.withLock {
            $0.status = .active
            $0.sequence = SequenceRun(steps, at: 0, app: $0.foregroundBundleID)
        }
        let first = try #require(mailbox.nextAction(at: 1))
        mailbox.submitWorkspace(WorkspaceRequest(dispatch: first, target: .application(target, activateOnly: false)))
        let request = try #require(mailbox.claimWorkspace())
        if !direct { mailbox.setForegroundApplication("org.example.unrelated") }
        mailbox.setForegroundApplication(target.bundleIdentifier)
        mailbox.finishWorkspace(request, failed: false)
        #expect(mailbox.nextAction(at: .max)?.action == (direct && !excluded ? .doNothing : nil))
        #expect(!mailbox.dispatchIsCurrent(first))
    }
}
