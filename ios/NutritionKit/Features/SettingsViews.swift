import SwiftUI
import UIKit

struct ConnectedToolsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var revokeID: String?

    var body: some View {
        ScreenColumn {
            ABHeader(
                title: "Connected tools",
                subtitle: "Connect by URL with OAuth, using your abbl invite code, or send a personal access token as a Bearer token."
            )
            ABCard {
                Text("Connect by URL. Sign in with your invite code, or paste a token as a Bearer token.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.mcpURL)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Copy address") {
                    UIPasteboard.general.string = model.mcpURL
                    model.toast("Copied")
                }
                .font(.abblCallout.weight(.medium))
                .foregroundStyle(Color.abblAccent)
                .frame(minHeight: 44)
            }
            if let secret = model.issuedSecret {
                ABCard {
                    Text("Copy this token now. It will not be shown again.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblWarning)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(secret)
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Copy token") {
                        UIPasteboard.general.string = secret
                        model.toast("Copied")
                    }
                    .font(.abblCallout.weight(.medium))
                    .foregroundStyle(Color.abblAccent)
                    .frame(minHeight: 44)
                }
            }
            ABButton(title: "Create access token", primary: true) {
                Task { await model.createAccessToken() }
            }
            if model.connectionsUnavailable {
                Text("Connected tools aren't on the server yet. The address above is the one the app will use when they are.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.accessTokens.isEmpty {
                ABCaption(text: "Tokens")
                ForEach(model.accessTokens) { item in
                    toolRow(name: item.name, created: item.createdAt, used: item.lastUsedAt) {
                        revokeID = item.id
                    }
                }
            }
            if !model.connections.isEmpty {
                ABCaption(text: "Connected apps")
                ForEach(model.connections) { item in
                    toolRow(name: item.name, created: item.createdAt, used: item.lastUsedAt) {
                        revokeID = item.id
                    }
                }
            }
        }
        .task { await model.loadConnections() }
        .confirmationDialog("Revoke this access?", isPresented: Binding(
            get: { revokeID != nil },
            set: { if !$0 { revokeID = nil } }
        ), titleVisibility: .visible) {
            Button("Revoke", role: .destructive) {
                if let id = revokeID {
                    Task { await model.revokeAccessToken(id) }
                }
                revokeID = nil
            }
            Button("Cancel", role: .cancel) { revokeID = nil }
        } message: {
            Text("That token or connected app will stop being able to reach your meals.")
        }
    }

    private func toolRow(name: String, created: Date?, used: Date?, revoke: (() -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.abblCallout)
                .foregroundStyle(Color.abblText)
                .fixedSize(horizontal: false, vertical: true)
            Text("Created \(connectionStamp(created))")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
            Text(used == nil ? "Not used yet" : "Last used \(connectionStamp(used))")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblTertiary)
            if let revoke {
                Button("Revoke", action: revoke)
                    .font(.abblCallout.weight(.medium))
                    .foregroundStyle(Color.abblWarning)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct DeletedMealsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScreenColumn {
            ABHeader(
                title: "Recently deleted",
                subtitle: "Meals stay here for 30 days. Restore puts one back on its day."
            )
            if model.deletedUnavailable {
                Text("Recently deleted isn't on the server yet.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.deletedMeals.isEmpty {
                Text("Nothing deleted in the last 30 days.")
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.deletedMeals) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.meal.title)
                            .font(.abblCallout)
                            .foregroundStyle(Color.abblText)
                            .fixedSize(horizontal: false, vertical: true)
                        ViaAITag(origin: item.meal.origin)
                        Text("\(dayStamp(item.meal.date)) · \(formatInt(item.meal.totals.kcal)) kcal · Fi \(fiberTotalText(item.meal.totals))")
                            .font(.abblFootnote)
                            .foregroundStyle(Color.abblSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let note = item.meal.note, !note.isEmpty {
                            Text(note)
                                .font(.abblFootnote)
                                .foregroundStyle(Color.abblTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("\(deletedPhrase(item.deletedAt)) · \(daysUntilPurge(item.deletedAt))")
                            .font(.abblFootnote)
                            .foregroundStyle(Color.abblTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Restore") {
                            Task { await model.restoreDeletedMeal(item.id) }
                        }
                        .font(.abblCallout.weight(.medium))
                        .foregroundStyle(Color.abblAccent)
                        .frame(minHeight: 44)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .task { await model.loadDeletedMeals() }
    }
}

struct ViaAITag: View {
    var origin: MealOrigin

    var body: some View {
        if origin.viaAI {
            Text("via AI")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblTertiary)
                .accessibilityLabel(origin.client.map { "via AI, \($0)" } ?? "via AI")
        }
    }
}

func connectionStamp(_ date: Date?) -> String {
    guard let date else { return "unknown" }
    return date.formatted(date: .abbreviated, time: .shortened)
}

func fiberTotalText(_ total: NutrientTotal) -> String {
    if total.fiberUnknown && (total.fiberG == nil || total.fiberG == 0) { return "—" }
    if let fiber = total.fiberG { return formatGrams(fiber) }
    return "fiber not known"
}

func deletedPhrase(_ date: Date?) -> String {
    guard let date else { return "Deleted" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full
    return "Deleted \(formatter.localizedString(for: date, relativeTo: Date()))"
}

func daysUntilPurge(_ date: Date?) -> String {
    guard let date else { return "30 days left" }
    let purge = Calendar.current.date(byAdding: .day, value: 30, to: date) ?? date
    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: purge)).day ?? 0
    if days <= 0 { return "Last day before it is removed" }
    if days == 1 { return "1 day left" }
    return "\(days) days left"
}
