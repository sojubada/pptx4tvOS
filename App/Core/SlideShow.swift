import Foundation

/// 슬라이드 전환과 애니메이션을 파일에서 읽어 재생할 모양으로 푼다(편집은 하지 않는다).
struct SlideTransition: Equatable {
    enum Kind: String { case none, cut, fade, push, wipe, split, cover, uncover, zoom, circle, dissolve, blinds, wheel }
    var kind = Kind.none
    /// 어느 쪽에서 오나: l·r·u·d (오피스의 dir: 움직이는 쪽)
    var dir = "l"
    var seconds = 0.7
    /// 이 시간이 지나면 저절로 다음 장으로. 누르기로 넘길 수 있나.
    var auto: Double?, click = true
}
struct SlideEffect: Equatable {
    enum Class: String { case entr, exit, emph, path }
    enum Motion: Equatable { case appear, fade, fly(String), wipe(String), zoom, growTurn, spin(Double), scale(Double), bounce, split(Bool), shape(String), blinds(Bool), rise(Double), swivel, pulse, path([(Double, Double)]), dim
        static func == (a: Motion, b: Motion) -> Bool { "\(a)" == "\(b)" }
    }
    var shape: String               // cNvPr id
    var paras: ClosedRange<Int>?    // 문단만
    var cls = Class.entr
    var motion = Motion.fade
    var delay = 0.0, seconds = 0.5, repeats = 1.0
    var reverses = false
}

extension Presentation {
    func transition(_ i: Int) -> SlideTransition {
        guard let r = doc(slides[i])?.root else { return SlideTransition() }
        var t = SlideTransition()
        // 새 전환은 AlternateContent 안에 있다: 아는 것이면 Choice, 모르면 Fallback.
        let alt = r.all("AlternateContent").compactMap { x in x.child("Choice")?.child("transition").map { ($0, x.child("Fallback")?.child("transition")) } }.first
        guard let n = alt?.0 ?? r.child("transition") else { return t }
        t.seconds = n.attr("dur").flatMap(Double.init).map { $0 / 1000 } ?? ["slow": 1.0, "med": 0.7, "fast": 0.4][n.attr("spd") ?? "fast"] ?? 0.5
        t.auto = n.attr("advTm").flatMap(Double.init).map { $0 / 1000 }; t.click = !["0", "false"].contains(n.attr("advClick") ?? "1")
        func read(_ e: XNode?) -> Bool {
            guard let e else { return false }
            let dir = e.attr("dir")
            switch e.local {
            case "fade", "morph", "flash", "prism", "vortex", "ripple", "honeycomb", "glitter", "reveal", "shred", "switch", "flip", "gallery", "conveyor", "ferris", "window", "doors", "warp", "flythrough", "pan": t.kind = e.local == "pan" || e.local == "gallery" || e.local == "conveyor" ? .push : e.local == "doors" || e.local == "window" ? .split : e.local == "warp" || e.local == "flythrough" ? .zoom : .fade
            case "cut": t.kind = .cut
            case "push": t.kind = .push
            case "wipe", "strips": t.kind = .wipe
            case "split": t.kind = .split; t.dir = e.attr("orient") == "vert" ? "v" : "h"; return true
            case "cover": t.kind = .cover
            case "pull": t.kind = .uncover
            case "zoom", "newsflash": t.kind = .zoom
            case "circle", "diamond", "plus", "wedge", "clock": t.kind = .circle
            case "dissolve", "checker", "random": t.kind = .dissolve
            case "blinds", "comb", "randomBar": t.kind = .blinds; t.dir = (dir ?? "horz") == "vert" ? "v" : "h"; return true
            case "wheel", "wheelReverse": t.kind = .wheel
            default: return false
            }
            t.dir = dir ?? "l"; return true
        }
        let first = n.elements.first { !["sndAc", "extLst"].contains($0.local) }
        if !read(first), !read(alt?.1?.elements.first { !["sndAc", "extLst"].contains($0.local) }) { t.kind = first == nil ? .none : .fade }
        return t
    }

