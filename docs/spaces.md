# 모도리 스페이스

포럼 채널 자체가 스페이스다. 같은 주제의 새 채널을 중복 생성하지 않는다. 채팅에서 “레시피 화면 이렇게 바꿔 줘”라고 요청하면 모도리가 포럼 ID로 현재 문서를 읽고 목록과 글 상세를 편집한다. 새 주제에는 space create로 포럼 하나를 만든다. 기존 글의 ID, 대화, 검수 질문, 메시지와 첨부 파일을 그대로 쓴다.

## 화면을 그리는 방법

| 선택지 | 장점 | 비용 |
| --- | --- | --- |
| Flutter 네이티브 위젯 트리(JSON) | 앱 테마, 접근성, 키보드, 폴드 레이아웃을 공유한다. 허브와 앱이 조작 가능한 항목을 미리 안다. | 새 종류를 추가하면 앱 업데이트가 필요하다. |
| WebView HTML | 복잡한 표와 임의 배치를 빠르게 만들 수 있다. | 외부 리소스와 스크립트를 격리하고 입력 브리지, 높이, 초점, 다크 모드를 따로 관리해야 한다. |

**기본은 네이티브 JSON이다.** 초기 범위는 섹션, 텍스트, 체크, 메모, 버튼, 폼이다. 네이티브 문서는 코드를 실행하거나 임의 URL을 호출할 수 없다. 허브에서 지원 버전, 고유 ID, 타입별 필드와 크기·깊이를 검사한다.

## 저장과 동기화

