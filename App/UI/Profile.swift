import UIKit

enum AppMain {
    /// 발표 — 무대 조명과 주황. 모서리는 크게 둥글다.
    static let profile = AppProfile(
        name: "pptx4tvOS", title: "발표", tagline: "큰 화면에서 바로 고치고\n바로 발표하는 파워포인트(pptx) 편집기", ext: "pptx",
        accent: Theme.rgb(0xFF9A62), accentSoft: Theme.rgb(0x4A2718), desk: Theme.rgb(0x241814), radius: 24, blank: "blank",
        motif: { c, r in
            // 위에서 내려오는 조명 세 줄기, 그 아래 겹친 슬라이드
            for (x, w, a) in [(CGFloat(120), CGFloat(420), CGFloat(0.13)), (360, 520, 0.18), (600, 420, 0.13)] {
                c.setFillColor(Theme.rgb(0xFF9A62, a).cgColor)
                c.move(to: CGPoint(x: x - 22, y: 0)); c.addLine(to: CGPoint(x: x + 22, y: 0)); c.addLine(to: CGPoint(x: x + w / 2, y: 620)); c.addLine(to: CGPoint(x: x - w / 2, y: 620)); c.closePath(); c.fillPath()
            }
            for (k, a) in [CGFloat(0.22), 0.45, 1].enumerated() {
                let b = CGRect(x: 90 + CGFloat(2 - k) * 34, y: 170 + CGFloat(k) * 34, width: 430, height: 242)
                c.addPath(UIBezierPath(roundedRect: b, cornerRadius: 24).cgPath); c.setFillColor(Theme.rgb(k == 2 ? 0xFFF3EA : 0xFF9A62, a).cgColor); c.fillPath()
            }
            let o = CGPoint(x: 210, y: 360)
            for (s, e, col) in [(-90.0, 140.0, UInt32(0xE4572E)), (140, 215, 0xFFB98F), (215, 270, 0x7A2B14)] {
                c.move(to: o); c.addArc(center: o, radius: 72, startAngle: CGFloat(s) * .pi / 180, endAngle: CGFloat(e) * .pi / 180, clockwise: false); c.closePath(); c.setFillColor(Theme.rgb(col).cgColor); c.fillPath()
            }
            for (i, w) in [150, 120, 138].enumerated() { c.addPath(UIBezierPath(roundedRect: CGRect(x: 320, y: 312 + CGFloat(i) * 38, width: CGFloat(w), height: 16), cornerRadius: 8).cgPath) }
            c.setFillColor(Theme.rgb(0xF0B090).cgColor); c.fillPath()
        },
        shortcuts: [("Tab · Shift+Tab", "다음 · 이전 개체 고르기"), ("방향키", "고른 개체 옮기기 (Shift = 조금씩)"), ("Alt + 방향키", "크기 바꾸기"), ("Enter · 글자", "고른 개체의 글 고치기"), ("Esc", "글 고치기 끝 · 고르기 풀기"),
                    ("PageUp · PageDown", "앞 · 다음 슬라이드"), ("F5", "발표 시작 (발표 중: 번호+Enter 이동 · P 펜 · L 레이저 · N 노트)"), ("F8 · ⌘/Ctrl + H", "모든 기능"), ("Shift + 누르기 · ⌘/Ctrl + A", "여럿 고르기 · 모두 고르기"), ("⌘/Ctrl + G", "묶기 (Shift = 풀기)"), ("⌘/Ctrl + M", "새 슬라이드"), ("⌘/Ctrl + D", "개체(없으면 슬라이드) 복제"), ("Delete", "개체 지우기"),
                    ("⌘/Ctrl + [ · ]", "글자 작게 · 크게"), ("마우스 끌기 · 두 번", "옮기기·크기 · 글 고치기")],
        open: { data, ref in
            let d = try Presentation(data: data)
            return { SlideViewController(deck: d, ref: ref) }
        },
        keeps: ["pptm", "ppsx", "potx"], templates: Presentation.templates.map { t in (t.0, { try t.1(blankData()) }) })
    static func blankData() throws -> Data {
        guard let u = Bundle.main.url(forResource: "blank", withExtension: "pptx") else { throw ZipError("빈 문서 본이 없습니다") }
        return try Data(contentsOf: u)
    }
}
