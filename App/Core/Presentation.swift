import Foundation

struct Box: Equatable {
    var x = 0.0, y = 0.0, w = 0.0, h = 0.0
    var midX: Double { x + w / 2 }
    var midY: Double { y + h / 2 }
    func contains(_ px: Double, _ py: Double) -> Bool { px >= x && px <= x + w && py >= y && py <= y + h }
}

/// 슬라이드 위의 개체 하나. 좌표는 포인트(1/72인치).
struct SlideShape {
    enum Kind { case text, picture, table, chart, group, line, other }
    /// 슬라이드 나무(spTree)에서의 자리. 묶음 안이면 길이가 2 이상.
    var path: [Int]
    var id: String
    var name: String
    var kind: Kind
    var frame: Box
    var rotation = 0.0
    var placeholder: String?
    var text = ""
    var editable = false
    /// 표의 칸 크기(열 너비, 행 높이).
    var cols: [Double] = [], rows: [Double] = []

    /// 개체를 고를 때 쓰는 화면 이름.
    var title: String {
        switch placeholder ?? "" {
        case "title", "ctrTitle": return "제목"
        case "subTitle": return "부제목"
        case "body", "obj": return "본문"
        default: break
        }
        switch kind {
        case .text: return text.isEmpty ? "도형" : "글상자"
        case .picture: return "그림"
        case .table: return "표"
        case .chart: return "차트"
        case .group: return "묶음"
        case .line: return "선"
        case .other: return "개체"
        }
    }
    func hit(_ px: Double, _ py: Double) -> Bool {
        // 돌아간 개체는 점을 거꾸로 돌려 본다.
        let r = -rotation * .pi / 180, dx = px - frame.midX, dy = py - frame.midY
        let x = frame.midX + dx * cos(r) - dy * sin(r), y = frame.midY + dx * sin(r) + dy * cos(r)
        var b = frame
        if b.w < 8 { b.x -= 4; b.w += 8 }
        if b.h < 8 { b.y -= 4; b.h += 8 }
        return b.contains(x, y)
    }
}

enum TextTarget: Equatable { case shape([Int]), cell([Int], Int, Int) }

final class Presentation {
    var package: OfficePackage
    let mainPart: String
    private(set) var width = 720.0, height = 540.0
    private(set) var slides: [String] = []
    private var undoStack: [(OfficePackage, Int, Int)] = [], redoStack: [(OfficePackage, Int, Int)] = []
    private(set) var revision = 0
    var counter = 0, saved = 0
    var cache: [String: (crc: UInt32, doc: XDocument)] = [:]
    static let emu = 12700.0
    private var nested = false

    init(data: Data) throws {
        package = try OfficePackage(data: data)
        guard let m = package.mainPart(), let d = package.xmlIfPresent(m), d.root.local == "presentation" else { throw ZipError("파워포인트 문서(pptx)가 아닙니다") }
        mainPart = m
        reload()
        guard !slides.isEmpty else { throw ZipError("슬라이드가 없는 문서입니다") }
    }
    func reload() {
        let rels = package.rels(mainPart)
        let sz = doc(mainPart)?.root.child("sldSz")
        width = (sz?.attr("cx").flatMap(Double.init) ?? 9_144_000) / Self.emu; height = (sz?.attr("cy").flatMap(Double.init) ?? 6_858_000) / Self.emu
        slides = doc(mainPart)?.root.child("sldIdLst")?.all("sldId").compactMap { $0.prefixedAttr("id").flatMap { rels[$0]?.target } } ?? []
    }

    var isDirty: Bool { revision != saved }
    func markSaved() { saved = revision }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    func serialized() -> Data { package.zip.serialized() }

    // MARK: 부분 읽기

    func doc(_ part: String) -> XDocument? {
        guard let e = package.zip.entries.first(where: { $0.name == part }) else { return nil }
        if let c = cache[part], c.crc == e.crc { return c.doc }
        guard let d = try? package.xml(part) else { return nil }
        if cache.count > 60 { cache.removeAll() }
        cache[part] = (e.crc, d)
        return d
    }
    func layoutPart(_ slide: Int) -> String? { package.related(slides[slide], "slideLayout") }
    struct Context { let layout: XNode?; let master: XNode?; let theme: XNode?; let map: [String: String] }
    func context(_ i: Int) -> Context {
        let lp = layoutPart(i), mp = lp.flatMap { package.related($0, "slideMaster") }
        let master = mp.flatMap { doc($0)?.root }, layout = lp.flatMap { doc($0)?.root }
        var map: [String: String] = [:]
        for a in master?.child("clrMap")?.attrs ?? [] { map[a.name] = a.value }
        for r in [layout, doc(slides[i])?.root] {
            for a in r?.path("clrMapOvr", "overrideClrMapping")?.attrs ?? [] { map[a.name] = a.value }
        }
        return Context(layout: layout, master: master, theme: mp.flatMap { package.related($0, "theme") }.flatMap { doc($0)?.root }, map: map)
    }

    // MARK: 개체

    func tree(_ root: XNode?) -> XNode? { root?.path("cSld", "spTree") }
    static func props(_ n: XNode) -> (nv: XNode?, ph: XNode?) {
        let nv = n.elements.first { $0.local.hasPrefix("nv") && $0.local.hasSuffix("Pr") }
        return (nv?.child("cNvPr"), nv?.child("nvPr")?.child("ph"))
    }
    static func match(_ ph: XNode, in tree: XNode?) -> XNode? {
        guard let tree else { return nil }
        let type = ph.attr("type") ?? "obj", idx = ph.attr("idx")
        let all = tree.elements.compactMap { n in props(n).ph.map { (n, $0) } }
        if let idx, let h = all.first(where: { $0.1.attr("idx") == idx }) { return h.0 }
        func same(_ t: String) -> Bool {
            t == type || (["title", "ctrTitle"].contains(t) && ["title", "ctrTitle"].contains(type))
                || (["body", "obj", "subTitle"].contains(t) && ["body", "obj", "subTitle", "pic", "chart", "tbl", "dgm", "media"].contains(type))
        }
        return all.first { ($0.1.attr("type") ?? "obj") == type }?.0 ?? all.first { same($0.1.attr("type") ?? "obj") }?.0
    }
    static func xfrm(_ n: XNode) -> XNode? { n.child("xfrm") ?? n.path("spPr", "xfrm") ?? n.path("grpSpPr", "xfrm") }
    static func box(_ x: XNode?, _ o: String = "off", _ e: String = "ext") -> Box? {
        guard let a = x?.child(o), let b = x?.child(e) else { return nil }
        func v(_ n: XNode, _ k: String) -> Double { (n.attr(k).flatMap(Double.init) ?? 0) / emu }
        return Box(x: v(a, "x"), y: v(a, "y"), w: v(b, "cx"), h: v(b, "cy"))
    }

