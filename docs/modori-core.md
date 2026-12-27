# 모도리 앱 코어

## 실행 경계

- `crates/modori-core/src/api.rs`가 Flutter에 공개하는 작업을 정의한다. 앱은 `Store`로 SQLite를 열고 허브별 `Hub`를 만든다. 서버 변경이나 창 종료 시 구독과 HTTP 요청을 취소한다.
- 허브와 공유하는 전송 형식은 `crates/modori-protocol`에 있다. Rust가 요청 경로와 인증 헤더를 구성하고 응답을 검사한다. 기존 허브가 보내는 선택 필드와 확장 데이터는 유지한다. Flutter의 Freezed 모델은 화면 표시용이다.
- SSE는 마지막 이벤트 ID부터 재개한다. 알림은 WebSocket 배치를 순번으로 정렬해 중복을 제거한다. Mac은 네이티브 알림 처리가 끝난 뒤 커서를 저장한다. Android 백그라운드 작업은 Flutter 엔진 없이 JNI로 같은 통신 계층을 사용한다. FCM 등록, 알림 표시와 위젯은 Android가 담당한다.
- 음성 입력은 앱이 연 마이크의 소리(16 kHz, 16비트, 모노)를 코어가 WebSocket으로 음성 인식 서비스에 바로 보낸다. 첫 소리가 온 뒤에 허브에서 임시 키를 받고, 연결되는 동안의 소리는 모아 두었다가 보낸다. 키는 연결할 때 `Authorization` 헤더로만 보낸다. 확정된 낱말과 아직 바뀔 수 있는 낱말을 나눠 Flutter에 넘긴다. 끊긴 연결은 다시 잇지 않는다.
- SQLite는 초안, 설정, 커서와 서버별 읽음 대기열을 관리한다. 최초 마이그레이션에서 같은 앱 데이터 영역의 SharedPreferences 값을 트랜잭션으로 가져온다. 다른 번들 ID의 저장소에는 접근하지 않는다. 읽음 요청은 대화방별 최댓값만 유지하고 다음 목록 조회 때 재시도한다. 메시지 전송 실패 시 초안을 복원한다. 중복 발송을 막기 위해 메시지 전송을 자동 재시도하지 않는다.
- 최근 대화 페이지 캐시는 허브 연결마다 메모리에 두며 방 버전이 바뀌면 무효화한다. 첨부 업로드와 저장은 스트리밍한다. 영상과 오디오 탐색은 OS 미디어 플레이어에 위임한다. 업데이트는 받기 직전에 버전 정보를 다시 읽고, 그 버전의 릴리스 주소(`releases/download/v<버전>`)에서 받는다. `latest` 주소의 파일은 그사이 바뀔 수 있어 쓰지 않는다. 업데이트는 다운로드 후 Rust에서 SHA-256을 확인한 뒤 설치 UI로 넘긴다. 전송은 TLS를 사용한다. SQLite 파일은 별도로 암호화하지 않는다.

## 설치와 확장

제품명과 비서 프로필을 따로 설정한다. 설치용 기본 프로필은 `app/assets/installation.json`에 있다. 허브가 `/v1/capabilities`를 지원하면 해당 프로필과 확장 목록을 사용한다. 이전 허브에서는 `/v1/profile`을 조회하고 이 경로도 없으면 설치 설정을 쓴다. 허브 아바타는 같은 HTTPS 허브의 `/v1/files/` 주소를 사용한다.

명시적으로 확장이 없으면 기본 대화만 보인다. 채널은 `channels`, 스페이스는 `spaces`와 `managedSpaces`로 노출한다. `features`가 작업, 라이브러리, 사용량 표시를 제어한다. 명령 목록은 허브가 제공한다. 기존 허브에는 기존 화면 구성을 유지한다.

## 로컬 개발

Rust stable과 Flutter를 설치하고 저장소 루트에서 실행한다.

```sh
cargo test --locked -p modori-core
cargo build --locked -p modori-core
cd app
flutter pub get --enforce-lockfile
flutter analyze
flutter test
```

Rust 코드를 바꾼 뒤에는 테스트용 호스트 라이브러리를 다시 빌드한다. 공개 API를 바꿀 때만 `cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked`로 생성기를 준비하고 `app`에서 `flutter_rust_bridge_codegen generate`를 실행한다. 양쪽 생성 파일을 함께 커밋한다. `app/test/core_boundary_test.dart`는 앱의 직접 HTTP, 소켓, 해시 의존성과 화면의 API 경로 사용을 검사한다.

### Android

Android SDK와 NDK 28.2.13676358을 설치한다. 저장소 루트에서 실행한다.

```sh
rustup target add aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
(cd app && flutter build apk --release --split-debug-info=build/symbols --target-platform android-arm64,android-x64)
```

Gradle이 요청된 ABI별로 Rust 라이브러리를 빌드한다. 기기에 설치하려면 릴리스 서명 설정이 필요하다. FCM 설정이 없으면 앱이 꺼져 있을 때의 알림만 빠진다.

### macOS

Apple Silicon에서 `python3 scripts/build-macos.py`를 실행한다. 두 아키텍처를 포함하려면 `rustup target add x86_64-apple-darwin`을 실행한 뒤 `MODORI_UNIVERSAL=1 python3 scripts/build-macos.py`로 빌드한다. 최소 버전은 arm64에서 macOS 12, Intel에서 macOS 14다. 로컬 서명과 배포 서명은 구분한다.

### iPhone·iPad, Linux, Windows

공용 iOS 러너는 iPhone과 iPad를 대상으로 한다. iOS의 실제 기기 링크와 서명, 플랫폼 채널은 출시 전에 준비해야 한다. Linux와 Windows는 CMake가 호스트용 Rust 라이브러리를 앱에 포함한다. 각 호스트에서 Flutter 앱 실행과 OS 통합을 별도로 검증해야 한다.

`rustup target add <target>` 이후 `cargo check --locked -p modori-core --target <target>`으로 코어를 검사한다. iOS 기기는 `aarch64-apple-ios`, Linux는 `x86_64-unknown-linux-gnu`, Windows는 `x86_64-pc-windows-gnu`를 사용한다. SQLite와 TLS 네이티브 의존성 때문에 타깃용 C 컴파일러와 SDK도 필요하다.
