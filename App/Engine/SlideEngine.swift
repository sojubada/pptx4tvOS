import UIKit

/// slidecore(Rust) 창구 — 슬라이드 한 장을 PDF 로 그려 받아 그림으로 바꾼다.
enum SlideEngine {
    private static let q = DispatchQueue(label: "slide.engine", qos: .userInitiated)
    private static var ready = false
    private static let lock = NSLock()
    private static var pages: [String: CGPDFDocument] = [:]
    private static var order: [String] = []

    private static func prepare() {
        guard !ready else { return }
        ready = true
        // 첫 글꼴이 '없을 때 쓰는 글꼴'이 된다.
        let files = FontBook.files.sorted { a, b in (a.lastPathComponent == "Pretendard-Regular.otf" ? 0 : 1, a.lastPathComponent) < (b.lastPathComponent == "Pretendard-Regular.otf" ? 0 : 1, b.lastPathComponent) }
        for f in files { if let d = try? Data(contentsOf: f) { d.withUnsafeBytes { slide_add_font($0.bindMemory(to: UInt8.self).baseAddress, d.count) } } }
        for n in ["바탕", "바탕체", "궁서", "궁서체", "batang", "gungsuh", "함초롬바탕", "나눔명조", "hy신명조", "휴먼명조", "times new roman", "georgia", "cambria", "garamond"] { slide_add_alias(n, "NanumMyeongjo") }
        DiagLog.info(.font, "slide fonts", detail: "files=\(files.count)")
    }

    /// 백그라운드에서 그려 메인에서 돌려준다. key 가 같으면 다시 그리지 않는다.
    static func page(_ data: @escaping () -> Data, index: Int, key: String, _ done: @escaping (CGPDFPage?) -> Void) {
        lock.lock(); let hit = pages[key]; lock.unlock()
        if let hit { return done(hit.page(at: 1)) }
        q.async {
            prepare()
            lock.lock(); let again = pages[key]; lock.unlock()
            if let again { return DispatchQueue.main.async { done(again.page(at: 1)) } }
            let t = CACurrentMediaTime(), d = data()
            var n = 0
            let p = d.withUnsafeBytes { slide_render($0.bindMemory(to: UInt8.self).baseAddress, d.count, UInt32(index), &n) }
            var buf = [UInt8](repeating: 0, count: 400)
            let got = slide_last_note(&buf, 400)
            let note = String(decoding: buf.prefix(got), as: UTF8.self)
            let ms = Int((CACurrentMediaTime() - t) * 1000)
            var doc: CGPDFDocument?
            if let p {
                let pdf = Data(bytes: p, count: n)
                slide_free(p, n)
                doc = CGDataProvider(data: pdf as CFData).flatMap { CGPDFDocument($0) }
                DiagLog.info(.render, "slide", detail: "n=\(index + 1) ms=\(ms) pdf=\(n) \(note)")
            } else { DiagLog.error(.render, "slide failed", detail: "n=\(index + 1) ms=\(ms) \(note)") }
            if let doc {
                lock.lock()
                pages[key] = doc; order.append(key)
                if order.count > 80 { pages[order.removeFirst()] = nil }
                lock.unlock()
            }
            DispatchQueue.main.async { done(doc?.page(at: 1)) }
        }
    }
    static func clear() { lock.lock(); pages = [:]; order = []; lock.unlock() }

    private static let paint = DispatchQueue(label: "slide.paint", qos: .userInitiated)
    static func image(_ page: CGPDFPage, pixels w: Int, clear: Bool = false, _ done: @escaping (CGImage?) -> Void) {
        paint.async {
            let box = page.getBoxRect(.mediaBox)
            guard box.width > 1, box.height > 1, w > 0 else { return DispatchQueue.main.async { done(nil) } }
            let k = CGFloat(w) / box.width, h = Int((box.height * k).rounded())
            guard let c = CGContext(data: nil, width: w, height: max(1, h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { return DispatchQueue.main.async { done(nil) } }
            if !clear { c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
            c.interpolationQuality = .high
            c.scaleBy(x: k, y: k); c.translateBy(x: -box.minX, y: -box.minY)
            c.drawPDFPage(page)
            let i = c.makeImage()
            DispatchQueue.main.async { done(i) }
        }
    }
}