    func shapes(_ i: Int) -> [SlideShape] {
        guard let t = tree(doc(slides[i])?.root) else { return [] }
        let ctx = context(i)
        let lt = tree(ctx.layout), mt = tree(ctx.master)
        var out: [SlideShape] = []
        func walk(_ parent: XNode, _ prefix: [Int], _ map: (Box) -> Box) {
            for (k, n) in parent.children.enumerated() where n.kind == .element {
                guard ["sp", "pic", "graphicFrame", "grpSp", "cxnSp"].contains(n.local) else { continue }
                let (nv, ph) = Self.props(n)
                if Num.on(nv.flatMap { $0.attr("hidden") }.map { XNode("x", [("val", $0)]) }) == true { continue }
                var x = Self.xfrm(n)
                if x?.child("off") == nil, let ph {
                    let l = Self.match(ph, in: lt)
                    x = l.flatMap(Self.xfrm)
                    if x?.child("off") == nil { x = (l.flatMap { Self.props($0).ph } ?? ph).attr("type").flatMap { _ in Self.match(l.flatMap { Self.props($0).ph } ?? ph, in: mt) }.flatMap(Self.xfrm) ?? Self.match(ph, in: mt).flatMap(Self.xfrm) }
                }
                guard let raw = Self.box(x) else { continue }
                var s = SlideShape(path: prefix + [k], id: nv?.attr("id") ?? "", name: nv?.attr("name") ?? "", kind: .other, frame: map(raw))
                s.rotation = (x?.attr("rot").flatMap(Double.init) ?? 0) / 60000
                s.placeholder = ph.map { $0.attr("type") ?? "obj" }
                switch n.local {
                case "pic": s.kind = .picture
                case "cxnSp": s.kind = .line
                case "sp":
                    s.kind = .text; s.editable = true
                    s.text = n.child("txBody")?.all("p").map { $0.children.map { $0.child("t")?.allText ?? "" }.joined() }.joined(separator: " ") ?? ""
                case "graphicFrame":
                    if let tbl = n.path("graphic", "graphicData", "tbl") {
                        s.kind = .table; s.editable = true
                        s.cols = tbl.child("tblGrid")?.all("gridCol").map { ($0.attr("w").flatMap(Double.init) ?? 0) / Self.emu } ?? []
                        s.rows = tbl.all("tr").map { ($0.attr("h").flatMap(Double.init) ?? 0) / Self.emu }
                        s.frame.h = max(s.frame.h, s.rows.reduce(0, +))
                    } else { s.kind = n.first(where: { $0.local == "chart" }) != nil ? .chart : .other }
                default:
                    s.kind = .group
                    out.append(s)
                    let ch = Self.box(x, "chOff", "chExt") ?? raw
                    let kx = ch.w > 0 ? raw.w / ch.w : 1, ky = ch.h > 0 ? raw.h / ch.h : 1
                    walk(n, s.path) { b in map(Box(x: raw.x + (b.x - ch.x) * kx, y: raw.y + (b.y - ch.y) * ky, w: b.w * kx, h: b.h * ky)) }
                    continue
                }
                out.append(s)
            }
        }
        walk(t, []) { $0 }
        return out
    }

    // MARK: 고치기

    /// 고치는 일은 모두 이 문을 지난다. 되돌리기는 꾸러미 값을 통째로 들고 있다(항목 바이트는 나눠 쓴다).
    func edit(at slide: Int, _ f: () throws -> Void) rethrows {
        if nested { return try f() }
        nested = true; defer { nested = false }
        let before = package
        do { try f() } catch { package = before; reload(); throw error }
        undoStack.append((before, slide, revision))
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack = []
        counter += 1; revision = counter
        reload()
    }
    /// 메모처럼 다른 파일에서 꾸러미를 고칠 때.
    func editMemos(at slide: Int, _ f: (inout OfficePackage) throws -> Void) throws {
        var p = package
        try f(&p)
        try edit(at: slide) { package = p }
    }
    /// 되돌리고 그때 보던 슬라이드 번호를 돌려준다.
    func undo(current: Int) -> Int? {
        guard let (p, s, r) = undoStack.popLast() else { return nil }
        redoStack.append((package, current, revision)); package = p; revision = r; reload()
        return min(s, slides.count - 1)
    }
    func redo(current: Int) -> Int? {
        guard let (p, s, r) = redoStack.popLast() else { return nil }
        undoStack.append((package, current, revision)); package = p; revision = r; reload()
        return min(s, slides.count - 1)
    }

    static func replace(_ n: XNode, _ path: ArraySlice<Int>, _ f: (XNode) -> XNode?) -> XNode {
        guard let k = path.first, n.children.indices.contains(k) else { return n }
        var kids = n.children
        if path.count == 1 { if let r = f(kids[k]) { kids[k] = r } else { kids.remove(at: k) } }
        else { kids[k] = replace(kids[k], path.dropFirst(), f) }
        return n.with(children: kids)
    }
    func writeTree(_ i: Int, _ f: (XNode) -> XNode) throws {
        guard var d = doc(slides[i]), let c = d.root.child("cSld"), let t = c.child("spTree") else { throw ZipError("슬라이드를 읽지 못했습니다") }
        let nc = c.with(children: c.children.map { $0 === t ? f(t) : $0 })
        d.root = d.root.with(children: d.root.children.map { $0 === c ? nc : $0 })
        try package.zip.write(slides[i], d.data())
    }
    func node(_ i: Int, _ path: [Int]) -> XNode? {
        var n = tree(doc(slides[i])?.root)
        for k in path { n = n.flatMap { $0.children.indices.contains(k) ? $0.children[k] : nil } }
        return n
    }
    func prefixes(_ i: Int) -> (p: String, a: String) {
        let d = doc(slides[i])
        return (d?.root.prefix ?? "p:", d?.prefix(forNamespaceSuffix: "drawingml/2006/main") ?? d?.prefix(forNamespaceSuffix: "drawingml/main") ?? "a:")
    }

