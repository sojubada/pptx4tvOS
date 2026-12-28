import UIKit

/// 무대 — 슬라이드 한 장과 고른 개체의 테두리·손잡이.
final class SlideCanvas: UIView {
    enum Grip: Int, CaseIterable { case nw, n, ne, e, se, s, sw, w, move }
    var slideSize = CGSize(width: 960, height: 540) { didSet { setNeedsLayout() } }
    var image: CGImage? { didSet { CATransaction.begin(); CATransaction.setDisableActions(true); paper.contents = image; CATransaction.commit() } }
    var shapes: [SlideShape] = [] { didSet { setNeedsDisplay(); overlay.setNeedsDisplay() } }
    var selected: Int? { didSet { overlay.setNeedsDisplay() } }
    /// 끌고 있는 동안의 임시 자리.
    var draft: Box? { didSet { overlay.setNeedsDisplay() } }
    /// 메모 말풍선.
    var memos: [(id: String, x: Double, y: Double, count: Int, done: Bool)] = [] { didSet { overlay.setNeedsDisplay() } }
    var activeMemo: String? { didSet { overlay.setNeedsDisplay() } }
    private func bubble(_ m: (id: String, x: Double, y: Double, count: Int, done: Bool)) -> CGRect {
        let p = page
        return CGRect(x: min(max(p.minX + 2, p.minX + CGFloat(m.x) * zoom), p.maxX - 50), y: min(max(p.minY + 2, p.minY + CGFloat(m.y) * zoom), p.maxY - 44), width: 48, height: 36)
    }
    func memo(at q: CGPoint) -> String? { memos.last { bubble($0).insetBy(dx: -4, dy: -6).contains(q) }?.id }
    var moving = false { didSet { overlay.setNeedsDisplay() } }
    private let paper = CALayer()
    let overlay = Overlay()
    /// 무대의 크기가 정해지거나 바뀌었을 때. 안쪽 뷰의 배치는 컨트롤러의 viewDidLayoutSubviews 보다 늦게 끝난다.
    var onResize: (() -> Void)?
    private var laid = CGSize.zero

