import zipfile
import os, sys
from pptx import Presentation
o = sys.argv[1]
def ck(n, f):
    try: r = f()
    except Exception as e: r = False; n += f" — {e}"
    print("PASS" if r else "FAIL", n)
def t(p): return [[s.text_frame.text if s.has_text_frame else "" for s in x.shapes] for x in Presentation(p).slides]
E = f"{o}/files/1-sample (편집).pptx"
ck("제목에 한글 입력", lambda: "New한글" in t(E)[0][0])
ck("새 슬라이드와 글", lambda: len(t(E)) == 4 and "제목" in "".join(t(E)[2]))
ck("개체 옮기기", lambda: Presentation(E).slides[3].shapes[0].left != Presentation(f"{o}/files/1-sample.pptx").slides[2].shapes[0].left)
ck("도형 추가", lambda: any("타원" in s.name for s in Presentation(E).slides[3].shapes))
ck("차트·그림·묶음 보존", lambda: sum(s.has_chart for s in Presentation(E).slides[3].shapes if hasattr(s, "has_chart")) == 1 and len(Presentation(E).slides[3].shapes) == 6)
ck("원본은 그대로", lambda: len(t(f"{o}/files/1-sample.pptx")) == 3)
ck("WebDAV 덮어쓰기", lambda: "dav-ok" in t(f"{o}/dav/문서/원격 시험.pptx")[0][0] and os.path.exists(f"{o}/dav/문서/원격 시험.pptx.bak"))
ck("FTP 덮어쓰기", lambda: "ftp-ok" in t(f"{o}/ftp/문서/원격 시험.pptx")[0][0] and os.path.exists(f"{o}/ftp/문서/원격 시험.pptx.bak"))
ck("새 문서", lambda: t(f"{o}/files/새로 만든 문서.pptx")[0][0] == "hello new\nsecond")
M = f"{o}/files/3-memo (편집).pptx"
ck("메모와 답글", lambda: (lambda x: "의견\n둘째 줄" in x and "답글" in x and "여기 그림 필요" in x and x.count("parentCm") == 1)("".join(zipfile.ZipFile(M).read(n).decode() for n in zipfile.ZipFile(M).namelist() if n.startswith("ppt/comments/"))))
ck("목록에서 친 글자가 본문에 없음", lambda: "zzz" not in "".join(zipfile.ZipFile(M).read(n).decode() for n in zipfile.ZipFile(M).namelist() if n.startswith("ppt/slides/slide")))
import glob
ck("포커스 옮기기 실패 없음", lambda: not [l for f in glob.glob(f"{o}/*.log") for l in open(f, encoding="utf-8", errors="replace") if "focus not settled" in l])
