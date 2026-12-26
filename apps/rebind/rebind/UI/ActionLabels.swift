import Foundation

extension ActionKind {
    var unavailableMessage: LocalizedStringResource {
        if self == .openApps { return .openAppsUnavailable }
        if self == .toggleMicrophoneMute { return .microphoneMuteUnavailable }
        if self == .lockScreen { return .lockScreenUnavailable }
        if self == .sleepSystem { return .sleepSystemUnavailable }
        if let desktopAction { return desktopAction.isSpaceNavigation ? .spaceActionUnavailable : .dockActionUnavailable }
        return .audioActionUnavailable
    }

    var title: LocalizedStringResource {
        switch self {
        case .spotlight: .spotlightAction
        case .forceQuitWindow: .forceQuitWindowAction
        case .emojiSymbols: .emojiSymbolsAction
        case .toggleDock: .toggleDockAction
        case .hideOthers: .hideOthersAction
        case .lookUp: .lookUpAction
        case .quitFrontApplication: .quitFrontApplicationAction
        case .newWindow: .newWindowAction
        case .find: .findAction
        case .reload: .reloadAction
        case .save: .saveAction
        case .openApps: .openAppsAction
        case .fastForward: .fastForwardAction
        case .rewind: .rewindAction
        case .toggleMicrophoneMute: .toggleMicrophoneMuteAction
        case .fillWindowWithStageManager: .fillWindowWithStageManagerAction
        case .fillWindowCentered: .fillWindowCenteredAction
        case .undoWindowLayout: .undoWindowLayoutAction
        case .keyboardShortcut: .outputShortcut
        case .navigateBack: .navigateBackAction
        case .navigateForward: .navigateForwardAction
        case .leftClick: .leftClickAction
        case .rightClick: .rightClickAction
        case .middleClick: .middleClickAction
        case .doubleLeftClick: .doubleLeftClickAction
        case .backClick: .backClickAction
        case .forwardClick: .forwardClickAction
        case .scrollUp: .scrollUpAction
        case .scrollDown: .scrollDownAction
        case .scrollLeft: .scrollLeftAction
        case .scrollRight: .scrollRightAction
        case .volumeUp: .volumeUpAction
        case .volumeDown: .volumeDownAction
        case .toggleMute: .toggleMuteAction
        case .playPause: .playPauseAction
        case .nextTrack: .nextTrackAction
        case .previousTrack: .previousTrackAction
        case .brightnessUp: .brightnessUpAction
        case .brightnessDown: .brightnessDownAction
        case .nextWindow: .nextWindowAction
        case .previousWindow: .previousWindowAction
        case .previousApplication: .previousApplicationAction
        case .leftHalf: .leftHalfAction
        case .rightHalf: .rightHalfAction
        case .fillWindow: .fillWindowAction
        case .centerWindow: .centerWindowAction
        case .closeWindow: .closeWindowAction
        case .minimizeWindow: .minimizeWindowAction
        case .toggleFullScreen: .toggleFullScreenAction
        case .hideApplication: .hideApplicationAction
        case .openApplication: .openApplicationAction
        case .activateApplication: .activateApplicationAction
        case .quitApplication: .quitApplicationAction
        case .lockScreen: .lockScreenAction
        case .sleepSystem: .sleepSystemAction
        case .openSystemSettings: .openSystemSettingsAction
        case .openURL: .openURLAction
        case .openFile: .openFileAction
        case .runAppleShortcut: .runAppleShortcutAction
        case .missionControl: .missionControlAction
        case .applicationWindows: .applicationWindowsAction
        case .showDesktop: .showDesktopAction
        case .previousSpace: .previousSpaceAction
        case .nextSpace: .nextSpaceAction
        case .radialMenu: .radialMenu
        case .actionSequence: .actionSequence
        case .doNothing: .doNothingAction
        case .copy: .copyAction
        case .paste: .pasteAction
        case .cut: .cutAction
        case .undo: .undoAction
        case .redo: .redoAction
        case .selectAll: .selectAllAction
        case .insertText: .insertTextAction
        case .holdCommand: .holdCommandAction
        case .holdOption: .holdOptionAction
        case .holdControl: .holdControlAction
        case .holdShift: .holdShiftAction
        case .nextTab: .nextTabAction
        case .previousTab: .previousTabAction
        case .newTab: .newTabAction
        case .reopenTab: .reopenTabAction
        case .zoomIn: .zoomInAction
        case .zoomOut: .zoomOutAction
        case .screenshotScreen: .screenshotScreenAction
        case .screenshotArea: .screenshotAreaAction
        case .screenshotTools: .screenshotToolsAction
        case .topHalf: .topHalfAction
        case .bottomHalf: .bottomHalfAction
        case .topLeftQuarter: .topLeftQuarterAction
        case .topRightQuarter: .topRightQuarterAction
        case .bottomLeftQuarter: .bottomLeftQuarterAction
        case .bottomRightQuarter: .bottomRightQuarterAction
        case .nextDisplay: .nextDisplayAction
        case .pauseRebind: .pauseRebindAction
        case .nextProfile: .nextProfileAction
        case .previousProfile: .previousProfileAction
        case .lightingPreset1: .lightingPresetAction(1)
        case .lightingPreset2: .lightingPresetAction(2)
        case .lightingPreset3: .lightingPresetAction(3)
        case .restoreLighting: .lightingReapply
        }
    }
}

