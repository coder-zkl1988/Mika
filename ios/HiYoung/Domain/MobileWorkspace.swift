import Foundation

/// Only portable account data is allowed on the wire. Never encode a Library or a WorkspaceSnapshot here.
struct MobileWorkspace: Codable, Equatable, Sendable {
    struct Skill: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var markdown: String
        var enabled: Bool
        var createdAt: Int64

        func materialize() -> SkillItem {
            var item = SkillMarkdownParser.parse(markdown, fallbackName: id)
            item.id = id
            item.name = id
            item.enabled = enabled
            item.updatedAt = createdAt
            item.createdAt = createdAt
            return item
        }
    }

    struct Thread: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var pinned: Bool
        var archived: Bool
        var projectID: String?
    }

    var persona: PersonaConfig?
    var memories: [MemoryItem] = []
    var projects: [Project] = []
    var tasks: [SavedTask] = []
    var skills: [Skill] = []
    var threads: [Thread] = []

    func validate() throws {
        func valid<T: Identifiable>(_ rows: [T], _ max: Int) -> Bool where T.ID == String {
            rows.count <= max && Set(rows.map(\.id)).count == rows.count && rows.allSatisfy {
                !$0.id.isEmpty && $0.id.utf8.count <= 64 && $0.id.allSatisfy { c in
                    c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_")
                }
            }
        }
        func shareable(_ text: String) -> Bool { !MemoryExtraction.containsCredential(text) }
        if let persona {
            guard persona.prompt.utf16.count <= PersonaPromptBuilder.maxPromptChars,
                  persona.nickname.unicodeScalars.count <= PersonaPromptBuilder.maxNickname,
                  PersonaPromptBuilder.nicknameAccepted(persona.nickname),
                  shareable(persona.nickname), shareable(persona.prompt) else { throw HiError.invalidResponse }
        }
        let projectIDs = Set(projects.map(\.id))
        guard valid(memories, 500), valid(projects, 500), valid(tasks, 50), valid(skills, 256), valid(threads, 4096),
              memories.allSatisfy({ !$0.text.trimmed.isEmpty && $0.text.unicodeScalars.count <= 500 &&
                  $0.createdAt >= 0 && $0.updatedAt >= 0 && !MemoryExtraction.sensitive($0.text) }),
              projects.allSatisfy({ !$0.name.trimmed.isEmpty && $0.name.utf16.count <= 80 &&
                  $0.createdAt >= 0 && $0.updatedAt >= 0 && shareable($0.name) }),
              tasks.allSatisfy({ !$0.title.trimmed.isEmpty && !$0.text.trimmed.isEmpty && $0.fillIn != nil &&
                  $0.title.unicodeScalars.count <= 500 && $0.text.unicodeScalars.count <= 8000 && shareable($0.title) && shareable($0.text) }),
              threads.allSatisfy({ $0.id.isHex(32) && ($0.pinned || $0.archived || $0.projectID != nil) &&
                  ($0.projectID.map(projectIDs.contains) ?? true) }) else { throw HiError.invalidResponse }
        for skill in skills {
            guard skill.id.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil,
                  skill.createdAt >= 0, skill.markdown.utf8.count <= 256 * 1024, shareable(skill.markdown)
            else { throw HiError.invalidResponse }
            let (fields, body) = SkillMarkdownParser.split(skill.markdown)
            guard fields["name"] == skill.id, !body.isEmpty else { throw HiError.invalidResponse }
        }
    }

    /// Merge against the last acknowledged version, not device clocks. Concurrent deletes win;
    /// a conflict on the same surviving item keeps the server's accepted edit.
    static func merge(base: Self, local: Self, remote: Self, inFlight: Bool = false) -> Self {
        func resolve<T: Equatable>(_ old: T?, _ here: T?, _ there: T?) -> T? {
            if here == old { return there }
            if inFlight || there == old { return here }
            return here == nil ? nil : there
        }
        func rows<T: Equatable & Identifiable>(_ old: [T], _ here: [T], _ there: [T], ordered: Bool = false) -> [T] where T.ID == String {
            func index(_ list: [T]) -> [String: T] { Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
            let a = index(old), b = index(here), c = index(there)
            let localOrder = ordered && old.map(\.id) != here.map(\.id)
            let order = localOrder ? here + there : there + here
            var seen = Set<String>()
            return order.compactMap { row in
                guard seen.insert(row.id).inserted else { return nil }
                return resolve(a[row.id], b[row.id], c[row.id])
            }
        }
        let projects = rows(base.projects, local.projects, remote.projects)
        let projectIDs = Set(projects.map(\.id))
        var threads = rows(base.threads, local.threads, remote.threads)
        for i in threads.indices where !(threads[i].projectID.map(projectIDs.contains) ?? true) { threads[i].projectID = nil }
        threads.removeAll { !$0.pinned && !$0.archived && $0.projectID == nil }
        return Self(persona: resolve(base.persona, local.persona, remote.persona),
                    memories: rows(base.memories, local.memories, remote.memories), projects: projects,
                    tasks: rows(base.tasks, local.tasks, remote.tasks, ordered: true),
                    skills: rows(base.skills, local.skills, remote.skills), threads: threads)
    }
}

struct WorkspaceVersion: Codable, Equatable, Sendable {
    var version = 1
    var revision: Int64 = 0
    var data = MobileWorkspace()
    var status: String?

    func validate() throws {
        guard version == 1, revision >= 0 else { throw HiError.invalidResponse }
        try data.validate()
    }
}

extension HarnessAPI {
    func mobileWorkspace(_ session: EnterpriseSession, submit: WorkspaceVersion? = nil) async throws -> WorkspaceVersion {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let payload = try submit.map { value in
            try value.validate()
            let data = try encoder.encode(value)
            guard data.count <= 3 * 1024 * 1024 else { throw HiError.limit }
            return data
        }
        let request = http.request(Server.api(session.origin).appending(path: "mobile-workspace"), token: session.access, json: payload)
        let result = try JSONDecoder().decode(WorkspaceVersion.self, from: await http.data(request))
        try result.validate()
        if let submit {
            guard result.revision > submit.revision,
                  result.status == "conflict" || (result.status == "saved" && result.data == submit.data)
            else { throw HiError.invalidResponse }
        } else if result.status != nil { throw HiError.invalidResponse }
        return result
    }
}
