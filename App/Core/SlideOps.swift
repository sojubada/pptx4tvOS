import Foundation

extension XNode {
    func deep() -> XNode { let n = copy(); n.children = children.map { $0.deep() }; return n }
}

/// 개체·표·그림·차트·디자인을 고치는 일들.
extension Presentation {
    static let nsA = "http://schemas.openxmlformats.org/drawingml/2006/main", nsR = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", nsP = "http://schemas.openxmlformats.org/presentationml/2006/main"
    static let drawables = ["sp", "pic", "graphicFrame", "grpSp", "cxnSp"]
    static func e(_ v: Double) -> String { String(Int((v * emu).rounded())) }
    func fail(_ s: String) -> ZipError { ZipError(s) }
    var a: String { doc(slides[0])?.prefix(forNamespaceSuffix: "drawingml/2006/main") ?? "a:" }

    /// 개체 하나의 복사본을 고친다.
    func change(_ i: Int, _ path: [Int], _ f: (XNode) throws -> Void) throws {
        guard let n = node(i, path)?.deep() else { throw fail("개체를 찾지 못했습니다") }
        try f(n); try edit(at: i) { try writeTree(i) { Self.replace($0, path[...]) { _ in n } } }
    }
    func color(_ c: UInt32, alpha: Double = 1) -> XNode { XNode(a + "solidFill", [], [XNode(a + "srgbClr", [("val", Num.hex(c))], alpha < 1 ? [XNode(a + "alpha", [("val", String(Int(alpha * 100_000)))])] : [])]) }
    static let fills = ["noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill"]
    static let spOrder = ["xfrm", "custGeom", "prstGeom", "noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill", "ln", "effectLst", "effectDag", "scene3d", "sp3d", "extLst"]
    /// 도형 속성(spPr) 안의 것을 차례를 지켜 넣는다.
    func put(_ sp: XNode, _ n: String, _ x: XNode?) { sp.children = OOXMLText.put(sp, n, x, order: Self.spOrder).children }
    func spPr(_ n: XNode) throws -> XNode { guard let s = n.child("spPr") else { throw fail("이 개체에는 쓸 수 없습니다") }; return s }

    // MARK: 모양

    func rotate(_ i: Int, _ path: [Int], to d: Double) throws { try change(i, path) { n in guard let x = Self.xfrm(n) else { throw fail("자리가 정해지지 않은 개체입니다. 한 번 옮긴 뒤 돌려 주십시오") }; let v = (d.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360); x.set("rot", v == 0 ? nil : String(Int(v * 60000))) } }
    func flip(_ i: Int, _ path: [Int], horizontal: Bool) throws { try change(i, path) { n in guard let x = Self.xfrm(n) else { throw fail("한 번 옮긴 뒤 뒤집어 주십시오") }; let k = horizontal ? "flipH" : "flipV"; x.set(k, x.attr(k) == "1" ? nil : "1") } }
    func gradient(_ i: Int, _ path: [Int], _ c1: UInt32, _ c2: UInt32, angle: Double) throws {
        try change(i, path) { n in let s = try spPr(n); s.children.removeAll { Self.fills.contains($0.local) }; put(s, "gradFill", gradFill(c1, c2, angle)) }
    }
    func gradFill(_ c1: UInt32, _ c2: UInt32, _ angle: Double) -> XNode {
        XNode(a + "gradFill", [("rotWithShape", "1")], [XNode(a + "gsLst", [], [(0, c1), (100_000, c2)].map { p, c in XNode(a + "gs", [("pos", String(p))], [XNode(a + "srgbClr", [("val", Num.hex(c))])]) }), XNode(a + "lin", [("ang", String(Int(angle * 60000))), ("scaled", "0")])])
    }
    func outline(_ i: Int, _ path: [Int], color c: UInt32??, width: Double?, dash: String? = nil) throws {
        try change(i, path) { n in
            let s = try spPr(n), old = s.child("ln"), l = old?.copy() ?? XNode(a + "ln")
            if let w = width { l.set("w", Self.e(w)) }
            if let c { l.children.removeAll { Self.fills.contains($0.local) }; l.children.insert(c.map { color($0) } ?? XNode(a + "noFill"), at: 0) }
            if let d = dash { l.children.removeAll { $0.local == "prstDash" || $0.local == "custDash" }; l.children.insert(XNode(a + "prstDash", [("val", d)]), at: (l.children.lastIndex { Self.fills.contains($0.local) } ?? -1) + 1) }
            put(s, "ln", l)
        }
    }
    /// 효과: shadow·inner·glow·soft·reflect. nil 이면 없앤다.
    func effect(_ i: Int, _ path: [Int], _ k: String?) throws {
        try change(i, path) { n in
            let s = try spPr(n), black = XNode(a + "srgbClr", [("val", "000000")], [XNode(a + "alpha", [("val", "40000")])])
            let x: XNode?
            switch k {
            case "shadow": x = XNode(a + "outerShdw", [("blurRad", "76200"), ("dist", "50800"), ("dir", "2700000"), ("algn", "tl"), ("rotWithShape", "0")], [black])
            case "inner": x = XNode(a + "innerShdw", [("blurRad", "63500"), ("dist", "50800"), ("dir", "2700000")], [black])
            case "glow": x = XNode(a + "glow", [("rad", "101600")], [XNode(a + "schemeClr", [("val", "accent1")], [XNode(a + "alpha", [("val", "40000")])])])
            case "soft": x = XNode(a + "softEdge", [("rad", "63500")])
            case "reflect": x = XNode(a + "reflection", [("blurRad", "6350"), ("stA", "50000"), ("endA", "300"), ("endPos", "35000"), ("dir", "5400000"), ("sy", "-100000"), ("algn", "bl"), ("rotWithShape", "0")])
            default: x = nil
            }
            put(s, "effectLst", XNode(a + "effectLst", [], x.map { [$0] } ?? []))
        }
    }
    /// 미리 만든 모양: 채움·윤곽·글자색.
    static let looks: [(name: String, fill: UInt32?, line: UInt32?, text: UInt32)] = [("파랑", 0x4472C4, nil, 0xFFFFFF), ("주황", 0xED7D31, nil, 0xFFFFFF), ("초록", 0x70AD47, nil, 0xFFFFFF), ("남색", 0x1F3864, nil, 0xFFFFFF), ("회색", 0xE7E6E6, nil, 0x262626), ("흰 바탕 파란 선", 0xFFFFFF, 0x4472C4, 0x1F3864), ("흰 바탕 주황 선", 0xFFFFFF, 0xED7D31, 0x843C0C), ("선만", nil, 0x404040, 0x262626), ("옅은 노랑", 0xFFF2CC, 0xBF9000, 0x7F6000), ("검정", 0x262626, nil, 0xFFFFFF)]
    func look(_ i: Int, _ path: [Int], _ k: Int) throws {
        let l = Self.looks[k]
        try change(i, path) { n in
            let s = try spPr(n); s.children.removeAll { Self.fills.contains($0.local) || $0.local == "ln" }
            put(s, l.fill == nil ? "noFill" : "solidFill", l.fill.map { color($0) } ?? XNode(a + "noFill")); put(s, "ln", XNode(a + "ln", l.line == nil ? [] : [("w", "19050")], [l.line.map { color($0) } ?? XNode(a + "noFill")]))
            n.child("txBody")?.walk { r in if ["rPr", "endParaRPr"].contains(r.local) { r.children = OOXMLText.put(r, "solidFill", color(l.text), order: DrawingDialect.rOrder).children } }
        }
    }
    /// 서식 붓: 모양과 첫 글자 서식.
    func copyLook(_ i: Int, _ path: [Int]) -> (shape: [XNode], run: XNode?) { let n = node(i, path); return (n?.child("spPr")?.children.filter { Self.fills.contains($0.local) || ["ln", "effectLst"].contains($0.local) } ?? [], n?.first { $0.local == "rPr" }) }
    func pasteLook(_ i: Int, _ path: [Int], _ l: (shape: [XNode], run: XNode?)) throws {
        try change(i, path) { n in
            if let s = n.child("spPr") { s.children.removeAll { Self.fills.contains($0.local) || ["ln", "effectLst"].contains($0.local) }; for x in l.shape { put(s, x.local, x.deep()) } }
            if let r = l.run { n.child("txBody")?.walk { x in
                guard x.local == "r" else { return }
                let keep = x.child("rPr")?.children.filter { $0.local.hasPrefix("hlink") } ?? [], new = XNode(a + "rPr", r.attrs.map { ($0.name, $0.value) }, r.children.filter { !$0.local.hasPrefix("hlink") }.map { $0.deep() } + keep)
                x.children = [new] + x.children.filter { $0.local != "rPr" }
            } }
        }
    }
    func geometry(_ i: Int, _ path: [Int], _ preset: String) throws { try change(i, path) { n in guard n.local != "graphicFrame" else { throw fail("이 개체의 모양은 바꿀 수 없습니다") }; let s = try spPr(n); s.children.removeAll { ["prstGeom", "custGeom"].contains($0.local) }; put(s, "prstGeom", XNode(a + "prstGeom", [("prst", preset)], [XNode(a + "avLst")])) } }
    func alt(_ i: Int, _ path: [Int]) -> String { node(i, path).flatMap { Self.props($0).nv?.attr("descr") } ?? "" }
    func setAlt(_ i: Int, _ path: [Int], _ t: String) throws { try change(i, path) { Self.props($0).nv?.set("descr", t.isEmpty ? nil : t) } }
    func setName(_ i: Int, _ path: [Int], _ t: String) throws { try change(i, path) { Self.props($0).nv?.set("name", t) } }

