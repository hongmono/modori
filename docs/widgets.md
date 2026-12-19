# 홈 화면 위젯

비서가 대화에서 만드는 안드로이드 홈 화면 위젯이다. 위젯 정의는 허브에 JSON으로 저장하고 폰이 직접 그린다. 새 위젯을 만들거나 모양과 내용을 바꿀 때 앱을 업데이트할 필요가 없다.

**잠금을 풀지 않아도 보일 수 있다.** 비밀번호, 인증번호, 잔액, 건강 정보, 남의 메시지는 넣지 않는다. **버튼은 승인 없이 바로 실행된다.** 조명처럼 되돌릴 수 있는 동작만 넣는다. 문 열기, 결제, 메시지 전송, 확인이 필요한 기기는 넣지 않는다.

## 명령

```sh
cd hub
bun engine/hub.ts widget create - < definition.json
bun engine/hub.ts widget list
bun engine/hub.ts widget show "$id"                     # 정의와, 값을 채운 preview
bun engine/hub.ts widget set "$id" - < definition.json  # 정의 전체 교체. data가 없으면 저장된 data 유지
bun engine/hub.ts widget data "$id" '{"events":[]}'     # data만 JSON Merge Patch
bun engine/hub.ts widget art "$id" out.png 340x170 dark # 그림 층만 PNG로 저장
bun engine/hub.ts widget archive "$id"                  # 삭제. widget archived, widget restore로 되돌림
```

MCP 도구 이름은 `widget`이다. 그림을 만들거나 바꾼 뒤에는 `art`로 밝은 화면과 어두운 화면을 직접 보고 사용자에게 알린다. 폰에는 “앱 설정 → 홈 화면 위젯 → 홈 화면에 추가”로 올린다.

### 채팅에서 보여 주기

`widget create`나 `widget set`으로 만들거나 바꾼 뒤에는 결과를 위젯 블록으로 보낸다. 앱은 그림 파일이 아니라 허브의 정의(components, data, style, art)를 받아 홈 화면과 같은 모양으로 그린다.

```sh
echo '[{"type":"text","text":"날씨 위젯을 만들었어요."},{"type":"widget","id":"'"$id"'"}]' | bun engine/hub.ts send chat --blocks -
```

- 크기는 4x2 위젯에 가까운 340x170dp(화면이 좁으면 그 폭)이다. `when`도 이 크기로 고른다. 밝은 화면과 어두운 화면을 따르고, 투명한 위젯은 사진 대신 회청색 바탕 위에 그린다.
- 그림 층은 안드로이드와 같은 Rust 렌더러(`modori-art`)로 앱이 직접 그린다. 모든 플랫폼(Android, iOS, macOS, Linux, Windows)이 같은 Flutter 코드를 쓴다.
- 값이 바뀌면(위젯 변경 이벤트) 채팅 안의 위젯도 다시 그린다. Toggle과 Button은 홈 화면 위젯과 같은 `/v1/widgets/<id>/actions` 명령을 보낸다.
- 위젯 아래 “고치기”를 누르면 그 메시지에 답장하는 입력창이 열린다. 답장 이벤트의 `replyingTo.widgets`에 위젯 ID가 들어 있으므로 `widget show`로 읽고 `widget set`으로 고친 뒤 다시 위젯 블록으로 보여 준다.

예시는 [일정](../hub/examples/widget-schedule.json), [조명](../hub/examples/widget-lights.json), [그림으로 된 조명](../hub/examples/widget-lights-art.json)이다.

## 정의

| 필드 | 내용 |
| --- | --- |
| `title` | 목록에 보이는 이름 |
| `components` | 네이티브 부품. 첫 부품의 id는 `root` |
| `data` | 위젯이 가진 값. 64 KiB |
| `source` | 값과 명령을 맡는 기존 HTML 스페이스 ID. 쓰면 `data`는 비운다 |
| `actions` | 버튼이 보낼 수 있는 명령 |
| `style` | `background` 0~100(불투명도), `text` auto·light·dark, `backing` true면 글자 뒤 옅은 바탕 |
| `art` | 부품 뒤에 까는 그림. 최대 4개이며 크기에 맞는 첫 번째를 쓴다 |
| `request` | 폰이 새로 고칠 때 확장에 새 값을 요청하는 data 키 |
| `stale` | true가 되면 “이전 값이에요”를 표시하는 경로 |
| `open` | 버튼 밖을 눌렀을 때 열 방 ID |

값은 고정값이나 `{"path":"/events"}`로 쓴다. 배열에서 하나를 고를 때는 `/home/devices/key=lamp/state`처럼 쓴다. 허브가 값을 채우므로 폰은 위젯에 쓰인 값만 받는다.

