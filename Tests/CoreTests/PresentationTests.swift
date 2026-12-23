import XCTest
@testable import OfficeCore

let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures")
func out(_ n: String, _ d: Data) throws {
    guard let dir = ProcessInfo.processInfo.environment["OFFICE_OUT"] else { return }
    try d.write(to: URL(fileURLWithPath: dir).appendingPathComponent(n))
}

final class PresentationTests: XCTestCase {
    func open() throws -> Presentation { try Presentation(data: Data(contentsOf: fixtures.appendingPathComponent("1-sample.pptx"))) }

    func testShapes() throws {
        let p = try open()
        XCTAssertEqual(p.slides.count, 3); XCTAssertEqual(p.width, 960, accuracy: 0.1)
        let a = p.shapes(0)
        XCTAssertEqual(a.map(\.title), ["제목", "부제목"]); XCTAssertGreaterThan(a[0].frame.w, 100)
        let c = p.shapes(2)
        XCTAssertEqual(c.map(\.kind), [.text, .text, .picture, .chart, .group, .text])
        XCTAssertEqual(c[5].path.count, 2); XCTAssertEqual(c[5].frame.x, 5.3 * 72, accuracy: 1)
        XCTAssertTrue(c[0].hit(100, 100)); XCTAssertFalse(c[0].hit(10, 10))
    }
    func testTextInheritsAndSaves() throws {
        let p = try open()
        let (b, d) = p.text(0, .shape(p.shapes(0)[0].path))
        XCTAssertEqual(b[0].para?.string, "애플TV 발표 편집기"); XCTAssertEqual(b[0].para?.style.align, .center); XCTAssertGreaterThan(b[0].para!.style.base.size, 30)
        let m = TextEditorModel(blocks: b, dialect: d)
        m.moveToDocumentEdge(end: true, extend: false); m.insert("!"); m.newline(); m.insert("둘째 줄")
        m.selectWord(at: Pos(path: [1], offset: 0)); m.apply(StylePatch(bold: true, size: 20, color: .some(0xD95B2B)))
        try p.setText(0, .shape(p.shapes(0)[0].path), m.blocks, d)
        XCTAssertEqual(p.shapes(0)[0].text, "애플TV 발표 편집기! 둘째 줄")
        let (b1, d1) = p.text(1, .shape(p.shapes(1)[1].path)); XCTAssertEqual(d1.labels(b1)[[0]], "•")
        // 빈 자리에 글 넣기
        let n = try p.addSlide(after: 1); XCTAssertEqual(n, 2); XCTAssertEqual(p.slides.count, 4)
        let t = TextTarget.shape(p.shapes(2)[0].path); let (b2, d2) = p.text(2, t)
        let m2 = TextEditorModel(blocks: b2, dialect: d2); m2.insert("새 슬라이드"); try p.setText(2, t, m2.blocks, d2)
        XCTAssertEqual(p.shapes(2)[0].text, "새 슬라이드")
        XCTAssertEqual(p.undo(current: 2), 2); XCTAssertEqual(p.shapes(2)[0].text, "")
        XCTAssertEqual(p.redo(current: 2), 2)
        let data = p.serialized(); try out("deck.pptx", data)
        XCTAssertEqual(try Presentation.digest(data).hasPrefix("슬라이드 4"), true)
    }
    func testObjectsAndSlides() throws {
        let p = try open()
        var s = p.shapes(2)[0]
        try p.setFrame(2, s.path, Box(x: 50, y: 60, w: 200, h: 100), rotation: 15)
        s = p.shapes(2)[0]; XCTAssertEqual(s.frame, Box(x: 50, y: 60, w: 200, h: 100)); XCTAssertEqual(s.rotation, 15)
        for (k, x) in p.shapes(2).enumerated() where x.path.count == 1 {
            try p.setFrame(2, x.path, Box(x: 10 + Double(k), y: 20, w: 100, h: 80), rotation: 0)
            XCTAssertEqual(p.shapes(2)[k].frame.x, 10 + Double(k), accuracy: 0.01)
        }
        for k in [Presentation.NewShape.textBox, .rect, .ellipse, .rightArrow, .line] {
            let path = try p.add(2, k); XCTAssertNotNil(p.node(2, path)); if k != .textBox { try p.setFill(2, path, 0x3366CC) }
        }
        let n = p.shapes(2).count
        let dup = try p.duplicate(2, p.shapes(2)[0].path); XCTAssertEqual(p.shapes(2).count, n + 1)
        let front = try p.reorder(2, p.shapes(2)[0].path, front: true); XCTAssertEqual(front, dup)
        try p.delete(2, front); XCTAssertEqual(p.shapes(2).count, n)
        let d = try p.duplicateSlide(2); XCTAssertEqual(d, 3); XCTAssertEqual(p.shapes(3).count, n)
        XCTAssertEqual(try p.moveSlide(3, by: -3), 0); XCTAssertEqual(p.shapes(0).count, n)
        try p.deleteSlide(1); XCTAssertEqual(p.slides.count, 3)
        XCTAssertFalse(p.layouts(0).isEmpty)
        try out("objects.pptx", p.serialized())
        while p.undo(current: 0) != nil {}
        XCTAssertFalse(p.isDirty)
        XCTAssertEqual(p.serialized(), try open().serialized())
        try p.deleteSlide(0); try p.deleteSlide(0); XCTAssertThrowsError(try p.deleteSlide(0))
    }
    func testLookAndPasteAcrossSlides() throws {
        let p = try open()
        XCTAssertEqual(p.look(0, .shape(p.shapes(0)[0].path)).anchor, "ctr")
        let r = try p.add(1, .rect); try p.setFill(1, r, 0x3366CC)
        let l = p.look(1, .shape(r)); XCTAssertEqual(l.fill, 0x3366CC); XCTAssertEqual(l.anchor, "ctr")
        XCTAssertNil(p.look(1, .shape(try p.add(1, .textBox))).fill)
        // 3번 장의 개체(그림·차트 포함)를 1번 장에 붙인다.
        let before = p.shapes(0).filter { $0.path.count == 1 }.count, src = p.shapes(2).filter { $0.path.count == 1 }
        for x in src { _ = try p.insert(0, p.node(2, x.path)!, from: 2) }
        XCTAssertEqual(p.shapes(0).filter { $0.path.count == 1 }.count, before + src.count)
        let data = p.serialized(); try out("pasted.pptx", data); _ = try Presentation.digest(data)
    }

