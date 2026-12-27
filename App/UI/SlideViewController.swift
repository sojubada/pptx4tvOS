import UIKit

/// 발표 편집 화면 — 왼쪽 슬라이드 띠, 가운데 무대. 개체를 고르고, 끌고, 두 번 눌러 글을 고친다.
final class SlideViewController: EditorViewController {
    private let deck: Presentation
    private let canvas = SlideCanvas(frame: .zero), strip = SlideStrip(frame: .zero)
    private var index = 0
    private var shapes: [SlideShape] = []
    private var selection: Int? { didSet { canvas.selected = selection; canvas.moving = false; refresh() } }
    private var editor: (view: FlowView, model: TextEditorModel, target: TextTarget, dialect: DrawingDialect, box: UIView)?
    private var clip: XNode?
    private var snapshot: (rev: Int, data: Data)?
    private static var hangul = false

    init(deck: Presentation, ref: DocumentRef) { self.deck = deck; super.init(ref: ref) }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override func viewDidLoad() {
        super.viewDidLoad()
        for v in [canvas, strip] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; stage.addSubview(v) }
        NSLayoutConstraint.activate([
            strip.leadingAnchor.constraint(equalTo: stage.leadingAnchor), strip.topAnchor.constraint(equalTo: stage.topAnchor), strip.bottomAnchor.constraint(equalTo: stage.bottomAnchor), strip.widthAnchor.constraint(equalToConstant: 290),
            canvas.leadingAnchor.constraint(equalTo: strip.trailingAnchor), canvas.trailingAnchor.constraint(equalTo: stage.trailingAnchor), canvas.topAnchor.constraint(equalTo: stage.topAnchor), canvas.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
        ])
        canvas.slideSize = CGSize(width: deck.width, height: deck.height)
        strip.aspect = CGFloat(deck.height / deck.width)
        canvas.onResize = { [weak self] in self?.render(); self?.placeEditor() }
        strip.want = { [weak self] i in self?.thumb(i) }
        DiagLog.info(.parse, "deck", detail: "slides=\(deck.slides.count) w=\(Int(deck.width)) h=\(Int(deck.height))")
        show(0)
    }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { inTools || inMemos ? super.preferredFocusEnvironments : [canvas] }

    // MARK: 그리기

    private func bytes() -> Data {
        if let s = snapshot, s.rev == deck.revision { return s.data }
        let d = deck.serialized(); snapshot = (deck.revision, d); return d
    }
    private func key(_ i: Int) -> String {
        let p = deck.slides[i]
        return "\(ObjectIdentifier(deck).hashValue)|\(p)|\(deck.package.zip.entries.first { $0.name == p }?.crc ?? 0)|\(i)"
    }
    private func show(_ i: Int, select path: [Int]? = nil) {
        index = min(max(0, i), deck.slides.count - 1)
        shapes = deck.shapes(index)
        canvas.shapes = shapes; canvas.draft = nil
        selection = path.flatMap { p in shapes.firstIndex { $0.path == p } }
        strip.count = deck.slides.count; strip.current = index
        placeMemos(); render(); refresh()
    }

    // MARK: 메모

    private var active: String?
    private func placeMemos() { canvas.memos = deck.memos(index).map { ("\(index)|\($0.id)", $0.x, $0.y, $0.items.count, $0.done) }; canvas.activeMemo = memoHere }
    override func loadMemos() -> [MemoThread] { deck.memoThreads() }
    override func memosChanged(_ l: [MemoThread]) { placeMemos() }
    override var memoHere: String? { active.flatMap { a in canvas.memos.contains { $0.id == a } ? a : nil } ?? canvas.memos.first?.id }
    override var memoTarget: String? { "\(index + 1)번 슬라이드" + (selection.map { "   ·   \(shapes[$0].title) " + shapes[$0].text.prefix(70) } ?? "") }
    override func memoPin() -> () -> Void { let i = index, k = selection; return { if self.index != i { self.show(i) }; self.selection = k.flatMap { self.shapes.indices.contains($0) ? $0 : nil } } }
    override func memoGo(_ id: String) {
        guard let p = Presentation.spot(id), deck.slides.indices.contains(p.slide) else { return }
        active = id
        if p.slide != index { show(p.slide) } else { canvas.activeMemo = memoHere; refresh() }
    }
    private func memoDone() { shapes = deck.shapes(index); canvas.shapes = shapes; placeMemos() }
    override func memoAdd(_ text: String, author: String) throws {
        let s = selection.map { shapes[$0].path }.flatMap { $0.count == 1 ? $0 : nil }, had = Set(deck.memos(index).map(\.id))
        try deck.addMemo(index, text, author: author, shape: s)
        active = deck.memos(index).first { !had.contains($0.id) }.map { "\(index)|\($0.id)" }; memoDone()
    }
    override func memoReply(_ thread: String, _ text: String, author: String) throws { if let p = Presentation.spot(thread) { try deck.addMemo(p.slide, text, author: author, parent: p.memo); memoDone() } }
    override func memoEdit(_ thread: String, _ item: String, _ text: String) throws { if let p = Presentation.spot(thread) { try deck.setMemo(p.slide, item, text); memoDone() } }
    override func memoDelete(_ thread: String, _ item: String) throws { if let p = Presentation.spot(thread) { try deck.setMemo(p.slide, item, nil); memoDone() } }
    override func memoResolve(_ thread: String, _ on: Bool) throws { if let p = Presentation.spot(thread) { try deck.resolveMemo(p.slide, p.memo, on); memoDone() } }

    private var wanted = ""
    private func render() {
        guard canvas.bounds.width > 0, canvas.zoom > 0 else { return }
        let k = key(index), data = bytes(), i = index, px = Int(canvas.page.width * UIScreen.main.scale)
        wanted = k
        SlideEngine.page({ data }, index: i, key: k) { [weak self] page in
            guard let self, self.wanted == k else { return }
            guard let page else { self.toast("이 슬라이드를 그리지 못했습니다"); return }
            SlideEngine.image(page, pixels: px) { img in if self.wanted == k { self.canvas.image = img } }
            SlideEngine.image(page, pixels: 440) { img in self.strip.images[i] = img; self.thumbKeys[i] = k }
        }
    }
    private var thumbKeys: [Int: String] = [:]
    private var asked = Set<String>()
    private func thumb(_ i: Int) {
        let k = key(i)
        guard !asked.contains(k) else { return }
        asked.insert(k)
        let data = bytes()
        DispatchQueue.main.async {
            SlideEngine.page({ data }, index: i, key: k) { [weak self] page in
                guard let page else { return }
                SlideEngine.image(page, pixels: 440) { img in guard let self, i < self.deck.slides.count, self.key(i) == k else { return }; self.strip.images[i] = img; self.thumbKeys[i] = k; self.asked.remove(k) }
            }
        }
    }
    /// 고친 뒤: 장 수나 내용이 달라진 작은 그림을 버리고 다시 그린다.
    private func changed(_ i: Int, select path: [Int]? = nil) {
        strip.images = strip.images.filter { k, _ in k < deck.slides.count && thumbKeys[k] == key(k) }
        asked = []
        show(i, select: path)
    }
    private func attempt(_ f: () throws -> Void) { do { try f() } catch { message("고치지 못했습니다", error.localizedDescription) } }

    // MARK: 상태

    override var statusText: String {
        let s = selection.map { shapes[$0] }
        return "\(index + 1) / \(deck.slides.count)장" + (s.map { "   ·   \($0.title)   ·   \(Int($0.frame.w))×\(Int($0.frame.h))" + (canvas.moving ? "   ·   방향키로 옮기기, 가운데 = 끝" : "") } ?? "   ·   개체 \(shapes.filter { $0.path.count == 1 }.count)개")
    }
    override var statusRightText: String { editor.map { ($0.model.hangulMode ? "가 한글" : "A 영문") + "   ·   글 고치는 중 (Esc = 끝)" } ?? "" }
    override var isDirty: Bool { deck.isDirty || (editor?.model.isDirty ?? false) }
    override var revision: Int { deck.revision }
    override func saveJob() -> () throws -> (data: Data, digest: String) { let d = bytes(); return { (d, try Presentation.digest(d)) } }
    override func digest(of data: Data) throws -> String {
        // 다시 풀어 모든 부분의 CRC 까지 맞는지 본다.
        let z = try ZipArchive(data: data)
        for n in z.names where !n.hasSuffix("/") { _ = try z.read(n) }
        return try Presentation.digest(data)
    }
    override func saved(revision r: Int) { if r == deck.revision { deck.markSaved() } }

    // MARK: 글 고치기

    private func target(_ k: Int, at p: (x: Double, y: Double)? = nil) -> (TextTarget, Box)? {
        let s = shapes[k]
        guard s.editable else { return nil }
        guard s.kind == .table else { return (.shape(s.path), s.frame) }
        let kx = s.cols.reduce(0, +) > 0 ? s.frame.w / s.cols.reduce(0, +) : 1, ky = s.rows.reduce(0, +) > 0 ? s.frame.h / s.rows.reduce(0, +) : 1
        var r = 0, c = 0, x = s.frame.x, y = s.frame.y
        if let p {
            while r + 1 < s.rows.count, p.y > y + s.rows[r] * ky { y += s.rows[r] * ky; r += 1 }
            while c + 1 < s.cols.count, p.x > x + s.cols[c] * kx { x += s.cols[c] * kx; c += 1 }
        }
        guard s.rows.indices.contains(r), s.cols.indices.contains(c) else { return nil }
        return (.cell(s.path, r, c), Box(x: x, y: y, w: s.cols[c] * kx, h: s.rows[r] * ky))
    }
    private func cellTarget(_ k: Int, _ r: Int, _ c: Int) -> (TextTarget, Box)? {
        let s = shapes[k]
        let kx = s.frame.w / max(1, s.cols.reduce(0, +)), ky = s.frame.h / max(1, s.rows.reduce(0, +))
        guard s.rows.indices.contains(r), s.cols.indices.contains(c) else { return nil }
        return (.cell(s.path, r, c), Box(x: s.frame.x + s.cols.prefix(c).reduce(0, +) * kx, y: s.frame.y + s.rows.prefix(r).reduce(0, +) * ky, w: s.cols[c] * kx, h: s.rows[r] * ky))
    }
    private func edit(_ t: (TextTarget, Box)?, all: Bool = false) {
        guard let (target, frame) = t else { return }
        commitEditing()
        let (blocks, d) = deck.text(index, target)
        let m = TextEditorModel(blocks: blocks, dialect: d)
        // 밝은 글자는 어두운 판에서 고친다.
        let col = m.currentStyle.color ?? 0, lum = (Double(col >> 16 & 255) * 0.3 + Double(col >> 8 & 255) * 0.59 + Double(col & 255) * 0.11) / 255
        let z = canvas.zoom, wide = max(frame.w, 160)
        let v = FlowView(model: m, geometry: .init(width: CGFloat(wide), height: nil, insets: UIEdgeInsets(top: 4, left: 7, bottom: 4, right: 7)), style: .box, labels: { d.labels($0) })
        let look = deck.look(index, target)
        v.paper = look.fill.map { Theme.rgb($0) } ?? (lum > 0.6 ? Theme.rgb(0x3A2E2A) : .white)
        editAnchor = look.anchor
        v.zoom = z
        let box = UIView()
        box.backgroundColor = v.paper; box.layer.cornerRadius = 6; box.layer.borderWidth = 4; box.layer.borderColor = Theme.rgb(0xE4572E).cgColor; box.clipsToBounds = true
        box.addSubview(v); canvas.addSubview(box)
        editor = (v, m, target, d, box)
        editFrame = frame
        m.hangulMode = Self.hangul
        if all { m.selectAll() } else { m.moveToDocumentEdge(end: true, extend: false) }
        v.onMove = { [weak self] in self?.placeEditor(); self?.refresh() }
        placeEditor(); refresh()
    }
    private var editFrame = Box(), editAnchor = "t"
    private var placing = false
    private func placeEditor() {
        guard let e = editor, !placing else { return }
        placing = true; defer { placing = false }
        let r = canvas.toView(editFrame), h = min(canvas.bounds.height - 8, max(r.height, e.view.layout.size.height * e.view.zoom)), w = max(r.width, 160 * e.view.zoom)
        let y = min(max(4, r.minY), canvas.bounds.height - h - 4), x = min(max(4, r.minX), max(4, canvas.bounds.width - w - 4))
        e.box.frame = CGRect(x: x, y: y, width: w, height: h)
        let room = max(0, h - e.view.layout.size.height * e.view.zoom), top = editAnchor == "ctr" ? room / 2 : editAnchor == "b" ? room : 0
        e.view.frame = CGRect(x: 0, y: top, width: w, height: h - top)
    }
    override func commitEditing() {
        guard let e = editor else { return }
        e.model.commit()
        Self.hangul = e.model.hangulMode
        e.box.removeFromSuperview(); editor = nil
        let path: [Int]
        switch e.target { case .shape(let p): path = p; case .cell(let p, _, _): path = p }
        if e.model.isDirty { attempt { try deck.setText(index, e.target, e.model.blocks, e.dialect) }; changed(index, select: path) } else { refresh() }
    }
    private func apply(_ p: StylePatch) {
        if let e = editor { e.model.apply(p); refresh(); return }
        forText { $0.selectAll(); $0.apply(p) }
    }
    private func apply(_ p: ParaPatch) {
        if let e = editor { e.model.apply(p); refresh(); return }
        forText { $0.selectAll(); $0.apply(p) }
    }
    /// 고른 개체의 글 전체에 바로 한다.
    private func forText(_ f: (TextEditorModel) -> Void) {
        guard let k = selection, shapes[k].editable, shapes[k].kind == .text else { return toast("글이 있는 개체를 먼저 고르십시오") }
        let t = TextTarget.shape(shapes[k].path), (b, d) = deck.text(index, t), m = TextEditorModel(blocks: b, dialect: d)
        f(m)
        guard m.isDirty else { return }
        attempt { try deck.setText(index, t, m.blocks, d) }
        changed(index, select: shapes[k].path)
    }
    private var style: (CharStyle, ParaStyle)? {
        if let e = editor { return (e.model.currentStyle, e.model.currentParaStyle) }
        guard let k = selection, shapes[k].kind == .text else { return nil }
        if let c = styleCache, c.rev == deck.revision, c.path == shapes[k].path, c.slide == index { return c.style }
        let (b, d) = deck.text(index, .shape(shapes[k].path)), m = TextEditorModel(blocks: b, dialect: d)
        let s = (m.currentStyle, m.currentParaStyle)
        styleCache = (deck.revision, index, shapes[k].path, s)
        return s
    }
    private var styleCache: (rev: Int, slide: Int, path: [Int], style: (CharStyle, ParaStyle))?

    override func printSource() -> PrintSource? {
        SlidePrint(count: deck.slides.count, size: CGSize(width: deck.width, height: deck.height), data: bytes(), key: deck.slides.indices.map(key))
    }

    // MARK: 도구

    override var tools: [Tool] {
        func w(_ f: @escaping (SlideViewController) -> Void) -> () -> Void { { [weak self] in self.map(f) } }
        func on(_ f: @escaping (SlideViewController) -> Bool) -> () -> Bool { { [weak self] in self.map(f) ?? false } }
        func align(_ a: Align, _ i: String, _ t: String) -> Tool { Tool(id: a.rawValue, icon: i, title: t, isOn: on { $0.style?.1.align == a }, run: w { $0.apply(ParaPatch(align: a)) }) }
        func size(_ d: Int) -> () -> Void { w { s in s.apply(StylePatch(size: TextSizes.step(s.style?.0.size ?? 18, d))) } }
        return [
            Tool(id: "play", icon: "ic.vw.fullscreen", title: "발표 시작 (F5)", run: w { $0.play() }),
            Tool(id: "save", icon: "ic.fl.save", title: "저장", run: w { $0.save() }),
            Tool(id: "undo", icon: "ic.ed.undo", title: "되돌리기", isEnabled: on { $0.deck.canUndo || ($0.editor?.model.canUndo ?? false) }, run: w { $0.history(true) }),
            Tool(id: "redo", icon: "ic.ed.redo", title: "다시 하기", isEnabled: on { $0.deck.canRedo || ($0.editor?.model.canRedo ?? false) }, run: w { $0.history(false) }), .gap,
            Tool(id: "slide", icon: "ic.fl.new", title: "슬라이드 넣기·옮기기·지우기", run: w { $0.slideMenu() }),
            Tool(id: "text", icon: "ic.ob.textbox", title: "글상자 넣기", run: w { $0.add(.textBox) }),
            Tool(id: "shape", icon: "ic.ob.shapes", title: "도형 넣기", run: w { s in s.choose("도형 넣기", nil, [("사각형", { s.add(.rect) }), ("둥근 사각형", { s.add(.roundRect) }), ("타원", { s.add(.ellipse) }), ("화살표", { s.add(.rightArrow) }), ("선", { s.add(.line) })]) }), .gap,
            Tool(id: "smaller", icon: "", title: "글자 작게", glyph: "가−", run: size(-1)),
            Tool(id: "size", icon: "", title: "글자 크기", live: { [weak self] in self?.style.map { $0.0.size == $0.0.size.rounded() ? String(Int($0.0.size)) : String(format: "%.1f", $0.0.size) } ?? "–" }, run: w { $0.pickSize() }),
            Tool(id: "bigger", icon: "", title: "글자 크게", glyph: "가+", run: size(1)),
            Tool(id: "bold", icon: "ic.ch.bold", title: "굵게", isOn: on { $0.style?.0.bold ?? false }, run: w { s in s.apply(StylePatch(bold: !(s.style?.0.bold ?? false))) }),
            Tool(id: "color", icon: "ic.ch.color", title: "글자 색", run: w { $0.pickColor(fill: false) }),
            align(.left, "ic.pa.alignl", "왼쪽 정렬"), align(.center, "ic.pa.alignc", "가운데 정렬"), align(.right, "ic.pa.alignr", "오른쪽 정렬"),
            Tool(id: "bullet", icon: "ic.pa.bullet", title: "글머리표", isOn: on { $0.style?.1.bullet != nil }, run: w { s in s.apply(ParaPatch(list: s.style?.1.bullet == nil ? .bullet : ListKind.none)) }), .gap,
        ] + memoTools + [.gap,
            Tool(id: "fill", icon: "ic.ob.fill", title: "도형 색", run: w { $0.pickColor(fill: true) }),
            Tool(id: "order", icon: "ic.ob.order", title: "개체: 앞뒤·복제·지우기", run: w { $0.shapeMenu() }),
            printTool,
            Tool(id: "close", icon: "ic.fl.close", title: "닫기", run: w { $0.askClose() }),
        ]
    }
    private func history(_ undo: Bool) {
        if let e = editor { _ = undo ? e.model.undo() : e.model.redo(); refresh(); return }
        if let i = undo ? deck.undo(current: index) : deck.redo(current: index) { changed(i) }
    }
    private func add(_ k: Presentation.NewShape) {
        commitEditing()
        attempt {
            let p = try deck.add(index, k)
            changed(index, select: p)
            if k == .textBox, let s = selection { edit(target(s)) }
        }
    }
    private func pickSize() {
        ask("글자 크기", fields: [("크기", style.map { String(Int($0.0.size)) } ?? "18", false)]) { v in if let d = Double(v[0]), (1...400).contains(d) { self.apply(StylePatch(size: d)) } }
    }
    private func pickColor(fill: Bool) {
        if fill, selection == nil { return toast("도형을 먼저 고르십시오") }
        let l: [(String, UInt32?)] = (fill ? [("채우지 않음", nil)] : []) + Theme.palette.map { ($0.0, $0.1) }
        choose(fill ? "도형 색" : "글자 색", nil, l.map { c in (c.0, {
            if !fill { self.apply(StylePatch(color: .some(c.1))); return }
            guard let k = self.selection, [.text, .line].contains(self.shapes[k].kind) else { return self.toast("이 개체에는 색을 넣을 수 없습니다") }
            let p = self.shapes[k].path
            self.commitEditing(); self.attempt { try self.deck.setFill(self.index, p, c.1) }; self.changed(self.index, select: p)
        }) })
    }
    private func slideMenu() {
        commitEditing()
        let i = index, n = deck.slides.count
        var l: [(String, () -> Void)] = [("새 슬라이드 (Ctrl+M)", { self.newSlide() }), ("다른 레이아웃으로 새 슬라이드", {
            self.choose("레이아웃", nil, self.deck.layouts(i).prefix(14).map { x in (x.name, { self.attempt { self.changed(try self.deck.addSlide(after: i, layout: x.part)) } }) })
        }), ("이 슬라이드 복제", { self.attempt { self.changed(try self.deck.duplicateSlide(i)) } })]
        if i > 0 { l.append(("앞으로 옮기기", { self.attempt { self.changed(try self.deck.moveSlide(i, by: -1)) } })) }
        if i < n - 1 { l.append(("뒤로 옮기기", { self.attempt { self.changed(try self.deck.moveSlide(i, by: 1)) } })) }
        if n > 1 { l.append(("이 슬라이드 지우기", { self.attempt { try self.deck.deleteSlide(i); self.changed(min(i, self.deck.slides.count - 1)) } })) }
        l += memoMenuItems
        choose("\(i + 1)번 슬라이드", nil, l)
    }
    private func newSlide() { commitEditing(); attempt { changed(try deck.addSlide(after: index)); if let k = shapes.firstIndex(where: { $0.editable }) { selection = k } } }
    private func shapeMenu() {
        commitEditing()
        guard let k = selection else { return toast("개체를 먼저 고르십시오") }
        let s = shapes[k], p = s.path
        var l: [(String, () -> Void)] = []
        if s.editable { l.append(("글 고치기", { self.edit(self.target(k)) })) }
        l += memoMenuItems
        if p.count == 1 {
            l += [("방향키로 옮기기", { self.canvas.moving = true; self.refresh() }), ("크게", { self.scale(1.1) }), ("작게", { self.scale(1 / 1.1) }),
                  ("맨 앞으로", { self.attempt { let q = try self.deck.reorder(self.index, p, front: true); self.changed(self.index, select: q) } }),
                  ("맨 뒤로", { self.attempt { let q = try self.deck.reorder(self.index, p, front: false); self.changed(self.index, select: q) } }),
                  ("복제 (Ctrl+D)", { self.duplicate() })]
        }
        l.append(("지우기", { self.remove() }))
        choose(s.title, s.text.isEmpty ? nil : String(s.text.prefix(60)), l)
    }
    private func duplicate() {
        guard let k = selection, shapes[k].path.count == 1 else { return }
        attempt { let q = try deck.duplicate(index, shapes[k].path); changed(index, select: q) }
    }
    private func remove() {
        guard let k = selection else { return }
        attempt { try deck.delete(index, shapes[k].path) }
        changed(index)
    }
    private func setFrame(_ b: Box) {
        guard let k = selection else { return }
        let s = shapes[k]
        guard s.path.count == 1 else { return toast("묶음 안의 개체는 묶음째 옮겨 주십시오") }
        attempt { try deck.setFrame(index, s.path, b, rotation: s.rotation) }
        changed(index, select: s.path)
    }
    private func nudge(_ dx: Double, _ dy: Double) { if let k = selection { var b = shapes[k].frame; b.x += dx; b.y += dy; let m = canvas.moving; setFrame(b); canvas.moving = m } }
    private func resize(_ dw: Double, _ dh: Double) { if let k = selection { var b = shapes[k].frame; b.w = max(4, b.w + dw); b.h = max(4, b.h + dh); setFrame(b) } }
    private func scale(_ f: Double) { if let k = selection { let b = shapes[k].frame; setFrame(Box(x: b.midX - b.w * f / 2, y: b.midY - b.h * f / 2, w: b.w * f, h: b.h * f)) } }
    private func play() {
        commitEditing()
        let d = bytes(), v = ShowViewController(count: deck.slides.count, start: index, data: d, key: { [weak self] in self?.key($0) ?? "\($0)" })
        v.onEnd = { [weak self] i in self?.show(i) }
        present(v, animated: true)
    }
    override func zoom(_ d: Int) { if d != 0 { scale(d > 0 ? 1.1 : 1 / 1.1) } }

    // MARK: 키

    private func cycle(_ d: Int) {
        let l = shapes.indices.filter { shapes[$0].path.count == 1 }
        guard !l.isEmpty else { return }
        let at = selection.flatMap { l.firstIndex(of: $0) }
        selection = l[at.map { ($0 + d + l.count) % l.count } ?? (d > 0 ? 0 : l.count - 1)]
    }
    override func documentKey(_ code: Int, _ m: UIKeyModifierFlags) -> Bool {
        let sc = KeyboardProfileStore.shared.isShortcut(m), sh = m.contains(.shift), alt = m.contains(.alternate)
        let k = HIDKey.self
        if code == k.f5 { play(); return true }
        if let e = editor {
            // 표에서 Tab 은 다음 칸.
            if code == k.tab, case .cell(let p, let r, let c) = e.target, let s = shapes.firstIndex(where: { $0.path == p }) {
                let n = shapes[s].cols.count, i = r * n + c + (sh ? -1 : 1)
                commitEditing()
                if i >= 0, let j = shapes.firstIndex(where: { $0.path == p }) { edit(cellTarget(j, i / n, i % n), all: true) }
                return true
            }
            return e.view.handleKey(code, shift: sh, alt: alt, shortcut: sc)
        }
        let step = sh ? 1.0 : 9.0
        switch code {
        case k.up, k.down, k.left, k.right:
            let d = (code == k.left ? -1.0 : code == k.right ? 1 : 0, code == k.up ? -1.0 : code == k.down ? 1 : 0)
            if selection == nil { show(index + (d.0 + d.1 > 0 ? 1 : -1)) } else if alt { resize(d.0 * step, d.1 * step) } else { nudge(d.0 * step, d.1 * step) }
            return true
        case k.pageUp, k.pageDown: show(index + (code == k.pageDown ? 1 : -1)); return true
        case k.home, k.end: show(code == k.home ? 0 : deck.slides.count - 1); return true
        case k.tab: cycle(sh ? -1 : 1); return true
        case k.returnKey, k.keypadEnter, k.f2:
            if canvas.moving { canvas.moving = false; refresh() } else if let s = selection { edit(target(s)) } else { cycle(1) }
            return true
        case k.backspace, k.deleteForward: remove(); return true
        default: break
        }
        if sc {
            guard let l = LatinKeyMap.latin(code: code, shift: false) else { return false }
            switch l {
            case "z": history(!sh)
            case "y": history(false)
            case "m": newSlide()
            case "d": if selection != nil { duplicate() } else { attempt { changed(try deck.duplicateSlide(index)) } }
            case "c": if let s = selection { AppClipboard.set(text: shapes[s].text); copied = (index, shapes[s].path); toast("복사했습니다") }
            case "x": if let s = selection { AppClipboard.set(text: shapes[s].text); clip = deck.node(index, shapes[s].path); copied = nil; remove(); toast("오려 두었습니다") }
            case "v": paste()
            case "b": apply(StylePatch(bold: !(style?.0.bold ?? false)))
            case "i": apply(StylePatch(italic: !(style?.0.italic ?? false)))
            case "u": apply(StylePatch(underline: !(style?.0.underline ?? false)))
            case "l": apply(ParaPatch(align: .left))
            case "e": apply(ParaPatch(align: .center))
            case "r": apply(ParaPatch(align: .right))
            case "]", ".": apply(StylePatch(size: TextSizes.step(style?.0.size ?? 18, 1)))
            case "[", ",": apply(StylePatch(size: TextSizes.step(style?.0.size ?? 18, -1)))
            case "f": askFind()
            default: return false
            }
            return true
        }
        if KeyboardProfileStore.shared.isHangulToggle(code) { Self.hangul.toggle(); toast(Self.hangul ? "한글" : "영문"); return true }
        // 개체를 고르고 글자를 치면 바로 글을 고친다.
        if KeyInput.latin(code, shift: sh) != nil {
            // 고른 것이 없으면 빈 제목·본문 자리부터, 그것도 없으면 새 글상자에 친다.
            if selection == nil { if let e = shapes.firstIndex(where: { $0.placeholder != nil && $0.editable && $0.text.isEmpty }) { selection = e } else { add(.textBox); return editor?.view.handleKey(code, shift: sh, alt: false, shortcut: false) ?? false } }
            guard let s = selection, let t = target(s) else { return false }
            edit(t); return editor?.view.handleKey(code, shift: sh, alt: false, shortcut: false) ?? false
        }
        return false
    }
    private var copied: (slide: Int, path: [Int])?
    private func paste() {
        attempt {
            if let c = copied, deck.slides.indices.contains(c.slide), let n = deck.node(c.slide, c.path) {
                let q = c.slide == index ? try deck.duplicate(index, c.path) : try deck.insert(index, n, from: c.slide)
                changed(index, select: q)
            } else if let n = clip { let q = try deck.insert(index, n, from: index); changed(index, select: q) }
            else if let t = AppClipboard.text { add(.textBox); editor?.model.paste(t) }
        }
    }
    private var lastFind = ""
    private func askFind() {
        ask("찾기", "모든 슬라이드의 글에서 찾습니다.", fields: [("찾을 글", lastFind, false)]) { v in
            self.lastFind = v[0]
            guard !v[0].isEmpty else { return }
            let n = self.deck.slides.count
            for d in 0...n {
                let i = (self.index + d) % n
                for s in self.deck.shapes(i) where s.text.range(of: v[0], options: .caseInsensitive) != nil {
                    if d == 0, let k = self.selection, self.shapes[k].path == s.path || self.shapes.firstIndex(where: { $0.path == s.path }) ?? 0 < k { continue }
                    return self.show(i, select: s.path)
                }
            }
            self.toast("‘\(v[0])’ 없음")
        }
    }
    override func documentEscape() -> Bool {
        if editor != nil { commitEditing(); return true }
        if canvas.moving { canvas.moving = false; refresh(); return true }
        if selection != nil { selection = nil; return true }
        return false
    }

    // MARK: 리모컨·마우스

    override func remote(_ t: UIPress.PressType) {
        if canvas.moving {
            switch t {
            case .upArrow: nudge(0, -12)
            case .downArrow: nudge(0, 12)
            case .leftArrow: nudge(-12, 0)
            case .rightArrow: nudge(12, 0)
            default: canvas.moving = false; refresh()
            }
            return
        }
        switch t {
        case .leftArrow: show(index - 1)
        case .rightArrow: show(index + 1)
        case .upArrow: cycle(-1)
        case .downArrow: cycle(1)
        case .select:
            guard let k = selection else { return slideMenu() }
            let s = shapes[k]
            if s.kind == .text {
                choose(s.title, nil, [("글 고치기", { self.remoteText(k) }), ("옮기기", { self.canvas.moving = true; self.refresh() }), ("크게", { self.scale(1.1) }), ("작게", { self.scale(1 / 1.1) }), ("지우기", { self.remove() })] + memoMenuItems + [("도구 막대", { self.setTools(true) })])
            } else { shapeMenu() }
        default: break
        }
    }
    /// 리모컨만으로: 문단을 고르고 시스템 입력 창에서 고친다.
    private func remoteText(_ k: Int) {
        let t = TextTarget.shape(shapes[k].path), (b, d) = deck.text(index, t), m = TextEditorModel(blocks: b, dialect: d), path = shapes[k].path
        let go = { (i: Int) in
            let p = m.para([i])
            self.typeWithSystemKeyboard("글 고치기", initial: p?.string ?? "") { s in
                m.setSelection(anchor: Pos(path: [i], offset: 0), focus: Pos(path: [i], offset: p?.length ?? 0))
                if s.isEmpty { m.deleteBackward() } else { m.insert(s) }
                self.attempt { try self.deck.setText(self.index, t, m.blocks, d) }; self.changed(self.index, select: path)
            }
        }
        if b.count <= 1 { go(0) } else { choose("어느 줄을 고칠까요?", nil, b.indices.prefix(12).map { i in ("\(i + 1). " + String((m.para([i])?.string ?? "").prefix(30)), { go(i) }) }) }
    }

    private var drag: (grip: SlideCanvas.Grip, from: (x: Double, y: Double), box: Box)?
    private var lastDown: (time: Double, shape: [Int]) = (0, [])
    override func contentDown(_ p: CGPoint) {
        let q = stage.convert(p, to: strip)
        if strip.bounds.contains(q) { commitEditing(); if let i = strip.hit(q) { show(i) }; return }
        let c = stage.convert(p, to: canvas)
        if let e = editor {
            if e.box.frame.contains(c) { e.view.pointerDown(canvas.convert(c, to: e.view)); return }
            commitEditing()
        }
        if let id = canvas.memo(at: c) { memoGo(id); showMemos(true); return }
        let at = canvas.toSlide(c)
        if let g = canvas.grip(at: c), let k = selection, shapes[k].path.count == 1 { drag = (g, at, shapes[k].frame); return }
        // 위에 있는 것부터. 묶음은 통째로 고르고, 두 번 누르면 안의 글을 고친다.
        let hits = shapes.indices.reversed().filter { shapes[$0].hit(at.x, at.y) }
        guard let top = hits.first(where: { shapes[$0].path.count == 1 }) else { selection = nil; return }
        let now = CACurrentMediaTime()
        if lastDown.shape == shapes[top].path, now - lastDown.time < 0.45, let leaf = hits.first(where: { shapes[$0].editable && shapes[$0].path.starts(with: shapes[top].path) }) {
            lastDown = (0, []); drag = nil
            selection = top
            edit(target(leaf, at: at)); return
        }
        lastDown = (now, shapes[top].path)
        if selection != top { selection = top }
        drag = (.move, at, shapes[top].frame)
    }
    override func contentDrag(_ p: CGPoint) {
        let c = stage.convert(p, to: canvas)
        if let e = editor { e.view.pointerDrag(canvas.convert(c, to: e.view)); return }
        guard let d = drag, let k = selection else { return }
        let at = canvas.toSlide(c)
        var dx = at.x - d.from.x, dy = at.y - d.from.y
        if d.grip == .move, abs(dx) + abs(dy) < 3, canvas.draft == nil { return }
        var b = d.box
        if d.grip == .move { b.x += dx; b.y += dy } else {
            // 돌아간 개체의 손잡이는 개체의 축을 따라 움직인다.
            let r = -shapes[k].rotation * .pi / 180
            (dx, dy) = (dx * cos(r) - dy * sin(r), dx * sin(r) + dy * cos(r))
            let corner = [.nw, .ne, .se, .sw].contains(d.grip) && shapes[k].kind == .picture && b.w > 0
            if [.e, .ne, .se].contains(d.grip) { b.w = max(4, b.w + dx) }
            if [.w, .nw, .sw].contains(d.grip) { let n = max(4, b.w - dx); b.x += b.w - n; b.w = n }
            if [.s, .se, .sw].contains(d.grip) { b.h = max(4, b.h + dy) }
            if [.n, .nw, .ne].contains(d.grip) { let n = max(4, b.h - dy); b.y += b.h - n; b.h = n }
            if corner {     // 그림은 모서리로 끌면 비율을 지킨다
                let h = b.w * d.box.h / d.box.w
                if [.nw, .ne].contains(d.grip) { b.y = d.box.y + d.box.h - h } else { b.y = d.box.y }
                b.h = h
            }
        }
        canvas.draft = b
    }
    override func contentUp(_ p: CGPoint) {
        drag = nil
        guard let b = canvas.draft else { return }
        canvas.draft = nil
        setFrame(b)
    }
    override func contentWheel(_ n: Int, _ p: CGPoint) {
        if editor != nil { return }
        if strip.frame.contains(p) { strip.scroll(CGFloat(-n) * 120) } else { show(index - (n > 0 ? 1 : -1)) }
    }
    override var contentPushStep: CGFloat { 450 }      // 한 칸이 한 장이라 넉넉히
    override func contentSecondary(_ p: CGPoint) {
        commitEditing()
        let c = stage.convert(p, to: canvas), at = canvas.toSlide(c)
        if !strip.frame.contains(p), let k = shapes.indices.reversed().first(where: { shapes[$0].path.count == 1 && shapes[$0].hit(at.x, at.y) }) { selection = k; shapeMenu() }
        else { if let i = strip.hit(stage.convert(p, to: strip)) { show(i) }; slideMenu() }
    }
}
extension SlideCanvas: AutopilotReadable { var autopilotText: String { shapes.map { "\($0.title):\($0.text)" }.joined(separator: "\n") } }

