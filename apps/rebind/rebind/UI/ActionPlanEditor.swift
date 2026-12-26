import SwiftUI

struct ActionPlanEditor: View {
    let model: AppModel
    let radial: Bool
    @State var menu: RadialMenu
    @State var steps: [ActionStep]
    let save: (RadialMenu, [ActionStep]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected = 0
    @State private var picker: Int?
    @State private var parameters: ActionKind?
    @State private var search = ""

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text(radial ? LocalizedStringResource.radialMenu : .actionSequence).font(Theme.titleSmall)
                Spacer()
                if radial {
                    SegmentedPicker(
                        selection: $menu.diagonals, title: .radialMenu, options: [false, true], label: { $0 ? .planEight : .planFour },
                        fillsWidth: true
                    )
                    .frame(width: 268)
                    .onChange(of: menu.diagonals) { if !menu.directions.contains(selected) { selected = 0 } }
                } else {
                    reuse
                }
            }
            if radial {
                directions
            } else {
                Text(.planDelayHint).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                sequence
            }
            Divider()
            HStack {
                if radial {
                    Button(.planClear, systemImage: "minus.circle") { menu.slots[selected] = nil }
                        .disabled(menu.slots[selected] == nil).buttonStyle(.plain).foregroundStyle(Theme.accent)
                } else {
                    Button(.planAdd, systemImage: "plus") { open(steps.count) }
                        .secondaryButton().disabled(steps.count >= 32).popover(isPresented: presenting(steps.count)) { catalog }
                }
                Spacer()
                Button(.cancel) { dismiss() }.keyboardShortcut(.cancelAction).secondaryButton()
                Button(.planDone) {
                    save(menu, steps)
                    dismiss()
                }.keyboardShortcut(.defaultAction).primaryButton()
                    .disabled(radial ? !menu.isValid : !RebindAction.sequence(steps).isSupported)
            }
        }.padding(28).frame(width: 760, height: 560).background(Theme.sheetSurface)
            .sheet(item: $parameters) { kind in
                StepParameters(model: model, kind: kind, existing: current, apply: assign)
            }
    }

    private var directions: some View {
        HStack(spacing: 32) {
            VStack(spacing: 16) {
                SectionLabel(.planPreview)
                RadialRing(menu: menu, selected: selected, preview: true) { if let i = $0 { open(i) } }
                Text(.planSafe).font(Theme.caption).foregroundStyle(Theme.textSecondary)
            }.frame(width: 320)
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(.actionTitle)
                VStack(spacing: 0) {
                    ForEach(menu.directions, id: \.self) { i in
                        HStack(spacing: 12) {
                            Text(verbatim: RadialRing.direction(i)).frame(width: 22).accessibilityHidden(true)
                            row(i, menu.slots[i])
                        }.padding(.horizontal, 12).frame(height: 44)
                            .background(i == selected ? Theme.accent.opacity(0.12) : .clear, in: .rect(cornerRadius: 10))
                    }
                }.padding(4).background(Theme.cardSurface, in: .rect(cornerRadius: 16))
            }
        }.frame(maxHeight: .infinity)
    }

    private var sequence: some View {
        ScrollView {
            ForEach(steps.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(verbatim: "\(i+1)").monospacedDigit()
                    row(i, steps[i].action)
                    TextField(
                        value: SwiftUI.Binding(
                            get: { steps.indices.contains(i) ? steps[i].delayMilliseconds : 0 },
                            set: {
                                if steps.indices.contains(i) { steps[i].delayMilliseconds = min(60000, max(0, $0)) }
                            }), format: .number.grouping(.never)
                    ) { Text(.planDelay) }.frame(width: 62)
                    Text(.planMilliseconds).help(Text(.planDelay))
                    Button(.planUp, systemImage: "arrow.up") { steps.swapAt(i, i - 1) }.disabled(i == 0)
                    Button(.planDown, systemImage: "arrow.down") { steps.swapAt(i, i + 1) }.disabled(i + 1 == steps.count)
                    Button(.planRemove, systemImage: "minus.circle") { steps.remove(at: i) }
                }.labelStyle(.iconOnly).padding(10).insetSurface()
            }
        }.overlay { if steps.isEmpty { Text(.planAdd).foregroundStyle(Theme.textSecondary) } }
    }

    @ViewBuilder private var reuse: some View {
        let sources = model.configuration.bindings.filter {
            if case .sequence = $0.action { return true }
            return false
        }
        if !sources.isEmpty {
            Menu {
                ForEach(sources) { source in
                    Button(source.name ?? InputLabels.trigger(source.trigger, modifiers: source.modifiers)) {
                        if case .sequence(let saved) = source.action { steps.append(contentsOf: saved) }
                    }.disabled(!canAppend(source))
                }
            } label: {
                Text(.planReuse)
            }.fixedSize()
        }
    }

    private func canAppend(_ binding: Binding) -> Bool {
        guard case .sequence(let saved) = binding.action else { return false }
        return steps.count + saved.count <= 32
    }

    private func row(_ i: Int, _ action: RebindAction?) -> some View {
        Button {
            open(i)
        } label: {
            HStack {
                Image(systemName: action.map { ActionKind(action: $0).symbol } ?? "plus").foregroundStyle(Theme.accent)
                Text(action?.label ?? AppLocalization.string(.chooseAction)).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }.frame(minHeight: 32).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel(
            (radial ? RadialRing.direction(i) : String(i + 1)) + " · " + (action?.label ?? AppLocalization.string(.chooseAction))
        )
        .popover(isPresented: presenting(i), arrowEdge: .leading) { catalog }
    }

    private func open(_ index: Int) {
        selected = index
        search = ""
        picker = index
    }
    private func presenting(_ i: Int) -> SwiftUI.Binding<Bool> {
        .init(get: { picker == i }, set: { if !$0 && picker == i { picker = nil } })
    }
    private var current: RebindAction? {
        if radial { return menu.slots[selected] }
        return steps.indices.contains(selected) ? steps[selected].action : nil
    }
    private var catalog: some View {
        CatalogList(
            model: model, selection: current.map(ActionKind.init(action:)), search: $search,
            include: { kind in
                guard kind != .radialMenu, kind != .actionSequence, kind.modifierAction == nil else { return false }
                return radial || (kind.controlAction == nil && kind != .lockScreen && kind != .sleepSystem)
            },
            choose: { kind in
                picker = nil
                if let action = kind.configuredAction(shortcut: nil) { assign(action) } else { parameters = kind }
            })
    }

    private func assign(_ action: RebindAction) {
        if radial {
            menu.slots[selected] = action
        } else if steps.indices.contains(selected) {
            steps[selected].action = action
        } else {
            steps.append(ActionStep(action: action))
        }
    }
}