- SQLite에 제목, 전용 방 ID, 화면(schemaVersion 1), 변경 번호(revision), 배치, 노출 시간, 갱신 설정과 다음 실행 시각, 보관 상태를 둔다. 보관해도 대화 기록은 유지한다.
- 앱은 /v1/spaces에서 목록을 받고 선택한 화면의 변경 번호가 달라지면 상세를 읽는다. 순서와 켜짐은 다른 채널과 같이 [채널 목록](modori-hub.md#채널-목록)에 저장한다. 문서의 배치(placement)와 노출 시간(schedule)은 예전 앱을 위해 허브에만 남아 있고, 앱은 이 값으로 채널을 숨기거나 고정하지 않는다.
- 글을 열면 상세 화면을 먼저 보여 준다. 대화 버튼은 원래 글의 대화를 하단 시트로 연다. 넓은 창에서는 목록과 상세를 함께 보며, 상세 영역이 720dp 이상이면 문서에 따라 두 열로 나눈다. 알림으로 연 대화에서도 상세로 돌아갈 수 있다.
- 화면 생성·교체(set)·부분 변경(patch)·복원은 로컬 엔진 소켓에서만 받는다. 소유자 인증과 기존 앱 헤더를 거친 앱은 배치와 위젯 조작, HTML 데이터·이벤트 전송, 스페이스 보관을 요청할 수 있다. 변경 번호가 오래됐으면 409를 돌려주고 다시 읽는다.
- 사이드바나 전체 목록의 채널 메뉴에서 삭제를 선택한다. 확인하면 `POST /v1/extensions`에 `deleted:true`를 보내고 허브가 문서를 보관한다. 예전 앱은 `POST /v1/spaces/:id/archive`에 revision을 보낸다. 글과 대화, 화면 설정, HTML 버전은 남고 주기 갱신은 멈춘다. 삭제 기록은 `MODORI_APP_SPACE`의 action=archive, id, title, wake=false로 남으며 별도 커서의 `watch-hub.ts --include-passive`에서 읽을 수 있다.
- 전체 목록 맨 아래 **삭제한 채널**에서 되돌린다. 대화로 복원을 요청받으면 `bun hub.ts space archived`에서 ID와 revision을 찾아 `bun hub.ts space restore "$id" "$revision"`을 실행한다. 되돌린 채널은 켜진 상태로 돌아온다.
- 체크와 메모는 입력값을 반영하고 버튼과 폼은 요청을 기록한다. 화면 변경과 엔진용 delivery를 한 트랜잭션에 넣는다. watch-hub는 MODORI_APP_SPACE와 JSON 한 줄을 내보낸다. seq로 중복을 판별하고 전용 방에 답한다.

## 자동 갱신과 예시

허브는 주기마다 만기가 된 항목을 찾는다. 스크립트는 허브에 등록된 이름으로만 선택한다. 정해진 명령을 셸 없이 실행해 표준 출력의 JSON 패치를 검증한 뒤 반영한다. 시간과 출력량을 제한하고 실패하거나 실행 중 화면이 바뀌면 이전 데이터를 보존한다. 판단이 필요한 설정은 엔진에 갱신 이벤트만 보낸다.

스크립트가 화면의 일부만 채우면 나머지 제목·접힘·배치·상세 템플릿은 보존한다.

## 방에 붙이는 화면 문서

기존 방이나 포럼에도 같은 화면 문서를 연결한다. 별도 방을 만들지 않고 방 ID를 키로 쓴다. 문서가 없거나 제거되면 기존 글 목록과 채팅으로 돌아간다. 포럼의 posts 블록은 해당 포럼의 실제 글 제목·태그·첫 이미지·첫 메시지 요약·메타필드를 사용하고, 카드를 누르면 같은 스레드의 상세 화면을 연다. 예를 들어 영상 일정은 예정일과 상태를 강조한 타임라인으로, 레시피는 큰 사진과 재료·조리시간을 담은 그리드로 보여 줄 수 있다.

모도리는 대화에서 요청받은 배치, 카드 모양, 필드 매핑, 필터, 정렬과 태그 노출을 엔진에서 문서로 변경한다. 허브가 기존 SSE 스트림으로 변경을 알리면 앱이 열어 둔 화면을 다시 읽는다. 재연결과 주기 동기화 때도 변경 번호를 비교한다. 지원하는 속성의 조합은 앱 릴리스 없이 바뀐다. 새 네이티브 동작을 추가할 때는 렌더러 업데이트가 필요하다.

체크·메모는 허브에 즉시 반영하고 wake:false로 기록한다. 기본 감시는 이 이벤트의 커서만 진행한다. 버튼과 폼 제출 버튼은 요청만 전달한다. 모도리는 따로 묻지 않고, CLI 설정이 확인받게 한 일만 채팅에 허락·거절 버튼으로 나온다([설치](설치.md#연결한-ai가-일하는-방식)).

## 글 상세 문서

`screen.detail`의 `layout`은 stack 또는 columns다. `blocks`에는 읽기 순서대로 type, field, 선택 label·caption·column(main/side)을 지정한다. caption은 보조 필드 이름이다. 좁은 화면은 배열 순서를 따른다. title과 text는 글 제목, 추출한 문자열과 screen meta의 임의 문자열을 연결한다. 구조화된 블록은 다음 필드를 사용한다.

| 블록 | 데이터 |
| --- | --- |
| media, links | media의 첨부 영상 또는 이미지, sources의 HTTPS 원문 링크 |
| checklist, steps | items의 재료와 분량, steps의 순서·단계별 첨부 사진·명시된 시간의 타이머 |
| platforms, review | platforms의 게시 기록과 링크, review의 원래 검수 질문과 선택지 |
| note | memo에 저장하는 글별 메모 |

허브는 기존 메시지를 읽어 post_details에 저장하고 글 수정과 응답 때 다시 추출한다. 재료 선택과 메모는 별도로 저장한다. 앱이 보낸 글의 소속, 화면 revision, contentVersion과 재료 ID를 검사한다. 검수는 확인을 거쳐 기존 answer에 원래 메시지 ID와 선택 순번만 보낸다. 이미 종료한 질문은 결과만 표시한다. 저장된 텍스트로 승인 버튼을 만들 수 없다.

목록은 유지하고 상세의 문구만 고치는 예시다. 필드를 새로 보이려면 blocks에 text를 추가하고 screen meta로 각 글의 값을 지정한다. detail을 null로 패치하면 기존 대화 화면을 연다.

```sh
bun hub.ts screen show recipe |
  jq '{revision,detail:.screen.detail} | (.detail.blocks[] | select(.field=="items").label)="준비할 재료"' |
  bun hub.ts screen patch recipe -
```

폰 홈 화면에 올리는 위젯은 [홈 화면 위젯](widgets.md)에 따로 정리했다.

## HTML 스페이스

네이티브 카드를 벗어나는 상호작용이 필요할 때 포럼에 `kind: "html"`을 지정한다. HTML은 CSS·JS와 이미지까지 포함한 단일 UTF-8 파일로 올린다. 최대 1 MiB다. 로컬 엔진 소켓에서만 생성·교체·복원을 받는다.

```sh
cd hub
bun engine/hub.ts space create-html "인사" examples/hello.html
bun engine/hub.ts space show "$id"                  # html, htmlVersion, history, data
bun engine/hub.ts space set-html "$id" - < examples/hello.html
bun engine/hub.ts space data "$id" '{"stars":true}'
bun engine/hub.ts space data "$id"
bun engine/hub.ts space rollback "$id" 1
```

기존 스페이스에 set-html을 쓰면 방과 배치는 유지하고 네이티브 화면을 교체한다. HTML 원본 최근 20개를 저장한다. rollback은 이전 원본으로 새 버전을 만들고 데이터를 보존한다. SSE를 받으면 열려 있는 스페이스만 다시 읽는다. HTML 교체 때 스크롤 위치를 복원하며 자바스크립트 메모리는 초기화한다. 계속 둘 값은 data에 저장한다.

앱은 HTML의 첫 글자, 그림, 입력 칸이나 색칠한 상자가 화면에 나올 때까지 회색 자리표시로 덮어 둔다. 아무것도 보이지 않는 화면은 다 불러오고 2초 뒤에 덮개를 걷는다. 오래 걸리는 계산은 첫 글자를 그린 뒤에 시작하는 편이 좋다. 보낸 뒤 10초 동안 아무것도 그리지 않으면 **화면 다시 불러오기**가 나온다. 그 뒤에라도 그리면 화면이 나온다. 열린 채로 HTML을 교체하면 새 화면이 그려질 때까지 이전 화면이 남는다.

| API | 동작 |
| --- | --- |
| `await modori.getData()` | 이 스페이스에 저장한 JSON 객체의 복사본 |
| `await modori.setData({stars:true})` | JSON Merge Patch 적용 후 최신 객체 반환. null은 키 삭제, 배열은 전체 교체. 64 KiB 한도. 충돌하면 거절하고 최신 값을 다시 전달 |
| `modori.onData(callback)` | 데이터만 바뀌면 HTML을 유지하고 새 값으로 호출. 반환한 함수로 구독 해제 |
| `await modori.send("wave", {stars:true})` | 16 KiB 한도. MODORI_APP_SPACE의 action은 html, name은 wave, payload는 입력값. wake와 requiresApproval은 항상 true. 모도리는 따로 묻지 않고, CLI 설정이 확인받게 한 일만 채팅에 물음 |
| `modori.theme` | mode, dark, width, height, folded, landscape. folded는 창의 짧은 변이 700dp 미만인지로 추정. 변경 시 window에 modori-theme 이벤트 발생 |

배경·글자·보조 글자·표면·구분선·강조색은 CSS 변수 `--modori-background`, `--modori-text`, `--modori-muted`, `--modori-surface`, `--modori-line`, `--modori-accent`에 대응한다.

### 실행 경계

앱이 인증된 허브에서 파일을 내려받는다. 허브는 브라우저에서 직접 열리는 것을 막기 위해 첨부 파일과 실행 금지 CSP를 보낸다. WebView에는 허브 주소나 인증 헤더를 전달하지 않는다. 앱에 내장한 호스트 문서가 일회성 로컬 출처에서 전용 메시지 포트를 열고, HTML은 allow-scripts만 있는 별도 iframe에서 실행한다. WebView의 네트워크·파일·콘텐츠 접근과 새 창을 막고 CSP로 외부 리소스, 폼, 하위 프레임, 워커를 차단한다. 이미지·영상·폰트는 data 또는 blob을 쓴다. HTTP(S) 링크를 누르면 앱이 주소를 보여 주고 승인을 받은 뒤 외부에서 연다. Android, iOS, macOS 앱에서 열린다. iOS는 파일 선택 창을 묻는 위임이 없어서, 페이지 안에서 파일 입력의 클릭과 `showPicker()`를 막는다.

앱이 열린 방 ID와 문서 버전을 검증하여 저장·이벤트 요청을 구성한다. 허브는 HTML 코드에서 보낸 값을 신뢰하지 않는다. 상태·이벤트에 실행 권한이나 허브 인증 정보를 넣지 않는다. HTML 작성자가 해당 스페이스 data를 읽을 수 있으므로 비밀 정보는 저장하지 않는다.
