import ActivityKit
import Foundation

struct LiveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: String
        var step: Int
    }
    let ticket: UUID
    let kind: String
    func link(stop: Bool) -> URL? {
        URL(string: "wandot-task://" + (stop ? "stop/" : "open/") + ticket.uuidString)
    }
}
