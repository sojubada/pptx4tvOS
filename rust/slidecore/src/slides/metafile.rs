//! 메타파일(EMF·WMF)과 낯선 래스터(BMP·TIFF) 그림.
//!
//! 그림이 주인공인 EMF 만 옮긴다.

/// 그림이 주인공인 EMF(차트를 그림으로 붙여넣은 것 등)는 우리 변환기로,
/// 나머지는 건너뛴다.
pub(crate) fn emf(bytes: &[u8]) -> Option<Vec<u8>> {
    if let Some(svg) = std::panic::catch_unwind(|| super::emfbitmap::convert(bytes)).ok().flatten() {
        return Some(svg);
    }
    emf_general(bytes)
}

/// 일반 EMF·WMF 변환기(rhwp)는 이 앱에 넣지 않았다. 그림 자리만 비워 두고 원본은 문서에 그대로 남는다.
fn emf_general(_bytes: &[u8]) -> Option<Vec<u8>> {
    None
}

pub(crate) fn wmf(_bytes: &[u8]) -> Option<Vec<u8>> {
    None
}

/// BMP·TIFF 를 PNG 로.
pub(crate) fn raster(bytes: &[u8]) -> Option<Vec<u8>> {
    let format = if bytes.starts_with(b"BM") {
        image::ImageFormat::Bmp
    } else if bytes.starts_with(b"II*\0") || bytes.starts_with(b"MM\0*") {
        image::ImageFormat::Tiff
    } else {
        return None;
    };
    let img = std::panic::catch_unwind(|| image::load_from_memory_with_format(bytes, format).ok()).ok().flatten()?;
    if img.width() as u64 * img.height() as u64 > 40_000_000 {
        return None;
    }
    let mut out = std::io::Cursor::new(Vec::new());
    img.write_to(&mut out, image::ImageFormat::Png).ok()?;
    Some(out.into_inner())
}