extension ActionKind.Category {
    var title: LocalizedStringResource {
        switch self {
        case .keyboard: .keyboardActions
        case .mouse: .mouseActions
        case .audio: .audioActions
        case .windows: .windowActions
        case .automation: .automationActions
        case .system: .systemActions
        case .desktop: .desktopActions
        case .rebind: .rebindActions
        }
    }
}

extension RebindAction {
    /// What the user is told when this action could not run; nil for actions that cannot fail.
    var failureMessage: LocalizedStringResource? {
        switch self {
        case .shortcut, .desktop: .outputFailed
        case .mouse: .mouseActionFailed
        case .media: .mediaActionFailed
        case .dock(let action): action.isSpaceNavigation ? .spaceActionFailed : .dockActionFailed
        case .lockScreen: .lockScreenFailed
        case .sleepSystem: .sleepSystemFailed
        case .system(.toggleMicrophoneMute): .microphoneMuteFailed
        case .system: .audioActionFailed
        case .windowCycle: .windowCycleFailed
        case .windowLayout: .windowLayoutFailed
        case .window: .windowActionFailed
        case .workspace(.previousApplication): .previousApplicationFailed
        case .workspace(.quitApplication): .quitApplicationFailed
        case .workspace(.openSystemSettings): .openSystemSettingsFailed
        case .workspace: .workspaceActionFailed
        case .appleShortcut: .appleShortcutFailed
        case .text: .insertTextFailed
        case .radial, .sequence, .doNothing, .control, .modifier: nil
        }
    }

    var label: String {
        let kind = ActionKind(action: self)
        let title = AppLocalization.string(kind.title)
        switch self {
        case .shortcut(let shortcut): return kind == .keyboardShortcut ? InputLabels.shortcut(shortcut) : title
        case .mouse, .media, .system, .sleepSystem, .lockScreen, .window, .windowLayout, .windowCycle, .dock,
            .radial, .sequence, .doNothing, .control, .modifier:
            return title
        case .text(let text): return "\(title): \(text.count > 24 ? String(text.prefix(24)) + "…" : text)"
        case .appleShortcut(let target): return "\(title): \(target.name)"
        case .desktop(_, let shortcut): return "\(title): \(InputLabels.shortcut(shortcut))"
        case .workspace(.openURL(let url)): return "\(title): \(url.host ?? "")"
        case .workspace(let action): return action.url.map { "\(title): \($0.lastPathComponent)" } ?? title
        }
    }
}