    func setFrame(_ i: Int, _ path: [Int], _ b: Box, rotation: Double) throws {
        guard path.count == 1 else { throw ZipError("묶음 안의 개체는 묶음째 옮겨 주십시오") }
        let (p, a) = prefixes(i)
        func e(_ v: Double) -> String { String(Int((v * Self.emu).rounded())) }
        try edit(at: i) {
            try writeTree(i) { t in Self.replace(t, path[...]) { n in
                let frame = n.local == "graphicFrame"
                let old = Self.xfrm(n)
                let x = old?.copy() ?? XNode((frame ? p : a) + "xfrm")
                let off = XNode(a + "off", [("x", e(b.x)), ("y", e(b.y))]), ext = XNode(a + "ext", [("cx", e(max(b.w, 0))), ("cy", e(max(b.h, 0)))])
                x.children = [off, ext] + x.elements.filter { !["off", "ext"].contains($0.local) }
                x.set("rot", rotation == 0 ? nil : String(Int((rotation * 60000).rounded())))
                if frame { return n.with(children: old == nil ? n.children : n.children.map { $0 === old ? x : $0 }) }
                let holder = n.local == "grpSp" ? "grpSpPr" : "spPr"
                return n.with(children: n.children.map { c in
                    guard c.local == holder else { return c }
                    return c.with(children: [x] + c.children.filter { $0.local != "xfrm" })
                })
            } }
        }
    }
    func delete(_ i: Int, _ path: [Int]) throws {
        try edit(at: i) { try writeTree(i) { t in Self.replace(t, path[...]) { _ in nil } } }
    }
    /// 앞으로(뒤로) 보낸다. 새 자리를 돌려준다.
    func reorder(_ i: Int, _ path: [Int], front: Bool) throws -> [Int] {
        guard path.count == 1, let n = node(i, path) else { return path }
        var at = path[0]
        try edit(at: i) { try writeTree(i) { t in
            var kids = t.children
            kids.remove(at: path[0])
            if front { at = (kids.lastIndex { ["sp", "pic", "graphicFrame", "grpSp", "cxnSp"].contains($0.local) } ?? kids.count - 1) + 1 }
            else { at = kids.firstIndex { ["sp", "pic", "graphicFrame", "grpSp", "cxnSp"].contains($0.local) } ?? min(2, kids.count) }
            kids.insert(n, at: at)
            return t.with(children: kids)
        } }
        return [at]
    }
    func nextID(_ t: XNode) -> Int {
        var m = 1
        t.walk { if $0.local == "cNvPr", let v = $0.attr("id").flatMap(Int.init) { m = max(m, v) } }
        return m + 1
    }
    func append(_ i: Int, _ make: @escaping (Int) -> XNode) throws -> [Int] {
        var at = 0
        try edit(at: i) { try writeTree(i) { t in
            var kids = t.children
            at = kids.lastIndex { $0.local == "extLst" } ?? kids.count
            kids.insert(make(nextID(t)), at: at)
            return t.with(children: kids)
        } }
        return [at]
    }
    func duplicate(_ i: Int, _ path: [Int]) throws -> [Int] {
        guard path.count == 1, let n = node(i, path) else { return path }
        return try append(i) { id in
            var next = id
            func renew(_ x: XNode) -> XNode {
                let c = x.with(children: x.children.map(renew))
                if x.local == "cNvPr" { c.set("id", String(next)); next += 1 }
                if x.local == "off", x.attr("x") != nil { return c }
                return c
            }
            let c = renew(n)
            // 겹쳐 보이지 않게 조금 비켜 놓는다.
            for h in c.children where ["spPr", "grpSpPr", "xfrm"].contains(h.local) {
                let x = h.local == "xfrm" ? h : h.child("xfrm")
                if let off = x?.child("off") {
                    off.set("x", String((Int(off.attr("x") ?? "") ?? 0) + 228_600)); off.set("y", String((Int(off.attr("y") ?? "") ?? 0) + 228_600))
                }
            }
            return c
        }
    }
    /// 다른 장의 개체를 옮겨 온다. 그림·차트가 가리키는 부분은 이 장의 관계에 새로 이어 준다.
    func insert(_ i: Int, _ n: XNode, from src: Int) throws -> [Int] { try insert(i, n, links: links(src)) }
    /// 그 슬라이드가 쓰는 그림·링크 표. 오려 둔 개체는 원래 슬라이드가 바뀌거나 지워져도 이것으로 이어 붙인다.
    func links(_ i: Int) -> [String: OfficePackage.Rel] { package.rels(slides[min(i, slides.count - 1)]) }
    func insert(_ i: Int, _ n: XNode, links theirs: [String: OfficePackage.Rel]) throws -> [Int] {
        let ours = links(i)
        var at = 0
        try edit(at: i) {
            var made: [String: String] = [:]
            func relink(_ x: XNode) throws -> XNode {
                let c = x.with(children: try x.children.map(relink))
                for (k, a) in c.attrs.enumerated() where a.name.hasPrefix("r:") && !a.value.isEmpty {
                    guard let r = theirs[a.value] else { continue }
                    if let o = ours[a.value], o.target == r.target, o.type == r.type { continue }
                    guard !r.external else { c.attrs[k].value = ""; continue }
                    if made[a.value] == nil { made[a.value] = try package.addRel(slides[i], type: r.type, target: r.target) }
                    c.attrs[k].value = made[a.value]!
                }
                return c
            }
            let linked = try relink(n)
            try writeTree(i) { t in
                var id = nextID(t)
                func renew(_ x: XNode) -> XNode { let c = x.with(children: x.children.map(renew)); if x.local == "cNvPr" { c.set("id", String(id)); id += 1 }; return c }
                var kids = t.children
                at = kids.lastIndex { $0.local == "extLst" } ?? kids.count
                kids.insert(renew(linked), at: at)
                return t.with(children: kids)
            }
        }
        return [at]
    }
    enum NewShape: String { case textBox, rect, roundRect, ellipse, rightArrow, line }
    func add(_ i: Int, _ kind: NewShape) throws -> [Int] {
        let (p, a) = prefixes(i)
        func e(_ v: Double) -> String { String(Int((v * Self.emu).rounded())) }
        let line = kind == .line
        let b = kind == .textBox ? Box(x: width * 0.3, y: height * 0.42, w: width * 0.4, h: 44)
            : line ? Box(x: width * 0.3, y: height * 0.5, w: width * 0.4, h: 0) : Box(x: width * 0.38, y: height * 0.36, w: width * 0.24, h: height * 0.28)
        let geom = kind == .textBox ? "rect" : kind.rawValue
        return try append(i) { id in
            let xf = XNode(a + "xfrm", [], [XNode(a + "off", [("x", e(b.x)), ("y", e(b.y))]), XNode(a + "ext", [("cx", e(b.w)), ("cy", e(b.h))])])
            let accent = XNode(a + "solidFill", [], [XNode(a + "schemeClr", [("val", "accent1")])])
            var sp = [xf, XNode(a + "prstGeom", [("prst", geom)], [XNode(a + "avLst")])]
            if kind == .textBox { sp.append(XNode(a + "noFill")) }
            else if line { sp.append(XNode(a + "ln", [("w", "38100")], [accent])) }
            else { sp += [accent, XNode(a + "ln", [], [XNode(a + "noFill")])] }
            let names = ["textBox": "글상자", "rect": "사각형", "roundRect": "둥근 사각형", "ellipse": "타원", "rightArrow": "화살표", "line": "선"]
            let nv = XNode(p + "cNvPr", [("id", String(id)), ("name", "\(names[kind.rawValue] ?? "") \(id)")])
            if line {
                return XNode(p + "cxnSp", [], [XNode(p + "nvCxnSpPr", [], [nv, XNode(p + "cNvCxnSpPr"), XNode(p + "nvPr")]), XNode(p + "spPr", [], sp)])
            }
            let body = XNode(p + "txBody", [], [
                XNode(a + "bodyPr", kind == .textBox ? [("wrap", "square"), ("rtlCol", "0")] : [("rtlCol", "0"), ("anchor", "ctr")], kind == .textBox ? [XNode(a + "spAutoFit")] : []),
                XNode(a + "lstStyle"),
                XNode(a + "p", [], [XNode(a + "pPr", kind == .textBox ? [] : [("algn", "ctr")]),
                                    XNode(a + "endParaRPr", [("lang", "ko-KR"), ("sz", "2400")], kind == .textBox ? [] : [XNode(a + "solidFill", [], [XNode(a + "schemeClr", [("val", "lt1")])])])])])
            return XNode(p + "sp", [], [XNode(p + "nvSpPr", [], [nv, XNode(p + "cNvSpPr", kind == .textBox ? [("txBox", "1")] : []), XNode(p + "nvPr")]), XNode(p + "spPr", [], sp), body])
        }
    }
    /// 도형 채우기 색(nil = 채우지 않음).
    func setFill(_ i: Int, _ path: [Int], _ color: UInt32?) throws {
        let (_, a) = prefixes(i)
        let fills = ["noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill"]
        try edit(at: i) { try writeTree(i) { t in Self.replace(t, path[...]) { n in
            let line = n.local == "cxnSp"
            let f = color.map { XNode(a + "solidFill", [], [XNode(a + "srgbClr", [("val", Num.hex($0))])]) } ?? XNode(a + "noFill")
            return n.with(children: n.children.map { c in
                guard c.local == "spPr" else { return c }
                if line {
                    let ln = c.child("ln") ?? XNode(a + "ln", [("w", "38100")])
                    let new = ln.with(children: [f] + ln.children.filter { !fills.contains($0.local) })
                    return c.with(children: c.children.filter { $0.local != "ln" } + [new])
                }
                var kids = c.children.filter { !fills.contains($0.local) }
                kids.insert(f, at: (kids.lastIndex { ["xfrm", "prstGeom", "custGeom"].contains($0.local) } ?? -1) + 1)
                return c.with(children: kids)
            })
        } } }
    }