    func memoRound(_ p: Presentation, _ name: String) throws {
        let before = p.serialized(), had = p.memoThreads().count
        let sh = p.shapes(0)[0].path
        try p.addMemo(0, "제목을 더 짧게\n둘째 줄 <&>", author: "홍길동", shape: sh)
        let id = p.memos(0).last!.id
        try p.addMemo(0, "줄였습니다", author: "Kim Lee", parent: id)
        try p.addMemo(0, "좋습니다", author: "홍길동", parent: id)
        try p.addMemo(1, "여기 그림 필요", author: "Kim Lee")
        XCTAssertEqual(p.memoThreads().count, had + 2)
        XCTAssertEqual(p.memos(0).last!.items.map(\.text), ["제목을 더 짧게\n둘째 줄 <&>", "줄였습니다", "좋습니다"]); XCTAssertEqual(p.memos(0).last!.items.map(\.author), ["홍길동", "Kim Lee", "홍길동"])
        let d = p.serialized(); try out(name, d)
        let r = try Presentation(data: d)
        XCTAssertEqual(try Presentation.digest(d), try Presentation.digest(r.serialized())); XCTAssertEqual(MemoText.digest(r.memoThreads()), MemoText.digest(p.memoThreads()))
        let t = r.memos(0).last!
        try r.setMemo(0, t.items[1].id, "고친 답글"); XCTAssertEqual(r.memos(0).last!.items[1].text, "고친 답글")
        try r.setMemo(0, t.items[2].id, nil); XCTAssertEqual(r.memos(0).last!.items.count, 2)
        if r.usesModernMemos { try r.resolveMemo(0, t.id, true); XCTAssertTrue(r.memos(0).last!.done) }
        try out("2-" + name, r.serialized())
        try r.setMemo(0, t.id, nil); try r.setMemo(1, r.memos(1).last!.id, nil)
        XCTAssertEqual(r.memoThreads().count, had)
        _ = try r.duplicateSlide(0); XCTAssertEqual(r.memos(1).count, 0)
        for _ in 0..<4 { XCTAssertNotNil(p.undo(current: 0)) }
        XCTAssertEqual(p.serialized(), before)
        XCTAssertThrowsError(try p.addMemo(0, "x", author: "a", parent: "9:9")); XCTAssertFalse(p.canUndo)
    }
    func testMemosClassic() throws { try memoRound(open(), "memo.pptx") }
    func testMemosModern() throws {
        // Microsoft 365 가 쓰는 새 형식이 든 문서를 흉내 낸다.
        var k = try OfficePackage(data: Data(contentsOf: fixtures.appendingPathComponent("1-sample.pptx")))
        let ns = "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:p188=\"http://schemas.microsoft.com/office/powerpoint/2018/8/main\""
        try k.zip.write("ppt/authors.xml", Data("<p188:authorLst \(ns)><p188:author id=\"{11111111-1111-1111-1111-111111111111}\" name=\"Office User\" initials=\"OU\" userId=\"u\" providerId=\"AD\"/></p188:authorLst>".utf8))
        try k.addRel("ppt/presentation.xml", type: "http://schemas.microsoft.com/office/2018/10/relationships/authors", target: "ppt/authors.xml")
        try k.setContentType("ppt/authors.xml", "application/vnd.ms-powerpoint.authors+xml")
        let slide = Presentation.firstSlide(k)
        try k.zip.write("ppt/comments/modernComment_100_0.xml", Data("<p188:cmLst \(ns)><p188:cm id=\"{22222222-2222-2222-2222-222222222222}\" authorId=\"{11111111-1111-1111-1111-111111111111}\" created=\"2026-12-01T01:02:03.456\"><pc:sldMkLst xmlns:pc=\"http://schemas.microsoft.com/office/powerpoint/2013/main/command\"><pc:docMk/><pc:sldMk cId=\"0\" sldId=\"256\"/></pc:sldMkLst><p188:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang=\"ko-KR\"/><a:t>오피스에서 단 메모</a:t></a:r></a:p></p188:txBody></p188:cm></p188:cmLst>".utf8))
        try k.addRel(slide, type: "http://schemas.microsoft.com/office/2018/10/relationships/comments", target: "ppt/comments/modernComment_100_0.xml")
        try k.setContentType("ppt/comments/modernComment_100_0.xml", "application/vnd.ms-powerpoint.comments+xml")
        let p = try Presentation(data: k.zip.serialized())
        XCTAssertTrue(p.usesModernMemos); XCTAssertEqual(p.memos(0).first?.items[0].text, "오피스에서 단 메모"); XCTAssertEqual(p.memos(0).first?.items[0].author, "Office User")
        try memoRound(p, "memo-modern.pptx")
    }
}
extension Presentation { static func firstSlide(_ k: OfficePackage) -> String { try! Presentation(data: k.zip.serialized()).slides[0] } }
