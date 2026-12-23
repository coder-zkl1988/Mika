import Foundation

@main enum TrialTests {
    static func main() throws {
        precondition(Trial.localTunnel(name: "utun0", ipv4: 0x0A070101))
        precondition(Trial.localTunnel(name: "utun18", ipv4: 0x0A070101))
        precondition(!Trial.localTunnel(name: "en0", ipv4: 0x0A070101))
        precondition(!Trial.localTunnel(name: "utun", ipv4: 0x0A070101))
        precondition(!Trial.localTunnel(name: "utun0", ipv4: 0x0A070001))
        precondition(!Trial.localTunnel(name: "utun0", ipv4: 0x0A070109))
        let request = Trial.Request(rows: 20)
        let screen = Trial.Request(rows: 32, readScreen: true)
        precondition(Trial.request(request.url, from: Trial.hostID) == request)
        precondition(Trial.request(screen.url, from: Trial.hostID) == screen)
        precondition(Trial.request(request.url, from: nil) == nil)
        precondition(Trial.request(request.url, from: Trial.boardID) == nil)
        precondition(Trial.request(request.url.appending(path: "extra"), from: Trial.hostID) == nil)
        precondition(Trial.request(Trial.Request(rows: 40).url, from: Trial.hostID) == nil)
        precondition(Trial.request(Trial.Request(rows: 11).url, from: Trial.hostID) == nil)
        let battery = Trial.Supply(onOpen: .battery, active: .battery, beforeReply: .battery, interrupted: false)
        precondition(battery.onBattery)
        for value in [Trial.Power.charging, .full, .unknown] {
            precondition(!Trial.Supply(onOpen: .battery, active: value, beforeReply: .battery, interrupted: false).onBattery)
            precondition(!Trial.Supply(onOpen: .battery, active: .battery, beforeReply: value, interrupted: false).onBattery)
        }
        precondition(!Trial.Supply(onOpen: .battery, active: .battery, beforeReply: .battery, interrupted: true).onBattery)
        let resumed = Trial.Supply(onOpen: .charging, active: .battery, beforeReply: .battery, interrupted: false)
        let resumedReply = Trial.Receipt(id: request.id, sum: 210, supply: resumed)
        precondition(Trial.receipt(resumedReply.url, from: Trial.boardID, matching: request, age: .seconds(3))?.supply == resumed)
        precondition(resumed.onBattery)
        let reply = Trial.Receipt(id: request.id, sum: 210, supply: battery)
        let marked = Trial.Receipt(id: screen.id, sum: screen.expected, supply: battery, marker: 582371)
        precondition(Trial.receipt(marked.url, from: Trial.boardID, matching: screen, age: .seconds(10)) == marked)
        let missing = Trial.Receipt(id: screen.id, sum: screen.expected, supply: battery)
        precondition(Trial.receipt(missing.url, from: Trial.boardID, matching: screen, age: .seconds(10)) == nil)
        let unrequested = Trial.Receipt(id: request.id, sum: request.expected, supply: battery, marker: 582371)
        precondition(Trial.receipt(unrequested.url, from: Trial.boardID, matching: request, age: .seconds(10)) == nil)
        let wrong = Trial.Receipt(id: request.id, sum: 209, supply: battery)
        precondition(Trial.receipt(reply.url, from: Trial.boardID, matching: request, age: .seconds(3)) == reply)
        precondition(Trial.receipt(wrong.url, from: Trial.boardID, matching: request, age: .seconds(3)) == nil)
        precondition(Trial.receipt(reply.url, from: nil, matching: request, age: .seconds(3)) == nil)
        precondition(Trial.receipt(reply.url, from: Trial.boardID, matching: request, age: Trial.ttl) == nil)
        precondition(Trial.receipt(reply.url, from: Trial.boardID, matching: request, age: .seconds(-1)) == nil)
        precondition(Trial.receipt(reply.url, from: Trial.boardID, matching: Trial.Request(), age: .seconds(1)) == nil)
        func record(_ mode: String) -> RunEvidence {
            var result = RunEvidence(id: request.id, initiated: mode, started: .now, initialPowerOff: true,
                devRoute: false, bridgePresent: true, rows: 20)
            result.leftForeground = true
            result.returned = true
            result.status = "verified"
            result.output = 210
            result.elapsed = 2.2
            result.endPowerOff = true
            result.boardPowerOff = true
            return result
        }
        precondition(!record("mac-control").independent)
        var manual = record("manual")
        precondition(manual.independent && !manual.readConfirmed)
        manual.boardPowerOff = false
        precondition(manual.roundTrip && !manual.independent)
        manual.boardPowerOff = true
        manual.endPowerOff = false
        precondition(!manual.independent)
        manual.endPowerOff = true
        manual.leftForeground = false
        precondition(!manual.independent)
        manual.leftForeground = true
        manual.elapsed = 45
        precondition(!manual.independent)
        var read = record("manual-screen")
        precondition(!read.readConfirmed)
        read.screen = "matched"
        precondition(!read.readConfirmed)
        read.cleanup = "confirmed"
        precondition(!read.readConfirmed)
        read.backgroundGranted = true
        read.backgroundSample = 1.4
        let restored = try JSONDecoder().decode(RunEvidence.self, from: JSONEncoder().encode(read))
        precondition(restored.readConfirmed)
        read.output = 211
        precondition(!read.readConfirmed)
        precondition(DeveloperIssue(code: "ERR_PHONE_DDI_REQUIRED: detail") == .ddi)
        precondition(DeveloperIssue(code: "ERR_PHONE_TUNNEL") == .tunnel)
        precondition(DeveloperIssue(code: "ERR_PHONE_RUNNER_NOT_INSTALLED") == .runner)
        precondition(DeveloperIssue(code: "other content") == .unknown)
        let challenge = try StandaloneReceipt.Challenge()
        let ticket = try StandaloneReceipt.make(id: challenge.id, publicKey: challenge.publicKey)
        precondition(challenge.accepts(ticket))
        let different = try StandaloneReceipt.make(id: UUID(), publicKey: challenge.publicKey)
        precondition(!challenge.accepts(different))
        precondition(!challenge.accepts("invalid"))
        let next = try StandaloneReceipt.Challenge()
        precondition(!next.accepts(ticket))
        print("Trial checks passed")
    }
}
