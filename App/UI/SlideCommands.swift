import UIKit

/// 모든 기능(F8) — 파워포인트의 리본에 있는 것들을 묶음으로.
extension SlideViewController {
    /// 고른 개체들(처음 고른 것이 맨 앞).
    var picked: [SlideShape] { ([selection].compactMap { $0 } + more.filter { $0 != selection }).filter { shapes.indices.contains($0) }.map { shapes[$0] } }
    var one: SlideShape? { selection.flatMap { shapes.indices.contains($0) ? shapes[$0] : nil } }

    /// 고친 뒤 그 개체를 계속 고른 채로 둔다.
    func run(_ what: String, keep: Bool = true, _ f: () throws -> [Int]?) {
        commitEditing()
        let old = one?.path, others = more.compactMap { shapes.indices.contains($0) ? shapes[$0].path : nil }, t = CACurrentMediaTime()
        do {
            let p = try f(); changed(index, select: p ?? (keep ? old : nil))
            if keep, p == nil { more = shapes.indices.filter { others.contains(shapes[$0].path) }; canvas.more = more }
            DiagLog.info(.edit, "command", detail: "\(what) slide=\(index + 1) rev=\(deck.revision) ms=\(Int((CACurrentMediaTime() - t) * 1000))")
        } catch { DiagLog.warn(.edit, "command refused", detail: "\(what) — \(error.localizedDescription)"); message(what, error.localizedDescription) }
    }
    private func each(_ what: String, _ f: ([Int]) throws -> Void) {
        let l = picked.map(\.path); guard !l.isEmpty else { return toast("개체를 먼저 고르십시오") }
        run(what) { try deck.edit(at: index) { for p in l { try f(p) } }; return nil }
    }
    private func set(_ f: (inout StylePatch) -> Void) -> StylePatch { var p = StylePatch(); f(&p); return p }
    private func setP(_ f: (inout ParaPatch) -> Void) -> ParaPatch { var p = ParaPatch(); f(&p); return p }
    static func num(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }

    var slideCommands: [CommandGroup] {
        let i = index, n = deck.slides.count, s = style?.0 ?? CharStyle(), p = style?.1 ?? ParaStyle(), o = one, has = o != nil, isText = o?.kind == .text || editor != nil, hidden = deck.isHidden(i)
        let edit = CommandGroup(title: "편집", icon: "ic.ed.paste", items: [Command]([
            Command("되돌리기", enabled: deck.canUndo, hint: "⌘/Ctrl+Z") { self.history(true) }, Command("다시 하기", enabled: deck.canRedo, hint: "⌘/Ctrl+Y") { self.history(false) },
            Command("복사", enabled: has, hint: "⌘/Ctrl+C") { self.commitEditing(); self.copyShape() }, Command("붙이기", hint: "⌘/Ctrl+V") { self.commitEditing(); self.paste() },
            Command("복제", enabled: has, hint: "⌘/Ctrl+D") { self.commitEditing(); self.duplicate() }, Command("지우기", enabled: has, hint: "Delete") { self.commitEditing(); self.remove() },
            Command("찾기", hint: "⌘/Ctrl+F") { self.askFind() }, Command("바꾸기", hint: "모든 슬라이드") { self.askReplace() },
            Command("서식 복사", enabled: has, hint: "그다음 바를 개체에서 ‘서식 바르기’") { if let o { self.brush = self.deck.copyLook(i, o.path); self.toast("서식을 복사했습니다") } }, Command("서식 바르기", enabled: has && self.brush != nil) { if let b = self.brush { self.each("서식 바르기") { try self.deck.pasteLook(i, $0, b) } } },
            Command("모두 고르기") { self.commitEditing(); self.pickAll() }, Command("선택 창(개체 목록)", hint: "\(self.shapes.filter { $0.path.count == 1 }.count)개") { self.commitEditing(); self.selectionPane() },
        ]))
        let slide = CommandGroup(title: "슬라이드", icon: "ic.fl.new", items: [Command]([
            Command("새 슬라이드", hint: "⌘/Ctrl+M") { self.newSlide() }, Command("레이아웃 골라 넣기") { self.commitEditing(); self.choose("레이아웃", nil, self.deck.layouts(i).prefix(20).map { x in (x.name, { self.attempt { self.changed(try self.deck.addSlide(after: i, layout: x.part)) } }) }) },
            Command("슬라이드 복제") { self.commitEditing(); self.attempt { self.changed(try self.deck.duplicateSlide(i)) } }, Command("슬라이드 지우기", enabled: n > 1) { self.commitEditing(); self.attempt { try self.deck.deleteSlide(i); self.changed(min(i, self.deck.slides.count - 1)) } },
            Command("앞으로 옮기기", enabled: i > 0) { self.commitEditing(); self.attempt { self.changed(try self.deck.moveSlide(i, by: -1)) } }, Command("뒤로 옮기기", enabled: i < n - 1) { self.commitEditing(); self.attempt { self.changed(try self.deck.moveSlide(i, by: 1)) } },
            Command("이 슬라이드의 레이아웃 바꾸기") { self.choose("레이아웃", nil, self.deck.layouts(i).prefix(20).map { x in ((x.part == self.deck.layoutPart(i) ? "✓ " : "") + x.name, { self.run("레이아웃", keep: false) { try self.deck.setLayout(i, x.part); return nil } }) }) }, Command("다시 설정(레이아웃대로)") { self.run("다시 설정") { try self.deck.reset(i); return nil } },
            Command("발표할 때 숨기기", on: hidden) { self.run("숨기기") { try self.deck.hide(i, !hidden); return nil } }, Command("여러 슬라이드 보기") { self.openSorter() },
            Command("슬라이드 노트", hint: String(self.deck.notes(i).prefix(24))) { self.askNotes() }, Command("번호로 이동") { self.ask("슬라이드 이동", "1 ~ \(n)", fields: [("번호", "", false)]) { v in if let k = Int(v[0]), (1...n).contains(k) { self.commitEditing(); self.show(k - 1) } } },
        ]))
        let font = CommandGroup(title: "글자", icon: "ic.ch.font", items: [Command]([
            Command("글꼴", enabled: isText, hint: s.font ?? "") { self.pickFont(s.font ?? "") { f in self.apply(self.set { $0.font = f }) } }, Command("글자 크기", enabled: isText, hint: Self.num(s.size)) { self.pickSize() },
            Command("굵게", on: s.bold, enabled: isText, hint: "⌘/Ctrl+B") { self.apply(StylePatch(bold: !s.bold)) }, Command("기울임", on: s.italic, enabled: isText, hint: "⌘/Ctrl+I") { self.apply(StylePatch(italic: !s.italic)) },
            Command("밑줄", on: s.underline, enabled: isText, hint: "⌘/Ctrl+U") { self.apply(StylePatch(underline: !s.underline)) }, Command("취소선", on: s.strike, enabled: isText) { self.apply(StylePatch(strike: !s.strike)) },
            Command("글자 색", enabled: isText) { self.pickColor(fill: false) }, Command("강조색(형광펜)", enabled: isText) { self.pickTint("강조색", none: "없음") { c in self.apply(StylePatch(highlight: .some(c))) } },
            Command("위 첨자", on: s.vert > 0, enabled: isText) { self.apply(self.set { $0.vert = s.vert > 0 ? 0 : 1 }) }, Command("아래 첨자", on: s.vert < 0, enabled: isText) { self.apply(self.set { $0.vert = s.vert < 0 ? 0 : -1 }) },
            Command("자간", enabled: isText, hint: "\(Self.num(s.spacing)) pt") { self.ask("자간(pt)", "넓게 +, 좁게 −", fields: [("자간", Self.num(s.spacing), false)]) { v in if let d = Double(v[0]), (-20...100).contains(d) { self.apply(self.set { $0.spacing = d }) } } }, Command("대소문자 바꾸기", enabled: isText) { self.pickCase() },
            Command("글자 그림자", enabled: isText) { self.apply(self.set { $0.shadow = true }) }, Command("글자 윤곽선", enabled: isText) { self.apply(self.set { $0.outline = true }) },
            Command("서식 지우기", enabled: isText) { self.apply(self.set { $0.clear = true }) },
        ]))
        let para = CommandGroup(title: "문단", icon: "ic.pa.alignl", items: [Command]([
            Command("왼쪽 정렬", on: p.align == .left, enabled: isText, hint: "⌘/Ctrl+L") { self.apply(ParaPatch(align: .left)) }, Command("가운데 정렬", on: p.align == .center, enabled: isText, hint: "⌘/Ctrl+E") { self.apply(ParaPatch(align: .center)) },
            Command("오른쪽 정렬", on: p.align == .right, enabled: isText, hint: "⌘/Ctrl+R") { self.apply(ParaPatch(align: .right)) }, Command("양쪽 정렬", on: p.align == .justify, enabled: isText) { self.apply(ParaPatch(align: .justify)) }, Command("균등 분할", on: p.align == .distribute, enabled: isText) { self.apply(ParaPatch(align: .distribute)) },
            Command("글머리 모양", enabled: isText) { self.pickBullet() }, Command("번호 매기기", enabled: isText) { self.pickNumbers() },
            Command("단계 내리기", enabled: isText) { self.apply(ParaPatch(indentBy: 1)) }, Command("단계 올리기", enabled: isText) { self.apply(ParaPatch(indentBy: -1)) },
            Command("줄 간격", enabled: isText) { self.pickSpacing() }, Command("문단 앞뒤 간격", enabled: isText, hint: "\(Self.num(p.before)) · \(Self.num(p.after)) pt") { self.askSpacing(p) },
            Command("세로 맞춤", enabled: isText) { self.pickBody("세로 맞춤", "anchor", [("위", "t"), ("가운데", "ctr"), ("아래", "b")]) },
            Command("글자 방향", enabled: isText) { self.pickBody("글자 방향", "vert", [("가로", nil), ("세로(글자는 바로)", "eaVert"), ("오른쪽으로 90도", "vert"), ("왼쪽으로 90도", "vert270")]) },
            Command("단", enabled: isText) { self.pickColumns() },
        ]))
        return [edit, slide, font, para, insertGroup, objectGroup, tableGroup, designGroup, showGroup]
    }
    private var insertGroup: CommandGroup {
        let i = index
        return CommandGroup(title: "삽입", icon: "ic.ct.insert", items: [Command]([
            Command("글상자") { self.add(.textBox) }, Command("도형") { self.pickShape { k in self.run("도형") { let p = try self.deck.add(i, .rect); try self.deck.geometry(i, p, k); return p } } },
            Command("선") { self.add(.line) }, Command("표") { self.ask("표", fields: [("줄 수", "3", false), ("칸 수", "3", false)]) { v in if let r = Int(v[0]), let c = Int(v[1]), (1...40).contains(r), (1...20).contains(c) { self.run("표") { try self.deck.addTable(i, rows: r, cols: c) } } } },
            Command("그림") { self.pickPicture { d, e, z, n in self.run("그림") { try self.deck.addPicture(i, d, ext: e, name: n, w: Double(z.width), h: Double(z.height)) } } },
            Command("차트") { self.choose("차트", "보기 자료로 만들고 ‘표·차트 → 차트 자료’에서 고칩니다.", ChartSpec.Kind.allCases.map { k in (k.title, { self.run("차트") { try self.deck.addChart(i, .example(k)) } }) }) },
            Command("링크", enabled: one != nil, hint: one.flatMap { deck.link(i, $0.path) } ?? "") { self.askLink() }, Command("기호") { self.pickSymbol { c in self.type(c) } },
            Command("바닥글·번호·날짜") { self.askFooter() }, Command("날짜 글 넣기") { let d = DateFormatter(); d.locale = Locale(identifier: "ko_KR"); d.dateFormat = "yyyy년 M월 d일"; self.type(d.string(from: Date())) },
        ]))
    }
    private var objectGroup: CommandGroup {
        let i = index, o = one, has = o != nil, top = o?.path.count == 1, many = picked.count > 1, draw = o.map { [.text, .picture, .line].contains($0.kind) } ?? false
        func al(_ t: String, _ k: Presentation.Line, _ ok: Bool) -> Command { Command(t, enabled: ok) { let l = self.picked; self.run(t) { try self.deck.align(i, l, k); return nil } } }
        return CommandGroup(title: "개체", icon: "ic.ob.shapes", items: [Command]([
            Command("채우기 색", enabled: draw) { self.pickTint("채우기 색", none: "채우지 않음") { c in self.each("채우기") { try self.deck.setFill(i, $0, c) } } }, Command("그라데이션 채우기", enabled: o?.kind == .text) { self.pickGradient { a, b, g in self.each("그라데이션") { try self.deck.gradient(i, $0, a, b, angle: g) } } },
            Command("윤곽선 색", enabled: draw) { self.pickTint("윤곽선", none: "없음") { c in self.each("윤곽선") { try self.deck.outline(i, $0, color: .some(c), width: nil) } } }, Command("윤곽선 굵기·모양", enabled: draw) { self.pickLine() },
            Command("효과(그림자·네온 등)", enabled: draw) { self.choose("효과", "네온·반사·부드러운 가장자리는 파일에 적히고, 이 화면에는 그림자만 보입니다.", [("없음", nil), ("그림자", "shadow"), ("안쪽 그림자", "inner"), ("네온", "glow"), ("부드러운 가장자리", "soft"), ("반사", "reflect")].map { t, k in (t, { self.each("효과") { try self.deck.effect(i, $0, k) } }) }) },
            Command("도형 스타일", enabled: o?.kind == .text) { self.choose("도형 스타일", nil, Presentation.looks.enumerated().map { k, l in (l.name, { self.each("도형 스타일") { try self.deck.look(i, $0, k) } }) }) },
            Command("모양 바꾸기", enabled: o?.kind == .text || o?.kind == .picture) { self.pickShape { k in self.each("모양 바꾸기") { try self.deck.geometry(i, $0, k) } } }, Command("크기와 자리", enabled: top, hint: o.map { "\(Int($0.frame.w)) × \(Int($0.frame.h))" } ?? "") { self.askFrame() },
            Command("돌리기", enabled: top, hint: "\(Int(o?.rotation ?? 0))도") { self.choose("돌리기", nil, [("오른쪽으로 90도", 90.0), ("왼쪽으로 90도", -90), ("180도", 180)].map { t, d in (t, { self.each("돌리기") { try self.deck.rotate(i, $0, to: (o?.rotation ?? 0) + d) } }) } + [("각도 적기", { self.ask("각도", fields: [("도", Self.num(o?.rotation ?? 0), false)]) { v in if let d = Double(v[0]) { self.each("돌리기") { try self.deck.rotate(i, $0, to: d) } } } }), ("좌우 뒤집기", { self.each("뒤집기") { try self.deck.flip(i, $0, horizontal: true) } }), ("위아래 뒤집기", { self.each("뒤집기") { try self.deck.flip(i, $0, horizontal: false) } })]) },
            Command("맨 앞으로", enabled: top) { self.run("맨 앞") { try self.deck.reorder(i, o!.path, front: true) } }.under("순서"), Command("맨 뒤로", enabled: top) { self.run("맨 뒤") { try self.deck.reorder(i, o!.path, front: false) } }.under("순서"), Command("한 단계 앞으로", enabled: top) { self.run("앞으로") { try self.deck.step(i, o!.path, forward: true) } }.under("순서"), Command("한 단계 뒤로", enabled: top) { self.run("뒤로") { try self.deck.step(i, o!.path, forward: false) } }.under("순서"),
            al("왼쪽 맞춤", .left, top).under("맞춤"), al("가로 가운데 맞춤", .center, top).under("맞춤"), al("오른쪽 맞춤", .right, top).under("맞춤"), al("위 맞춤", .top, top).under("맞춤"), al("세로 가운데 맞춤", .middle, top).under("맞춤"), al("아래 맞춤", .bottom, top).under("맞춤"), al("가로 간격 같게", .across, picked.count > 2).under("맞춤"), al("세로 간격 같게", .down, picked.count > 2).under("맞춤"),
            Command("묶기", enabled: many) { let l = self.picked; self.run("묶기") { try self.deck.group(i, l) } }, Command("묶음 풀기", enabled: o?.kind == .group) { self.run("풀기", keep: false) { try self.deck.ungroup(i, o!.path); return nil } },
            Command("대체 텍스트", enabled: has, hint: o.map { self.deck.alt(i, $0.path) } ?? "") { guard let o else { return }; self.ask("대체 텍스트", "화면을 읽어 주는 도구가 대신 읽는 글입니다.", fields: [("글", self.deck.alt(i, o.path), false)]) { v in self.run("대체 텍스트") { try self.deck.setAlt(i, o.path, v[0]); return nil } } },
            Command("그림 자르기", enabled: o?.kind == .picture) { guard let o else { return }; self.ask("자르기(%)", "왼쪽 · 위 · 오른쪽 · 아래에서 잘라 낼 만큼.", fields: zip(["왼쪽", "위", "오른쪽", "아래"], self.deck.crop(i, o.path)).map { ($0, "\(Int($1 * 100))", false) }) { v in let c = v.map { min(90, max(0, Double($0) ?? 0)) / 100 }; guard c[0] + c[2] < 0.95, c[1] + c[3] < 0.95 else { return self.message("너무 많이 잘랐습니다") }; self.run("자르기") { try self.deck.setCrop(i, o, c); return nil } } },
            Command("그림 바꾸기", enabled: o?.kind == .picture) { self.pickPicture { d, e, _, _ in self.run("그림 바꾸기") { try self.deck.replacePicture(i, o!.path, d, ext: e); return nil } } },
        ]))
    }
    private var tableGroup: CommandGroup {
        let i = index, o = one, t = o?.kind == .table, chart = o?.kind == .chart ? deck.chartPart(i, o!.path) : nil, (r, c) = t ? cellNow : (0, 0), p = o?.path ?? []
        func tb(_ n: String, _ f: @escaping () throws -> Void) -> Command { Command(n, enabled: t) { self.run(n) { try f(); return nil } } }
        let here = t ? "\(r + 1)줄 \(c + 1)칸" : ""
        return CommandGroup(title: "표·차트", icon: "ic.tb.insert", items: [Command]([
            Command("칸 정하기", enabled: t, hint: here) { self.ask("어느 칸에 할까요?", "표의 칸을 두 번 눌러 고쳤으면 그 칸이 정해져 있습니다.", fields: [("줄", "\(r + 1)", false), ("칸", "\(c + 1)", false)]) { v in if let a = Int(v[0]), let b = Int(v[1]), let o, o.rows.indices.contains(a - 1), o.cols.indices.contains(b - 1) { self.lastCell = (p, a - 1, b - 1); self.toast("\(a)줄 \(b)칸") } } },
            tb("위에 줄 추가") { try self.deck.addRow(i, p, at: r, below: false) }, tb("아래에 줄 추가") { try self.deck.addRow(i, p, at: r, below: true) }, tb("왼쪽에 열 추가") { try self.deck.addCol(i, p, at: c, right: false) }, tb("오른쪽에 열 추가") { try self.deck.addCol(i, p, at: c, right: true) }, tb("줄 지우기") { try self.deck.removeRow(i, p, at: r) }, tb("열 지우기") { try self.deck.removeCol(i, p, at: c) },
            Command("칸 합치기", enabled: t, hint: here + "부터") { self.ask("칸 합치기", "\(here)부터 몇 줄, 몇 칸을 합칠까요?", fields: [("줄", "1", false), ("칸", "2", false)]) { v in if let a = Int(v[0]), let b = Int(v[1]), a > 0, b > 0 { self.run("칸 합치기") { try self.deck.mergeCells(i, p, rows: r...(r + a - 1), cols: c...(c + b - 1)); return nil } } } }, tb("합친 칸 나누기") { try self.deck.splitCell(i, p, r, c) },
            Command("표 스타일", enabled: t) { self.choose("표 스타일", nil, Presentation.tableStyles.map { s in (s.name, { self.run("표 스타일") { try self.deck.tableStyle(i, p, s.id); return nil } }) }) }, Command("머리줄·줄무늬", enabled: t) { self.choose("표 모양", nil, [("머리줄 켜기·끄기", "firstRow"), ("줄무늬 켜기·끄기", "bandRow"), ("첫 열 강조 켜기·끄기", "firstCol"), ("마지막 줄 강조 켜기·끄기", "lastRow")].map { n, k in (n, { self.run(n) { try self.deck.tableFlag(i, p, k); return nil } }) }) },
            Command("칸 음영", enabled: t) { self.cells("칸 음영") { rs, cs in self.pickTint("칸 음영", none: "없음") { x in self.run("칸 음영") { try self.deck.shadeCell(i, p, rs, cs, x); return nil } } } }, Command("칸 테두리", enabled: t) { self.cells("칸 테두리") { rs, cs in self.pickTint("테두리 색", none: "없앰") { x in self.run("칸 테두리") { try self.deck.borderCell(i, p, rs, cs, x, width: 1.5); return nil } } } },
            Command("칸 세로 맞춤", enabled: t) { self.cells("세로 맞춤") { rs, cs in self.choose("세로 맞춤", nil, [("위", "t"), ("가운데", "ctr"), ("아래", "b")].map { n, k in (n, { self.run(n) { try self.deck.anchorCell(i, p, rs, cs, k); return nil } }) }) } },
            Command("줄 높이·열 너비", enabled: t, hint: here) { self.ask("줄 높이·열 너비(pt)", fields: [("줄 높이", Self.num((o?.rows[safe: r] ?? 0).rounded()), false), ("열 너비", Self.num((o?.cols[safe: c] ?? 0).rounded()), false)]) { v in self.run("칸 크기") { try self.deck.sizeCell(i, p, row: r, height: Double(v[0]).flatMap { $0 > 4 ? $0 : nil }, col: c, width: Double(v[1]).flatMap { $0 > 4 ? $0 : nil }); return nil } } },
            Command("차트 자료", enabled: chart != nil) { if let k = chart { self.askChart(k) } }, Command("차트 종류", enabled: chart != nil) { if let k = chart, let s = self.deck.chart(k) { self.choose("차트 종류", nil, ChartSpec.Kind.allCases.map { t in ((t == s.kind ? "✓ " : "") + t.title, { self.run("차트 종류") { var n = s; n.kind = t; try self.deck.setChart(i, k, n); return nil } }) }) } },
            Command("차트 제목·범례·값", enabled: chart != nil) { if let k = chart, let s = self.deck.chart(k) { func go(_ f: (inout ChartSpec) -> Void) { self.run("차트") { var n = s; f(&n); try self.deck.setChart(i, k, n); return nil } }; self.choose("차트", nil, [("제목", { self.ask("차트 제목", fields: [("제목", s.title, false)]) { v in go { $0.title = v[0] } } }), (s.legend ? "범례 감추기" : "범례 보이기", { go { $0.legend.toggle() } }), (s.labels ? "값 감추기" : "값 보이기", { go { $0.labels.toggle() } })]) } },
        ]))
    }
    private var designGroup: CommandGroup {
        let i = index, all = Array(deck.slides.indices)
        func ground(_ g: Presentation.Ground) { choose("어디에 넣을까요?", nil, [("이 슬라이드만", { self.run("배경") { try self.deck.setBackground(g, slides: [i], at: i); return nil } }), ("모든 슬라이드", { self.run("배경") { try self.deck.setBackground(g, slides: all, at: i); return nil } })]) }
        return CommandGroup(title: "디자인·보기", icon: "ic.vw.panel", items: [Command]([
            Command("테마(색과 글꼴)") { self.choose("테마", nil, Presentation.palettes.enumerated().map { k, x in (x.name, { self.run("테마") { try self.deck.edit(at: i) { try self.deck.setPalette(k, at: i); try self.deck.setFonts(k % 2 == 0 ? 0 : 1, at: i) }; return nil } }) }) }, Command("색 조합") { self.choose("색 조합", nil, Presentation.palettes.enumerated().map { k, x in (x.name, { self.run("색 조합") { try self.deck.setPalette(k, at: i); return nil } }) }) },
            Command("글꼴 조합") { self.choose("글꼴 조합", nil, Presentation.fontSets.enumerated().map { k, x in (x.name, { self.run("글꼴 조합") { try self.deck.setFonts(k, at: i); return nil } }) }) }, Command("슬라이드 크기", hint: "\(Int(deck.width)) × \(Int(deck.height)) pt") { self.choose("슬라이드 크기", "있는 개체는 비율대로 맞춥니다.", [("와이드 16:9", 960.0, 540.0), ("표준 4:3", 720, 540), ("16:10", 720, 450), ("A4 가로", 780, 540), ("A4 세로", 540, 780)].map { t, w, h in (t, { self.run("슬라이드 크기", keep: false) { try self.deck.setSize(w, h, at: i); return nil } }) }) },
            Command("배경 색") { self.pickTint("배경 색", none: "테마대로") { c in ground(c.map { .color($0) } ?? .none) } }, Command("배경 그라데이션") { self.pickGradient { a, b, _ in ground(.gradient(a, b)) } }, Command("배경 그림") { self.pickPicture { d, e, _, _ in ground(.picture(d, e)) } },
            Command("화면 크게", hint: "\(Int(canvas.magnify * 100))%") { self.magnify(1) }, Command("화면 작게") { self.magnify(-1) }, Command("화면에 맞추기") { self.magnify(0) }, Command("격자 보기", on: canvas.showsGrid) { self.canvas.showsGrid.toggle() },
        ]))
    }
    private var showGroup: CommandGroup {
        let i = index, t = deck.transition(i), n = deck.effects(i).clicks.count
        return CommandGroup(title: "슬라이드 쇼", icon: "ic.vw.fullscreen", items: [Command]([
            Command("지금 슬라이드부터", hint: "F5") { self.play() }, Command("처음부터") { self.commitEditing(); self.show(0); self.play() },
            Command("쇼를 되풀이(Esc 로 끝)", on: deck.loops) { self.run("쇼 설정") { try self.deck.setLoop(!self.deck.loops, at: i); return nil } },
            Command("이 슬라이드에 든 전환·애니메이션", hint: "전환 \(t.kind == .none ? "없음" : "있음") · 누르기 \(n)번") { self.message("전환·애니메이션", "이 앱은 파일에 든 전환과 애니메이션을 재생하지만 고치지는 않습니다.\n전환: \(t.kind == .none ? "없음" : "\(t.kind.rawValue) \(Self.num(t.seconds))초")" + (t.auto.map { "\n저절로 넘김: \(Self.num($0))초" } ?? "") + "\n애니메이션: 누르기 \(n)번, 효과 \(self.deck.effects(i).clicks.joined().count)개") },
        ]))
    }
    var slideExports: [(title: String, ext: String, make: () throws -> Data)] {
        let i = index, k = key(i), d = bytes()
        return [("이 슬라이드를 그림(PNG)으로", "png", {
            let wait = DispatchSemaphore(value: 0); var out: Data?
            SlideEngine.page({ d }, index: i, key: k) { p in guard let p else { wait.signal(); return }; SlideEngine.image(p, pixels: 1920) { img in out = img.flatMap { UIImage(cgImage: $0).pngData() }; wait.signal() } }
            wait.wait(); guard let out else { throw ZipError("그림으로 그리지 못했습니다") }; return out
        })]
    }