/// 발표 보기 — 화면 가득 한 장씩.
final class ShowViewController: UIViewController, KeyCommandTarget, PointerContentTarget {
    private let count: Int, data: Data, key: (Int) -> String
    private var index: Int
    private let view1 = UIImageView(), hint = UILabel()
    var onEnd: ((Int) -> Void)?
    init(count: Int, start: Int, data: Data, key: @escaping (Int) -> String) { self.count = count; index = start; self.data = data; self.key = key; super.init(nibName: nil, bundle: nil); modalPresentationStyle = .fullScreen }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view1.contentMode = .scaleAspectFit; view1.frame = view.bounds; view1.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(view1)
        hint.font = Theme.font(24, .semibold); hint.textColor = .white; hint.backgroundColor = UIColor.black.withAlphaComponent(0.6); hint.textAlignment = .center
        hint.frame = CGRect(x: view.bounds.width / 2 - 380, y: view.bounds.height - 90, width: 760, height: 50); hint.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin, .flexibleRightMargin]
        view.addSubview(hint)
        go(index)
        UIView.animate(withDuration: 0.6, delay: 3, options: []) { self.hint.alpha = 0 }
        DiagLog.info(.ui, "screen enter", detail: "screen=show n=\(count)")
    }
    private func go(_ i: Int) {
        guard i >= 0 else { return }
        guard i < count else { return end() }
        index = i
        hint.text = "\(i + 1) / \(count)   ·   ◀ ▶ 넘기기 · 메뉴 또는 Esc = 끝"
        let d = data
        for (n, k) in [i, i + 1].enumerated() where k < count {
            SlideEngine.page({ d }, index: k, key: key(k)) { [weak self] p in
                guard let self, n == 0, self.index == k, let p else { return }
                let b = p.getBoxRect(.mediaBox), s = self.view.bounds.size, w = min(s.width, s.height * b.width / max(1, b.height))
                SlideEngine.image(p, pixels: Int(w * UIScreen.main.scale)) { img in if self.index == k { self.view1.image = img.map { UIImage(cgImage: $0) } } }
            }
        }
    }
    private func end() { onEnd?(index); dismiss(animated: true) }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for p in presses {
            switch p.type {
            case .rightArrow, .downArrow, .select, .playPause: go(index + 1)
            case .leftArrow, .upArrow: go(index - 1)
            case .menu: end()
            default: super.pressesBegan(presses, with: event)
            }
        }
    }
    func handleKey(code: Int, modifiers: UIKeyModifierFlags) -> Bool {
        switch code {
        case HIDKey.right, HIDKey.down, HIDKey.space, HIDKey.pageDown, HIDKey.returnKey: go(index + 1)
        case HIDKey.left, HIDKey.up, HIDKey.backspace, HIDKey.pageUp: go(index - 1)
        case HIDKey.home: go(0)
        case HIDKey.end: go(count - 1)
        case HIDKey.escape, HIDKey.f5: end()
        default: return false
        }
        return true
    }
    func pointerContentContains(_ p: CGPoint) -> Bool { true }
    var pointerPushStep: CGFloat { 450 }
    func pointerDown(at p: CGPoint) { go(index + 1) }
    func pointerDrag(to p: CGPoint) {}
    func pointerUp(at p: CGPoint) {}
    func pointerWheel(_ n: Int, at p: CGPoint) { go(index - (n > 0 ? 1 : -1)) }
    func pointerSecondary(at p: CGPoint) -> Bool { end(); return true }
}