    final class Overlay: UIView {
        weak var canvas: SlideCanvas?
        override func draw(_ r: CGRect) { if let c = UIGraphicsGetCurrentContext() { canvas?.drawOverlay(c) } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        paper.backgroundColor = UIColor.white.cgColor; paper.shadowColor = UIColor.black.cgColor; paper.shadowOpacity = 0.5; paper.shadowRadius = 18; paper.shadowOffset = CGSize(width: 0, height: 6)
        paper.contentsGravity = .resize
        layer.addSublayer(paper)
        overlay.canvas = self; overlay.backgroundColor = .clear; overlay.isUserInteractionEnabled = false; overlay.contentMode = .redraw
        addSubview(overlay); clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override var canBecomeFocused: Bool { true }

    /// 화면 확대(1 = 한 장이 다 보임)와 그때의 밀림.
    var magnify: CGFloat = 1 { didSet { if magnify == 1 { pan = .zero }; clampPan(); setNeedsLayout(); layoutIfNeeded(); overlay.setNeedsDisplay() } }
    private(set) var pan = CGPoint.zero
    var showsGrid = false { didSet { overlay.setNeedsDisplay() } }
    /// 함께 고른 개체들.
    var more: [Int] = [] { didSet { overlay.setNeedsDisplay() } }
    var zoom: CGFloat { min((bounds.width - 60) / slideSize.width, (bounds.height - 48) / slideSize.height) * magnify }
    private func clampPan() { let x = max(0, (slideSize.width * zoom + 60 - bounds.width) / 2), y = max(0, (slideSize.height * zoom + 48 - bounds.height) / 2); pan = CGPoint(x: min(x, max(-x, pan.x)), y: min(y, max(-y, pan.y))) }
    func scroll(_ dx: CGFloat, _ dy: CGFloat) { pan.x += dx; pan.y += dy; clampPan(); setNeedsLayout(); overlay.setNeedsDisplay() }
    func center(on b: Box) { pan = CGPoint(x: (slideSize.width / 2 - CGFloat(b.midX)) * zoom, y: (slideSize.height / 2 - CGFloat(b.midY)) * zoom); clampPan(); setNeedsLayout(); overlay.setNeedsDisplay() }
    var page: CGRect {
        let z = max(0.01, zoom), w = slideSize.width * z, h = slideSize.height * z
        return CGRect(x: (bounds.width - w) / 2 + pan.x, y: (bounds.height - h) / 2 + pan.y, width: w, height: h)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        paper.frame = page; paper.shadowPath = CGPath(rect: CGRect(origin: .zero, size: page.size), transform: nil)
        overlay.frame = bounds
        CATransaction.commit()
        if laid != bounds.size, zoom > 0 { laid = bounds.size; onResize?() }
    }
    func toSlide(_ p: CGPoint) -> (x: Double, y: Double) { (Double((p.x - page.minX) / zoom), Double((p.y - page.minY) / zoom)) }
    func toView(_ b: Box) -> CGRect { CGRect(x: page.minX + CGFloat(b.x) * zoom, y: page.minY + CGFloat(b.y) * zoom, width: CGFloat(b.w) * zoom, height: CGFloat(b.h) * zoom) }

    private func grips(_ r: CGRect) -> [(Grip, CGPoint)] {
        [(.nw, CGPoint(x: r.minX, y: r.minY)), (.n, CGPoint(x: r.midX, y: r.minY)), (.ne, CGPoint(x: r.maxX, y: r.minY)), (.e, CGPoint(x: r.maxX, y: r.midY)),
         (.se, CGPoint(x: r.maxX, y: r.maxY)), (.s, CGPoint(x: r.midX, y: r.maxY)), (.sw, CGPoint(x: r.minX, y: r.maxY)), (.w, CGPoint(x: r.minX, y: r.midY))]
    }
    /// 고른 개체의 손잡이. 돌아간 개체는 돌린 좌표로 잰다.
    func grip(at p: CGPoint) -> Grip? {
        guard let s = selected.map({ shapes[$0] }) else { return nil }
        let r = toView(s.frame), q = p.rotated(-s.rotation, around: CGPoint(x: r.midX, y: r.midY))
        return grips(r).first { hypot($0.1.x - q.x, $0.1.y - q.y) < 22 }?.0
    }

    private func drawMemos(_ c: CGContext) {
        for m in memos {
            let r = bubble(m), on = m.id == activeMemo
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: UIColor.black.withAlphaComponent(0.45).cgColor)
            c.setFillColor(Theme.rgb(m.done ? 0x9A9AA5 : on ? 0xE4572E : 0xFFB300).cgColor)
            c.addPath(UIBezierPath(roundedRect: r, cornerRadius: 9).cgPath)
            c.move(to: CGPoint(x: r.minX + 9, y: r.maxY - 2)); c.addLine(to: CGPoint(x: r.minX + 9, y: r.maxY + 10)); c.addLine(to: CGPoint(x: r.minX + 22, y: r.maxY - 2)); c.closePath()
            c.fillPath(); c.restoreGState()
            let t = "\(m.count)" as NSString, a: [NSAttributedString.Key: Any] = [.font: Theme.font(23, .heavy), .foregroundColor: on ? UIColor.white : Theme.ink], z = t.size(withAttributes: a)
            t.draw(at: CGPoint(x: r.midX - z.width / 2, y: r.midY - z.height / 2), withAttributes: a)
        }
    }

