import Foundation

/// Only the latest request has a timeline. It is never part of a saved or synced message.
struct ReplyProgress {
    enum Kind: Equatable, Sendable { case attachments, model, tool(String) }
    enum Status: Sendable { case running, done, failed, stopped }
    enum Event: Sendable { case start(Kind), finish(Status) }

    struct Step: Identifiable {
        let id: Int
        let kind: Kind
        let started: Date
        var ended: Date?
        var status = Status.running
    }

    let questionID: String?
    private(set) var steps: [Step] = []

    init(questionID: String? = nil) { self.questionID = questionID }

    mutating func record(_ event: Event, now: Date = .now) {
        switch event {
        case .start(let kind):
            // A retried enterprise request may follow a rejected access token.
            if steps.last?.status == .running { record(.finish(.failed), now: now) }
            steps.append(Step(id: steps.count, kind: kind, started: now))
        case .finish(let status):
            guard let index = steps.indices.last, steps[index].status == .running else { return }
            steps[index].status = status
            steps[index].ended = now
        }
    }
}