| 부품 | 필드 |
| --- | --- |
| `Column`, `Row` | `children` |
| `Canvas` | `children`. root에만 쓴다. 자식마다 `box:[왼쪽,위,너비,높이]`를 퍼센트로 지정 |
| `Heading`, `Text` | `text`, 선택 `size`(10~72) `align`(start·center·end) `color`(#RRGGBB) |
| `KeyValue` | `key`, `value` |
| `Progress` | `label`, `value`(0~100) |
| `List` | `items`, 항목 필드 이름 `title` `detail` `start` `end`, 선택 `day:"today"` `skip:"next"` `max` `empty` |
| `Countdown` | `items`와 `title` `start`, 또는 시각 `value`. 선택 `label` `day:"today"` `empty` `size` `align` `color` |
| `Toggle` | `label`, `value`, `on`, `off`, 선택 `enabled` `icon`(light·power) `look` |
| `Button` | `label`, `action`, 선택 `primary` `look` |

모든 부품과 그림에 `when:{"minWidth":240,"maxHeight":120}`(dp)을 붙여 크기별 모양을 나눌 수 있다. `root`에는 쓸 수 없다. 공간이 모자라면 제목부터 빠지고 목록 줄 수가 준다.

시각은 시간대가 있는 ISO 형식이나 종일 일정의 날짜로 쓴다. 지난 일정은 서버 연결 없이도 사라진다. `skip:"next"`는 남은 시간에 이미 보이는 일정을 목록에서 뺀다.

## 모양

1. **기본(종이 카드)**: `style`을 생략한다. 어두운 화면을 자동으로 따른다.
2. **투명**: `{"background":0,"text":"light"}`. 흰 글자에 그림자가 붙는다. 밝은 배경 사진에는 `text:"dark"`나 `backing:true`를 쓴다.
3. **그림**: `art`에 SVG를 넣고 글자, 목록, 남은 시간, 버튼은 네이티브 부품으로 얹는다.

모서리와 글꼴은 폰을 따른다. 카드와 그림은 시스템의 위젯 모서리 값으로, 글자 뒤 바탕은 안쪽 모서리 값으로 깎인다(안드로이드 11 이하는 24dp와 16dp). 그림의 중요한 내용은 네 귀퉁이에서 떨어뜨린다. 남은 시간은 폭이 모자라면 글자를 줄이고, 일정 제목은 끝을 줄임표로 줄인다.

앱 목록에서 사용자가 배경(종이·반투명·투명)을 바꾸면 이 `style`이 바뀐다. 반투명은 80이고, 사진이 비치는 동안 흐린 글자와 강조 글자도 본문색으로 나온다. `set`하기 전에 `show`로 현재 값을 읽고 유지한다.

### 그림 층

```json
"art":[{"file":"lamp.svg","alt":"거실 전등 그림","when":{"minWidth":240},
  "values":{"lamp":{"path":"/home/devices/key=lamp/state","map":{"on":"#FFD27A","*":"#5B6070"}}}}]
```

- `svg`에 직접 쓰거나 CLI에서 `file`로 SVG, PNG, JPEG, WebP를 지정한다. 투명한 부분은 홈 화면 배경이 비친다.
- SVG 안의 `{{lamp}}`에는 `values`의 값이 들어간다. `map`은 상태를 색이나 숫자로 바꾸고 `*`는 나머지 값이다.
- `{{surface}}` `{{text}}` `{{muted}}` `{{accent}}` `{{line}}`에는 폰이 밝은 화면과 어두운 화면의 색을 넣는다.
- 위젯 크기는 기기마다 다르다. viewBox와 `preserveAspectRatio`로 맞추거나, viewBox 없이 퍼센트와 중첩 `<svg>`를 쓴다.
- `alt`는 화면 읽기 기능이 읽는 설명이다. 장식이면 빈 문자열을 쓴다.
- **바뀌는 글자와 중요한 글자는 네이티브 부품으로 쓴다.** 그림 안의 글자는 폰의 글자 크기 설정을 따르지 않고, 길어도 줄임표가 생기지 않는다. 이모지도 그려지지 않는다.
- 그림에 그려 둔 버튼에는 같은 자리에 `look:"area"`인 Toggle이나 Button을 올린다. 평소에는 보이지 않고 누른 뒤 “바꾸는 중” 같은 상태만 글자로 나온다.
- 스크립트, 외부 주소, 파일 경로, 애니메이션, foreignObject는 만들 때 거절한다. SVG 하나는 512 KiB, 한 위젯의 SVG 합계는 1 MiB까지다.

## 버튼과 실제 상태

```json
"actions":{"living-on":{"type":"command","key":"lamp","values":{"action":"on"}}}
```

폰은 동작 이름만 보낸다. 허브가 `commands.<key> = {id, …values}`를 쓰고, 기기 담당 확장이 처리 뒤 `done.<key> = id`를, 실패하면 `errors.<key>`를 쓴다. HTML 스페이스의 기존 명령과 같은 규칙이다.

“바꾸는 중”은 명령이 끝나고 **실제 값도 바뀌어야** 사라진다. 20초 안에 확인되지 않으면 아직 처리되지 않은 명령을 거두고 원래 상태와 “바꾸지 못했어요”를 보여 준다. 같은 기기에는 명령을 한 번에 하나만 보낸다. 늦게 실행된 터치는 보내지 않는다.

## 갱신

- 보이는 값이 바뀌면 허브가 내용 없는 푸시를 보내고 폰이 새 값을 받는다. [릴레이](../relay/README.md)를 쓰는 앱에는 30분에 한 번까지만 보낸다. 받지 못하거나 알림을 꺼도 15분 안팎으로 한 번 확인한다. 위젯을 보거나 갱신할 때 AI를 부르지 않는다.
- 남은 시간은 마지막 한 시간은 1분, 그 전에는 10분 단위다. 폰을 깨우지 않는 알람을 쓰므로 화면이 꺼진 동안에는 그리지 않는다. 안드로이드가 알람을 모아 처리해 숫자가 1분쯤 늦을 수 있다.
- 서버가 꺼지면 마지막 내용을 흐리게 하고 “14:20 기준 · 연결 안 됨”을 보여 준다. 1, 2, 4, 8분 간격으로 다시 확인한다.

## 구조

위젯은 `spaces` 표의 `kind:"widget"` 행이다. 데이터 패치, 변경 번호, 보관, 변경 이벤트를 스페이스와 함께 쓴다. 채널과 방은 만들지 않는다. SVG 원본은 `space_html`에 최근 20개를 둔다.

그림은 `crates/modori-art`(resvg)가 폰에서 위젯 크기에 맞춰 그린다. 허브의 검사와 미리보기도 같은 코드를 쓴다. HTML을 쓰지 않은 이유는 측정 결과다. 같은 360x200dp 그림을 에뮬레이터에서 최적화 빌드로 그렸을 때 SVG는 4~15ms였다. 화면 밖 WebView는 약 480ms가 걸렸고, 페이지가 끝났다는 알림 직후에는 빈 그림이 나왔다. 서버에서 그리면 기기 크기와 테마마다 그림을 만들어 보내야 하고, 오프라인에서 접거나 테마를 바꿀 때 새로 그릴 수 없다.

### iPhone

iOS 17 이상은 WidgetKit 확장 `HomeWidgets`(`app/ios/HomeWidgets`)가 같은 정의를 SwiftUI로 그린다. 홈 화면 위젯 목록의 "모도리 · 홈 화면 위젯"을 작은, 중간, 큰 크기로 놓고, 길게 눌러 편집에서 허브 위젯을 고른다. 배치 규칙(`cost`, 줄이기, `when`, 숨김 순서)과 문구는 `widget_view.dart`를 옮겨 왔다.

- 앱과 확장은 App Group(`group.<bundleId>`)으로 허브 주소를 나눈다. 확장이 `/v1/widgets`와 그림 SVG를 직접 받아 그룹 폴더에 둔다. 앱이 꺼져 있어도 된다.
- 그림은 같은 `modori-art`를 C ABI로 감싼 `crates/modori-art-ffi` 정적 라이브러리가 PNG로 그린다. 크기, 화면 배율, 밝기별로 캐시하고, 메모리 한도 때문에 한 장을 6MB 아래로 맞춘다.
- 갱신: 확장은 15분마다 다시 받고, 다음 일정 시각마다 미리 항목을 만들어 `Countdown`과 `List`를 바꾼다. 허브가 위젯 변경을 알리면 릴레이 푸시(`syncWidgets`)로 앱이 깨어나 다시 그리게 한다. 실패하면 1, 2, 4, 8분 간격으로 다시 확인한다.
- `Toggle`과 `Button`은 App Intent로 `/actions`를 보내고, 확장 안에서 최대 8초 동안 결과를 기다린다. 대기와 실패 문구는 안드로이드와 같다(30초, 60초).
- `Countdown`은 SwiftUI의 상대 시간 대신 미리 만든 항목으로 안드로이드와 같은 "32분 뒤" 문구를 쓴다.
- 아직 없는 것: 눌러서 방 열기(`open`, 지금은 앱만 연다), 투명 스타일(iOS는 카드 색을 채운다), iPad와 Mac 위젯.

## 다음 후보

- 폰 색에 맞추기: 안드로이드 12의 다이내믹 색을 카드와 글자에 쓰는 선택지.
