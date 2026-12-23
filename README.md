# 모도리

내 컴퓨터의 Claude Code, Codex, omo, pi, Antigravity CLI와 휴대폰이나 PC에서 대화하는 앱입니다. 대화와 파일은 내 컴퓨터의 허브에 저장되고, 앱은 [Tailscale](https://tailscale.com)로 허브에 직접 연결합니다. 대화가 거치는 모도리 서버는 없습니다. 대화 내용은 선택한 AI 서비스로 전달됩니다.

**[처음 시작하기](docs/시작하기.md)**: 그림을 보며 설치하고, 연결하고, 첫 화면을 만들어 봅니다.

| 말로 부탁하면 | 바로 만들어집니다 |
|---|---|
| <img src="docs/images/start-ask.png" width="240" alt="레시피 채널을 부탁하고 답을 받은 대화"> | <img src="docs/images/start-recipe.png" width="240" alt="재료를 체크할 수 있는 김치볶음밥 글"> |

## 구성

| 폴더 | 내용 |
|---|---|
| `crates/modori-hub` | 내 컴퓨터에서 켜 두는 허브 (Rust). 명령 이름은 `modori` |
| `crates/modori-core` | 앱의 통신과 저장을 맡는 코어 (Rust) |
| `crates/modori-protocol` | 허브와 앱이 주고받는 형식 |
| `app` | Flutter 앱. Android, iOS, macOS, Linux, Windows |
| `skills`, `hub/examples` | 비서가 확장을 만들 때 쓰는 스킬과 예시 |

기본 기능은 대화, 질문 버튼, 파일, 공간, 예약된 일, 나에 대한 기억, 약속과 할 일, 설정입니다. 그 밖의 기능은 [확장](docs/extensions.md)으로 붙입니다.

## 허브 켜기

필요한 것은 세 가지입니다.

- 허브를 켜 둘 컴퓨터 한 대 (macOS, Linux, Windows)
- 그 컴퓨터에 설치하고 로그인한 Claude Code, Codex CLI, omo, pi, Antigravity CLI(agy) 중 하나
- 컴퓨터와 앱을 쓸 기기 모두에 같은 계정으로 로그인한 Tailscale

macOS와 Linux는 터미널에서, Windows는 PowerShell에서 한 줄을 실행합니다. 로그인 서비스로 등록하고 앱에 넣을 주소를 보여 줍니다.

```sh
curl -fsSL https://github.com/hongmono/modori/releases/latest/download/install.sh | sh
```

```powershell
iex ([Net.WebClient]::new().DownloadString('https://github.com/hongmono/modori/releases/latest/download/install.ps1'))
```

앱은 [릴리스 페이지](https://github.com/hongmono/modori/releases/latest)에 있습니다. Android는 `modori.apk`, Mac은 `modori-macos.dmg`입니다([바로 받기](https://github.com/hongmono/modori/releases/latest/download/modori-macos.dmg)). 준비물, 확인한 범위와 문제 해결은 [설치 안내](docs/설치.md)에 있습니다.

소스에서 설치하려면 [Rust](https://rustup.rs)와 C 빌드 도구를 준비한 뒤 저장소 루트에서 실행합니다.

```sh
sh scripts/install-kit.sh        # macOS, Linux
& .\scripts\install-kit.ps1      # Windows PowerShell
```

연결한 AI가 이 컴퓨터에서 사용자의 권한으로 일합니다.

새 채널, 화면, 명령, 감시기는 채팅에 말하면 비서가 만듭니다. 직접 만드는 방법은 [확장 문서](docs/extensions.md)에 있습니다.

## 내 이름으로 빌드하기

앱 빌드, 이름과 그림 바꾸기, 서명, 업데이트 주소, 테스트는 [빌드 안내](docs/build.md)에 있습니다. 포크한 앱과 허브는 업데이트 주소를 직접 넣기 전까지 어디에서도 업데이트를 받지 않습니다.

## 알아 둘 점

- Linux와 Windows 앱에는 시스템 알림, 앱 안 업데이트, 첨부 파일 바로 열기, 끌어다 놓기, HTML 화면이 없습니다.
- 앱이 꺼져 있을 때의 알림은 Android에서만 되고 [릴레이 서버](relay/README.md)가 필요합니다. 릴레이에는 폰을 깨우는 신호만 가고 메시지 내용, 제목, 이름은 가지 않습니다. 이 소스로 직접 빌드한 앱에는 릴레이 주소가 없어서 본인 릴레이를 올리거나 앱을 열어 두어야 합니다.
- 앱과 기본 허브의 원본은 이 저장소 하나입니다. 지원과 답변은 약속하지 않습니다.

## 개인정보

대화와 파일은 운영자에게 가지 않습니다. 폰 알림을 켰을 때 전달 서버로 가는 정보는 [개인정보 안내](docs/privacy.md)에 있습니다.

## 라이선스

코드와 문서는 [MIT](LICENSE)입니다. **모도리라는 이름, 캐릭터, 앱 아이콘은 제외됩니다.** 고친 앱을 다른 사람에게 배포할 때는 본인 것으로 바꿔 주세요. 자세한 범위는 [NOTICE](NOTICE.md)에 있습니다.
