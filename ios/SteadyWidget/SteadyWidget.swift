import SwiftUI
import WidgetKit

struct SteadyEntry: TimelineEntry {
  var date: Date
  var snapshot: WidgetSnapshot?
}

struct SteadyProvider: TimelineProvider {
  func placeholder(in context: Context) -> SteadyEntry {
    SteadyEntry(date: Date(), snapshot: .sample)
  }

  func getSnapshot(in context: Context, completion: @escaping (SteadyEntry) -> Void) {
    if context.isPreview {
      completion(SteadyEntry(date: Date(), snapshot: .sample))
      return
    }
    let now = Date()
    completion(SteadyEntry(date: now, snapshot: AppGroup.loadSnapshot()?.forCivilDay(Boise.civil(now), at: now)))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SteadyEntry>) -> Void) {
    Task {
      let now = Date()
      let loaded = await WidgetTodayLoader.load()
      let today = Boise.civil(now)
      let current = loaded?.forCivilDay(today, at: now)
      let midnight = Boise.nextMidnight(after: now)
      let rolled = current?.forCivilDay(Boise.civil(midnight), at: midnight)
      let soon = now.addingTimeInterval(30 * 60)
      let refresh = soon < midnight ? soon : midnight
      let entries = [
        SteadyEntry(date: now, snapshot: current),
        SteadyEntry(date: midnight, snapshot: rolled),
      ]
      completion(Timeline(entries: entries, policy: .after(refresh)))
    }
  }
}

enum WidgetTodayLoader {
  private static let root = "https://steady-re7n.onrender.com"

  static func load() async -> WidgetSnapshot? {
    let today = Boise.civil()
    let cached = AppGroup.loadSnapshot()?.forCivilDay(today, at: Date())
    guard let token = AppGroup.token(), let url = URL(string: "\(root)/api/today") else { return cached }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.timeoutInterval = 8
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    guard
      let (data, response) = try? await URLSession.shared.data(for: request),
      let http = response as? HTTPURLResponse,
      http.statusCode == 200,
      let payload = try? JSONDecoder().decode(WidgetTodayPayload.self, from: data)
    else {
      return cached
    }
    let snapshot = WidgetSnapshot(
      date: payload.date,
      updatedAt: Date(),
      line: payload.move?.line ?? "Move today",
      breaks: 0,
      evenings: 0
    )
    AppGroup.saveSnapshot(snapshot)
    return snapshot
  }
}

private struct WidgetTodayPayload: Decodable {
  var date: String
  var move: MoveLine?
  struct MoveLine: Decodable { var line: String }
}

extension WidgetSnapshot {
  static let sample = WidgetSnapshot(
    date: "Today",
    updatedAt: Date(),
    line: "Back and core · Hip mobility",
    breaks: 0,
    evenings: 0
  )
}

struct SteadyHomeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "SteadyToday", provider: SteadyProvider()) { entry in
      SteadyWidgetView(entry: entry)
    }
    .configurationDisplayName("Steady")
    .description("Today's mobility. Tap to open Move.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct SteadyWidgetView: View {
  var entry: SteadyEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    Group {
      if let snapshot = entry.snapshot {
        if family == .systemSmall {
          small(snapshot)
        } else {
          medium(snapshot)
        }
      } else {
        Text("Open Steady")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(Theme.text)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      }
    }
    .containerBackground(Theme.card, for: .widget)
    .widgetURL(URL(string: "steady://move"))
  }

  private func small(_ snapshot: WidgetSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Move")
        .font(.system(size: 13))
        .foregroundStyle(Theme.muted)
      Text(snapshot.line)
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(Theme.text)
      Spacer(minLength: 0)
    }
  }

  private func medium(_ snapshot: WidgetSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Move today")
        .font(.system(size: 13))
        .foregroundStyle(Theme.muted)
      Text(snapshot.line)
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(Theme.text)
      Text(Boise.updatedLine(snapshot.updatedAt))
        .font(.system(size: 11))
        .foregroundStyle(Theme.foot)
      Spacer(minLength: 0)
    }
  }
}

private struct MacroLine: View {
  var name: String
  var eaten: Double
  var target: Double

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(name)
        Spacer(minLength: 4)
        Text("\(Int(eaten.rounded()))/\(Int(target.rounded()))")
      }
      .font(.system(size: 11))
      .foregroundStyle(Theme.muted)
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule().fill(Theme.fill)
          Capsule().fill(Theme.accent).frame(width: geo.size.width * fraction)
        }
      }
      .frame(height: 6)
    }
  }

  private var fraction: CGFloat {
    guard target > 0 else { return 0 }
    return CGFloat(min(1, max(0, eaten / target)))
  }
}

struct RestLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RestAttributes.self) { context in
      VStack(alignment: .leading, spacing: 4) {
        Text(context.state.headline)
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(Theme.text)
          .lineLimit(2)
        if let ends = context.state.endsAt {
          Text(timerInterval: RestClock.range(endsAt: ends, plannedSeconds: context.state.plannedSeconds), countsDown: true)
            .font(.system(size: 22, weight: .light))
            .monospacedDigit()
            .foregroundStyle(Theme.accent)
        }
        if !context.state.detail.isEmpty {
          Text(context.state.detail)
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(Theme.muted)
            .lineLimit(2)
        }
      }
      .padding(14)
      .activityBackgroundTint(Theme.card)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(context.state.headline)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(2)
        }
        DynamicIslandExpandedRegion(.trailing) {
          if let ends = context.state.endsAt {
            Text(timerInterval: RestClock.range(endsAt: ends, plannedSeconds: context.state.plannedSeconds), countsDown: true)
              .monospacedDigit()
              .font(.system(size: 15, weight: .light))
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          if !context.state.detail.isEmpty {
            Text(context.state.detail)
              .font(.system(size: 12, weight: .regular))
              .foregroundStyle(Theme.muted)
              .lineLimit(2)
          }
        }
      } compactLeading: {
        Text(context.state.shortName)
          .font(.system(size: 12, weight: .semibold))
          .lineLimit(1)
      } compactTrailing: {
        if let ends = context.state.endsAt {
          Text(timerInterval: RestClock.range(endsAt: ends, plannedSeconds: context.state.plannedSeconds), countsDown: true)
            .monospacedDigit()
            .font(.system(size: 12, weight: .regular))
            .frame(width: 44)
        }
      } minimal: {
        Text(context.state.shortName)
          .font(.system(size: 12, weight: .semibold))
          .lineLimit(1)
      }
    }
  }
}

@main
struct SteadyWidgets: WidgetBundle {
  var body: some Widget {
    SteadyHomeWidget()
    RestLiveActivity()
  }
}
