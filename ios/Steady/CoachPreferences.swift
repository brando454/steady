import SwiftUI

struct CoachPreferences: View {
  @AppStorage("coach.goal") private var goal = ""
  @AppStorage("coach.preferences") private var preferences = ""
  @AppStorage("coach.focus") private var data = Data()
  @State private var confirm = false
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Form {
        Section("What you’re working toward") {
          TextField("Your goal", text: $goal, axis: .vertical)
          TextField("Equipment, schedule, foods or coaching style", text: $preferences, axis: .vertical)
          Text("Auto context can share up to 500 characters from each field with Coach. Question only excludes memory and previous chat.").font(.caption)
        }
        Section("Weekly history") {
          if CoachFocus.read(data).isEmpty { Text("Save a focus in your weekly check-in to get started.") }
          ForEach(CoachFocus.read(data), id: \.week) { item in
            VStack(alignment: .leading) {
              Text(item.record)
              Button("Remove", role: .destructive) {
                data = CoachFocus.saving(CoachFocus(week: item.week, action: ""), in: data)
              }
            }
          }
        }
        Section {
          Button("Forget goals and weekly history", role: .destructive) { confirm = true }
        } footer: {
          Text("Saved on this device until sign-out. Up to eight weekly entries are kept. Clear your conversation separately to remove earlier messages.")
        }
      }
      .navigationTitle("Coach memory")
      .toolbar { Button("Done") { dismiss() } }
      .confirmationDialog("Forget saved Coach memory?", isPresented: $confirm) {
        Button("Forget memory", role: .destructive) { data = Data(); goal = ""; preferences = "" }
      }
    }
  }
}

struct FocusPanel: View {
  let week: String
  let suggestion: String
  @AppStorage("coach.focus") private var data = Data()
  @State private var custom = ""
  @State private var editing = false
  private var entries: [CoachFocus] { CoachFocus.read(data) }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let previous = entries.first(where: { $0.week < week }) {
        Text("Week of " + previous.week).font(.caption.bold()).foregroundStyle(Theme.muted)
        Text(previous.action)
        Menu(previous.outcome.isEmpty ? "How did it go?" : previous.outcome) {
          ForEach(["Done","Partly","Didn't happen"], id: \.self) { answer in
            Button(answer) {
              var item = previous
              item.outcome = answer
              data = CoachFocus.saving(item, in: data)
            }
          }
        }
        TextField("What helped or got in the way?", text: Binding(get: { previous.reflection }, set: { value in
          var item = previous
          item.reflection = String(value.prefix(250))
          data = CoachFocus.saving(item, in: data)
        }), axis: .vertical).textFieldStyle(.roundedBorder)
        Divider()
      }
      if !editing, let current = entries.first(where: { $0.week == week }) {
        Label("This week’s focus", systemImage: "bookmark.fill").font(.headline)
        Text(current.action)
        Button("Change focus") {
          custom = current.action
          editing = true
        }
      } else {
        Text("Try this week").font(.headline).foregroundStyle(Theme.accent)
        Text(suggestion)
        TextField("Or write your own focus", text: $custom, axis: .vertical).textFieldStyle(.roundedBorder)
        Button("Save focus for this week") {
          let value = custom.trimmingCharacters(in: .whitespacesAndNewlines)
          data = CoachFocus.saving(CoachFocus(week: week, action: value.isEmpty ? suggestion : String(value.prefix(250))), in: data)
          editing = false
          custom = ""
        }
      }
    }
  }
}
