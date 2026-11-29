import CoreGraphics

nonisolated enum MouseClickSender {
    static func perform(
        _ action: MouseAction, canPerform: () -> Bool,
        position: () -> CGPoint? = { CGEvent(source: nil)?.location },
        isButtonDown: (CGMouseButton) -> Bool = buttonIsDown,
        build: (MouseAction, CGPoint) -> [CGEvent]? = { events($0, at: $1) },
        post: (CGEvent, CGEventTapLocation) -> Void = { $0.post(tap: $1) }
    ) -> WindowActionResult {
        guard canPerform() else { return .cancelled }
        if let lines = action.scrollLines {
            guard let event = scrollEvent(lines) else { return .unavailable }
            guard canPerform() else { return .cancelled }
            // Pointer/scroll events must enter at .cgSessionEventTap so WindowServer
            // hit-tests the pointer location and annotates the target window/PID.
            post(event, .cgSessionEventTap)
            return .performed
        }
        // Do not synthesize an up for a primary, secondary or middle button already held
        // by hardware or another source: that would end a drag. Back and Forward are
        // click-only, and their own physical button is often the trigger (its press is
        // suppressed, so applications never saw it held); the output click is safe there.
        let guardsHeldButton = action.button.rawValue <= 2
        guard !(guardsHeldButton && isButtonDown(action.button)), let point = position(),
            let batch = build(action, point), batch.count == action.clickCount * 2
        else { return .unavailable }
        guard !(guardsHeldButton && isButtonDown(action.button)) else { return .unavailable }
        guard canPerform() else { return .cancelled }
        // Construction and final checks precede any output. Finish every started
        // down/up pair; no delay, suspension or synthetic held-button state escapes.
        for event in batch { post(event, .cgSessionEventTap) }
        return .performed  // Quartz posting cannot acknowledge the application's response.
    }

    static func events(
        _ action: MouseAction, at point: CGPoint,
        source: () -> CGEventSource? = { CGEventSource(stateID: .privateState) },
        make: (CGEventSource, CGEventType, CGPoint, CGMouseButton) -> CGEvent? = {
            CGEvent(mouseEventSource: $0, mouseType: $1, mouseCursorPosition: $2, mouseButton: $3)
        }
    ) -> [CGEvent]? {
        guard point.x.isFinite, point.y.isFinite, let source = source() else { return nil }
        source.localEventsSuppressionInterval = 0
        var result: [CGEvent] = []
        for click in 1...action.clickCount {
            guard let down = make(source, action.downType, point, action.button),
                let up = make(source, action.upType, point, action.button)
            else { return nil }
            up.setIntegerValueField(.mouseEventNumber, value: down.getIntegerValueField(.mouseEventNumber))
            for event in [down, up] {
                event.flags = []  // Plain click; do not inherit trigger/physical modifiers.
                event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(action.button.rawValue))
                event.setIntegerValueField(.mouseEventClickState, value: Int64(click))
                event.setIntegerValueField(.mouseEventDeltaX, value: 0)
                event.setIntegerValueField(.mouseEventDeltaY, value: 0)
                event.setDoubleValueField(.mouseEventPressure, value: event === down ? 1 : 0)
                event.setIntegerValueField(.eventSourceUserData, value: ShortcutSender.eventTag)
            }
            result.append(contentsOf: [down, up])
        }
        return result
    }

    /// One discrete line-based wheel event at the pointer, tagged so Rebind's own scroll rules ignore it.
    static func scrollEvent(
        _ lines: (vertical: Int32, horizontal: Int32),
        source: () -> CGEventSource? = { CGEventSource(stateID: .privateState) }
    ) -> CGEvent? {
        guard let source = source(),
            let event = CGEvent(
                scrollWheelEvent2Source: source, units: .line, wheelCount: 2,
                wheel1: lines.vertical, wheel2: lines.horizontal, wheel3: 0)
        else { return nil }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: ShortcutSender.eventTag)
        return event
    }

    private static func buttonIsDown(_ button: CGMouseButton) -> Bool {
        CGEventSource.buttonState(.hidSystemState, button: button)
            || CGEventSource.buttonState(.combinedSessionState, button: button)
    }
}
