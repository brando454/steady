import SwiftUI
import UIKit

struct MoveView: View {
  @EnvironmentObject private var model: AppModel
  @State private var routine: MoveRoutine?

  var body: some View {
    ScreenStack {
      Text("Move")
        .font(.system(size: 20, weight: .semibold))
      if let day = model.moveDay {
        Text(day.weekLine).font(.system(size: 13)).foregroundStyle(Theme.muted)
        block("Midday", items: day.breaks, empty: "No break scheduled today.")
        block("Evening", items: day.evening, empty: "Nothing scheduled. Log one if you did it.")
        Card {
          Text("Already did a break").font(.system(size: 15, weight: .semibold))
          ForEach(["back_core", "hips", "swings", "upper_back"], id: \.self) { id in
            QuietButton(title: id.replacingOccurrences(of: "_", with: " ")) {
              Task { await model.logMove(routine: id, quick: true, moves: []) }
            }
          }
        }
      } else {
        Text("Loading…").foregroundStyle(Theme.muted)
      }
    }
    .task { await model.loadMove() }
    .sheet(item: $routine) { item in
      NavigationStack {
        MoveSessionView(routine: item)
      }
    }
  }

  private func block(_ title: String, items: [MoveMenuItem], empty: String) -> some View {
    Card {
      Text(title).font(.system(size: 15, weight: .semibold))
      if items.isEmpty {
        Text(empty).font(.system(size: 13)).foregroundStyle(Theme.muted)
      }
      ForEach(items) { item in
        Button {
          Task { await open(item.routineId) }
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.system(size: 15)).foregroundStyle(Theme.text)
            Text(item.state == "next" ? "Suggested" : item.state == "done" ? "Done" : item.detail)
              .font(.system(size: 13))
              .foregroundStyle(Theme.muted)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
      }
    }
  }

  private func open(_ id: String) async {
    if let catalog = try? await model.api.moveCatalog(), let found = catalog.routines.first(where: { $0.id == id }) {
      routine = found
    }
  }
}

private struct LoggedMove {
  var moveId: String
  var name: String
  var sets: Int?
  var reps: Double?
  var durationSec: Int?
  var weightLb: Double?
  var perSide: Bool
}

struct MoveSessionView: View {
  var routine: MoveRoutine
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var index = 0
  @State private var setIndex = 0
  @State private var phase = "first"
  @State private var left = 0
  @State private var rest = 0
  @State private var reps = ""
  @State private var logged: [LoggedMove] = []
  @State private var running = false

  private var move: CatalogMove? { routine.moves.indices.contains(index) ? routine.moves[index] : nil }

  var body: some View {
    ScreenStack {
      Text(routine.title).font(.system(size: 20, weight: .semibold))
      if rest > 0 {
        Card {
          Text("Rest").font(.system(size: 15, weight: .semibold))
          Text("\(rest)s").font(.system(size: 28, weight: .semibold)).monospacedDigit()
          QuietButton(title: "Skip rest") { rest = 0 }
        }
      } else if let move {
        Card {
          Text(move.name).font(.system(size: 15, weight: .semibold))
          if let note = move.note {
            Text(note).font(.system(size: 13)).foregroundStyle(Theme.muted)
          }
          if move.perSide {
            Text("Per side").font(.system(size: 13)).foregroundStyle(Theme.muted)
          }
          if move.kind == "timed", move.perSide {
            Text(phase == "second" ? "Right side" : phase == "switch" ? "Switch sides" : "Left side")
              .font(.system(size: 15))
          }
          if move.kind == "timed", phase == "switch" {
            Button {
              phase = "second"
              left = move.durationSec ?? 0
            } label: {
              Text("\(left)s · tap to skip")
                .font(.system(size: 22, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 88)
            }
            .buttonStyle(.plain)
          } else if move.kind == "timed" {
            Text(left > 0 ? "\(left)s" : "Hold").font(.system(size: 28, weight: .semibold)).monospacedDigit()
            PrimaryButton(title: move.perSide && phase == "first" ? "Side done" : "Done") {
              if move.perSide && phase == "first" {
                phase = "switch"
                left = 3
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
              } else {
                advance(LoggedMove(moveId: move.id, name: move.name, sets: move.sets, reps: nil, durationSec: move.durationSec, weightLb: move.weightLb, perSide: move.perSide))
              }
            }
          } else {
            if move.sets > 1 {
              Text("Set \(setIndex + 1) of \(move.sets)").font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            TextField(move.perSide ? "Reps per side" : "Reps", text: $reps)
              .keyboardType(.numberPad)
              .font(.system(size: 22, weight: .semibold))
            PrimaryButton(title: "Log") {
              let count = Double(reps)
              if setIndex + 1 < move.sets {
                setIndex += 1
                rest = move.restSec ?? 0
              } else {
                advance(LoggedMove(moveId: move.id, name: move.name, sets: move.sets, reps: count ?? move.targetReps, durationSec: nil, weightLb: move.weightLb, perSide: move.perSide))
              }
            }
          }
        }
      } else {
        Card {
          Text("Done").font(.system(size: 15, weight: .semibold))
          PrimaryButton(title: "Save") { Task { await finish() } }
        }
      }
    }
    .onAppear { arm(routine.moves.first) }
    .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
      tick()
    }
  }

  private func arm(_ move: CatalogMove?) {
    phase = "first"
    setIndex = 0
    left = move?.durationSec ?? 0
    reps = move?.targetReps.map { String(Int($0)) } ?? ""
  }

  private func tick() {
    if rest > 0 {
      rest -= 1
      return
    }
    guard let move, move.kind == "timed", left > 0 else { return }
    left -= 1
    if left > 0 { return }
    if phase == "first", move.perSide {
      phase = "switch"
      left = 3
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    } else if phase == "switch" {
      phase = "second"
      left = move.durationSec ?? 0
    }
  }

  private func advance(_ entry: LoggedMove) {
    logged.append(entry)
    let next = index + 1
    if routine.moves.indices.contains(next) {
      index = next
      arm(routine.moves[next])
    } else {
      index = routine.moves.count
    }
  }

  private func finish() async {
    let moves: [[String: AnyEncodable]] = logged.map { move in
      [
        "moveId": AnyEncodable(move.moveId),
        "name": AnyEncodable(move.name),
        "completed": AnyEncodable(true),
        "sets": AnyEncodable(move.sets),
        "reps": AnyEncodable(move.reps),
        "durationSec": AnyEncodable(move.durationSec),
        "weightLb": AnyEncodable(move.weightLb),
        "perSide": AnyEncodable(move.perSide),
      ]
    }
    if await model.logMove(routine: routine.id, quick: false, moves: moves) {
      dismiss()
    }
  }
}
