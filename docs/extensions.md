# 확장 만들기

비서의 작업 폴더는 기본으로 `~/.<slug>/workspace`입니다. 화면, 채널, 명령, 글, 프로그램, 기억, 예약을 모두 이 폴더의 파일로 만듭니다. 허브를 다시 시작하지 않아도 몇 초 안에 반영됩니다. 채팅에서 비서에게 부탁하면 비서가 이 파일들을 씁니다.

| 만들 것 | 방법 |
|---|---|
| 표, 차트, 입력, 할 일 같은 화면 | `screens/<id>.json` |
| 메뉴 아래 설정 옆의 버튼 | `buttons.json` |
| 새 채널, 슬래시 명령 | `extensions/<id>.json` |
| 검색과 태그, 글마다 상태가 있는 목록 | `extensions/<id>.json`의 `forum` 채널과 `posts/<채널>/<글>.json` |
| 비서가 대화하면서 쓰는 도구(메일 읽기, 메시지 보내기, 조명 켜기) | `extensions/<id>.json`의 `tools`와 `programs/<id>/` |
| 비서가 아닌 다른 AI가 답하는 채널 | `extensions/<id>.json`의 채널에 `ai` |
| 감시기처럼 계속 도는 프로그램 | `extensions/<id>.json`의 `program`과 `programs/<id>/` |
| 정해진 시간에 하는 일 | `schedules.json` |
| 작업 목록, 맡긴 일, AI 사용량, 오늘 일정과 놓친 알림 | `data/tasks.json`, `data/handoffs.json`, `data/usage.json`, `data/today.json` |
| 오래 기억할 내용 | `memory/<이름>.md` |
| 자유로운 HTML 화면 | 로컬 엔진 소켓의 `POST /spaces/create-html` |
| 허브 이벤트를 받아 바로 반응하는 프로그램 | 로컬 엔진 소켓의 `GET /stream?since=latest`(SSE, 예: `space.updated`)와 `GET /events?since=<id>` |
| 허브 주인이 직접 관리하는 확장과 `provider` | `settings.json`의 `extensions` |

`modori extensions`는 이 파일들을 검사해 등록된 확장과 잘못된 곳(`problems`)을 보여 줍니다. 잘못된 파일은 쓰지 않고 마지막으로 맞았던 내용을 유지하며, 비서가 방금 만든 파일이 잘못되면 답장 아래에 표시합니다.

## 파일로 등록하는 확장

`extensions/<id>.json` 한 파일이 확장 하나입니다. 파일 이름이 `id`입니다(영문·숫자·`-`·`_`, 64자). 모르는 필드가 있으면 받지 않습니다.

```json
{
  "name": "영어 공부",
  "description": "영어로 대화하고 고쳐 줘요",
  "icon": "school",
  "enabled": true,
  "channels": [{"id":"english","title":"영어 공부","kind":"chat","instructions":"영어 선생님처럼 쉬운 영어로 답하고, 틀린 문장은 한국어로 짧게 고쳐 준다."}],
  "commands": [{"name":"정리","description":"오늘 대화를 세 줄로 정리","prompt":"이 방의 오늘 대화를 세 줄로 정리한다."}]
}
```