    // MARK: 글

    func body(_ i: Int, _ t: TextTarget) -> XNode? {
        switch t {
        case .shape(let p): return node(i, p)?.child("txBody")
        case .cell(let p, let r, let c):
            let rows = node(i, p)?.path("graphic", "graphicData", "tbl")?.all("tr") ?? []
            guard rows.indices.contains(r) else { return nil }
            let cells = rows[r].all("tc")
            return cells.indices.contains(c) ? cells[c].child("txBody") : nil
        }
    }
    /// 글을 고치는 동안 제자리와 같아 보이게 할 바탕색과 세로 맞춤("t"·"ctr"·"b"). 바탕이 없으면 nil.
    func look(_ i: Int, _ t: TextTarget) -> (fill: UInt32?, anchor: String) {
        let ctx = context(i), colors = SchemeColors(theme: ctx.theme, map: ctx.map)
        func paint(_ n: XNode?) -> UInt32? { colors.color(in: n?.child("solidFill")) ?? colors.color(in: n?.path("gradFill", "gsLst")?.child("gs")) }
        switch t {
        case .shape(let p):
            guard let n = node(i, p) else { return (nil, "t") }
            var chain = [n]
            if let ph = Self.props(n).ph {
                let l = Self.match(ph, in: tree(ctx.layout))
                chain += [l, Self.match(l.flatMap { Self.props($0).ph } ?? ph, in: tree(ctx.master))].compactMap { $0 }
            }
            let anchor = chain.lazy.compactMap { $0.path("txBody", "bodyPr")?.attr("anchor") }.first ?? "t"
            for x in chain {
                guard let sp = x.child("spPr") else { continue }
                if sp.child("noFill") != nil { return (nil, anchor) }
                if let c = paint(sp) { return (c, anchor) }
            }
            if let r = n.path("style", "fillRef"), (r.attr("idx") ?? "0") != "0" { return (colors.color(in: r), anchor) }
            return (nil, anchor)
        case .cell(let p, let r, let c):
            let rows = node(i, p)?.path("graphic", "graphicData", "tbl")?.all("tr") ?? []
            guard rows.indices.contains(r), case let cells = rows[r].all("tc"), cells.indices.contains(c) else { return (nil, "t") }
            return (paint(cells[c].child("tcPr")), cells[c].child("tcPr")?.attr("anchor") ?? "t")
        }
    }
    /// 글 편집에 넘길 문단들과 말씨(서식 규칙).
    func text(_ i: Int, _ t: TextTarget) -> (blocks: [Block], dialect: DrawingDialect) {
        let ctx = context(i), a = prefixes(i).a
        let colors = SchemeColors(theme: ctx.theme, map: ctx.map)
        var lists: [XNode?] = []
        if case .shape(let p) = t, let n = node(i, p) {
            let ph = Self.props(n).ph
            let type = ph.map { $0.attr("type") ?? "obj" }
            let styles = ctx.master?.child("txStyles")
            if type == nil { lists.append(doc(mainPart)?.root.child("defaultTextStyle")); lists.append(styles?.child("otherStyle")) }
            else { lists.append(["title", "ctrTitle"].contains(type) ? styles?.child("titleStyle") : ["dt", "ftr", "sldNum"].contains(type) ? styles?.child("otherStyle") : styles?.child("bodyStyle")) }
            if let ph {
                let l = Self.match(ph, in: tree(ctx.layout))
                lists.append(Self.match(l.flatMap { Self.props($0).ph } ?? ph, in: tree(ctx.master))?.path("txBody", "lstStyle"))
                lists.append(l?.path("txBody", "lstStyle"))
            }
            lists.append(n.path("txBody", "lstStyle"))
        } else { lists.append(doc(mainPart)?.root.child("defaultTextStyle")) }
        let d = DrawingDialect(a: a, lists: lists.compactMap { $0 }, colors: colors)
        if case .shape(let p) = t, let ref = node(i, p)?.path("style", "fontRef") { d.shapeColor = colors.color(in: ref) }
        let ps = body(i, t)?.all("p") ?? []
        return (ps.isEmpty ? [.para(d.para(XNode(a + "p")))] : ps.map { .para(d.para($0)) }, d)
    }
    func setText(_ i: Int, _ t: TextTarget, _ blocks: [Block], _ d: DrawingDialect) throws {
        let (p, a) = prefixes(i)
        let ps = blocks.compactMap { $0.para.map(d.build) }
        func fill(_ old: XNode?, _ name: String) -> XNode {
            let b = old ?? XNode(name, [], [XNode(a + "bodyPr"), XNode(a + "lstStyle")])
            return b.with(children: b.children.filter { $0.kind == .element && $0.local != "p" } + (ps.isEmpty ? [XNode(a + "p")] : ps))
        }
        try edit(at: i) { try writeTree(i) { tree in
            switch t {
            case .shape(let path):
                return Self.replace(tree, path[...]) { n in
                    let old = n.child("txBody"), new = fill(old, p + "txBody")
                    if old != nil { return n.with(children: n.children.map { $0 === old ? new : $0 }) }
                    var kids = n.children
                    kids.insert(new, at: (kids.lastIndex { ["spPr", "style"].contains($0.local) } ?? kids.count - 1) + 1)
                    return n.with(children: kids)
                }
            case .cell(let path, let r, let c):
                return Self.replace(tree, path[...]) { n in
                    func dig(_ x: XNode, _ names: ArraySlice<String>) -> XNode {
                        guard let f = names.first else {
                            let rows = x.all("tr")
                            guard rows.indices.contains(r) else { return x }
                            let cells = rows[r].all("tc")
                            guard cells.indices.contains(c) else { return x }
                            let old = cells[c].child("txBody"), nb = fill(old, a + "txBody")
                            let nc = cells[c].with(children: old == nil ? [nb] + cells[c].children : cells[c].children.map { $0 === old ? nb : $0 })
                            let nr = rows[r].with(children: rows[r].children.map { $0 === cells[c] ? nc : $0 })
                            return x.with(children: x.children.map { $0 === rows[r] ? nr : $0 })
                        }
                        return x.with(children: x.children.map { $0.local == f ? dig($0, names.dropFirst()) : $0 })
                    }
                    return dig(n, ["graphic", "graphicData", "tbl"])
                }
            }
        } }
    }

