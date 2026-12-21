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
    // Keep all attempts for diagnostics. A renewed session starts a fresh visible attempt.
    private var attemptStart = 0

    var currentSteps: ArraySlice<Step> { steps[attemptStart...] }

    /// A model request (including a follow-up after a tool) isn't a user task.
    var hasDetails: Bool {
        currentSteps.lazy.filter { $0.kind != .model }.prefix(2).count == 2
    }

    enum Activity: Equatable {
        case attachments, search, reading, image, video, processing
    }

    var activity: Activity? {
        guard let step = steps.last, step.status == .running else { return nil }
        switch step.kind {
        case .model: return nil
        case .attachments: return .attachments
        case .tool(let name):
            // Do not present arbitrary server-provided tool identifiers as UI text.
            switch name.lowercased() {
            case "search", "web_search", "search_web", "lookup", "search_files": return .search
            case "read_file", "read_text_file", "read_document", "read_pdf": return .reading
            case "image_generate", "generate_image", "text_to_image": return .image
            case "video_generate", "generate_video", "text_to_video": return .video
            default: return .processing
            }
        }
    }

    init(questionID: String? = nil) { self.questionID = questionID }

    mutating func record(_ event: Event, now: Date = .now) {
        switch event {
        case .start(let kind):
            // A retried enterprise request may follow a rejected access token.
            if steps.last?.status == .running {
                record(.finish(.failed), now: now)
                attemptStart = steps.count
            }
            steps.append(Step(id: steps.count, kind: kind, started: now))
        case .finish(let status):
            guard let index = steps.indices.last, steps[index].status == .running else { return }
            steps[index].status = status
            steps[index].ended = now
        }
    }
}
