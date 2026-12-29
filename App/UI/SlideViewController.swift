import UIKit

/// 발표 편집 화면 — 왼쪽 슬라이드 띠, 가운데 무대. 개체를 고르고, 끌고, 두 번 눌러 글을 고친다.
final class SlideViewController: EditorViewController {
    let deck: Presentation
    let canvas = SlideCanvas(frame: .zero), strip = SlideStrip(frame: .zero)
    var index = 0
    var shapes: [SlideShape] = []
    var selection: Int? { didSet { canvas.selected = selection; canvas.moving = false; if selection == nil { more = []; canvas.more = [] }; refresh() } }
    /// 함께 고른 개체들(Shift 를 누르고 누르거나, 선택 창에서).
    var more: [Int] = []
    var brush: (shape: [XNode], run: XNode?)?
    /// 표에서 마지막으로 만진 칸.
    var lastCell: (path: [Int], r: Int, c: Int)?
    var cellNow: (Int, Int) { guard let l = lastCell, let o = one, o.path == l.path else { return (0, 0) }; return (min(l.r, max(0, o.rows.count - 1)), min(l.c, max(0, o.cols.count - 1))) }
    weak var sorter: SorterViewController?
    override var commands: [CommandGroup] { slideCommands }
    override var exports: [(title: String, ext: String, make: () throws -> Data)] { slideExports }
    /// 글 일부를 고른 채로 ‘모든 기능’을 열 수 있게, 여기서는 글 고치기를 끝내지 않는다.
    override var keepsEditing: Bool { editor != nil }
    override var docInfo: DocInfo? { get { DocInfo.read(deck.package) } set { if let i = newValue { attempt { try deck.edit(at: index) { try i.write(&deck.package) } } } } }
    override var inspections: [(title: String, count: Int, clear: () -> Void)] {
        let n = deck.slides.indices.filter { !deck.notes($0).isEmpty }, h = deck.slides.indices.filter { deck.isHidden($0) }
        return [("메모", deck.memoThreads().count, { for t in self.deck.memoThreads() { if let i = t.items.first { try? self.memoDelete(t.id, i.id) } } }), ("슬라이드 노트", n.count, { self.attempt { try self.deck.edit(at: self.index) { for i in n { try self.deck.setNotes(i, "") } } }; self.changed(self.index) }),
                ("숨긴 슬라이드", h.count, { self.attempt { for i in h.reversed() where self.deck.slides.count > 1 { try self.deck.deleteSlide(i) } }; self.changed(0) })]
    }
    override func testGo(_ p: String) -> Bool { testPlace(p) }
    override func testValue(_ p: String) -> String? { testText(p) }
    var editor: (view: FlowView, model: TextEditorModel, target: TextTarget, dialect: DrawingDialect, box: UIView)?
    /// 복사하거나 오려 둔 개체들(그때의 모습 그대로).
    var clip: (nodes: [XNode], links: [String: OfficePackage.Rel], part: String, cut: Bool, text: String)?
    var snapshot: (rev: Int, data: Data)?
    static var hangul = false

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

    func bytes() -> Data {
        if let s = snapshot, s.rev == deck.revision { return s.data }
        let d = deck.serialized(); snapshot = (deck.revision, d); return d
    }
    func key(_ i: Int) -> String {
        let p = deck.slides[i]
        return "\(ObjectIdentifier(deck).hashValue)|\(p)|\(deck.package.zip.entries.first { $0.name == p }?.crc ?? 0)|\(i)"
    }
    func show(_ i: Int, select path: [Int]? = nil) {
        index = min(max(0, i), deck.slides.count - 1)
        shapes = deck.shapes(index)
        canvas.shapes = shapes; canvas.draft = nil
        more = []; canvas.more = []
        canvas.slideSize = CGSize(width: deck.width, height: deck.height); strip.aspect = CGFloat(deck.height / deck.width)
        selection = path.flatMap { p in shapes.firstIndex { $0.path == p } }
        strip.count = deck.slides.count; strip.current = index
        placeMemos(); render(); refresh()
    }

    // MARK: 메모

