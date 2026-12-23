import Foundation

/// 파워포인트 메모. 두 가지 형식이 있다.
///  - 옛 형식(ppt/comments + commentAuthors.xml): 2007 부터 지금까지 모든 파워포인트가 읽는다. 답글은 p15:threadingInfo 로 잇는다.
///  - 새 형식(authors.xml + p188:cmLst): Microsoft 365 가 쓴다. 답글·해결이 있다.
/// 한 문서에 두 형식을 섞지 않는다. 새 형식이 이미 들어 있는 문서에만 새 형식으로 쓴다.
struct SlideMemo {
    struct Item { var id: String; var author: String; var date: Date?; var text: String }
    var items: [Item]
    /// 화면에 표를 놓을 자리(슬라이드 pt).
    var x: Double, y: Double
    var done = false
    var modern = false
    var id: String { items[0].id }
}

extension Presentation {
    fileprivate static let p188 = "http://schemas.microsoft.com/office/powerpoint/2018/8/main"
    fileprivate static let relModern = "http://schemas.microsoft.com/office/2018/10/relationships/comments", relModernAuthors = "http://schemas.microsoft.com/office/2018/10/relationships/authors"
    fileprivate static let p15 = "http://schemas.microsoft.com/office/powerpoint/2012/main"
    fileprivate static let P = "http://schemas.openxmlformats.org/presentationml/2006/main"
    /// 옛 형식의 자리 단위: 1/576 인치.
    fileprivate static let posUnit = 8.0

    /// 이 문서가 새 형식을 쓰는가.
    var usesModernMemos: Bool { package.related(mainPart, "authors") != nil }
    private func commentPart(_ i: Int) -> String? { package.related(slides[i], "comments") }

    func memos(_ i: Int) -> [SlideMemo] {
        guard let part = commentPart(i), let d = package.xmlIfPresent(part) else { return [] }
        var out: [SlideMemo] = []
        if d.root.attrs.contains(where: { $0.value == Self.p188 }) {
            var who: [String: String] = [:]
            for a in package.related(mainPart, "authors").flatMap({ package.xmlIfPresent($0) })?.root.all("author") ?? [] { if let id = a.attr("id") { who[id] = a.attr("name") ?? "" } }
            func item(_ n: XNode) -> SlideMemo.Item {
                .init(id: n.attr("id") ?? "", author: n.attr("authorId").flatMap { who[$0] } ?? "", date: MemoDate.parse(n.attr("created"), local: false),
                      text: n.child("txBody")?.all("p").map { p in p.elements.map { $0.local == "br" ? "\n" : $0.child("t")?.allText ?? "" }.joined() }.joined(separator: "\n") ?? "")
            }
            for c in d.root.all("cm") {
                var m = SlideMemo(items: [item(c)] + (c.child("replyLst")?.all("reply").map(item) ?? []), x: 8, y: 8, done: c.attr("status") == "resolved", modern: true)
                // 개체에 달린 메모면 그 개체 옆에.
                if let mk = c.first(where: { ["spMk", "picMk", "graphicFrameMk", "grpSpMk", "cxnSpMk"].contains($0.local) }), let sid = mk.attr("id"), let s = shapes(i).first(where: { $0.id == sid }) { m.x = s.frame.x + s.frame.w; m.y = s.frame.y }
                out.append(m)
            }
        } else {
            var who: [String: String] = [:]
            for a in package.related(mainPart, "commentAuthors").flatMap({ package.xmlIfPresent($0) })?.root.all("cmAuthor") ?? [] { if let id = a.attr("id") { who[id] = a.attr("name") ?? "" } }
            var at: [String: Int] = [:]
            for c in d.root.all("cm") {
                let a = c.attr("authorId") ?? "", id = a + ":" + (c.attr("idx") ?? "")
                let it = SlideMemo.Item(id: id, author: who[a] ?? "", date: MemoDate.parse(c.attr("dt"), local: true), text: (c.child("text")?.allText ?? "").replacingOccurrences(of: "\r\n", with: "\n"))
                if let p = c.first(where: { $0.local == "parentCm" }), let k = at[(p.attr("authorId") ?? "") + ":" + (p.attr("idx") ?? "")] { out[k].items.append(it); at[id] = k; continue }
                at[id] = out.count
                func v(_ k: String) -> Double { (c.child("pos")?.attr(k).flatMap(Double.init) ?? 10) / Self.posUnit }
                out.append(SlideMemo(items: [it], x: v("x"), y: v("y")))
            }
        }
        return out
    }
    func memoThreads() -> [MemoThread] {
        slides.indices.flatMap { i in memos(i).map { m in
            MemoThread(id: "\(i)|\(m.id)", place: "\(i + 1)번 슬라이드", quote: "", items: m.items.map { MemoItem(id: $0.id, author: $0.author, date: $0.date, text: $0.text) }, done: m.done, canResolve: m.modern)
        } }
    }
    static func spot(_ id: String) -> (slide: Int, memo: String)? {
        guard let k = id.firstIndex(of: "|"), let i = Int(id[..<k]) else { return nil }
        return (i, String(id[id.index(after: k)...]))
    }

