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

O = f"{o}/files/4-ops (편집).pptx"
if os.path.exists(f"{o}/files/4-ops.pptx"):
    x = lambda n: zipfile.ZipFile(O).read(f"ppt/slides/slide{n}.xml").decode()
    S = lambda n: Presentation(O).slides[n - 1]
    ck("번호·줄 간격·글꼴·취소선", lambda: all(k in x(1) for k in ("circleNumDbPlain", 'spcPct val="150000"', 'typeface="바탕"', "sngStrike")))
    ck("돌리기·그라데이션·그림자", lambda: all(k in x(2) for k in ('rot="5400000"', "gradFill", "outerShdw", 'prst="star5"', "C00000", "srcRect")))
    ck("맞춤", lambda: len({round((s.top + s.height / 2) / 12700) for s in list(S(2).shapes)[:4]}) == 1)
    ck("차트 넣기", lambda: any(s.has_chart for s in S(2).shapes if hasattr(s, "has_chart")))
    ck("표에 줄 넣고 음영", lambda: (lambda t: len(t.rows) == 4 and t.cell(3, 0).text == "풀")(next(s.table for s in S(3).shapes if getattr(s, "has_table", 0))) and "FFC000" in x(3))
    ck("차트 종류", lambda: "LINE" in str(next(s.chart.chart_type for s in S(3).shapes if getattr(s, "has_chart", 0))))
    ck("바닥글과 번호", lambda: all("우리 회사" in x(n) and "slidenum" in x(n) for n in (1, 2, 3, 4)))
    ck("숨기기·노트", lambda: 'show="0"' in x(4) and S(4).notes_slide.notes_text_frame.text == "끝 노트")
    ck("색 조합", lambda: "549E39" in "".join(zipfile.ZipFile(O).read(n).decode() for n in zipfile.ZipFile(O).namelist() if "theme/theme" in n))
    ck("그림·PDF 내보내기", lambda: open(glob.glob(f"{o}/files/4-ops*.png")[0], "rb").read(4) == b"\x89PNG" and open(f"{o}/files/4-ops.pdf", "rb").read(5) == b"%PDF-")