private struct StepParameters: View {
    let model: AppModel
    let kind: ActionKind
    let existing: RebindAction?
    let apply: (RebindAction) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = BindingEditorDraft(scope: .allKeyboards, existing: nil)
    @State private var request: RecordingRequest?
    @State private var target: AppleShortcutTarget?
    @State private var text = ""
    @State private var app: ApplicationTarget?
    @State private var file: URL?

    private var action: RebindAction? {
        kind.configuredAction(shortcut: draft.output, application: app, webAddress: text, file: file, appleShortcut: target, text: text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(kind.title).font(Theme.titleSmall)
            if kind == .keyboardShortcut {
                BindingCaptureField(
                    value: draft.output.map(InputLabels.shortcut), target: .output, recording: model.recording, canRecord: model.canRecord,
                    record: {
                        model.beginRecording(.output)
                        request = model.recording
                    }, cancel: model.cancelRecording,
                    clear: { draft.output = nil }, wrapsControls: true, shortcut: draft.output)
            } else if kind == .insertText {
                ThemeTextField(title: .insertTextAction, text: $text, prompt: Text(.insertTextPrompt))
                if text.utf16.count > TextSnippet.maximumUTF16Length {
                    Text(.insertTextEncodingTooLong).font(Theme.caption).foregroundStyle(Theme.warningText)
                } else if text.count > TextSnippet.maximumLength {
                    Text(.insertTextTooLong).font(Theme.caption).foregroundStyle(Theme.warningText)
                }
                Text(.insertTextHint).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if kind == .runAppleShortcut {
                AppleShortcutParameters(target: $target)
            } else {
                WorkspaceActionParameters(kind: kind, application: $app, webAddress: $text, file: $file)
            }
            HStack {
                Spacer()
                Button(.cancel) { dismiss() }.keyboardShortcut(.cancelAction).secondaryButton()
                Button(.planDone) {
                    if let action {
                        apply(action)
                        dismiss()
                    }
                }.primaryButton()
                    .disabled(action == nil || model.recording != nil)
            }
        }.padding(24).frame(width: 500).background(Theme.sheetSurface)
            .onAppear {
                guard let existing, ActionKind(action: existing) == kind else { return }
                switch existing {
                case .shortcut(let value): draft.output = value
                case .text(let value): text = value
                case .appleShortcut(let value): target = value
                case .workspace(let value):
                    app = value.application
                    if case .openURL(let url) = value { text = url.absoluteString }
                    if case .openFile(let url) = value { file = url }
                default: break
                }
            }
            .onChange(of: model.lastRecording?.request.id) {
                if let recorded = model.lastRecording { draft.accept(recorded, for: request, scope: .allKeyboards) }
            }
            .onDisappear { model.cancelRecording() }
    }
}
