# 모도리 허브 개발과 확장

Cargo 패키지 `modori-hub`의 실행 파일은 `modori`입니다. 루트 워크스페이스의 `crates/modori-protocol`은 앱 코어와 공유합니다. `AssistantRequest`가 현재 타입이고 `ModoriRequest`는 호환 별칭입니다. `/v1`, `X-Modori-App`, 기존 업데이트 파일명과 health의 service 값은 구버전 앱을 위해 보존합니다.

## 기본 구조

- `crates/modori-hub/src/http.rs`는 127.0.0.1 전용 앱 HTTP, SSE와 WebSocket을 제공합니다. 요청자 확인은 `tailnet.rs` 한 곳에서 합니다. 아래 **요청자 확인**을 보세요.
- `chat.rs`, `content.rs`, `spaces.rs`가 메시지·첨부·공간·문서 이력을 관리합니다. `messages.seq`, `deliveries.seq`, `events.id`는 독립적입니다. 메시지를 읽는 것만으로 수신 확인을 기록하지 않습니다. SSE 재접속은 Last-Event-ID로 복구합니다.
- `engine.rs`의 Adapter는 로컬 CLI 실행, 응답 해석, 세션 검색과 재개를 담당합니다. 엔진 명령은 권한 0600인 소켓으로만 받습니다.
- `plugin.rs`는 설정에 명시된 로컬 프로그램과 표준 입출력으로 JSON 한 줄씩 교환합니다. 여러 선언형 확장을 함께 등록할 수 있습니다. 외부 프로그램은 허브 사용자 권한으로 실행되므로 신뢰할 수 있는 프로그램만 등록합니다.
- `character.rs`는 [캐릭터](character.md) 미리보기와 적용을 처리합니다. 연결한 T3 환경을 조회할 때는 `activityProvider`가 별도 프로세스에서 실행됩니다. 조회 중에도 대화 DB를 사용할 수 있습니다.
- `setup.rs`는 launchd에 `app.modori.hub`를 등록합니다. 실행 파일은 허브 폴더의 `launcher/`에 설치합니다. 기존 실행 파일은 덮어쓰지 않습니다.
- `place.rs`는 설치된 폴더를 찾고, `relocate.rs`는 옛 폴더를 옮기거나 되돌립니다. 아래 **설치 폴더**를 보세요.

## 요청자 확인

`tailnet.rs`의 `admit`은 다음을 모두 만족하는 요청만 소유자로 받습니다.

1. 루프백 연결을 tailscaled가 열었습니다(`peer.rs`). 헤더는 로컬 프로그램도 쓸 수 있어서 운영체제에 연결의 주인을 묻습니다. macOS는 서명하지 않은 프로그램에 다른 계정의 연결을 보여 주지 않습니다. 그래서 허브 계정의 프로세스가 연 연결을 모두 거절하고, root로 도는 Tailscale이 있을 때만 나머지를 받습니다.
2. `tailscale serve status --json`에 이 포트로 오는 HTTPS 경로가 있습니다. Funnel이 켜져 있거나 TCP 전달이 이 포트를 가리키면 앱 요청을 모두 멈춥니다. 시작할 때와 30초마다 검사합니다.
3. Host가 Serve의 주소입니다. `127.0.0.1`과 `localhost`는 `/v1/health`와 읽기 전용 개발 모드에만 씁니다. `Origin`이 있는 웹 페이지 요청은 거절합니다.
4. 로그인 헤더가 소유자이고, `tailscale whois`가 알려 준 요청 기기의 주인도 소유자입니다.

Tailscale에 물을 수 없으면 거절합니다. 오류 응답의 `error`는 코드, `message`는 화면에 보여 줄 이유입니다. 서버 로그에는 `app access refused: …`와, 기기마다 결과가 바뀔 때 한 줄씩 `app access device … accepted` 또는 `refused: …`가 남습니다.

| 코드 | 상태 | 뜻 |
|---|---|---|
| `serve required` | 401 | Serve를 거치지 않은 요청 |
| `unauthorized` | 401 | 소유자가 아닌 로그인 |
| `unknown host`, `web origin refused` | 403 | 다른 주소나 웹 페이지에서 온 요청 |
| `funnel enabled`, `tcp forward to hub` | 503 | 허브가 다른 길로 열려 있음 |
| `serve route missing`, `tailscale unavailable` | 503 | Serve 경로가 없거나 Tailscale이 답하지 않음 |

허브 컴퓨터에서 허브의 HTTPS 주소로 접속하면 Serve가 그 컴퓨터의 주인으로 알려 주므로 소유자로 받습니다. 같은 컴퓨터의 데스크톱 앱이 이 길을 씁니다. 따라서 그 컴퓨터의 계정과 프로그램은 계속 신뢰 대상입니다. Tailscale SSH를 켰다면 포트 전달을 쓸 수 있는 사용자도 신뢰 대상입니다.

작업 폴더의 설정은 엔진을 바꾸지 못합니다. Claude는 `--setting-sources user`로 실행해서 작업 폴더의 훅, MCP 서버와 권한 규칙을 읽지 않습니다. Codex와 omo는 신뢰하지 않은 폴더의 설정을 원래 실행하지 않습니다. 사용자가 그 CLI에서 직접 신뢰한 폴더는 예외입니다. Antigravity CLI(agy)는 이를 끄는 옵션이 없어 작업 폴더의 `.agents/` 설정과 훅을 읽습니다.

### 비서 역할

설정 파일에 `"assistant": true`를 넣으면 앱의 "대화에 쓰는 AI"에서 고른 엔진이 비서 역할을 맡습니다. 허브가 비서의 지시문, 사용자에 대해 아는 것의 요약, 기억 도구와 약속 도구를 줍니다. 원본은 허브 DB에 있으므로 AI를 바꿔도 기억과 약속이 그대로입니다. 새로 설치하면 켜져 있습니다. 전에 설치한 허브는 설정에 넣기 전까지 하던 대로 답합니다.

| 엔진 | 기억 | 이 컴퓨터에서 할 수 있는 것 |
|---|---|---|
| Claude Code | 있음 | 파일 읽기. 기본 도구는 `Read`, `Glob`, `Grep`만 둠 |
| Codex | 있음 | 파일 읽기. 읽기 전용 모드로 실행하고, 그 모드를 켤 수 없으면 답하지 않음. 파일은 `cat`처럼 읽기만 하는 명령으로 읽고, 파일을 바꾸는 명령은 허락을 물으므로 허브가 거절함 |
| Antigravity | 있음 | 파일 읽기. 허락을 물으면 허브가 읽기만 허락하고 명령과 파일 쓰기는 거절함. 폴더 안을 볼 때 명령을 쓰려 하므로 폴더에서 찾는 일은 못 함 |
| omo, pi | 있음 | 파일 읽기. 읽는 도구만 두고, 사용자가 설치한 확장과 스킬은 비서에게 싣지 않음 |