    /// 누를 때마다 할 일들. 첫 묶음이 "저절로"면 auto 가 참이다.
    func effects(_ i: Int) -> (clicks: [[SlideEffect]], auto: Bool) {
        guard let root = doc(slides[i])?.root, let main = root.child("timing")?.first(where: { $0.local == "cTn" && $0.attr("nodeType") == "mainSeq" }) else { return ([], false) }
        func ms(_ v: String?) -> Double? { v == "indefinite" ? nil : v.flatMap(Double.init).map { $0 / 1000 } }
        func delay(_ c: XNode) -> Double? { let d = c.child("stCondLst")?.child("cond")?.attr("delay"); return d == "indefinite" ? nil : ms(d) ?? 0 }
        var clicks: [[SlideEffect]] = [], auto = false
        for (k, click) in (main.child("childTnLst")?.elements ?? []).enumerated() {
            guard let c = click.child("cTn") else { continue }
            var list: [SlideEffect] = []
            for group in c.child("childTnLst")?.elements ?? [] {
                guard let g = group.child("cTn") else { continue }
                let base = delay(g) ?? 0
                for x in g.child("childTnLst")?.elements ?? [] {
                    guard let e = x.child("cTn"), e.attr("presetClass") != nil || e.child("childTnLst") != nil else { continue }
                    if k == 0, list.isEmpty, ["withEffect", "afterEffect"].contains(e.attr("nodeType") ?? "") { auto = true }
                    for var f in read(e) { f.delay += base + (delay(e) ?? 0); list.append(f) }
                }
            }
            if !list.isEmpty { clicks.append(list) }
        }
        return (clicks, auto)
    }
    private func read(_ e: XNode) -> [SlideEffect] {
        let cls = SlideEffect.Class(rawValue: e.attr("presetClass") ?? "") ?? .emph, id = Int(e.attr("presetID") ?? "") ?? 0, sub = Int(e.attr("presetSubtype") ?? "") ?? 0
        guard ["entr", "exit", "emph", "path"].contains(e.attr("presetClass") ?? "entr") else { return [] }      // 소리·동영상은 뺀다
        var targets: [(String, ClosedRange<Int>?)] = [], longest = 0.0, scale: Double?, spin: Double?, path: [(Double, Double)]?
        e.walk { n in
            if n.local == "spTgt", let s = n.attr("spid") {
                let r = n.child("txEl")?.child("pRg"), a = r?.attr("st").flatMap(Int.init), b = r?.attr("end").flatMap(Int.init), p = a.flatMap { x in b.map { x...max(x, $0) } }
                if !targets.contains(where: { $0.0 == s && $0.1 == p }) { targets.append((s, p)) }
            }
            if n.local == "cTn", n !== e, let d = n.attr("dur").flatMap(Double.init) { longest = max(longest, d / 1000 + (Double(n.child("stCondLst")?.child("cond")?.attr("delay") ?? "") ?? 0) / 1000) }
            if n.local == "animScale", let b = n.child("by") ?? n.child("to"), let v = b.attr("x").flatMap(Double.init) { scale = v / 100_000 }
            if n.local == "animRot", let v = n.attr("by").flatMap(Double.init) { spin = v / 60000 }
            if n.local == "animMotion", let p = n.attr("path") { path = Self.motion(p) }
        }
        let side = [8: "l", 4: "b", 1: "t", 2: "r", 9: "tl", 3: "tr", 12: "bl", 6: "br"][sub]
        let m: SlideEffect.Motion
        if cls == .path || path != nil && cls == .emph { m = .path(path ?? []) }
        else if cls == .emph {
            switch id { case 6: m = .scale(scale ?? 1.5); case 8: m = .spin(spin ?? 360); case 9, 24: m = .dim; default: m = scale.map { .scale($0) } ?? spin.map { abs($0) >= 90 ? .spin($0) : .pulse } ?? .pulse }
        } else {
            switch id {
            case 1: m = .appear
            case 2, 7, 28: m = .fly(side ?? "b")
            case 12: m = .fly(side ?? "b")
            case 3, 14: m = .blinds(sub == 5)
            case 4, 6, 8, 13, 20, 21: m = .shape([4: "box", 6: "circle", 8: "diamond", 13: "plus", 20: "circle", 21: "circle"][id]!)
            case 16: m = .split(sub == 21 || sub == 37 || sub == 42)
            case 17: m = .wipe(side ?? "l")
            case 18, 22: m = .wipe(side ?? "l")
            case 19, 45: m = .swivel
            case 23, 53, 52, 50: m = .zoom
            case 26: m = .bounce
            case 31, 35, 15, 49, 56: m = .growTurn
            case 37, 42, 29, 30, 34, 38, 39, 40, 41, 43, 44, 48, 51, 54, 55: m = .rise(1)
            case 47: m = .rise(-1)
            default: m = .fade
            }
        }
        let rep = e.attr("repeatCount") == "indefinite" ? 4 : (e.attr("repeatCount").flatMap(Double.init) ?? 1000) / 1000
        return targets.map { SlideEffect(shape: $0.0, paras: $0.1, cls: cls, motion: m, delay: 0, seconds: m == .appear ? 0 : min(20, max(0.05, longest > 0 ? longest : 0.5)), repeats: max(1, rep), reverses: e.attr("autoRev") == "1") }
    }
    /// 이동 경로 "M 0 0 L 0.25 0 C … E" — 슬라이드 크기에 대한 비율. 곡선은 잘게 나눈 점으로.
    static func motion(_ s: String) -> [(Double, Double)] {
        var out: [(Double, Double)] = [], start = (0.0, 0.0), nums: [Double] = [], cmd: Character = "M", cur = (0.0, 0.0)
        func flush() {
            let rel = cmd.isLowercase
            func p(_ k: Int) -> (Double, Double) { rel ? (cur.0 + nums[k], cur.1 + nums[k + 1]) : (nums[k], nums[k + 1]) }
            switch Character(cmd.uppercased()) {
            case "M", "L": var k = 0; while k + 1 < nums.count { cur = p(k); if out.isEmpty { start = cur }; out.append(cur); k += 2 }
            case "C":
                var k = 0
                while k + 5 < nums.count {
                    let (a, b, c, d) = (cur, p(k), p(k + 2), p(k + 4))
                    for n in 1...12 { let t = Double(n) / 12, u = 1 - t; func f(_ g: ((Double, Double)) -> Double) -> Double { u * u * u * g(a) + 3 * u * u * t * g(b) + 3 * u * t * t * g(c) + t * t * t * g(d) }; out.append((f { $0.0 }, f { $0.1 })) }
                    cur = d; k += 6
                }
            case "Z": out.append(start); cur = start
            default: break
            }
            nums = []
        }
        var word = ""
        func push() { if let v = Double(word) { nums.append(v) }; word = "" }
        for c in s {
            if "MLCZEmlcze".contains(c), !(("Ee").contains(c) && !word.isEmpty && word.last?.isNumber == true && s.contains("E-")) { push(); if !nums.isEmpty || cmd == "Z" || cmd == "z" { flush() }; cmd = c; if c == "Z" || c == "z" { flush(); cmd = "M" } }
            else if c == " " || c == "," || c == "\n" { push() }
            else if c == "-", !word.isEmpty, word.last != "E", word.last != "e" { push(); word = "-" }
            else { word.append(c) }
        }
        push(); if !nums.isEmpty { flush() }
        return out
    }

