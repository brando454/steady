import SwiftUI

struct WeekGoalRow: View {
  var goal: WeekGoal
  var showEarlier: () -> Void

  var body: some View {
    Button(action: showEarlier) {
      VStack(alignment: .leading, spacing: 8) {
        Text("This week: \(goal.done) of \(goal.target)")
          .font(.system(size: 15))
          .foregroundStyle(Theme.text)
        HStack(spacing: 8) {
          ForEach(0..<max(goal.target, 1), id: \.self) { index in
            Circle()
              .fill(index < min(goal.done, goal.target) ? Theme.accent : Theme.line)
              .frame(width: 10, height: 10)
          }
        }
        if goal.hit {
          Text("That's the week.")
            .font(.system(size: 13))
            .foregroundStyle(Theme.muted)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.plain)
    .padding(.bottom, 8)
  }
}

struct EarlierWeeksSheet: View {
  var weeks: [WeekGoalWeek]
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScreenStack {
        Text("Earlier weeks")
          .font(.system(size: 22, weight: .semibold))
        ForEach(weeks) { week in
          HStack {
            Text(week.weekStart).font(.system(size: 15))
            Spacer()
            Text("\(week.done) of \(week.target)")
              .font(.system(size: 14))
              .foregroundStyle(Theme.muted)
          }
          .padding(.vertical, 8)
        }
      }
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }
    .presentationDetents([.medium, .large])
  }
}

struct DeloadNote: View {
  var deload: DeloadStatus
  @EnvironmentObject private var model: AppModel

  var body: some View {
    if deload.active || deload.suggestion != nil {
      Card {
        if let banner = deload.banner, !banner.isEmpty {
          Text(banner).font(.system(size: 15))
        }
        if deload.active {
          Button("Postpone") { model.postponeDeload() }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
        }
        if deload.suggestion != nil {
          Text("A few sessions felt like hurting. Start the lighter week this week?")
            .font(.system(size: 15))
          HStack(spacing: 20) {
            Button("Start it") { model.pullDeload() }
              .font(.system(size: 15, weight: .semibold))
            Button("Not now") { model.dismissDeload() }
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(Theme.muted)
          }
        }
      }
    }
  }
}

struct MachineSettingsSheet: View {
  var exerciseId: String
  var name: String
  var current: MachineSetup?
  var onSaved: () -> Void
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var seat = ""
  @State private var pad = ""
  @State private var handle = ""
  @State private var pin = ""
  @State private var note = ""

  var body: some View {
    NavigationStack {
      ScreenStack {
        Text(name).font(.system(size: 22, weight: .semibold))
        field("Seat", text: $seat)
        field("Pad", text: $pad)
        field("Handle", text: $handle)
        field("Pin", text: $pin)
        field("Note", text: $note)
        PrimaryButton(title: "Save") {
          model.saveMachine(exerciseId: exerciseId, seat: seat, pad: pad, handle: handle, pin: pin, note: note)
          onSaved()
          dismiss()
        }
      }
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }
    .presentationDetents([.medium, .large])
    .onAppear {
      seat = current?.seat ?? ""
      pad = current?.pad ?? ""
      handle = current?.handle ?? ""
      pin = current?.pin ?? ""
      note = current?.note ?? ""
    }
  }

  private func field(_ title: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.system(size: 13)).foregroundStyle(Theme.muted)
      TextField(title, text: text)
        .font(.system(size: 17))
        .padding(12)
        .background(Theme.fill)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
  }
}

struct BackTrendSheet: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var trend: BackTrend?
  @State private var picked: BackSession?

  var body: some View {
    NavigationStack {
      ScreenStack {
        Text("Back feel")
          .font(.system(size: 22, weight: .semibold))
        Text("Usual, tight, or hurting on each workout.")
          .font(.system(size: 15))
          .foregroundStyle(Theme.muted)
        if let trend {
          ForEach(trend.weeks) { week in
            HStack(spacing: 12) {
              Text(String(week.weekStart.dropFirst(5)))
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .frame(width: 54, alignment: .leading)
              if week.sessions.isEmpty {
                Text("—").foregroundStyle(Theme.muted)
              }
              ForEach(week.sessions) { session in
                Button { picked = session } label: {
                  Circle().fill(feelColor(session.feel)).frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(session.date) \(session.feel)")
              }
              Spacer()
            }
            .padding(.vertical, 6)
          }
          if let picked {
            VStack(alignment: .leading, spacing: 8) {
              Text("\(picked.date) \(picked.name)").font(.system(size: 15, weight: .semibold))
              ForEach(Array(picked.exercises.enumerated()), id: \.offset) { _, exercise in
                Text("\(exercise.name) · \(exercise.loggedSets) logged")
                  .font(.system(size: 14))
              }
              if let previous = picked.previous {
                Text("Before that, \(previous.date) \(previous.name) (\(previous.feel))")
                  .font(.system(size: 13))
                  .foregroundStyle(Theme.muted)
                  .padding(.top, 8)
                ForEach(Array(previous.exercises.enumerated()), id: \.offset) { _, exercise in
                  Text("\(exercise.name) · \(exercise.loggedSets) logged")
                    .font(.system(size: 14))
                }
              }
            }
            .padding(.top, 12)
          }
          ShareLink(item: trend.text) {
            Text("Share").font(.system(size: 15, weight: .semibold))
          }
        } else {
          Text("Loading…").foregroundStyle(Theme.muted)
        }
      }
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }
    .presentationDetents([.medium, .large])
    .task { trend = try? await model.api.backTrend() }
  }

  private func feelColor(_ feel: String) -> Color {
    if feel == "hurting" { return Theme.danger }
    if feel == "tight" { return Theme.warn }
    return Theme.muted
  }
}