    /// 한 단계 앞·뒤로. 새 자리를 돌려준다.
    func step(_ i: Int, _ path: [Int], forward: Bool) throws -> [Int] {
        guard path.count == 1, let t = tree(doc(slides[i])?.root) else { return path }
        let l = t.children.indices.filter { Self.drawables.contains(t.children[$0].local) }
        guard let k = l.firstIndex(of: path[0]), l.indices.contains(k + (forward ? 1 : -1)) else { return path }
        let to = l[k + (forward ? 1 : -1)]
        try edit(at: i) { try writeTree(i) { t in var c = t.children; c.swapAt(path[0], to); return t.with(children: c) } }
        return [to]
    }
    enum Line { case left, center, right, top, middle, bottom, across, down }
    /// 여러 개체를 서로(하나면 슬라이드에) 맞춘다.
    func align(_ i: Int, _ l: [SlideShape], _ how: Line) throws {
        guard !l.isEmpty else { return }
        let page = l.count == 1, x0 = page ? 0 : l.map(\.frame.x).min()!, x1 = page ? width : l.map { $0.frame.x + $0.frame.w }.max()!, y0 = page ? 0 : l.map(\.frame.y).min()!, y1 = page ? height : l.map { $0.frame.y + $0.frame.h }.max()!
        try edit(at: i) {
            if how == .across || how == .down {
                guard l.count > 2 else { throw fail("간격을 맞추려면 셋 이상 고르십시오") }
                let s = l.sorted { how == .across ? $0.frame.x < $1.frame.x : $0.frame.y < $1.frame.y }, sum = s.reduce(0) { $0 + (how == .across ? $1.frame.w : $1.frame.h) }
                let gap = ((how == .across ? x1 - x0 : y1 - y0) - sum) / Double(s.count - 1); var at = how == .across ? x0 : y0
                for o in s { var b = o.frame; if how == .across { b.x = at; at += b.w + gap } else { b.y = at; at += b.h + gap }; try setFrame(i, o.path, b, rotation: o.rotation) }
                return
            }
            for o in l {
                var b = o.frame
                switch how { case .left: b.x = x0; case .center: b.x = (x0 + x1 - b.w) / 2; case .right: b.x = x1 - b.w; case .top: b.y = y0; case .middle: b.y = (y0 + y1 - b.h) / 2; default: b.y = y1 - b.h }
                try setFrame(i, o.path, b, rotation: o.rotation)
            }
        }
    }
    func group(_ i: Int, _ l: [SlideShape]) throws -> [Int] {
        let ks = l.map(\.path).filter { $0.count == 1 }.map { $0[0] }.sorted(); guard ks.count > 1 else { throw fail("묶을 개체를 둘 이상 고르십시오") }
        // 자리를 물려받은 개체(제목 등)는 자기 자리를 적어 준 뒤 묶는다.
        let x0 = l.map(\.frame.x).min()!, y0 = l.map(\.frame.y).min()!, x1 = l.map { $0.frame.x + $0.frame.w }.max()!, y1 = l.map { $0.frame.y + $0.frame.h }.max()!
        var at = 0
        try edit(at: i) {
            for o in l { try setFrame(i, o.path, o.frame, rotation: o.rotation) }
            try writeTree(i) { t in
                let id = nextID(t), p = t.prefix, kids = ks.map { t.children[$0] }
                let xf = XNode(a + "xfrm", [], [XNode(a + "off", [("x", Self.e(x0)), ("y", Self.e(y0))]), XNode(a + "ext", [("cx", Self.e(x1 - x0)), ("cy", Self.e(y1 - y0))]), XNode(a + "chOff", [("x", Self.e(x0)), ("y", Self.e(y0))]), XNode(a + "chExt", [("cx", Self.e(x1 - x0)), ("cy", Self.e(y1 - y0))])])
                let g = XNode(p + "grpSp", [], [XNode(p + "nvGrpSpPr", [], [XNode(p + "cNvPr", [("id", String(id)), ("name", "묶음 \(id)")]), XNode(p + "cNvGrpSpPr"), XNode(p + "nvPr")]), XNode(p + "grpSpPr", [], [xf])] + kids)
                var c = t.children; at = ks.last! - (ks.count - 1)
                for k in ks.reversed() { c.remove(at: k) }; c.insert(g, at: at); return t.with(children: c)
            }
        }
        return [at]
    }
    func ungroup(_ i: Int, _ path: [Int]) throws {
        guard path.count == 1, let g = node(i, path), g.local == "grpSp" else { throw fail("묶음을 고르십시오") }
        let inside = shapes(i).filter { $0.path.count == 2 && $0.path[0] == path[0] }
        try edit(at: i) { try writeTree(i) { t in
            var c = t.children; var out: [XNode] = []
            for (k, n) in g.children.enumerated() where Self.drawables.contains(n.local) {
                let m = n.deep()
                if let s = inside.first(where: { $0.path[1] == k }), let x = Self.xfrm(m) {
                    x.child("off")?.set("x", Self.e(s.frame.x)); x.child("off")?.set("y", Self.e(s.frame.y)); x.child("ext")?.set("cx", Self.e(s.frame.w)); x.child("ext")?.set("cy", Self.e(s.frame.h))
                }
                out.append(m)
            }
            c.replaceSubrange(path[0]...path[0], with: out); return t.with(children: c)
        } }
    }
    func delete(_ i: Int, all l: [[Int]]) throws { try edit(at: i) { for p in l.filter({ $0.count == 1 }).sorted(by: { $0[0] > $1[0] }) { try writeTree(i) { Self.replace($0, p[...]) { _ in nil } } } } }

    // MARK: 넣기

