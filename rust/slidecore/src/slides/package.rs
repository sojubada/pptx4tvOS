//! pptx 꾸러미(ZIP) 읽기: 부분(part)과 관계(rels).

use std::collections::HashMap;
use std::io::{Cursor, Read};

pub(crate) struct Package {
    parts: HashMap<String, Vec<u8>>,
}

/// 한 부분이 가리키는 다른 부분. (종류 끝 이름, 대상 경로)
#[derive(Clone, Debug)]
pub(crate) struct Rel {
    pub kind: String,
    pub target: String,
    pub external: bool,
}

const MAX_PART: u64 = 256 * 1024 * 1024;

impl Package {
    /// 한 장을 그리는 데 드는 부분만 푼다: 발표 뼈대, 그 장, 레이아웃·마스터·테마, 그림·차트.
    /// 다른 장과 그 그림은 건드리지 않으므로 수백 장 문서도 한 장 값으로 그린다.
    pub fn open_slide(bytes: &[u8], index: usize) -> Result<(Package, String), String> {
        let mut archive = zip::ZipArchive::new(Cursor::new(bytes)).map_err(|e| format!("zip: {e}"))?;
        let names: HashMap<String, String> =
            archive.file_names().map(|n| (n.trim_start_matches('/').to_lowercase(), n.to_owned())).collect();
        let mut pkg = Package { parts: HashMap::new() };
        let mut total = 0u64;
        let mut load = |pkg: &mut Package, path: &str| {
            if pkg.parts.contains_key(path) {
                return;
            }
            let Some(real) = names.get(&path.to_lowercase()) else { return };
            let Ok(mut file) = archive.by_name(real) else { return };
            total += file.size();
            if file.size() > MAX_PART || total > 1024 * 1024 * 1024 {
                return;
            }
            let mut data = Vec::with_capacity(file.size() as usize);
            if file.read_to_end(&mut data).is_ok() {
                pkg.parts.insert(path.to_owned(), data);
            }
        };
        fn rels_of(part: &str) -> String {
            match part.rfind('/') {
                Some(i) => format!("{}/_rels/{}.rels", &part[..i], &part[i + 1..]),
                None => format!("_rels/{part}.rels"),
            }
        }
        let pres = "ppt/presentation.xml";
        load(&mut pkg, pres);
        load(&mut pkg, &rels_of(pres));
        let text = pkg.text(pres).ok_or("presentation.xml 없음")?;
        let opts = roxmltree::ParsingOptions { allow_dtd: false, nodes_limit: 5_000_000 };
        let doc = roxmltree::Document::parse_with_options(&text, opts).map_err(|e| format!("presentation.xml: {e}"))?;
        let rels = pkg.rels(pres);
        let slide = doc
            .descendants()
            .filter(|n| n.has_tag_name("sldId") || n.tag_name().name() == "sldId")
            .filter(|n| n.parent().map(|p| p.tag_name().name() == "sldIdLst").unwrap_or(false))
            .filter(|n| n.ancestors().all(|a| a.tag_name().name() != "extLst"))
            .filter_map(|n| n.attributes().find(|a| a.name() == "id" && a.namespace().is_some()).map(|a| a.value().to_owned()))
            .filter_map(|id| rels.get(&id).map(|r| r.target.clone()))
            .nth(index)
            .ok_or("그 번호의 슬라이드가 없다")?;
        let mut queue = vec![slide.clone()];
        while let Some(part) = queue.pop() {
            if pkg.parts.contains_key(&part) {
                continue;
            }
            load(&mut pkg, &part);
            load(&mut pkg, &rels_of(&part));
            let from_master = part.contains("slideMaster");
            for r in pkg.rels(&part).into_values() {
                // 마스터는 모든 레이아웃을, 노트는 다른 장을 가리킨다. 이 장에 드는 것만 따라간다.
                if r.external || r.kind == "slide" || r.kind == "notesSlide" || (from_master && r.kind == "slideLayout") {
                    continue;
                }
                queue.push(r.target);
            }
        }
        Ok((pkg, slide))
    }

    pub fn bytes(&self, path: &str) -> Option<&[u8]> {
        self.parts.get(path.trim_start_matches('/')).map(|v| v.as_slice()).or_else(|| {
            // 대소문자만 다른 경로를 쓰는 파일이 있다.
            let lower = path.trim_start_matches('/').to_lowercase();
            self.parts.iter().find(|(k, _)| k.to_lowercase() == lower).map(|(_, v)| v.as_slice())
        })
    }

    pub fn text(&self, path: &str) -> Option<String> {
        let bytes = self.bytes(path)?;
        let bytes = bytes.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(bytes);
        if bytes.starts_with(&[0xFF, 0xFE]) {
            let units: Vec<u16> = bytes[2..].chunks_exact(2).map(|c| u16::from_le_bytes([c[0], c[1]])).collect();
            return Some(String::from_utf16_lossy(&units));
        }
        Some(String::from_utf8_lossy(bytes).into_owned())
    }

    pub fn names(&self) -> Vec<String> {
        self.parts.keys().cloned().collect()
    }

    pub fn has(&self, path: &str) -> bool {
        self.bytes(path).is_some()
    }

    /// 부분의 관계 목록. id → Rel
    pub fn rels(&self, part: &str) -> HashMap<String, Rel> {
        let (dir, file) = match part.rfind('/') {
            Some(i) => (&part[..i], &part[i + 1..]),
            None => ("", part),
        };
        let rels_path = if dir.is_empty() { format!("_rels/{file}.rels") } else { format!("{dir}/_rels/{file}.rels") };
        let mut out = HashMap::new();
        let Some(xml) = self.text(&rels_path) else { return out };
        let Ok(doc) = roxmltree::Document::parse(&xml) else { return out };
        for node in doc.descendants().filter(|n| n.tag_name().name() == "Relationship") {
            let (Some(id), Some(target)) = (node.attribute("Id"), node.attribute("Target")) else { continue };
            let kind = node.attribute("Type").unwrap_or("").rsplit('/').next().unwrap_or("").to_owned();
            let external = node.attribute("TargetMode") == Some("External");
            let target = if external { target.to_owned() } else { resolve(dir, target) };
            out.insert(id.to_owned(), Rel { kind, target, external });
        }
        out
    }
}

/// 상대 경로를 꾸러미 안 절대 경로로.
pub(crate) fn resolve(dir: &str, target: &str) -> String {
    if let Some(abs) = target.strip_prefix('/') {
        return abs.to_owned();
    }
    let mut stack: Vec<&str> = if dir.is_empty() { Vec::new() } else { dir.split('/').collect() };
    for seg in target.split('/') {
        match seg {
            "" | "." => {}
            ".." => {
                stack.pop();
            }
            s => stack.push(s),
        }
    }
    stack.join("/")
}

pub(crate) fn dir_of(part: &str) -> &str {
    part.rfind('/').map(|i| &part[..i]).unwrap_or("")
}
