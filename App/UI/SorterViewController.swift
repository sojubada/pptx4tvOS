import UIKit

/// 여러 슬라이드 보기 — 한눈에 보고 고르고, 자리를 바꾼다.
final class SorterViewController: UIViewController, KeyCommandTarget, PointerContentTarget {
    private final class Board: UIView {
        weak var owner: SorterViewController?
        override var canBecomeFocused: Bool { true }
        override func draw(_ r: CGRect) { if let c = UIGraphicsGetCurrentContext() { owner?.draw(c, bounds) } }
    }
    private let board = Board(), info = UILabel()
    private var now: Int, top: CGFloat = 0
    private let cols = 5
    var count = 0, aspect: CGFloat = 9 / 16
    var image: (Int) -> CGImage? = { _ in nil }, hidden: (Int) -> Bool = { _ in false }
    /// 자리를 옮긴다(옮긴 뒤의 번호를 돌려준다) · 숨기기를 바꾼다.
    var move: (Int, Int) -> Int = { a, _ in a }, toggle: (Int) -> Void = { _ in }, done: (Int) -> Void = { _ in }
    init(at i: Int) { now = i; super.init(nibName: nil, bundle: nil); modalPresentationStyle = .fullScreen }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = Theme.panel
        info.text = "방향키 고르기 · Alt+◀ ▶ 자리 바꾸기 · H 숨기기 · Enter 열기 · Esc 닫기"; info.font = Theme.font(24, .semibold); info.textColor = Theme.dim; info.frame = CGRect(x: 60, y: 24, width: view.bounds.width - 120, height: 40); view.addSubview(info)
        board.owner = self; board.backgroundColor = .clear; board.contentMode = .redraw; board.frame = CGRect(x: 0, y: 74, width: view.bounds.width, height: view.bounds.height - 74); view.addSubview(board); show()
    }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { [board] }
    func refresh() { board.setNeedsDisplay() }
    private var w: CGFloat { (board.bounds.width - 120 - CGFloat(cols - 1) * 34) / CGFloat(cols) }
    private var step: CGFloat { w * aspect + 56 }
    private func frame(_ i: Int) -> CGRect { CGRect(x: 60 + CGFloat(i % cols) * (w + 34), y: 16 + CGFloat(i / cols) * step - top, width: w, height: w * aspect) }
    private func show() { let f = frame(now); if f.minY < 16 { top += f.minY - 16 } else if f.maxY > board.bounds.height - 40 { top += f.maxY - board.bounds.height + 40 }; board.setNeedsDisplay() }
    fileprivate func draw(_ c: CGContext, _ b: CGRect) {
        for i in 0..<count {
            let r = frame(i); guard r.maxY > -40, r.minY < b.height else { continue }
            if i == now { Theme.accent.setFill(); UIBezierPath(roundedRect: r.insetBy(dx: -9, dy: -9), cornerRadius: 12).fill() }
            UIColor.white.setFill(); UIRectFill(r)
            if let m = image(i) { c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high; c.draw(m, in: CGRect(origin: .zero, size: r.size)); c.restoreGState() }
            let off = hidden(i); if off { UIColor(white: 0, alpha: 0.45).setFill(); UIRectFillUsingBlendMode(r, .normal) }
            ("\(i + 1)" + (off ? "  숨김" : "") as NSString).draw(at: CGPoint(x: r.minX + 2, y: r.maxY + 10), withAttributes: [.font: Theme.font(22, i == now ? .heavy : .semibold), .foregroundColor: i == now ? Theme.accent : Theme.dim])
        }
    }
    private func pick(_ i: Int) { now = min(max(0, i), count - 1); show() }
    private func close() { let n = now; dismiss(animated: false) { self.done(n) } }
    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool {
        let k = HIDKey.self, d = code == k.left ? -1 : code == k.right ? 1 : code == k.up ? -cols : code == k.down ? cols : 0
        if d != 0 { if m.contains(.alternate) { now = move(now, d); show() } else { pick(now + d) }; return true }
        switch code {
        case k.home: pick(0)
        case k.end: pick(count - 1)
        case k.returnKey, k.keypadEnter, k.space, k.escape: close()
        default: if KeyInput.latin(code, shift: false) == "h" { toggle(now); board.setNeedsDisplay() } else { return false }
        }
        return true
    }
    override func pressesBegan(_ ps: Set<UIPress>, with e: UIPressesEvent?) {
        for p in ps { switch p.type { case .leftArrow: pick(now - 1); case .rightArrow: pick(now + 1); case .upArrow: pick(now - cols); case .downArrow: pick(now + cols); case .select, .menu, .playPause: close(); default: super.pressesBegan(ps, with: e) } }
    }
    func pointerContentContains(_ p: CGPoint) -> Bool { board.frame.contains(p) }
    private var down: (Int, Double)?
    func pointerDown(at p: CGPoint) { let q = view.convert(p, to: board); guard let i = (0..<count).first(where: { frame($0).contains(q) }) else { return }; let t = CACurrentMediaTime(); if let d = down, d.0 == i, t - d.1 < 0.45 { now = i; return close() }; down = (i, t); pick(i) }
    func pointerDrag(to p: CGPoint) {}
    func pointerUp(at p: CGPoint) { let q = view.convert(p, to: board); if let i = (0..<count).first(where: { frame($0).contains(q) }), let d = down?.0, i != d { now = move(d, i - d); down = nil; show() } }
    func pointerWheel(_ n: Int, at p: CGPoint) { top = min(max(0, top - CGFloat(n) * 120), max(0, CGFloat((count + cols - 1) / cols) * step - board.bounds.height + 60)); board.setNeedsDisplay() }
    func pointerSecondary(at p: CGPoint) -> Bool { false }
}