    private func holder(_ i: Int, _ b: Box, name: String, _ make: @escaping (Int, String) -> XNode) throws -> [Int] { let p = prefixes(i).p; return try append(i) { id in make(id, p) } }
    private func frame(_ p: String, _ id: Int, _ name: String, _ b: Box, uri: String, _ inner: XNode) -> XNode {
        XNode(p + "graphicFrame", [], [XNode(p + "nvGraphicFramePr", [], [XNode(p + "cNvPr", [("id", String(id)), ("name", "\(name) \(id)")]), XNode(p + "cNvGraphicFramePr", [], [XNode(a + "graphicFrameLocks", [("noGrp", "1")])]), XNode(p + "nvPr")]),
            XNode(p + "xfrm", [], [XNode(a + "off", [("x", Self.e(b.x)), ("y", Self.e(b.y))]), XNode(a + "ext", [("cx", Self.e(b.w)), ("cy", Self.e(b.h))])]), XNode(a + "graphic", [], [XNode(a + "graphicData", [("uri", uri)], [inner])])])
    }
    static let tableStyles: [(name: String, id: String)] = [("파랑 머리줄", "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}"), ("주황 머리줄", "{21E4AEA4-8DFA-4A89-87EB-49C32662AFE0}"), ("회색 머리줄", "{F5AB1C69-6EDB-4FF4-983F-18BD219EF322}"), ("노랑 머리줄", "{00A15C55-8517-42AA-B614-E9B94910E393}"), ("하늘 머리줄", "{7DF18680-E054-41AD-8BC1-D1AEF772440D}"), ("초록 머리줄", "{93296810-A885-4BE3-A3E7-6D5BEEA58F35}"), ("줄만(스타일 없음)", "{5940675A-B579-460E-94D1-54222C63F5DA}")]
    func addTable(_ i: Int, rows: Int, cols: Int) throws -> [Int] {
        let w = width * 0.8, h = min(height * 0.7, Double(rows) * 30), b = Box(x: width * 0.1, y: height * 0.25, w: w, h: h)
        var at = [0]
        try edit(at: i) { try ensureTableStyles(Self.tableStyles[0].id); at = try append(i) { [self] id in
            let cell = XNode(a + "tc", [], [XNode(a + "txBody", [], [XNode(a + "bodyPr"), XNode(a + "lstStyle"), XNode(a + "p", [], [XNode(a + "endParaRPr", [("lang", "ko-KR"), ("sz", "1800")])])]), XNode(a + "tcPr")])
            let t = XNode(a + "tbl", [], [XNode(a + "tblPr", [("firstRow", "1"), ("bandRow", "1")], [XNode(a + "tableStyleId", [], [XNode(text: Self.tableStyles[0].id)])]), XNode(a + "tblGrid", [], (0..<cols).map { _ in XNode(a + "gridCol", [("w", Self.e(w / Double(cols)))]) })]
                          + (0..<rows).map { _ in XNode(a + "tr", [("h", Self.e(h / Double(rows)))], (0..<cols).map { _ in cell.deep() }) })
            return frame(prefixes(i).p, id, "표", b, uri: "http://schemas.openxmlformats.org/drawingml/2006/table", t)
        } }
        return at
    }
    /// 표 스타일은 이름만 적으면 파워포인트가 안다. 우리 화면도 알도록 정의를 넣어 둔다.
    func ensureTableStyles(_ id: String) throws {
        let accents = ["{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}": 1, "{21E4AEA4-8DFA-4A89-87EB-49C32662AFE0}": 2, "{F5AB1C69-6EDB-4FF4-983F-18BD219EF322}": 3, "{00A15C55-8517-42AA-B614-E9B94910E393}": 4, "{7DF18680-E054-41AD-8BC1-D1AEF772440D}": 5, "{93296810-A885-4BE3-A3E7-6D5BEEA58F35}": 6]
        let part = package.related(mainPart, "tableStyles") ?? "ppt/tableStyles.xml", new = !package.zip.contains(part)
        var d = package.xmlIfPresent(part) ?? XDocument(root: XNode("a:tblStyleLst", [("xmlns:a", Self.nsA), ("def", id)]))
        guard !d.root.all("tblStyle").contains(where: { $0.attr("styleId") == id }) else { return }
        let q = d.root.prefix
        func scheme(_ v: String, _ tint: Int? = nil) -> XNode { XNode(q + "solidFill", [], [XNode(q + "schemeClr", [("val", v)], tint.map { [XNode(q + "tint", [("val", String($0))])] } ?? [])]) }
        func edges(_ c: String, _ w: Int, _ l: [String]) -> XNode { XNode(q + "tcBdr", [], l.map { XNode(q + $0, [], [XNode(q + "ln", [("w", String(w)), ("cmpd", "sng")], [scheme(c)])]) }) }
        func style(_ n: String, text: String, bold: Bool, _ s: [XNode]) -> XNode { XNode(q + n, [], [XNode(q + "tcTxStyle", bold ? [("b", "on")] : [], [XNode(q + "fontRef", [("idx", "minor")], [XNode(q + "prstClr", [("val", "black")])]), XNode(q + "schemeClr", [("val", text)])]), XNode(q + "tcStyle", [], s)]) }
        let all = ["left", "right", "top", "bottom", "insideH", "insideV"]
        let name = Self.tableStyles.first { $0.id == id }?.name ?? "표"
        let node: XNode
        if let k = accents[id] {
            let c = "accent\(k)", fill = { (n: XNode) in XNode(q + "fill", [], [n]) }
            node = XNode(q + "tblStyle", [("styleId", id), ("styleName", "Medium Style 2 - Accent \(k)")], [style("wholeTbl", text: "dk1", bold: false, [edges("lt1", 12700, all), fill(scheme(c, 20000))]),
                XNode(q + "band1H", [], [XNode(q + "tcStyle", [], [XNode(q + "tcBdr"), fill(scheme(c, 40000))])]), style("firstCol", text: "lt1", bold: true, [XNode(q + "tcBdr"), fill(scheme(c))]), style("lastCol", text: "lt1", bold: true, [XNode(q + "tcBdr"), fill(scheme(c))]),
                style("lastRow", text: "lt1", bold: true, [edges("lt1", 38100, ["top"]), fill(scheme(c))]), style("firstRow", text: "lt1", bold: true, [edges("lt1", 38100, ["bottom"]), fill(scheme(c))])])
        } else { node = XNode(q + "tblStyle", [("styleId", id), ("styleName", name)], [style("wholeTbl", text: "tx1", bold: false, [edges("tx1", 12700, all), XNode(q + "fill", [], [XNode(q + "noFill")])])]) }
        d.root = d.root.with(children: d.root.children + [node]); try package.zip.write(part, d.data())
        if new { try package.addRel(mainPart, type: "tableStyles", target: part); try package.setContentType(part, "application/vnd.openxmlformats-officedocument.presentationml.tableStyles+xml") }
    }
    func addPicture(_ i: Int, _ data: Data, ext: String, name: String, w: Double, h: Double) throws -> [Int] {
        var at = [0]
        try edit(at: i) {
            let part = Self.free(package, "ppt/media/tvimage", ext); try package.zip.write(part, data); try package.setDefaultType(ext, "image/" + ext)
            let rid = try package.addRel(slides[i], type: "image", target: part), k = min(1, width * 0.7 / max(1, w), height * 0.7 / max(1, h)), b = Box(x: (width - w * k) / 2, y: (height - h * k) / 2, w: w * k, h: h * k)
            at = try append(i) { [self] id in
                let p = prefixes(i).p
                return XNode(p + "pic", [], [XNode(p + "nvPicPr", [], [XNode(p + "cNvPr", [("id", String(id)), ("name", name)]), XNode(p + "cNvPicPr", [], [XNode(a + "picLocks", [("noChangeAspect", "1")])]), XNode(p + "nvPr")]),
                    XNode(p + "blipFill", [], [XNode(a + "blip", [("xmlns:r", Self.nsR), ("r:embed", rid)]), XNode(a + "stretch", [], [XNode(a + "fillRect")])]),
                    XNode(p + "spPr", [], [XNode(a + "xfrm", [], [XNode(a + "off", [("x", Self.e(b.x)), ("y", Self.e(b.y))]), XNode(a + "ext", [("cx", Self.e(b.w)), ("cy", Self.e(b.h))])]), XNode(a + "prstGeom", [("prst", "rect")], [XNode(a + "avLst")])])])
            }
        }
        return at
    }
    func replacePicture(_ i: Int, _ path: [Int], _ data: Data, ext: String) throws {
        try edit(at: i) {
            let part = Self.free(package, "ppt/media/tvimage", ext); try package.zip.write(part, data); try package.setDefaultType(ext, "image/" + ext)
            let rid = try package.addRel(slides[i], type: "image", target: part)
            try change(i, path) { n in guard let b = n.first(where: { $0.local == "blip" }) else { throw fail("그림을 고르십시오") }; b.set("embed", rid); b.children.removeAll { $0.local == "extLst" } }
        }
    }
    func crop(_ i: Int, _ path: [Int]) -> [Double] { let r = node(i, path)?.child("blipFill")?.child("srcRect"); return ["l", "t", "r", "b"].map { (r?.attr($0).flatMap(Double.init) ?? 0) / 100_000 } }
    /// 자른 만큼 틀도 줄인다(그림이 찌그러지지 않게).
    func setCrop(_ i: Int, _ s: SlideShape, _ c: [Double]) throws {
        let o = crop(i, s.path), fw = s.frame.w / max(0.01, 1 - o[0] - o[2]), fh = s.frame.h / max(0.01, 1 - o[1] - o[3])
        try edit(at: i) {
            try change(i, s.path) { n in
                guard let f = n.child("blipFill") else { throw fail("그림을 고르십시오") }
                f.children.removeAll { $0.local == "srcRect" }
                if c.contains(where: { $0 > 0 }) { f.children.insert(XNode(a + "srcRect", zip(["l", "t", "r", "b"], c).map { ($0, String(Int($1 * 100_000))) }), at: (f.children.firstIndex { $0.local == "blip" } ?? -1) + 1) }
            }
            try setFrame(i, s.path, Box(x: s.frame.x + (c[0] - o[0]) * fw, y: s.frame.y + (c[1] - o[1]) * fh, w: fw * (1 - c[0] - c[2]), h: fh * (1 - c[1] - c[3])), rotation: s.rotation)
        }
    }
    static func free(_ p: OfficePackage, _ stem: String, _ ext: String) -> String { var n = 1; while p.zip.contains("\(stem)\(n).\(ext)") { n += 1 }; return "\(stem)\(n).\(ext)" }

