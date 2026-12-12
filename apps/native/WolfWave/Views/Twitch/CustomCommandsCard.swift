//
//  CustomCommandsCard.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-07-15.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Custom commands card for the Twitch settings pane.
///
/// Lists the user's own chat commands and hosts the add/edit sheet. Backed by
/// the shared ``CustomCommandStore`` singleton (the same instance the dispatcher
/// reads), so a saved edit takes effect on the next chat line.
///
/// Editing stays open while Twitch is disconnected: the store is local, so a
/// streamer can set commands up before going live. The connection notice only
/// explains that the commands won't reply until Twitch is connected.
struct CustomCommandsCard: View {

    // MARK: - Properties

    /// Drives the connection notice. Commands reply only while Twitch chat is
    /// connected and the sign-in is valid.
    let viewModel: TwitchViewModel

    /// Starts the Twitch reconnect from the expired-sign-in notice. Wired by
    /// `SettingsView`; `nil` (previews) leaves the notice as a plain note.
    var onReconnect: (@MainActor () -> Void)?

    /// The expired notice's title already says the sign-in expired, so this
    /// says what stopped working.
    private let expiredMessage =
        "You can still edit these, but they won't reply until you reconnect."
    /// Notice copy while disconnected: editing still works.
    private let disconnectedMessage =
        "You can set these up now. They reply in chat once you connect with Twitch above."

    /// The shared store; `@State` pins the singleton's identity for the view's
    /// lifetime while Observation tracks its property reads.
    @State private var store = CustomCommandStore.shared

    /// The command currently open in the editor sheet, if any.
    @State private var editing: CustomCommand?

    /// `true` when `editing` is a brand-new command (Save appends) vs an edit.
    @State private var isNewCommand = false

    /// Outcome of the last announcement send; non-`ok` shows a banner.
    @AppStorage(AppConstants.UserDefaults.customCommandAnnounceStatus)
    private var announceStatusRaw = AnnounceStatus.ok.rawValue

    /// Setup warning from the last announcement attempt (for example a missing
    /// scope), shown only while at least one enabled command announces.
    private var announceBanner: String? {
        guard store.commands.contains(where: { $0.enabled && $0.delivery == .announce }) else { return nil }
        return AnnounceStatus(rawValue: announceStatusRaw)?.bannerMessage
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s6) {
            SectionHeaderWithStatus(
                title: "Custom commands",
                subtitle: "Make your own chat commands with a fixed reply.",
                prominence: .section
            )

            TwitchConnectionNotice(
                isConnected: viewModel.channelConnected,
                reauthNeeded: viewModel.reauthNeeded,
                expiredMessage: expiredMessage,
                disconnectedMessage: disconnectedMessage,
                onReconnect: onReconnect
            )

            if let announceBanner {
                CalloutBanner(announceBanner, title: "Announcements need setup", style: .warning)
                    .accessibilityIdentifier("customCommandAnnounceBanner")
            }

            if store.commands.isEmpty {
                emptyState
            } else {
                VStack(spacing: 1) {
                    ForEach(store.commands) { command in
                        row(for: command)
                    }
                }
                .cardStyleUnpadded()
            }

            Button {
                isNewCommand = true
                editing = CustomCommand()
            } label: {
                Label("Add command", systemImage: "plus")
            }
            .controlSize(.small)
            .accessibilityIdentifier("addCustomCommand")

            HintRow("Use variables like $user, $touser, $args, $1, $song in your reply.")
        }
        .sheet(item: $editing) { command in
            CustomCommandEditor(
                command: command,
                isNew: isNewCommand,
                store: store,
                onSave: { saved in
                    // The editor only enables Save for a valid draft, but the
                    // store re-checks the whole set. Keep the sheet open if it
                    // still refuses, so the streamer's typing is never lost.
                    let stored = isNewCommand ? store.add(saved) : store.update(saved)
                    if stored { editing = nil }
                },
                onDelete: {
                    store.delete(id: command.id)
                    editing = nil
                },
                onCancel: { editing = nil }
            )
        }
    }

    // MARK: - Rows

    /// Placeholder card when no commands exist yet.
    private var emptyState: some View {
        Text("No custom commands yet. Add one to reply to a chat trigger.")
            .fieldSubtitle()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppConstants.SettingsUI.cardPadding)
            .cardStyle()
    }

    /// One command: trigger, reply preview, and delivery/permission metadata,
    /// an enable switch, and an edit button. Rows are separated by a divider
    /// except after the last. The text steps down primary trigger, secondary
    /// reply, caption metadata; the switch is regular size like every other
    /// settings row.
    private func row(for command: CustomCommand) -> some View {
        HStack(spacing: DSSpace.s3) {
            VStack(alignment: .leading, spacing: DSSpace.s0) {
                Text(command.normalizedTrigger.isEmpty ? "(no trigger)" : command.normalizedTrigger)
                    .font(.system(size: DSFont.Size.base, weight: .semibold))
                    .foregroundStyle(command.enabled ? .primary : .secondary)

                Text(command.response.isEmpty ? "No reply set" : command.response)
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(command.delivery == .reply
                    ? command.permission.label
                    : "\(command.delivery.label) · \(command.permission.label)")
                    .captionText()
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: DSSpace.s2)

            Toggle("", isOn: enabledBinding(for: command))
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel("Enable \(command.normalizedTrigger)")
                .accessibilityIdentifier("customCommandToggle.\(command.normalizedTrigger)")
                .accessibilityValue(ToggleSettingRow.accessibilityValue(isOn: command.enabled, statusText: nil))

            DSIconButton(
                systemImage: "pencil",
                action: {
                    isNewCommand = false
                    editing = command
                },
                accessibilityLabel: "Edit \(command.normalizedTrigger)"
            )
        }
        .padding(.horizontal, AppConstants.SettingsUI.cardPadding)
        .padding(.vertical, DSSpace.s3)
        .overlay(alignment: .bottom) {
            if command.id != store.commands.last?.id {
                Divider().padding(.leading, AppConstants.SettingsUI.cardPadding)
            }
        }
    }

    /// A binding that flips a single command's `enabled` flag through the store
    /// (so the change persists and re-renders the list). If the store refuses
    /// the update, its `Bool` result is ignored and the switch snaps back on
    /// the next render, since `get` reads the stored command.
    private func enabledBinding(for command: CustomCommand) -> Binding<Bool> {
        Binding(
            get: { command.enabled },
            set: { newValue in
                var updated = command
                updated.enabled = newValue
                store.update(updated)
            }
        )
    }
}

