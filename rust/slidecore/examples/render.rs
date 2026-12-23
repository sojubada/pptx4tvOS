//! render 문서.pptx 번호(0부터) 결과.pdf 글꼴...
fn main() {
    let a: Vec<String> = std::env::args().collect();
    for f in &a[4..] { slidecore::add_font(std::fs::read(f).unwrap()); }
    slidecore::add_alias("바탕", "NanumMyeongjo");
    let b = std::fs::read(&a[1]).unwrap();
    let t = std::time::Instant::now();
    let r = slidecore::render(&b, a[2].parse().unwrap());
    eprintln!("{:?} {} {:?}", t.elapsed(), slidecore::last_note(), r.as_ref().err());
    if let Ok(p) = r { std::fs::write(&a[3], p).unwrap(); }
}
