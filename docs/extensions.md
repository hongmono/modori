# 확장 만들기

비서의 작업 폴더는 기본으로 `~/.local/share/<slug>/workspace`입니다. 화면, 기억, 예약은 이 폴더의 파일로 만들며 허브를 다시 시작하지 않아도 반영됩니다. 새 채널과 명령은 설정 파일에 등록하고 허브를 다시 시작합니다.

| 만들 것 | 방법 |
|---|---|
| 표, 차트, 입력이 있는 화면 | `screens/<id>.json` |
| 정해진 시간에 하는 일 | `schedules.json` |
| 오래 기억할 내용 | `memory/<이름>.md` |
| 자유로운 HTML 화면 | 로컬 엔진 소켓의 `POST /spaces/create-html` |
| 새 채널, 슬래시 명령, 외부 프로그램 | `settings.json`의 `extensions` |

## 파일로 등록하는 화면

작업 폴더의 `screens/<id>.json`에 가상 가계부 예시(`hub/examples/ledger.json`, 스킬에서는 `examples/ledger.json`)를 `ledger.json`으로 복사하면 채널 목록에 가계부가 나타납니다. 허브 DB와 같은 폴더의 `screens/`도 읽으며 같은 ID가 있으면 이쪽을 씁니다. 예시는 화면으로 자동 등록하지 않습니다. 지원 버전의 허브에서는 추가·수정·삭제가 다음 요청부터 반영됩니다. 변경 알림은 허브의 주기적인 새로고침 때 전달됩니다.

- 파일은 1 MiB 이하의 일반 JSON 파일입니다. 파일명과 `id`는 영문·숫자·하이픈·밑줄로 최대 80자까지 동일하게 지정하고 기존 방 또는 채널과 겹치지 않게 합니다. 잘못된 파일은 건너뜁니다.
- `extensions[]`에 `screens:["ledger"]`와 `surfaces:[{"kind":"screen","id":"ledger","title":"가계부"}]`가 추가됩니다. 기존 채널 관리에서 정렬·숨김을 지원합니다.
- `GET /v1/screens/ledger`는 `id`, `title`, `root`, `components`, `data`, `next`를 반환합니다. 앱의 A2UI 1.0 카탈로그 식별자는 `https://modori.local/catalog/v1`입니다. 루트 컴포넌트 ID는 `root`이고 컴포넌트는 최대 500개입니다.
- `next`가 있으면 `GET /v1/screens/ledger?cursor=2`처럼 그 값을 전달합니다. 첫 페이지 이후에는 `data.rows`만 이어 붙입니다. 파일의 `pageSize`는 1~100이며 기본값은 50입니다.
- `POST /v1/screens/ledger/actions`에 `{"action":"add","values":{"amount":"8500"}}`을 보내면 `{"ok":true}`가 돌아옵니다. 읽기와 쓰기 모두 소유자 로그인이 필요하고 쓰기에는 `X-Modori-App: 1`도 필요합니다.

허브는 파일의 `actions`에 미리 정의한 `append`만 처리합니다. 행은 고정 문자열 또는 입력 필드로 구성합니다. `integer`는 1~15자리 양의 정수, `text`는 공백 외 문자가 있는 최대 500자 문자열입니다. 등록되지 않은 입력과 명령은 거절합니다. 저장한 행과 `space.updated` 이벤트(화면 ID)를 같은 SQLite 트랜잭션에 기록합니다. 파일을 제거해도 `screen_rows`의 기록은 유지되므로 다른 용도로는 새 ID를 씁니다.

### 컴포넌트

| 종류 | 이름과 주요 속성 |
|---|---|
| 배치 | `Column`, `Row`, `List`, `Card`, `ButtonGroup`은 `children`. `Tabs`는 `labels`와 `children` |
| 글 | `Heading`, `Text`, `Tag`, `Badge`, `Empty`는 `text`. `Divider` |
| 자료 | `Table`은 `columns`, `rows`. `KeyValue`는 `key`, `value`. `Checklist`는 `items`의 `text`, `done`. `Progress`는 `label`, 0~100의 `value` |
| 차트 | `BarChart`, `LineChart`, `PieChart`는 길이가 같은 `labels`와 `values`, 선택 항목 `unit`, `title` |
| 입력 | `TextField`, `Select`(`options`), `Toggle`, `Date`는 `label`과 `value`의 `{"path":"/필드"}`. `Button`은 `label`과 `action` |

속성에 `{"path":"/rows"}`를 쓰면 `data`의 값을 표시합니다. 파일을 다시 쓰면 화면의 자료가 바뀝니다.

## 예약된 일

`schedules.json`은 JSON 배열입니다. 허브가 시간을 확인하고 `kind: "schedule"` 이벤트로 비서에게 전달합니다. 비서는 `prompt`의 일을 하고 `room`(기본 `chat`)에 답합니다.

```json
[
  {"id":"morning","title":"아침 정리","at":"2026-01-31T07:00","repeat":"daily","prompt":"오늘 할 일을 세 줄로 정리해 줘"},
  {"id":"water","title":"물 마시기","at":"2026-01-31T09:00","everyMinutes":120,"prompt":"물 마시라고 짧게 알려 줘","enabled":false}
]
```

