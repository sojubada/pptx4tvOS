import UIKit

/// 발표 보기 — 화면 가득 한 장씩. 파일에 든 전환과 애니메이션을 재생한다.
final class ShowViewController: UIViewController, KeyCommandTarget, PointerContentTarget {
    /// 한 장을 이루는 겹들.
    private final class Stage {
        let root = CALayer(); var plan: SlidePlan, sheets: [CALayer] = [], step = 0
        /// 겹마다 지금 상태(강조로 바뀐 크기·각도·자리).
        var pose: [(scale: CGFloat, turn: CGFloat, move: CGPoint)] = []
        init(_ p: SlidePlan) { plan = p }
    }
    private let count: Int, data: Data, key: (Int) -> String, loops: Bool, hidden: Set<Int>, notes: [Int: String]
    private var index: Int, stage: Stage?, ready: [Int: Stage] = [:], busyUntil = 0.0, waiting: Int?
    private let board = UIView(), hint = UILabel(), ink = CAShapeLayer(), laser = CALayer(), note = UILabel()
    private var typed = "", timer: Timer?, pen = 0, stroke: UIBezierPath?, ended = false
    private static let queue = DispatchQueue(label: "show.plan", qos: .userInitiated)
    private var film: Presentation?
    var onEnd: ((Int) -> Void)?