    /// 겹을 나눠 그리려고, 고른 것만 남긴 슬라이드의 바이트를 만든다.
    /// keep 이 참을 주는 맨 위 개체만 남기고, base 가 아니면 배경과 마스터의 그림도 뺀다. paras 가 있으면 그 문단만 보이게(나머지는 투명하게) 한다.
    /// bare 면 그 개체의 채움과 선도 뺀다(문단만 따로 띄울 때).
    func layer(_ i: Int, base: Bool, paras: (path: [Int], bare: Bool, show: (Int) -> Bool)? = nil, keep: (Int) -> Bool) -> Data? {
        guard var d = doc(slides[i]), let c = d.root.child("cSld"), let t = c.child("spTree") else { return nil }
        let kids = t.children.enumerated().compactMap { k, n -> XNode? in
            guard Self.drawables.contains(n.local) else { return n }
            guard keep(k) else { return nil }
            guard let p = paras, p.path == [k] else { return n }
            let m = n.deep()
            if p.bare, let s = m.child("spPr") {
                s.children = s.children.filter { ["xfrm", "prstGeom", "custGeom"].contains($0.local) } + [XNode(a + "noFill"), XNode(a + "ln", [], [XNode(a + "noFill")])]
                m.child("style")?.children = m.child("style")?.children.map { $0.local == "fontRef" ? $0 : XNode($0.name, [("idx", "0")], $0.children) } ?? []
            }
            for (q, x) in (m.child("txBody")?.all("p") ?? []).enumerated() where !p.show(q) { clear(x) }
            return m
        }
        let nc = c.with(children: (base ? c.children : c.children.filter { $0.local != "bg" }).map { $0 === t ? t.with(children: kids) : $0 })
        if !base { nc.children.insert(XNode(d.root.prefix + "bg", [], [XNode(d.root.prefix + "bgPr", [], [XNode(a + "noFill"), XNode(a + "effectLst")])]), at: 0) }
        d.root = d.root.with(children: d.root.children.filter { $0.local != "timing" }.map { $0 === c ? nc : $0 })
        if !base { d.root.set("showMasterSp", "0") }
        var p = package
        do { try p.zip.write(slides[i], d.data()) } catch { return nil }
        return p.zip.serialized()
    }
    /// 문단을 보이지 않게(자리는 지키고).
    private func clear(_ p: XNode) {
        let none = XNode(a + "solidFill", [], [XNode(a + "srgbClr", [("val", "FFFFFF")], [XNode(a + "alpha", [("val", "0")])])])
        for r in p.children where ["r", "fld"].contains(r.local) {
            let o = r.child("rPr") ?? XNode(a + "rPr"), n = OOXMLText.put(o.with(children: o.children.filter { !Self.fills.contains($0.local) && $0.local != "ln" && $0.local != "highlight" }), "solidFill", none, order: DrawingDialect.rOrder)
            n.set("u", "none"); n.set("strike", "noStrike"); r.children = [n] + r.children.filter { $0.local != "rPr" }
        }
        // 글머리도 숨긴다.
        let pp = p.child("pPr") ?? XNode(a + "pPr"), keep = pp.children.filter { !["buNone", "buAutoNum", "buChar", "buBlip", "buClr", "buClrTx"].contains($0.local) }
        p.children = [pp.with(children: keep.filter { ["lnSpc", "spcBef", "spcAft"].contains($0.local) } + [XNode(a + "buNone")] + keep.filter { ["tabLst", "defRPr", "extLst"].contains($0.local) })] + p.children.filter { $0.local != "pPr" }
    }
}