    // MARK: 차트

    func addChart(_ i: Int, _ spec: ChartSpec) throws -> [Int] {
        var at = [0], s = spec
        try edit(at: i) {
            let part = Self.free(package, "ppt/charts/tvchart", "xml"), book = Self.free(package, "ppt/embeddings/tvbook", "xlsx")
            try package.zip.write(book, s.book()); try package.setDefaultType("xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
            let r = try package.addRel(part, type: "package", target: book)
            try package.zip.write(part, s.xml(embed: r)); try package.setContentType(part, "application/vnd.openxmlformats-officedocument.drawingml.chart+xml")
            let rid = try package.addRel(slides[i], type: "chart", target: part), C = "http://schemas.openxmlformats.org/drawingml/2006/chart"
            at = try append(i) { [self] id in frame(prefixes(i).p, id, "차트", Box(x: width * 0.15, y: height * 0.22, w: width * 0.7, h: height * 0.62), uri: C, XNode("c:chart", [("xmlns:c", C), ("xmlns:r", Self.nsR), ("r:id", rid)])) }
        }
        return at
    }
    func chartPart(_ i: Int, _ path: [Int]) -> String? { node(i, path)?.first { $0.local == "chart" && $0.prefixedAttr("id") != nil }?.prefixedAttr("id").flatMap { package.rels(slides[i])[$0]?.target } }
    func chart(_ part: String) -> ChartSpec? { (try? package.zip.read(part)).flatMap(ChartSpec.init(xml:)) }
    func setChart(_ i: Int, _ part: String, _ spec: ChartSpec) throws {
        var s = spec
        try edit(at: i) {
            let old = package.rels(part).values.first { $0.type == "package" }, book = old?.target ?? Self.free(package, "ppt/embeddings/tvbook", "xlsx")
            try package.zip.write(book, s.book()); if old == nil { try package.setDefaultType("xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet") }
            try package.zip.write(part, s.xml(embed: try old?.id ?? package.addRel(part, type: "package", target: book)))
        }
    }

    // MARK: 링크

    /// 개체의 링크: 주소 또는 "#3"(셋째 슬라이드).
    func link(_ i: Int, _ path: [Int]) -> String? {
        guard let n = node(i, path) else { return nil }
        let h = Self.props(n).nv?.child("hlinkClick") ?? n.first { $0.local == "hlinkClick" }
        guard let id = h?.prefixedAttr("id"), let r = package.rels(slides[i])[id] else { return h?.attr("action").flatMap { $0.contains("jump=nextslide") ? "#next" : $0.contains("jump=previousslide") ? "#prev" : $0.contains("jump=firstslide") ? "#1" : nil } }
        return r.external ? r.target : slides.firstIndex(of: r.target).map { "#\($0 + 1)" }
    }
    func setLink(_ i: Int, _ path: [Int], _ to: String) throws {
        try edit(at: i) {
            var h: XNode?
            if to.hasPrefix("#") {
                guard let k = Int(to.dropFirst()), slides.indices.contains(k - 1) else { throw fail("없는 슬라이드 번호입니다") }
                h = XNode(a + "hlinkClick", [("xmlns:r", Self.nsR), ("r:id", try package.addRel(slides[i], type: "slide", target: slides[k - 1])), ("action", "ppaction://hlinksldjump")])
            } else if !to.isEmpty { h = XNode(a + "hlinkClick", [("xmlns:r", Self.nsR), ("r:id", try package.addExternalRel(slides[i], type: "hyperlink", target: to))]) }
            try change(i, path) { n in
                guard let nv = Self.props(n).nv else { return }
                nv.children.removeAll { $0.local == "hlinkClick" }; if let h { nv.children.insert(h, at: 0) } else { n.child("txBody")?.walk { $0.children.removeAll { $0.local == "hlinkClick" } } }
            }
        }
    }

    // MARK: 글 상자의 속성(세로 맞춤·방향·단)

    func bodyPr(_ i: Int, _ path: [Int]) -> XNode? { node(i, path)?.child("txBody")?.child("bodyPr") }
    func setBody(_ i: Int, _ path: [Int], _ set: [(String, String?)]) throws { try change(i, path) { n in guard let b = n.child("txBody")?.child("bodyPr") else { throw fail("글이 있는 개체를 고르십시오") }; for (k, v) in set { b.set(k, v) } } }
    /// 모든 슬라이드에서 바꾼다. 바꾼 곳의 수.
    func replaceText(_ q: String, _ w: String, at now: Int) throws -> Int {
        var n = 0
        try edit(at: now) {
            for i in slides.indices { for s in shapes(i) where s.editable {
                var targets: [TextTarget] = [.shape(s.path)]
                if s.kind == .table { targets = s.rows.indices.flatMap { r in s.cols.indices.map { .cell(s.path, r, $0) } } }
                for t in targets { let (b, d) = text(i, t), m = TextEditorModel(blocks: b, dialect: d), k = m.replaceAll(q, with: w); if k > 0 { n += k; try setText(i, t, m.blocks, d) } }
            } }
        }
        return n
    }

    // MARK: 표

    private func table(_ i: Int, _ path: [Int], _ f: (XNode, [XNode]) throws -> Void) throws {
        try change(i, path) { n in
            guard let t = n.path("graphic", "graphicData", "tbl") else { throw fail("표의 칸을 고르십시오") }
            try f(t, t.all("tr"))
            // 표 전체 크기를 행·열에 맞춘다.
            let w = t.child("tblGrid")?.all("gridCol").reduce(0.0) { $0 + (Double($1.attr("w") ?? "") ?? 0) } ?? 0, h = t.all("tr").reduce(0.0) { $0 + (Double($1.attr("h") ?? "") ?? 0) }
            if let x = n.child("xfrm")?.child("ext") { if w > 0 { x.set("cx", String(Int(w))) }; if h > 0 { x.set("cy", String(Int(h))) } }
        }
    }
    private func blank(_ c: XNode) -> XNode {
        let n = c.deep(), r = n.first { $0.local == "rPr" || $0.local == "endParaRPr" }
        n.attrs.removeAll { ["gridSpan", "rowSpan", "hMerge", "vMerge"].contains($0.name) }
        n.child("txBody")?.children.removeAll { $0.local == "p" }
        n.child("txBody")?.children.append(XNode(a + "p", [], [XNode(a + "endParaRPr", r?.attrs.map { ($0.name, $0.value) } ?? [("lang", "ko-KR")], r?.children.filter { !$0.local.hasPrefix("hlink") } ?? [])])); return n
    }
    func addRow(_ i: Int, _ path: [Int], at r: Int, below: Bool) throws {
        try table(i, path) { t, rows in
            let n = XNode(rows[r].name, rows[r].attrs.map { ($0.name, $0.value) }, rows[r].all("tc").enumerated().map { c, x in
                let b = blank(x), next = below ? r + 1 : r
                if rows.indices.contains(next), let y = rows[next].all("tc")[safe: c], y.attr("vMerge") == "1" { b.set("vMerge", "1"); var u = next - 1; while u >= 0 { if let z = rows[u].all("tc")[safe: c], z.attr("vMerge") != "1" { z.set("rowSpan", String((Int(z.attr("rowSpan") ?? "1") ?? 1) + 1)); break }; u -= 1 } }
                return b
            })
            t.children.insert(n, at: t.children.firstIndex { $0 === rows[r] }! + (below ? 1 : 0))
        }
    }
    func addCol(_ i: Int, _ path: [Int], at c: Int, right: Bool) throws {
        try table(i, path) { t, rows in
            guard let g = t.child("tblGrid"), let old = g.all("gridCol")[safe: c] else { return }
            let sum = g.all("gridCol").reduce(0.0) { $0 + (Double($1.attr("w") ?? "") ?? 0) }
            g.children.insert(old.deep(), at: g.children.firstIndex { $0 === old }! + (right ? 1 : 0))
            let all = g.all("gridCol"), now = all.reduce(0.0) { $0 + (Double($1.attr("w") ?? "") ?? 0) }; for x in all { x.set("w", String(Int((Double(x.attr("w") ?? "") ?? 0) * sum / max(1, now)))) }
            for r in rows { guard let x = r.all("tc")[safe: c] else { continue }; r.children.insert(blank(x), at: r.children.firstIndex { $0 === x }! + (right ? 1 : 0)) }
            for x in g.all("gridCol") { x.children.removeAll { $0.local == "extLst" } }
        }
    }
    func removeRow(_ i: Int, _ path: [Int], at r: Int) throws { try table(i, path) { t, rows in guard rows.count > 1 else { throw fail("마지막 줄입니다. 표째 지우십시오") }; guard !rows[r].all("tc").contains(where: { $0.attr("vMerge") == "1" || $0.attr("rowSpan") != nil }) else { throw fail("세로로 합친 칸이 있는 줄입니다. 먼저 나누십시오") }; t.children.removeAll { $0 === rows[r] } } }
    func removeCol(_ i: Int, _ path: [Int], at c: Int) throws {
        try table(i, path) { t, rows in
            guard let g = t.child("tblGrid"), g.all("gridCol").count > 1 else { throw fail("마지막 열입니다. 표째 지우십시오") }
            guard !rows.contains(where: { $0.all("tc")[safe: c].map { $0.attr("hMerge") == "1" || $0.attr("gridSpan") != nil } ?? false }) else { throw fail("가로로 합친 칸이 있는 열입니다. 먼저 나누십시오") }
            let x = g.all("gridCol")[c]; g.children.removeAll { $0 === x }
            for r in rows { if let y = r.all("tc")[safe: c] { r.children.removeAll { $0 === y } } }
        }
    }
    func mergeCells(_ i: Int, _ path: [Int], rows rs: ClosedRange<Int>, cols cs: ClosedRange<Int>) throws {
        try table(i, path) { _, rows in
            guard rs.count > 1 || cs.count > 1, let head = rows[safe: rs.lowerBound]?.all("tc")[safe: cs.lowerBound] else { throw fail("합칠 칸이 둘 이상이어야 합니다") }
            var more: [XNode] = []
            for r in rs { for c in cs { guard let x = rows[safe: r]?.all("tc")[safe: c] else { throw fail("표를 벗어났습니다") }
                guard x.attr("gridSpan") == nil, x.attr("rowSpan") == nil, x.attr("hMerge") == nil, x.attr("vMerge") == nil else { throw fail("이미 합친 칸이 있습니다. 먼저 나누십시오") }
                if x === head { continue }
                more += x.child("txBody")?.all("p").filter { $0.child("r") != nil } ?? []
                let b = blank(x); x.children = b.children; if c > cs.lowerBound { x.set("hMerge", "1") }; if r > rs.lowerBound { x.set("vMerge", "1") }
            } }
            if cs.count > 1 { head.set("gridSpan", String(cs.count)); for r in rs.dropFirst() { rows[r].all("tc")[cs.lowerBound].set("gridSpan", String(cs.count)) } }
            if rs.count > 1 { head.set("rowSpan", String(rs.count)); for c in cs.dropFirst() { rows[rs.lowerBound].all("tc")[c].set("rowSpan", String(rs.count)) } }
            if !more.isEmpty { head.child("txBody")?.children.append(contentsOf: more) }
        }
    }
    func splitCell(_ i: Int, _ path: [Int], _ r: Int, _ c: Int) throws {
        try table(i, path) { _, rows in
            guard let h = rows[safe: r]?.all("tc")[safe: c], h.attr("gridSpan") != nil || h.attr("rowSpan") != nil else { throw fail("합친 칸이 아닙니다") }
            for y in r..<(r + (Int(h.attr("rowSpan") ?? "1") ?? 1)) { for x in c..<(c + (Int(h.attr("gridSpan") ?? "1") ?? 1)) { rows[safe: y]?.all("tc")[safe: x]?.attrs.removeAll { ["gridSpan", "rowSpan", "hMerge", "vMerge"].contains($0.name) } } }
        }
    }
    static let tcOrder = ["lnL", "lnR", "lnT", "lnB", "lnTlToBr", "lnBlToTr", "cell3D", "noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill", "headers", "extLst"]
    private func cells(_ i: Int, _ path: [Int], _ rs: ClosedRange<Int>, _ cs: ClosedRange<Int>, _ f: (XNode) -> XNode) throws {
        try table(i, path) { _, rows in for r in rs { for c in cs { guard let x = rows[safe: r]?.all("tc")[safe: c] else { continue }; let n = f(x.child("tcPr") ?? XNode(a + "tcPr")); x.children = x.children.filter { $0.local != "tcPr" } + [n] } } }
    }
    func shadeCell(_ i: Int, _ path: [Int], _ rs: ClosedRange<Int>, _ cs: ClosedRange<Int>, _ c: UInt32?) throws { try cells(i, path, rs, cs) { p in OOXMLText.put(p.with(children: p.children.filter { !Self.fills.contains($0.local) }), c == nil ? "noFill" : "solidFill", c.map { color($0) } ?? XNode(a + "noFill"), order: Self.tcOrder) } }
    func borderCell(_ i: Int, _ path: [Int], _ rs: ClosedRange<Int>, _ cs: ClosedRange<Int>, _ c: UInt32?, width w: Double) throws {
        try cells(i, path, rs, cs) { p in ["lnL", "lnR", "lnT", "lnB"].reduce(p) { OOXMLText.put($0, $1, XNode(a + $1, c == nil ? [("w", "0")] : [("w", Self.e(w)), ("cap", "flat"), ("cmpd", "sng"), ("algn", "ctr")], [c.map { color($0) } ?? XNode(a + "noFill")] + (c == nil ? [] : [XNode(a + "prstDash", [("val", "solid")])])), order: Self.tcOrder) } }
    }
    func anchorCell(_ i: Int, _ path: [Int], _ rs: ClosedRange<Int>, _ cs: ClosedRange<Int>, _ v: String) throws { try cells(i, path, rs, cs) { p in let n = p.copy(); n.set("anchor", v); return n } }
    func sizeCell(_ i: Int, _ path: [Int], row: Int?, height h: Double?, col: Int?, width w: Double?) throws { try table(i, path) { t, rows in if let row, let h { rows[safe: row]?.set("h", Self.e(h)) }; if let col, let w { t.child("tblGrid")?.all("gridCol")[safe: col]?.set("w", Self.e(w)) } } }
    func tableStyle(_ i: Int, _ path: [Int], _ id: String) throws {
        try edit(at: i) { try ensureTableStyles(id); try table(i, path) { t, _ in
            let p = t.child("tblPr") ?? XNode(a + "tblPr"); p.children = p.children.filter { $0.local != "tableStyleId" && $0.local != "tableStyle" } + [XNode(a + "tableStyleId", [], [XNode(text: id)])]; if p.attr("firstRow") == nil { p.set("firstRow", "1"); p.set("bandRow", "1") }
            if t.child("tblPr") == nil { t.children.insert(p, at: 0) }
        } }
    }
    func tableFlag(_ i: Int, _ path: [Int], _ k: String) throws { try table(i, path) { t, _ in guard let p = t.child("tblPr") else { return }; p.set(k, p.attr(k) == "1" ? nil : "1") } }
}
extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

// MARK: - 슬라이드·디자인

extension Presentation {
    private func writeRoot(_ part: String, _ f: (XNode) throws -> XNode) throws { guard var d = doc(part) else { throw fail("부분을 읽지 못했습니다") }; d.root = try f(d.root.deep()); try package.zip.write(part, d.data()) }
    func isHidden(_ i: Int) -> Bool { ["0", "false"].contains(doc(slides[i])?.root.attr("show") ?? "1") }
    func hide(_ i: Int, _ on: Bool) throws { try edit(at: i) { try writeRoot(slides[i]) { r in r.set("show", on ? "0" : nil); return r } } }
    func setLayout(_ i: Int, _ part: String) throws {
        try edit(at: i) {
            guard let id = package.rels(slides[i]).values.first(where: { $0.type == "slideLayout" })?.id else { throw fail("레이아웃을 찾지 못했습니다") }
            try package.putRel(slides[i], id: id, type: "slideLayout", target: part)
            // 새 레이아웃에만 있는 자리(제목·본문)는 빈 것으로 넣고, 없는 자리의 빈 것은 뺀다.
            guard let lt = tree(doc(part)?.root) else { return }
            let want = lt.elements.compactMap { n in Self.props(n).ph.map { (n, $0) } }.filter { !["dt", "ftr", "sldNum"].contains($0.1.attr("type") ?? "") }
            try writeTree(i) { t in
                var kids = t.children.filter { n in guard let ph = Self.props(n).ph, !["dt", "ftr", "sldNum"].contains(ph.attr("type") ?? "") else { return true }; return Self.match(ph, in: lt) != nil || !(n.child("txBody")?.allText ?? "x").isEmpty }
                var id = nextID(t)
                for (n, ph) in want where !kids.contains(where: { k in Self.props(k).ph.map { Self.match($0, in: lt) === n } ?? false }) {
                    let q = t.prefix
                    kids.insert(XNode(q + "sp", [], [XNode(q + "nvSpPr", [], [XNode(q + "cNvPr", [("id", String(id)), ("name", Self.props(n).nv?.attr("name") ?? "자리")]), XNode(q + "cNvSpPr", [], [XNode(a + "spLocks", [("noGrp", "1")])]), XNode(q + "nvPr", [], [XNode(q + "ph", ph.attrs.map { ($0.name, $0.value) })])]), XNode(q + "spPr"), XNode(q + "txBody", [], [XNode(a + "bodyPr"), XNode(a + "lstStyle"), XNode(a + "p", [], [XNode(a + "endParaRPr", [("lang", "ko-KR")])])])]), at: kids.lastIndex { $0.local == "extLst" } ?? kids.count); id += 1
                }
                return t.with(children: kids)
            }
        }
    }
    /// 자리표시자의 크기·글자 모양을 레이아웃대로 되돌린다.
    func reset(_ i: Int) throws {
        try edit(at: i) { try writeTree(i) { t in t.with(children: t.children.map { n in
            guard n.local == "sp", Self.props(n).ph != nil else { return n }
            let m = n.deep(); m.child("spPr")?.children = []; m.child("txBody")?.child("bodyPr").map { $0.attrs = []; $0.children = [] }; m.child("txBody")?.child("lstStyle")?.children = []
            m.walk { r in if ["rPr", "endParaRPr"].contains(r.local) { r.attrs.removeAll { !["lang", "altLang", "dirty"].contains($0.name) }; r.children.removeAll { !$0.local.hasPrefix("hlink") } } }
            return m
        }) } }
    }
    func moveSlide(_ i: Int, to: Int) throws -> Int { try moveSlide(i, by: min(max(0, to), slides.count - 1) - i) }

