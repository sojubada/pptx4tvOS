import UIKit

/// 발표 자료의 인쇄. 슬라이드는 엔진이 준 PDF 를 그대로 앉히므로 글자가 또렷하다.
final class SlidePrint: PrintSource {
    var choices = [PrintChoice(id: "per", icon: "ic.pg.twopage", title: "한 장에", items: ["슬라이드 1장", "슬라이드 2장", "슬라이드 4장", "슬라이드 6장"], at: 0)]
    let wanted: CGSize? = nil
    private let count: Int, size: CGSize, data: Data, key: [String]

    init(count: Int, size: CGSize, data: Data, key: [String]) { self.count = count; self.size = size; self.data = data; self.key = key }

    func plan(_ paper: PrintPaper) -> () throws -> [PrintPage] {
        let per = [1, 2, 4, 6][choices[0].at], (count, size, data, key) = (self.count, self.size, self.data, self.key)
        return {
            // 가로 슬라이드: 1·4장은 가로 종이, 2·6장은 세로 종이에 놓으면 가장 크다. 세로 슬라이드는 반대.
            let wide = size.width >= size.height, land = (per == 1 || per == 4) == wide
            let sheet = land ? CGSize(width: paper.height, height: paper.width) : CGSize(width: paper.width, height: paper.height)
            let cols = per == 1 ? 1 : per == 4 ? 2 : per == 2 ? (land ? 2 : 1) : (land ? 3 : 2), rows = per / cols
            let edge: CGFloat = 20, gap: CGFloat = per == 1 ? 0 : 16
            let w = (sheet.width - edge * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols), h = (sheet.height - edge * 2 - gap * CGFloat(rows - 1)) / CGFloat(rows)
            let k = min(w / size.width, h / size.height)
            return stride(from: 0, to: count, by: per).map { first in
                PrintPage(size: sheet) { c in
                    for i in first..<min(first + per, count) {
                        let n = i - first
                        let r = CGRect(x: edge + CGFloat(n % cols) * (w + gap) + (w - size.width * k) / 2, y: edge + CGFloat(n / cols) * (h + gap) + (h - size.height * k) / 2, width: size.width * k, height: size.height * k)
                        guard let p = Self.slide(data, i, key[i]) else { continue }
                        let b = p.getBoxRect(.mediaBox)
                        c.saveGState()
                        c.clip(to: r)
                        c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: r.width / max(1, b.width), y: -r.height / max(1, b.height)); c.translateBy(x: -b.minX, y: -b.minY)
                        c.interpolationQuality = .high
                        c.drawPDFPage(p)
                        c.restoreGState()
                        if per > 1 { c.setStrokeColor(UIColor(white: 0.6, alpha: 1).cgColor); c.setLineWidth(0.5); c.stroke(r) }
                    }
                }
            }
        }
    }
    /// 엔진은 답을 메인으로 준다. 인쇄는 뒤 스레드에서 그리므로 여기서 기다린다(메인에서 부르면 안 된다).
    private static func slide(_ d: Data, _ i: Int, _ key: String) -> CGPDFPage? {
        dispatchPrecondition(condition: .notOnQueue(.main))
        let wait = DispatchSemaphore(value: 0)
        var got: CGPDFPage?
        SlideEngine.page({ d }, index: i, key: key) { got = $0; wait.signal() }
        wait.wait()
        return got
    }
}