- `at`은 서버 컴퓨터의 현지 시간입니다. 시간대를 붙인 `2026-01-31T07:00:00+09:00`도 받습니다.
- `repeat`는 `daily`, `weekdays`, `weekly`, `monthly` 중 하나입니다. 일정 간격은 `repeat` 대신 `everyMinutes`를 씁니다. 둘 다 없으면 한 번만 실행합니다. 매달 31일은 짧은 달의 마지막 날에 실행합니다.
- 컴퓨터나 허브가 꺼져 있어 놓친 일은 다시 켜졌을 때 한 번만 실행합니다. 비서가 다른 일을 하고 있으면 끝난 뒤 실행합니다.
- `modori schedules`는 다음 실행 시각과 잘못된 항목(`problems`)을 보여 줍니다. 잘못된 항목이 있어도 나머지는 실행합니다.
- 실행한 기록은 허브 DB에 둡니다. 파일에 실행 기록을 쓰지 않습니다.

## 기억

`memory/*.md`에 주제별로 한 파일씩 둡니다. 첫 줄의 `# 제목`이 앱의 **기억 보기** 목록에 나옵니다. 앱에서 고쳐 달라고 하면 `[기억 수정] 파일명: 내용` 메시지가 옵니다. 하위 폴더와 1 MiB가 넘는 파일은 표시하지 않습니다.

## HTML 화면

macOS와 Linux에서 실행합니다. 응답의 `id`가 새 채널입니다. HTML은 한 파일, 최대 1 MiB이며 외부 네트워크를 쓸 수 없습니다.

```sh
python3 -c 'import json,sys; print(json.dumps({"title":sys.argv[1],"html":open(sys.argv[2]).read()}))' "제목" page.html |
  curl -fsS --unix-socket "$MODORI_SOCKET" -H 'Content-Type: application/json' -d @- http://localhost/spaces/create-html
```

## 설정으로 등록하는 채널과 명령

설정의 extensions 예시입니다. documents는 처음에만 생성되며, 재시작해도 사용자 편집과 보관 상태를 유지합니다. 채널과 공간은 DB에 남으므로 기존 데이터를 보관하려면 연결 해제 전에 해당 공간을 보관합니다.

```json
{
  "extensions": [{
    "id": "daily",
    "commands": ["today"],
    "channels": [{"id":"bulletin","kind":"chat","title":"{name} 소식","readOnly":true,"notify":true}],
    "spaces": ["daily-board"],
    "documents": [{"id":"daily-board","title":"오늘","screen":{"schemaVersion":1,"widgets":[]}}]
  }]
}
```

확장에 `icon`과 `speaker`를 더할 수 있습니다. 앱은 채널 ID가 아니라 이 값만 보고 그립니다.

- `icon`: 목록에 보일 아이콘입니다. `book`, `calendar`, `chat`, `checklist`, `code`, `dashboard`, `favorite`, `fitness`, `forum`, `home`, `movie`, `music`, `notifications`, `payments`, `photo`, `restaurant`, `school`, `shopping`, `travel`, `trending`, `work` 중 하나이거나, 설정 파일 기준 상대 경로의 PNG(64KB 이하)입니다.
- `speaker`: 채널에 `"transcript": true`를 준 읽기 전용 대화에서 상대방 이름으로 씁니다.

`provider`가 관리하는 포럼은 공간 문서에 다음 자료를 더해 화면을 꾸밉니다. 글과 색 역할(`link`, `done`, `danger`, `muted`)은 모두 확장이 정합니다.

- `summary`: 목록 위에 고정되는 요약 카드. `{"groups":[{"title","icon","tone","empty","rows":[{"title","value","detail"}],"detail":{"title","empty"}}],"notes":[{"text","tone"}]}`
- 글마다 `panel`: 상태 줄. `{"title","replaces":["status","date","platforms"],"rows":[{"label","status","tone","time","repeated","value","url"}]}`. `replaces`에 적은 기본 항목은 숨깁니다.
- `page`: `{"total","next","tags"}`가 있으면 앱이 검색과 태그를 보여 주고 `q`, `tag`, `offset`, `focus`로 다음 쪽을 요청합니다.

### 알림

알림은 허브에 들어 있는 확장입니다. 새 설치에서는 꺼져 있으며 앱의 채널 관리에서 켭니다. 켜면 사이드바의 작업 아래에 **알림** 줄이 생깁니다. `alerts` 방에 보낸 글은 꺼져 있어도 저장되고, 다시 켜면 보입니다.

기본은 푸시 없이 모아 두기만 합니다. 폰과 맥에도 알리려면 `extensions`에 직접 등록하고 채널에 `"notify":true`를 줍니다. 이때도 확장을 끄면 푸시하지 않습니다. 직접 등록한 확장은 `enabled`를 적지 않으면 켜진 상태로 시작합니다.

```json
{"id":"alerts","name":"알림","channels":[{"id":"alerts","title":"알림","kind":"chat","readOnly":true,"notify":true}],"surfaces":[{"kind":"alerts","id":"alerts"}]}
```

### 명령과 전달

`/today` 메시지는 기존 message 이벤트에 command와 extensionId를 더해 엔진으로 전달합니다. 명령 문자열을 셸에서 실행하지 않습니다. notify 채널은 전화 전달 큐에 들어갑니다. `GET /v1/profile`과 `GET /v1/capabilities`가 현재 비서 ID와 표시 정보, 등록된 확장과 활성 여부를 제공합니다. `/v1/commands`는 앱에서 사용할 명령, `/v1/engine`은 엔진 표시 정보입니다.

`settings.json`은 허브 데이터 폴더에 있습니다. 기존 `owner`, `port`, `profile`, `engine`을 유지하고 `extensions`만 고칩니다. `provider`에 로컬 프로그램을 하나 등록하면 표준 입출력으로 JSON을 한 줄씩 주고받습니다. 프로그램은 허브 사용자 권한으로 실행되므로 믿을 수 있는 것만 등록합니다.
