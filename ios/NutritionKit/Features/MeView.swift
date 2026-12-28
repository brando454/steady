import SwiftUI
import UIKit

private struct TargetSteppersKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Snapshot-only. The Me screen starts read-only; this shows the steppers.
    var abblTargetSteppers: Bool {
        get { self[TargetSteppersKey.self] }
        set { self[TargetSteppersKey.self] = newValue }
    }
}

struct MeView: View {
    @Environment(\.abblTargetSteppers) private var previewSteppers
    @EnvironmentObject private var model: AppModel
    @State private var inviting = false
    @State private var inviteName = ""
    @State private var inviteEmail = ""
    @State private var removing: FamilyUser?
    @State private var editingPortion: QuickAddItem?
    @State private var removingPortion: QuickAddItem?
    @State private var editingTargets = false
    @State private var saveTargets: Task<Void, Never>?

    private var showingSteppers: Bool { editingTargets || previewSteppers }

    var body: some View {
        TrackedScroll(tab: .me, scrollTo: model.highlightFamily ? "family" : nil) {
            ABHeader(title: "Me", subtitle: "abbl · targets and preferences.")
            HStack(alignment: .center, spacing: 8) {
                ABCaption(text: "Daily targets")
                Spacer(minLength: 8)
                Button(showingSteppers ? "Done" : "Edit") {
                    if showingSteppers { closeTargets() } else { editingTargets = true }
                }
                .font(.abblCallout.weight(.medium))
                .foregroundStyle(Color.abblAccent)
                .frame(minWidth: 44, minHeight: 44)
                .buttonStyle(.plain)
            }
            TargetEditor(targets: $model.targets, editing: showingSteppers)
                .onChange(of: model.targets) { _, _ in
                    guard showingSteppers else { return }
                    saveTargets?.cancel()
                    saveTargets = Task {
                        try? await Task.sleep(nanoseconds: 700_000_000)
                        if !Task.isCancelled { await model.commitTargets(announce: false) }
                    }
                }
            ABChip(title: "Redo setup", small: true) { model.mePath.append(MeRoute.onboard) }
            if model.user?.admin == true {
                ABCaption(text: "Loop")
                ABCard {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Send carbs to Loop").font(.abblCallout)
                            Text("After you log a meal, tap Send to Loop to open Loop with the carbs filled in. You confirm and bolus in Loop.")
                                .font(.abblFootnote)
                                .foregroundStyle(Color.abblTertiary)
                        }
                        Spacer()
                        ABSwitch(isOn: Binding(
                            get: { model.loopEnabled },
                            set: { model.setLoop($0) }
                        ))
                    }
                    .accessibilityElement(children: .combine)
                    if model.loopEnabled {
                        HStack(alignment: .center, spacing: 10) {
                            Text("Open Loop automatically")
                                .font(.abblCallout)
                            Spacer()
                            ABSwitch(isOn: Binding(
                                get: { model.loopAuto },
                                set: { model.setLoopAuto($0) }
                            ))
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text("Edits and deletes here do not change Loop. Fix those in Loop.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblTertiary)
                }
            }
            ABCaption(text: "Preferences")
            ABCard {
                Text("Default unit for ingredients").font(.abblCallout)
                ChipFlow(
                    titles: FoodUnit.preferences.map { ($0.rawValue, $0.label) },
                    selected: model.preferredUnit.rawValue
                ) { raw in
                    if let unit = FoodUnit(rawValue: raw) { model.setUnit(unit) }
                }
                Text("Grams, ounces, cups, tbsp, tsp, and pieces. Every row has its own unit menu too.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblTertiary)
                Text("Body measurements").font(.abblCallout)
                ChipFlow(
                    titles: BodyMeasure.allCases.map { ($0.rawValue, $0.title) },
                    selected: model.bodyMeasure.rawValue
                ) { raw in
                    if let measure = BodyMeasure(rawValue: raw) { model.setBodyMeasure(measure) }
                }
                Text("US uses feet, inches, and pounds. Metric uses centimeters and kilograms.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblTertiary)
                Text("Appearance").font(.abblCallout)
                ChipFlow(
                    titles: Appearance.allCases.map { ($0.rawValue, $0.title) },
                    selected: model.appearance.rawValue
                ) { raw in
                    if let appearance = Appearance(rawValue: raw) { model.setAppearance(appearance) }
                }
            }
            quickAddSection
            if model.user?.admin == true {
                family.id("family")
            }
            ABCaption(text: "Settings")
            ABCard {
                settingsRow("Connected tools", "MCP address, access tokens, and revoke.") {
                    model.mePath.append(MeRoute.connectedTools)
                }
                settingsRow("Recently deleted", "Restore a meal from the last 30 days.") {
                    model.mePath.append(MeRoute.deletedMeals)
                }
            }
            ABCaption(text: "Account")
            ABCard {
                HStack {
                    Text(model.user?.name ?? "Signed out").font(.abblCallout)
                    Spacer()
                    Text(model.user?.admin == true ? "Admin" : "Signed in")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblTertiary)
                }
                if let email = model.user?.email {
                    Text(email).font(.abblFootnote).foregroundStyle(Color.abblTertiary)
                }
                Text("Signs in with an invite code. A separate account on Steady's backend.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                ABButton(title: "Sign out") { Task { await model.signOut() } }
            }
        }
        .task {
            await model.refreshQuickAdds()
            if model.user?.admin == true { await model.loadFamily() }
        }
        .onChange(of: model.tab) { _, tab in
            if tab != .me { closeTargets() }
        }
        .onChange(of: model.mePath.count) { _, count in
            if count > 0 { closeTargets() }
        }
        .onDisappear { closeTargets() }
    }

    private func settingsRow(_ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.abblCallout).foregroundStyle(Color.abblText)
                    Text(subtitle).font(.abblFootnote).foregroundStyle(Color.abblSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.abblFootnote).foregroundStyle(Color.abblTertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Saves the current targets and returns to the read-only rows.
    private func closeTargets() {
        guard editingTargets else { return }
        editingTargets = false
        saveTargets?.cancel()
        Task { await model.commitTargets(announce: false) }
    }

    private var quickAddSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ABCaption(text: "Quick add")
            ABCard {
                if model.quickAddLibrary.isEmpty {
                    Text("Foods and recipes you log will show up here. Pin one to keep it at the front of Today, or hide it from that row.")
                        .font(.abblSubheadline)
                        .foregroundStyle(Color.abblSecondary)
                } else {
                    ForEach(model.quickAddLibrary) { item in
                        quickAddEntry(item)
                    }
                    Text("Pins keep their exact amounts. Save a portion to give it a name and a preferred meal. Hide takes it off Today.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblTertiary)
                }
            }
        }
        .sheet(item: $editingPortion) { item in
            QuickAddPortionView(item: item, slot: item.preferredSlot ?? .current())
        }
        .alert(item: $removingPortion) { item in
            Alert(
                title: Text("Remove \(item.name) from Quick add?"),
                message: Text("Meals you’ve already logged will stay the same."),
                primaryButton: .destructive(Text("Remove")) { model.setQuickAddPinned(item, pinned: false) },
                secondaryButton: .cancel()
            )
        }
    }

    private func quickAddEntry(_ item: QuickAddItem) -> some View {
        let edit = item.isSavedPortion ? "Edit portion" : "Save portion"
        let visibility = item.hidden ? "Show" : "Hide"
        let pin = item.pinned ? "Unpin" : "Pin"
        return VStack(alignment: .leading, spacing: 4) {
            Text(item.name).font(.abblCallout).foregroundStyle(Color.abblText)
            Text(item.libraryDetail).font(.abblFootnote).foregroundStyle(Color.abblSecondary)
            FlowLayout(spacing: 6) {
                ABChip(title: edit, small: true) { editingPortion = item }
                    .accessibilityLabel("\(edit) for \(item.name)")
                if item.isSavedPortion {
                    ABChip(title: "Remove", small: true) { removingPortion = item }
                        .accessibilityLabel("Remove saved portion \(item.name)")
                } else {
                    ABChip(title: pin, small: true) { model.setQuickAddPinned(item, pinned: !item.pinned) }
                        .accessibilityLabel("\(pin) \(item.name)")
                }
                ABChip(title: visibility, small: true) { model.setQuickAddHidden(item, hidden: !item.hidden) }
                    .accessibilityLabel("\(visibility) \(item.name) on Today")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var family: some View {
        VStack(alignment: .leading, spacing: 8) {
            ABCaption(text: "Family · admin only")
            if let fresh = model.freshCode {
                codeCard(fresh)
            }
            ABCard {
                ABCaption(text: "People")
                ForEach(model.familyUsers) { person in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.name).font(.abblCallout)
                                if let email = person.email {
                                    Text(email).font(.abblFootnote).foregroundStyle(Color.abblTertiary)
                                }
                            }
                            Spacer()
                            statusPill(person.disabled ? "Off" : (person.admin ? "Admin" : "Joined"), on: !person.disabled)
                            if person.id != model.user?.id && !person.disabled {
                                Menu {
                                    Button("New code for new phone") { Task { await model.newPhoneCode(for: person) } }
                                    Button("Remove", role: .destructive) { removing = person }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.abblBody)
                                        .foregroundStyle(Color.abblText)
                                        .frame(width: 44, height: 44)
                                }
                                .accessibilityLabel("Actions for \(person.name)")
                            }
                        }
                    }
                }
                if model.familyUsers.isEmpty {
                    Text("No one else yet.").font(.abblSubheadline).foregroundStyle(Color.abblSecondary)
                }
                ABCaption(text: "Invites")
                ForEach(model.invites) { invite in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(invite.name).font(.abblCallout)
                            if let email = invite.email {
                                Text(email).font(.abblFootnote).foregroundStyle(Color.abblTertiary)
                            }
                        }
                        Spacer()
                        statusPill(invite.status.capitalized, on: invite.status == "pending" || invite.status == "used")
                        if invite.status == "pending" {
                            Button("Revoke") { Task { await model.revoke(invite) } }
                                .font(.abblFootnote.weight(.medium))
                                .frame(minWidth: 44, minHeight: 44)
                                .buttonStyle(.plain)
                        }
                    }
                }
                if model.invites.isEmpty {
                    Text("No invites yet.").font(.abblSubheadline).foregroundStyle(Color.abblSecondary)
                }
                if let removing {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Remove \(removing.name)?")
                            .font(.abblCallout)
                        Text("They lose access to abbl right away. Their logs and recipes stay.")
                            .font(.abblFootnote)
                            .foregroundStyle(Color.abblSecondary)
                        ABButton(title: "Remove from family", primary: true) {
                            let person = removing
                            self.removing = nil
                            Task { await model.remove(person) }
                        }
                        ABButton(title: "Cancel") { self.removing = nil }
                    }
                    .padding(14)
                    .background(Color.abblBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.abblBorder))
                }
                Text("Only the admin sees this list. Each person has their own logs, targets, and Health. A code is shown once and works for 7 days.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                if !inviting {
                    ABButton(title: "Invite someone", primary: true) { inviting = true }
                } else {
                    TextField("Name", text: $inviteName)
                        .textContentType(.name)
                        .font(.abblCallout)
                        .padding(12)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                    TextField("Email, optional", text: $inviteEmail)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.abblCallout)
                        .padding(12)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                    ABButton(title: "Create invite code", primary: true) {
                        Task {
                            if await model.createInvite(name: inviteName, email: inviteEmail) {
                                inviteName = ""
                                inviteEmail = ""
                                inviting = false
                            }
                        }
                    }
                    ABButton(title: "Cancel") { inviting = false }
                }
            }
        }
    }

    private func codeCard(_ fresh: IssuedInvite) -> some View {
        ABCard {
            ABCaption(text: "Code for \(fresh.invite.name)")
            Text(formatInviteCode(fresh.code))
                .font(.abblTitle.weight(.light))
                .monospacedDigit()
                .foregroundStyle(Color.abblText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Shown only once. It works for 7 days, then it expires. abbl does not store the code.")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
            HStack(spacing: 8) {
                Button("Copy") {
                    UIPasteboard.general.string = fresh.code
                    model.toast("Copied")
                }
                .buttonStyle(.plain)
                .font(.abblSubheadline.weight(.medium))
                .foregroundStyle(Color.abblDeep)
                .frame(minWidth: 44, minHeight: 44)
                ShareLink(item: "Your abbl code is \(fresh.code). It works once, for 7 days.") {
                    Text("Share")
                        .font(.abblSubheadline.weight(.medium))
                        .foregroundStyle(Color.abblDeep)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            ABButton(title: "Done") { model.freshCode = nil }
        }
    }

    private func statusPill(_ title: String, on: Bool) -> some View {
        Text(title)
            .font(.abblFootnote)
            .foregroundStyle(on ? Color.abblDeep : Color.abblSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(on ? Color.abblAccentSoft : Color.abblTrack, in: Capsule())
    }

}