    // MARK: 노트

    func notes(_ i: Int) -> String {
        guard let p = package.related(slides[i], "notesSlide"), let t = tree(doc(p)?.root) else { return "" }
        return t.elements.first { Self.props($0).ph?.attr("type") == "body" }?.child("txBody")?.all("p").map { $0.all("r").map { $0.child("t")?.allText ?? "" }.joined() }.joined(separator: "\n") ?? ""
    }
    func setNotes(_ i: Int, _ text: String) throws {
        try edit(at: i) {
            let ps = text.components(separatedBy: "\n").map { l in XNode("a:p", [], l.isEmpty ? [XNode("a:endParaRPr", [("lang", "ko-KR")])] : [XNode("a:r", [], [XNode("a:rPr", [("lang", "ko-KR")]), XNode("a:t", [], [XNode(text: l)])])]) }
            if let p = package.related(slides[i], "notesSlide") {
                return try writeRoot(p) { r in
                    guard let b = self.tree(r)?.elements.first(where: { Self.props($0).ph?.attr("type") == "body" })?.child("txBody") else { throw self.fail("노트의 글 자리가 없습니다") }
                    let q = b.elements.first?.prefix ?? "a:"
                    func renamed(_ n: XNode) -> XNode { n.kind != .element ? n : XNode(q + n.local, n.attrs.map { ($0.name, $0.value) }, n.children.map(renamed)) }
                    b.children = b.children.filter { $0.local != "p" } + ps.map(renamed); return r
                }
            }
            let master = try notesMaster(), part = freePart("ppt/notesSlides", "notesSlide")
            func sp(_ id: Int, _ name: String, _ ph: [(String, String)], _ body: [XNode], locks: String) -> XNode {
                XNode("p:sp", [], [XNode("p:nvSpPr", [], [XNode("p:cNvPr", [("id", String(id)), ("name", name)]), XNode("p:cNvSpPr", [], [XNode("a:spLocks", [(locks, "1")])]), XNode("p:nvPr", [], [XNode("p:ph", ph)])]), XNode("p:spPr")] + body)
            }
            let t = Self.emptyTree([sp(2, "슬라이드 그림", [("type", "sldImg")], [], locks: "noGrp"), sp(3, "노트", [("type", "body"), ("idx", "1")], [XNode("p:txBody", [], [XNode("a:bodyPr"), XNode("a:lstStyle")] + ps)], locks: "noGrp")])
            try package.zip.write(part, XDocument(root: XNode("p:notes", Self.spaces, [XNode("p:cSld", [], [t]), XNode("p:clrMapOvr", [], [XNode("a:masterClrMapping")])])).data())
            try package.setContentType(part, "application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml")
            try package.addRel(part, type: "notesMaster", target: master); try package.addRel(part, type: "slide", target: slides[i]); try package.addRel(slides[i], type: "notesSlide", target: part)
        }
    }
    static let spaces = [("xmlns:a", nsA), ("xmlns:r", nsR), ("xmlns:p", nsP)]
    static func emptyTree(_ k: [XNode]) -> XNode {
        XNode("p:spTree", [], [XNode("p:nvGrpSpPr", [], [XNode("p:cNvPr", [("id", "1"), ("name", "")]), XNode("p:cNvGrpSpPr"), XNode("p:nvPr")]), XNode("p:grpSpPr", [], [XNode("a:xfrm", [], [XNode("a:off", [("x", "0"), ("y", "0")]), XNode("a:ext", [("cx", "0"), ("cy", "0")]), XNode("a:chOff", [("x", "0"), ("y", "0")]), XNode("a:chExt", [("cx", "0"), ("cy", "0")])])])] + k)
    }
    private func notesMaster() throws -> String {
        if let m = package.related(mainPart, "notesMaster") { return m }
        let part = "ppt/notesMasters/notesMaster1.xml", theme = freePart("ppt/theme", "theme")
        guard let t = package.related(mainPart, "theme") ?? layoutPart(0).flatMap({ package.related($0, "slideMaster") }).flatMap({ package.related($0, "theme") }) else { throw fail("테마가 없는 문서입니다") }
        try package.zip.write(theme, package.zip.read(t)); try package.setContentType(theme, "application/vnd.openxmlformats-officedocument.theme+xml")
        func ph(_ id: Int, _ type: String, _ b: Box, text: Bool) -> XNode {
            XNode("p:sp", [], [XNode("p:nvSpPr", [], [XNode("p:cNvPr", [("id", String(id)), ("name", type)]), XNode("p:cNvSpPr", [], [XNode("a:spLocks", [("noGrp", "1")])]), XNode("p:nvPr", [], [XNode("p:ph", [("type", type), ("idx", text ? "3" : "2")])])]),
                XNode("p:spPr", [], [XNode("a:xfrm", [], [XNode("a:off", [("x", Self.e(b.x)), ("y", Self.e(b.y))]), XNode("a:ext", [("cx", Self.e(b.w)), ("cy", Self.e(b.h))])]), XNode("a:prstGeom", [("prst", "rect")], [XNode("a:avLst")])])]
                + (text ? [XNode("p:txBody", [], [XNode("a:bodyPr"), XNode("a:lstStyle"), XNode("a:p", [], [XNode("a:r", [], [XNode("a:rPr", [("lang", "ko-KR")]), XNode("a:t", [], [XNode(text: "노트")])])])])] : []))
        }
        let map = [("bg1", "lt1"), ("tx1", "dk1"), ("bg2", "lt2"), ("tx2", "dk2"), ("accent1", "accent1"), ("accent2", "accent2"), ("accent3", "accent3"), ("accent4", "accent4"), ("accent5", "accent5"), ("accent6", "accent6"), ("hlink", "hlink"), ("folHlink", "folHlink")]
        let root = XNode("p:notesMaster", Self.spaces, [XNode("p:cSld", [], [XNode("p:bg", [], [XNode("p:bgRef", [("idx", "1001")], [XNode("a:schemeClr", [("val", "bg1")])])]), Self.emptyTree([ph(2, "sldImg", Box(x: 90, y: 60, w: 360, h: 202), text: false), ph(3, "body", Box(x: 54, y: 290, w: 432, h: 340), text: true)])]), XNode("p:clrMap", map)])
        try package.zip.write(part, XDocument(root: root).data()); try package.setContentType(part, "application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml"); try package.addRel(part, type: "theme", target: theme)
        let rid = try package.addRel(mainPart, type: "notesMaster", target: part)
        try writeRoot(mainPart) { r in
            r.children = OOXMLText.put(r, "notesMasterIdLst", XNode(r.prefix + "notesMasterIdLst", [], [XNode(r.prefix + "notesMasterId", [("xmlns:r", Self.nsR), ("r:id", rid)])]), order: ["sldMasterIdLst", "notesMasterIdLst", "handoutMasterIdLst", "sldIdLst", "sldSz", "notesSz"]).children; return r
        }
        return part
    }

