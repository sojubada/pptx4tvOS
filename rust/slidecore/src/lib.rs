//! 슬라이드 한 장 그리기 — 애플TV 앱(pptx4tvOS)이 부르는 C 창구.
//!
//! 그리는 코드(slides/)는 sojubada/argo 의 rust/argoconv 에서 그대로 옮겼다. 다른 점 셋:
//!  - 문서 전체가 아니라 **고른 한 장과 거기 딸린 부분만** 풀어 그린다(편집할 때마다 다시 그리므로).
//!  - 옛 형식(.ppt)과 rhwp 메타파일 변환은 뺐다.
//!  - 글꼴 폭 보정표(fontprofile.rs)는 minipdf(Apache-2.0)의 것이다. NOTICE 참고.
mod fontprofile;
mod slides;

use std::ffi::{c_char, CStr};
use std::sync::{Arc, Mutex};

pub(crate) static FONTS: Mutex<Vec<Arc<Vec<u8>>>> = Mutex::new(Vec::new());
pub(crate) static ALIASES: Mutex<Vec<(String, String)>> = Mutex::new(Vec::new());
static NOTE: Mutex<String> = Mutex::new(String::new());

pub(crate) fn note(line: String) {
    if let Ok(mut n) = NOTE.lock() {
        *n = line;
    }
}

pub fn add_font(bytes: Vec<u8>) {
    if let Ok(mut f) = FONTS.lock() {
        f.push(Arc::new(bytes));
    }
}
pub fn add_alias(wanted: &str, actual: &str) {
    if let Ok(mut a) = ALIASES.lock() {
        a.push((wanted.to_owned(), actual.to_owned()));
    }
}
pub fn render(pptx: &[u8], index: usize) -> Result<Vec<u8>, String> {
    slides::render_one(pptx, index)
}
pub fn last_note() -> String {
    NOTE.lock().map(|n| n.clone()).unwrap_or_default()
}

/// # Safety
/// data 는 len 바이트를 읽을 수 있어야 한다.
#[no_mangle]
pub unsafe extern "C" fn slide_add_font(data: *const u8, len: usize) {
    if !data.is_null() {
        add_font(std::slice::from_raw_parts(data, len).to_vec());
    }
}
/// # Safety
/// 두 글은 0 으로 끝나는 UTF-8 이어야 한다.
#[no_mangle]
pub unsafe extern "C" fn slide_add_alias(wanted: *const c_char, actual: *const c_char) {
    if wanted.is_null() || actual.is_null() {
        return;
    }
    if let (Ok(w), Ok(a)) = (CStr::from_ptr(wanted).to_str(), CStr::from_ptr(actual).to_str()) {
        add_alias(w, a);
    }
}
/// index 번째(0부터) 슬라이드를 한 쪽짜리 PDF 로. 성공하면 바이트를 돌려주고 out_len 에 길이를 적는다.
/// 돌려준 것은 slide_free 로 푼다. 실패하면 NULL(까닭은 slide_last_note).
///
/// # Safety
/// data 는 len 바이트, out_len 은 쓸 수 있는 자리여야 한다.
#[no_mangle]
pub unsafe extern "C" fn slide_render(data: *const u8, len: usize, index: u32, out_len: *mut usize) -> *mut u8 {
    if data.is_null() || out_len.is_null() {
        return std::ptr::null_mut();
    }
    let bytes = std::slice::from_raw_parts(data, len);
    match std::panic::catch_unwind(|| render(bytes, index as usize)) {
        Ok(Ok(pdf)) => {
            let b = pdf.into_boxed_slice();
            *out_len = b.len();
            Box::into_raw(b) as *mut u8
        }
        Ok(Err(e)) => {
            note(e);
            std::ptr::null_mut()
        }
        Err(_) => {
            note("그리는 중 내부 오류".to_owned());
            std::ptr::null_mut()
        }
    }
}
/// # Safety
/// slide_render 가 준 것과 그 길이여야 한다.
#[no_mangle]
pub unsafe extern "C" fn slide_free(p: *mut u8, len: usize) {
    if !p.is_null() {
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(p, len)));
    }
}
/// 마지막 한 줄 메모를 buf 에 적고 길이를 돌려준다.
///
/// # Safety
/// buf 는 cap 바이트를 쓸 수 있어야 한다.
#[no_mangle]
pub unsafe extern "C" fn slide_last_note(buf: *mut u8, cap: usize) -> usize {
    let n = last_note();
    let k = n.len().min(cap);
    if !buf.is_null() {
        std::ptr::copy_nonoverlapping(n.as_ptr(), buf, k);
    }
    k
}
