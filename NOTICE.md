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

- 글꼴 Pretendard, Lora, JetBrains Mono는 SIL Open Font License 1.1입니다. 전문은 `app/assets/fonts/`에 있습니다.
- 메시지를 읽어 주는 음성은 [풀잎TTS](https://github.com/heavyrain39/PulipTTS)(PulipTTS) v1.0.0의 모델과 발음 사전, 발음 규칙으로 만듭니다. Apache License 2.0이고, 전문과 원저작자 고지는 `crates/modori-hub/src/speech/`의 `LICENSE`와 `NOTICE`에 있습니다. 발음 규칙은 Rust로 옮기면서 세 자리 이상의 개수와 개월 읽기를 고쳤습니다. 풀잎TTS의 캐릭터 그림은 쓰지 않습니다.
- Rust와 Flutter 패키지는 각 패키지의 라이선스를 따릅니다.

## English summary

Code and documentation are MIT licensed. The names “모도리” and “Modori”, the character and the app icons are not. You may build them unchanged for your own use. Replace them before you distribute a modified app or hub.
