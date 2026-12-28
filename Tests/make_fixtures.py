"""시험용 문서를 만든다. 사용: python3 -I Tests/make_fixtures.py 출력폴더"""
import io, sys
from docx import Document
from docx.shared import Pt, RGBColor, Inches
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml.ns import qn
from docx.oxml import OxmlElement
from PIL import Image
out = sys.argv[1]
im = Image.new("RGB", (320, 160), (59, 111, 212)); b = io.BytesIO(); im.save(b, "PNG")
d = Document()
d.add_heading("애플TV에서 문서 편집하기", 0)
d.add_heading("1. 개요", 1)
p = d.add_paragraph("이 문서는 "); r = p.add_run("굵은 글"); r.bold = True
p.add_run("과 "); r = p.add_run("빨간 큰 글"); r.font.color.rgb = RGBColor(0xC0, 0x20, 0x20); r.font.size = Pt(18)
p.add_run("을 섞어 시험합니다. The quick brown fox jumps over the lazy dog. " * 3)
h = OxmlElement("w:hyperlink"); h.set(qn("r:id"), d.part.relate_to("https://example.com", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink", is_external=True))
rr = OxmlElement("w:r"); t = OxmlElement("w:t"); t.text = "링크 글"; rr.append(t); h.append(rr); p._p.append(h)
bm = OxmlElement("w:bookmarkStart"); bm.set(qn("w:id"), "7"); bm.set(qn("w:name"), "여기"); p._p.append(bm)
be = OxmlElement("w:bookmarkEnd"); be.set(qn("w:id"), "7"); p._p.append(be)
for s in ("첫째 항목", "둘째 항목", "셋째 항목"): d.add_paragraph(s, style="List Bullet")
for s in ("하나", "둘"): d.add_paragraph(s, style="List Number")
c = d.add_paragraph("가운데 정렬"); c.alignment = WD_ALIGN_PARAGRAPH.CENTER
t = d.add_table(rows=3, cols=3); t.style = "Light Grid Accent 1"
for i in range(3):
    for j in range(3): t.cell(i, j).text = f"{'제목' if i == 0 else '값'} {i}-{j}"
t.cell(1, 0).merge(t.cell(2, 0))
d.add_paragraph("그림 앞"); d.add_picture(io.BytesIO(b.getvalue()), width=Inches(3))
d.add_heading("2. 긴 글", 1)
for k in range(30): d.add_paragraph(f"{k + 1}번째 문단입니다. 쪽이 넘어가는지 보려고 넣은 글이며 줄이 두 줄 이상이 되도록 조금 길게 적었습니다. 가나다라마바사 아자차카타파하.")
d.save(f"{out}/1-sample.docx")

import openpyxl
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.chart import BarChart, Reference
w = openpyxl.Workbook(); s = w.active; s.title = "예산"
s.append(["항목", "1월", "2월", "3월", "합계"])
for i, (n, *v) in enumerate([("인건비", 1200, 1250, 1300), ("장비비", 340.5, 0, 125), ("재료비", 88, 92, 101)], 2):
    s.append([n, *v, f"=SUM(B{i}:D{i})"])
s.append(["합계"] + [f"=SUM({c}2:{c}4)" for c in "BCDE"])
for c in s[1]: c.font = Font(bold=True, color="FFFFFF"); c.fill = PatternFill("solid", fgColor="1F7A4D"); c.alignment = Alignment(horizontal="center")
for row in s["B2:E5"]:
    for c in row: c.number_format = "#,##0"; c.border = Border(bottom=Side("thin", color="AAAAAA"))
s.column_dimensions["A"].width = 16; s.freeze_panes = "B2"
s["A7"] = "메모: 글은 빈 옆 칸으로 넘칩니다"; s.merge_cells("A9:C9"); s["A9"] = "합친 칸"
ch = BarChart(); ch.add_data(Reference(s, min_col=2, max_col=4, min_row=1, max_row=4), titles_from_data=True); ch.set_categories(Reference(s, min_col=1, min_row=2, max_row=4)); s.add_chart(ch, "G2")
s2 = w.create_sheet("둘째 시트"); s2["B3"] = "=예산!E5*2"; s2["A1"] = "다른 시트 참조"
w.save(f"{out}/1-sample.xlsx")

from pptx import Presentation
from pptx.util import Inches as I, Pt as P
from pptx.dml.color import RGBColor as C
from pptx.enum.shapes import MSO_SHAPE
from pptx.chart.data import CategoryChartData
from pptx.enum.chart import XL_CHART_TYPE
p = Presentation(); p.slide_width, p.slide_height = I(13.333), I(7.5)
s = p.slides.add_slide(p.slide_layouts[0]); s.shapes.title.text = "애플TV 발표 편집기"; s.placeholders[1].text = "키보드와 마우스로 편집"
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "주요 기능"; tf = s.placeholders[1].text_frame; tf.text = "글 고치기"
for x in ("개체 옮기기", "크기 바꾸기"): tf.add_paragraph().text = x
s = p.slides.add_slide(p.slide_layouts[6])
a = s.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, I(1), I(1), I(4), I(2)); a.text_frame.text = "둥근 상자"; a.fill.solid(); a.fill.fore_color.rgb = C(0xD9, 0x5B, 0x2B)
tb = s.shapes.add_textbox(I(6), I(1), I(5), I(1)); q = tb.text_frame.paragraphs[0]; r = q.add_run(); r.text = "굵은 글상자"; r.font.bold = True; r.font.size = P(32)
s.shapes.add_picture(io.BytesIO(b.getvalue()), I(1), I(4), I(4))
cd = CategoryChartData(); cd.categories = ["가", "나", "다"]; cd.add_series("값", (3, 7, 5)); s.shapes.add_chart(XL_CHART_TYPE.COLUMN_CLUSTERED, I(7), I(3), I(5), I(4), cd)
g = s.shapes.add_group_shape(); g.shapes.add_shape(MSO_SHAPE.OVAL, I(5.3), I(5), I(1), I(1)).text_frame.text = "묶음"
p.save(f"{out}/1-sample.pptx")

# 큰 문서: 느려지지 않는지 본다
d = Document()
for k in range(3000):
    if k % 60 == 0: d.add_heading(f"{k // 60 + 1}장", 1)
    d.add_paragraph(f"{k + 1}번째 문단입니다. 큰 문서에서도 글자를 칠 때 밀리지 않는지 보려고 넣은 글입니다. " * (1 + k % 3))
    if k % 300 == 150:
        t = d.add_table(rows=8, cols=4); t.style = "Table Grid"
        for c in t._cells: c.text = "칸"
d.save(f"{out}/2-big.docx")
w = openpyxl.Workbook(); s = w.active; s.title = "큰 표"
for r in range(1, 4001): s.append([f"항목 {r}"] + [r * c % 977 for c in range(1, 12)] + [f"=SUM(B{r}:L{r})"])
s["N1"] = "=SUM(M1:M4000)"; w.save(f"{out}/2-big.xlsx")
p = Presentation(); p.slide_width, p.slide_height = I(13.333), I(7.5)
for k in range(80):
    s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = f"{k + 1}번 슬라이드"; s.placeholders[1].text = "큰 발표 문서 시험"
    s.shapes.add_picture(io.BytesIO(b.getvalue()), I(8), I(4), I(4))
p.save(f"{out}/2-big.pptx")

# 새 기능 시험용
Image.new("RGB", (400, 240), (240, 180, 60)).save(f"{out}/6-pic.png")
from lxml import etree
def new():
    p = Presentation(); p.slide_width, p.slide_height = I(13.333), I(7.5); return p
def shape(s, kind, t, x, y, w, h, c):
    q = s.shapes.add_shape(kind, I(x), I(y), I(w), I(h)); q.text_frame.text = t; q.fill.solid(); q.fill.fore_color.rgb = C(*c); return q
p = new()
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "시험 발표"; s.placeholders[1].text = "첫째 줄 Hello\n둘째 줄 banana\n셋째 줄"; s.notes_slide.notes_text_frame.text = "첫 장 노트"
s = p.slides.add_slide(p.slide_layouts[6])
for t, x, y, c in (("가", 1, 1, (59, 111, 212)), ("나", 4.5, 2, (228, 87, 46)), ("다", 9, 4, (60, 150, 90))): shape(s, MSO_SHAPE.RECTANGLE, t, x, y, 2, 1, c)
s.shapes.add_picture(f"{out}/6-pic.png", I(1), I(4), I(4))
s = p.slides.add_slide(p.slide_layouts[5]); s.shapes.title.text = "표와 차트"
t = s.shapes.add_table(3, 3, I(0.7), I(2), I(5.5), I(2)).table
for i, r in enumerate((("이름", "수량", "금액"), ("가위", "12", "3000"), ("풀", "50", "1200"))):
    for j, x in enumerate(r): t.cell(i, j).text = x
d = CategoryChartData(); d.categories = ["1월", "2월", "3월"]; d.add_series("매출", (10, 12, 9)); d.add_series("비용", (7, 8, 6))
s.shapes.add_chart(XL_CHART_TYPE.COLUMN_CLUSTERED, I(7), I(2), I(5.5), I(4), d)
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "끝 banana"; s.placeholders[1].text = "감사합니다"
p.save(f"{out}/4-ops.pptx")

# 전환·애니메이션·숨김·링크가 든 발표
NS = 'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"'
n = [10]
def nid(): n[0] += 1; return n[0]
def tgt(sp, para=None): return f'<p:tgtEl><p:spTgt spid="{sp}">' + (f'<p:txEl><p:pRg st="{para}" end="{para}"/></p:txEl>' if para is not None else "") + '</p:spTgt></p:tgtEl>'
def beh(sp, ms, para=None, attr="", names=""): return f'<p:cBhvr{attr}><p:cTn id="{nid()}" dur="{ms}" fill="hold"/>{tgt(sp, para)}{names}</p:cBhvr>'
def show(sp, para=None, v="visible"): return f'<p:set><p:cBhvr><p:cTn id="{nid()}" dur="1" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst></p:cTn>{tgt(sp, para)}<p:attrNameLst><p:attrName>style.visibility</p:attrName></p:attrNameLst></p:cBhvr><p:to><p:strVal val="{v}"/></p:to></p:set>'
def fx(cls, pid, sub, node, body): return f'<p:par><p:cTn id="{nid()}" presetID="{pid}" presetClass="{cls}" presetSubtype="{sub}" fill="hold" nodeType="{node}"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst>{body}</p:childTnLst></p:cTn></p:par>'
def click(*fxs): return f'<p:par><p:cTn id="{nid()}" fill="hold"><p:stCondLst><p:cond delay="indefinite"/></p:stCondLst><p:childTnLst><p:par><p:cTn id="{nid()}" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst>{"".join(fxs)}</p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par>'
def timing(*clicks): return etree.fromstring(f'<p:timing {NS}><p:tnLst><p:par><p:cTn id="1" dur="indefinite" restart="never" nodeType="tmRoot"><p:childTnLst><p:seq concurrent="1" nextAc="seek"><p:cTn id="2" dur="indefinite" nodeType="mainSeq"><p:childTnLst>{"".join(clicks)}</p:childTnLst></p:cTn><p:prevCondLst><p:cond evt="onPrev" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:prevCondLst><p:nextCondLst><p:cond evt="onNext" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:nextCondLst></p:seq></p:childTnLst></p:cTn></p:par></p:tnLst></p:timing>')
def fly(sp, para, node="clickEffect"):
    pos = lambda a, f, t: f'<p:anim calcmode="lin" valueType="num">{beh(sp, 500, para, chr(32) + chr(97) + "dditive=" + chr(34) + "base" + chr(34), f"<p:attrNameLst><p:attrName>{a}</p:attrName></p:attrNameLst>")}<p:tavLst><p:tav tm="0"><p:val><p:strVal val="{f}"/></p:val></p:tav><p:tav tm="100000"><p:val><p:strVal val="{t}"/></p:val></p:tav></p:tavLst></p:anim>'
    return fx("entr", 2, 4, node, show(sp, para) + pos("ppt_x", "#ppt_x", "#ppt_x") + pos("ppt_y", "1+#ppt_h/2", "#ppt_y"))
def trans(s, inner, attr=""): s._element.insert(list(s._element).index(s._element.find("{http://schemas.openxmlformats.org/presentationml/2006/main}clrMapOvr")) + 1, etree.fromstring(f'<p:transition {NS} spd="med"{attr}>{inner}</p:transition>'))
p = new()
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "움직이는 발표"; s.placeholders[1].text = "하나\n둘\n셋"; b1 = s.placeholders[1].shape_id
trans(s, "<p:fade/>"); s._element.append(timing(*[click(fly(b1, k)) for k in range(3)])); s.notes_slide.notes_text_frame.text = "여기서 천천히"
s = p.slides.add_slide(p.slide_layouts[6]); a = shape(s, MSO_SHAPE.RECTANGLE, "돌기", 1, 1, 3, 1.5, (59, 111, 212)); g = shape(s, MSO_SHAPE.OVAL, "가기", 1, 4.5, 2, 1.5, (228, 87, 46)); e = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, "사라지기", 9, 1, 3, 1.5, (60, 150, 90)); w = shape(s, MSO_SHAPE.RECTANGLE, "닦아내기", 9, 4.5, 3, 1.5, (120, 80, 170))
trans(s, '<p:push dir="l"/>')
s._element.append(timing(
    click(fx("emph", 8, 0, "clickEffect", f'<p:animRot by="21600000">{beh(a.shape_id, 2200, None, "", "<p:attrNameLst><p:attrName>r</p:attrName></p:attrNameLst>")}</p:animRot>'),
          fx("path", 63, 0, "withEffect", f'<p:animMotion origin="layout" path="M 0 0 L 0.4 0 E" pathEditMode="relative" ptsTypes="">{beh(g.shape_id, 2200, None, "", "<p:attrNameLst><p:attrName>ppt_x</p:attrName><p:attrName>ppt_y</p:attrName></p:attrNameLst>")}</p:animMotion>')),
    click(fx("exit", 10, 0, "clickEffect", f'<p:animEffect transition="out" filter="fade">{beh(e.shape_id, 500)}</p:animEffect>' + show(e.shape_id, None, "hidden")),
          fx("entr", 22, 8, "withEffect", show(w.shape_id) + f'<p:animEffect transition="in" filter="wipe(left)">{beh(w.shape_id, 900)}</p:animEffect>'))))
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "숨긴 장"; s._element.set("show", "0")
s = p.slides.add_slide(p.slide_layouts[6]); trans(s, '<p:wipe dir="d"/>'); q = shape(s, MSO_SHAPE.RECTANGLE, "처음으로", 1, 1, 4, 2, (59, 111, 212)); q.click_action.target_slide = p.slides[0]; shape(s, MSO_SHAPE.RECTANGLE, "링크 아님", 8, 1, 4, 2, (150, 150, 150))
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "저절로 넘어가는 장"; trans(s, "<p:circle/>", ' advTm="1500"')
s = p.slides.add_slide(p.slide_layouts[1]); s.shapes.title.text = "마지막 장"; trans(s, "<p:split orient=\"vert\" dir=\"out\"/>")
p.save(f"{out}/5-show.pptx")