    // MARK: 고치기 — 꾸러미를 바로 고치므로 되돌리기에 그대로 실린다

    /// 새 메모. shape 를 주면 그 개체에 단다. parent 를 주면 답글이다.
    func addMemo(_ i: Int, _ raw: String, author: String, shape: [Int]? = nil, parent: String? = nil) throws {
        let text = TextEditorModel.cleanMultiline(raw)
        try editMemos(at: i) { package in
            let part = commentPart(i)
            if usesModernMemos { try addModern(&package, i, part, text, author, shape, parent) } else { try addClassic(&package, i, part, text, author, shape, parent) }
        }
    }
    private func addClassic(_ out: inout OfficePackage, _ i: Int, _ part: String?, _ text: String, _ author: String, _ shape: [Int]?, _ parent: String?) throws {
        // 작성자: 번호와 그 사람이 마지막으로 쓴 메모 번호를 센다.
        let dir = (mainPart as NSString).deletingLastPathComponent
        let ap = out.related(mainPart, "commentAuthors") ?? dir + "/commentAuthors.xml"
        var ad = out.xmlIfPresent(ap) ?? XDocument(root: XNode("p:cmAuthorLst", [("xmlns:p", Self.P)]))
        var kids = ad.root.children
        let id: String, idx: Int
        if let k = kids.firstIndex(where: { $0.local == "cmAuthor" && $0.attr("name") == author }) {
            let a = kids[k].copy()
            id = a.attr("id") ?? "0"; idx = (a.attr("lastIdx").flatMap(Int.init) ?? 0) + 1
            a.set("lastIdx", String(idx)); kids[k] = a
        } else {
            let ids = kids.compactMap { $0.attr("id").flatMap(Int.init) }, n = (ids.max() ?? -1) + 1
            id = String(n); idx = 1
            kids.append(XNode(ad.root.prefix + "cmAuthor", [("id", id), ("name", author), ("initials", MemoText.initials(author)), ("lastIdx", "1"), ("clrIdx", String(n % 8))]))
        }
        ad.root = ad.root.with(children: kids)
        try out.zip.write(ap, ad.data())
        if out.related(mainPart, "commentAuthors") == nil { try out.addRel(mainPart, type: "commentAuthors", target: ap) }
        try out.setContentType(ap, "application/vnd.openxmlformats-officedocument.presentationml.commentAuthors+xml")

        let cp = part ?? freeMemoPart(out, dir + "/comments/comment")
        var d = out.xmlIfPresent(cp) ?? XDocument(root: XNode("p:cmLst", [("xmlns:a", "http://schemas.openxmlformats.org/drawingml/2006/main"), ("xmlns:r", "http://schemas.openxmlformats.org/officeDocument/2006/relationships"), ("xmlns:p", Self.P)]))
        let q = d.root.prefix
        var list = d.root.children
        var pos = XNode(q + "pos", [("x", "10"), ("y", "10")]), at = list.count
        var threading = XNode("p15:threadingInfo", [("xmlns:p15", Self.p15), ("timeZoneBias", String(-TimeZone.current.secondsFromGMT() / 60))])
        if let parent {
            let pp = parent.split(separator: ":").map(String.init)
            guard pp.count == 2, let k = list.firstIndex(where: { $0.local == "cm" && $0.attr("authorId") == pp[0] && $0.attr("idx") == pp[1] }) else { throw ZipError("답글을 달 메모를 찾지 못했습니다") }
            pos = list[k].child("pos") ?? pos
            threading = threading.with(children: [XNode("p15:parentCm", [("authorId", pp[0]), ("idx", pp[1])])])
            at = k + 1
            while at < list.count, let u = list[at].first(where: { $0.local == "parentCm" }), u.attr("authorId") == pp[0], u.attr("idx") == pp[1] { at += 1 }
        } else {
            var spot = (x: 1.25, y: 1.25)
            if let shape, let s = shapes(i).first(where: { $0.path == shape }) { spot = (max(0, s.frame.x + s.frame.w - 4), max(0, s.frame.y - 4)) }
            // 같은 자리에 겹치지 않게 조금씩 비킨다.
            let used = memos(i)
            while used.contains(where: { abs($0.x - spot.x) < 6 && abs($0.y - spot.y) < 6 }) { spot.x += 14; spot.y += 14 }
            pos = XNode(q + "pos", [("x", String(Int((spot.x * Self.posUnit).rounded()))), ("y", String(Int((spot.y * Self.posUnit).rounded())))])
        }
        let cm = XNode(q + "cm", [("authorId", id), ("dt", MemoDate.text(Date(), local: true, suffix: ".000")), ("idx", String(idx))], [pos, XNode(q + "text", [], [XNode(text: text)]),
            XNode(q + "extLst", [], [XNode(q + "ext", [("uri", "{C676402C-5697-4E1C-873F-D02D1690AC5C}")], [threading])])])
        list.insert(cm, at: at)
        d.root = d.root.with(children: list)
        try out.zip.write(cp, d.data())
        if part == nil { try out.addRel(slides[i], type: "comments", target: cp) }
        try out.setContentType(cp, "application/vnd.openxmlformats-officedocument.presentationml.comments+xml")
    }
    private func addModern(_ out: inout OfficePackage, _ i: Int, _ part: String?, _ text: String, _ author: String, _ shape: [Int]?, _ parent: String?) throws {
        guard let ap = out.related(mainPart, "authors"), var ad = out.xmlIfPresent(ap) else { throw ZipError("메모 작성자 명단을 읽지 못했습니다") }
        let id: String
        if let a = ad.root.all("author").first(where: { $0.attr("name") == author }), let v = a.attr("id") { id = v } else {
            id = MemoText.guid()
            ad.root = ad.root.with(children: ad.root.children + [XNode(ad.root.prefix + "author", [("id", id), ("name", author), ("initials", MemoText.initials(author)), ("userId", author), ("providerId", "None")])])
            try out.zip.write(ap, ad.data())
        }
        let dir = (mainPart as NSString).deletingLastPathComponent
        let cp = part ?? freeMemoPart(out, dir + "/comments/modernComment_")
        var d = out.xmlIfPresent(cp) ?? XDocument(root: XNode("p188:cmLst", [("xmlns:a", "http://schemas.openxmlformats.org/drawingml/2006/main"), ("xmlns:r", "http://schemas.openxmlformats.org/officeDocument/2006/relationships"), ("xmlns:p188", Self.p188)]))
        let q = d.root.prefix, a = d.prefix(forNamespaceSuffix: "drawingml/2006/main") ?? "a:"
        let head = [("id", MemoText.guid()), ("authorId", id), ("created", MemoDate.text(Date(), local: false, suffix: ".000"))]
        if let parent {
            guard let c = d.root.all("cm").first(where: { $0.attr("id") == parent }) else { throw ZipError("답글을 달 메모를 찾지 못했습니다") }
            let r = XNode(q + "reply", head, [Self.memoBody(q, a, text)])
            var kids = c.children
            if let k = kids.firstIndex(where: { $0.local == "replyLst" }) { kids[k] = kids[k].with(children: kids[k].children + [r]) }
            else { kids.insert(XNode(q + "replyLst", [], [r]), at: kids.firstIndex { $0.local == "txBody" } ?? kids.count) }
            let n = c.with(children: kids); n.set("status", nil)
            d.root = d.root.with(children: d.root.children.map { $0 === c ? n : $0 })
        } else {
            let sld = package.xmlIfPresent(slides[i])?.root
            let cid = sld?.first(where: { $0.local == "creationId" })?.attr("val") ?? "0"
            let rels = package.rels(mainPart)
            let sid = package.xmlIfPresent(mainPart)?.root.child("sldIdLst")?.all("sldId").first { $0.prefixedAttr("id").flatMap { rels[$0]?.target } == slides[i] }?.attrs.first { $0.name == "id" }?.value ?? "256"
            let pc = "http://schemas.microsoft.com/office/powerpoint/2013/main/command", ac = "http://schemas.microsoft.com/office/drawing/2013/main/command"
            let base = [XNode("pc:docMk", [("xmlns:pc", pc)]), XNode("pc:sldMk", [("xmlns:pc", pc), ("cId", cid), ("sldId", sid)])]
            var mk = XNode("pc:sldMkLst", [("xmlns:pc", pc)], base)
            if let shape, let s = shapes(i).first(where: { $0.path == shape }), shape.count == 1 {
                let tag = ["pic": "picMk", "graphicFrame": "graphicFrameMk", "grpSp": "grpSpMk", "cxnSp": "cxnSpMk"][node(i, shape)?.local ?? ""] ?? "spMk"
                var at = [("id", s.id)]
                if let g = node(i, shape)?.first(where: { $0.local == "creationId" })?.attr("id") { at.append(("creationId", g)) }
                mk = XNode("ac:deMkLst", [("xmlns:ac", ac)], base + [XNode("ac:" + tag, at)])
            }
            d.root = d.root.with(children: d.root.children + [XNode(q + "cm", head, [mk, Self.memoBody(q, a, text)])])
        }
        try out.zip.write(cp, d.data())
        if part == nil { try out.addRel(slides[i], type: Self.relModern, target: cp) }
        try out.setContentType(cp, "application/vnd.ms-powerpoint.comments+xml")
    }
    private static func memoBody(_ q: String, _ a: String, _ text: String) -> XNode {
        XNode(q + "txBody", [], [XNode(a + "bodyPr"), XNode(a + "lstStyle")] + text.components(separatedBy: "\n").map { l in
            XNode(a + "p", [], l.isEmpty ? [] : [XNode(a + "r", [], [XNode(a + "rPr", [("lang", "ko-KR")]), XNode(a + "t", [], [XNode(text: l)])])])
        })
    }
    private func freeMemoPart(_ p: OfficePackage, _ stem: String) -> String { var n = 1; while p.zip.contains("\(stem)\(n).xml") { n += 1 }; return "\(stem)\(n).xml" }