    // MARK: 바닥글·번호·날짜

    /// 켜고 끈다. 레이아웃에 있는 자리를 슬라이드에 복사한다. all 이면 모든 슬라이드(첫 장 제목 슬라이드는 뺄 수 있다).
    func setFooter(number: Bool?, date: String?, footer: String?, slides which: [Int], at now: Int) throws {
        try edit(at: now) {
            for i in which {
                guard let lp = layoutPart(i), let lt = tree(doc(lp)?.root) else { continue }
                let mt = package.related(lp, "slideMaster").flatMap { tree(doc($0)?.root) }
                func put(_ type: String, _ runs: [XNode]?) throws {
                    let src = [lt, mt].compactMap { $0?.elements.first { Self.props($0).ph?.attr("type") == type } }.first
                    try writeTree(i) { t in
                        var kids = t.children.filter { Self.props($0).ph?.attr("type") != type }
                        guard let runs else { return t.with(children: kids) }
                        let q = t.prefix, id = nextID(t), ph = src.flatMap { Self.props($0).ph }
                        // 레이아웃에 자리가 없으면 마스터의 자리와 모양을 적어 준다.
                        let own = lt.elements.contains { Self.props($0).ph?.attr("type") == type }
                        let k: Double = type == "dt" ? 0.05 : type == "ftr" ? 0.33 : 0.72
                        let spot = own ? [] : src?.child("spPr").map { $0.children.filter { $0.local == "xfrm" }.map { $0.deep() } }.flatMap { $0.isEmpty ? nil : $0 } ?? [XNode(a + "xfrm", [], [XNode(a + "off", [("x", Self.e(width * k)), ("y", Self.e(height * 0.92))]), XNode(a + "ext", [("cx", Self.e(width * 0.23)), ("cy", Self.e(height * 0.055))])])]
                        kids.insert(XNode(q + "sp", [], [XNode(q + "nvSpPr", [], [XNode(q + "cNvPr", [("id", String(id)), ("name", ["dt": "날짜", "ftr": "바닥글"][type] ?? "슬라이드 번호")]), XNode(q + "cNvSpPr", [], [XNode(a + "spLocks", [("noGrp", "1")])]), XNode(q + "nvPr", [], [XNode(q + "ph", ph?.attrs.map { ($0.name, $0.value) } ?? [("type", type), ("sz", "quarter"), ("idx", type == "dt" ? "10" : type == "ftr" ? "11" : "12")])])]),
                            XNode(q + "spPr", [], spot), XNode(q + "txBody", [], [XNode(a + "bodyPr"), XNode(a + "lstStyle"), XNode(a + "p", [], runs)])]), at: kids.lastIndex { $0.local == "extLst" } ?? kids.count)
                        return t.with(children: kids)
                    }
                }
                let rPr = XNode(a + "rPr", [("lang", "ko-KR")])
                if let n = number { try put("sldNum", n ? [XNode(a + "fld", [("id", "{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}"), ("type", "slidenum")], [rPr, XNode(a + "t", [], [XNode(text: "\(i + 1)")])])] : nil) }
                if let t = date { try put("dt", t.isEmpty ? nil : [XNode(a + "r", [], [rPr, XNode(a + "t", [], [XNode(text: t)])])]) }
                if let t = footer { try put("ftr", t.isEmpty ? nil : [XNode(a + "r", [], [rPr, XNode(a + "t", [], [XNode(text: t)])])]) }
            }
        }
    }
    func footer(_ i: Int) -> (number: Bool, date: String, text: String) { let l = tree(doc(slides[i])?.root)?.elements ?? []; func t(_ k: String) -> XNode? { l.first { Self.props($0).ph?.attr("type") == k } }; func s(_ k: String) -> String { t(k)?.child("txBody")?.all("p").first?.allText ?? "" }; return (t("sldNum") != nil, s("dt"), s("ftr")) }

