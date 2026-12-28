import XCTest
@testable import OfficeCore

final class PlanTests: XCTestCase {
    func testPlan() throws {
        let p = try Presentation(data: Data(contentsOf: fixtures.appendingPathComponent("5-show.pptx")))
        let a = p.plan(0, key: "k"); print(a.layers.map { "\($0.shape ?? "-") \($0.paras.map { "\($0)" } ?? "")" }, a.clicks.count, a.transition)
        XCTAssertEqual(a.clicks.count, 3); XCTAssertEqual(a.layers.count, 5); XCTAssertEqual(a.transition.kind, .fade); XCTAssertFalse(a.auto)
        let b = p.plan(1, key: "k"); print(b.clicks, b.transition)
        XCTAssertEqual(b.clicks.count, 2); XCTAssertEqual(b.transition.kind, .push)
        XCTAssertTrue(p.isHidden(2)); XCTAssertEqual(p.plan(3, key: "k").links.first?.to, "#1"); XCTAssertEqual(p.plan(4, key: "k").transition.auto, 1.5)
        for (n, l) in a.layers.enumerated() { try l.bytes.write(to: URL(fileURLWithPath: "/tmp/plan-\(n).pptx")) }
        XCTAssertFalse(p.loops); try p.setLoop(true, at: 0); XCTAssertTrue(try Presentation(data: p.serialized()).loops)
    }
}
