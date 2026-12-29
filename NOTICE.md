# 라이선스 범위

이 저장소의 코드와 문서는 [MIT 라이선스](LICENSE)입니다. 아래 항목은 MIT 라이선스에 포함되지 않습니다.

## 이름과 캐릭터

“모도리”와 “Modori”라는 이름, 캐릭터, 앱 아이콘의 권리는 원저작자에게 있습니다. 그림 파일은 다음과 같습니다.

- `app/assets/character/`
- `app/assets/images/`
- `branding/*.png`
- 위 그림에서 만든 플랫폼별 앱 아이콘과 `app/test/goldens/`의 화면 그림

혼자 쓰려고 빌드할 때는 그대로 써도 됩니다. **고친 앱이나 허브를 다른 사람에게 배포할 때는 이름과 그림을 본인 것으로 바꿔 주세요.** 바꾸는 방법은 [빌드 안내](docs/build.md#이름과-그림-바꾸기)에 있습니다. “모도리에서 갈라져 나온 프로젝트”라고 사실대로 밝히는 것은 괜찮습니다.

## 다른 사람이 만든 것

- 글꼴 Pretendard와 JetBrains Mono는 SIL Open Font License 1.1입니다. 전문은 `app/assets/fonts/`에 있습니다.
- Rust와 Flutter 패키지는 각 패키지의 라이선스를 따릅니다.

## 허브가 따로 받는 프로그램

아래 프로그램은 이 저장소와 배포 파일에 들어 있지 않습니다. 새로 설치한 허브가 npm에서 받아 자기 폴더에 둡니다.

| 프로그램 | 라이선스 |
|---|---|
| [pi](https://www.npmjs.com/package/@earendil-works/pi-coding-agent), [pi-acp](https://www.npmjs.com/package/pi-acp) | MIT |
| [omo](https://github.com/code-yeongyu/oh-my-openagent) | [Sustainable Use License](https://github.com/code-yeongyu/oh-my-openagent/blob/dev/LICENSE.md). 무료로만 쓰고 나눌 수 있습니다. omo를 함께 쓰는 모도리를 돈을 받고 제공하려면 omo를 만든 쪽의 허락이 필요합니다 |

## English summary

Code and documentation are MIT licensed. The names “모도리” and “Modori”, the character and the app icons are not. You may build them unchanged for your own use. Replace them before you distribute a modified app or hub. A new hub fetches pi, pi-acp (MIT) and omo (Sustainable Use License, free use only) from npm. They are not part of this repository.