    // MARK: 테마·크기·배경

    static let palettes: [(name: String, colors: [UInt32])] = [
        ("오피스", [0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47, 0x0563C1, 0x954F72]), ("파랑", [0x0B1F33, 0xFFFFFF, 0x17406D, 0xDBEFF9, 0x0F6FC6, 0x009DD9, 0x0BD0D9, 0x10CF9B, 0x7CCA62, 0xA5C249, 0xE2700C, 0x85DFD0]),
        ("초록", [0x1B2B1B, 0xFFFFFF, 0x455F51, 0xE3DED1, 0x549E39, 0x8AB833, 0xC0CF3A, 0x029676, 0x4AB5C4, 0x0989B1, 0x6B9F25, 0xBA6906]), ("주황", [0x2B1A10, 0xFFFFFF, 0x4E3B30, 0xFBEEC9, 0xF0A22E, 0xA5644E, 0xB58B80, 0xC3986D, 0xA19574, 0xC17529, 0xAD1F1F, 0xFFC42F]),
        ("보라", [0x1E1430, 0xFFFFFF, 0x373545, 0xDCD8DC, 0xAD84C6, 0x8784C7, 0x5D739A, 0x6997AF, 0x84ACB6, 0x6F8183, 0x69A020, 0x8C8C8C]), ("짙은 바탕", [0xF2F2F2, 0x1E2433, 0xC9D3E6, 0x2B3348, 0x6FA8FF, 0xFFB454, 0x7ED6A5, 0xFF7B7B, 0xB99CFF, 0x5FD4E6, 0x8FC1FF, 0xC9A7FF]),
        ("회색", [0x000000, 0xFFFFFF, 0x404040, 0xEDEDED, 0x595959, 0x7F7F7F, 0xA6A6A6, 0x404040, 0xBFBFBF, 0x262626, 0x5F5F5F, 0x919191])]
    static let fontSets: [(name: String, head: String, body: String)] = [("맑은 고딕", "맑은 고딕", "맑은 고딕"), ("나눔고딕", "나눔고딕", "나눔고딕"), ("바탕 제목 · 고딕 본문", "바탕", "맑은 고딕"), ("나눔명조", "나눔명조", "나눔명조"), ("돋움", "돋움", "돋움")]
    private var themes: [String] { Array(Set(package.rels(mainPart).values.filter { $0.type == "slideMaster" }.compactMap { package.related($0.target, "theme") })).sorted() }
    func setPalette(_ k: Int, at i: Int) throws {
        let names = ["dk1", "lt1", "dk2", "lt2", "accent1", "accent2", "accent3", "accent4", "accent5", "accent6", "hlink", "folHlink"], p = Self.palettes[k]
        try edit(at: i) { for t in themes { try writeRoot(t) { r in
            guard let s = r.path("themeElements", "clrScheme") else { return r }
            s.set("name", p.name); s.children = zip(names, p.colors).map { n, c in XNode(s.prefix + n, [], [XNode(s.prefix + "srgbClr", [("val", Num.hex(c))])]) }; return r
        } } }
    }
    func setFonts(_ k: Int, at i: Int) throws {
        let f = Self.fontSets[k]
        try edit(at: i) { for t in themes { try writeRoot(t) { r in
            guard let s = r.path("themeElements", "fontScheme") else { return r }
            s.set("name", f.name)
            for (n, v) in [("majorFont", f.head), ("minorFont", f.body)] { guard let x = s.child(n) else { continue }; x.child("latin")?.set("typeface", v); x.child("latin")?.set("panose", nil); x.child("ea")?.set("typeface", v); x.all("font").first { $0.attr("script") == "Hang" }?.set("typeface", v) }
            return r
        } } }
    }
    /// 슬라이드 크기. 있는 개체는 비율대로 줄이거나 늘려 가운데에 앉힌다.
    func setSize(_ w: Double, _ h: Double, at i: Int) throws {
        guard w != width || h != height else { return }
        let k = min(w / width, h / height), dx = (w - width * k) / 2, dy = (h - height * k) / 2, (ow, oh) = (width, height)
        try edit(at: i) {
            let masters = package.rels(mainPart).values.filter { $0.type == "slideMaster" }.map(\.target), layouts = masters.flatMap { m in package.rels(m).values.filter { $0.type == "slideLayout" }.map(\.target) }
            for p in Array(Set(slides + masters + layouts)) { try writeRoot(p) { r in
                guard let t = r.path("cSld", "spTree") else { return r }
                for n in t.elements where Self.drawables.contains(n.local) {
                    guard let x = Self.xfrm(n), let o = x.child("off"), let e = x.child("ext") else { continue }
                    func v(_ n: XNode, _ a: String) -> Double { Double(n.attr(a) ?? "") ?? 0 }
                    let whole = v(o, "x") <= 1 && abs(v(e, "cx") / Self.emu - ow) < 2, tall = v(o, "y") <= 1 && abs(v(e, "cy") / Self.emu - oh) < 2      // 바탕을 덮는 것은 새 크기를 덮게
                    o.set("x", String(Int(whole ? 0 : v(o, "x") * k + dx * Self.emu))); o.set("y", String(Int(tall ? 0 : v(o, "y") * k + dy * Self.emu)))
                    e.set("cx", String(Int(whole ? w * Self.emu : v(e, "cx") * k))); e.set("cy", String(Int(tall ? h * Self.emu : v(e, "cy") * k)))
                    if n.local == "graphicFrame" { n.walk { y in if y.local == "gridCol" { y.set("w", String(Int(v(y, "w") * k))) }; if y.local == "tr", y.attr("h") != nil { y.set("h", String(Int(v(y, "h") * k))) } } }
                }
                return r
            } }
            try writeRoot(mainPart) { r in guard let s = r.child("sldSz") else { return r }; s.attrs = []; s.set("cx", Self.e(w)); s.set("cy", Self.e(h)); if abs(w / h - 4 / 3) < 0.01 { s.set("type", "screen4x3") }; return r }
        }
    }
    enum Ground { case color(UInt32), gradient(UInt32, UInt32), picture(Data, String), none }
    func setBackground(_ g: Ground, slides which: [Int], at now: Int) throws {
        try edit(at: now) {
            var pic: String?
            if case .picture(let d, let x) = g { let p = Self.free(package, "ppt/media/tvimage", x); try package.zip.write(p, d); try package.setDefaultType(x, "image/" + x); pic = p }
            for i in which {
                let rid = try pic.map { try package.addRel(slides[i], type: "image", target: $0) }
                try writeRoot(slides[i]) { r in
                    guard let c = r.child("cSld") else { return r }
                    c.children.removeAll { $0.local == "bg" }
                    let fill: XNode?
                    switch g {
                    case .color(let v): fill = self.color(v)
                    case .gradient(let x, let y): fill = self.gradFill(x, y, 90)
                    case .picture: fill = XNode(self.a + "blipFill", [("dpi", "0"), ("rotWithShape", "1")], [XNode(self.a + "blip", [("xmlns:r", Self.nsR), ("r:embed", rid ?? "")]), XNode(self.a + "stretch", [], [XNode(self.a + "fillRect")])])
                    case .none: fill = nil
                    }
                    if let fill { c.children.insert(XNode(r.prefix + "bg", [], [XNode(r.prefix + "bgPr", [], [fill, XNode(self.a + "effectLst")])]), at: 0) }
                    return r
                }
            }
        }
    }