/// 발표할 때 한 장을 겹으로 나눈 것.
struct SlidePlan {
    struct Layer { var bytes: Data; var key: String; var shape: String?; var paras: ClosedRange<Int>?; var box: Box }
    var layers: [Layer] = [], clicks: [[SlideEffect]] = [], auto = false, transition = SlideTransition()
    var links: [(box: Box, to: String)] = []
}
extension Presentation {
    /// 움직이는 개체마다 한 겹, 그 사이의 가만있는 것들은 묶어서 한 겹.
    func plan(_ i: Int, key: String, most: Int = 30) -> SlidePlan {
        var p = SlidePlan(); p.transition = transition(i)
        let all = shapes(i), top = all.filter { $0.path.count == 1 }.sorted { $0.path[0] < $1.path[0] }
        p.links = top.compactMap { s in link(i, s.path).map { (s.frame, $0) } }
        var (clicks, auto) = effects(i)
        // 묶음 안의 개체를 가리키면 묶음째 움직인다.
        func owner(_ id: String) -> String? { all.first { $0.id == id }.flatMap { s in s.path.count == 1 ? s.id : top.first { $0.path[0] == s.path[0] }?.id } }
        clicks = clicks.map { l in l.compactMap { e in owner(e.shape).map { var x = e; x.shape = $0; return x } } }.filter { !$0.isEmpty }
        let moving = Set(clicks.joined().map(\.shape)), whole = Box(x: 0, y: 0, w: width, h: height)
        guard !moving.isEmpty else { p.layers = [.init(bytes: serialized(), key: key, shape: nil, paras: nil, box: whole)]; return p }
        p.clicks = clicks; p.auto = auto
        var still: [Int] = [], first = true, n = 0
        func add(_ d: Data?, _ s: String?, _ q: ClosedRange<Int>?, _ b: Box) { if let d { p.layers.append(.init(bytes: d, key: "\(key)#\(n)", shape: s, paras: q, box: b)); n += 1 } }
        func flush() { if first || !still.isEmpty { let k = Set(still); add(layer(i, base: first) { k.contains($0) }, nil, nil, whole) }; still = []; first = false }
        for s in top {
            guard moving.contains(s.id), n < most else { still.append(s.path[0]); continue }
            flush()
            let ranges = Array(Set(clicks.joined().filter { $0.shape == s.id }.compactMap { $0.paras?.lowerBound })).sorted(), k = s.path[0]
            guard !ranges.isEmpty else { add(layer(i, base: false) { $0 == k }, s.id, nil, s.frame); continue }
            let spans = ranges.compactMap { a in clicks.joined().first { $0.shape == s.id && $0.paras?.lowerBound == a }?.paras }
            add(layer(i, base: false, paras: (s.path, false, { q in !spans.contains { $0.contains(q) } })) { $0 == k }, s.id, nil, s.frame)
            for r in spans { add(layer(i, base: false, paras: (s.path, true, { r.contains($0) })) { $0 == k }, s.id, r, s.frame) }
        }
        flush(); return p
    }
    // MARK: 쇼 설정
    private var presProps: String { package.related(mainPart, "presProps") ?? "ppt/presProps.xml" }
    var loops: Bool { ["1", "true"].contains(package.xmlIfPresent(presProps)?.root.child("showPr")?.attr("loop") ?? "") }
    func setLoop(_ on: Bool, at i: Int) throws {
        try edit(at: i) {
            let p = presProps, new = !package.zip.contains(p)
            var d = package.xmlIfPresent(p) ?? XDocument(root: XNode("p:presentationPr", Self.spaces))
            let q = d.root.prefix, s = d.root.child("showPr")?.deep() ?? XNode(q + "showPr", [("showNarration", "1")], [XNode(q + "present"), XNode(q + "sldAll")]); s.set("loop", on ? "1" : nil)
            d.root = OOXMLText.put(d.root, "showPr", s, order: ["htmlPubPr", "webPr", "prnPr", "showPr", "clrMru", "extLst"]); try package.zip.write(p, d.data())
            if new { try package.addRel(mainPart, type: "presProps", target: p); try package.setContentType(p, "application/vnd.openxmlformats-officedocument.presentationml.presProps+xml") }
        }
    }
}