    // MARK: 슬라이드

    func freePart(_ dir: String, _ stem: String) -> String {
        var n = 1
        while package.zip.contains("\(dir)/\(stem)\(n).xml") { n += 1 }
        return "\(dir)/\(stem)\(n).xml"
    }
    func insertSlide(part: String, after i: Int) throws {
        try package.setContentType(part, "application/vnd.openxmlformats-officedocument.presentationml.slide+xml")
        let rid = try package.addRel(mainPart, type: "slide", target: part)
        guard var d = doc(mainPart), let l = d.root.child("sldIdLst") else { throw ZipError("슬라이드 목록이 없습니다") }
        let id = (l.all("sldId").compactMap { $0.attrs.first { $0.name == "id" }.flatMap { Int($0.value) } }.max() ?? 255) + 1
        let r = d.prefix(forNamespaceSuffix: "officeDocument/2006/relationships") ?? d.prefix(forNamespaceSuffix: "officeDocument/relationships") ?? "r:"
        var kids = l.elements
        kids.insert(XNode(d.root.prefix + "sldId", [("id", String(id)), (r + "id", rid)]), at: min(i + 1, kids.count))
        try writeOrder(&d, l, kids)
    }
    func writeOrder(_ d: inout XDocument, _ list: XNode, _ kids: [XNode]) throws {
        let nl = list.with(children: kids)
        let order = kids.compactMap { $0.attrs.first { $0.name == "id" }?.value }
        d.root = d.root.with(children: d.root.children.map { c in
            if c === list { return nl }
            return c.local == "extLst" ? Self.sections(c, order) : c
        })
        try package.zip.write(mainPart, d.data())
    }
    /// 구역(section) 목록을 새 순서에 맞춘다. 없어진 슬라이드가 남아 있으면 파워포인트가 복구하겠다고 묻는다.
    static func sections(_ ext: XNode, _ order: [String]) -> XNode {
        guard let sl = ext.first(where: { $0.local == "sectionLst" }) else { return ext }
        let secs = sl.all("section")
        guard !secs.isEmpty else { return ext }
        var of: [String: Int] = [:]
        for (k, s) in secs.enumerated() { for x in s.child("sldIdLst")?.all("sldId") ?? [] { if let v = x.attr("id") { of[v] = k } } }
        var lists = [[String]](repeating: [], count: secs.count), cur = 0
        for id in order { cur = max(cur, of[id] ?? cur); lists[cur].append(id) }
        let made = secs.enumerated().map { k, s in
            s.with(children: s.children.map { c in c.local == "sldIdLst" ? c.with(children: lists[k].map { XNode(s.prefix + "sldId", [("id", $0)]) }) : c })
        }
        func swap(_ n: XNode) -> XNode { n === sl ? n.with(children: made) : n.with(children: n.children.map { $0.kind == .element ? swap($0) : $0 }) }
        return swap(ext)
    }