    /// 한 마디를 고치거나(text) 지운다(nil). 첫 마디를 지우면 답글도 함께.
    func setMemo(_ i: Int, _ id: String, _ text: String?) throws {
        guard let part = commentPart(i), var d = package.xmlIfPresent(part) else { return }
        let q = d.root.prefix, a = d.prefix(forNamespaceSuffix: "drawingml/2006/main") ?? "a:"
        let clean = text.map(TextEditorModel.cleanMultiline)
        try editMemos(at: i) { package in
            if usesModernMemos {
                func fix(_ n: XNode) -> XNode? {
                    guard n.attr("id") == id else {
                        guard let k = n.children.firstIndex(where: { $0.local == "replyLst" }) else { return n }
                        let r = n.children[k].children.compactMap { $0.attr("id") == id ? fix($0) : $0 }
                        var kids = n.children
                        if r.isEmpty { kids.remove(at: k) } else { kids[k] = kids[k].with(children: r) }
                        return n.with(children: kids)
                    }
                    guard let clean else { return nil }
                    return n.with(children: n.children.map { $0.local == "txBody" ? Self.memoBody(q, a, clean) : $0 })
                }
                d.root = d.root.with(children: d.root.children.compactMap { $0.local == "cm" ? fix($0) : $0 })
            } else {
                func key(_ n: XNode?) -> String { (n?.attr("authorId") ?? "") + ":" + (n?.attr("idx") ?? "") }
                d.root = d.root.with(children: d.root.children.compactMap { n in
                    guard n.local == "cm" else { return n }
                    if key(n) == id { return clean.map { t in n.with(children: n.children.map { $0.local == "text" ? $0.with(children: [XNode(text: t)]) : $0 }) } }
                    if clean == nil, let p = n.first(where: { $0.local == "parentCm" }), key(p) == id { return nil }
                    return n
                })
            }
            if d.root.all("cm").isEmpty {       // 빈 목록은 남기지 않는다
                for (rid, r) in package.rels(slides[i]) where r.target == part { try package.removeRel(slides[i], id: rid) }
                package.zip.remove(part); try package.setContentType(part, nil)
            } else { try package.zip.write(part, d.data()) }
        }
    }
    func resolveMemo(_ i: Int, _ id: String, _ on: Bool) throws {
        guard usesModernMemos, let part = commentPart(i), var d = package.xmlIfPresent(part) else { return }
        try editMemos(at: i) { package in
            d.root = d.root.with(children: d.root.children.map { n in
                guard n.attr("id") == id else { return n }
                let c = n.copy(); c.set("status", on ? "resolved" : nil); return c
            })
            try package.zip.write(part, d.data())
        }
    }
}
