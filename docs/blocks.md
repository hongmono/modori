# 네이티브 채팅 블록

허브의 로컬 엔진 소켓에서 JSON 배열을 보내면 앱이 배열 순서대로 한 말풍선을 구성합니다. [완성 예시](../hub/examples/blocks.json)를 참고하세요.

```sh
bun hub.ts send chat --blocks blocks.json
echo '[{"type":"heading","text":"이번 주 작업"},{"type":"progress","label":"진행률","value":75}]' | bun hub.ts send chat --blocks -
echo '[{"type":"image","file":0,"alt":"표지 시안"}]' | bun hub.ts send chat --blocks - --file cover.png
echo '[{"type":"text","text":"날씨 위젯을 만들었어요."},{"type":"widget","id":"widget-…"}]' | bun hub.ts send chat --blocks -
echo '[{"type":"diagram","nodes":[{"id":"mail","label":"메일"},{"id":"filter","label":"규칙","note":"알릴 것만 고름"},{"id":"app","label":"앱 알림"}],"edges":[{"from":"mail","to":"filter"},{"from":"filter","to":"app","label":"중요한 것"}]}]' | bun hub.ts send chat --blocks -
```

| type | 필드와 동작 |
|---|---|
| heading | text 제목 |
| text | text 마크다운 본문 |
| table | columns 열 이름 배열, rows 행 배열. 각 행의 셀 수는 열 수와 같아야 합니다. align은 선택 필드로 열마다 left, center, right 중 하나를 지정합니다. 제목을 누르면 정렬 방향이 바뀝니다. |
| bar_chart, line_chart | labels 문자열 배열과 values 숫자 배열의 길이를 맞춥니다. unit 단위와 title 제목은 생략할 수 있습니다. |
| diagram | nodes 상자 배열(1~30개)과 edges 화살표 배열(0~60개). 상자는 id와 label(60자까지), 선택 필드 note(작은 설명, 120자까지). 화살표는 상자 id인 from과 to, 선택 필드 label(60자까지). 같은 방향의 화살표는 한 번만 쓰고 자기 자신으로 잇지 않습니다. 위치는 앱이 위에서 아래로 정합니다. title 제목은 생략할 수 있습니다. |
| calendar | days는 날짜순 배열(1~14일). 하루는 date(`2027-01-08`)와 events 배열(30개까지). 일정은 title과 선택 필드 start, end(`15:00`), place, state(`new` 새 일정, `clash` 겹치는 일정). start가 없으면 하루 종일입니다. day는 처음에 보일 날짜이고 없으면 첫날입니다. 다른 날은 누르면 보입니다. title 제목은 생략할 수 있습니다. |
| progress | label과 0~100 사이의 숫자 value |
| checklist | items 배열에 text와 done을 넣습니다. done의 기본값은 false입니다. |
| key_value | key 이름과 value 값 |
| divider | 구분선 |
| image | file은 함께 보낸 --file 목록에서 0부터 세는 이미지 번호입니다. alt는 설명입니다. 참조하지 않은 첨부는 위쪽에 묶어서 표시합니다. |
| buttons | key와 options 배열을 지정합니다. multi와 other는 선택 필드입니다. 기존 ask와 같은 버튼·다중 선택·직접 입력 이벤트가 전달됩니다. |
| widget | id에 [홈 화면 위젯](widgets.md) ID를 씁니다. 보관하지 않은 위젯만 받습니다. 앱이 허브의 현재 정의와 값으로 위젯을 직접 그리고, 값이 바뀌면 다시 그립니다. 버튼은 홈 화면 위젯과 같은 명령을 보냅니다. 허브가 위젯 제목을 title에 넣어 대체 문구로 씁니다. |

한 메시지에 최대 64블록, 128 KiB, 질문 한 묶음(선택지 1~25개)을 보낼 수 있습니다. 알림 방에는 질문을 넣지 않습니다. 다른 비서와 나눈 대화를 옮겨 적는 방(`transcript`)은 일반 텍스트 기록만 받습니다. 새 블록을 모르는 허브는 text, fallback, label, title 순서로 대체 문구를 고릅니다. 기존 앱과 알림에는 허브가 조합한 글이 전달됩니다. 기존 edit으로 고치면 블록은 새 본문으로 교체됩니다.

## 그림을 고르는 기준

표, 차트, 구조와 순서는 블록으로 보냅니다. 앱의 색과 글자 크기를 따르고 글로도 읽을 수 있습니다. 누르거나 움직여야 하는 설명은 HTML 카드로, 화면 캡처와 사진은 이미지로 보냅니다. 구조도 블록을 모르는 0.2.29 이하의 앱에는 `가 → 나` 형식의 글이, 달력 블록을 모르는 0.3.2 이하의 앱에는 날짜별 일정 글이 나옵니다.

## HTML 카드

`bun hub.ts send chat --file report.html`로 단일 UTF-8 문서(최대 1 MiB)를 보냅니다. 허브는 새 HTML 첨부와 본문에서 제목과 요약을 읽고 전용 임시 프로필의 Chrome for Testing으로 정적 복사본을 촬영합니다. 스크립트와 네트워크가 필요하면 썸네일과 실제 화면이 다를 수 있습니다. 브라우저를 쓸 수 없거나 촬영에 실패하면 앱이 아이콘을 표시합니다.

썸네일도 첨부와 같은 허브 인증이 필요합니다. 채팅 목록에는 WebView가 없으며 첨부 원본도 열 때만 내려받습니다. 전체 화면에서는 한 번에 한 문서만 격리해서 실행하고 닫으면 폐기합니다. 앱 데이터와 허브 명령을 쓸 수 없습니다.