    /// 같은 레이아웃의 빈 슬라이드. 새 번호를 돌려준다.
    func addSlide(after i: Int, layout: String? = nil) throws -> Int {
        guard let lp = layout ?? layoutPart(i), let ld = doc(lp), let lt = tree(ld.root) else { throw ZipError("레이아웃을 찾지 못했습니다") }
        let (p, a) = prefixes(i)
        let root = doc(slides[i])!.root
        let dir = (slides[i] as NSString).deletingLastPathComponent
        try edit(at: i) {
            var id = 2
            let shapes = lt.elements.compactMap { n -> XNode? in
                guard n.local == "sp", let ph = Self.props(n).ph, !["dt", "ftr", "sldNum", "hdr"].contains(ph.attr("type") ?? "") else { return nil }
                let name = Self.props(n).nv?.attr("name") ?? "자리"
                id += 1
                return XNode(p + "sp", [], [
                    XNode(p + "nvSpPr", [], [XNode(p + "cNvPr", [("id", String(id)), ("name", name)]), XNode(p + "cNvSpPr", [], [XNode(a + "spLocks", [("noGrp", "1")])]),
                                             XNode(p + "nvPr", [], [XNode(p + "ph", ph.attrs.map { ($0.name, $0.value) })])]),
                    XNode(p + "spPr"), XNode(p + "txBody", [], [XNode(a + "bodyPr"), XNode(a + "lstStyle"), XNode(a + "p", [], [XNode(a + "endParaRPr", [("lang", "ko-KR")])])])])
            }
            let zero = XNode(a + "xfrm", [], [XNode(a + "off", [("x", "0"), ("y", "0")]), XNode(a + "ext", [("cx", "0"), ("cy", "0")]), XNode(a + "chOff", [("x", "0"), ("y", "0")]), XNode(a + "chExt", [("cx", "0"), ("cy", "0")])])
            let nt = XNode(p + "spTree", [], [XNode(p + "nvGrpSpPr", [], [XNode(p + "cNvPr", [("id", "1"), ("name", "")]), XNode(p + "cNvGrpSpPr"), XNode(p + "nvPr")]), XNode(p + "grpSpPr", [], [zero])] + shapes)
            let nr = XNode(p + "sld", root.attrs.filter { $0.name.hasPrefix("xmlns") }.map { ($0.name, $0.value) },
                           [XNode(p + "cSld", [], [nt]), XNode(p + "clrMapOvr", [], [XNode(a + "masterClrMapping")])])
            let part = freePart(dir, "slide")
            try package.zip.write(part, XDocument(root: nr).data())
            try package.addRel(part, type: "slideLayout", target: lp)
            try insertSlide(part: part, after: i)
        }
        return i + 1
    }
    func duplicateSlide(_ i: Int) throws -> Int {
        let src = slides[i]
        try edit(at: i) {
            let part = freePart((src as NSString).deletingLastPathComponent, "slide")
            try package.zip.write(part, package.zip.read(src))
            if var r = package.xmlIfPresent(OfficePackage.relsPath(src)) {
                // 발표자 노트는 슬라이드 하나에만 딸린다.
                r.root = r.root.with(children: r.root.children.filter { !($0.attr("Type") ?? "").hasSuffix("/notesSlide") && !($0.attr("Type") ?? "").hasSuffix("/comments") })
                try package.zip.write(OfficePackage.relsPath(part), r.data())
            }
            try insertSlide(part: part, after: i)
        }
        return i + 1
    }
    func deleteSlide(_ i: Int) throws {
        guard slides.count > 1 else { throw ZipError("마지막 한 장은 지울 수 없습니다") }
        try edit(at: i) {
            guard var d = doc(mainPart), let l = d.root.child("sldIdLst") else { return }
            var kids = l.all("sldId")
            let gone = kids.remove(at: i)
            let part = slides[i]
            // 목록에서 먼저 뺀 뒤에 관계와 부분을 지운다.
            try writeOrder(&d, l, kids)
            if let rid = gone.prefixedAttr("id") { try package.removeRel(mainPart, id: rid) }
            let notes = package.related(part, "notesSlide"), memo = package.related(part, "comments")
            for x in [part, notes, memo].compactMap({ $0 }) {
                package.zip.remove(x); package.zip.remove(OfficePackage.relsPath(x)); try package.setContentType(x, nil)
            }
        }
    }
    func moveSlide(_ i: Int, by d: Int) throws -> Int {
        let to = i + d
        guard slides.indices.contains(to) else { return i }
        try edit(at: i) {
            guard var doc = doc(mainPart), let l = doc.root.child("sldIdLst") else { return }
            var kids = l.all("sldId")
            kids.insert(kids.remove(at: i), at: to)
            try writeOrder(&doc, l, kids)
        }
        return to
    }
    func layouts(_ i: Int) -> [(name: String, part: String)] {
        guard let mp = layoutPart(i).flatMap({ package.related($0, "slideMaster") }), let m = doc(mp) else { return [] }
        let rels = package.rels(mp)
        return m.root.child("sldLayoutIdLst")?.all("sldLayoutId").compactMap { n in
            guard let p = n.prefixedAttr("id").flatMap({ rels[$0]?.target }), let d = doc(p) else { return nil }
            return (d.root.child("cSld")?.attr("name") ?? "레이아웃", p)
        } ?? []
    }

    static func digest(_ data: Data) throws -> String {
        let p = try Presentation(data: data)
        var h: UInt64 = 1469598103934665603
        var n = 0
        for i in p.slides.indices {
            guard p.doc(p.slides[i]) != nil else { throw ZipError("\(i + 1)번 슬라이드를 읽지 못했습니다") }
            for s in p.shapes(i) {
                n += 1
                for u in "\(i)\u{1}\(s.path)\(s.text)\(Int(s.frame.x))\(Int(s.frame.y))\(Int(s.frame.w))\(Int(s.frame.h))".utf8 { h = (h ^ UInt64(u)) &* 1099511628211 }
            }
        }
        return "슬라이드 \(p.slides.count) 개체 \(n) 지문 \(String(h, radix: 16)) \(MemoText.digest(p.memoThreads()))"
    }
}

/// 테마 색 이름을 RGB 로.
struct SchemeColors {
    private var scheme: [String: UInt32] = [:]
    private let map: [String: String]
    init(theme: XNode?, map: [String: String]) {
        self.map = map
        for c in theme?.path("themeElements", "clrScheme")?.elements ?? [] {
            if let v = c.elements.first { scheme[c.local] = Num.hex(v.local == "sysClr" ? v.attr("lastClr") : v.attr("val")) }
        }
    }
    func color(in n: XNode?) -> UInt32? {
        guard let c = n?.elements.first(where: { $0.local.hasSuffix("Clr") }) else { return nil }
        let base: UInt32?
        switch c.local {
        case "srgbClr": base = Num.hex(c.attr("val"))
        case "sysClr": base = Num.hex(c.attr("lastClr"))
        case "schemeClr": let v = c.attr("val") ?? ""; base = scheme[map[v] ?? ["tx1": "dk1", "bg1": "lt1", "tx2": "dk2", "bg2": "lt2"][v] ?? v]
        case "prstClr": base = ["black": 0, "white": 0xFFFFFF, "red": 0xFF0000, "blue": 0x0000FF, "green": 0x008000, "yellow": 0xFFFF00, "gray": 0x808080][c.attr("val") ?? ""]
        default: base = nil
        }
        guard var v = base else { return nil }
        func each(_ f: (Double) -> Double) {
            let ch = [16, 8, 0].map { s in UInt32(min(255, max(0, f(Double(v >> UInt32(s) & 255))))) }
            v = ch[0] << 16 | ch[1] << 8 | ch[2]
        }
        for m in c.elements {
            let k = (m.attr("val").flatMap(Double.init) ?? 100_000) / 100_000
            switch m.local {
            case "lumMod", "shade": each { $0 * k }
            case "lumOff": each { $0 + 255 * k }
            case "tint": each { 255 - (255 - $0) * k }
            default: break
            }
        }
        return v
    }
}

/// 발표 문서의 글(a:p) 읽기·쓰기.
final class DrawingDialect: TextDialect, EndMarkMaking {
    let a: String
    private let lists: [XNode]
    private let colors: SchemeColors
    var shapeColor: UInt32?
    init(a: String, lists: [XNode], colors: SchemeColors) { self.a = a; self.lists = lists; self.colors = colors }

