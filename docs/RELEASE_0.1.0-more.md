# pptx4tvOS 0.1.0 — 많이 쓰는 기능 넣기

파워포인트에서 많이 쓰는 기능의 구현률을 28% 에서 **110/143 = 76.9%** 로 올렸다. 세는 기준은 `mcp/features/pptx.txt`(됨 ÷ (됨+일부+없음), 범위 밖은 뺌).

## 쓰는 법

- **F8**(⌘/Ctrl+H, 도구 막대 첫 단추) = 모든 기능. 왼쪽 묶음, 오른쪽 명령
- 첫 화면 → 진단 → **기능 시험 연결** = 맥의 MCP 가 기능 목록 엑셀대로 시험(기본 꺼짐, 켤 때마다 새 번호)

## 들어간 것

| 기능 | 자리 |
|---|---|
| 전환·애니메이션 재생, 자동 넘김, 링크, 펜·레이저 | App/UI/ShowViewController.swift, App/Core/SlideShow.swift |
| 개체 돌리기·맞춤·묶기·효과·모양, 여럿 고르기 | App/Core/SlideOps.swift, App/UI/SlideCanvas.swift |
| 표·그림·차트·링크·바닥글 | App/Core/SlideOps.swift |
| 레이아웃 바꾸기·숨기기·노트·여러 슬라이드 보기 | App/UI/SlideCommands.swift, App/UI/SorterViewController.swift |
| 테마 색·글꼴·크기·배경 | App/Core/SlideOps.swift |
| 노트 인쇄, PNG·PDF 내보내기, 서식 파일 | App/UI/SlidePrint.swift, App/UI/SlideCommands.swift |
| 모든 기능 창·색 고르기 | `Shared/UI/CommandSheet.swift` |
| 기능 시험 연결 | `Shared/App/TestPort.swift`, `Shared/App/Autopilot.swift` |

## 시험

공개판 v0.1.0-32. 시뮬레이터(tvOS 16.4) 전체 시험 WebDAV 덮어쓰기 1건만 빼고 모두 통과. 기능 목록의 자동 시험 102개 모두 통과([실행 52260798608](https://github.com/sojubada/pptx4tvOS/actions/runs/52260798608)). 그 1건은 문서가 열리는 0.5초 안에 대본이 키를 눌러 개체를 고르지 못한 것(저장과 .bak 은 제대로 됨)이라 대본만 고치고 같은 앱 코드로 공개했다. 리모컨 시험(XCUITest)도 통과. 움직이는 도중은 앱 안에서 잇달아 찍어 보았다: 날아오기·돌기·이동 경로·닦아내기, 원 전환([실행 52278706915](https://github.com/sojubada/pptx4tvOS/actions/runs/52278706915)의 `9-film-*.jpg`).

**실제 애플TV, 실제 마이크로소프트 오피스에서는 아직 확인하지 못했다.** 저장한 파일은 python 라이브러리와 LibreOffice 로 열어 보았다.

## 기기에서 볼 것

- [ ] 실제 발표 파일에서 애니메이션이 끊기지 않는지(한 장에 움직이는 개체 30개까지 따로 움직임)
- [ ] 전환 직후 첫 화면이 늦지 않는지(로그 show slide … ms=)
- [ ] 고친 파일을 파워포인트에서 열었을 때 복구 창이 뜨지 않는지
- [ ] F8 창을 리모컨·키보드·마우스로 고르기
- [ ] 기능 시험 연결: 맥에서 닿는지(같은 공유기)

## 문제가 생기면

- 설치 되돌리기: 이전 릴리즈의 tipa. 저장은 여전히 사본이 기본이고, 덮어쓰면 `.bak` 이 남는다
- 코드 되돌리기: 이 판의 커밋을 되돌리면 된다. 기능 시험 연결만 빼려면 진단 화면의 단추 줄과 `TestPort.swift` 를 지운다
- 로그: `command | 이름 … ms=`(된 일) · `command refused | 이름 — 까닭`(못 한 일) · `test port | on/off/wrong pin`
- 발표 로그: `show slide | n= layers= clicks= trans= ms=` · `show step | n= step= effects= sec=`. layers 가 1이면 그 장에서 읽어 낸 애니메이션이 없는 것이다