// MARK: - Editor

/// Add/edit sheet for one custom command. Keeps a working copy so Cancel is a
/// true no-op; ``CustomCommandStore/validationIssue(for:)`` blocks Save and
/// names the problem under the field that needs fixing.
private struct CustomCommandEditor: View {

    // MARK: - Properties

    /// Working copy edited by every field. Nothing reaches the store until Save.
    @State private var draft: CustomCommand
    /// Fields the user has edited. A mistake shows only once its field is
    /// dirty, so a fresh sheet doesn't open covered in red.
    @State private var dirtyFields: Set<CustomCommandIssue.Field> = []
    /// New command: title reads "New Command" and Delete is hidden.
    let isNew: Bool
    /// Used only to validate the draft against the other commands.
    let store: CustomCommandStore
    /// Receives the normalized draft; the parent decides whether to close.
    let onSave: (CustomCommand) -> Void
    /// Deletes the command being edited (shown only when not new). Runs only
    /// after the confirmation dialog, because a delete can't be undone.
    let onDelete: () -> Void
    /// Closes the sheet without saving.
    let onCancel: () -> Void
    /// The trigger as stored when the sheet opened, so the delete dialog names
    /// the command being removed even after the draft's trigger is edited.
    private let savedTrigger: String
    /// Presents the delete confirmation.
    @State private var showDeleteConfirm = false

    /// Seeds `draft` from `command`; the rest are stored as given.
    init(
        command: CustomCommand,
        isNew: Bool,
        store: CustomCommandStore,
        onSave: @escaping (CustomCommand) -> Void,
        onDelete: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        _draft = State(initialValue: command)
        self.savedTrigger = command.normalizedTrigger
        self.isNew = isNew
        self.store = store
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
    }

    /// First problem with the draft, or `nil` when it can be saved.
    private var issue: CustomCommandIssue? { store.validationIssue(for: draft) }
    /// Enables Save.
    private var isValid: Bool { issue == nil }