    private func merge(_ s: inout CharStyle, _ r: XNode?) {
        guard let r else { return }
        if let v = r.attr("sz").flatMap(Double.init), v > 0 { s.size = v / 100 }
        if let v = r.attr("b") { s.bold = v == "1" || v == "true" }
        if let v = r.attr("i") { s.italic = v == "1" || v == "true" }
        if let v = r.attr("u") { s.underline = v != "none" }
        if let v = r.attr("strike") { s.strike = v != "noStrike" }
        if let v = r.attr("spc").flatMap(Double.init) { s.spacing = v / 100 }
        if let v = r.attr("cap") { s.caps = v == "all" ? 1 : v == "small" ? 2 : 0 }
        if let v = r.attr("u") { s.underlineKind = v == "dbl" ? "double" : v == "heavy" ? "thick" : v.hasPrefix("dot") ? "dotted" : v.hasPrefix("dash") ? "dash" : v.hasPrefix("wav") ? "wave" : "single" }
        if let c = colors.color(in: r.child("highlight")) { s.highlight = c }
        if r.child("hlinkClick") != nil { s.link = true; s.underline = true }
        if let v = r.attr("baseline").flatMap(Int.init) { s.vert = v > 0 ? 1 : v < 0 ? -1 : 0 }
        if let c = colors.color(in: r.child("solidFill")) { s.color = c }
        if let f = (r.child("ea") ?? r.child("latin"))?.attr("typeface"), !f.hasPrefix("+") { s.font = f }
    }
    func charStyle(rPr: XNode?, in para: ParaStyle) -> CharStyle { var s = para.base; merge(&s, rPr); return s }

    private func merge(_ s: inout ParaStyle, _ p: XNode?) {
        guard let p else { return }
        switch p.attr("algn") ?? "" {
        case "l": s.align = .left
        case "ctr": s.align = .center
        case "r": s.align = .right
        case "just": s.align = .justify
        case "dist": s.align = .distribute
        default: break
        }
        if let v = p.attr("marL").flatMap(Double.init) { s.left = v / 12700 }
        if let v = p.attr("indent").flatMap(Double.init) { s.first = v / 12700 }
        func space(_ n: XNode?) -> Double? {
            if let v = n?.child("spcPts")?.attr("val").flatMap(Double.init) { return v / 100 }
            if let v = n?.child("spcPct")?.attr("val").flatMap(Double.init) { return v / 100_000 * s.base.size }
            return nil
        }
        if let v = space(p.child("spcBef")) { s.before = v }
        if let v = space(p.child("spcAft")) { s.after = v }
        if let v = p.path("lnSpc", "spcPct")?.attr("val").flatMap(Double.init) { s.line = .multiple(v / 100_000) }
        if let v = p.path("lnSpc", "spcPts")?.attr("val").flatMap(Double.init) { s.line = .exact(v / 100) }
        if p.child("buNone") != nil { s.bullet = nil }
        if let c = p.child("buChar")?.attr("char") { s.bullet = c }
        if let t = p.child("buAutoNum")?.attr("type") { s.bullet = "#" + t }
        merge(&s.base, p.child("defRPr"))
    }
    func paraStyle(pPr: XNode?) -> ParaStyle {
        var s = ParaStyle()
        s.base.size = 18; s.base.color = shapeColor
        let lv = (pPr?.attr("lvl").flatMap(Int.init) ?? 0) + 1
        for l in lists { merge(&s, l.child("defPPr")); merge(&s, l.child("lvl\(lv)pPr")) }
        if let c = shapeColor { s.base.color = c }
        merge(&s, pPr)
        return s
    }

    static let rOrder = ["ln", "noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill", "effectLst", "effectDag", "highlight", "uLnTx", "uLn", "uFillTx", "uFill", "latin", "ea", "cs", "sym", "hlinkClick", "hlinkMouseOver", "rtl", "extLst"]
    private static let pOrder = ["lnSpc", "spcBef", "spcAft", "buClrTx", "buClr", "buSzTx", "buSzPct", "buSzPts", "buFontTx", "buFont", "buNone", "buAutoNum", "buChar", "buBlip", "tabLst", "defRPr", "extLst"]
    func patched(rPr: XNode?, _ p: StylePatch) -> XNode? {
        var r = p.clear ? XNode(a + "rPr", [("lang", rPr?.attr("lang") ?? "ko-KR")], rPr?.children.filter { $0.local.hasPrefix("hlink") } ?? []) : rPr?.copy() ?? XNode(a + "rPr", [("lang", "ko-KR")])
        func put(_ n: String, _ x: XNode?) { r = OOXMLText.put(r, n, x, order: Self.rOrder) }
        if let f = p.font { for n in ["latin", "ea", "cs"] { put(n, XNode(a + n, [("typeface", f)])) } }
        if let v = p.vert { r.set("baseline", v == 0 ? nil : v > 0 ? "30000" : "-25000") }
        if let v = p.caps { r.set("cap", v == 1 ? "all" : v == 2 ? "small" : nil) }
        if let v = p.spacing { r.set("spc", v == 0 ? nil : String(Int((v * 100).rounded()))) }
        if let k = p.underlineKind { r.set("u", ["double": "dbl", "thick": "heavy", "dotted": "dotted", "dash": "dash", "wave": "wavy"][k] ?? "sng") }
        if let h = p.highlight { put("highlight", h.map { XNode(a + "highlight", [], [XNode(a + "srgbClr", [("val", Num.hex($0))])]) }) }
        if let v = p.shadow { put("effectLst", v ? XNode(a + "effectLst", [], [XNode(a + "outerShdw", [("blurRad", "38100"), ("dist", "38100"), ("dir", "2700000"), ("algn", "tl")], [XNode(a + "srgbClr", [("val", "000000")], [XNode(a + "alpha", [("val", "43137")])])])]) : nil) }
        if let v = p.outline { put("ln", v ? XNode(a + "ln", [("w", "9525")], [XNode(a + "solidFill", [], [XNode(a + "schemeClr", [("val", "tx1")])])]) : nil) }
        if let v = p.bold { r.set("b", v ? "1" : "0") }
        if let v = p.italic { r.set("i", v ? "1" : "0") }
        if let v = p.underline { r.set("u", v ? "sng" : "none") }
        if let v = p.strike { r.set("strike", v ? "sngStrike" : "noStrike") }
        if let v = p.size { r.set("sz", String(Int((v * 100).rounded()))) }
        if let c = p.color {
            r.children.removeAll { ["solidFill", "noFill", "gradFill", "blipFill", "pattFill", "grpFill"].contains($0.local) }
            if let c { r.children.insert(XNode(a + "solidFill", [], [XNode(a + "srgbClr", [("val", Num.hex(c))])]), at: r.children.first?.local == "ln" ? 1 : 0) }
        }
        return r
    }
    func patched(pPr: XNode?, _ p: ParaPatch, current: ParaStyle) -> XNode? {
        var r = pPr?.copy() ?? XNode(a + "pPr")
        if let v = p.align { r.set("algn", ["left": "l", "center": "ctr", "right": "r", "justify": "just", "distribute": "dist"][v.rawValue]) }
        if let d = p.indentBy {
            let lv = min(8, max(0, (r.attr("lvl").flatMap(Int.init) ?? 0) + d))
            r.set("lvl", lv == 0 ? nil : String(lv)); r.set("marL", nil); r.set("indent", nil)
        }
        func space(_ n: String, _ x: XNode) { r = OOXMLText.put(r, n, XNode(a + n, [], [x]), order: Self.pOrder) }
        if let l = p.line {
            switch l {
            case .multiple(let k): space("lnSpc", XNode(a + "spcPct", [("val", String(Int((k * 100_000).rounded())))]))
            case .exact(let v), .atLeast(let v): space("lnSpc", XNode(a + "spcPts", [("val", String(Int((v * 100).rounded())))]))
            }
        }
        if let v = p.before { space("spcBef", XNode(a + "spcPts", [("val", String(Int((v * 100).rounded())))])) }
        if let v = p.after { space("spcAft", XNode(a + "spcPts", [("val", String(Int((v * 100).rounded())))])) }
        if let v = p.left { r.set("marL", String(Int(v * 12700))) }
        if let v = p.first { r.set("indent", String(Int(v * 12700))) }
        if let v = p.restart, let b = r.child("buAutoNum") { let n = b.copy(); n.set("startAt", v == 1 ? nil : String(v)); r = r.with(children: r.children.map { $0 === b ? n : $0 }) }
        if let l = p.list {
            r = r.with(children: r.children.filter { !["buNone", "buAutoNum", "buChar", "buBlip", "buFont", "buFontTx"].contains($0.local) })
            func put(_ n: XNode) { r = OOXMLText.put(r, n.local, n, order: Self.pOrder) }
            switch l {
            case .custom(true, _, let c): put(XNode(a + "buFont", [("typeface", "Arial")])); put(XNode(a + "buChar", [("char", c)])); r.set("marL", "342900"); r.set("indent", "-342900")
            case .custom(false, let f, _): put(XNode(a + "buFont", [("typeface", "+mj-lt")])); put(XNode(a + "buAutoNum", [("type", f)])); r.set("marL", "457200"); r.set("indent", "-457200")
            case .outline: break
            case .none: put(XNode(a + "buNone")); r.set("marL", "0"); r.set("indent", "0")
            case .bullet: put(XNode(a + "buFont", [("typeface", "Arial")])); put(XNode(a + "buChar", [("char", "•")])); r.set("marL", "342900"); r.set("indent", "-342900")
            case .number: put(XNode(a + "buFont", [("typeface", "+mj-lt")])); put(XNode(a + "buAutoNum", [("type", "arabicPeriod")])); r.set("marL", "457200"); r.set("indent", "-457200")
            }
        }
        return r
    }
    func propsAfterSplit(_ p: Para, atEnd: Bool) -> XNode? { p.pPr }
    func endMark(from rPr: XNode?) -> XNode? {
        rPr.map { XNode(a + "endParaRPr", $0.attrs.map { ($0.name, $0.value) }, $0.children.filter { !$0.local.hasPrefix("hlink") }) }
    }
    func makeBreak(_ k: Obj.Kind) -> Obj {
        // 발표 글에는 탭이 글자 그대로, 쪽 나누기는 없다.
        k == .tab ? Obj(.tab, XNode(a + "tab"), inRun: false) : Obj(.lineBreak, XNode(a + "br"), inRun: false)
    }