    init(count: Int, start: Int, data: Data, loops: Bool, hidden: Set<Int>, notes: [Int: String], key: @escaping (Int) -> String) {
        self.count = count; index = start; self.data = data; self.key = key; self.loops = loops; self.hidden = hidden; self.notes = notes
        super.init(nibName: nil, bundle: nil); modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        board.frame = view.bounds; board.autoresizingMask = [.flexibleWidth, .flexibleHeight]; board.clipsToBounds = true; view.addSubview(board)
        ink.fillColor = nil; ink.strokeColor = UIColor.red.cgColor; ink.lineWidth = 6; ink.lineCap = .round; ink.lineJoin = .round; view.layer.addSublayer(ink)
        laser.bounds = CGRect(x: 0, y: 0, width: 26, height: 26); laser.cornerRadius = 13; laser.backgroundColor = UIColor.red.cgColor; laser.shadowColor = UIColor.red.cgColor; laser.shadowOpacity = 1; laser.shadowRadius = 12; laser.shadowOffset = .zero; laser.isHidden = true; view.layer.addSublayer(laser)
        for l in [hint, note] { l.font = Theme.font(24, .semibold); l.textColor = .white; l.backgroundColor = UIColor.black.withAlphaComponent(0.66); l.textAlignment = .center; view.addSubview(l) }
        hint.frame = CGRect(x: view.bounds.midX - 560, y: view.bounds.height - 90, width: 1120, height: 50)
        note.numberOfLines = 0; note.isHidden = true; note.textAlignment = .left; note.font = Theme.font(30, .semibold)
        say("◀ ▶ 넘기기 · 번호+Enter 이동 · P 펜 · L 레이저 · N 노트 · 메뉴 또는 Esc 끝", 4)
        let state = ShowState(frame: .zero); state.show = self; view.addSubview(state)
        want(index, moving: false)
        DiagLog.info(.ui, "screen enter", detail: "screen=show n=\(count) loop=\(loops ? 1 : 0)")
    }
    override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); timer?.invalidate() }
    private func say(_ t: String, _ s: Double = 1.6) { hint.layer.removeAllAnimations(); hint.text = t; hint.alpha = 1; UIView.animate(withDuration: 0.5, delay: s, options: []) { self.hint.alpha = 0 } }
    var autopilotState: String { "발표 \(index + 1)/\(count) 단계 \(stage?.step ?? 0)/\(stage?.plan.clicks.count ?? 0) 전환 \(stage?.plan.transition.kind.rawValue ?? "")" + ["", " · 펜 켬", " · 레이저 켬"][pen] }

    // MARK: 준비

    /// 이 장의 겹을 모두 그려 둔다. 끝나면 메인에서.
    private func prepare(_ i: Int, _ done: @escaping (Stage) -> Void) {
        if let s = ready[i] { return done(s) }
        let d = data, k = key(i)
        Self.queue.async { [weak self] in
            guard let self else { return }
            if self.film == nil { self.film = try? Presentation(data: d) }
            guard let film = self.film, film.slides.indices.contains(i) else { return }
            let t = CACurrentMediaTime(), plan = film.plan(i, key: k)
            DispatchQueue.main.async {
                let s = Stage(plan), all = self.view.bounds.size, k = min(all.width / CGFloat(film.width), all.height / CGFloat(film.height)), size = CGSize(width: CGFloat(film.width) * k, height: CGFloat(film.height) * k)
                s.root.frame = CGRect(x: (all.width - size.width) / 2, y: (all.height - size.height) / 2, width: size.width, height: size.height); s.root.masksToBounds = true; s.root.backgroundColor = UIColor.white.cgColor
                var left = plan.layers.count
                for (n, l) in plan.layers.enumerated() {
                    let c = CALayer()
                    // 돌리고 키우는 가운데를 개체의 가운데로.
                    let ax = CGFloat(l.box.midX / film.width), ay = CGFloat(l.box.midY / film.height)
                    c.bounds = CGRect(origin: .zero, size: size); c.anchorPoint = CGPoint(x: ax, y: ay); c.position = CGPoint(x: size.width * ax, y: size.height * ay); c.contentsGravity = .resize
                    s.sheets.append(c); s.pose.append((1, 0, .zero)); s.root.addSublayer(c)
                    let bytes = l.bytes
                    func finish() { left -= 1; if left == 0 { DiagLog.info(.render, "show slide", detail: "n=\(i + 1) layers=\(plan.layers.count) clicks=\(plan.clicks.count) trans=\(plan.transition.kind.rawValue) ms=\(Int((CACurrentMediaTime() - t) * 1000))"); self.ready[i] = s; if self.ready.count > 5 { for x in self.ready.keys where abs(x - i) > 2 { self.ready[x] = nil } }; done(s) } }
                    SlideEngine.page({ bytes }, index: i, key: l.key) { p in
                        guard let p else { return finish() }
                        SlideEngine.image(p, pixels: Int(size.width * UIScreen.main.scale), clear: n > 0) { img in CATransaction.begin(); CATransaction.setDisableActions(true); c.contents = img; CATransaction.commit(); finish() }
                    }
                }
            }
        }
    }
    private func want(_ i: Int, moving: Bool, atEnd: Bool = false) {
        waiting = i; timer?.invalidate()
        prepare(i) { [weak self] s in
            guard let self, self.waiting == i, !self.ended else { return }
            self.waiting = nil; self.enter(i, s, moving: moving, atEnd: atEnd)
            if let n = self.after(i, 1) { self.prepare(n) { _ in } }
        }
    }
    private func after(_ i: Int, _ d: Int) -> Int? {
        var n = i + d
        while (0..<count).contains(n), hidden.contains(n) { n += d }
        if (0..<count).contains(n) { return n }
        return loops && d > 0 ? (0..<count).first { !hidden.contains($0) } : nil
    }

    // MARK: 장 바꾸기

    private func enter(_ i: Int, _ s: Stage, moving: Bool, atEnd: Bool) {
        let old = stage?.root
        index = i; stage = s; clearInk()
        pose(s, step: atEnd ? s.plan.clicks.count : 0)
        CATransaction.begin(); CATransaction.setDisableActions(true); s.root.removeAllAnimations(); s.root.mask = nil; s.root.transform = CATransform3DIdentity; s.root.opacity = 1; board.layer.addSublayer(s.root); CATransaction.commit()
        let t = s.plan.transition, sec = moving && ![.none, .cut].contains(t.kind) ? min(6, max(0.1, t.seconds)) : 0
        if old === s.root || sec == 0 { if old !== s.root { old?.removeFromSuperlayer() }; settled(s) } else { change(old, s.root, t, sec) { old?.removeFromSuperlayer(); self.settled(s) } }
        showNote()
    }
    private func settled(_ s: Stage) {
        guard stage === s else { return }
        var wait = 0.0
        if s.plan.auto, s.step == 0, !s.plan.clicks.isEmpty { wait = play(s) }
        if let a = s.plan.transition.auto {
            timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: max(a, wait), repeats: false) { [weak self] _ in guard let self, self.stage === s else { return }; self.go(1, automatic: true) }
        }
    }
    private func change(_ old: CALayer?, _ new: CALayer, _ t: SlideTransition, _ sec: Double, _ done: @escaping () -> Void) {
        let w = new.bounds.width, h = new.bounds.height, r = new.bounds
        // 오피스의 dir 은 움직이는 쪽: l 이면 새 장이 오른쪽에서 왼쪽으로 온다.
        let from: CGPoint = [ "l": CGPoint(x: w, y: 0), "r": CGPoint(x: -w, y: 0), "u": CGPoint(x: 0, y: h), "d": CGPoint(x: 0, y: -h), "lu": CGPoint(x: w, y: h), "ru": CGPoint(x: -w, y: h), "ld": CGPoint(x: w, y: -h), "rd": CGPoint(x: -w, y: -h)][t.dir] ?? CGPoint(x: w, y: 0)
        CATransaction.begin(); CATransaction.setCompletionBlock(done)
        func basic(_ l: CALayer?, _ k: String, _ a: Any, _ b: Any, _ n: CAMediaTimingFunctionName = .easeInEaseOut) { let x = CABasicAnimation(keyPath: k); x.fromValue = a; x.toValue = b; x.duration = sec; x.timingFunction = .init(name: n); x.fillMode = .both; x.isRemovedOnCompletion = l === new; l?.add(x, forKey: k) }
        func mask(_ paths: [CGPath]) { let m = CAShapeLayer(); m.frame = r; m.path = CGPath(rect: r.insetBy(dx: -w, dy: -h), transform: nil); new.mask = m; let x = CAKeyframeAnimation(keyPath: "path"); x.values = paths; x.duration = sec; m.add(x, forKey: "path") }
        switch t.kind {
        case .push: basic(new, "transform.translation", NSValue(cgSize: CGSize(width: from.x, height: from.y)), NSValue(cgSize: .zero)); basic(old, "transform.translation", NSValue(cgSize: .zero), NSValue(cgSize: CGSize(width: -from.x, height: -from.y)))
        case .cover: basic(new, "transform.translation", NSValue(cgSize: CGSize(width: from.x, height: from.y)), NSValue(cgSize: .zero))
        case .uncover: if let old { old.superlayer?.addSublayer(old) }; basic(old, "transform.translation", NSValue(cgSize: .zero), NSValue(cgSize: CGSize(width: -from.x, height: -from.y)))
        case .wipe: mask([Self.edge(r, t.dir == "l" ? "r" : t.dir == "r" ? "l" : t.dir == "u" ? "b" : "t", 0), CGPath(rect: r, transform: nil)])
        case .split: mask([Self.half(r, vertical: t.dir == "v", 0), Self.half(r, vertical: t.dir == "v", 1)])
        case .circle: mask([Self.disc(r, 0.001), Self.disc(r, 1)])
        case .blinds: mask([Self.slats(r, vertical: t.dir == "v", 0.001), Self.slats(r, vertical: t.dir == "v", 1)])
        case .wheel: mask((0...24).map { Self.sector(r, Double($0) / 24) })
        case .zoom: basic(new, "transform.scale", 0.2, 1); basic(new, "opacity", 0, 1)
        default: basic(new, "opacity", 0, 1, .linear)
        }
        CATransaction.commit()
    }

    // MARK: 가리개 모양

    private static func edge(_ r: CGRect, _ side: String, _ k: CGFloat) -> CGPath {
        let w = max(0.5, r.width * k), h = max(0.5, r.height * k)
        switch side.first { case "r": return CGPath(rect: CGRect(x: r.maxX - w, y: r.minY, width: w, height: r.height), transform: nil); case "t": return CGPath(rect: CGRect(x: r.minX, y: r.minY, width: r.width, height: h), transform: nil)
        case "b": return CGPath(rect: CGRect(x: r.minX, y: r.maxY - h, width: r.width, height: h), transform: nil); default: return CGPath(rect: CGRect(x: r.minX, y: r.minY, width: w, height: r.height), transform: nil) }
    }
    private static func half(_ r: CGRect, vertical: Bool, _ k: CGFloat) -> CGPath { CGPath(rect: vertical ? CGRect(x: r.midX - r.width / 2 * max(k, 0.001), y: r.minY, width: r.width * max(k, 0.001), height: r.height) : CGRect(x: r.minX, y: r.midY - r.height / 2 * max(k, 0.001), width: r.width, height: r.height * max(k, 0.001)), transform: nil) }
    private static func disc(_ r: CGRect, _ k: CGFloat) -> CGPath { let d = hypot(r.width, r.height) * k; return CGPath(ellipseIn: CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d), transform: nil) }
    private static func box(_ r: CGRect, _ k: CGFloat) -> CGPath { CGPath(rect: CGRect(x: r.midX - r.width / 2 * k, y: r.midY - r.height / 2 * k, width: r.width * k, height: r.height * k), transform: nil) }
    private static func slats(_ r: CGRect, vertical: Bool, _ k: CGFloat) -> CGPath { let m = CGMutablePath(), n = 8; for i in 0..<n { let s = (vertical ? r.width : r.height) / CGFloat(n), a = CGFloat(i) * s; m.addRect(vertical ? CGRect(x: r.minX + a, y: r.minY, width: s * k, height: r.height) : CGRect(x: r.minX, y: r.minY + a, width: r.width, height: s * k)) }; return m }
    private static func sector(_ r: CGRect, _ k: Double) -> CGPath { let m = CGMutablePath(), c = CGPoint(x: r.midX, y: r.midY); m.move(to: c); m.addArc(center: c, radius: hypot(r.width, r.height), startAngle: -.pi / 2, endAngle: -.pi / 2 + CGFloat(max(0.0005, k)) * 2 * .pi, clockwise: false); m.closeSubpath(); return m }

    // MARK: 애니메이션

    private func sheets(_ s: Stage, _ e: SlideEffect) -> [Int] {
        s.plan.layers.indices.filter { n in let l = s.plan.layers[n]; return l.shape == e.shape && (e.paras == nil || l.paras == e.paras) }
    }
    /// 그 단계까지 끝난 모습으로 바로 놓는다.
    private func pose(_ s: Stage, step: Int) {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        s.step = step; busyUntil = 0
        for n in s.sheets.indices {
            s.pose[n] = (1, 0, .zero); s.sheets[n].removeAllAnimations(); s.sheets[n].mask = nil
            // 나타나기가 걸린 것은 그때까지 보이지 않는다.
            let first = s.plan.clicks.joined().first { sheets(s, $0).contains(n) && ($0.cls == .entr || $0.cls == .exit) }
            s.sheets[n].opacity = first?.cls == .entr ? 0 : 1
        }
        for l in s.plan.clicks.prefix(step) { for e in l { for n in sheets(s, e) { land(s, n, e) } } }
    }
    /// 효과가 끝난 뒤의 모습.
    private func land(_ s: Stage, _ n: Int, _ e: SlideEffect) {
        let l = s.sheets[n]
        switch e.cls {
        case .entr: l.opacity = 1
        case .exit: l.opacity = 0
        default:
            guard !e.reverses else { break }
            switch e.motion {
            case .scale(let k): s.pose[n].scale *= CGFloat(k)
            case .spin(let d): s.pose[n].turn += CGFloat(d) * .pi / 180
            case .path(let p): if let z = p.last { s.pose[n].move.x += CGFloat(z.0) * l.bounds.width; s.pose[n].move.y += CGFloat(z.1) * l.bounds.height }
            case .dim: l.opacity = 0.5
            default: break
            }
        }
        l.transform = Self.matrix(s.pose[n])
    }
    private static func matrix(_ p: (scale: CGFloat, turn: CGFloat, move: CGPoint)) -> CATransform3D { CATransform3DScale(CATransform3DRotate(CATransform3DMakeTranslation(p.move.x, p.move.y, 0), p.turn, 0, 0, 1), p.scale, p.scale, 1) }

    /// 다음 단계를 재생한다. 걸리는 시간을 돌려준다.
    @discardableResult private func play(_ s: Stage) -> Double {
        guard s.step < s.plan.clicks.count else { return 0 }
        let list = s.plan.clicks[s.step]; s.step += 1
        var total = 0.0
        for e in list { for n in sheets(s, e) { run(s, n, e) }; total = max(total, e.delay + e.seconds * e.repeats * (e.reverses ? 2 : 1)) }
        busyUntil = CACurrentMediaTime() + total
        DiagLog.debug(.render, "show step", detail: "n=\(index + 1) step=\(s.step)/\(s.plan.clicks.count) effects=\(list.count) sec=\(total)")
        return total
    }
    private func run(_ s: Stage, _ n: Int, _ e: SlideEffect) {
        let l = s.sheets[n], b = s.plan.layers[n].box, k = l.bounds.width / CGFloat(max(1, film?.width ?? 960)), r = CGRect(x: CGFloat(b.x) * k, y: CGFloat(b.y) * k, width: CGFloat(b.w) * k, height: CGFloat(b.h) * k).insetBy(dx: -4, dy: -4)
        let was = Self.matrix(s.pose[n]), seen = l.opacity, start = l.convertTime(CACurrentMediaTime(), from: nil) + e.delay, out = e.cls == .exit
        CATransaction.begin(); CATransaction.setDisableActions(true); land(s, n, e); CATransaction.commit()
        let now = Self.matrix(s.pose[n]), id = "\(s.step)-\(n)-\(e.delay)-"
        func add(_ a: CAAnimation, _ key: String, on t: CALayer? = nil, _ timing: CAMediaTimingFunctionName = .easeInEaseOut) {
            a.beginTime = start; a.duration = max(0.001, e.seconds); a.fillMode = .backwards; a.timingFunction = .init(name: timing); a.repeatCount = Float(e.repeats); a.autoreverses = e.reverses; (t ?? l).add(a, forKey: id + key)
        }
        func from(_ path: String, _ a: Any, _ b: Any) -> CABasicAnimation { let x = CABasicAnimation(keyPath: path); if out { x.fromValue = b; x.toValue = a } else { x.fromValue = a; x.toValue = b }; return x }
        func mask(_ paths: [CGPath]) {
            let m = CAShapeLayer(); m.frame = l.bounds; m.path = CGPath(rect: l.bounds.insetBy(dx: -4000, dy: -4000), transform: nil); l.mask = m
            let a = CAKeyframeAnimation(keyPath: "path"); a.values = out ? paths.reversed() : paths; add(a, "mask", on: m)
        }
        if e.cls == .entr || out {
            // 시작할 때까지는 앞 모습 그대로(나타나기 = 안 보임, 사라지기 = 보임).
            let v = CAKeyframeAnimation(keyPath: "opacity"); v.beginTime = 0; v.duration = e.delay + max(0.001, e.seconds); v.calculationMode = .discrete; v.keyTimes = [0, NSNumber(value: e.cls == .entr ? min(0.999, e.delay / v.duration) : 0.999), 1]; v.values = e.cls == .entr ? [seen, 1] : [seen, 0]
            v.beginTime = l.convertTime(CACurrentMediaTime(), from: nil); v.fillMode = .both; l.add(v, forKey: id + "show")
            let W = l.bounds.width, H = l.bounds.height
            switch e.motion {
            case .fly(let d):
                let dx = d.contains("l") ? -r.maxX : d.contains("r") ? W - r.minX : 0, dy = d.contains("t") ? -r.maxY : d.contains("b") ? H - r.minY : 0
                add(from("transform.translation", NSValue(cgSize: CGSize(width: dx, height: dy)), NSValue(cgSize: .zero)), "move", out ? .easeIn : .easeOut)
            case .wipe(let d): mask([Self.edge(r, d, 0), Self.edge(r, d, 1)])
            case .split(let v): mask([Self.half(r, vertical: v, 0), Self.half(r, vertical: v, 1)])
            case .shape(let q): mask(q == "circle" || q == "diamond" ? [Self.disc(r, 0.001), Self.disc(r, 1)] : [Self.box(r, 0.001), Self.box(r, 1)])
            case .blinds(let v): mask([Self.slats(r, vertical: v, 0.001), Self.slats(r, vertical: v, 1)])
            case .zoom: add(from("transform.scale", 0.05, 1), "scale"); add(from("opacity", 0, 1), "fade")
            case .growTurn: add(from("transform.scale", 0.05, 1), "scale"); add(from("transform.rotation", CGFloat.pi / 2, 0), "turn"); add(from("opacity", 0, 1), "fade")
            case .swivel: let a = CAKeyframeAnimation(keyPath: "transform.scale.x"); a.values = [0, 1, 0, -1, 0, 1]; add(a, "swivel")
            case .rise(let k): add(from("transform.translation.y", H * 0.1 * CGFloat(k), 0), "rise", .easeOut); add(from("opacity", 0, 1), "fade")
            case .bounce:
                let a = CAKeyframeAnimation(keyPath: "transform.translation.y"); a.values = out ? [0, -H * 0.1, H - r.minY] : [-r.maxY, 0, -r.height * 0.6, 0, -r.height * 0.2, 0]; add(a, "bounce")
                add(from("transform.translation.x", -W * 0.25, 0), "slide")
            case .appear: break
            default: add(from("opacity", 0, 1), "fade", .linear)
            }
            return
        }
        switch e.motion {
        case .path(let p):
            let a = CAKeyframeAnimation(keyPath: "transform"); a.values = p.map { q in NSValue(caTransform3D: CATransform3DConcat(was, CATransform3DMakeTranslation(CGFloat(q.0) * l.bounds.width, CGFloat(q.1) * l.bounds.height, 0))) }; a.calculationMode = .linear; add(a, "path")
        case .spin(let d): let base = atan2(was.m12, was.m11), a = CABasicAnimation(keyPath: "transform.rotation"); a.fromValue = base; a.toValue = base + CGFloat(d) * .pi / 180; add(a, "spin", .linear)
        case .dim: let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = seen; a.toValue = 0.5; add(a, "dim")
        case .pulse, .bounce: let a = CAKeyframeAnimation(keyPath: "transform.scale"); a.values = [1, 1.08, 1]; add(a, "pulse")
        default:
            let a = CABasicAnimation(keyPath: "transform"); a.fromValue = NSValue(caTransform3D: was)
            if case .scale(let k) = e.motion { a.toValue = NSValue(caTransform3D: CATransform3DScale(was, CGFloat(k), CGFloat(k), 1)) } else { a.toValue = NSValue(caTransform3D: now) }
            add(a, "scale")
        }
    }

    // MARK: 넘기기

    private func go(_ d: Int, automatic: Bool = false) {
        guard waiting == nil, let s = stage else { return }
        if d > 0 {
            if CACurrentMediaTime() < busyUntil, !automatic { return pose(s, step: s.step) }      // 재생 중에 누르면 끝난 모습으로
            if s.step < s.plan.clicks.count { let t = play(s); if automatic { timer = Timer.scheduledTimer(withTimeInterval: max(1, t + 0.5), repeats: false) { [weak self] _ in self?.go(1, automatic: true) } }; return }
            if let n = after(index, 1) { want(n, moving: true) } else { end() }
        } else if s.step > (s.plan.auto ? 1 : 0) { pose(s, step: s.step - 1) } else if let n = after(index, -1) { want(n, moving: false, atEnd: true) }
    }
    private func jump(_ n: Int) { guard (0..<count).contains(n) else { return say("없는 번호입니다") }; say("\(n + 1) / \(count)"); want(n, moving: true) }
    private func end() { guard !ended else { return }; ended = true; timer?.invalidate(); onEnd?(index); dismiss(animated: true) }
    private func showNote() {
        let t = notes[index] ?? ""; note.text = t.isEmpty ? "  이 슬라이드에는 노트가 없습니다" : t
        let z = note.sizeThatFits(CGSize(width: view.bounds.width - 200, height: 400)); note.frame = CGRect(x: 100, y: view.bounds.height - min(400, z.height) - 60, width: view.bounds.width - 200, height: min(400, z.height) + 20)
    }

    // MARK: 펜

    private func clearInk() { stroke = nil; ink.path = nil }
    private func setPen(_ k: Int) { pen = pen == k ? 0 : k; laser.isHidden = true; say(["펜을 껐습니다", "펜: 마우스를 누른 채 그립니다. E = 지우기", "레이저: 마우스를 누르고 있는 동안 보입니다"][pen]) }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for p in presses {
            switch p.type {
            case .rightArrow, .downArrow, .select, .playPause: go(1)
            case .leftArrow, .upArrow: go(-1)
            case .menu: end()
            default: super.pressesBegan(presses, with: event)
            }
        }
    }
    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool {
        if let c = KeyInput.latin(code, shift: false), let n = Int(c), typed.count < 4 { typed += String(n); say("이동할 번호: \(typed)  (Enter)", 3); return true }
        switch code {
        case HIDKey.returnKey, HIDKey.keypadEnter: if let n = Int(typed) { typed = ""; jump(n - 1) } else { go(1) }
        case HIDKey.right, HIDKey.down, HIDKey.space, HIDKey.pageDown: go(1)
        case HIDKey.left, HIDKey.up, HIDKey.backspace, HIDKey.pageUp: go(-1)
        case HIDKey.home: jump(0)
        case HIDKey.end: jump(count - 1)
        case HIDKey.escape, HIDKey.f5: if pen > 0 { setPen(pen) } else { end() }
        default:
            switch KeyInput.latin(code, shift: false) {
            case "p": setPen(1)
            case "l": setPen(2)
            case "e": clearInk()
            case "n": note.isHidden.toggle(); showNote()
            case "b": board.isHidden.toggle()
            default: return false
            }
        }
        if Int(KeyInput.latin(code, shift: false) ?? "") == nil { typed = "" }
        return true
    }
    func pointerContentContains(_ p: CGPoint) -> Bool { true }
    var pointerPushStep: CGFloat { 450 }
    func pointerDown(at p: CGPoint) {
        if pen == 1 { let s = stroke ?? UIBezierPath(); s.move(to: p); stroke = s; return }
        if pen == 2 { move(p); return }
        if let s = stage, let w = film?.width {
            let q = s.root.convert(p, from: view.layer), k = Double(s.root.bounds.width) / w
            if let l = s.plan.links.last(where: { $0.box.contains(Double(q.x) / k, Double(q.y) / k) }) {
                if l.to == "#next" { return go(1) }; if l.to == "#prev" { return go(-1) }
                if let n = Int(l.to.dropFirst()), l.to.hasPrefix("#") { return jump(n - 1) }
                return say("링크: \(l.to)  (애플TV 에는 열 브라우저가 없습니다)", 4)
            }
        }
        go(1)
    }
    private func move(_ p: CGPoint) { CATransaction.begin(); CATransaction.setDisableActions(true); laser.isHidden = false; laser.position = p; CATransaction.commit() }
    func pointerDrag(to p: CGPoint) { if pen == 1, let s = stroke { s.addLine(to: p); ink.path = s.cgPath } else if pen == 2 { move(p) } }
    func pointerUp(at p: CGPoint) { laser.isHidden = true }
    func pointerWheel(_ n: Int, at p: CGPoint) { go(n > 0 ? -1 : 1) }
    func pointerSecondary(at p: CGPoint) -> Bool { end(); return true }
}
/// 시험 운전이 지금 상태를 읽는다.
final class ShowState: UIView, AutopilotReadable { weak var show: ShowViewController?; var autopilotText: String { show?.autopilotState ?? "" } }