extension ActionKind {
    /// SF Symbol shown on the action tile of a rule.
    var symbol: String {
        switch self {
        case .spotlight: "magnifyingglass"
        case .forceQuitWindow: "xmark.octagon"
        case .emojiSymbols: "face.smiling"
        case .toggleDock: "dock.rectangle"
        case .hideOthers: "eye.slash"
        case .lookUp: "text.magnifyingglass"
        case .quitFrontApplication: "xmark.app"
        case .newWindow: "macwindow.badge.plus"
        case .find: "magnifyingglass"
        case .reload: "arrow.clockwise"
        case .save: "square.and.arrow.down"
        case .openApps: "square.grid.3x3"
        case .fastForward: "forward"
        case .rewind: "backward"
        case .toggleMicrophoneMute: "mic.slash"
        case .fillWindowWithStageManager: "rectangle.trailinghalf.inset.filled"
        case .fillWindowCentered: "rectangle.center.inset.filled"
        case .undoWindowLayout: "arrow.uturn.backward"
        case .keyboardShortcut: "command"
        case .volumeUp: "speaker.wave.3"
        case .volumeDown: "speaker.wave.1"
        case .toggleMute: "speaker.slash"
        case .playPause: "playpause"
        case .nextTrack: "forward.end"
        case .previousTrack: "backward.end"
        case .brightnessUp: "sun.max"
        case .brightnessDown: "sun.min"
        case .leftClick, .rightClick, .middleClick: "cursorarrow.click"
        case .doubleLeftClick: "cursorarrow.click.2"
        case .navigateBack: "chevron.backward"
        case .navigateForward: "chevron.forward"
        case .backClick, .forwardClick: "computermouse"
        case .scrollUp: "arrow.up"
        case .scrollDown: "arrow.down"
        case .scrollLeft: "arrow.left"
        case .scrollRight: "arrow.right"
        case .closeWindow: "xmark.square"
        case .minimizeWindow: "minus.square"
        case .toggleFullScreen: "arrow.up.left.and.arrow.down.right"
        case .hideApplication: "eye.slash"
        case .leftHalf: "rectangle.lefthalf.filled"
        case .rightHalf: "rectangle.righthalf.filled"
        case .fillWindow: "rectangle.inset.filled"
        case .centerWindow: "rectangle.center.inset.filled"
        case .nextWindow, .previousWindow, .applicationWindows: "macwindow.on.rectangle"
        case .previousApplication: "arrow.uturn.backward.square"
        case .openApplication, .activateApplication: "app"
        case .quitApplication: "xmark.app"
        case .openURL: "link"
        case .openFile: "doc"
        case .openSystemSettings: "gearshape"
        case .sleepSystem: "moon"
        case .lockScreen: "lock"
        case .runAppleShortcut: "bolt"
        case .missionControl: "rectangle.3.group"
        case .showDesktop: "desktopcomputer"
        case .previousSpace: "arrow.left.square"
        case .nextSpace: "arrow.right.square"
        case .radialMenu: "circle.hexagongrid"
        case .actionSequence: "list.number"
        case .doNothing: "nosign"
        case .copy: "doc.on.doc"
        case .paste: "doc.on.clipboard"
        case .cut: "scissors"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .selectAll: "square.dashed"
        case .insertText: "text.cursor"
        case .holdCommand: "command"
        case .holdOption: "option"
        case .holdControl: "control"
        case .holdShift: "shift"
        case .nextTab: "arrow.right.to.line"
        case .previousTab: "arrow.left.to.line"
        case .newTab: "plus.square.on.square"
        case .reopenTab: "clock.arrow.circlepath"
        case .zoomIn: "plus.magnifyingglass"
        case .zoomOut: "minus.magnifyingglass"
        case .screenshotScreen: "camera"
        case .screenshotArea: "camera.viewfinder"
        case .screenshotTools: "camera.on.rectangle"
        case .topHalf: "rectangle.tophalf.filled"
        case .bottomHalf: "rectangle.bottomhalf.filled"
        case .topLeftQuarter: "rectangle.inset.topleft.filled"
        case .topRightQuarter: "rectangle.inset.topright.filled"
        case .bottomLeftQuarter: "rectangle.inset.bottomleft.filled"
        case .bottomRightQuarter: "rectangle.inset.bottomright.filled"
        case .nextDisplay: "rectangle.2.swap"
        case .pauseRebind: "pause"
        case .nextProfile, .previousProfile: "square.on.square"
        case .lightingPreset1, .lightingPreset2, .lightingPreset3, .restoreLighting: "lightbulb"
        }
    }
}