    var active: String?
    func placeMemos() { canvas.memos = deck.memos(index).map { ("\(index)|\($0.id)", $0.x, $0.y, $0.items.count, $0.done) }; canvas.activeMemo = memoHere }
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
    func memoDone() { shapes = deck.shapes(index); canvas.shapes = shapes; placeMemos() }
    override func memoAdd(_ text: String, author: String) throws {
        let s = selection.map { shapes[$0].path }.flatMap { $0.count == 1 ? $0 : nil }, had = Set(deck.memos(index).map(\.id))
        try deck.addMemo(index, text, author: author, shape: s)
        active = deck.memos(index).first { !had.contains($0.id) }.map { "\(index)|\($0.id)" }; memoDone()
    }
    override func memoReply(_ thread: String, _ text: String, author: String) throws { if let p = Presentation.spot(thread) { try deck.addMemo(p.slide, text, author: author, parent: p.memo); memoDone() } }
    override func memoEdit(_ thread: String, _ item: String, _ text: String) throws { if let p = Presentation.spot(thread) { try deck.setMemo(p.slide, item, text); memoDone() } }
    override func memoDelete(_ thread: String, _ item: String) throws { if let p = Presentation.spot(thread) { try deck.setMemo(p.slide, item, nil); memoDone() } }
    override func memoResolve(_ thread: String, _ on: Bool) throws { if let p = Presentation.spot(thread) { try deck.resolveMemo(p.slide, p.memo, on); memoDone() } }

    var wanted = ""
    func render() {
        guard canvas.bounds.width > 0, canvas.zoom > 0 else { return }
        let k = key(index), data = bytes(), i = index, px = min(5200, Int(canvas.page.width * UIScreen.main.scale))
        wanted = k
        SlideEngine.page({ data }, index: i, key: k) { [weak self] page in
            guard let self, self.wanted == k else { return }
            guard let page else { self.toast("이 슬라이드를 그리지 못했습니다"); return }
            SlideEngine.image(page, pixels: px) { img in if self.wanted == k { self.canvas.image = img } }
            SlideEngine.image(page, pixels: 440) { img in self.strip.images[i] = img; self.thumbKeys[i] = k; self.sorter?.refresh() }
        }
    }
    var thumbKeys: [Int: String] = [:]
    var asked = Set<String>()
    func thumb(_ i: Int) {
        let k = key(i)
        guard !asked.contains(k) else { return }
        asked.insert(k)
        let data = bytes()
        DispatchQueue.main.async {
            SlideEngine.page({ data }, index: i, key: k) { [weak self] page in
                guard let page else { return }
                SlideEngine.image(page, pixels: 440) { img in guard let self, i < self.deck.slides.count, self.key(i) == k else { return }; self.strip.images[i] = img; self.thumbKeys[i] = k; self.asked.remove(k); self.sorter?.refresh() }
            }
        }
    }
    /// 고친 뒤: 장 수나 내용이 달라진 작은 그림을 버리고 다시 그린다.
    func changed(_ i: Int, select path: [Int]? = nil) {
        strip.images = strip.images.filter { k, _ in k < deck.slides.count && thumbKeys[k] == key(k) }
        asked = []
        show(i, select: path)
    }
    func attempt(_ f: () throws -> Void) { do { try f() } catch { message("고치지 못했습니다", error.localizedDescription) } }

    // MARK: 상태

