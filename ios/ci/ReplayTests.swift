// Standalone macOS test. Compile with Models.swift, APIClient.swift, LiveLine.swift and Outbox.swift.
import Foundation

// The unrelated draft formatter normally lives in the UIKit target.
enum Format {
  static func qty(_ n: Double?) -> String { fatalError("Unexpected formatting in replay") }
}

private final class Fixture: URLProtocol {
  static var responseData = Data()
  static var calls: [(String, [String: Any])] = []
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    let url = request.url!
    var data = request.httpBody ?? Data()
    if let stream = request.httpBodyStream {
      stream.open()
      defer { stream.close() }
      var bytes = [UInt8](repeating: 0, count: 2048)
      while true {
        let count = stream.read(&bytes, maxLength: bytes.count)
        if count <= 0 { break }
        data.append(contentsOf: bytes.prefix(count))
      }
    }
    let body = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
    if url.path == "/api/coach" {
      precondition(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
    }
    Self.calls.append((url.path, body))
    let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Self.responseData)
    client?.urlProtocolDidFinishLoading(self)
  }
}

@main
struct ReplayTests {
  static func main() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Fixture.self]
    let client = APIClient(transport: URLSession(configuration: config))
    client.token = "fixture"
    Fixture.responseData = Data(#"{"reply":"Hello"}"#.utf8)
    let answer = try await client.askCoach(question: "Hello?", context: "")
    let (path, body) = Fixture.calls[0]
    precondition(answer == "Hello" && path == "/api/coach" && body.count == 3)
    precondition(body["approved"] as? Bool == true && body["question"] as? String == "Hello?" && body["context"] as? String == "")
    Fixture.calls = []
    print("Passed authenticated Coach request with context removed")
    let start = "2026-12-21T06:30:00Z"
    let logged = "2026-12-21T06:40:00Z"
    let end = "2026-12-21T06:55:00Z"
    let set = WorkoutSet(id: "local-set", setIndex: 1, isPr: false, label: "1")
    let movement = SessionExercise(id: "local-ex", exerciseId: "row", name: "Row", patternLabel: "Pull",
      muscles: "Back", sortOrder: 1, isCardio: false, setsPlanned: 1, repsLabel: "10", repCount: 10,
      measure: "reps", perSide: false, lastTime: "", prLine: "", swaps: [], sets: [set])
    let local = WorkoutSession(id: "local-1", dayId: "a", name: "A", startedAt: start,
      weekStart: "2026-12-14", exercises: [movement], place: "home")
    var server = local
    server.id = "server"
    server.exercises[0].id = "ex"
    server.exercises[0].sets[0].id = "set"
    Fixture.responseData = try JSONEncoder().encode(server)
    let log = LocalAction(kind: "log", exerciseId: "local-ex", setId: "local-set",
                          weightLb: 80, reps: 10, isCardio: false, recordedAt: logged)
    let finish = LocalAction(kind: "finish", exerciseId: "local-ex", isCardio: false, recordedAt: end)
    let original = LocalWorkout(id: UUID(), dayId: "a", session: local, actions: [log, finish],
                                applied: 0, serverSessionId: nil, idMap: [:])
    var queued = try JSONDecoder().decode(LocalWorkout.self, from: JSONEncoder().encode(original))
    var checkpoints: [Int] = []
    _ = try await SyncEngine.replay(local: &queued, api: client) { checkpoints.append($0.applied) }
    let calls = Fixture.calls
    precondition(checkpoints == [0, 1, 2])
    precondition(calls.map { $0.0 } == ["/api/sessions", "/api/sets/set/log", "/api/sessions/server/finish"])
    precondition(calls[0].1["startedAt"] as? String == start)
    precondition(calls[0].1["requestId"] as? String == original.id.uuidString)
    precondition(calls[0].1["place"] as? String == "home")
    precondition(calls[1].1["loggedAt"] as? String == logged)
    precondition(calls[2].1["completedAt"] as? String == end)
    let legacy = Data(#"{"kind":"finish","exerciseId":"e","isCardio":false}"#.utf8)
    let old = try JSONDecoder().decode(LocalAction.self, from: legacy)
    precondition(old.recordedAt == nil)
    let target = ["id": "set", "loggedAt": logged]
    server.exercises[0].previous = [PriorSet(index: 1, weight: 72.5, reps: 9)]
    Fixture.responseData = try JSONEncoder().encode(server)
    let result = try await client.correct("server", body: ["action": AnyEncodable("edit"), "sets": AnyEncodable([target]), "weightLb": AnyEncodable(80.5), "reps": AnyEncodable(11)])
    precondition(result.exercises[0].previous?.first?.weight == 72.5)
    precondition(Fixture.calls.last?.0 == "/api/sessions/server/corrections")
    precondition(Fixture.calls.last?.1["sets"] as? [[String: String]] == [target])
    precondition(Fixture.calls.last?.1["weightLb"] as? Double == 80.5)
    _ = try await client.correct("server", body: ["action": AnyEncodable("undo"), "sets": AnyEncodable([target])])
    precondition(Fixture.calls.last?.1["action"] as? String == "undo")
    var exercise = movement
    var prior = set
    prior.loggedAt = logged
    prior.weightLb = 75
    exercise.sets = [prior, WorkoutSet(id: "skip", setIndex: 2, isPr: false, label: "", skipped: true)]
    precondition(exercise.preceding(WorkoutSet(id: "next", setIndex: 3, isPr: false, label: ""))?.weightLb == 75)
    precondition(exercise.preceding(prior) == nil)
    var other = movement
    other.name = "Leg press"
    other.id = "second"
    other.sets[0].id = "leg"
    server.exercises.append(other)
    precondition(LiveLine.current(session: server, drafts: [:], selected: "leg")?.shortName == "Leg press")
    server.exercises[1].sets[0].skipped = true
    precondition(LiveLine.current(session: server, drafts: [:], selected: "leg")?.shortName == "Row")
    print("Passed edit and undo payloads, prior set matching and comparison decoding")
    print("Passed offline replay, time preservation, ID mapping, checkpoints and legacy decoding")
  }
}