- 비서는 사용자가 말한 파일과 대화에 첨부한 파일, 사진을 읽습니다. 밖에서 온 글이 시켜서 파일을 열지는 않도록 지시합니다. 파일을 바꾸거나 명령을 실행하지는 못합니다. 그런 일은 [다른 AI에게 맡깁니다](#비서가-맡기는-일).
- 로그인은 각 CLI의 것을 그대로 씁니다. 허브는 로그인 정보를 보관하지 않습니다. pi와 omo의 로그인은 [대화에서](#답하지-못할-때) 할 수 있습니다.
- Claude Code의 기본 모델은 `claude-opus-5-6`, 생각 수준은 `low`입니다. omo와 pi도 기본 공급자가 Anthropic이면 같은 모델을 씁니다. 그 밖에는 CLI의 기본값을 씁니다. 앱에서 고른 모델은 비서 역할을 끈 때와 따로 저장합니다.
- 허브 도구는 `modori assistant-tools`라는 MCP 서버입니다. 대화마다 다른 키를 `<허브 폴더>/assistant/keys`의 파일로 받습니다. 소유자만 읽을 수 있는 파일입니다. omo와 pi의 ACP 어댑터(`pi-acp` 0.0.36)는 MCP 서버를 넘겨주지 않으므로, 허브가 만든 확장 파일이 같은 서버를 켜서 도구를 등록합니다. 확장을 싣지 못하면 비서는 도구와 기억 없이 파일만 읽습니다.
- 비서 역할이 켜져 있으면 `GET /v1/engines`의 각 엔진에 `"memory": true` 또는 `false`가 붙고, 앱은 `false`인 AI에 "기억 없음"을 표시합니다.

### 대화하는 쪽과 일하는 쪽

설정 파일에 `"foreman": true`가 있으면 AI 둘이 한 비서로 일합니다. 엔진을 지정하지 않고 새로 설치하면 이렇게 됩니다(`"engine": "pi"`, `"assistant": true`, `"foreman": true`).

| | 대화하는 쪽 | 일하는 쪽 |
|---|---|---|
| 프로그램 | `engine`에서 고른 AI. 기본은 pi | 늘 omo |
| 하는 일 | 바로 답하기. 모르면 찾아본다고 하고 넘김 | 찾기, 도구 쓰기, 긴 일 맡기기 |
| 기억 | `brief.md`와 최근 대화 | omo의 기억 전체 |
| 받는 것 | 사용자의 말, 일하는 쪽의 보고 | 넘겨받은 일, 예약, 프로그램 소식 |

- 일하는 쪽은 `<허브 폴더>/foreman/desk`에서 돌고 기억은 `<허브 폴더>/foreman/memory`에 있습니다. 대화 목록에는 나오지 않습니다.
- 대화하는 쪽이 날짜, 수, 이름처럼 확인할 수 있는 사실을 말하면 허브가 출처를 확인합니다. 출처가 없으면 그 문장을 보내지 않고 일하는 쪽에 찾게 합니다.
- 일하는 쪽이 고를 것을 물으면 허브가 대화하는 쪽의 말 아래에 버튼을 붙입니다. 보통은 말로만 답합니다. 일정을 넣을 때의 달력, 여러 가지를 비교하는 표, 숫자의 차트처럼 말로 하기 어려운 것 하나만 [블록](blocks.md)으로 된 카드로 함께 나옵니다. 버튼을 누르면 일하는 쪽에 바로 전달되고, 말로 답해도 같습니다. 일이 끝나면 같은 카드가 끝난 모습으로 바뀝니다. 카드는 일하는 쪽의 답에서만 만들고, 밖에서 온 글로는 만들지 않습니다.
- 허브는 pi, omo와 `pi-acp`를 정해 둔 판으로 npm에서 받아 `<허브 폴더>/engines/pack-…`에 둡니다. 직접 설치한 pi나 omo가 있어도 그대로 두고, 로그인과 설정(`~/.pi/agent`, `~/.omo/agent`)은 함께 씁니다. 라이선스는 [NOTICE](../NOTICE.md#허브가-따로-받는-프로그램)에 있습니다.

### 답하지 못할 때

두 AI가 한 비서로 일하는 허브에서는 AI가 답하지 못하는 까닭을 허브가 메인 대화에 카드 하나로 알립니다. 그동안 보낸 말과 맡긴 일은 기다렸다가 풀리면 이어서 합니다.

| 까닭 | 카드 |
|---|---|
| 프로그램을 받지 못했거나 Node.js가 없음 | 할 일과 **다시 시도**. 15분마다 스스로도 다시 합니다 |
| 로그인이 없거나 끝남 | **로그인**. 누르면 로그인 페이지 링크와 코드 칸이 나옵니다 |
| 구독의 사용 한도가 참 | AI가 말한 이유와 **지금 다시 시도**. 15분마다 스스로도 다시 합니다. 카드는 한 번만 보냅니다 |
| 그 밖의 실패나 멈춤 | 이유와 그 요청의 **다시 시도** |

로그인은 pi와 omo가 스스로 하는 것이고 두 번 합니다. 붙여 넣은 코드는 프로그램에 넘긴 뒤 지웁니다. omo는 로그인하기 전에는 켜지 않습니다. omo에 API 키만 있으면 로그인하지 않은 것으로 봅니다. 컴퓨터에 있는 다른 서비스의 키를 찾아 쓰면 요금이 나올 수 있기 때문입니다.

### 비서가 할 수 있는 것을 늘리기

비서의 도구와 할 줄 아는 것은 허브에 고정되어 있지 않습니다. 작업 폴더의 파일이 바뀌면 다음 말부터 새 도구와 안내를 받습니다. 그래서 새 일을 시키는 데 앱이나 허브의 업데이트가 필요하지 않습니다.

| 하고 싶은 것 | 방법 |
|---|---|
| 정해진 때에 하는 일(아침 브리핑, 먼저 말 걸기) | 비서에게 말하면 `schedules.json`에 적습니다 |
| 화면, 채널, 명령, 감시기 | 비서에게 말하면 다른 AI에게 맡겨 파일로 만듭니다. 비서는 화면을 읽고 버튼이 하는 일을 대신 합니다 |
| 메일 읽기, 메시지 보내기 같은 새 능력 | 확장의 [`tools`](extensions.md#비서의-도구) |
| 채널마다 다른 AI | 채널의 [`ai`](extensions.md#파일로-등록하는-확장) |

비서에게 처음 몇 마디를 하면 브리핑과 먼저 말 걸기를 한 번 제안합니다. 설정에 `"offers": false`를 넣으면 제안하지 않습니다.

무엇을 할 수 있는지는 그 답변을 시작한 것이 정합니다. 여러 가지가 섞이면 아래쪽을 따릅니다.

| 시작한 것 | 비서가 할 수 있는 것 |
|---|---|
| 사용자의 말과 답 | 모두 |
| 예약된 일 | 읽기, 화면, 앱 설정, 확장의 도구, 일 맡기기. 기억은 확인을 기다리는 짐작으로 저장 |
| 화면 버튼, 이모지 | 위와 같고 일은 맡기지 못함 |
| 맡긴 일의 보고, 실패한 실행 | 읽기, 확인 버튼이나 `anytime`이 있는 도구 |
| 프로그램 소식, 다른 사람의 글 | 확인 버튼이나 `anytime`이 있는 도구만 |

### 비서가 맡기는 일

비서는 시간이 걸리거나 컴퓨터를 바꾸는 일을 같은 컴퓨터의 다른 AI에게 맡깁니다. 맡은 AI는 보이지 않는 대화에서 그 CLI의 도구와 권한으로 일하고, 끝나면 비서가 결과를 전합니다. 두 AI가 한 비서로 일하는 허브에서는 맡길 때 무엇을 어느 AI에게 맡겼는지 채팅으로 알리고, 도는 동안 캡슐에 그 일의 이름이 나옵니다. 앱의 작업 목록에 진행이 보입니다.

- 한 번에 세 가지까지 함께 합니다. 그동안에도 비서와 대화할 수 있습니다.
- 권한이 필요하면 일을 시킨 대화에 버튼으로 묻습니다. 앱에서 허락하지 않으면 하지 않습니다.
- 맡은 일을 고쳐 달라거나 멈추라고 비서에게 말하면 같은 대화에서 이어 갑니다. 허브를 다시 시작해도 이어지지만, 하던 도중에 꺼졌으면 두 번 하지 않도록 멈추고 알립니다.
- 폴더를 따로 말하지 않으면 작업 폴더에서 합니다. 채팅으로 받을 파일은 `files/`에 둡니다.
- 설정의 `workEngine`은 맡을 AI(`claude`, `codex`, `agy`, `omo`, `pi`)입니다. 없으면 대화에 쓰는 AI와 같고, 말로 다른 AI를 고를 수도 있습니다. `workMinutes`는 한 번에 일할 수 있는 시간입니다. 기본 240분이고 사용자를 기다리는 시간은 세지 않습니다.

## 이름과 설치 경로

`branding.json`에서 `name`, `nameEn`, `slug`, `color`를 읽어 허브에 적용합니다. `cargo build --locked --release -p modori-hub`로 만든 `target/release/modori`를 설치하면 설정, 대화, 실행 파일이 모두 `~/.<slug>`에 놓입니다. 새 비서의 기본 색은 `color`입니다. 기존 비서 프로필은 그대로 유지합니다. 설치 파일과 서비스 등록에는 앱 기본 서버 주소를 넣지 않습니다.

허브는 등록 기록(`installed.json`)이 있는 서비스만 관리합니다.

## 설정과 로컬 명령

`MODORI_CONFIG`는 설정 파일 경로, `MODORI_HOME`은 데이터 기본 폴더입니다. `MODORI_DB`, `MODORI_SOCKET`, `MODORI_LOGIN_DIR`, `MODORI_POLL_MS`로 위치와 주기를 지정합니다. 공통 환경 변수는 `MODORI_*`를 우선하고 예전 `MODORI_HUB_*`도 읽습니다. `MODORI_DEV_BYPASS=1`은 소유자 인증을 생략하므로 폐기할 시험 데이터에서만 사용합니다. 이 모드에서는 앱 쓰기와 로컬 엔진이 꺼집니다.

```sh
modori detect
modori status
modori send '확인했어요'
modori ask '진행할까요?' '진행' '보류'
modori react MESSAGE_ID '👍'
modori event '{"channelId":"chat","name":"sample"}'
modori settings
modori settings hapticTap false
modori settings fontPercent 120 Mac
modori watchers
modori watchers 메일 off
```

기본 방은 chat이며 `MODORI_ROOM`으로 바꿉니다. `send -`는 표준 입력을 받습니다. 자동 실행 CLI는 일반 텍스트 또는 `{"action":"ask","question":"선택","options":["A","B"]}`, `{"action":"react","emoji":"👍"}`를 반환합니다. `{"action":"file","paths":["report.pdf"],"text":"완성했어요"}`는 작업 폴더 안의 파일을 보냅니다. `{"action":"none"}`은 예약, 화면 버튼, 프로그램 소식에 답할 것이 없을 때 씁니다. `modori schedules`는 예약 파일을, `modori extensions`는 확장, 화면, 글과 자료 파일을 검사합니다. `modori settings`는 [앱 설정](#앱-설정)을 보여 주고, `ID VALUE [this|all|기기 이름]`을 붙이면 바꿉니다. `modori watchers`는 계속 지켜보는 프로그램의 상태를 보여 주고, `ID on|off|run`을 붙이면 켜거나 끄거나 한 번 실행합니다. 도구와 로그인은 CLI 설정을 그대로 따릅니다.

## 확장 등록

화면, 예약, 기억, 채널과 명령을 추가하는 방법은 [확장 만들기](extensions.md)에 있습니다. 이 문서는 새 설치의 작업 폴더에 [확장 만들기 스킬](../skills/assistant-extension/SKILL.md)과 함께 들어갑니다. 설정에 `library` 확장을 직접 등록하지 않으면 허브가 예약된 일과 기억을 제공합니다.

설정에 `provider`를 등록하면 그 프로그램이 작업, 요청, 사용량, 직접 만든 공간 같은 자료를 허브에 건넵니다. 프로그램이 관리하는 공간은 `managedSpaces`에 적습니다. `provider`는 하나만 등록할 수 있습니다.

### 비서 프로필

메인 대화 ID는 `chat`이며 제목은 `profile.name`입니다. 기존 대화 이름과 읽음 위치를 DB에 유지하고, 화면에는 현재 비서 이름을 표시합니다. 설치 설정은 초기값입니다. 앱에서 저장한 프로필은 SQLite의 `assistant_profiles`에 비서 ID별로 보관합니다.

- `GET /v1/profile`은 현재 프로필을 반환합니다. `GET /v1/capabilities`의 `profile`도 같은 값입니다.
- `POST /v1/profile`은 수정한 필드만 보내도 됩니다. 예를 들어 `{"receiptIcon":"check"}`를 보내면 나머지 설정을 유지하고 저장한 전체 프로필을 반환합니다. `assistantId`는 바꿀 수 없습니다.
- `name`은 1~100자, `address`는 최대 100자, `tone`은 최대 2,000자입니다. `color`는 `#RRGGBB` 또는 `null`입니다. 전달 표시 `receiptIcon`은 `paw`(기본), `check`, `heart`, `spark`, `avatar` 중 하나입니다.
- `POST /v1/profile/avatar`는 multipart의 `file` 필드에 이미지 한 장(JPEG, PNG, WebP, GIF, 최대 10 MiB)을 받습니다. 응답의 `avatar` 값인 `/v1/files/<id>`를 프로필에 저장하면 사진이 바뀝니다. 제거하려면 `null`을 보냅니다. 업로드는 대화에 메시지를 만들지 않습니다.
- 소유자 로그인과 쓰기용 `X-Modori-App: 1`이 필요합니다. 실제 변경 시 앱에는 `chat.updated`(subject `navigation`), 엔진에는 `profile_changed`와 새 프로필을 전달합니다. 같은 값으로 다시 저장하면 이벤트가 중복되지 않습니다.

### 비서가 아는 것

저장된 기억이나 사람이 있으면 `GET /v1/capabilities`에 `"knowledge":{"waiting":2}`가 들어갑니다. `waiting`은 비서가 짐작해서 사용자의 확인을 기다리는 내용의 수입니다. 앱은 이 값이 있을 때만 "나에 대해 아는 것" 화면을 보여 줍니다. 값이 바뀌면 `space.updated` 이벤트로 알립니다.

- `GET /v1/knowledge`는 `me`(나), `people`(사람들), `waiting`(확인할 내용)과 `kinds`(종류별 기억의 수)를 반환합니다. `q`를 보내면 찾은 기억을 `memories`에 담습니다. 사실에는 `private`(주소와 전화번호처럼 화면에서 가려 둘 값), `said`(직접 말한 것이면 참, 짐작이면 거짓), `until`(지난 일이 된 날), `at`(그 말을 한 대화)이 붙습니다.
- `GET /v1/knowledge?kind=event`는 한 종류의 기억을 최근 날짜부터 100개씩 반환합니다. 종류는 `event`(있었던 일), `preference`(취향), `decision`(정한 것), `note`(메모)입니다. `more`가 있으면 그 값을 `skip`으로 보내 다음 것을 받습니다.
- `POST /v1/knowledge`는 하나를 바꿉니다. `{"action":"correct","id":"...","value":"..."}`로 고치고 `confirm`은 짐작을 맞다고 확인하고 `end`는 지난 일로 남기고 `delete`는 기록까지 지웁니다. 대화 원문은 지우지 않습니다. `{"action":"add","person":"owner","field":"likes","value":"..."}`는 사실을 더하고 `field`가 없으면 `value`를 이름으로 새 사람을 만듭니다. 비밀번호, 주민등록번호, 카드 번호는 400으로 거절합니다.

앱에서 바꾼 내용은 진행 중인 대화의 다음 말부터 비서도 압니다. 외부 엔진 토큰으로는 이 경로를 쓸 수 없습니다.

### 약속과 할 일

저장된 약속이 있으면 `GET /v1/capabilities`에 `"commitments":{"today":2}`가 들어갑니다. `today`는 오늘까지인 것의 수입니다. 앱은 이 값이 있을 때만 "약속과 할 일" 화면을 보여 줍니다. 값이 바뀌면 `space.updated` 이벤트로 알립니다.

- `GET /v1/commitments`는 `open`(남은 것, 시각순)과 `past`(끝나거나 취소한 것, 최근 100개)를 반환합니다. `kind`는 `appointment`(그 시각에 있는 일) 또는 `todo`(끝낼 때까지 남는 일)입니다. `due`는 `2026-12-25T15:00` 또는 하루 종일이면 `2026-12-25`입니다. `remind`는 앞으로 울릴 시각, `before`는 `due`에서 몇 분 떨어진 때인지(`-60`은 1시간 전), `at`은 약속을 말한 대화입니다.
- `POST /v1/commitments`에 `{"action":"save","title":"치과","kind":"appointment","due":"2026-12-25T15:00","before":[-60]}`를 보내면 새로 만듭니다. `id`를 함께 보내면 그 약속에서 보낸 항목만 바꿉니다. `place`, `person`, `repeat`(`daily`, `weekdays`, `weekly`, `monthly`, `yearly`)도 받습니다. 이미 지난 시각은 400으로 거절합니다.
- 같은 경로에 `{"action":"done","id":"..."}`을 보내면 끝낸 것으로, `cancel`은 취소로, `reopen`은 다시 열고, `delete`는 기록까지 지웁니다. 되풀이하는 것의 `done`은 이번 것만 끝내고 `cancel`은 되풀이를 끝냅니다.

외부 엔진 토큰으로는 이 경로를 쓸 수 없습니다. 시각은 허브 컴퓨터의 시계를 따릅니다. 휴대폰이 다른 시간대에 있어도 허브의 시각에 울립니다.

**알림은 AI를 거치지 않고 허브가 직접 보냅니다.** AI가 로그아웃되었거나 답하는 중이어도 울립니다. 따로 정하지 않으면 1시간 전, 하루 종일이면 그날 오전 9시입니다. 허브는 15초마다 확인하고, 약속을 말한 대화에 `완료`, `1시간 뒤`, `내일` 버튼이 달린 메시지로 보냅니다. 버튼을 누르면 허브가 바로 처리하고 AI는 부르지 않습니다.

- 허브가 꺼져 있어 놓친 알림은 다시 켜질 때 "늦은 알림"으로 한 번 옵니다. 한 약속에서 여러 번 놓쳤으면 마지막 것만 옵니다.
- 끝난 약속은 3시간 뒤 지난 것으로 옮깁니다. 할 일은 끝냈다고 할 때까지 남습니다.
- 밖에서 온 글을 처리하는 동안에는 비서가 약속을 만들거나 바꿀 수 없습니다.

### 앱 설정

진동, 움직임, 화면 모드 같은 앱 설정의 값은 허브에 있고, 앱은 사본으로 움직입니다. 그래서 허브에 닿지 않을 때도 설정을 쓰고 바꿀 수 있습니다. 사용자가 비서에게 말해도 바뀝니다. `GET /v1/capabilities`에 `"settings":{"revision":3}`이 들어가고, 값이 바뀔 때마다 `revision`이 커지며 `space.updated` 이벤트로 알립니다.

**무엇을 바꿀 수 있는지는 앱이 허브에 알려 줍니다.** 앱에 설정을 더할 때는 `app/lib/features/settings/presentation/app_settings.dart`의 목록에 적습니다. 그러면 비서에게 말해 바꿀 수 있습니다. 설정 화면에는 자주 찾는 것만 `settings.dart`에 줄을 따로 둡니다.

- 앱은 `POST /v1/settings`에 `device`(그 기기의 고정된 UUID), `name`, `list`, `set`을 보냅니다. `list`의 항목은 `id`, `name`, `group`, `about`, `options`(`value`와 `label`), `value`(지금 쓰는 값)입니다. `each`는 기기마다 따로 정하는 설정, `own`은 허브가 보관하기 전에 이 기기에서 직접 고른 값이라는 뜻입니다. `set`은 사용자가 이 기기에서 방금 바꾼 값입니다. 응답은 `revision`과 이 기기에 적용할 `values`입니다.
- 허브에 처음 알리는 설정에 `own`이 있으면 그 값을 그대로 이어받습니다. 이미 다른 값이 있으면 그 기기만의 값으로 둡니다.
- 엔진 토큰의 `GET /v1/settings`는 기기와 바꿀 수 있는 설정을, `POST`는 `{"changes":[{"id":"hapticTap","value":false}],"on":"all"}`로 바꿉니다. `on`은 `this`(사용자가 마지막으로 말한 기기), `all`, 기기 이름입니다. 없으면 모든 기기이고, `each`인 설정은 말한 기기입니다.
- 비서의 이름, 호칭, 말투, 색, 전달 표시도 `assistant.`로 시작하는 `id`로 같은 목록에 있습니다.

말로 바꾸면 대화에 바뀐 내용과 `되돌리기` 버튼이 나타납니다. 버튼은 AI를 부르지 않습니다. 밖에서 온 글을 처리하는 동안에는 비서가 설정을 바꿀 수 없습니다. 허브 주소, 로그인, 알림 권한은 이 목록에 없어서 말로 바꿀 수 없습니다.

### 설치 폴더

홈 폴더에는 `~/.modori` 하나만 생깁니다. 이 폴더 밖에는 macOS가 정한 자리의 서비스 등록 `~/Library/LaunchAgents/app.modori.hub.plist`만 있습니다.

| 안에 있는 것 | 내용 |
|---|---|
| `settings.json`, `hub.sqlite` | 설정, 대화와 기록 |
| `workspace/` | 채널과 화면(확장), 프로그램, 기억, 예약 |
| `launcher/modori` | 서비스가 켜는 실행 파일. 설치한 버전 그대로 남음 |
| `bin/modori` | 지금 실행 중인 버전의 명령 |
| `hub-updates/` | 앱에서 받은 버전. 현재와 직전만 남음 |
| `secrets/` | 음성 키, 확장에 넣은 비밀 값 |

0.3.1까지는 `~/.local/share/modori`와 `~/.local/bin/modori`를 썼습니다. 허브는 `~/.modori/settings.json`이 없고 옛 폴더에 설치가 있으면 옛 폴더를 그대로 씁니다. 앱에서 업데이트만 하면 옮기지 않습니다. `MODORI_HOME`으로 폴더를 직접 정한 허브도 그대로입니다.

설치 명령을 다시 실행하면 옮깁니다. 서비스를 멈추고, 폴더 이름을 바꾸고, 새 자리에서 켜서 응답을 확인한 뒤에 옛 실행 파일과 옛 음성 키 파일을 지웁니다. 설정과 `workspace` 안의 글 파일(1MB 이하)에 적힌 옛 경로도 새 경로로 고칩니다. `logs`, `history`, `node_modules`, `.git` 안은 고치지 않습니다.

- 중간에 실패하면 폴더, 고친 파일, 서비스 등록을 되돌리고 옛 자리에서 다시 켭니다. 컴퓨터가 꺼져 끊겼으면 설치 명령을 다시 실행했을 때 되돌린 뒤 새로 옮깁니다.
- `~/.modori`가 이미 있거나, 옛 폴더가 링크이거나 홈 폴더와 다른 디스크에 있으면 옮기지 않고 이유를 알립니다. 허브는 옛 자리에서 계속 돕니다.
- `workspace` 밖에 직접 만든 스크립트나 다른 프로그램의 설정에 옛 경로를 적어 두었으면 직접 고쳐야 합니다.

### 음성 입력

허브에 [Soniox](https://soniox.com) 키가 있으면 Android와 macOS 앱의 입력창에서 말로 쓸 수 있다. 키는 허브 폴더의 `secrets/`에 있는 파일에 한 줄로 둔다.

허브가 키 파일을 찾는 순서는 다음과 같다.

1. 환경 변수 `MODORI_SONIOX_KEY_FILE`에 적은 경로
2. `settings.json`의 `voice.keyFile`에 적은 전체 경로
3. `~/.modori/secrets/soniox.key`(`MODORI_HOME`을 정했으면 그 폴더의 `secrets/soniox.key`)
4. 0.3.1까지 쓰던 `~/.config/modori/soniox.key`

```sh
(umask 077; mkdir -p ~/.modori/secrets; cat > ~/.modori/secrets/soniox.key)   # 키를 붙여 넣고 Enter, Ctrl-D
```

키 파일은 쓸 때마다 읽으므로 넣거나 바꾼 뒤 허브를 다시 시작하지 않아도 된다. 앱은 다음에 비서 정보를 읽을 때(앱을 다시 앞으로 가져올 때 등) 마이크를 보여 준다. Soniox에서는 키에 임시 API 키를 만들 권한과 실시간 받아쓰기 권한이 있어야 한다.

자주 쓰는 이름이나 낱말은 `settings.json`에 적으면 Soniox에 힌트로 보낸다. 모두 합쳐 6,000자를 넘으면 뒤쪽 낱말은 보내지 않는다. 이 설정은 허브를 다시 시작해야 적용된다.

```json
{"voice": {"terms": ["가나다 회의", "예시 제품"]}}
```

`/v1/capabilities`의 `voice`가 `true`면 앱이 마이크를 보여 준다. 앱은 마이크에서 첫 소리가 나온 뒤 `POST /v1/voice`를 부른다. 허브는 60초 안에 한 번만 쓸 수 있고 한 번에 10분까지 이어지는 임시 키를 만들어 `key`, `url`, `start`(모델, 언어, 낱말)로 답한다. 소리는 허브를 거치지 않고 앱에서 Soniox로 바로 간다. 원래 키는 앱에 보내지 않는다. 키가 없으면 404, Soniox가 임시 키를 주지 않으면 502다. 이유는 허브 로그에 `voice key refused: …`로 남는다.

듣는 동안 입력창에는 소리 크기를 보여 주는 파형과 취소, 보내기 버튼이 있다. 보내기를 누르면 마이크를 닫고 마지막 말까지 받아쓴 뒤 한 번 보낸다. 들은 말이 없으면 보내지 않는다. 취소를 누르면 말한 내용을 지우고 그 전에 쓴 글로 돌아간다. 앱이 뒤로 가거나, 10분이 지나거나, 연결이 끊기거나, Soniox 한도에 걸리면 말한 내용만 입력창에 남기고 보내지 않는다.

이전 앱은 `voice`를 무시한다. 새 앱은 `voice`가 없는 이전 허브에서 예전처럼 Android의 음성 입력 버튼을 보여 준다.

### 음성 통화

내 [LiveKit](https://docs.livekit.io/home/self-hosting/local/) 서버와 거기서 말하고 듣는 에이전트가 있으면 허브가 앱에 통화방 입장 토큰을 준다. 허브에는 에이전트가 들어 있지 않다.

`settings.json`에 앱이 접속할 주소와 키 파일의 전체 경로를 적고 허브를 다시 시작한다.

```json
{"call": {"url": "wss://example.test.ts.net:7443", "keyFile": "/절대/경로/livekit.key"}}
```

- `url`은 `wss://`나 `ws://`로 시작한다. 폰에서 쓰려면 LiveKit의 신호 주소와 소리가 오가는 UDP 포트에 Tailscale로 닿아야 한다.
- 키 파일은 `<API 키> <비밀 값>` 한 줄이다. 저장소와 허브 데이터 폴더 밖에 두고 본인만 읽게 한다. 쓸 때마다 읽으므로 키를 바꾼 뒤에는 허브를 다시 시작하지 않아도 된다.

둘 다 있고 키 파일이 올바르면 `/v1/capabilities`에 `call: true`가 있다. 아니면 `call`이 없다. 앱이 `POST /v1/call`을 부르면 허브는 `{url, token, room}`으로 답한다. 방은 부를 때마다 새로 정한 `call-<uuid>`이고, 토큰으로는 10분 안에 그 방에만 들어가 말하고 들을 수 있다. 이미 시작한 통화는 10분이 지나도 이어진다. 비밀 값은 앱에 보내지 않는다. 설정이 없으면 404다.

에이전트는 새 방에 스스로 들어가고, 오간 말을 엔진 소켓의 `POST /rooms/chat/send`로 메인 대화에 적는다.

```json
{"text": "내일 비 와?", "author": "owner", "call": {"id": "call-…", "kind": "turn"}}
```

| 항목 | 뜻 |
|---|---|
| `call.id` | 통화마다 다른 이름. 100자까지. 방 이름을 쓰면 된다 |
| `call.kind` | `start`(통화 시작), `turn`(말 한 번), `end`(통화 종료) |
| `call.seconds` | 통화 길이(초). `end`에만 |
| `call.interrupted` | 말이 중간에 끊겼으면 `true`. `turn`에만. `text`에는 실제로 말한 데까지만 적는다 |
| `call.heard` | 말을 끊었을 때 앞의 답에서 실제로 들은 데까지. `turn`에만, 4000자까지 |
| `author` | `owner` 또는 `engine`. 없으면 `engine` |

- 엔진이 `author: "owner"`로 쓰는 것은 메인 대화에 `call`을 붙일 때만 된다. 다른 방이나 앱에서 보낸 `call`은 403, 형식이 틀리면 400이다. `call`에는 첨부와 `blocks`를 함께 보낼 수 없다.
- 통화 기록은 에이전트가 통화를 열어 두지 않으면 엔진에 전달하지 않는다. 그래서 비서가 통화에서 이미 답한 말에 다시 답하지 않고, 대화에서 하던 답의 진행 표시도 그대로 남는다.
- 앱에는 `call`이 붙은 새 메시지로 전달한다. 통화에서 이미 들은 줄에는 `quiet: true`도 붙고, 앱은 그 줄로 알림을 띄우지 않는다. 꺼진 폰은 `end`를 적은 뒤에 같은 `id`로 온 `turn`(통화가 끝난 뒤 나온 결과)일 때만 깨운다.

통화에서 메인 대화의 비서가 답하게 하려면 에이전트가 엔진 소켓의 `GET /calls/<통화 id>`(SSE)를 통화하는 동안 열어 둔다. 열려 있는 동안 같은 `id`로 적은 `owner`의 `turn`은 비서에게 전달되고, 응답에 `"asked": true`가 붙는다. 비서는 소리 내어 읽을 짧은 말로 답한다. 허브는 그 답을 `call`을 붙여 대화에 적으므로 에이전트가 다시 적지 않는다. 연결이 닫히면 통화도 끝난 것이다.

| `type` | 뜻 |
|---|---|
| `open` | 통화가 열렸다. 이 뒤에 적은 말부터 비서에게 간다 |
| `writing` | 답을 쓰는 중. `text`는 지금까지 쓴 전부이고 `for`는 물은 메시지의 `id`다. 뒤에서 달라질 수 있다 |
| `said` | 다 쓴 답. `for`가 없으면 맡긴 일의 소식이다. 소식은 통화 표시 없이 보통 메시지로도 온다 |
| `over` | `for`에 더 올 답이 없다. 답이 없었을 수도 있다 |
| `replaced` | 다른 통화가 열렸다. 통화는 한 번에 하나다 |

이전 앱은 `call`을 무시하고 통화 기록을 보통 메시지로 보여 준다. 이전 허브의 답에는 `call`이 없다.

`settings.json`에 `"phone": true`도 적고 통화가 되면 `/v1/capabilities`에 `phone: true`가 있다. 그때만 Android 14 이상의 앱이 접근성 서비스와 디지털 어시스턴트를 폰 설정에 내놓고, 통화 중에 에이전트가 LiveKit RPC(`phone.open`, `read`, `tap`, `type`, `scroll`, `back`, `prepare_send`, `send`, `stop`)로 삼성 메시지, 카카오톡, 네이버 지도를 조작할 수 있다. 허브는 이 RPC를 보거나 저장하지 않는다. 없으면 앱에 아무것도 나타나지 않는다.

### 채널 목록

메인 대화(`chat`)는 고정입니다. 나머지 채널은 `GET /v1/capabilities`의 `extensions` 순서로 표시합니다. 각 항목은 `id`, `name`, `description`, `enabled`와 `surfaces`를 제공합니다. `surfaces`의 각 대상은 `kind`(chat, alerts, space, forum, tasks, watchers, screen), 기존 방 또는 화면 `id`, 선택적인 `title`로 구성합니다. `surfaces: []`는 목록에 표시하지 않습니다. 끈 채널도 등록 정보와 구버전용 `channels`, `spaces`, `commands`, `features`를 유지합니다.

처음 자리는 작업, 알림이 맨 위이고 그 아래에 기존 포럼·사용자 채널과 대화가 원래 순서대로 옵니다. 감시는 맨 뒤입니다. 앱에서 순서를 한 번 저장하면 그 순서를 그대로 쓰고, 작업과 알림도 다른 채널처럼 옮길 수 있습니다. 개인 설정의 `t3`는 `tasks`로 읽고 감시 항목은 모두 `watchers`에 속합니다. 기존 방 ID, 읽음 위치, 이름 및 정렬 테이블을 다시 쓰지 않습니다.

| 요청 | 동작 |
|---|---|
| `POST /v1/extensions` | `{"id":"daily","enabled":false}` 형태로 등록된 채널을 켜거나 끕니다. 삭제한 채널을 켜면 되돌린 뒤 켭니다. |
| `POST /v1/extensions` | `{"id":"daily","deleted":true}`로 채널을 삭제하고 `false`로 되돌립니다. 기록은 지우지 않습니다. `surfaces`가 비었거나 감시 항목이면 거절합니다. |
| `POST /v1/extensions` | `{"order":["daily","recipe"]}`처럼 채널 ID를 보냅니다. 빠진 채널은 제자리에 남습니다. 빈 목록, 중복, 미등록 ID와 메인 대화는 거절합니다. |
| `GET /v1/watchers` | 작업 폴더의 확장 프로그램이나 전용 플러그인이 공개한 감시기의 이름, 확장 ID, 실행 상태, 최근 이벤트 시각, 오류 분류, 대기 여부를 조회합니다. |
| `POST /v1/watchers` | `{"id":"메일","enabled":true}` 또는 `{"id":"메일","run":true}` 중 하나를 보냅니다. 한 번 실행은 감시 프로세스가 처리할 때까지 대기 상태입니다. |

소유자 로그인과 쓰기 요청의 `X-Modori-App: 1`이 필요합니다. 쓰기 성공 응답은 `{"ok":true}`입니다. 순서, 켜짐, 삭제를 저장하면 `chat.updated`(navigation)를 발행합니다. 채널을 끄거나 삭제해도 기록과 감시 실행 상태를 유지합니다. 끄거나 삭제한 채널은 종류와 상관없이 새 글을 저장만 하고 기기에 전달하지 않으며, `reads`의 `badgeCount`를 0으로 보냅니다(`unreadCount`는 그대로). 포럼의 글은 그 포럼을 따릅니다. 메인 대화의 알림과 푸시는 이 설정과 관계없습니다.

삭제를 지원하는 허브는 `GET /v1/capabilities`에 `"channelDelete": true`를 보냅니다. 앱은 이 값이 있을 때만 삭제와 되돌리기를 보여 줍니다. 삭제한 채널은 `extensions`에 `"enabled":false,"deleted":true`로 남으므로 예전 앱에서는 꺼진 채널로 보입니다. 앱에서 만든 공간을 보관한 것도 삭제한 채널로 나옵니다.

일반 채널 설정은 DB 옆 `extension-preferences.json`에 저장합니다. 플러그인에서 제공하는 개인 채널 설정(`app-extensions.json`)과 감시기는 `MODORI_SCRIPTS_DIR`을 설정한 경우에만 공용 `OwnerControls`를 통해 관리합니다. 원본 명령, 로그, 실행 요청 ID는 앱에 보내지 않습니다.

### 대화와 채널의 이름·그림

사이드바 줄의 이름과 그림은 비서 프로필과 별개다. 메인 대화 줄의 기본 이름은 앱이 표시하는 “대화”이고 기본 그림은 없다. 줄 이름을 바꿔도 `profile.name`, 대화 머리글, 알림은 바뀌지 않는다.

- `GET /v1/rooms`의 `looks`에 바꾼 항목만 온다. 예: `{"chat":{"title":"수다"},"recipe":{"icon":{"name":"cooking"}}}`. 바꾼 것이 없어도 `{}`가 온다. `looks`가 없으면 이 기능이 없는 허브다.
- `POST /v1/channels/:id`에 `title`과 `icon` 중 바꿀 것만 보낸다. `null`이면 기본값으로 되돌린다. 스페이스의 이름을 바꾸거나 되돌릴 때는 `revision`도 보내며 오래된 값이면 409를 돌려주고 그림도 바꾸지 않는다.
- `icon`은 제공 아이콘 `{"name":"movie"}` 또는 올린 파일 `{"file":"/v1/files/<id>","type":"gif"}`다. 허브는 아이콘 이름의 형식만 검사한다. 모르는 이름이면 앱이 기본 표시를 쓴다.
- `POST /v1/channel-icons`는 multipart의 `file` 하나를 검사해 저장하고 위의 `icon` 값을 돌려준다. 채널에는 따로 저장해야 적용된다. 대화에 첨부한 파일은 그림으로 쓸 수 없다.

| 파일 | 검사와 저장 |
|---|---|
| PNG, JPEG, 정지한 GIF·WebP | 10 MiB, 3,600만 화소까지. 방향을 바로잡고 256px 이하 PNG로 다시 저장해 위치 같은 메타데이터를 없앤다. |
| 움직이는 GIF·WebP | 10 MiB, 한 장 약 210만 화소, 600장, 전체 3억 화소까지. 모든 장을 풀어 본 뒤 원본을 저장한다. |
| Rive | 4 MiB까지. 파일 구조 전체를 읽고 대지가 있는지 확인한다. 파일 밖의 글꼴·그림, 스크립트, 소리가 있으면 거절한다. 허브에는 Rive 재생기가 없으므로 앱이 올리기 전에 같은 검사를 하고 화면 밖에서 실제로 재생해 본다. |

거절 사유는 400과 함께 `icon unsupported`, `icon too large`, `icon broken`, `icon has external file`, `icon has script`, `icon has sound`로 온다.

메인 대화 줄의 이름과 모든 그림은 `channel_looks`에 저장한다. 다른 채널의 이름은 기존 `navigation`과 `spaces`에 저장하므로 이전 앱에도 바뀐 이름이 보인다. 방이 하나인 채널은 `rooms`의 이름도 함께 바뀐다. 이전 앱은 `looks`를 무시하고 비서 이름과 종류별 아이콘을 계속 표시한다. Rive 속성 표(`crates/modori-protocol/src/rive.rs`)는 앱의 `rive_native`를 올릴 때 `core_registry.hpp`와 함께 확인한다.

앱은 화면에 보이는 그림만 움직인다. 동작 줄이기를 켰거나 앱이 뒤로 가면 멈추고, 파일을 열 수 없으면 기본 표시를 쓴다. 검사를 통과하고도 Rive 엔진을 종료시키는 파일이 드물게 있어서, 기기마다 새 Rive를 처음 열 때 성공 여부를 기록한다. 두 번 끝까지 열지 못한 파일은 그 기기에서 다시 열지 않는다.

## 빌드와 검사

```sh
cargo build --locked
cargo test --workspace --locked
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo build --locked -p modori-hub --features test-serve
python3 scripts/test-kit.py target/debug/modori
python3 scripts/app-fixtures.py target/debug/modori
```

`test-serve`는 Tailscale 없이 시험하려고 로그인 헤더를 그대로 믿는 빌드입니다. 릴리스 빌드에서 켜면 컴파일이 실패합니다. 실제 확인 과정은 이 기능을 끈 `crates/modori-hub/tests/security.rs`가 시험합니다.

`app-fixtures.py`는 앱 시험의 예시 자료(`app/test/fixtures/hub`)가 허브의 실제 응답과 같은지 봅니다. 응답 모양을 일부러 바꿨으면 `--write`를 붙여 다시 만들고 앱 시험을 돌립니다. 설치 시험은 격리한 HOME에서 실제 바이너리와 테스트용 서비스·다운로드·엔진을 사용합니다.

## 릴리스

앱, 허브, 설치기는 한 저장소의 한 릴리스에 같은 버전으로 올립니다. 버전은 `app/pubspec.yaml` 하나에서 정하고 태그는 `v1.2.3` 모양입니다. 설치 명령, 허브 업데이트, 앱 업데이트가 모두 그 저장소의 **최신 릴리스**를 읽습니다. 하나라도 빠진 릴리스가 최신이 되면 그 파일을 찾는 쪽이 업데이트를 받지 못하므로, 모두 올린 뒤에만 공개합니다.

| 읽는 쪽 | 파일 |
|---|---|
| 설치 명령 | `install.sh`, 허브 2개(Apple 칩, Intel) |
| 허브 업데이트 | `hub-update.json`, 허브 2개 |
| Android 앱 업데이트 | `release.json`, `modori.apk` |
| Mac 앱 업데이트 | `release-macos.json`, `modori-macos.zip` |
| Mac 앱 첫 설치 | `modori-macos.dmg` |
| 사람 | `SHA256SUMS`, `SHA256SUMS.sig` |

`scripts/public-release.py`가 이 순서를 지킵니다.

1. `prepare`가 서명한 APK와 공증한 Mac 앱에서 버전을 읽어 `release.json`과 `release-macos.json`을 만듭니다.
2. `check`가 빠진 파일, 다른 버전, 다른 저장소 주소, 맞지 않는 해시와 서명을 찾습니다. 하나라도 있으면 멈춥니다.
3. `publish`가 초안을 만들어 파일을 올리고, GitHub가 가진 파일의 해시가 모두 같을 때만 최신 릴리스로 공개합니다. 올리다 끊기면 초안으로 남아 아무에게도 보이지 않습니다. 다시 실행하면 이어서 올립니다. 이미 공개한 버전은 바꾸지 않습니다.

`python3 scripts/test-public-release.py`는 GitHub를 흉내 낸 로컬 서버로 이 과정을 시험합니다. 빠진 릴리스가 숨는지, 세 가지 업데이트가 같은 릴리스에서 동작하는지, 저장소를 옮긴 뒤 옛 주소로도 이어지는지 봅니다.

## 독립 서버의 로컬 관리 명령

서버 컴퓨터에서 `modori hub 동작 --json`을 실행합니다. 이 사용자 계정의 기본 설치만 관리합니다. 폰과 데스크톱 앱에는 서버 실행 파일과 설치·중지·제거 권한이 없습니다. [서버 업데이트](server-updates.md)만 소유자가 앱에서 요청할 수 있습니다.

| 동작 | 결과 |
|---|---|
| `status` | 파일과 로컬 전용 소켓을 조회합니다. 설치되지 않은 컴퓨터에 설정이나 서비스를 만들지 않습니다. |
| `install` | 사용자 폴더로 실행 파일을 복사하고 엔진 자동 감지, 로그인 서비스 등록, Serve 연결을 진행합니다. 앱이 종료되어도 로그인한 동안 허브가 실행됩니다. |
| `stop` | 설치기가 소유한 Serve 경로와 로그인 서비스를 해제합니다. 실행 파일, 설정과 데이터를 보존합니다. |
| `start` | 기존 설정과 데이터를 사용해 로그인 서비스와 Serve를 다시 연결합니다. |
| `uninstall` | 중지 후 관리 대상 실행 파일과 설치 기록을 제거합니다. 대화, 첨부, 설정은 보존합니다. |

표준 출력은 성공과 실패 모두 JSON 한 줄입니다. 성공은 종료 코드 0, 실패는 1입니다. `running`은 로컬 허브가 응답하는지 나타냅니다. `modori status`의 엔진 작업 진행 상태와 구분하세요. `version`은 실행 중이거나 설치된 허브의 버전이며 설치 전에는 CLI 버전입니다. QR에는 `url`만 넣고 값이 없으면 표시하지 않습니다.

```json
{"ok":true,"installed":true,"running":true,"engine":"codex","version":"0.1.0","url":"https://example.test.ts.net:17862","engines":["codex"],"error":null,"message":null}
```

실패하면 `error`에 `tailscale_required`, `engine_required`, `conflict`, `busy`, `invalid_config`, `service_failed` 중 하나가 오며 `message`에 안내가 있습니다. Tailscale에 로그인하고 Serve를 허용한 상태에서 설치합니다. 설정이 변경된 Serve 경로나 타 서비스는 덮어쓰지 않습니다.

### 여러 기기의 알림

한 컴퓨터만 허브로 설정하고 나머지 컴퓨터와 폰은 같은 HTTPS 주소를 사용하는 클라이언트로 둡니다. 같은 소유자의 기기마다 알림을 받을 수 있습니다. Mac은 기기별 WebSocket 수신 위치를 로컬에 저장하고 Android는 FCM 신호를 받은 뒤 자체 위치부터 전달 목록을 조회합니다. 앱을 완전히 종료한 Mac에는 실시간 알림이 오지 않습니다.

Android의 FCM 신호는 두 길로 옵니다. 앱은 자기에게 맞는 한 길만 씁니다.

- **릴레이:** `branding.json`의 `pushRelay`가 있으면 허브가 폰마다 받은 핸들을 [릴레이](../relay/README.md)에 보냅니다. 앱을 빌드한 주소와 허브의 주소가 같아야 합니다. 비어 있으면 밖으로 보내는 요청이 없습니다.
- **확장:** 본인 Firebase 프로젝트로 보내는 [확장](#확장-등록)이 있고 앱도 그 프로젝트로 빌드했을 때 씁니다.

두 길을 동시에 켜도 같은 폰의 앱 두 개가 함께 울리지 않습니다. 릴레이로 울리는 폰이면 확장의 `notify`에 `skip`으로 뺄 기기를 알려 주고, 릴레이가 실패하면 `only`로 그 기기만 다시 부릅니다.

릴레이가 안 되거나 하루 횟수를 넘어도 대화는 그대로입니다. `modori status`의 `service.phoneAlerts`에 `limit`, `unreachable`, `expired` 중 하나로 남습니다.

메시지 수신 위치와 방별 읽음 위치는 다른 번호입니다. 읽음 위치는 소유자의 기기 전체에 공유하고 이전 값으로 되돌리지 않습니다. WebSocket 재접속 시 새 메시지가 없어도 읽음 상태를 즉시 보냅니다. 기기 등록 시 같은 기기의 이전 토큰을 대체하고 메시지 본문 대신 ID 또는 읽음 동기화 신호만 보냅니다.
