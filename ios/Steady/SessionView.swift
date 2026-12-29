import SwiftUI
import UIKit

struct SessionView: View {
  @EnvironmentObject private var model: AppModel
  var sessionId: String
  @State private var swapExercise: SessionExercise?
  @State private var confirmDiscard = false
  @State private var showMuscles = false
  @State private var showBack = false
  @State private var backAfterMuscles = false
  @State private var settingsExercise: SessionExercise?
  @AppStorage("session.focus") private var focus = true
  @State private var entry: EntryTarget?
  @State private var order: [String] = []
  @State private var recap = false
  @State private var showingOrder = false

  var body: some View {
    ScrollViewReader { proxy in
      ScreenStack {
        QuietButton(title: "This week") { model.workoutPath = NavigationPath() }
        if let session = model.session, session.id == sessionId || model.session?.isLocal == true && sessionId.hasPrefix("local-") || model.session?.id == sessionId {
          header(session)
          if session.completedAt != nil {
            if let summary = session.glucose {
              Card { WorkoutGlucoseSummary(summary: summary) }
            }
          } else {
            glucoseCard(session)
          }
          if session.completedAt != nil { BannerText(text: model.banner) }
          workout(session)
          if let ex = session.exercises.first(where: { $0.id == model.workingExerciseId }) {
            AskCoach(prompt: "Review my logged sets for " + ex.name + ". What should I consider next?")
          }
          if session.completedAt == nil {
            Button("Discard workout") { confirmDiscard = true }
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(Theme.danger)
              .frame(minHeight: 44)
          }
        } else {
          Text("Loading the workout…").foregroundStyle(Theme.muted)
        }
      }
      .onAppear {
        order = UserDefaults.standard.stringArray(forKey: "order." + sessionId) ?? []
        model.openSession(sessionId)
        if let anchor = model.scrollAnchor[sessionId] {
          DispatchQueue.main.async {
            proxy.scrollTo(anchor, anchor: .center)
          }
        }
      }
      .onChange(of: model.pendingScroll) { _, anchor in
        guard let anchor else { return }
        proxy.scrollTo(anchor, anchor: .center)
        model.pendingScroll = nil
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) { dock }
    .disabled(model.logInFlight)
    .sheet(item: $entry) { target in
      WorkoutPad(target: target, draft: SetDraft(set: target.row, exercise: target.exercise),
                 field: target.field, save: { draft in
        if target.warmup {
          let key = "warm." + target.exercise.id
          let old = UserDefaults.standard.string(forKey: key) ?? ""
          UserDefaults.standard.set(old + (old.isEmpty ? "" : " · ") + draft.weight + " × " + draft.reps, forKey: key)
        } else if target.row.loggedAt != nil {
          model.correct([target.row], edit: draft)
        } else {
          model.changeDraft(setId: target.id, draft)
        }
      }, undo: target.row.loggedAt == nil ? nil : { model.correct([target.row]) })
    }
    .sheet(isPresented: $recap) {
      if let session = model.session {
        NavigationStack {
          ScrollView { SessionTotals(session: session, recap: true).padding() }
            .navigationTitle("Workout recap")
            .toolbar { Button("Keep training") { recap = false } }
            .safeAreaInset(edge: .bottom) {
              PrimaryButton(title: "Finish workout") { recap = false; model.finishWorkout() }.padding()
            }
        }
      }
    }
    .sheet(item: $swapExercise) { exercise in
      SwapSheet(exercise: exercise) { swapExercise = nil }
    }
    .sheet(isPresented: $showMuscles, onDismiss: {
      if backAfterMuscles {
        backAfterMuscles = false
        showBack = true
      }
    }) {
      MuscleWeekSheet(sessionId: sessionId) { backAfterMuscles = true }
    }
    .sheet(isPresented: $showBack) {
      BackTrendSheet()
    }
    .sheet(item: $settingsExercise) { exercise in
      MachineSettingsSheet(exerciseId: exercise.exerciseId, name: exercise.name, current: exercise.machine) {}
    }
    .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
      Button("Discard", role: .destructive) { model.discardWorkout() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Logged sets in it will be removed.")
    }
    .toolbar(.hidden, for: .navigationBar)
  }

  @ViewBuilder private func header(_ session: WorkoutSession) -> some View {
    Text(session.name).font(.system(size: 22, weight: .semibold)).padding(.bottom, 4)
    if session.completedAt == nil {
      Picker("Where", selection: Binding(
        get: { session.place == "home" ? "home" : "gym" },
        set: { model.setPlace(session.id, $0) }
      )) {
        Text("Gym").tag("gym")
        Text("Home").tag("home")
      }
      .pickerStyle(.segmented)
      Text(session.place == "home" ? "KB, 12s, and bands" : "As programmed")
        .font(.system(size: 13))
        .foregroundStyle(Theme.muted)
      Picker("Back", selection: Binding(
        get: { session.backFeel ?? (session.backHurting == true ? "hurting" : "ok") },
        set: { model.setBack(session.id, feel: $0) }
      )) {
        Text("Usual").tag("ok")
        Text("Tight").tag("tight")
        Text("Hurting").tag("hurting")
      }
      .pickerStyle(.segmented)
      if (session.backFeel ?? (session.backHurting == true ? "hurting" : "ok")) == "tight" {
        Text("One less set on the heavier lifts, and a gentler swap where it matters.")
          .font(.system(size: 13))
          .foregroundStyle(Theme.muted)
      } else if session.backFeel == "hurting" || session.backHurting == true {
        Text("The gentler version. No extra weight today.")
          .font(.system(size: 13))
          .foregroundStyle(Theme.muted)
      }
      Button { showMuscles = true } label: {
        Text("Muscles")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(Theme.accent)
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      }
      .buttonStyle(.plain)
    }
    if let note = session.rampNote, !note.isEmpty {
      Text(note).font(.system(size: 13)).foregroundStyle(Theme.warn)
    }
  }

  @ViewBuilder private func glucoseCard(_ session: WorkoutSession) -> some View {
    if let glucose = model.glucose, glucose.shows, let mgdl = glucose.mgdl {
      let low = mgdl < 120
      let high = mgdl > 180
      let cardioLeft = session.exercises.contains { $0.isCardio && $0.sets.allSatisfy { $0.loggedAt == nil } }
      Card {
        HStack {
          Text("\(Int(mgdl.rounded()))")
            .font(.system(size: 22, weight: .light))
            .foregroundStyle(low ? Theme.warn : (high ? Theme.danger : Theme.text))
          Text(glucose.arrow ?? "")
            .font(.system(size: 18, weight: .light))
          Spacer()
          Text(glucose.label ?? "")
            .font(.system(size: 12))
            .foregroundStyle(Theme.muted)
        }
        if low && cardioLeft {
          Text("Under 120 with cardio ahead, grab a quick snack")
            .font(.system(size: 13))
            .foregroundStyle(Theme.warn)
        }
      }
    }
  }

  private func supersetCard(_ session: WorkoutSession, _ title: String, _ members: [SessionExercise]) -> some View {
    if members.allSatisfy({ $0.skipped == true }), let first = members.first {
      return AnyView(skippedRow(session, title: title) { model.unskipExercise(id: first.id, pair: true) })
    }
    let indexes = Array(Set(members.flatMap { $0.sets.map(\.setIndex) })).sorted()
    guard let lead = members.first else { return AnyView(EmptyView()) }
    let active = members.contains { working($0) }
    return AnyView(Card {
      HStack {
        Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
        Spacer()
        if session.completedAt == nil {
          Button("Skip pair") { model.skipExercise(id: lead.id, pair: true) }
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(Theme.muted)
        }
      }
      ForEach(members) { exercise in
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .top) {
            Button {
              model.remember(key: session.id, anchor: exercise.id)
              model.workoutPath.append(WorkoutRoute.exercise(exercise.exerciseId))
            } label: {
              Text(exercise.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
            }
            .buttonStyle(.plain)
            Spacer()
            if session.completedAt == nil && exercise.skipped != true {
              HStack(spacing: 12) {
                Button("Skip") { model.skipExercise(id: exercise.id, pair: false) }
                  .font(.system(size: 13, weight: .regular))
                  .foregroundStyle(Theme.muted)
                Button("Swap") {
                  model.remember(key: session.id, anchor: exercise.id)
                  swapExercise = exercise
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
              }
            } else if session.completedAt == nil && exercise.skipped == true {
              Button("Undo") { model.unskipExercise(id: exercise.id, pair: false) }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
            }
          }
          Text(exercise.skipped == true ? "Skipped" : "Last time: \(exercise.lastTime). PR \(exercise.prLine)")
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(Theme.muted)
          if exercise.skipped != true {
            Button { settingsExercise = exercise } label: {
              Text(exercise.machine?.line ?? "Add machine settings")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            }
            .buttonStyle(.plain)
          }
        }
        .id(exercise.id)
        if exercise.skipped != true { options(exercise, session) }
        if let hint = exercise.hint, session.completedAt == nil {
          ExerciseHintRow(sessionId: session.id, exerciseId: exercise.id, hint: hint)
        }
      }
      ForEach(indexes, id: \.self) { index in
        let round = members.compactMap { exercise -> (SessionExercise, WorkoutSet)? in
          guard let set = exercise.sets.first(where: { $0.setIndex == index }) else { return nil }
          return (exercise, set)
        }
        let current = round.contains { model.currentSetId == $0.1.id && $0.1.loggedAt == nil }
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 8) {
            Text(round.allSatisfy { $0.1.loggedAt != nil } ? "Set \(index) done" : "Set \(index)")
              .font(.system(size: 13, weight: current ? .semibold : .regular))
              .foregroundStyle(Theme.text)
            if current {
              Text("Up next").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            if round.contains(where: { model.freshPr.contains($0.1.id) }) {
              Text("New PR").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ok)
            } else if round.contains(where: { $0.1.isPr }) {
              Text("PR").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ok)
            }
          }
          ForEach(round.map { RoundMove(exercise: $0.0, set: $0.1) }) { item in
            if item.exercise.skipped == true || item.set.skipped == true {
              HStack {
                Text(item.exercise.name)
                  .font(.system(size: 14, weight: .regular))
                  .strikethrough()
                  .foregroundStyle(Theme.muted)
                Text("Skipped").font(.system(size: 12, weight: .regular)).foregroundStyle(Theme.muted)
                Spacer()
                if session.completedAt == nil && item.exercise.skipped != true {
                  Button("Undo") { model.unskipSet(id: item.set.id) }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                }
              }
            } else {
              VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                  Text(item.exercise.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                  if item.set.migrated == true {
                    Text("Migrated").font(.system(size: 11, weight: .regular)).foregroundStyle(Theme.muted)
                  }
                  if model.freshPr.contains(item.set.id) {
                    Text("New PR").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ok)
                  } else if item.set.isPr {
                    Text("PR").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ok)
                  }
                }
                movementSteppers(session, item.exercise, item.set)
                rowTools(session, item.exercise, item.set)
              }
              .contextMenu {
                if session.completedAt == nil && item.set.loggedAt == nil {
                  Button("Skip") { model.skipSet(id: item.set.id) }
                }
              }
            }
          }
        }
        .padding(10)
        .background(current ? Theme.accentSoft : Theme.bg)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(current ? Theme.accent.opacity(0.45) : Color.clear, lineWidth: 1)
        )
      }
      if session.completedAt == nil, let first = members.first {
        HStack {
          Button("Remove set") { model.removeLastSet(exerciseId: first.id) }
          Spacer()
          Button("Add set") { model.addSet(exerciseId: first.id) }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.accent)
      }
    }
    .overlay(workingStroke(active)))
  }

  @ViewBuilder private func movementSteppers(_ session: WorkoutSession, _ exercise: SessionExercise, _ set: WorkoutSet) -> some View {
    let locked = set.loggedAt != nil || session.completedAt != nil
    HStack(spacing: 8) {
      stepper(
        label: "\(exercise.name) weight",
        field: .weight(set.id),
        text: model.drafts[set.id]?.weight ?? "",
        minus: { model.step(setId: set.id, weight: -1) },
        plus: { model.step(setId: set.id, weight: 1) }
      )
      stepper(
        label: exercise.measure == "meters" ? "\(exercise.name) meters" : "\(exercise.name) reps",
        field: .reps(set.id),
        text: model.drafts[set.id]?.reps ?? "",
        minus: { model.step(setId: set.id, reps: -1) },
        plus: { model.step(setId: set.id, reps: 1) }
      )
    }
    .disabled(locked)
    .opacity(locked ? 0.72 : 1)
  }

  private func exerciseCard(_ session: WorkoutSession, _ exercise: SessionExercise) -> some View {
    if exercise.skipped == true {
      return AnyView(skippedRow(session, title: exercise.name) { model.unskipExercise(id: exercise.id, pair: false) })
    }
    let active = working(exercise)
    return AnyView(Card {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Button {
            model.remember(key: session.id, anchor: exercise.id)
            model.workoutPath.append(WorkoutRoute.exercise(exercise.exerciseId))
          } label: {
            Text(exercise.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
          }
          .buttonStyle(.plain)
          Text(exercise.isCardio ? exercise.repsLabel : "Last time: \(exercise.lastTime). PR \(exercise.prLine)")
            .font(.system(size: 13))
            .foregroundStyle(Theme.muted)
          Button {
            settingsExercise = exercise
          } label: {
            Text(exercise.machine?.line ?? "Add machine settings")
              .font(.system(size: 13))
              .foregroundStyle(Theme.muted)
          }
          .buttonStyle(.plain)
          if let hint = exercise.hint, session.completedAt == nil {
            ExerciseHintRow(sessionId: session.id, exerciseId: exercise.id, hint: hint)
          }
        }
        Spacer()
        if session.completedAt == nil {
          HStack(spacing: 12) {
            Button("Skip") { model.skipExercise(id: exercise.id, pair: false) }
              .font(.system(size: 13, weight: .regular))
              .foregroundStyle(Theme.muted)
            if !exercise.isCardio {
              Button("Swap") {
                model.remember(key: session.id, anchor: exercise.id)
                swapExercise = exercise
              }
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(Theme.accent)
            }
          }
        }
      }
      if let notes = exercise.notes, !notes.isEmpty {
        Text(notes).font(.system(size: 13)).foregroundStyle(Theme.muted)
      }
      if !exercise.isCardio { options(exercise, session) }
      ForEach(exercise.sets) { set in
        setRow(session, exercise, set)
      }
      if session.quick == true && session.completedAt == nil {
        Button("Log all sets · " + exercise.name) { model.logAllSets(exercise.id) }
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(Theme.accent)
      }
      if session.completedAt == nil {
        HStack {
          Button("Remove set") { model.removeLastSet(exerciseId: exercise.id) }
          Spacer()
          Button("Add set") { model.addSet(exerciseId: exercise.id) }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.accent)
      }
    }
    .overlay(workingStroke(active)))
  }

  private func working(_ exercise: SessionExercise) -> Bool {
    if model.workingExerciseId == exercise.id { return true }
    if let id = model.currentSetId, exercise.sets.contains(where: { $0.id == id }) { return true }
    return false
  }

  private func workingStroke(_ active: Bool) -> some View {
    RoundedRectangle(cornerRadius: 18, style: .continuous)
      .stroke(active ? Theme.accent.opacity(0.55) : Color.clear, lineWidth: 1.5)
  }

  private func skippedRow(_ session: WorkoutSession, title: String, undo: @escaping () -> Void) -> some View {
    Card {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.system(size: 15, weight: .regular)).strikethrough().foregroundStyle(Theme.muted)
          Text("Skipped").font(.system(size: 13, weight: .regular)).foregroundStyle(Theme.muted)
        }
        Spacer()
        if session.completedAt == nil {
          Button("Undo", action: undo)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.accent)
        }
      }
    }
  }

  private func setRow(_ session: WorkoutSession, _ exercise: SessionExercise, _ set: WorkoutSet) -> some View {
    let locked = set.loggedAt != nil || session.completedAt != nil || set.skipped == true
    let current = model.currentSetId == set.id && set.loggedAt == nil && set.skipped != true
    return VStack(alignment: .leading, spacing: 8) {
      HStack {
        Button {
          if !locked { model.selectSet(set.id, exerciseId: exercise.id) }
        } label: {
          HStack(spacing: 8) {
            Text(set.skipped == true ? "Set \(set.setIndex)" : (set.loggedAt == nil ? "Set \(set.setIndex)" : "Set \(set.setIndex) done"))
              .font(.system(size: 13, weight: current ? .semibold : .regular))
              .strikethrough(set.skipped == true)
              .foregroundStyle(set.skipped == true ? Theme.muted : Theme.text)
            if current {
              Text("Up next").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            if set.skipped == true {
              Text("Skipped").font(.system(size: 12, weight: .regular)).foregroundStyle(Theme.muted)
            }
            if model.freshPr.contains(set.id) {
              Text("New PR").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ok)
            } else if set.isPr {
              Text("PR").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ok)
            }
            if set.migrated == true {
              Text("Migrated").font(.system(size: 11, weight: .regular)).foregroundStyle(Theme.muted)
            }
          }
        }
        .buttonStyle(.plain)
        Spacer()
      }
      HStack(spacing: 8) {
          stepper(
            label: exercise.isCardio ? "minutes" : "weight",
            field: exercise.isCardio ? .minutes(set.id) : .weight(set.id),
            text: exercise.isCardio ? (model.drafts[set.id]?.minutes ?? "") : (model.drafts[set.id]?.weight ?? ""),
            minus: {
              if exercise.isCardio { model.step(setId: set.id, minutes: -1) }
              else { model.step(setId: set.id, weight: -1) }
            },
            plus: {
              if exercise.isCardio { model.step(setId: set.id, minutes: 1) }
              else { model.step(setId: set.id, weight: 1) }
            }
          )
          if !exercise.isCardio {
            stepper(
              label: exercise.measure == "meters" ? "meters" : "reps",
              field: .reps(set.id),
              text: model.drafts[set.id]?.reps ?? "",
              minus: { model.step(setId: set.id, reps: -1) },
              plus: { model.step(setId: set.id, reps: 1) }
            )
          }
      }
      .disabled(locked)
      .opacity(set.skipped == true ? 0.55 : (locked ? 0.72 : 1))
      if set.skipped != true { rowTools(session, exercise, set) }
      if set.skipped == true && session.completedAt == nil {
        Button("Undo") { model.unskipSet(id: set.id) }
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(Theme.accent)
      }
    }
    .padding(10)
    .background(current ? Theme.accentSoft : Color.clear)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .stroke(current ? Theme.accent.opacity(0.45) : Color.clear, lineWidth: 1)
    )
    .contextMenu {
      if session.completedAt == nil && set.loggedAt == nil && set.skipped != true {
        Button("Skip") { model.skipSet(id: set.id) }
      }
    }
  }

  private func stepper(label: String, field: SetField, text: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
    HStack(spacing: 0) {
      Button("−", action: minus).frame(width: 36, height: 40)
      Button {
        if let exercise = model.session?.exercises.first(where: { $0.sets.contains { $0.id == field.setId } }),
           let row = exercise.sets.first(where: { $0.id == field.setId }) {
          model.selectSet(row.id, exerciseId: exercise.id)
          entry = EntryTarget(exercise: exercise, row: row, field: field.kind)
        }
      } label: {
        Text(text.isEmpty ? "—" : text)
          .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
      }.accessibilityLabel(label + " " + text)
        .multilineTextAlignment(.center)
        .font(.system(size: 16, weight: .regular))
        .frame(minWidth: 44)
      Button("+", action: plus).frame(width: 36, height: 40)
    }
    .foregroundStyle(Theme.text)
    .background(Theme.fill)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  @ViewBuilder private var dock: some View {
    if let session = model.session, session.completedAt == nil, session.id == sessionId || (session.isLocal && sessionId.hasPrefix("local-")) {
      VStack(spacing: 8) {
        if let banner = model.banner { Text(banner).font(.caption).foregroundStyle(Theme.warn) }
        if !model.undoSets.isEmpty {
          let recent = model.undoSets
          Button("Undo last log") { model.correct(recent) }.font(.subheadline.bold())
        }
        HStack {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = model.restEnds.map { max(0, Int($0.timeIntervalSince(context.date).rounded(.up))) }
            VStack(alignment: .leading, spacing: 2) {
              Text(left == nil ? "Rest" : (left == 0 ? "Rest done" : "Rest"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
              Text(left == nil ? "—" : Format.clock(left ?? 0))
                .font(.system(size: 20, weight: .light))
                .monospacedDigit()
            }
          }
          if model.restEnds != nil {
            Button("+30") { model.adjustRest(by: 30) }
            Button("−15") { model.adjustRest(by: -15) }
            Button("Skip") { model.skipRest() }
          }
          Spacer()
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.accent)
        if !model.notificationsOn && model.restEnds != nil {
          Text("Allow notifications so the rest chime can play with the phone locked.")
            .font(.system(size: 11))
            .foregroundStyle(Theme.muted)
        }
        if let current = current(session), model.drafts[current.set.id] != nil {
          logButton(current.set)
        } else if model.workingExerciseId != nil, session.exercises.contains(where: { exercise in
          exercise.id != model.workingExerciseId && exercise.skipped != true && exercise.sets.contains { $0.loggedAt == nil && $0.skipped != true }
        }) {
          PrimaryButton(title: "Next exercise", enabled: !model.busy) { nextOpen(session) }
        } else {
          PrimaryButton(title: "Finish", enabled: !model.busy) { recap = true }
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 10)
      .padding(.bottom, 8)
      .background(Theme.card)
      .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
  }

  private func current(_ session: WorkoutSession) -> (exercise: SessionExercise, set: WorkoutSet)? {
    if let id = model.currentSetId,
       let exercise = session.exercises.first(where: { $0.sets.contains { $0.id == id } }),
       let set = exercise.sets.first(where: { $0.id == id }),
       set.loggedAt == nil, set.skipped != true, exercise.skipped != true {
      return (exercise, set)
    }
    if model.workingExerciseId != nil { return nil }
    return session.currentSet()
  }

  private func logButton(_ row: WorkoutSet) -> some View {
    let targets = model.targets()
    let ids = targets.map { $0.1.id }
    return Button { model.logCurrent(expected: ids) } label: {
      VStack(spacing: 3) {
        ForEach(targets.map { RoundMove(exercise: $0.0, set: $0.1) }) { item in
          if let draft = model.drafts[item.id] {
            let value = item.exercise.isCardio ? draft.minutes + " min" :
              draft.weight + " lb × " + draft.reps + (item.exercise.measure == "meters" ? " m" : "")
            Text(item.exercise.name + " · " + value).font(.subheadline.bold())
          }
        }
        Text(model.logInFlight ? "Saving…" : (targets.count > 1 ? "Log round " : "Log set ") + String(row.setIndex)).font(.footnote)
      }.padding(8).frame(maxWidth: .infinity, minHeight: 50)
        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 15)).foregroundStyle(Theme.onAccent)
    }.buttonStyle(.plain)
  }

  private func rowTools(_ session: WorkoutSession, _ exercise: SessionExercise, _ row: WorkoutSet) -> some View {
    RowTools(exercise, row, session) {
      entry = EntryTarget(exercise: exercise, row: row, field: exercise.isCardio ? "minutes" : "weight")
    }
  }

  private func options(_ ex: SessionExercise, _ session: WorkoutSession) -> some View {
    MovementOptions(ex, session) {
      let row = WorkoutSet(id: UUID().uuidString, setIndex: 0, weightLb: 0, reps: 8, isPr: false, label: "Warm-up")
      entry = EntryTarget(exercise: ex, row: row, field: "weight", warmup: true)
    }
  }

  private func blocks(_ session: WorkoutSession) -> [SessionBlock] {
    sessionBlocks(session.exercises).sorted { (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max) }
  }

  private func choose(_ block: SessionBlock) {
    if let ex = block.members.first(where: { $0.skipped != true && $0.sets.contains { $0.loggedAt == nil && $0.skipped != true } }),
       let row = ex.sets.first(where: { $0.loggedAt == nil && $0.skipped != true }) {
      model.selectSet(row.id, exerciseId: ex.id)
    } else {
      model.currentSetId = nil
      model.workingExerciseId = block.members.first?.id
    }
    model.pendingScroll = block.id
  }

  private func nextOpen(_ session: WorkoutSession) {
    let list = blocks(session)
    let i = list.firstIndex { $0.members.contains { $0.id == model.workingExerciseId } } ?? 0
    if let next = (Array(list.dropFirst(i+1)) + list.prefix(i+1)).first(where: { $0.hasOpen }) { choose(next) }
  }

  @ViewBuilder private func workout(_ session: WorkoutSession) -> some View {
    let list = blocks(session)
    let active = list.firstIndex { $0.members.contains { $0.id == (model.workingExerciseId ?? session.currentSet()?.exercise.id) } } ?? 0
    let finished = session.completedAt != nil
    Card {
      SessionTotals(session: session, recap: finished)
      if !finished {
        HStack {
          Picker("View", selection: $focus) {
            Text("Focus").tag(true)
            Text("All exercises").tag(false)
          }.pickerStyle(.segmented)
          Button(showingOrder ? "Done" : "Order") { showingOrder.toggle() }
        }
        if showingOrder {
          ForEach(list.indices, id: \.self) { index in
            HStack {
              Text(list[index].title).font(.subheadline)
              Spacer()
              ForEach([-1,1], id: \.self) { delta in
                Button {
                  order = list.map(\.id)
                  order.swapAt(index, index + delta)
                  UserDefaults.standard.set(order, forKey: "order." + session.id)
                } label: { Image(systemName: delta < 0 ? "arrow.up" : "arrow.down").frame(width: 38, height: 38) }
                  .disabled(!list.indices.contains(index + delta))
              }
            }
          }
        }
        if !list.isEmpty {
          HStack {
            Button { choose(list[active-1]) } label: { Image(systemName: "chevron.left").frame(width: 40, height: 40) }.disabled(active == 0)
            Spacer()
            Button("Review · \(active + 1) of \(list.count)") { recap = true }
            Spacer()
            Button { choose(list[active+1]) } label: { Image(systemName: "chevron.right").frame(width: 40, height: 40) }.disabled(active+1 == list.count)
          }
        }
      }
    }
    ForEach(list) { block in
      if finished || block.id == list.dropFirst(active).first?.id {
        Group {
          switch block.kind {
          case .single(let ex): exerciseCard(session, ex)
          case .superset(let title, let members): supersetCard(session, title, members)
          }
        }.id(block.id)
          .simultaneousGesture(DragGesture(minimumDistance: 45).onEnded { drag in
            let dx = drag.translation.width
            let dest = active + (dx < 0 ? 1 : -1)
            guard focus, !finished, abs(dx) > max(75, abs(drag.translation.height) * 2), list.indices.contains(dest) else { return }
            choose(list[dest])
          })
      } else if !focus {
        Button { choose(block) } label: {
          Card {
            HStack {
              Text(block.title).font(.subheadline.bold()).multilineTextAlignment(.leading)
              Spacer()
              let rows = block.members.flatMap(\.sets)
              Text("\(rows.filter { $0.loggedAt != nil }.count)/\(rows.count)")
              Image(systemName: "chevron.down")
            }
          }
        }.id(block.id)
      }
    }
  }
}

private struct ExerciseHintRow: View {
  @EnvironmentObject private var model: AppModel
  var sessionId: String
  var exerciseId: String
  var hint: ExerciseHint
  @State private var showWhy = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(hint.label)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(hint.kind == "hold" ? Theme.muted : Theme.accent)
        Button(showWhy ? "Hide why" : "Why?") { showWhy.toggle() }
          .font(.system(size: 12))
          .foregroundStyle(Theme.muted)
      }
      if showWhy {
        Text(hint.reason).font(.system(size: 13)).foregroundStyle(Theme.muted)
      }
      if hint.kind == "add_weight" || hint.kind == "bump", let weight = hint.weightLb {
        Button("Use \(Format.qty(weight)) lb") {
          model.acceptHint(sessionId: sessionId, exerciseId: exerciseId, kind: "weight", weightLb: weight, swapId: nil)
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.accent)
      }
      if hint.kind == "swap", let swapId = hint.swapExerciseId {
        Button("Swap to \(hint.swapName ?? "this")") {
          model.acceptHint(sessionId: sessionId, exerciseId: exerciseId, kind: "swap", weightLb: nil, swapId: swapId)
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.accent)
      }
    }
    .padding(.top, 4)
  }
}

