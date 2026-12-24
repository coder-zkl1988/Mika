import XCTest
@testable import WanDot

final class EnterpriseRouteTests: XCTestCase {
    func testOnlySupportedAvailableRoutesInPriorityOrder() throws {
        let wire = #"{"version":1,"revision":"r1","routes":[{"role":"vision","kind":"model","routeId":"second","priority":2,"enabled":true},{"role":"vision","kind":"model","routeId":"first","priority":1,"enabled":true},{"role":"asr","kind":"tool","routeId":"asr","enabled":false}]}"#
        let catalog = try JSONDecoder().decode(EnterpriseRoutes.self, from: Data(wire.utf8))
        XCTAssertEqual(catalog.candidates("vision", kind: "model").map(\.routeId), ["first", "second"])
        XCTAssertTrue(catalog.candidates("asr", kind: "tool").isEmpty)
        XCTAssertTrue(EnterpriseRoutes(version: 2, revision: "r1", routes: catalog.routes).candidates("vision", kind: "model").isEmpty)
    }
}