    fileprivate func drawOverlay(_ c: CGContext) {
        // 빈 자리(제목을 입력하세요 등)는 점선으로 알려 준다.
        for (i, s) in shapes.enumerated() where s.placeholder != nil && s.text.isEmpty && s.kind == .text && i != selected && s.path.count == 1 {
            let r = toView(s.frame)
            c.setStrokeColor(UIColor(white: 0.55, alpha: 0.9).cgColor); c.setLineWidth(2); c.setLineDash(phase: 0, lengths: [8, 6]); c.stroke(r); c.setLineDash(phase: 0, lengths: [])
            (s.title as NSString).draw(at: CGPoint(x: r.minX + 14, y: r.minY + 10), withAttributes: [.font: Theme.font(26, .semibold), .foregroundColor: UIColor(white: 0.5, alpha: 1)])
        }
        defer { drawMemos(c) }
        if showsGrid {
            let p = page, d = 28.3465 * zoom; c.setLineWidth(1)
            for (n, x) in stride(from: p.minX, through: p.maxX, by: d).enumerated() { c.setStrokeColor(UIColor(white: 0.5, alpha: n % 5 == 0 ? 0.5 : 0.22).cgColor); c.move(to: CGPoint(x: x, y: p.minY)); c.addLine(to: CGPoint(x: x, y: p.maxY)); c.strokePath() }
            for (n, y) in stride(from: p.minY, through: p.maxY, by: d).enumerated() { c.setStrokeColor(UIColor(white: 0.5, alpha: n % 5 == 0 ? 0.5 : 0.22).cgColor); c.move(to: CGPoint(x: p.minX, y: y)); c.addLine(to: CGPoint(x: p.maxX, y: y)); c.strokePath() }
        }
        for k in more where shapes.indices.contains(k) {
            let r = toView(shapes[k].frame); c.saveGState(); c.translateBy(x: r.midX, y: r.midY); c.rotate(by: CGFloat(shapes[k].rotation) * .pi / 180); c.translateBy(x: -r.midX, y: -r.midY)
            c.setStrokeColor(UIColor.white.cgColor); c.setLineWidth(7); c.stroke(r); c.setStrokeColor(Theme.rgb(0xE4572E).cgColor); c.setLineWidth(3); c.setLineDash(phase: 0, lengths: [10, 6]); c.stroke(r); c.restoreGState()
        }
        guard let k = selected, shapes.indices.contains(k) else { return }
        let s = shapes[k], r = toView(draft ?? s.frame)
        c.saveGState()
        c.translateBy(x: r.midX, y: r.midY); c.rotate(by: CGFloat(s.rotation) * .pi / 180); c.translateBy(x: -r.midX, y: -r.midY)
        let col = Theme.rgb(0xE4572E)
        c.setStrokeColor(UIColor.white.cgColor); c.setLineWidth(8); c.stroke(r)
        c.setStrokeColor(col.cgColor); c.setLineWidth(4); if moving { c.setLineDash(phase: 0, lengths: [14, 8]) }; c.stroke(r); c.setLineDash(phase: 0, lengths: [])
        for (_, p) in grips(r) {
            let d = CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)
            c.setFillColor(UIColor.white.cgColor); c.fillEllipse(in: d); c.setStrokeColor(col.cgColor); c.setLineWidth(4); c.strokeEllipse(in: d)
        }
        c.restoreGState()
    }
}
extension CGPoint {
    func rotated(_ deg: Double, around o: CGPoint) -> CGPoint {
        let a = CGFloat(deg) * .pi / 180, dx = x - o.x, dy = y - o.y
        return CGPoint(x: o.x + dx * cos(a) - dy * sin(a), y: o.y + dx * sin(a) + dy * cos(a))
    }
}

/// 왼쪽 슬라이드 띠.
final class SlideStrip: UIView {
    var count = 0 { didSet { setNeedsDisplay() } }
    var current = 0 { didSet { center(); setNeedsDisplay() } }
    var aspect: CGFloat = 9 / 16
    var images: [Int: CGImage] = [:] { didSet { setNeedsDisplay() } }
    /// 보이는 장의 작은 그림을 달라고 한다.
    var want: ((Int) -> Void)?
    private var top: CGFloat = 0
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = Theme.panel; contentMode = .redraw }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    private var w: CGFloat { bounds.width - 70 }
    private var step: CGFloat { w * aspect + 22 }
    private func clamp() { top = min(max(0, top), max(0, CGFloat(count) * step + 24 - bounds.height)) }
    private func center() { top = CGFloat(current) * step - bounds.height / 2 + step / 2; clamp() }
    func scroll(_ d: CGFloat) { top += d; clamp(); setNeedsDisplay() }
    func hit(_ p: CGPoint) -> Int? { let i = Int((p.y + top - 14) / max(1, step)); return bounds.contains(p) && i >= 0 && i < count ? i : nil }
    override func layoutSubviews() { super.layoutSubviews(); center() }
    override func draw(_ rect: CGRect) {
        guard count > 0, step > 1, let c = UIGraphicsGetCurrentContext() else { return }
        let a = max(0, Int((top - 14) / step)), b = min(count - 1, Int((top + bounds.height) / step))
        guard a <= b else { return }
        for i in a...b {
            let r = CGRect(x: 52, y: 14 + CGFloat(i) * step - top, width: w, height: w * aspect), on = i == current
            if on { Theme.accent.setFill(); UIBezierPath(roundedRect: r.insetBy(dx: -7, dy: -7), cornerRadius: 10).fill() }
            UIColor.white.setFill(); UIRectFill(r)
            if let m = images[i] { c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high; c.draw(m, in: CGRect(origin: .zero, size: r.size)); c.restoreGState() } else { want?(i) }
            let t = "\(i + 1)" as NSString, at: [NSAttributedString.Key: Any] = [.font: Theme.font(21, on ? .heavy : .semibold), .foregroundColor: on ? Theme.accent : Theme.dim]
            t.draw(at: CGPoint(x: 40 - t.size(withAttributes: at).width, y: r.minY), withAttributes: at)
        }
    }
}