    // MARK: 고르기 창

    private func pickBullet() {
        var l: [(String, () -> Void)] = []
        for c in ["•", "○", "■", "□", "◆", "▶", "✓", "※", "–", "→", "★"] { l.append((c, { self.apply(ParaPatch(list: .custom(bullet: true, format: "", text: c))) })) }
        l.append(("없애기", { self.apply(ParaPatch(list: ListKind.none)) })); choose("글머리", nil, l)
    }
    private func pickNumbers() {
        let kinds: [(String, String)] = [("1. 2. 3.", "arabicPeriod"), ("1) 2) 3)", "arabicParenR"), ("(1) (2) (3)", "arabicParenBoth"), ("① ② ③", "circleNumDbPlain"), ("A. B. C.", "alphaUcPeriod"), ("a. b. c.", "alphaLcPeriod"), ("I. II. III.", "romanUcPeriod"), ("i. ii. iii.", "romanLcPeriod")]
        var l: [(String, () -> Void)] = []
        for (t, k) in kinds { l.append((t, { self.apply(ParaPatch(list: .custom(bullet: false, format: k, text: ""))) })) }
        l.append(("없애기", { self.apply(ParaPatch(list: ListKind.none)) })); choose("번호", nil, l)
    }
    private func pickSpacing() {
        var l: [(String, () -> Void)] = []
        for k in [0.9, 1.0, 1.2, 1.5, 2.0, 2.5, 3.0] { l.append(("\(Self.num(k))줄", { self.apply(self.setP { $0.line = .multiple(k) }) })) }
        choose("줄 간격", nil, l)
    }
    private func askSpacing(_ p: ParaStyle) {
        ask("문단 앞뒤 간격(pt)", fields: [("앞", Self.num(p.before), false), ("뒤", Self.num(p.after), false)]) { v in if let a = Double(v[0]), let b = Double(v[1]), a >= 0, b >= 0 { self.apply(self.setP { $0.before = a; $0.after = b }) } }
    }
    private func pickBody(_ title: String, _ key: String, _ items: [(String, String?)]) {
        var l: [(String, () -> Void)] = []
        for (t, v) in items { l.append((t, { self.body([(key, v)]) })) }
        choose(title, nil, l)
    }
    private func pickColumns() {
        var l: [(String, () -> Void)] = []
        for k in 1...4 { let n: String? = k == 1 ? nil : String(k), gap: String? = k == 1 ? nil : "180000"; l.append(("\(k)단", { self.body([("numCol", n), ("spcCol", gap)]) })) }
        choose("단", nil, l)
    }
    private func body(_ s: [(String, String?)]) { each("글상자") { try self.deck.setBody(self.index, $0, s) } }
    func pickAll() { let l = shapes.indices.filter { shapes[$0].path.count == 1 }; selection = l.first; more = Array(l.dropFirst()); canvas.more = more; refresh() }
    func selectionPane() {
        let l = shapes.indices.filter { shapes[$0].path.count == 1 }.reversed(), on = Set([selection].compactMap { $0 } + more)
        choose("선택 창", "위에 있는 것부터. 누르면 더하거나 뺍니다.", [("하나만 다시 고르기", { self.selection = nil; self.more = []; self.canvas.more = []; self.selectionPane() })] + l.map { k in ((on.contains(k) ? "✓ " : "") + "\(shapes[k].title)  " + (shapes[k].text.isEmpty ? shapes[k].name : String(shapes[k].text.prefix(30))), { self.toggle(k); self.selectionPane() }) })
    }
    func toggle(_ k: Int) {
        if selection == nil { selection = k } else if selection == k { let m = more; selection = m.first; more = Array(m.dropFirst()) } else if let i = more.firstIndex(of: k) { more.remove(at: i) } else { more.append(k) }
        canvas.more = more; refresh()
    }
    private func askReplace() {
        commitEditing()
        ask("바꾸기", "모든 슬라이드의 글과 표에서 바꿉니다.", fields: [("찾을 글", lastFind, false), ("바꿀 글", "", false)]) { v in
            guard !v[0].isEmpty else { return }; self.lastFind = v[0]; var n = 0
            self.run("바꾸기") { n = try self.deck.replaceText(v[0], v[1], at: self.index); return nil }; self.toast(n == 0 ? "‘\(v[0])’ 없음" : "\(n)곳을 바꿨습니다")
        }
    }
    private func askNotes() {
        commitEditing(); let i = index
        ask("슬라이드 노트", "발표할 때 N 을 누르면 보입니다.", fields: [("노트", deck.notes(i).replacingOccurrences(of: "\n", with: " "), false)]) { v in self.run("노트") { try self.deck.setNotes(i, v[0]); return nil } }
    }
    private func pickCase() {
        func go(_ f: @escaping (String) -> String) { if let e = editor, e.model.hasSelection { e.model.mapText(f); refresh() } else { commitEditing(); forText { $0.selectAll(); $0.mapText(f) } } }
        choose("대소문자", nil, [("모두 대문자", { go { $0.uppercased() } }), ("모두 소문자", { go { $0.lowercased() } }), ("낱말 첫 글자만 대문자", { go { $0.capitalized } })])
    }
    private func pickShape(_ f: @escaping (String) -> Void) {
        let l: [(String, String)] = [("사각형", "rect"), ("둥근 사각형", "roundRect"), ("타원", "ellipse"), ("삼각형", "triangle"), ("직각 삼각형", "rtTriangle"), ("마름모", "diamond"), ("평행사변형", "parallelogram"), ("사다리꼴", "trapezoid"), ("오각형", "pentagon"), ("육각형", "hexagon"), ("오른쪽 화살표", "rightArrow"), ("왼쪽 화살표", "leftArrow"), ("위 화살표", "upArrow"), ("아래 화살표", "downArrow"), ("양쪽 화살표", "leftRightArrow"), ("갈매기", "chevron"), ("별", "star5"), ("말풍선", "wedgeRoundRectCallout"), ("구름", "cloud"), ("하트", "heart"), ("원통", "can"), ("더하기", "mathPlus"), ("도넛", "donut"), ("번개", "lightningBolt"), ("준비(순서도)", "flowChartPreparation"), ("문서(순서도)", "flowChartDocument")]
        choose("도형", nil, l.map { t, k in (t, { f(k) }) })
    }
    private func pickGradient(_ f: @escaping (UInt32, UInt32, Double) -> Void) {
        choose("그라데이션", nil, [("파랑 → 하늘", 0x1F4E79, 0x9DC3E6), ("남색 → 파랑", 0x0B1F33, 0x2E75B6), ("주황 → 노랑", 0xC55A11, 0xFFD966), ("초록 → 연두", 0x375623, 0xA9D18E), ("보라 → 분홍", 0x5B2C83, 0xF4B6D2), ("회색 → 흰색", 0x7F7F7F, 0xFFFFFF)].map { t, a, b in (t, { f(UInt32(a), UInt32(b), 90) }) } + [("두 색을 직접 고르기", { self.pickTint("첫 색", none: nil) { a in guard let a else { return }; self.pickTint("둘째 색", none: nil) { b in if let b { f(a, b, 90) } } } })])
    }
    private func pickLine() {
        let i = index
        choose("윤곽선 굵기·모양", nil, [("가는 선 0.75", 0.75, nil), ("보통 1.5", 1.5, nil), ("굵은 선 3", 3, nil), ("아주 굵은 선 6", 6, nil), ("실선", nil, "solid"), ("점선", nil, "sysDot"), ("파선", nil, "dash"), ("파선·점선", nil, "dashDot")].map { (t: String, w: Double?, d: String?) in (t, { self.each("윤곽선") { try self.deck.outline(i, $0, color: nil, width: w, dash: d) } }) })
    }
    private func askFrame() {
        guard let o = one else { return }; func cm(_ d: Double) -> String { String(format: "%.2f", d / 72 * 2.54) }
        ask("크기와 자리(cm)", fields: [("너비", cm(o.frame.w), false), ("높이", cm(o.frame.h), false), ("가로 자리", cm(o.frame.x), false), ("세로 자리", cm(o.frame.y), false)]) { v in
            let n = v.compactMap(Double.init).map { $0 / 2.54 * 72 }; guard n.count == 4, n[0] > 0, n[1] >= 0 else { return self.message("숫자를 확인해 주십시오") }
            self.run("크기와 자리") { try self.deck.setFrame(self.index, o.path, Box(x: n[2], y: n[3], w: n[0], h: n[1]), rotation: o.rotation); return nil }
        }
    }
    private func askLink() {
        guard let o = one else { return }; let i = index
        ask("링크", "https://… 주소나, #3 처럼 이 발표의 슬라이드 번호. 비우면 링크를 없앱니다. 발표 중에 개체를 누르면 갑니다.", fields: [("주소", deck.link(i, o.path) ?? "", false)]) { v in
            var t = v[0].trimmingCharacters(in: .whitespaces); if !t.isEmpty, !t.hasPrefix("#"), !t.contains(":") { t = t.contains("@") ? "mailto:" + t : "https://" + t }
            self.run("링크") { try self.deck.setLink(i, o.path, t); return nil }
        }
    }
    /// 글을 고치는 중이면 거기에, 아니면 새 글상자에.
    private func type(_ t: String) { if let e = editor { e.model.insert(t); placeEditor(); refresh() } else { add(.textBox); editor?.model.insert(t); placeEditor(); refresh() } }
    private func askFooter() {
        commitEditing(); let i = index, f = deck.footer(i), all = Array(deck.slides.indices)
        ask("바닥글·번호·날짜", "번호는 ‘예’ 또는 ‘아니오’. 비운 칸은 없앱니다.", fields: [("슬라이드 번호", f.number ? "예" : "아니오", false), ("날짜", f.date, false), ("바닥글", f.text, false)]) { v in
            let n = !v[0].hasPrefix("아") && !v[0].isEmpty
            func go(_ w: [Int]) { self.run("바닥글") { try self.deck.setFooter(number: n, date: v[1], footer: v[2], slides: w, at: i); return nil } }
            self.choose("어디에 넣을까요?", nil, [("모든 슬라이드", { go(all) }), ("첫 장을 뺀 모든 슬라이드", { go(Array(all.dropFirst())) }), ("이 슬라이드만", { go([i]) })])
        }
    }
    private func cells(_ t: String, _ f: @escaping (ClosedRange<Int>, ClosedRange<Int>) -> Void) {
        guard let o = one, !o.rows.isEmpty, !o.cols.isEmpty else { return }; let (r, c) = cellNow
        choose(t, "\(r + 1)줄 \(c + 1)칸 기준", [("이 칸", { f(r...r, c...c) }), ("이 줄 모두", { f(r...r, 0...(o.cols.count - 1)) }), ("이 열 모두", { f(0...(o.rows.count - 1), c...c) }), ("표 모두", { f(0...(o.rows.count - 1), 0...(o.cols.count - 1)) })])
    }
    private func askChart(_ part: String) {
        guard let c = deck.chart(part) else { return message("이 차트의 자료는 고칠 수 없습니다") }
        ask("차트 자료", "줄은 세미콜론(;), 칸은 쉼표로 나눕니다. 첫 줄은 계열 이름, 첫 칸은 항목입니다.", fields: [("자료", c.table.replacingOccurrences(of: "\n", with: " ; "), false)]) { v in
            var n = c; let t = v[0].components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
            guard n.setTable(t) else { return self.message("자료를 읽지 못했습니다", "예: , 매출, 비용 ; 1월, 10, 7 ; 2월, 12, 8") }
            self.run("차트 자료") { try self.deck.setChart(self.index, part, n); return nil }
        }
    }
    func openSorter() {
        commitEditing()
        let v = SorterViewController(at: index)
        v.count = deck.slides.count; v.aspect = CGFloat(deck.height / deck.width)
        v.image = { [weak self] i in if let m = self?.strip.images[i] { return m }; self?.thumb(i); return nil }
        v.hidden = { [weak self] in self?.deck.isHidden($0) ?? false }
        v.move = { [weak self] i, d in guard let self else { return i }; var n = i; self.attempt { n = try self.deck.moveSlide(i, to: i + d) }; self.changed(n); return n }
        v.toggle = { [weak self] i in self?.attempt { try self?.deck.hide(i, !(self?.deck.isHidden(i) ?? false)) }; self?.changed(i) }
        v.done = { [weak self] in self?.show($0) }
        sorter = v; present(v, animated: false)
    }
    func magnify(_ d: Int) {
        let l: [CGFloat] = [1, 1.5, 2, 3], k = l.firstIndex(of: canvas.magnify) ?? 0
        canvas.magnify = d == 0 ? 1 : l[min(l.count - 1, max(0, k + d))]
        if let o = one { canvas.center(on: o.frame) }
        render(); placeEditor(); refresh()
    }