private enum SetField: Hashable {
  case weight(String)
  case reps(String)
  case minutes(String)

  var setId: String {
    switch self {
    case .weight(let id), .reps(let id), .minutes(let id): return id
    }
  }

  var kind: String {
    switch self {
    case .weight: return "weight"
    case .reps: return "reps"
    case .minutes: return "minutes"
    }
  }
}

struct SwapSheet: View {
  @EnvironmentObject private var model: AppModel
  var exercise: SessionExercise
  var close: () -> Void
  @State private var custom = ""
  @State private var scope = "today"
  @State private var suggestions: [NamedSwap] = []
  @State private var loadedSuggestions = false

  var body: some View {
    NavigationStack {
      ScreenStack {
        Text("Swap \(exercise.name)")
          .font(.system(size: 20, weight: .semibold))
        Text("Just today keeps the program. Default changes the plan from now on.")
          .font(.system(size: 13)).foregroundStyle(Theme.muted)
        Picker("Scope", selection: $scope) {
          Text("Just today").tag("today")
          Text("Make it the default").tag("default")
        }
        .pickerStyle(.segmented)
        ForEach(exercise.swaps) { swap in
          Button {
            model.swap(exerciseId: exercise.id, replacement: swap.id, scope: scope, customName: nil)
            close()
          } label: {
            Text(swap.name)
              .font(.system(size: 15, weight: .semibold))
              .frame(maxWidth: .infinity, alignment: .leading)
              .frame(minHeight: 44)
          }
          .buttonStyle(.plain)
          .foregroundStyle(Theme.text)
        }
        Text(suggestions.isEmpty ? "Type a lift" : "Recent and logged")
          .font(.system(size: 13))
          .foregroundStyle(Theme.muted)
        TextField("Or type another lift", text: $custom)
          .padding(12)
          .background(Theme.fill)
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          .onChange(of: custom) { _, value in
            let query = value.trimmingCharacters(in: .whitespaces)
            guard query.count != 1 else {
              suggestions = []
              return
            }
            Task {
              suggestions = (try? await model.api.suggestExercises(query, exerciseId: exercise.exerciseId)) ?? []
            }
          }
          .task {
            if loadedSuggestions { return }
            loadedSuggestions = true
            suggestions = (try? await model.api.suggestExercises("", exerciseId: exercise.exerciseId)) ?? []
          }
        ForEach(suggestions) { item in
          Button {
            model.swap(exerciseId: exercise.id, replacement: item.id, scope: scope, customName: nil)
            close()
          } label: {
            Text(item.name)
              .font(.system(size: 15, weight: .semibold))
              .frame(maxWidth: .infinity, alignment: .leading)
              .frame(minHeight: 44)
          }
          .buttonStyle(.plain)
          .foregroundStyle(Theme.text)
        }
        PrimaryButton(title: "Use this name", enabled: !custom.trimmingCharacters(in: .whitespaces).isEmpty) {
          model.swap(exerciseId: exercise.id, replacement: nil, scope: scope, customName: custom)
          close()
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Close", action: close)
        }
      }
    }
  }
}

