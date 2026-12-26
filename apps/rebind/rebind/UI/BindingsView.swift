import SwiftUI

/// Main detail for one input category: header, profile and status row, then the rules card.
struct BindingsView: View {
    let model: AppModel
    let scope: DeviceScope
    var allowsSearch = true
    let add: () -> Void
    let edit: (Binding) -> Void
    let duplicate: (Binding) -> Void
    let delete: (Binding) -> Void
    let manageProfiles: () -> Void
    let openPermissions: () -> Void
    @State private var search = ""
    @State private var searchFocusRequest: UUID?

    @State private var group: String?
    @State private var trigger: MatchKey?
    @State private var finding: RecordingRequest?

    private var bindings: [Binding] { model.configuration.bindings.filter { $0.scope == scope } }
    private var visible: [Binding] {
        bindings.filter {
            (group == nil || group == $0.group) && (trigger == nil || trigger == $0.matchKey.pressSource)
                && BindingList.matches($0, search: search)
        }
    }

    private func resetFilters() {
        search = ""
        group = nil
        trigger = nil
    }

    private func find(_ target: RecordingTarget) {
        model.beginRecording(target)
        finding = model.recording
    }

    private var tools: some View {
        OptionsMenu(label: .ruleTools) {
            if scope == .allKeyboards {
                Button(.ruleFind, systemImage: "keyboard") { find(.keyboardTrigger) }.disabled(!model.canRecord)
            } else if scope == .allMice {
                Button(.ruleFind, systemImage: "computermouse") { find(.mouseTrigger) }.disabled(!model.canRecord)
                Button(.mouseWheelInput, systemImage: "arrow.up.arrow.down") { find(.scrollTrigger) }.disabled(!model.canRecord)
            }
            let groups = Set(bindings.compactMap(\.group)).sorted()
            if !groups.isEmpty {
                Menu(.ruleGroup, systemImage: "folder") {
                    ForEach(groups, id: \.self) { name in Button(name) { group = name } }
                }
            }
            Button(.ruleReset, action: resetFilters)
            Divider()
            Button(.ruleEnable) { model.setBindings(Set(visible.map(\.id)), enabled: true) }
                .disabled(!visible.contains { !$0.isEnabled })
            Button(.ruleDisable) { model.setBindings(Set(visible.map(\.id)), enabled: false) }
                .disabled(!visible.contains { $0.isEnabled })
            Divider()
            Button(.ruleUndo, systemImage: "arrow.uturn.backward") { model.restoreBindings(redo: false) }.disabled(!model.canUndoBindings)
            Button(.ruleRedo, systemImage: "arrow.uturn.forward") { model.restoreBindings(redo: true) }.disabled(!model.canRedoBindings)
        }.disabled(model.storageLocked)
    }

    private var title: LocalizedStringResource {
        switch scope {
        case .allKeyboards: LocalizedStringResource("keyboardNavigationTitle", table: "Navigation")
        case .allMice: .mouseTitle
        case .builtInTrackpad: LocalizedStringResource("trackpadNavigationTitle", table: "Navigation")
        case .magicTrackpad, .magicMouse: scope.title
        }
    }

    private var subtitle: LocalizedStringResource {
        switch scope {
        case .allKeyboards: .keyboardSubtitle
        case .allMice: .mouseSubtitle
        case .builtInTrackpad, .magicTrackpad: .trackpadSubtitle
        case .magicMouse: .magicMouseSubtitle
        }
    }