    /// Counted in Unicode scalars to match the Save gate and the send-time
    /// truncation, so the counter never reads under the limit for a reply
    /// that would be cut.
    private var replyLength: Int { draft.response.unicodeScalars.count }
    /// Turns the counter to the error color.
    private var replyOverLimit: Bool { replyLength > AppConstants.Twitch.maxMessageLength }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s5) {
            Text(isNew ? "New Command" : "Edit Command")
                .paneTitle()

            VStack(alignment: .leading, spacing: DSSpace.s2) {
                Text("Trigger").sectionEyebrow()
                TextField("!hug", text: $draft.trigger)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("customCommandTrigger")
                issueMessage(for: .trigger)
            }

            VStack(alignment: .leading, spacing: DSSpace.s2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Reply").sectionEyebrow()
                    Spacer()
                    replyCounter
                }
                TextField("$user gives $touser a big hug!", text: $draft.response, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...5)
                    .accessibilityIdentifier("customCommandResponse")
                issueMessage(for: .reply)
            }

            HStack(spacing: DSSpace.s2) {
                Text("Who can use it").sectionEyebrow()
                Spacer()
                Picker("Permission", selection: $draft.permission) {
                    ForEach(CommandPermission.allCases) { permission in
                        Text(permission.label).tag(permission)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(maxWidth: AppConstants.SettingsUI.inlineFieldMaxWidth)
                .accessibilityIdentifier("customCommandPermission")
            }

            VStack(alignment: .leading, spacing: DSSpace.s1) {
                HStack(spacing: DSSpace.s2) {
                    Text("How it's sent").sectionEyebrow()
                    Spacer()
                    Picker("Delivery", selection: $draft.delivery) {
                        ForEach(ReplyDelivery.allCases) { delivery in
                            Text(delivery.label).tag(delivery)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(maxWidth: AppConstants.SettingsUI.inlineFieldMaxWidth)
                    .accessibilityIdentifier("customCommandDelivery")
                }
                Text(draft.delivery.help)
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: DSSpace.s2) {
                CommandAliasField(
                    aliases: $draft.aliases,
                    accessibilityIdentifier: "customCommandAliases"
                )
                issueMessage(for: .aliases)
            }

            CooldownSliderPair(
                everyone: .init(
                    label: "Everyone",
                    value: $draft.globalCooldown,
                    range: CustomCommand.globalCooldownRange,
                    step: CustomCommand.cooldownStep,
                    accessibilityIdentifier: "customCommand.everyoneCooldown"
                ),
                perPerson: .init(
                    label: "Per person",
                    value: $draft.userCooldown,
                    range: CustomCommand.userCooldownRange,
                    step: CustomCommand.cooldownStep,
                    accessibilityIdentifier: "customCommand.perUserCooldown"
                )
            )

            variableLegend

            Spacer(minLength: 0)

            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) { showDeleteConfirm = true }
                        .accessibilityIdentifier("deleteCustomCommand")
                }
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { onSave(normalized()) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValid)
                    .accessibilityIdentifier("saveCustomCommand")
            }
        }
        .padding(DSSpace.s7)
        .frame(width: 460)
        .frame(minHeight: 580)
        .confirmationDialog(
            "Delete \(savedTrigger.isEmpty ? "this command" : savedTrigger)?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Command", role: .destructive, action: onDelete)
                .accessibilityIdentifier("confirmDeleteCustomCommand")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .onChange(of: draft.trigger) { dirtyFields.insert(.trigger) }
        .onChange(of: draft.aliases) { dirtyFields.insert(.aliases) }
        .onChange(of: draft.response) { dirtyFields.insert(.reply) }
    }

    /// The current issue, rendered under `field` once that field is dirty.
    ///
    /// Guidance for an unfilled field (no trigger yet, no reply yet) reads
    /// neutral and shows straight away; a real mistake waits for the field to
    /// be edited and then uses the error color.
    @ViewBuilder
    private func issueMessage(for field: CustomCommandIssue.Field) -> some View {
        if let issue, issue.field(trigger: draft.normalizedTrigger) == field {
            if issue.isNeutralHint {
                Text(issue.message)
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("customCommandHint.\(field)")
            } else if dirtyFields.contains(field) {
                FieldValidationRow(state: .invalid(issue.message))
                    .accessibilityIdentifier("customCommandError.\(field)")
            }
        }
    }

    /// Live reply length against Twitch's per-message limit.
    private var replyCounter: some View {
        Text("\(replyLength)/\(AppConstants.Twitch.maxMessageLength)")
            .font(.system(size: DSFont.Size.sm))
            .monospacedDigit()
            .foregroundStyle(replyOverLimit ? DSColor.error : Color.secondary)
            .accessibilityLabel(
                "\(replyLength) of \(AppConstants.Twitch.maxMessageLength) characters")
            .accessibilityIdentifier("customCommandReplyCounter")
    }

    /// A short reference of the supported variables. Keep in step with
    /// `CustomCommandRenderer`.
    private var variableLegend: some View {
        VStack(alignment: .leading, spacing: DSSpace.s1) {
            Text("Variables").sectionEyebrow()
            Text("$user · $touser · $args · $1–$9 · $song · $lastsong")
                .font(.system(size: DSFont.Size.sm))
                .foregroundStyle(.secondary)
        }
    }

    /// Store the trigger in its normalized form so the list and matcher agree.
    private func normalized() -> CustomCommand {
        var result = draft
        result.trigger = draft.normalizedTrigger
        return result
    }
}

// MARK: - Preview

#Preview("Custom Commands") {
    let connected = TwitchViewModel()
    connected.channelConnected = true
    return CustomCommandsCard(viewModel: connected)
        .padding()
        .frame(width: 700)
}