    // MARK: 시험 연결

    /// "2" = 둘째 슬라이드, "2/3" = 그 슬라이드의 셋째 개체, "글:낱말" = 그 글이 든 개체, "칸:1,2" = 고른 표의 칸.
    func testPlace(_ p: String) -> Bool {
        if p.hasPrefix("글:") { let t = p.dropFirst(2); for i in deck.slides.indices { if let s = deck.shapes(i).first(where: { $0.text.contains(t) }) { show(i, select: s.path); return true } }; return false }
        if p.hasPrefix("칸:") { let n = p.dropFirst(2).split(separator: ",").compactMap { Int($0) }; guard n.count == 2, let o = one, o.rows.indices.contains(n[0] - 1), o.cols.indices.contains(n[1] - 1) else { return false }; lastCell = (o.path, n[0] - 1, n[1] - 1); return true }
        let n = p.split(separator: "/").compactMap { Int($0) }; guard let i = n.first, deck.slides.indices.contains(i - 1) else { return false }
        show(i - 1); more = []; canvas.more = []
        guard n.count == 2 else { selection = nil; return true }
        let l = shapes.indices.filter { shapes[$0].path.count == 1 }; guard l.indices.contains(n[1] - 1) else { return false }; selection = l[n[1] - 1]; return true
    }
    func testText(_ p: String) -> String? {
        switch p { case "쪽": return "\(deck.slides.count)"; case "지금": return "\(index + 1)"; case "개체": return "\(shapes.filter { $0.path.count == 1 }.count)"; case "고른": return one?.text; default: break }
        if p.hasPrefix("칸:") { let n = p.dropFirst(2).split(separator: ",").compactMap { Int($0) }; guard n.count == 2, let o = one else { return nil }; return deck.text(index, .cell(o.path, n[0] - 1, n[1] - 1)).blocks.compactMap { $0.para?.string }.joined(separator: " ") }
        let n = p.split(separator: "/").compactMap { Int($0) }; guard n.count == 2, deck.slides.indices.contains(n[0] - 1) else { return nil }
        let l = deck.shapes(n[0] - 1).filter { $0.path.count == 1 }; return l[safe: n[1] - 1]?.text
    }
}
