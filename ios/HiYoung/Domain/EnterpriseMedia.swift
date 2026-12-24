import Foundation
import UIKit

struct EnterpriseMediaJob: Codable, Sendable, Equatable {
    let id: String
    let role: String
    let message: String
    var status: String
    var terminal: Bool { ["done", "failed", "expired", "cancelled"].contains(status) }
}

extension AppStore {
    func offersService(_ role: String) -> Bool {
        guard session != nil, let modelRoutes else { return false }
        return !modelRoutes.candidates(role, kind: role.hasSuffix("_gen") ? "job" : "tool").isEmpty
    }
    func serviceEnabled(_ role: String) -> Bool {
        offersService(role) && enterprise.disabledServices?.contains(role) != true
    }
    func toggleService(_ role: String, enabled: Bool) {
        guard offersService(role) else { return }
        var shelf = enterprise
        var disabled = shelf.disabledServices ?? []
        if enabled { disabled.remove(role) } else { disabled.insert(role) }
        shelf.disabledServices = disabled
        if !enabled && ["tts", "asr"].contains(role) { enterpriseAudio.stop() }
        do { try commit(shelf, account: true) } catch { self.error = HiError.message(error) }
    }
    var visibleMedia: EnterpriseMediaJob? {
        guard let job = enterprise.mediaJobs?[currentID], current?.lines.contains(where: { $0.id == job.message }) == true else { return nil }
        return job
    }
    func createMedia(_ role: String) {
        let prompt = draft.text.trimmed
        guard ["image_gen", "video_gen"].contains(role), serviceEnabled(role), !prompt.isEmpty,
              draft.files.isEmpty, draft.quotes.isEmpty, generatingID == nil, !mediaBusy.contains(currentID),
              visibleMedia?.terminal != false, activeID == nil || inEnterprise(currentID) else { return }
        guard prompt.count <= 4000 else { error = HiError.limit.localizedDescription; return }
        let line = ChatLine(body: VisibleMessage(.user, prompt))
        let job = EnterpriseMediaJob(id: UUID().uuidString, role: role, message: line.id, status: "unknown")
        var thread = current ?? Conversation(title: String(prompt.prefix(36)), id: currentID, cloud: true)
        thread.lines.append(line); thread.touch()
        var shelf = enterprise
        if let i = shelf.threads.firstIndex(where: { $0.id == thread.id }) { shelf.threads[i] = thread }
        else { shelf.threads.append(thread) }
        var jobs = shelf.mediaJobs ?? [:]
        jobs[thread.id] = job; shelf.mediaJobs = jobs
        do {
            try commit(shelf, account: true)
            activeID = thread.id
            if thread.id == freshID { freshID = Identifier.make() }
            drafts.removeValue(forKey: thread.id)
            if thread.pending { synchronize() }
            mediaRequest("create", job: job, prompt: prompt)
        } catch { self.error = HiError.message(error) }
    }

    func mediaRequest(_ operation: String, job: EnterpriseMediaJob, prompt: String? = nil) {
        let thread = currentID, context = generation, api = self.api
        guard visibleMedia?.id == job.id, serviceEnabled(job.role), mediaBusy.insert(thread).inserted else { return }
        Task {
            defer { if context == generation { mediaBusy.remove(thread) } }
            do {
                struct Reply: Decodable { let status: String; let requestId: String; let url: URL? }
                let data = try await authorized { account in
                    var body = ["requestId": job.id, "operation": operation, "role": job.role]
                    body["prompt"] = prompt
                    let request = api.http.request(Server.api(account.origin).appending(path: "media-jobs"), token: account.access, json: try JSONEncoder().encode(body))
                    return try await api.http.data(request, limit: 16384)
                }
                try check(context)
                let result = try JSONDecoder().decode(Reply.self, from: data)
                guard result.requestId == job.id, enterprise.mediaJobs?[thread]?.id == job.id, serviceEnabled(job.role),
                      enterprise.threads.contains(where: { $0.id == thread && !$0.removing && $0.lines.contains(where: { $0.id == job.message }) }) else { return }
                var shelf = enterprise
                shelf.mediaJobs?[thread]?.status = result.status
                try commit(shelf, account: true)
                if operation == "download", result.status == "done", let url = result.url, url.scheme == "https",
                   url.user == nil, url.password == nil, thread == currentID, communicationActive {
                    await UIApplication.shared.open(url)
                }
            } catch { if context == generation { self.error = HiError.message(error) } }
        }
    }
}
