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
    /// 그림을 오려 다른 슬라이드에 붙여도 그림이 이어진다.
    func testCutPictureToOtherSlide() throws {
        let p = try Presentation(data: Data(contentsOf: fixtures.appendingPathComponent("4-ops.pptx")))
        let pic = try XCTUnwrap(p.shapes(1).first { $0.kind == .picture }), n = try XCTUnwrap(p.node(1, pic.path)), links = p.links(1)
        try p.delete(1, pic.path)
        let at = try p.insert(3, n, links: links)
        let q = try Presentation(data: p.serialized()), s = try XCTUnwrap(q.shapes(3).first { $0.path == at })
        XCTAssertEqual(s.kind, .picture)
        let xml = String(decoding: try q.package.zip.read(q.slides[3]), as: UTF8.self)
        let id = try XCTUnwrap(xml.range(of: #"r:embed="[^"]+""#, options: .regularExpression).map { String(xml[$0].dropFirst(9).dropLast()) })
        XCTAssertTrue(q.links(3)[id]?.type.hasSuffix("image") ?? false, "\(id) \(q.links(3))")
        try p.serialized().write(to: URL(fileURLWithPath: "/tmp/cut.pptx"))
    }
}