private struct MuscleWeekSheet: View {
  var sessionId: String
  var openBack: () -> Void
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss

  private var logged: Int {
    guard let session = model.session else { return 0 }
    return session.exercises.reduce(0) { count, exercise in
      count + exercise.sets.filter { $0.loggedAt != nil }.count
    }
  }

  var body: some View {
    NavigationStack {
      ScreenStack {
        Text("This week")
          .font(.system(size: 22, weight: .semibold))
        Text("Sets so far, including this workout.")
          .font(.system(size: 15))
          .foregroundStyle(Theme.muted)
        Button("Back feel") {
          openBack()
          dismiss()
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Theme.accent)
        if let groups = model.sessionCoverage?.groups {
          ForEach(groups) { group in
            VStack(alignment: .leading, spacing: 6) {
              HStack(alignment: .firstTextBaseline) {
                Text(group.label).font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 12)
                Text("\(Format.qty(group.sets)) of \(Format.qty(group.minSets))")
                  .font(.system(size: 14))
                  .foregroundStyle(Theme.muted)
              }
              if let sessionSets = group.sessionSets, sessionSets > 0 {
                Text("\(Format.qty(sessionSets)) in this workout")
                  .font(.system(size: 13))
                  .foregroundStyle(Theme.muted)
              }
            }
            .padding(.vertical, 8)
          }
        } else {
          Text("Loading…").font(.system(size: 15)).foregroundStyle(Theme.muted)
        }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
      }
    }
    .presentationDetents([.medium, .large])
    .onAppear { model.loadSessionCoverage(sessionId) }
    .onChange(of: logged) { _, _ in model.loadSessionCoverage(sessionId) }
  }
}