    private var statusKind: StatusPill.Kind {
        if !model.permissions.allowsRemapping { return .attention }
        if !model.configuration.isEnabled { return .paused }
        switch model.status {
        case .active: return .on
        case .paused, .secureInput: return .paused
        case .permissionRequired: return .attention
        case .tapFailed, .interrupted, .outputFailed: return .error
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            summary.padding(.bottom, 24)
            if visible.isEmpty {
                ScrollView {}
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { emptyState }
            } else {
                card.detailMargins().padding(.bottom, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .focusedSceneValue(\.findBindings, allowsSearch ? { searchFocusRequest = UUID() } : nil)
        .onChange(of: model.configuration.selectedProfileID) { resetFilters() }
        .onChange(of: scope) {
            resetFilters()
            stopFinding()
        }
        .onDisappear { stopFinding() }
        .onChange(of: model.recording?.id) {
            guard let finding, model.recording != finding else { return }
            if let recorded = model.lastRecording, recorded.request == finding, let input = recorded.input {
                resetFilters()
                trigger = input
            }
            self.finding = nil
        }
    }

    private func stopFinding() {
        if let finding, finding == model.recording { model.cancelRecording() }
        finding = nil
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.top, 56)
            statusRow.padding(.top, 30)
            if let finding {
                HStack {
                    switch finding.target {
                    case .mouseTrigger: Text(.ruleWaitMouse)
                    case .scrollTrigger: Text(.ruleWaitScroll)
                    default: Text(.ruleWaitKey)
                    }
                    Button(.cancelRecording, action: stopFinding).secondaryButton()
                }.padding(.top, 12)
            } else if group != nil || trigger != nil {
                HStack {
                    if let group { Text(group) }
                    if let trigger { Text(InputLabels.trigger(trigger.trigger, modifiers: trigger.modifiers)) }
                    Button(.ruleReset, action: resetFilters).secondaryButton()
                }.padding(.top, 12)
            }
            if !model.permissions.allowsRemapping {
                PermissionRecoveryBanner(model: model, reviewPermissions: openPermissions).padding(.top, 24)
            } else if !model.configuration.isEnabled {
                Banner(severity: .neutral, title: .remappingPaused, message: .remappingPausedDescription) {
                    Button(.resumeBindings) { model.setEnabled(true) }.disabled(model.storageLocked).secondaryButton()
                }.padding(.top, 24)
            } else if scope == .magicMouse {
                Banner(
                    severity: model.magicMouseStatus == .failed || model.magicMouseStatus == .unavailable ? .warning : .information,
                    title: model.magicMouseStatus == .failed
                        ? .magicMouseFailedTitle
                        : model.magicMouseStatus == .unavailable ? .magicMouseUnavailableTitle : .magicMouseExperimentalTitle,
                    message: model.magicMouseStatus == .failed
                        ? .magicMouseFailedHelp
                        : model.magicMouseStatus == .unavailable ? .magicMouseUnavailableHelp : .magicMouseExperimentalHelp
                )
                .padding(.top, 24)
            } else if scope == .magicTrackpad, model.mouseHardware.externalTrackpadConnected == false {
                Banner(
                    severity: .warning, title: .externalTrackpadDisconnectedTitle,
                    message: .externalTrackpadDisconnectedHelp
                ).padding(.top, 24)
            } else if scope == .allMice, !model.visibleMouseCompanionApps.isEmpty {
                let apps = model.visibleMouseCompanionApps
                CompanionBanner(apps: apps) { model.dismissCompanionWarning(for: apps) }.padding(.top, 24)
            } else if scope.isTrackpad && !bindings.isEmpty && !model.configuration.hidesTrackpadGestureWarning {
                Banner(
                    severity: .information, title: .trackpadSystemGestureWarning, message: .trackpadTapHint,
                    dismiss: { model.setPresencePreference(\.hidesTrackpadGestureWarning, to: true) }
                )
                .padding(.top, 24)
            }
            if let error = model.error {
                Banner(severity: .error, title: error, dismiss: { model.error = nil })
                    .accessibilityIdentifier("bindings-error")
                    .padding(.top, 24)
            }
        }
        .detailMargins()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var addButton: some View {
        Button(action: add) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 12, weight: .heavy))
                Text(.addBinding).lineLimit(1)
            }
        }
        .primaryButton().disabled(model.storageLocked)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(Theme.largeTitle).foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).frame(height: 36).accessibilityAddTraits(.isHeader)
                Text(subtitle).font(Theme.body).foregroundStyle(Theme.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 12)
            ThemeTextField(title: .mouseSearchBindings, text: $search, symbol: "magnifyingglass", focusRequest: searchFocusRequest)
                .frame(minWidth: 140, idealWidth: 220, maxWidth: 220)
                .accessibilityIdentifier("bindings-search")
            addButton.fixedSize().keyboardShortcut("n", modifiers: .command)
        }
    }

    private var statusRow: some View {
        HStack(spacing: 16) {
            ProfilePicker(model: model, manageProfiles: manageProfiles)
            tools

            Text(
                verbatim:
                    "\(AppLocalization.string(.mouseBindingCount(bindings.count))), \(AppLocalization.string(.mouseEnabledCount(bindings.filter(\.isEnabled).count)))"
            )
            .font(Theme.callout).foregroundStyle(Theme.textSecondary).lineLimit(1)
            Spacer(minLength: 0)
            Button {
                if model.permissions.allowsRemapping { model.setEnabled(!model.configuration.isEnabled) } else { openPermissions() }
            } label: {
                StatusPill(kind: statusKind)
            }
            .buttonStyle(KeyboardButtonStyle(KeyboardPlainAppearance()))
            .keyboardFocusRing()
            .disabled(model.storageLocked && !model.configuration.isEnabled)
            .help(Text("\(Text(model.statusText))\n\(Text(.emergencyHint))"))
            .accessibilityValue(Text(model.statusText))
        }
    }

    private var card: some View {
        let visible = visible
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(visible) { binding in
                    BindingRow(
                        binding: binding, model: model, edit: { edit(binding) },
                        duplicate: { duplicate(binding) }, delete: { delete(binding) }
                    )
                    .overlay(alignment: .top) {
                        if binding.id != visible.first?.id {
                            Theme.separator.frame(height: 1).padding(.horizontal, 20)
                        }
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // Rows have a shared fixed height. A short card hugs its rows; a long one fills the
        // available space, keeping its surface and corners stationary around the viewport.
        .frame(maxHeight: CGFloat(visible.count) * Theme.rowHeight)
        .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardSurface)
                .shadow(color: Theme.shadowAmbient, radius: 0.5, y: 1)
                .shadow(color: Theme.shadowAmbient, radius: 16, y: 12)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.borderSubtle)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            Image(systemName: bindings.isEmpty ? scope.symbol : "magnifyingglass")
                .font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: 56, height: 56)
                .background(Theme.accentTint, in: .rect(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            Text(bindings.isEmpty ? LocalizedStringResource.noBindings : .mouseNoMatches)
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.textPrimary).padding(.top, 20)
            if bindings.isEmpty {
                Text(.addBindingHint).font(Theme.body).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 420).padding(.top, 8)
                addButton.padding(.top, 24)
            } else {
                Button(.mouseClearSearch, action: resetFilters).buttonStyle(KeyboardButtonStyle(KeyboardPlainAppearance()))
                    .font(Theme.bodyStrong).foregroundStyle(Theme.accent).padding(.top, 20)
            }
        }
        .padding(.horizontal, 40)
    }
}
