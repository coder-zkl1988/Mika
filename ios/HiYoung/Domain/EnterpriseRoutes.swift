import Foundation

/// Optional additions to /models. Only the authenticated catalog grants access to a model ID.
struct EnterpriseRoutes: Decodable, Equatable, Sendable {
    struct Route: Decodable, Equatable, Sendable {
        let role: String
        let routeId: String
        let kind: String
        let enabled: Bool
        let modelRef: String?
        let priority: Int?
        let reason: String?
    }
    let version: Int
    let revision: String
    let routes: [Route]

    func candidates(_ role: String, kind: String) -> [Route] {
        guard version == 1, !revision.isEmpty else { return [] }
        return routes.filter {
            $0.role == role && $0.kind == kind && $0.enabled && !$0.routeId.isEmpty && $0.routeId.utf8.count <= 128
        }.sorted { ($0.priority ?? Int.max, $0.routeId) < ($1.priority ?? Int.max, $1.routeId) }
    }
}