private struct RoundMove: Identifiable {
  var exercise: SessionExercise
  var set: WorkoutSet
  // `set` is also the setter keyword, so a one-line getter is parsed as a setter.
  var id: String { get { set.id } }
}

private struct SessionBlock: Identifiable {
  var members: [SessionExercise] {
    switch kind {
    case .single(let ex): return [ex]
    case .superset(_, let members): return members
    }
  }
  var title: String { members.map(\.name).joined(separator: " + ") }
  var hasOpen: Bool { members.contains { $0.skipped != true && $0.sets.contains { $0.loggedAt == nil && $0.skipped != true } } }

  enum Kind {
    case single(SessionExercise)
    case superset(title: String, members: [SessionExercise])
  }

  var id: String
  var kind: Kind
}

private func sessionBlocks(_ exercises: [SessionExercise]) -> [SessionBlock] {
  let ordered = exercises.sorted { lhs, rhs in
    if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
    return (lhs.supersetOrder ?? 0) < (rhs.supersetOrder ?? 0)
  }
  var used = Set<String>()
  var blocks: [SessionBlock] = []
  for exercise in ordered {
    if used.contains(exercise.id) { continue }
    guard let group = exercise.supersetGroup, !group.isEmpty else {
      used.insert(exercise.id)
      blocks.append(SessionBlock(id: exercise.id, kind: .single(exercise)))
      continue
    }
    let members = ordered
      .filter { $0.supersetGroup == group }
      .sorted { ($0.supersetOrder ?? 0) < ($1.supersetOrder ?? 0) }
    for member in members { used.insert(member.id) }
    let title = "Superset · " + members.map(\.name).joined(separator: " + ")
    blocks.append(SessionBlock(id: group, kind: .superset(title: title, members: members)))
  }
  return blocks
}