    /// 새 문서의 본보기.
    static let templates: [(String, (Data) throws -> Data)] = [
        ("보고 발표", { try build($0, 1, 0, ["보고 제목": "부서 · 이름 · 날짜", "차례": "배경\n현황\n검토 결과\n향후 계획", "배경": "", "현황": "", "검토 결과": "", "향후 계획": "", "감사합니다": ""]) }),
        ("제안서", { try build($0, 3, 0, ["제안 제목": "회사 · 날짜", "해결하려는 문제": "", "제안하는 방법": "", "기대 효과": "", "일정과 비용": "", "문의": ""]) }),
        ("어두운 화면 발표", { try build($0, 5, 0, ["제목": "부제목", "첫째": "", "둘째": "", "셋째": ""]) }),
    ]
    private static func build(_ blank: Data, _ palette: Int, _ fonts: Int, _ pages: KeyValuePairs<String, String>) throws -> Data {
        let p = try Presentation(data: blank); try p.setPalette(palette, at: 0); try p.setFonts(fonts, at: 0)
        for (k, x) in pages.enumerated() {
            if k > 0 { let l = p.layouts(0), body = l.first { q in tree(p, q.part).contains("title") && tree(p, q.part).contains("obj") } ?? l[min(1, l.count - 1)]; _ = try p.addSlide(after: k - 1, layout: body.part) }
            let s = p.shapes(k).filter { $0.editable && $0.placeholder != nil }
            for (t, o) in zip([x.key, x.value], s) where !t.isEmpty {
                let (b, d) = p.text(k, .shape(o.path)), m = TextEditorModel(blocks: b, dialect: d); m.paste(t); try p.setText(k, .shape(o.path), m.blocks, d)
            }
        }
        try p.setFooter(number: true, date: nil, footer: nil, slides: Array(p.slides.indices.dropFirst()), at: 0)
        return p.serialized()
    }
    private static func tree(_ p: Presentation, _ part: String) -> [String] { p.tree(p.doc(part)?.root)?.elements.compactMap { props($0).ph.map { $0.attr("type") ?? "obj" } } ?? [] }
}