- `channels[]`: `id`, `title`, `kind`(`chat` 또는 `forum`, 기본 `chat`), `instructions`(이 채널에서 비서가 따를 말, 8000자), `input`(`false`면 입력창이 없음. 버튼과 질문은 그대로 눌림), `readOnly`(버튼도 없음), `notify`(비서가 쓴 글을 폰에도 알림), `transcript`(다른 프로그램과 나눈 대화), `fixed`(앱에서 이름을 바꿀 수 없음). `title`의 `{name}`은 비서 이름으로 바뀝니다. 이미 다른 대화가 쓰는 id는 `"replaces": true`일 때만 쓸 수 있습니다.
- 채널에 무엇이 보일지는 채널마다 정합니다. 말을 주고받을 채널에만 입력창을 두고, 알림이나 기록을 보는 채널은 `"input": false`로 씁니다. 화면을 통째로 그리려면 `"kind":"page"`나 `screens/<id>.json`을 씁니다. 작업 목록의 입력창은 `"surfaces":[{"kind":"tasks","id":"tasks","input":false}]`로 없앱니다. 답을 기다리는 작업에는 답할 자리가 남습니다.
- `ai`: 이 채널에서 답할 AI입니다. `"codex"`처럼 이름만 쓰거나 `{"program":"codex","model":"…","effort":"high","folder":"~/project"}`로 씁니다. 이름은 `claude`, `codex`, `agy`, `omo`, `pi`입니다. 그 AI는 비서 역할과 기억 없이 그 컴퓨터의 CLI 설정과 권한으로 일하고, `folder`가 없으면 작업 폴더에서 일합니다. `chat` 채널에만 쓸 수 있습니다.
- `"kind":"page"`와 `"page":"pages/문서.html"`을 쓰면 작업 폴더의 HTML 한 파일이 채널 화면이 됩니다. 파일을 다시 쓰면 화면이 바뀌고, 링크를 누르면 바로 열 주소를 확인합니다.
- `commands[]`: 이름만 쓰거나 `{"name","description","prompt"}`를 씁니다. 한글 이름도 되며 공백 없이 30자까지입니다. `/이름 내용`을 보내면 비서가 `prompt`대로 합니다. 명령 문자열을 셸에서 실행하지 않습니다.
- `icon`: 아래 [아이콘](#아이콘과-이름) 목록의 이름이거나 `extensions/` 기준 PNG 경로(64KB 이하)입니다. `speaker`는 `transcript` 채널에서 상대방 이름입니다.
- `enabled`: `false`로 쓰면 꺼집니다. 앱의 스위치와 파일 중 나중에 바꾼 쪽이 적용됩니다.
- 파일을 지우면 채널, 명령, 프로그램이 사라집니다. 저장한 비밀 값도 지웁니다. 대화는 DB에 남고 같은 id로 다시 만들면 돌아옵니다.
- `chat`, `approvals`, `sessions`, `t3`는 앱이 쓰는 이름이라 쓸 수 없습니다. `library`, `watchers`, `spaces`는 `"replaces": true`이고 채널이 없을 때만 씁니다.
- 알림 채널은 새 설치에서 꺼져 있습니다. `extensions/alerts.json`에 `{"name":"알림"}`만 써도 켜집니다. 폰에도 알리려면 `"channels":[{"id":"alerts","title":"알림","readOnly":true,"notify":true}]`를 더합니다.
- `provider`가 있는 설치에서도 `extensions/`를 함께 읽습니다. 이름이 겹치면 아래 규칙을 따릅니다.

### 이미 있는 것을 이어받기

같은 id를 쓰는 확장이나 대화가 이미 있으면 파일은 쓰이지 않고 `problems`에 이유가 나옵니다. 파일에 `"replaces": true`를 쓰면 이어받습니다.

- `settings.json`이나 `provider`의 확장, 이미 있는 대화보다 파일이 우선합니다. 채널의 메시지, 앱에서 정한 이름과 순서, 켜짐과 꺼짐은 그대로입니다. 확장 하나씩 옮길 수 있습니다.
- 파일 두 개가 같은 id나 채널 id를 쓰면 이름 순서로 먼저 온 파일만 쓰입니다.
- 글 파일의 이름이 이미 있는 글의 id와 같으면 그 글을 이어받습니다. 글 안의 대화와 내 메모가 남고, 체크 표시는 글자가 같은 줄에 남습니다. 파일의 `image`, `video`에는 `attachment:<첨부 id>`를 쓸 수 있습니다.
- 파일을 지우면 채널의 화면과 글의 값이 이어받기 전으로 돌아갑니다. 그동안 나눈 대화와 체크, 메모는 남습니다.

### 글 목록(forum)

채널에 `"kind":"forum"`을 주고 글을 `posts/<채널 id>/<글>.json`으로 씁니다. 예시는 `hub/examples/`의 `board.json`, `post.json`, `summary.json`입니다.

채널에 더 쓸 수 있는 값:

- `view`: `grid`, `list`, `timeline`. `sort`: `activity`(새 글 먼저), `title`, `date`(오래된 날짜 먼저), `dateDesc`.
- `fields`: 목록 카드에 보일 글의 `fields` 이름(6개까지). `summary`는 본문 첫 줄, `date`는 글의 날짜입니다.
- `labels`: 글 화면의 제목. `items`(체크 목록), `steps`(순서), `links`(링크), `memo`(내 메모)와, 글의 `fields` 이름을 씁니다. 예 `{"items":"재료","steps":"조리 순서","length":"영상 길이"}`. 적은 `fields`가 글 화면에도 나옵니다.
- `search`: 제목·본문·목록 검색과 태그 거르기. 기본은 켜짐이며 `false`면 태그 거르기만 남습니다.
- `layout`: 화면을 직접 정할 때 쓰는 [공간 문서](modori-hub.md). `view`, `sort`, `fields`, `labels`를 대신합니다.

글 파일의 값(모두 선택, `title`만 필수):

| 값 | 내용 |
|---|---|
| `title`, `tags`, `date`, `text` | 제목(100자), 태그(12개), 날짜(`2026-01-31`), 본문 |
| `image`, `video` | 작업 폴더 기준 파일 경로. 100MB까지 |
| `fields` | 카드와 글 화면에 쓰는 짧은 값. 이름은 영문으로 시작 |
| `items` | 체크할 수 있는 목록. 글자이거나 `{"text","group"}` |
| `steps` | 순서. 글자이거나 `{"text","seconds","image"}`. `seconds`가 있으면 타이머가 생김 |
| `links` | `https://` 주소 |
| `status` | 글마다 보이는 상태 줄. `{"title","replaces","rows":[{"label","status","tone","time","value","url"}]}`. `replaces`에는 상태 줄이 대신하는 기본 항목(`status`, `date`, `platforms`)을 씁니다 |
| `platforms` | 올린 곳. `[{"name","status","url"}]`. 화면을 `layout`으로 정하고 `platforms` 칸을 두었을 때 보임 |

`posts/<채널>/_summary.json`은 목록 위에 고정되는 요약입니다. `{"title","groups":[{"title","icon","tone","empty","rows":[{"title","value","detail"}]}],"notes":[{"text","tone"}]}`이고 `groups`는 4개까지입니다. `tone`은 `link`, `done`, `danger`, `muted` 중 하나입니다.

`posts/<채널>/_sections.json`은 목록 아래에 붙는 글 묶음의 배열입니다. 예 `[{"type":"section","id":"past","label":"지난 일정","collapsed":true,"children":[{"type":"text","id":"a","label":"첫 영상","detail":"게시 완료"}]}]`. 누를 수 있는 항목은 넣지 못합니다.

사용자가 누른 체크와 내 메모는 허브가 보관하고 파일을 다시 써도 남습니다. 글 안에서 나눈 대화도 남습니다. 글 파일을 지우면 목록에서 빠집니다.

### 프로그램

`programs/<확장 id>/`에 코드를 두고 확장에 `program`을 씁니다. 예시는 `hub/examples/watcher.json`과 `watcher.py`입니다.

| 값 | 내용 |
|---|---|
| `run` | 실행할 명령의 배열. 예 `["python3","main.py"]`. 셸을 거치지 않고 코드 폴더에서 실행 |
| `every` | 몇 분마다 한 번 실행할지(1~10080). 없으면 계속 켜 둠 |
| `deliver` | `assistant`(기본): 비서를 깨워 `prompt`대로 처리. `post`: 출력한 글을 그대로 `room`에 게시. `talk`: `transcript` 채널의 상대방. `none`: 파일만 갱신 |
| `room` | 받을 채널. 기본은 확장의 첫 채널, 없으면 `chat` |
| `prompt` | 비서가 출력을 받아 할 일 |
| `gather` | 몇 분에 한 번만 전달할지(0~1440). `0`이면 바로. 기본은 비서 1분, 게시 3초 |
| `limit` | 비서를 한 시간에 몇 번까지 깨울지(1~1000). 기본 30 |
| `secrets` | 필요한 비밀 값 `[{"name":"token","label":"서비스 토큰"}]` |
| `enabled` | 이 프로그램만 끄려면 `false` |
| `listed` | `false`면 `modori watchers`의 목록에 보이지 않음 |
| `live` | `"tasks"`면 사용자가 작업 화면을 볼 때 표준 입력으로 `{"view":"tasks"}` 한 줄을 받음 |

프로그램이 여럿이면 `program` 대신 `programs` 배열을 쓰고 항목마다 `id`와 `name`을 더합니다.

- 표준 출력 한 줄이 소식 하나입니다. 글자 그대로이거나 JSON 객체이며 40KB까지입니다. `post`와 `talk`은 JSON의 `text`를 씁니다.
- `talk`에서는 비서의 답이 표준 입력에 `{"text":"..."}` 한 줄로 들어옵니다.
- 문제가 생기면 `{"error":"이유"}` 한 줄을, 풀리면 `{"error":null}`을 출력합니다. `modori watchers`에 이유가 보이고 비서를 깨우지 않습니다.
- 비서를 깨우는 것은 기본으로 한 시간에 30번까지이고, 비서가 앞의 소식을 처리하는 동안에는 모아 둡니다. 50줄이나 16KB가 넘으면 오래된 줄부터 버리고 개수를 알려 줍니다.
- 환경 변수 `MODORI_WORKSPACE`, `MODORI_DATA`(작업 폴더의 `data/`), `MODORI_SECRETS`(비밀 값 JSON 파일)를 받습니다. 허브의 설정, 소켓, 토큰은 넘기지 않습니다.
- 비밀 값은 앱이 비공개 입력 칸으로 묻고 소유자만 읽는(0600) 파일에 저장합니다. 대화와 비서에게는 넘기지 않으며, 출력과 기록에서는 가립니다. 값이 만료되면 프로그램이 `{"secrets":"expired"}`를 출력해 다시 묻게 합니다.
- 계속 켜 두는 프로그램이 끝나면 5초, 30초, 2분 뒤에 다시 켭니다. 네 번째에도 끝나면 멈추고 채팅에 이유를 알립니다. `every` 프로그램은 세 번 이어서 실패하면 멈춥니다. 한 번 실행은 10분까지입니다. 멈춘 프로그램은 코드나 설정을 고치거나 `modori watchers ID on`으로 다시 켜야 돕니다.
- 코드 파일을 고치면 다시 시작합니다. 프로그램이 쓰는 자료는 `MODORI_DATA`에 둡니다.
- 출력, 오류, 시작과 끝은 작업 폴더의 `logs/<id>.log`에 남습니다.
- `modori watchers`는 프로그램의 상태를 보여 줍니다. `modori watchers ID on`, `off`, `run`은 켜고, 끄고, 한 번 실행합니다. 이렇게 켜고 끈 것은 파일의 `enabled`보다 우선합니다. 앱에는 목록이 없으므로 사용자가 물으면 비서가 이 명령으로 답합니다. 꺼 둔 프로그램을 한 번 실행하면 환경 변수 `MODORI_RUN_ONCE=1`을 받고, 계속 도는 프로그램은 30초 뒤에 멈춥니다. 확장을 끄거나 삭제하면 프로그램과 그 프로그램이 시작한 것도 함께 멈춥니다.

### 비서의 도구

[비서 역할](modori-hub.md#비서-역할)을 켠 비서는 명령을 실행하거나 웹을 보지 못합니다. 확장이 `tools`로 도구를 주면 몇 초 안에 그 도구를 씁니다. 앱이나 허브를 업데이트할 필요가 없습니다. 예시는 `hub/examples/tool.json`과 `tool.py`입니다.

```json
{
  "name": "팀 게시판",
  "assistant": "사용자가 공지라고 하면 이것이다. 글을 올릴 때는 존댓말로 쓴다.",
  "tools": [
    {"name":"recent","description":"The newest posts, newest first.","input":{"count":{"type":"integer"}},"run":["python3","tool.py","recent"]},
    {"name":"write","title":"글 올리기","description":"Writes a post that the whole team sees.","confirm":"올리기",
      "input":{"text":{"type":"string","title":"내용"}},"required":["text"],"run":["python3","tool.py","write"]}
  ]
}
```

| 값 | 내용 |
|---|---|
| `name` | 도구 이름. 비서에게는 `<확장 id>_<name>`으로 보입니다. 합쳐서 48자까지 |
| `description` | 언제 쓰고 무엇이 돌아오는지(1000자). 비서는 이것을 보고 고릅니다 |
| `input` | 값마다 `type`(`string`, `number`, `integer`, `boolean`, `array`)과 `description`. `enum`을 쓰면 그중 하나만 받습니다. `title`은 확인 화면에 쓸 이름 |
| `required` | 꼭 있어야 하는 값의 이름 |
| `run` | 실행할 명령의 배열. `programs/<확장 id>/`에서 셸 없이 실행 |
| `confirm` | 버튼에 쓸 말(20자). 있으면 사용자가 모든 값을 보고 이 버튼을 눌러야 실행합니다. `title`은 그 위의 제목 |
| `outside` | 결과에 남이 쓴 글이 섞일 수 있는지. 기본 `true` |
| `anytime` | `true`면 밖에서 온 글을 처리하는 동안에도 버튼 없이 부를 수 있습니다. 기본 `false` |
| `seconds` | 최대 실행 시간(1~600). 기본 60 |
| `secrets` | [프로그램](#프로그램)과 같음. 한 확장의 도구와 같은 id의 프로그램은 비밀 값을 함께 씁니다 |

- 확장의 `assistant`는 이 확장을 비서가 어떻게 쓸지 적는 글입니다(4000자). `tools`가 없어도 쓸 수 있습니다.
- 도구는 한 번에 도구 하나를 실행합니다. 값은 표준 입력에 JSON 한 줄로 들어오고, 출력(48KB까지)이 비서에게 돌아갑니다. 0이 아닌 코드로 끝나면 실패이고 표준 오류의 글이 이유로 전달됩니다.
- **이 컴퓨터 밖으로 보내거나 사거나 지우는 도구에는 반드시 `confirm`을 쓰세요.** 비서가 부르면 채팅에 값과 버튼이 보이고, 누르기 전에는 아무것도 실행되지 않습니다. 하루가 지나면 버튼을 눌러도 실행하지 않습니다. 실행은 한 번만 하고, 도중에 허브가 꺼지면 다시 하지 않고 알려 줍니다.
- 밖에서 온 글(프로그램 소식, 다른 사람의 메시지)을 처리하는 동안 비서는 `confirm`이나 `anytime`이 있는 도구만 부를 수 있습니다. 그 밖의 도구는 사용자가 말했을 때와 예약된 일에서 씁니다. `anytime`은 알림을 읽음으로 바꾸는 것처럼, 나쁜 글이 시켜도 문제가 없는 도구에만 쓰세요.
- `outside`가 `true`인 도구를 쓴 뒤에는 같은 답변 안에서 새 기억이 확인을 기다리는 짐작으로 저장되고, 일 맡기기와 예약은 버튼으로 확인을 받습니다.

### 작업 목록과 AI 사용량

앱에 들어 있는 화면을 파일로 채웁니다. 비서나 `"deliver":"none"` 프로그램이 파일을 갱신합니다.

- 작업: `extensions/tasks.json`에 `{"name":"작업","surfaces":[{"kind":"tasks","id":"tasks"}]}`, `data/tasks.json`에 `{"tasks":[{"id":"a","title":"보고서","state":"active","needsInput":false,"link":null,"updatedAt":"2026-01-31T09:00:00+09:00","checks":[{"what":"초안","done":true}],"activity":[{"at":"2026-01-31T09:00:00+09:00","text":"초안 완료"}]}]}`. `state`는 `active`, `later`, `done`입니다. 앱은 끝난 작업을 `updatedAt`부터 24시간 동안 보여 줍니다. 다른 AI나 프로그램이 하고 있는 일은 같은 파일의 `sessions`에 `[{"id":"s1","title":"문서 정리","state":"working","progress":"초안 작성 중","steps":["자료 확인"],"startedAt":"…","updatedAt":"…"}]`로 씁니다. 아래 '맡긴 일'을 보세요.
- AI 사용량: `extensions/usage.json`에 `{"name":"AI 사용량"}`, `data/usage.json`에 `{"providers":[{"id":"claude","at":"2026-01-31T09:00:00+09:00","week":{"remaining":62,"resetsAt":"2026-02-02T09:00:00+09:00"}},{"id":"codex","five":{"remaining":80}}]}`. `id`는 `claude`, `codex`, `agy`이고 `remaining`은 남은 퍼센트입니다. 크레딧은 항목에 `"credits":[{"kind":"balance","amount":12.5,"unit":"USD","expiresAt":null}]`을 더하고, `kind`는 `balance`, `promo`, `extra`입니다. `at`을 생략하면 파일을 고친 시각을 씁니다. 앱은 30분이 지난 값을 "알 수 없음"이나 지난 기준으로 표시하고, 서랍 아래의 **AI 남은 사용량** 버튼으로 엽니다.
- 오늘 할 일과 놓친 알림: `data/today.json`에 `{"events":[{"title":"회의","at":"2026-01-31T14:00:00+09:00","end":"2026-01-31T15:00:00+09:00","place":"3층","link":"https://…"}],"notices":[{"title":"답장이 필요한 메일","text":"한 줄 내용","source":"메일","at":"2026-01-31T09:00:00+09:00","link":"https://…"}]}`. 일정은 `title`과 `at`, 알림은 `title`, `source`, `at`이 꼭 있어야 하고 하루 종일인 일정은 `"allDay":true`를 씁니다. 앱은 맡긴 일 패널에 가까운 일정 3개와 새 알림 5개를 보여 줍니다. 끝난 일정과 이틀 지난 알림은 저절로 빠지고, 파일이 없거나 비면 그 칸이 보이지 않습니다. 볼 필요가 있는 알림만 비서가 골라 넣으세요. 채팅에는 아무것도 보내지 않습니다.
- 다른 곳에서 도는 예약: `data/schedules.json`에 `{"items":[{"title":"백업","at":"2026-01-31T04:00:00+09:00","kind":"agent","source":"매일","note":"success","intervalSeconds":600}]}`을 쓰면 `GET /v1/schedules`에 함께 나옵니다. 보여 주기만 하고 실행하지 않습니다. `kind`는 `agent`, `post`, `reminder`입니다. 지난 항목은 빠지고 `intervalSeconds`가 있으면 다음 시각으로 넘어갑니다.
- 비서 프로그램 자체의 명령: `data/commands.json`에 `{"commands":[{"group":"세션","command":"/compact","label":"대화 정리","action":"terminal"}]}`. `action`은 `compose`(입력 칸에 넣기)나 `terminal`입니다. `compose`에서 `group`이 `스킬`이면 `insert`와 관계없이 `/이름` 그대로 넣고, 그 밖에는 `insert` 문구를 넣습니다. 서버가 직접 실행하는 AI를 쓰는 동안 이 파일의 `terminal` 명령(`/model`, `/thinking`, `/compact` 등)은 보이지 않고, 모델·생각 수준은 그 AI의 것이 나옵니다.

### 맡긴 일

비서가 다른 AI, 프로그램이나 사람에게 맡긴 일은 채팅 입력칸 위의 한 줄과 작업 화면에 보입니다. `extensions/tasks.json`이 있어야 보이고, 두 파일 중 하나만 있어도 됩니다.

작업 화면 아래 칸에 쓴 글은 기본 대화의 메시지로 비서에게 옵니다. 앞에 `[작업 추가]`가 있으면 새 작업을 만들어 달라는 뜻이고, `[작업에 답하기]`면 그 줄에 작업 제목이, 다음 줄에 `작업 id`가 있습니다. 작업 파일을 고치는 일은 비서가 합니다.

- `data/handoffs.json`은 비서가 적습니다. `{"handoffs":[{"id":"s1","title":"문서 정리","source":"글 도우미","state":"waiting","waitingOn":"검토","origin":"m_12","updatedAt":"…"}]}`
- `data/tasks.json`의 `sessions`는 도구를 읽는 프로그램이 적습니다. `[{"id":"s1","title":"문서 정리","source":"글 도우미","state":"working","progress":"초안 작성 중","progressAt":"…","steps":["자료 확인"],"startedAt":"…","updatedAt":"…","link":"https://…"}]`
- 두 파일에 같은 `id`가 있으면 한 줄로 합칩니다. 제목, 상태와 진행은 프로그램이 읽은 것을 쓰고 `source`, `waitingOn`, `origin`은 비서가 적은 것으로 채웁니다. 비서가 적지 않은 일도 프로그램이 읽었으면 보입니다.
- `state`는 `working`(하는 중), `needs_input`(주인의 답이 필요함), `waiting`(다른 일이나 사람을 기다림), `stopped`(실패하거나 멈춤), `done`(끝남)입니다. `needs_input`과 `stopped`가 되면 맡긴 일 목록과 점(배지)에 보입니다. 채팅 메시지나 휴대폰 알림은 보내지 않습니다.
- `source`는 맡긴 곳 이름(40자), `waitingOn`은 기다리는 것(80자)입니다. 앱은 도구 이름을 모르니 보여 줄 말 그대로 적습니다. `link`는 `https` 주소만 열립니다.
- `origin`은 일을 시킨 메시지의 ID입니다. 있으면 상세 화면에서 그 메시지로 갈 수 있습니다.
- 프로그램이 읽은 일은 2분, 비서가 하는 중이라고 적은 일은 1시간, 기다리는 일은 하루 동안 새 소식이 없으면 "확인 못 함"으로 바뀝니다. 읽는 프로그램이 더 드물게 쓰면 `data/tasks.json`에 `"staleMinutes":10`처럼 적습니다(2~1440).
- (임시, 형식은 검토 중) 일을 맡은 쪽은 `"assignee":"helper"`처럼 짧은 ID로, 보여 줄 이름은 `"assigneeName":"도우미"`로 적습니다(각 40자). 앱은 `assigneeName`이 있으면 그것을, 없으면 `assignee`를 적은 그대로 보여 줍니다. 둘 다 없으면 아무것도 붙이지 않습니다. `source`(맡긴 곳)와는 다른 칸이고, 같은 말이면 한 번만 나옵니다. 두 파일 어디에 적어도 되며 프로그램이 적지 않으면 비서가 적은 것으로 채웁니다. 없으면 지금처럼 보입니다. 링크가 없는 줄은 상세 화면만 열고 다른 곳으로 가지 않습니다.
- 한 세션에서도 일을 여러 번 시킬 수 있습니다. 앱이 보여 주는 시간은 세션 전체가 아니라 이번 일(마지막 지시부터 끝날 때까지)의 시간입니다. 이번 일이 시작된 시각을 `"turnStartedAt":"…"`로 적으세요. 없으면 허브가 상태가 쉬다가 `working`이나 `waiting`으로 바뀐 때를 대신 씁니다. 그것도 모르면 마지막 소식이 언제였는지만 보여 줍니다.
- `id`가 `omo:`로 시작하는 줄은 비서가 뒤에서 직접 돌리는 도우미입니다. 다른 일과 똑같이 맡긴 일 목록에 보입니다.
- 진행을 마지막으로 확인한 시각은 `progressAt`이고, 없으면 파일의 시각을 씁니다. 읽지 못한 곳은 `"disconnected":["책상 컴퓨터"]`처럼 보여 줄 이름으로 적습니다.
- `"live":"tasks"` 프로그램에는 작업 화면을 열 때와, 끝나지 않은 일이 있는 동안 1분마다 허브가 `{"view":"tasks"}`를 보냅니다. 받으면 내용이 같아도 파일을 새로 씁니다. 허브는 새 파일을 3초까지 기다리고, 그 안에 써지지 않으면 있는 파일로 답합니다.

## 파일로 등록하는 화면

작업 폴더의 `screens/<id>.json`에 가상 가계부 예시(`hub/examples/ledger.json`, 스킬에서는 `examples/ledger.json`)를 `ledger.json`으로 복사하면 채널 목록에 가계부가 나타납니다. 허브 DB와 같은 폴더의 `screens/`도 읽으며 같은 ID가 있으면 이쪽을 씁니다. 예시는 화면으로 자동 등록하지 않습니다. 지원 버전의 허브에서는 추가·수정·삭제가 다음 요청부터 반영됩니다. 변경 알림은 허브의 주기적인 새로고침 때 전달됩니다.

- 파일은 1 MiB 이하의 일반 JSON 파일입니다. 파일명과 `id`는 영문·숫자·하이픈·밑줄로 최대 80자까지 동일하게 지정하고 기존 방 또는 채널과 겹치지 않게 합니다. 잘못된 파일은 건너뛰고 `modori extensions`의 `problems`에 이유가 나옵니다.
- `extensions[]`에 `screens:["ledger"]`와 `surfaces:[{"kind":"screen","id":"ledger","title":"가계부"}]`가 추가됩니다. 다른 채널과 똑같이 꾸미고, 순서를 바꾸고, 끄고, 삭제할 수 있습니다.
- `GET /v1/screens/ledger`는 `id`, `title`, `root`, `components`, `data`, `next`를 반환합니다. 앱의 A2UI 1.0 카탈로그 식별자는 `https://modori.local/catalog/v1`입니다. 루트 컴포넌트 ID는 `root`이고 컴포넌트는 최대 500개입니다.
- `next`가 있으면 `GET /v1/screens/ledger?cursor=2`처럼 그 값을 전달합니다. 첫 페이지 이후에는 `data.rows`만 이어 붙입니다. 파일의 `pageSize`는 1~100이며 기본값은 50입니다.
- `POST /v1/screens/ledger/actions`에 `{"action":"add","values":{"amount":"8500"}}`을 보내면 `{"ok":true}`가 돌아옵니다. 읽기와 쓰기 모두 소유자 로그인이 필요하고 쓰기에는 `X-Modori-App: 1`도 필요합니다.

### 메뉴 아래의 버튼

`buttons.json`은 메뉴 아래 설정 버튼 옆에 놓을 것을 순서대로 적은 배열입니다. 다섯 개까지 쓰고, 파일이 없으면 설정만 보입니다. 버튼은 모두 대화 위에 창으로 열립니다.

```json
["usage", {"id": "ledger", "icon": "payments"}]
```

- `hub`(허브 상태), `usage`(AI 남은 사용량), `plans`(약속과 할 일), `knowledge`(나에 대해 아는 것)는 앱에 있는 화면입니다. 보여 줄 것이 아직 없으면 버튼도 나오지 않습니다.
- 그 밖에는 `screens/`에 있는 화면의 `id`를 씁니다. 이름은 화면의 `title`이고, 버튼이 있는 화면은 채널 목록에 나오지 않습니다. `icon`은 채널의 `icon`과 같은 이름을 씁니다.
- 채널, 글 목록, HTML 문서는 버튼으로 둘 수 없습니다.
- `GET /v1/capabilities`의 `buttons`로 앱에 전달됩니다. 예전 앱은 이 값을 무시하고 화면을 채널 목록에 보여 줍니다.

허브는 파일의 `actions`에 미리 정의한 동작만 처리합니다.

| 동작 | 하는 일 |
|---|---|
| `{"type":"append","row":["기록",{"field":"amount","type":"integer"}]}` | 표에 줄 추가. `row`를 객체로 쓰면 이름이 있는 줄이 되고 `id`가 붙음 |
| `{"type":"update","set":{"done":{"field":"done","type":"boolean"}}}` | 보낸 `id`의 줄을 고침 |
| `{"type":"delete"}` | 보낸 `id`의 줄을 지움 |
| `{"type":"ask","prompt":"답을 채점한다"}` | 보낸 값을 비서에게 넘김. 답은 기본 채팅에 옴 |

`update`에서는 두 가지를 더 쓸 수 있습니다.

- `{"add":1}`은 그 줄의 숫자를 올립니다. 빼려면 `{"add":-1,"min":0}`처럼 씁니다. `min`과 `max`는 선택입니다.
- `{"text":"오늘 {count}잔 / 8잔"}`은 바뀐 줄의 값을 `{이름}` 자리에 넣어 글자를 만듭니다.

누를 때마다 세는 화면은 `hub/examples/counter.json`이 완성된 예시입니다. 세는 값도 `rows`의 한 줄에 두고 그 줄의 `id`를 보냅니다. 날마다 0으로 되돌리려면 자정에 `data/<화면 id>.json`의 그 줄을 고치는 프로그램을 둡니다.

버튼의 `context`에는 동작이 쓰는 입력 필드와, `update`·`delete`면 `id`를 **정확히** 넣습니다. 모자라거나 남으면 허브가 누름을 거절하고 `modori extensions`의 `problems`에 어느 값인지 나옵니다.

칸은 고정값(글자, 숫자, 참/거짓)이나 입력 필드입니다. `integer`는 1~15자리 양의 정수, `number`는 숫자, `boolean`은 참/거짓, `text`는 공백 외 문자가 있는 최대 500자 문자열입니다. 등록되지 않은 입력과 명령은 거절합니다.

앱에서 바꾼 줄은 작업 폴더의 `data/<화면 id>.json`에 `{"rows":[...]}`로 저장합니다. 비서와 프로그램이 이 파일을 읽고 고칠 수 있고, 여기에 쓴 값은 화면 파일의 `data`보다 우선합니다. 화면 파일은 바뀌지 않습니다. 허브 DB와 같은 폴더의 `screens/`에 둔 화면은 `append`만 되며 줄을 DB에 저장합니다. 화면 파일을 제거해도 줄은 남으므로 다른 용도로는 새 ID를 씁니다.

줄마다 버튼이나 스위치를 두려면 `children`에 배열 대신 `{"componentId":"item","path":"/rows"}`를 씁니다. 그 안에서는 `{"path":"text"}`처럼 앞에 `/`가 없는 경로가 그 줄의 값입니다. `hub/examples/todo.json`이 완성된 예시입니다.

### 컴포넌트

| 종류 | 이름과 주요 속성 |
|---|---|
| 배치 | `Column`, `Row`, `List`, `Card`, `ButtonGroup`은 `children`. `Tabs`는 `labels`와 `children` |
| 글 | `Heading`, `Text`, `Tag`, `Badge`, `Empty`는 `text`. `Divider` |
| 자료 | `Table`은 `columns`, `rows`. `KeyValue`는 `key`, `value`. `Checklist`는 `items`의 `text`, `done`. `Progress`는 `label`, 0~100의 `value` |
| 차트 | `BarChart`, `LineChart`, `PieChart`는 길이가 같은 `labels`와 `values`, 선택 항목 `unit`, `title` |
| 구조도 | `Diagram`은 [구조도 블록](blocks.md)과 같은 `nodes`, `edges`, 선택 항목 `title`. 0.2.30 이상의 앱이 필요하며, 이전 앱에서는 이 화면이 열리지 않습니다 |
| 입력 | `TextField`, `Select`(`options`), `ChoicePicker`(`options`의 `label`, `value`), `Toggle`, `Date`는 `label`과 `value`의 `{"path":"/필드"}`. `Button`은 `label`과 `action` |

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
- 비서 역할을 켰으면 비서가 말을 듣고 이 파일의 항목을 만들고 고칩니다. 다른 항목은 그대로 둡니다.

## 기억

`memory/*.md`에 주제별로 한 파일씩 둡니다. 첫 줄의 `# 제목`이 `GET /v1/memories`의 제목입니다. 0.3.2까지의 앱에서 고쳐 달라고 하면 `[기억 수정] 파일명: 내용` 메시지가 옵니다. 하위 폴더와 1 MiB가 넘는 파일은 표시하지 않습니다. 다른 곳에 둔 기억은 `settings.json`의 `memories`에 파일이나 폴더의 전체 경로를 배열로 적으면 함께 보입니다. 읽기만 합니다.

## HTML 화면

응답의 `id`가 새 채널입니다. HTML은 한 파일, 최대 1 MiB이며 외부 네트워크를 쓸 수 없습니다.

```sh
python3 -c 'import json,sys; print(json.dumps({"title":sys.argv[1],"html":open(sys.argv[2]).read()}))' "제목" page.html |
  curl -fsS --unix-socket "$MODORI_SOCKET" -H 'Content-Type: application/json' -d @- http://localhost/spaces/create-html
```

## 설정으로 등록하는 채널과 명령

새 채널과 명령은 위의 `extensions/<id>.json`을 쓰면 됩니다. `settings.json`은 `provider`를 쓰거나 비서가 바꾸지 못하게 할 확장을 등록할 때 씁니다. 바꾼 뒤 허브를 다시 시작합니다. 설정의 extensions 예시입니다. documents는 처음에만 생성되며, 재시작해도 사용자 편집과 보관 상태를 유지합니다. 채널과 공간은 DB에 남으므로 기존 데이터를 보관하려면 연결 해제 전에 해당 공간을 보관합니다.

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

### 아이콘과 이름

확장에 `icon`과 `speaker`를 더할 수 있습니다. 앱은 채널 ID가 아니라 이 값만 보고 그립니다.

- `icon`: 목록에 보일 아이콘입니다. `book`, `calendar`, `chat`, `checklist`, `code`, `dashboard`, `favorite`, `fitness`, `forum`, `home`, `movie`, `music`, `notifications`, `payments`, `photo`, `restaurant`, `school`, `shopping`, `travel`, `trending`, `work` 중 하나이거나, 설정 파일 기준 상대 경로의 PNG(64KB 이하)입니다. PNG는 앱의 꾸미기 화면에 있는 “내 아이콘”에도 들어갑니다. 직접 그린 아이콘은 `extensions/icons/`에 저장하면 확장에서 쓰지 않아도 목록에 들어갑니다. 투명한 바탕에 한 가지 색으로 그리면 앱이 라이트와 다크에 맞춰 색을 바꿉니다. 지우는 방법은 [허브 문서](modori-hub.md#대화와-채널의-이름그림)에 있습니다.
- `speaker`: 채널에 `"transcript": true`를 준 읽기 전용 대화에서 상대방 이름으로 씁니다.

`provider`가 관리하는 포럼은 공간 문서에 다음 자료를 더해 화면을 꾸밉니다. 글과 색 역할(`link`, `done`, `danger`, `muted`)은 모두 확장이 정합니다.

- `summary`: 목록 위에 고정되는 요약 카드. `{"groups":[{"title","icon","tone","empty","rows":[{"title","value","detail"}],"detail":{"title","empty"}}],"notes":[{"text","tone"}]}`
- 글마다 `panel`: 상태 줄. `{"title","replaces":["status","date","platforms"],"rows":[{"label","status","tone","time","repeated","value","url"}]}`. `replaces`에 적은 기본 항목은 숨깁니다.
- `page`: `{"total","next","tags"}`가 있으면 앱이 검색과 태그를 보여 주고 `q`, `tag`, `offset`, `focus`로 다음 쪽을 요청합니다.

### 알림

알림은 허브에 들어 있는 확장입니다. 새 설치에서는 꺼져 있으며 사이드바의 채널 글자 옆 버튼으로 전체 목록을 열어 켭니다. 켜면 사이드바에 **알림** 줄이 생깁니다. 처음 자리는 작업 바로 아래이고 순서를 바꿀 수 있습니다. `alerts` 방에 보낸 글은 꺼져 있어도 저장되고, 다시 켜면 보입니다.

기본은 푸시 없이 모아 두기만 합니다. 폰과 맥에도 알리려면 `extensions`에 직접 등록하고 채널에 `"notify":true`를 줍니다. 이때도 끄거나 삭제하면 푸시하지 않습니다. 직접 등록한 확장은 `enabled`를 적지 않으면 켜진 상태로 시작합니다.

```json
{"id":"alerts","name":"알림","channels":[{"id":"alerts","title":"알림","kind":"chat","readOnly":true,"notify":true}],"surfaces":[{"kind":"alerts","id":"alerts"}]}
```

### 끄기와 삭제

앱에서는 확장을 모두 채널이라고 부릅니다. 등록한 채널은 종류와 상관없이 같은 동작을 합니다.

- 끄면 사이드바에서 빠지고 전체 목록에는 남습니다.
- 삭제하면 두 목록에서 모두 빠지고 전체 목록 맨 아래 **삭제한 채널**에서 되돌립니다. 대화와 글은 그대로 남습니다.
- 끄거나 삭제한 채널에 온 글은 저장만 하고 푸시하지 않습니다. 작업 채널을 지워도 진행 중인 작업은 계속됩니다.
- 설정 파일과 화면 파일은 고치지 않습니다. 켜짐, 순서, 삭제 표시는 DB 옆 `extension-preferences.json`에 따로 저장합니다. 앱에서 만든 공간은 삭제하면 보관합니다.

요청 형식은 [채널 목록](modori-hub.md#채널-목록)에 있습니다.

### 명령과 전달

`/today` 메시지는 기존 message 이벤트에 command와 extensionId를 더해 엔진으로 전달합니다. 명령 문자열을 셸에서 실행하지 않습니다. notify 채널은 전화 전달 큐에 들어갑니다. `GET /v1/profile`과 `GET /v1/capabilities`가 현재 비서 ID와 표시 정보, 등록된 확장과 활성 여부를 제공합니다. `/v1/commands`는 앱에서 사용할 명령, `/v1/engine`은 엔진 표시 정보입니다. 서버가 직접 실행하는 AI(claude, codex, omo, pi, agy)이면 `/v1/engine`과 `/v1/commands`의 모델·생각 수준 항목은 서버가 만듭니다. 이때 로컬 공급자나 명령 파일의 `terminal` 명령은 별도 엔진의 것이라 빼고 `compose` 명령만 남깁니다. `external`일 때만 공급자의 답을 그대로 씁니다. [설치](설치.md#모델과-생각-수준)를 보세요.

`settings.json`은 허브 데이터 폴더에 있습니다. 기존 `owner`, `port`, `profile`, `engine`을 유지하고 `extensions`만 고칩니다. `provider`에 로컬 프로그램을 하나 등록하면 표준 입출력으로 JSON을 한 줄씩 주고받습니다. 프로그램은 허브 사용자 권한으로 실행되므로 믿을 수 있는 것만 등록합니다.