    func para(_ n: XNode) -> Para {
        let pPr = n.child("pPr"), st = paraStyle(pPr: pPr)
        var out: [Piece] = []
        for c in n.children where c.kind == .element {
            let rPr = c.child("rPr"), cs = charStyle(rPr: rPr, in: st)
            switch c.local {
            case "r":
                for (k, part) in (c.child("t")?.allText ?? "").components(separatedBy: "\t").enumerated() {
                    if k > 0 { out.append(Piece(content: .object(makeBreak(.tab)), props: rPr, style: cs)) }
                    if !part.isEmpty { out.append(Piece(content: .text(part.replacingOccurrences(of: "\n", with: " ")), props: rPr, style: cs)) }
                }
            case "br": out.append(Piece(content: .object(Obj(.lineBreak, c, inRun: false)), props: rPr, style: cs))
            case "fld": out.append(Piece(content: .object(Obj(.label(c.child("t")?.allText ?? "#", w: 0, h: 0), c, inRun: false)), props: rPr, style: cs))
            case "pPr", "endParaRPr": break
            default: out.append(Piece(content: .object(Obj(.zero, c, inRun: false)), props: nil, style: cs))
            }
        }
        return Para(shell: XNode(n.name, n.attrs.map { ($0.name, $0.value) }), pPr: pPr, pieces: out, tail: n.all("endParaRPr"), style: st, source: n)
    }
    func build(_ p: Para) -> XNode {
        if let s = p.source { return s }
        var kids: [XNode] = p.pPr.map { [$0] } ?? []
        var text: (String, XNode?)?
        func flush() {
            if let (t, r) = text { kids.append(XNode(a + "r", [], (r.map { [$0] } ?? []) + [XNode(a + "t", [], [XNode(text: t)])])) }
            text = nil
        }
        func add(_ t: String, _ r: XNode?) {
            if let (old, pr) = text, pr === r { text = (old + t, r) } else { flush(); text = (t, r) }
        }
        for q in p.pieces {
            switch q.content {
            case .text(let t): add(t, q.props)
            case .object(let o):
                if o.kind == .tab { add("\t", q.props); continue }
                flush()
                if o.kind == .lineBreak { kids.append(XNode(a + "br", [], q.props.map { [$0] } ?? [])) } else { kids.append(o.node) }
            }
        }
        flush()
        return p.shell.with(children: kids + p.tail)
    }

    func labels(_ blocks: [Block]) -> [Path: String] {
        var out: [Path: String] = [:], n: [Int: Int] = [:]
        for (i, b) in blocks.enumerated() {
            guard let p = b.para else { continue }
            let lv = p.pPr?.attr("lvl").flatMap(Int.init) ?? 0
            for k in n.keys where k > lv { n[k] = nil }
            guard let s = p.style.bullet, p.length > 0 else { if p.style.bullet == nil { n[lv] = nil }; continue }
            guard s.hasPrefix("#"), s.count > 1 else { out[[i]] = OOXMLText.bullet(s); n[lv] = nil; continue }
            n[lv, default: 0] += 1
            let v = n[lv]!
            let kind = s.hasPrefix("#alphaLc") ? "lowerLetter" : s.hasPrefix("#alphaUc") ? "upperLetter" : s.hasPrefix("#romanLc") ? "lowerRoman" : s.hasPrefix("#romanUc") ? "upperRoman" : s.hasPrefix("#circle") ? "decimalEnclosedCircle" : "decimal"
            let t = OOXMLText.number(v, kind)
            out[[i]] = s.hasSuffix("ParenBoth") ? "(\(t))" : s.hasSuffix("ParenR") ? "\(t))" : s.hasSuffix("Period") ? "\(t)." : t
        }
        return out
    }
}