    override var statusText: String {
        let s = selection.map { shapes[$0] }
        return "\(index + 1) / \(deck.slides.count)장" + (deck.isHidden(index) ? " (숨김)" : "") + (s.map { "   ·   \($0.title)   ·   \(Int($0.frame.w))×\(Int($0.frame.h))" + (canvas.moving ? "   ·   방향키로 옮기기, 가운데 = 끝" : "") + (more.isEmpty ? "" : "   ·   함께 고른 개체 \(more.count + 1)개") } ?? "   ·   개체 \(shapes.filter { $0.path.count == 1 }.count)개")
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

    func target(_ k: Int, at p: (x: Double, y: Double)? = nil) -> (TextTarget, Box)? {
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
    func cellTarget(_ k: Int, _ r: Int, _ c: Int) -> (TextTarget, Box)? {
        let s = shapes[k]
        let kx = s.frame.w / max(1, s.cols.reduce(0, +)), ky = s.frame.h / max(1, s.rows.reduce(0, +))
        guard s.rows.indices.contains(r), s.cols.indices.contains(c) else { return nil }
        return (.cell(s.path, r, c), Box(x: s.frame.x + s.cols.prefix(c).reduce(0, +) * kx, y: s.frame.y + s.rows.prefix(r).reduce(0, +) * ky, w: s.cols[c] * kx, h: s.rows[r] * ky))
    }
    func edit(_ t: (TextTarget, Box)?, all: Bool = false) {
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
    var editFrame = Box(), editAnchor = "t"
    var placing = false
    func placeEditor() {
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
    func apply(_ p: StylePatch) {
        if let e = editor { e.model.apply(p); refresh(); return }
        forText { $0.selectAll(); $0.apply(p) }
    }
    func apply(_ p: ParaPatch) {
        if let e = editor { e.model.apply(p); refresh(); return }
        forText { $0.selectAll(); $0.apply(p) }
    }
    /// 고른 개체의 글 전체에 바로 한다.
    func forText(_ f: (TextEditorModel) -> Void) {
        guard let k = selection, shapes[k].editable, shapes[k].kind == .text else { return toast("글이 있는 개체를 먼저 고르십시오") }
        let t = TextTarget.shape(shapes[k].path), (b, d) = deck.text(index, t), m = TextEditorModel(blocks: b, dialect: d)
        f(m)
        guard m.isDirty else { return }
        attempt { try deck.setText(index, t, m.blocks, d) }
        changed(index, select: shapes[k].path)
    }
    var style: (CharStyle, ParaStyle)? {
        if let e = editor { return (e.model.currentStyle, e.model.currentParaStyle) }
        guard let k = selection, shapes[k].kind == .text else { return nil }
        if let c = styleCache, c.rev == deck.revision, c.path == shapes[k].path, c.slide == index { return c.style }
        let (b, d) = deck.text(index, .shape(shapes[k].path)), m = TextEditorModel(blocks: b, dialect: d)
        let s = (m.currentStyle, m.currentParaStyle)
        styleCache = (deck.revision, index, shapes[k].path, s)
        return s
    }
    var styleCache: (rev: Int, slide: Int, path: [Int], style: (CharStyle, ParaStyle))?

    override func printSource() -> PrintSource? {
        SlidePrint(notes: deck.slides.indices.map { deck.notes($0) }, count: deck.slides.count, size: CGSize(width: deck.width, height: deck.height), data: bytes(), key: deck.slides.indices.map(key))
    }

    // MARK: 도구

    override var tools: [Tool] {
        func w(_ f: @escaping (SlideViewController) -> Void) -> () -> Void { { [weak self] in self.map(f) } }
        func on(_ f: @escaping (SlideViewController) -> Bool) -> () -> Bool { { [weak self] in self.map(f) ?? false } }
        func align(_ a: Align, _ i: String, _ t: String) -> Tool { Tool(id: a.rawValue, icon: i, title: t, isOn: on { $0.style?.1.align == a }, run: w { $0.apply(ParaPatch(align: a)) }) }
        func size(_ d: Int) -> () -> Void { w { s in s.apply(StylePatch(size: TextSizes.step(s.style?.0.size ?? 18, d))) } }
        return [
            allTool,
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
    func history(_ undo: Bool) {
        if let e = editor { _ = undo ? e.model.undo() : e.model.redo(); refresh(); return }
        if let i = undo ? deck.undo(current: index) : deck.redo(current: index) { changed(i) }
    }
    func add(_ k: Presentation.NewShape) {
        commitEditing()
        attempt {
            let p = try deck.add(index, k)
            changed(index, select: p)
            if k == .textBox, let s = selection { edit(target(s)) }
        }
    }
    func pickSize() {
        ask("글자 크기", fields: [("크기", style.map { String(Int($0.0.size)) } ?? "18", false)]) { v in if let d = Double(v[0]), (1...400).contains(d) { self.apply(StylePatch(size: d)) } }
    }
    func pickColor(fill: Bool) {
        if fill, selection == nil { return toast("도형을 먼저 고르십시오") }
        pickTint(fill ? "도형 색" : "글자 색", none: fill ? "채우지 않음" : nil) { c in
            if !fill { if let c { self.apply(StylePatch(color: .some(c))) }; return }
            let i = self.index, l = self.picked.filter { [.text, .line].contains($0.kind) }.map(\.path)
            guard !l.isEmpty else { return self.toast("이 개체에는 색을 넣을 수 없습니다") }
            self.run("도형 색") { try self.deck.edit(at: i) { for p in l { try self.deck.setFill(i, p, c) } }; return nil }
        }
    }
    func slideMenu() {
        commitEditing()
        let i = index, n = deck.slides.count
        func go(_ name: String) { runCommand("슬라이드", name) }
        popMenu("\(i + 1)번 슬라이드", nil, [
            MenuItem("붙이기", icon: "ic.ed.paste", hint: "Ctrl+V", enabled: canPaste) { self.paste() }, .line,
            MenuItem("새 슬라이드", icon: "ic.fl.new", hint: "Ctrl+M") { self.newSlide() }, MenuItem("레이아웃 골라 넣기", hint: "▸") { go("레이아웃 골라 넣기") }, MenuItem("이 슬라이드 복제", icon: "ic.ed.copy") { go("슬라이드 복제") },
            MenuItem("이 슬라이드 지우기", icon: "ic.ed.erase", enabled: n > 1) { go("슬라이드 지우기") }, MenuItem("앞으로 옮기기", enabled: i > 0) { go("앞으로 옮기기") }, MenuItem("뒤로 옮기기", enabled: i < n - 1) { go("뒤로 옮기기") }, .line,
            MenuItem("레이아웃 바꾸기", hint: "▸") { go("이 슬라이드의 레이아웃 바꾸기") }, MenuItem("배경 색", icon: "ic.ob.fill") { self.runCommand("디자인·보기", "배경 색") }, MenuItem("발표할 때 숨기기", on: deck.isHidden(i)) { go("발표할 때 숨기기") }, MenuItem("슬라이드 노트") { go("슬라이드 노트") }, .line,
        ] + memoRows + [MenuItem("여기부터 발표", icon: "ic.vw.fullscreen", hint: "F5") { self.play() }, MenuItem("모든 기능", icon: "ic.ap.menu", hint: "F8") { self.showCommands() }])
    }
    func newSlide() { commitEditing(); attempt { changed(try deck.addSlide(after: index)); if let k = shapes.firstIndex(where: { $0.editable }) { selection = k } } }
    func shapeMenu() {
        commitEditing()
        guard let k = selection else { return toast("개체를 먼저 고르십시오") }
        let s = shapes[k], many = !more.isEmpty, top = s.path.count == 1
        func go(_ name: String) -> () -> Void { { self.runCommand("개체", name) } }
        var l: [MenuItem] = [MenuItem("오려 두기", icon: "ic.ed.cut", hint: "Ctrl+X", enabled: top) { self.copyShape(cut: true) }, MenuItem("복사", icon: "ic.ed.copy", hint: "Ctrl+C") { self.copyShape() },
                             MenuItem("붙이기", icon: "ic.ed.paste", hint: "Ctrl+V", enabled: canPaste) { self.paste() }, MenuItem("복제", hint: "Ctrl+D", enabled: top) { self.duplicate() }, MenuItem("지우기", icon: "ic.ed.erase", hint: "Delete") { self.remove() }, .line]
        if s.editable, !many { l.append(MenuItem("글 고치기", icon: "ic.st.edit", hint: "Enter") { self.edit(self.target(k)) }) }
        if s.kind == .table || s.kind == .chart { l.append(MenuItem(s.kind == .table ? "표" : "차트", icon: "ic.tb.insert", hint: "▸") { self.submenu("표·차트", usable: true) }) }
        if s.kind == .picture { l += [MenuItem("그림 자르기", icon: "ic.ob.crop", go("그림 자르기")), MenuItem("그림 바꾸기", icon: "ic.ob.image", go("그림 바꾸기"))] }
        if [.text, .picture, .line].contains(s.kind) { l.append(MenuItem("윤곽선 색", icon: "ic.ob.stroke", go("윤곽선 색"))) }
        if s.kind == .text { l.insert(MenuItem("채우기 색", icon: "ic.ob.fill", go("채우기 색")), at: l.count - 1) }
        l += [MenuItem("크기와 자리", icon: "ic.ob.props", enabled: top && !many, go("크기와 자리")), MenuItem("돌리기", icon: "ic.ob.rotate", hint: "▸", enabled: top, go("돌리기")),
              MenuItem("방향키로 옮기기", enabled: top) { self.canvas.moving = true; self.refresh() }, .line,
              MenuItem("맨 앞으로", icon: "ic.ob.order", enabled: top, go("맨 앞으로")), MenuItem("맨 뒤로", enabled: top, go("맨 뒤로"))]
        if many { l.append(MenuItem("묶기", icon: "ic.ob.group", hint: "Ctrl+G", go("묶기"))) }
        if s.kind == .group { l.append(MenuItem("묶음 풀기", icon: "ic.ob.ungroup", go("묶음 풀기"))) }
        l.append(.line); l += memoRows + [MenuItem("모든 기능", icon: "ic.ap.menu", hint: "F8") { self.showCommands() }]
        popMenu(many ? "개체 \(more.count + 1)개" : s.title, nil, l)
    }
    func duplicate() {
        guard let k = selection, shapes[k].path.count == 1 else { return }
        attempt { let q = try deck.duplicate(index, shapes[k].path); changed(index, select: q) }
    }
    func remove() {
        guard let k = selection else { return }
        attempt { if more.isEmpty { try deck.delete(index, shapes[k].path) } else { try deck.delete(index, all: picked.map(\.path)) } }
        changed(index)
    }
    func setFrame(_ b: Box) {
        guard let k = selection else { return }
        let s = shapes[k]
        guard s.path.count == 1 else { return toast("묶음 안의 개체는 묶음째 옮겨 주십시오") }
        attempt { try deck.setFrame(index, s.path, b, rotation: s.rotation) }
        changed(index, select: s.path)
    }
    func nudge(_ dx: Double, _ dy: Double) {
        if !more.isEmpty { let l = picked.filter { $0.path.count == 1 }, i = index; return run("옮기기") { try deck.edit(at: i) { for o in l { var b = o.frame; b.x += dx; b.y += dy; try deck.setFrame(i, o.path, b, rotation: o.rotation) } }; return nil } }
        if let k = selection { var b = shapes[k].frame; b.x += dx; b.y += dy; let m = canvas.moving; setFrame(b); canvas.moving = m } }
    func resize(_ dw: Double, _ dh: Double) { if let k = selection { var b = shapes[k].frame; b.w = max(4, b.w + dw); b.h = max(4, b.h + dh); setFrame(b) } }
    func scale(_ f: Double) { if let k = selection { let b = shapes[k].frame; setFrame(Box(x: b.midX - b.w * f / 2, y: b.midY - b.h * f / 2, w: b.w * f, h: b.h * f)) } }
    func play() {
        commitEditing()
        let d = bytes(), off = Set(deck.slides.indices.filter { deck.isHidden($0) })
        var notes: [Int: String] = [:]
        for i in deck.slides.indices { let t = deck.notes(i); if !t.isEmpty { notes[i] = t } }
        let v = ShowViewController(count: deck.slides.count, start: index, data: d, loops: deck.loops, hidden: off.subtracting([index]), notes: notes, key: { [weak self] in self?.key($0) ?? "\($0)" })
        v.onEnd = { [weak self] i in self?.show(i) }
        present(v, animated: true)
    }
    override func zoom(_ d: Int) { if d != 0 { scale(d > 0 ? 1.1 : 1 / 1.1) } }

    // MARK: 키

    func cycle(_ d: Int) {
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
            case "c": copyShape()
            case "a": pickAll()
            case "g": sh ? run("풀기", keep: false) { if let o = one { try deck.ungroup(index, o.path) }; return nil } : run("묶기") { try deck.group(index, picked) }
            case "h": showCommands()
            case "x": copyShape(cut: true)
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
    func copyShape(cut: Bool = false) {
        let l = picked.filter { $0.path.count == 1 || picked.count == 1 }; guard !l.isEmpty else { return }
        let t = l.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
        AppClipboard.set(text: t)
        clip = (l.sorted { $0.path.lexicographicallyPrecedes($1.path) }.compactMap { deck.node(index, $0.path) }, deck.links(index), deck.slides[index], cut, t)
        if cut { remove() }
        toast((l.count > 1 ? "\(l.count)개를 " : "") + (cut ? "오려 두었습니다" : "복사했습니다"))
    }
    var canPaste: Bool { clip != nil || !(AppClipboard.text ?? "").isEmpty }
    func paste() {
        // 개체를 복사한 뒤에 글을 따로 복사했으면 그 글을 붙인다.
        guard let c = clip, AppClipboard.text == c.text else {
            clip = nil
            if let t = AppClipboard.text, !t.isEmpty { add(.textBox); editor?.model.paste(t) } else { toast("붙일 것이 없습니다") }
            return
        }
        let i = index, shift = c.part == deck.slides[i] && !c.cut
        attempt {
            var made: [[Int]] = []
            try deck.edit(at: i) {
                for n in c.nodes {
                    let p = try deck.insert(i, n, links: c.links); made.append(p)
                    if shift, let s = deck.shapes(i).first(where: { $0.path == p }) { var b = s.frame; b.x += 14; b.y += 14; try deck.setFrame(i, p, b, rotation: s.rotation) }
                }
            }
            changed(i, select: made.first)
            more = made.dropFirst().compactMap { p in shapes.firstIndex { $0.path == p } }; canvas.more = more
        }
    }
    var lastFind = ""
    func askFind() {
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
    func remoteText(_ k: Int) {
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

    var drag: (grip: SlideCanvas.Grip, from: (x: Double, y: Double), box: Box)?
    var lastDown: (time: Double, shape: [Int]) = (0, [])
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
        if KeyRouter.shared.shiftDown { drag = nil; return toggle(top) }
        if !more.isEmpty, top != selection, !more.contains(top) { more = []; canvas.more = [] }
        if more.contains(top) { return }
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
        if strip.frame.contains(p) { strip.scroll(CGFloat(-n) * 120) } else if canvas.magnify > 1 { canvas.scroll(0, CGFloat(n) * 90) } else { show(index - (n > 0 ? 1 : -1)) }
    }
    override var contentPushStep: CGFloat { 450 }      // 한 칸이 한 장이라 넉넉히
    override func contentSecondary(_ p: CGPoint) {
        let q = stage.convert(p, to: strip), c = stage.convert(p, to: canvas)
        if strip.bounds.contains(q) { commitEditing(); if let i = strip.hit(q) { show(i) }; return slideMenu() }
        // 글을 고치는 중이면 그 글의 메뉴(고른 글이 풀리지 않게).
        if let e = editor, e.box.frame.contains(c) {
            let f = e.view, v = canvas.convert(c, to: f); if !f.selectionContains(v) { f.pointerDown(v) }
            popMenu("", nil, f.editItems + [.line, MenuItem("글꼴", icon: "ic.ch.font", hint: style?.0.font ?? "") { self.runCommand("글자", "글꼴") }, MenuItem("글자 크기", icon: "ic.ch.size", hint: Self.num(style?.0.size ?? 0)) { self.pickSize() },
                MenuItem("글자 색", icon: "ic.ch.color") { self.pickColor(fill: false) }, MenuItem("글머리·번호·줄 간격", icon: "ic.pa.bullet", hint: "▸") { self.submenu("문단") }, .line, MenuItem("모든 기능", icon: "ic.ap.menu", hint: "F8") { self.showCommands() }])
            return
        }
        commitEditing()
        let at = canvas.toSlide(c)
        if let k = shapes.indices.reversed().first(where: { shapes[$0].path.count == 1 && shapes[$0].hit(at.x, at.y) }) {
            // 여럿을 고른 채 그 가운데 하나를 누르면 묶음을 지킨다.
            if k != selection, !more.contains(k) { more = []; canvas.more = []; selection = k }
            shapeMenu()
        } else { selection = nil; slideMenu() }
    }
    override func testPoint(_ p: String) -> CGPoint? {
        if p == "빈곳" { return canvas.convert(CGPoint(x: canvas.page.maxX - 12, y: canvas.page.maxY - 12), to: nil) }
        if p.hasPrefix("목록:"), let n = Int(p.dropFirst(3)) { return stride(from: CGFloat(6), to: strip.bounds.height, by: 10).map { CGPoint(x: strip.bounds.midX, y: $0 + 20) }.first { strip.hit($0) == n - 1 }.map { strip.convert($0, to: nil) } }
        return nil
    }
    override var popAnchor: CGRect? {
        if let e = editor { return e.view.caretInWindow }
        guard canvas.window != nil, let o = one else { return nil }
        return canvas.convert(canvas.toView(o.frame).intersection(canvas.bounds), to: nil)
    }
}
extension SlideCanvas: AutopilotReadable { var autopilotText: String { shapes.map { "\($0.title):\($0.text)" }.joined(separator: "\n") } }
