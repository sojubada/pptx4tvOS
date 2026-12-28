import XCTest
@testable import OfficeCore

final class SlideOpsTests: XCTestCase {
    private func open() throws -> Presentation { try Presentation(data: Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../App/Resources/blank.pptx"))) }
    private func save(_ p: Presentation, _ n: String) throws {
        let d = p.serialized(); _ = try Presentation.digest(d)
        if let o = ProcessInfo.processInfo.environment["SLIDE_OUT"] { try d.write(to: URL(fileURLWithPath: "\(o)/\(n).pptx")) }
    }
    private func type(_ p: Presentation, _ i: Int, _ path: [Int], _ t: String, _ f: (TextEditorModel) -> Void = { _ in }) throws { let (b, d) = p.text(i, .shape(path)), m = TextEditorModel(blocks: b, dialect: d); m.paste(t); f(m); try p.setText(i, .shape(path), m.blocks, d) }
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!

    func testShapes() throws {
        let p = try open(); func s(_ q: [Int]) -> SlideShape { p.shapes(0).first { $0.path == q }! }
        var a = try p.add(0, .rect); let n0 = p.shapes(0).count
        try p.rotate(0, a, to: 30); XCTAssertEqual(s(a).rotation, 30); try p.flip(0, a, horizontal: true); try p.gradient(0, a, 0x112233, 0xFFFFFF, angle: 45); try p.outline(0, a, color: .some(0xFF0000), width: 3, dash: "dash"); try p.effect(0, a, "shadow"); try p.geometry(0, a, "hexagon"); try p.setAlt(0, a, "설명"); XCTAssertEqual(p.alt(0, a), "설명")
        try p.look(0, a, 5); let l = p.copyLook(0, a)
        let b = try p.add(0, .ellipse); try p.pasteLook(0, b, l); try p.setFrame(0, b, Box(x: 10, y: 20, w: 100, h: 50), rotation: 0); let c = try p.add(0, .roundRect); try p.setFrame(0, c, Box(x: 300, y: 200, w: 60, h: 60), rotation: 0)
        try p.setFrame(0, a, Box(x: 150, y: 300, w: 80, h: 40), rotation: 0)
        try p.align(0, [s(a), s(b), s(c)], .top); XCTAssertEqual(s(a).frame.y, 20, accuracy: 0.1); XCTAssertEqual(s(c).frame.y, 20, accuracy: 0.1)
        try p.align(0, [s(a), s(b), s(c)], .across); XCTAssertEqual(s(a).frame.x, 165, accuracy: 0.2)
        a = try p.step(0, a, forward: true); XCTAssertEqual(s(a).frame.x, 165, accuracy: 0.2)
        let now = p.shapes(0).filter { $0.placeholder == nil }, g = try p.group(0, now); XCTAssertEqual(s(g).kind, .group); XCTAssertEqual(p.shapes(0).filter { $0.path.count == 2 }.count, 3)
        let inner = p.shapes(0).filter { $0.path.count == 2 }.map(\.frame); try save(p, "group"); try p.ungroup(0, g); XCTAssertEqual(p.shapes(0).count, n0 + 2); XCTAssertEqual(p.shapes(0).filter { $0.placeholder == nil }.map(\.frame), inner)
        _ = p.undo(current: 0); XCTAssertEqual(p.shapes(0).filter { $0.path.count == 2 }.count, 3)
    }
    func testTable() throws {
        let p = try open(), t = try p.addTable(0, rows: 3, cols: 3); func s() -> SlideShape { p.shapes(0).first { $0.path == t }! }
        for r in 0..<3 { for c in 0..<3 { let (b, d) = p.text(0, .cell(t, r, c)), m = TextEditorModel(blocks: b, dialect: d); m.insert("\(r)\(c)"); try p.setText(0, .cell(t, r, c), m.blocks, d) } }
        func cell(_ r: Int, _ c: Int) -> String { p.text(0, .cell(t, r, c)).blocks.compactMap { $0.para?.string }.joined(separator: "/") }
        try p.addRow(0, t, at: 0, below: true); XCTAssertEqual(s().rows.count, 4); XCTAssertEqual(cell(1, 0), ""); XCTAssertEqual(cell(2, 0), "10"); try p.addCol(0, t, at: 1, right: true); XCTAssertEqual(s().cols.count, 4); XCTAssertEqual(cell(0, 3), "02")
        try p.mergeCells(0, t, rows: 2...3, cols: 0...1); XCTAssertEqual(cell(2, 0), "10/11/20/21"); XCTAssertThrowsError(try p.removeRow(0, t, at: 3)); try p.tableStyle(0, t, Presentation.tableStyles[5].id); try p.shadeCell(0, t, 0...0, 3...3, 0xFFFF00); try p.borderCell(0, t, 1...1, 0...3, 0xFF0000, width: 2); try p.sizeCell(0, t, row: 0, height: 60, col: 0, width: 200); XCTAssertEqual(s().rows[0], 60); try p.anchorCell(0, t, 0...0, 0...3, "ctr"); try save(p, "table")
        try p.splitCell(0, t, 2, 0); try p.removeRow(0, t, at: 1); try p.removeCol(0, t, at: 2); XCTAssertEqual(s().cols.count, 3); XCTAssertEqual(s().rows.count, 3)
    }
    func testInsertAndLinks() throws {
        let p = try open(); _ = try p.addSlide(after: 0); let q = try p.addPicture(1, Self.png, ext: "png", name: "점", w: 400, h: 200); let s = p.shapes(1).first { $0.path == q }!; XCTAssertEqual(s.kind, .picture)
        try p.setCrop(1, s, [0.25, 0, 0.25, 0]); XCTAssertEqual(p.shapes(1).first { $0.path == q }!.frame.w, s.frame.w / 2, accuracy: 0.5); XCTAssertEqual(p.crop(1, q)[0], 0.25); try p.replacePicture(1, q, Self.png, ext: "png")
        let c = try p.addChart(0, .example(.line)), part = try XCTUnwrap(p.chartPart(0, c)); var spec = try XCTUnwrap(p.chart(part)); spec.kind = .bar; spec.title = "새 제목"; try p.setChart(0, part, spec); XCTAssertEqual(p.chart(part)?.kind, .bar)
        try p.setLink(1, q, "https://example.com"); XCTAssertEqual(p.link(1, q), "https://example.com"); try p.setLink(1, q, "#1"); XCTAssertEqual(p.link(1, q), "#1"); try p.setLink(1, q, ""); XCTAssertNil(p.link(1, q)); XCTAssertThrowsError(try p.setLink(1, q, "#9")); try p.setLink(1, q, "#1")
        let t = try p.add(0, .textBox); try type(p, 0, t, "바꿀 글 바꿀") { m in
            m.selectAll(); var f = StylePatch(); f.font = "바탕"; f.vert = 1; f.spacing = 2; f.highlight = .some(0xFFFF00); f.shadow = true; f.strike = true; f.underlineKind = "wave"; m.apply(f)
            var z = ParaPatch(align: .distribute, list: .custom(bullet: false, format: "circleNumDbPlain", text: "")); z.line = .multiple(1.5); z.before = 6; z.after = 3; m.apply(z)
            XCTAssertEqual(m.currentStyle.font, "바탕"); XCTAssertEqual(m.currentStyle.highlight, 0xFFFF00); XCTAssertEqual(m.currentParaStyle.line, .multiple(1.5)); XCTAssertEqual(m.currentParaStyle.align, .distribute); XCTAssertEqual(m.currentParaStyle.before, 6)
        }
        try p.setBody(0, t, [("anchor", "ctr"), ("vert", "eaVert"), ("numCol", "2")]); XCTAssertEqual(p.bodyPr(0, t)?.attr("numCol"), "2")
        XCTAssertEqual(try p.replaceText("바꿀", "바뀐", at: 0), 2); XCTAssertEqual(p.shapes(0).first { $0.path == t }!.text, "바뀐 글 바뀐"); _ = p.undo(current: 0); XCTAssertEqual(p.shapes(0).first { $0.path == t }!.text, "바꿀 글 바꿀"); _ = p.redo(current: 0)
        try save(p, "insert")
    }
    func testSlidesAndDesign() throws {
        let p = try open(); try type(p, 0, p.shapes(0)[0].path, "제목 글"); let l = p.layouts(0); _ = try p.addSlide(after: 0, layout: l[1].part); _ = try p.addSlide(after: 1, layout: l[1].part)
        try p.hide(1, true); XCTAssertTrue(p.isHidden(1)); try p.setNotes(0, "첫 노트\n둘째 줄"); XCTAssertEqual(p.notes(0), "첫 노트\n둘째 줄"); try p.setNotes(0, "고침"); XCTAssertEqual(p.notes(0), "고침"); try p.setNotes(2, "셋째")
        try p.setLayout(0, l[3].part); XCTAssertEqual(p.layoutPart(0), l[3].part); XCTAssertTrue(p.shapes(0).contains { $0.text == "제목 글" }); XCTAssertGreaterThan(p.shapes(0).count, 2); try p.reset(0)
        try p.setFooter(number: true, date: "2026-12-28", footer: "바닥", slides: [0, 1, 2], at: 0); XCTAssertEqual(p.footer(2).text, "바닥"); XCTAssertTrue(p.footer(1).number); try p.setFooter(number: false, date: nil, footer: nil, slides: [1], at: 0); XCTAssertFalse(p.footer(1).number)
        try p.setPalette(1, at: 0); try p.setFonts(2, at: 0); try p.setBackground(.gradient(0xDDEBF7, 0xFFFFFF), slides: [0], at: 0); try p.setBackground(.color(0xFFF2CC), slides: [1], at: 0); try p.setBackground(.picture(Self.png, "png"), slides: [2], at: 0)
        XCTAssertEqual(try p.moveSlide(2, to: 0), 0); try save(p, "design"); let w = p.width; try p.setSize(720, 540, at: 0); XCTAssertEqual(p.width, 720); XCTAssertEqual(p.height, 540); try save(p, "size"); _ = p.undo(current: 0); XCTAssertEqual(p.width, w)
        for (n, f) in Presentation.templates { let d = try f(open().serialized()), q = try Presentation(data: d); XCTAssertGreaterThan(q.slides.count, 3, n); try save(q, "본-" + n) }
    }
    func testAnimation() throws {
        XCTAssertEqual(Presentation.motion("M 0 0 L 0.25 -0.1 L 0.5 0 E").map(\.0), [0, 0.25, 0.5]); XCTAssertEqual(Presentation.motion("M 0,0 C 0.1,0 0.2,0.1 0.3,0.1 Z").count, 14); XCTAssertEqual(Presentation.motion("M 0 0 L 1.0E-2 0").last!.0, 0.01, accuracy: 1e-9)
        let p = try open(), a = try p.add(0, .rect), id = p.shapes(0).first { $0.path == a }!.id
        let xml = """
        <p:timing xmlns:p="\(Presentation.nsP)"><p:tnLst><p:par><p:cTn id="1" dur="indefinite" restart="never" nodeType="tmRoot"><p:childTnLst><p:seq concurrent="1" nextAc="seek"><p:cTn id="2" dur="indefinite" nodeType="mainSeq"><p:childTnLst>
        <p:par><p:cTn id="3" fill="hold"><p:stCondLst><p:cond delay="indefinite"/></p:stCondLst><p:childTnLst><p:par><p:cTn id="4" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst><p:par><p:cTn id="5" presetID="2" presetClass="entr" presetSubtype="8" fill="hold" nodeType="clickEffect"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst><p:set><p:cBhvr><p:cTn id="6" dur="1" fill="hold"/><p:tgtEl><p:spTgt spid="\(id)"/></p:tgtEl></p:cBhvr></p:set><p:anim><p:cBhvr><p:cTn id="7" dur="750" fill="hold"/><p:tgtEl><p:spTgt spid="\(id)"/></p:tgtEl></p:cBhvr></p:anim></p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par>
        <p:par><p:cTn id="8" fill="hold"><p:stCondLst><p:cond delay="750"/></p:stCondLst><p:childTnLst><p:par><p:cTn id="9" presetID="8" presetClass="emph" fill="hold" nodeType="afterEffect"><p:stCondLst><p:cond delay="250"/></p:stCondLst><p:childTnLst><p:animRot by="21600000"><p:cBhvr><p:cTn id="10" dur="2000"/><p:tgtEl><p:spTgt spid="\(id)"/></p:tgtEl></p:cBhvr></p:animRot></p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par>
        </p:childTnLst></p:cTn></p:seq></p:childTnLst></p:cTn></p:par></p:tnLst></p:timing>
        """
        var d = try p.package.xml(p.slides[0]); d.root = d.root.with(children: d.root.children + [XNode("p:transition", [("spd", "slow"), ("advTm", "3000")], [XNode("p:push", [("dir", "u")])]), try XDocument(Data(xml.utf8)).root]); try p.edit(at: 0) { try p.package.zip.write(p.slides[0], d.data()) }
        let t = p.transition(0); XCTAssertEqual(t.kind, .push); XCTAssertEqual(t.dir, "u"); XCTAssertEqual(t.auto, 3); XCTAssertEqual(t.seconds, 1)
        let (c, auto) = p.effects(0); XCTAssertFalse(auto); XCTAssertEqual(c.count, 1); XCTAssertEqual(c[0].map(\.cls), [.entr, .emph]); XCTAssertEqual(c[0][0].motion, .fly("l")); XCTAssertEqual(c[0][0].seconds, 0.75); XCTAssertEqual(c[0][1].motion, .spin(360)); XCTAssertEqual(c[0][1].delay, 1)
        let base = try XCTUnwrap(p.layer(0, base: true) { $0 != a[0] }), top = try XCTUnwrap(p.layer(0, base: false) { $0 == a[0] }); XCTAssertEqual(try Presentation(data: top).shapes(0).count, 1); XCTAssertEqual(try Presentation(data: base).shapes(0).count, p.shapes(0).count - 1)
        if let o = ProcessInfo.processInfo.environment["SLIDE_OUT"] { try top.write(to: URL(fileURLWithPath: "\(o)/layer.pptx")); try base.write(to: URL(fileURLWithPath: "\(o)/base.pptx")) }
    }
}
